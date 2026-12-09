#coding:utf-8
"""Main interface after entering the system."""

import pickle
import os
import random
import select
import subprocess
from unihiker_m10_network import wifi, hotspot
from unihiker_m10_network import (
    AuthError as WifiAuthError,
    ConnectionFailed as WifiConnectionFailed,
    NotFoundError as WifiNotFoundError,
    TimeoutError as WifiTimeoutError,
)
import mirror_sources
import ttkbootstrap as ttk
import tkinter as tk
import threading
import re
import time
import unicodedata
import pathlib
import netifaces
import psutil
import json
import posixpath
import urllib.request as urllib2
from tkinter.constants import NO
from math import ceil
from ttkbootstrap import Style
from ttkbootstrap.style.bootstyle import enable_global_api
from PIL import Image, ImageTk, ImageOps
from queue import Queue
from typing import List
from tkinter.scrolledtext import ScrolledText
from periphery import GPIO
from packaging import version
import platform
import sys

# 板载 A/B：gpio-keys →（udev 标成键盘 + libinput）→ X keysym a/b。
# 与 pygame 示例同一路径；菜单用 Tk 绑定，长按用 after 连发（不占用 /dev/input）。
# HOME 的 gpio-keys 在 DTS 里被注释，仍用 GPIO(32) 轮询。

# Indicates to this pyboardgui.py script which X server should use to display its user interface.
os.environ["DISPLAY"] = ":0.0"

# Changes the current working directory to the directory where pyboardgui.py is located.
os.chdir(os.path.dirname(os.path.abspath(__file__)))

# Directory for .json language files.
locale_lang_dir = '/opt/unihiker/pyboardUI/locale/'

# Directory for switch programs.
# The corresponding directory needs to have a Symbolic link of media and root directory
run_dir = '/opt/unihiker/pyboardUI/run/'

# config.cfg file key-value pairs
config = {}
config["language"] = "None" # default language 
config["path"] = "" # folder path to store shared files
config["file"] = "" # file name to be shared
config["ap"] = False # if True, create an access point for connecting devices
config["apName"] = "PB" + str(random.randint(100000,999999)) # name of access point
config["apPassword"] = str(random.randint(10000000,99999999)) # password for access point
config["apProto"] = "wpa" # proto ,wpa or rsn(wpa2) or wpa rsn
config["apPairwise"] = "tkip" # pairwise ,tkip or ccmp or tkip ccmp
config["Jupyter"] = False # if True, start Jupyter notebook on boot
config["SIoT"] = True # if True, start SIoT on boot
config["siotVersion"] = "v1" #Version 0.3.7 adds SIOT version switching function.
config["FileShare"] = True # if True, enable file sharing
config["ScreenShare"] = True # if True, enable screen sharing
config["AutoStart"] = False # If True, autostart last python script
config["wifi_enabled"] = True # if True, WiFi is enabled on boot
# apt/pip 镜像：official | tuna | aliyun；空则按语言默认（中文阿里、英文官方）
config["apt_mirror"] = ""
config["pip_mirror"] = ""

# firstRun.service 完成后写入；完成前不进语言页、不因选语言 reboot
FIRST_RUN_FLAG = "/opt/unihiker/firstRun"


def _first_run_done():
    return os.path.isfile(FIRST_RUN_FLAG)

# Keep an immutable snapshot of default config for backward compatibility.
# Old devices may have config.cfg missing newer keys (e.g. wifi_enabled).
DEFAULT_CONFIG = dict(config)


#If the default language is specified in the default_lan.cfg, 
# set the language directly as the language in this file, 
# and write config.cfg when you are subsequently generated.
if os.path.exists("default_lan.cfg"):
    with open('default_lan.cfg', 'r') as file:
        def_lan = file.readline().strip()
        if os.path.exists(locale_lang_dir+def_lan):
            print(def_lan,"  File exists.")
            config["language"] = def_lan
            print("default_lan.cfg = ",config["language"])
        else:
            print(def_lan,"  File not exists.")










# --------------------------------------------------------------------------------------------------
# Simple Virtual Keyboard UI
# A virtual keyboard for debugging purposes

class SimpleVirtualKeyboard(tk.Frame):
    """
    On-screen keyboard for the 240x320 screen, usable by touch or by the
    physical buttons (<<Up>>/<<Down>> move the selection, <<Middle>> presses).

    The callback receives a character, or 'ENTER', 'EXIT', 'DELETE'.

    Parameters:
    - parent (Tk): The parent widget.
    - callback (function): A function to call when a key is pressed.
    - page (str): Page shown first: "abc", "123" or "sym".
    """

    COLS = 6
    ROWS = 6
    GAP = 1

    # 三页合起来覆盖全部可打印 ASCII，Wi-Fi 密码里的任何字符都能输入
    PAGES = {
        "abc": ["abcdef", "ghijkl", "mnopqr", "stuvwx", "yz.-_@"],
        "123": ["123456", "7890.,", "-_@#$%", "&*()+=", "!?:;/'"],
        "sym": ["[]{}<>", "\"\\|^`~"],
    }

    # 中文用思源黑体（Noto Sans CJK SC / OFL）；⇧⌫␣↵ 等符号键用 DejaVu Sans
    CHAR_FONT = ('DejaVu Sans', 14)
    FUNC_FONT = ('DejaVu Sans', 13)
    TEXT_FONT = ('Noto Sans CJK SC', 11)

    # 和菜单按钮一致：yeti 主题 primary。未选中同 primary.Outline.TButton，选中同 primary.TButton
    PRIMARY = '#008cba'
    KEY_BG = '#ffffff'
    SHIFT_ON_BG = '#cce8f1'
    BORDER = 1

    def __init__(self, parent, callback=None, page="abc", *args, **kw):
        tk.Frame.__init__(self, parent, *args, **kw)

        self.callback = callback
        self.page = page if page in self.PAGES else "abc"
        self.shift = False
        self.keys = []      # [{"label", "kind", "value", "row", "col", "btn"}]
        self.selected = 0

        self.create_keyboard()
        self.update_selection()

        self.bind('<<Up>>', self._on_left)
        self.bind('<<Down>>', self._on_right)
        self.bind('<<Middle>>', self._on_select)

    def _exit_label(self):
        labels = globals().get("language_key_dic") or {}
        return labels.get("exit", "Exit")

    def _function_row(self):
        if self.page == "abc":
            first, second = ("123", "page", "123"), ("⇧", "shift", None)
        elif self.page == "123":
            first, second = ("abc", "page", "abc"), ("#+=", "page", "sym")
        else:
            first, second = ("abc", "page", "abc"), ("123", "page", "123")
        return [
            first,
            second,
            ("␣", "space", " "),
            ("⌫", "delete", None),
            (self._exit_label(), "exit", None),
            ("↵", "enter", None),
        ]

    def create_keyboard(self):
        """Create the buttons for the current page."""
        for widget in self.winfo_children():
            widget.destroy()
        self.keys = []

        for row, chars in enumerate(self.PAGES[self.page]):
            for col, ch in enumerate(chars):
                label = ch.upper() if self.shift and ch.isalpha() else ch
                self._add_key(label, "char", label, row, col)

        for col, (label, kind, value) in enumerate(self._function_row()):
            self._add_key(label, kind, value, self.ROWS - 1, col)

    def _add_key(self, label, kind, value, row, col):
        if kind == "exit":
            font = self.TEXT_FONT
        elif kind == "char":
            font = self.CHAR_FONT
        else:
            font = self.FUNC_FONT
        btn = tk.Button(self, text=label, font=font, relief=tk.FLAT, bd=0,
                        highlightthickness=self.BORDER)
        # 按比例铺满键盘区：调用处外框有 padx，可用宽度不是整屏 240
        btn.place(relx=col / self.COLS, rely=row / self.ROWS,
                  relwidth=1 / self.COLS, relheight=1 / self.ROWS,
                  width=-self.GAP, height=-self.GAP)
        index = len(self.keys)
        btn.bind("<Button-1>", lambda e, i=index: self._on_touch(i))
        self.keys.append({"label": label, "kind": kind, "value": value,
                          "row": row, "col": col, "btn": btn})

    def update_selection(self):
        """Paint every key; the selected one is filled with the theme color."""
        # ttkbootstrap 会给 tk 控件套主题颜色，这里每次都把底色、字色和边框显式写回
        for i, key in enumerate(self.keys):
            if i == self.selected:
                bg, fg = self.PRIMARY, 'white'
            elif key["kind"] == "shift" and self.shift:
                bg, fg = self.SHIFT_ON_BG, self.PRIMARY
            else:
                bg, fg = self.KEY_BG, self.PRIMARY
            key["btn"].configure(bg=bg, fg=fg, activebackground=bg, activeforeground=fg,
                                 relief=tk.FLAT, bd=0, highlightthickness=self.BORDER,
                                 highlightbackground=self.PRIMARY, highlightcolor=self.PRIMARY)

    def _press(self, index):
        key = self.keys[index]
        kind = key["kind"]
        print(f"Virtual keyboard key pressed: {key['label']}")

        if kind == "char" or kind == "space":
            if self.callback:
                self.callback(key["value"])
        elif kind == "delete":
            if self.callback:
                self.callback('DELETE')
        elif kind == "enter":
            if self.callback:
                self.callback('ENTER')
        elif kind == "exit":
            if self.callback:
                self.callback('EXIT')
        elif kind == "shift":
            self.shift = not self.shift
            self._rebuild(keep_col=key["col"])
        elif kind == "page":
            self.page = key["value"]
            self._rebuild(keep_col=key["col"])

    def _rebuild(self, keep_col):
        """Redraw after a page or shift change, keeping the cursor on the function row."""
        self.create_keyboard()
        for i, key in enumerate(self.keys):
            if key["row"] == self.ROWS - 1 and key["col"] == keep_col:
                self.selected = i
                break
        self.update_selection()

    def _on_touch(self, index):
        if 0 <= index < len(self.keys):
            self.selected = index
            self.update_selection()
            self.focus_set()
            self._press(index)

    def _on_left(self, event=None):
        if self.keys:
            self.selected = (self.selected - 1) % len(self.keys)
            self.update_selection()

    def _on_right(self, event=None):
        if self.keys:
            self.selected = (self.selected + 1) % len(self.keys)
            self.update_selection()

    def _on_select(self, event=None):
        if 0 <= self.selected < len(self.keys):
            self._press(self.selected)


def configSave():
    """
    Saves the current configuration settings to the 'config.cfg' file.
    
    This function first reads the 'config.cfg' file and checks if the "siotVersion" key exists in the JSON data. 
    If it does, the function updates the "siotVersion" key in the global `config` dictionary.
    
    Then, it rewrites the updated `config` dictionary back to the 'config.cfg' file in JSON format and 
    ensures the changes are immediately written to the disk using `os.sync()`.
    
    Raises:
        IOError: If there is an error writing to the 'config.cfg' file.
    """
    with open('config.cfg', 'r') as f:
        config_content = f.read()
        version_info_dict = json.loads(config_content)
        if "siotVersion" in version_info_dict:
            config["siotVersion"] = version_info_dict["siotVersion"]
            print("configSave version_info_dict=",config["siotVersion"])
    with open('config.cfg', 'w') as settings_file:
        json.dump(config, settings_file)
    os.sync()


def configLoad():
    """
    Load the application configuration from the 'config.cfg' file.
    If the file exists, read its content and update the global `config` variable.
    If the file does not exist, create it with the default configuration settings.
    If the 'language' key in the configuration is set to 0 (Because the old version file defaults is 0) 
    or is missing, fall back to the default language.
    """
    global config
    if os.path.exists('config.cfg'):
        with open('config.cfg', 'r') as settings_file:
            configNew = json.load(settings_file)
        # 合并旧配置和新配置，保留旧配置的值，添加新字段的默认值
        config_updated = False
        for key, default_value in DEFAULT_CONFIG.items():
            if key not in configNew:
                # 新字段使用默认值（向后兼容：旧配置缺字段时不报错）
                configNew[key] = default_value
                config_updated = True
        config = configNew
        # 如果配置有变化（添加了新字段），保存更新后的配置
        if config_updated:
            with open('config.cfg', 'w') as settings_file:
                json.dump(config, settings_file)
    else:
        #If the file does not exist, write the value of the Config variable as the initial value to the file
        with open('config.cfg', 'w') as settings_file:
            json.dump(config, settings_file)
    try:
        if config["language"] == 0:
            config["language"] = "None"
            print("language 0, falling back to none")
    except Exception as e:
        config["language"] = "None"
        print("language 0 error, falling back to none",e)
    # 确保wifi_enabled字段存在，如果不存在则默认为True（向后兼容）
    if "wifi_enabled" not in config:
        config["wifi_enabled"] = True
    os.sync()

#Read the configuration file before starting the system
configLoad()

print("config=",config)

# 在启动时应用WiFi状态（延迟执行，确保系统已初始化）
def apply_wifi_state_on_startup():
    """在系统启动时应用WiFi状态"""
    # 等待系统初始化完成
    time.sleep(3)  # 等待系统初始化
    
    # 应用WiFi状态
    try:
        # apply_wifi_state_from_config() 定义在后面（WiFi 菜单段落）。如果 import 较慢/线程醒得太早，
        # 这里会出现 NameError。做一个短暂等待，确保函数已就绪。
        fn = None
        for _ in range(80):  # up to ~8s
            fn = globals().get("apply_wifi_state_from_config")
            if callable(fn):
                break
            time.sleep(0.1)
        if callable(fn):
            fn()
            print("WiFi state applied from config on startup")
        else:
            print("Error applying WiFi state on startup: apply_wifi_state_from_config not ready")
    except Exception as e:
        print(f"Error applying WiFi state on startup: {e}")

# 在后台线程中应用WiFi状态，避免阻塞主程序启动
threading.Thread(target=apply_wifi_state_on_startup, daemon=True).start()

# stores key-value pairs(keys and their corresponding translation values read from the locale/.json file)
language_key_dic = {}

# read_language_dic() stores all key-value pairs from locale/language.json file to language_key_dic
def read_language_dic(file_path):
    """
    language specified in the global 'config' dictionary, and populates the language_key_dic dictionary with the key-value pairs.

    If the file for the current language is not found or there is an error while reading it, the function sets the language to the 
    default language specified in def_language and recursively calls itself to load the key-value pairs for the default language.
    """

    global language_key_dic

    if os.path.exists(file_path):
        print(file_path,"File exists.")
    else:
        print(file_path,"File not exists.")
    try:
        with open(file_path, 'r') as file:
            data = json.load(file)
            for key, value in data['strings'].items():
                if not key.startswith('/**'):
                    language_key_dic[key] = value
    except Exception as e:
        config["language"] = "None"
        print("read_language_dic error, change to def_language")
        read_language_dic(locale_lang_dir + "en.json")

#If there is no default language, it will shows English
#The language file is read into memory before the GUI loads
if config["language"] == "None":
    print("config language None,read en.json")
    read_language_dic(locale_lang_dir + "en.json")
else:
    print("config language exist,read ",str(config["language"]))
    read_language_dic(locale_lang_dir + str(config["language"]))

class VerticalScrolledImageFrame(tk.Frame):
    """
    A frame that contains a vertical scrollbar and a list of buttons and images that can be scrolled vertically.
    The buttons are used to select an item, and the images are displayed based on the selected item.

    Parameters:
    - parent (Tk): The parent widget.
    - names (List[str]): The list of names for the buttons.
    - parentMaster (bool): A boolean flag that indicates if the parent widget is a master frame.
                         If True, the Up, Down, and Middle events will be bound to the parent widget.
                         If False, the UpInside, DownInside, and MiddleInside events will be bound to this frame.
    callback (function): A callback function that will be called with the index of the selected item when the Middle event is triggered.
    image_names (List[str]): The list of file paths to the images that will be displayed.

    Attributes:
    - buttons (List[ttk.Button]): The list of buttons.
    - images (List[tk.Label]): The list of image labels.
    - images_cache (List[ImageTk.PhotoImage]): The list of preloaded images.
    - names (List[str]): The list of names for the buttons.
    - preCallback (function): A function that will be called before the callback function is called.
    - shift (function): A function that will be called when the UpInside or DownInside events are triggered.

    """

    def __init__(self, parent, names, parentMaster, callback, image_names, *args, **kw):
        tk.Frame.__init__(self, parent, *args, **kw)            

        self.canvas = canvas = tk.Canvas(self, bd=0, highlightthickness=0, width=240, height=50)
        canvas.pack(side =tk.TOP, fill=tk.BOTH, expand=tk.TRUE)

        buttonPrevious = ttk.Button(self, text="    ▲    ",style='primary.TButton', command= lambda:_shift(-5), takefocus=False)
        buttonPrevious.pack(side='left', fill="x", padx=10, pady=5)

        buttonNext = ttk.Button(self, text="    ▼    ", style='primary.TButton', command= lambda:_shift(5), takefocus=False)
        buttonNext.pack(side='right', fill="x", padx=10, pady=5)

        self.buttonsIndex = 0
        self.buttonsScrollIndex = 0

        self.image_index = 0
        self.images_count = 0
        self.button_height = 20

        canvas.xview_moveto(0)
        canvas.yview_moveto(0)

        def _constrain(val, min_val, max_val):
            """
            Returns a value within the range of `min_val` and `max_val`, inclusive.
            
            Parameters:
            - val: The value to constrain
            - min_val: The minimum value in the range
            - max_val: The maximum value in the range
            
            Returns:
                The constrained value, which is guaranteed to be between `min_val` and `max_val`.
            """
            return min(max_val, max(min_val, val))

        def _shift(index):
            """
            Shift the current view of the scrollable frame up or down by the specified index.

            Parameters:
            - index (int): the amount by which to shift the view. 
            A positive index shifts the view downwards,
            while a negative index shifts the view upwards.
            """
            if self.buttonsIndex == len(buttons):
                if index != -1 and index != 1:
                    index //= 2
                self.image_index = _constrain(self.image_index + index, -1, self.images_count - self.buttonsScrollIndex - 6)
                if self.image_index == -1:
                    index = -1
                    self.image_index = 0
                else:
                    index = 0
            
            if self.buttonsIndex != len(buttons):
                buttons[self.buttonsIndex].configure(style='primary.Outline.TButton')
            self.buttonsIndex = _constrain(self.buttonsIndex + index, 0, len(buttons))
            if self.buttonsIndex - self.buttonsScrollIndex > 5:
                self.buttonsScrollIndex = self.buttonsIndex - 5
            if self.buttonsIndex - self.buttonsScrollIndex < 1:
                self.buttonsScrollIndex = self.buttonsIndex
            if self.buttonsIndex != len(buttons):
                buttons[self.buttonsIndex].configure(style='primary.TButton')

            canvas.yview_moveto(0)
            canvas.yview_scroll(self.buttonsScrollIndex + self.image_index, "units")
            
        if parentMaster:
            parent.bind('<<Up>>', lambda e:_shift(-1))            
            parent.bind('<<Down>>', lambda e:_shift(1))
            parent.bind('<<Middle>>', lambda e:callback(self.buttonsIndex))
        else:
            self.bind('<<UpInside>>', lambda e:_shift(-1))            
            self.bind('<<DownInside>>', lambda e:_shift(1))
            self.bind('<<MiddleInside>>', lambda e:callback(self.buttonsIndex))            

        self.interior = interior = tk.Frame(canvas)
        interior_id = canvas.create_window(0, 0, window=interior, anchor=tk.NW)

        def _configure_interior(event):
            """
            Configures the interior frame of a canvas to allow scrolling, based on the size of its widgets.

            Parameters:
            - event (tk.Event): The resize event that triggered the function.
            Returns:
                None
            """
            size = (interior.winfo_reqwidth(), interior.winfo_reqheight())
            self.images_count = ceil(size[1]/float(self.button_height))
            canvas.config(scrollregion="0 0 %s %s" % size)
            if interior.winfo_reqwidth() != canvas.winfo_width():
                canvas.config(width=interior.winfo_reqwidth())
        interior.bind('<Configure>', _configure_interior)

        def _configure_canvas(event):
            """
            Adjusts the width of the interior frame when the canvas is resized.

            Parameters:
            - event (Tkinter.Event): The event object that triggered the function.

            Returns:
                None
            """
            if interior.winfo_reqwidth() != canvas.winfo_width():
                canvas.itemconfigure(interior_id, width=canvas.winfo_width())
        canvas.bind('<Configure>', _configure_canvas)

        buttons: List[ttk.Button]  = []
        images: List[tk.Label] = []
        images_cache = []
        self.buttons = buttons
        self.images = images
        self.images_cache = images_cache
        self.names = names.copy()

        def preCallback(i):
            """Adjusts the view of the scrolled frame before calling the callback function.

            This function takes an integer i as input and adjusts the view of the scrolled
            frame by calling the '_shift' function. The '_shift' function modifies i by 
            subtracting the value of 'self.buttonsIndex' from it. Then, this function 
            calls the 'callback' function with the modified value of i. The original 
            value of i is passed as an argument to the 'callback' function.

            Parameters:
                i (int): An integer representing the index of the button clicked.

            Returns:
                None
            """
            _shift(i - self.buttonsIndex)
            callback(i)

        self.preCallback = preCallback
        self.shift = _shift

        for name in names:
            buttons.append(ttk.Button(self.interior, text=name, style='primary.Outline.TButton', command= lambda i = len(buttons): preCallback(i), takefocus=False))
            canvas.configure(yscrollincrement=str(buttons[0].winfo_reqheight()+4))
            self.button_height = buttons[0].winfo_reqheight()+4
            buttons[-1].pack(side='top', fill="x", padx=5, pady=2)

        for image_name in image_names:
            self.images_cache.append(ImageTk.PhotoImage(ImageOps.contain(Image.open(image_name), (240, 1000000))))
            images.append(tk.Label(self.interior, image =self.images_cache[-1], bd=0)) 
            images[-1].pack(side = "top", anchor=tk.NW)

        _shift(0)


# frame-viewing function for how the buttons and all other items in menu and sub-menu are displayed on the GUI
class VerticalScrolledFrame(tk.Frame):
    """
    A frame that contains a vertical scrollbar and a list of buttons that can be scrolled vertically.
    The buttons are used to select an item.

    Parameters:
    - parent (Tk): The parent widget.
    - names (List[str]): The list of names for the buttons.
    parentMaster (bool): A boolean flag that indicates if the parent widget is a master frame.
    If True, the Up, Down, and Middle events will be bound to the parent widget.
    If False, the UpInside, DownInside, and MiddleInside events will be bound to this frame.
    callback (function): A callback function that will be called with the index of the selected item when the Middle event is triggered.
    
    Attributes:
    - buttons (List[ttk.Button]): The list of buttons.
    - names (List[str]): The list of names for the buttons.
    preCallback (function): A function that will be called before the callback function is called.
    shift (function): A function that will be called when the UpInside or DownInside events are triggered.
    """

    def updateName(self, names):
        """
        Updates the list of button names and displays the new list on the scrollbar frame. 
        If the new list of names is longer than the current list, new buttons will be created and added to the frame. 
        If the new list of names is shorter than the current list, excess buttons will be removed from the frame.

        Parameters:
        - names (List[str]): The list of new button names to be displayed.

        Returns:
            None
        """
        if len(self.buttons) < len(names):
            self.shift(0 - self.buttonsIndex)
            remain = len(names) - len(self.buttons)
            for i in range(remain):
                self.buttons.append(ttk.Button(self.interior, text=" ", style='primary.Outline.TButton', command= lambda i = len(self.buttons): self.preCallback(i), takefocus=False))
                self.buttons[-1].pack(side='top', fill="x", padx=5, pady=2)
        elif len(self.buttons) > len(names):
            self.shift(0 - self.buttonsIndex)
            remain = len(self.buttons) - len(names)
            for i in range (remain):
                self.buttons[-1].pack_forget()
                self.buttons[-1].destroy()
                self.buttons.pop()

        if names != self.names:
            for i in range(len(names)):
                self.buttons[i].configure(text = names[i])
            self.names = names.copy()


    def __init__(self, parent, names, parentMaster, callback, *args, **kw):
        tk.Frame.__init__(self, parent, *args, **kw)            

        self.canvas = canvas = tk.Canvas(self, bd=0, highlightthickness=0, width=240, height=50)
        canvas.pack(side =tk.TOP, fill=tk.BOTH, expand=tk.TRUE)

        buttonPrevious = ttk.Button(self, text="    ▲    ", style='primary.TButton', command= lambda:_shift(-5), takefocus=False)
        buttonPrevious.pack(side='left', fill="x", padx=10, pady=5)

        buttonNext = ttk.Button(self, text="    ▼    ", style='primary.TButton', command= lambda:_shift(5), takefocus=False)
        buttonNext.pack(side='right', fill="x", padx=10, pady=5)

        self.buttonsIndex = 0
        self.buttonsScrollIndex = 0

        canvas.xview_moveto(0)
        canvas.yview_moveto(0)

        def _constrain(val, min_val, max_val):
            """
            Returns a value within the range of `min_val` and `max_val`, inclusive.
            
            Parameters:
            - val: The value to constrain
            - min_val: The minimum value in the range
            - max_val: The maximum value in the range
            
            Returns:
                The constrained value, which is guaranteed to be between `min_val` and `max_val`.
            """
            return min(max_val, max(min_val, val))

        def _shift(index):
            """
            Shifts the selection highlight on the list of buttons by the specified index.

            Parameters:
            - index (int): The amount to shift the selection highlight.

            Returns:
                None
            """
            buttons[self.buttonsIndex].configure(style='primary.Outline.TButton')
            self.buttonsIndex = _constrain(self.buttonsIndex + index, 0, len(buttons)-1)
            if self.buttonsIndex - self.buttonsScrollIndex > 5:
                self.buttonsScrollIndex = self.buttonsIndex - 5
            if self.buttonsIndex - self.buttonsScrollIndex < 1:
                self.buttonsScrollIndex = self.buttonsIndex
            buttons[self.buttonsIndex].configure(style='primary.TButton')
            canvas.yview_moveto(0)
            canvas.yview_scroll(self.buttonsScrollIndex, "units")
            
        if parentMaster:
            parent.bind('<<Up>>', lambda e:_shift(-1))            
            parent.bind('<<Down>>', lambda e:_shift(1))
            parent.bind('<<Middle>>', lambda e:callback(self.buttonsIndex))
        else:
            self.bind('<<UpInside>>', lambda e:_shift(-1))            
            self.bind('<<DownInside>>', lambda e:_shift(1))
            self.bind('<<MiddleInside>>', lambda e:callback(self.buttonsIndex))            

        self.interior = interior = tk.Frame(canvas)
        interior_id = canvas.create_window(0, 0, window=interior, anchor=tk.NW)

        def _configure_interior(event):
            """
            Configures the interior widget and canvas based on the event.

            Parameters:
            - event (Tkinter.Event): The event that triggered the configuration.

            Returns:
                None
            """
            size = (interior.winfo_reqwidth(), interior.winfo_reqheight())
            canvas.config(scrollregion="0 0 %s %s" % size)
            if interior.winfo_reqwidth() != canvas.winfo_width():
                canvas.config(width=interior.winfo_reqwidth())
        interior.bind('<Configure>', _configure_interior)

        def _configure_canvas(event):
            """
            Event handler function that adjusts the width of the interior frame to match the width of the canvas.

            Parameters:
            - event (Tkinter.Event): The event that triggered the function.

            Returns:
                None.
            """
            if interior.winfo_reqwidth() != canvas.winfo_width():
                canvas.itemconfigure(interior_id, width=canvas.winfo_width())
        canvas.bind('<Configure>', _configure_canvas)

        buttons: List[ttk.Button]  = []
        self.buttons = buttons
        self.names = names.copy()

        def preCallback(i):
            """
            A function that is called before the callback function is called. It shifts the frame to the selected item
            and then calls the callback function with the index of the selected item.

            Parameters:
            - i (int): The index of the selected item.

            Returns:
                None
            """
            _shift(i - self.buttonsIndex)
            callback(i)

        self.preCallback = preCallback
        self.shift = _shift

        for name in names:
            buttons.append(ttk.Button(self.interior, text=name, style='primary.Outline.TButton', command= lambda i = len(buttons): preCallback(i), takefocus=False))
            canvas.configure(yscrollincrement=str(buttons[0].winfo_reqheight()+4))
            buttons[-1].pack(side='top', fill="x", padx=5, pady=2)

        _shift(0)

# ttkbootstrap 2 不再改普通 tk 控件的底色。欢迎图约 96% 像素是透明的，
# 不补上主题色就会露出 Tk 默认灰底（#d9d9d9）。
enable_global_api()
# # Setting font and anchor for two custom ttk button styles using the 'yeti' theme
style = Style("yeti")
style.configure('primary.Outline.TButton', font=('Noto Sans CJK SC', 11),anchor="w")
style.configure('primary.TButton', font=('Noto Sans CJK SC', 11),anchor="w")

# set the color mappings for the primary.Outline.TButton style when in a pressed or disabled state.
style.map("primary.Outline.TButton",
    lightcolor=[('pressed', '!disabled', '#007ea7')],
    foreground=[('disabled', '#bdbdbd'), ('pressed', '!disabled', '#ffffff')],
    background=[('pressed', '!disabled', '#007ea7')],
    darkcolor=[('pressed', '!disabled', '#007ea7')],
    bordercolor=[('disabled', '#bdbdbd'), ('pressed', '!disabled', '#007ea7')])

# main window frame of Pyboard GUI
window = style.master
# 钉死 240x320@(0,0)，去掉 WM 边框，避免 xfwm4 把主界面摆偏或加上标题栏。
window.geometry("240x320+0+0")
window.resizable(False, False)
window.overrideredirect(True)
window.attributes("-topmost", False)
# 不要设置 -type splash/dialog：无边框窗口上这些类型常导致拿不到键盘焦点。

container = tk.Frame(window, width=240, height=320)
container.pack(side="top", fill="both", expand=True)
container.grid_rowconfigure(0, weight=1)
container.grid_columnconfigure(0, weight=1)

currentMenu = None
lastMenu = None


def _x11_lib():
    import ctypes
    import ctypes.util
    lib = ctypes.util.find_library("X11")
    if not lib:
        return None, None
    x11 = ctypes.CDLL(lib)
    x11.XOpenDisplay.argtypes = [ctypes.c_char_p]
    x11.XOpenDisplay.restype = ctypes.c_void_p
    x11.XCloseDisplay.argtypes = [ctypes.c_void_p]
    x11.XFlush.argtypes = [ctypes.c_void_p]
    return ctypes, x11


def _x11_set_input_focus(wid):
    """overrideredirect 下 Tk focus_force 常不够，直接 XSetInputFocus。"""
    try:
        ctypes, x11 = _x11_lib()
        if not x11:
            return False
        x11.XSetInputFocus.argtypes = [
            ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int, ctypes.c_ulong
        ]
        dpy = x11.XOpenDisplay(None)
        if not dpy:
            return False
        # RevertToParent=2, CurrentTime=0
        x11.XSetInputFocus(dpy, ctypes.c_ulong(int(wid)), 2, 0)
        x11.XFlush(dpy)
        x11.XCloseDisplay(dpy)
        return True
    except Exception:
        return False


def _x11_raise_and_focus(wid):
    """把客户窗口抬到最前并交给键盘焦点（Snake/pygame 用）。"""
    try:
        ctypes, x11 = _x11_lib()
        if not x11:
            return _x11_set_input_focus(wid)
        x11.XRaiseWindow.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
        x11.XSetInputFocus.argtypes = [
            ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int, ctypes.c_ulong
        ]
        dpy = x11.XOpenDisplay(None)
        if not dpy:
            return False
        w = ctypes.c_ulong(int(wid))
        x11.XRaiseWindow(dpy, w)
        x11.XSetInputFocus(dpy, w, 2, 0)
        x11.XFlush(dpy)
        x11.XCloseDisplay(dpy)
        return True
    except Exception:
        return _x11_set_input_focus(wid)


def _x11_root_children():
    """列出 root 下已映射的 InputOutput 子窗口（pygame 有时不进 _NET_CLIENT_LIST）。"""
    try:
        ctypes, x11 = _x11_lib()
        if not x11:
            return []

        class XWindowAttributes(ctypes.Structure):
            _fields_ = [
                ("x", ctypes.c_int),
                ("y", ctypes.c_int),
                ("width", ctypes.c_int),
                ("height", ctypes.c_int),
                ("border_width", ctypes.c_int),
                ("depth", ctypes.c_int),
                ("visual", ctypes.c_void_p),
                ("root", ctypes.c_ulong),
                ("c_class", ctypes.c_int),
                ("bit_gravity", ctypes.c_int),
                ("win_gravity", ctypes.c_int),
                ("backing_store", ctypes.c_int),
                ("backing_planes", ctypes.c_ulong),
                ("backing_pixel", ctypes.c_ulong),
                ("save_under", ctypes.c_int),
                ("colormap", ctypes.c_ulong),
                ("map_installed", ctypes.c_int),
                ("map_state", ctypes.c_int),
                ("all_event_masks", ctypes.c_long),
                ("your_event_mask", ctypes.c_long),
                ("do_not_propagate_mask", ctypes.c_long),
                ("override_redirect", ctypes.c_int),
                ("screen", ctypes.c_void_p),
            ]

        x11.XDefaultRootWindow.argtypes = [ctypes.c_void_p]
        x11.XDefaultRootWindow.restype = ctypes.c_ulong
        x11.XQueryTree.argtypes = [
            ctypes.c_void_p, ctypes.c_ulong,
            ctypes.POINTER(ctypes.c_ulong), ctypes.POINTER(ctypes.c_ulong),
            ctypes.POINTER(ctypes.POINTER(ctypes.c_ulong)), ctypes.POINTER(ctypes.c_uint),
        ]
        x11.XGetWindowAttributes.argtypes = [
            ctypes.c_void_p, ctypes.c_ulong, ctypes.POINTER(XWindowAttributes)
        ]
        x11.XFree.argtypes = [ctypes.c_void_p]
        dpy = x11.XOpenDisplay(None)
        if not dpy:
            return []
        root = x11.XDefaultRootWindow(dpy)
        root_ret = ctypes.c_ulong()
        parent_ret = ctypes.c_ulong()
        children = ctypes.POINTER(ctypes.c_ulong)()
        nchildren = ctypes.c_uint()
        ok = x11.XQueryTree(
            dpy, root,
            ctypes.byref(root_ret), ctypes.byref(parent_ret),
            ctypes.byref(children), ctypes.byref(nchildren),
        )
        ids = []
        # IsViewable=2, InputOutput=1；只要接近全屏的可见窗，避免点到装饰/托盘
        if ok and children and nchildren.value:
            attrs = XWindowAttributes()
            for i in range(nchildren.value):
                wid = int(children[i])
                if x11.XGetWindowAttributes(dpy, ctypes.c_ulong(wid), ctypes.byref(attrs)) == 0:
                    continue
                if attrs.map_state != 2 or attrs.c_class != 1:
                    continue
                if attrs.width < 200 or attrs.height < 200:
                    continue
                ids.append(wid)
            x11.XFree(children)
        x11.XCloseDisplay(dpy)
        return ids
    except Exception:
        return []


def _user_code_running():
    """UI 启动的示例/脚本子进程是否仍在跑（Snake 等）。"""
    proc = globals().get("pythonProcess")
    try:
        return proc is not None and proc.poll() is None
    except Exception:
        return False


def _ensure_menu_keyboard_focus():
    """菜单页必须持有 X 键盘焦点，板键经 libinput 的 a/b 才能进 KeyPress。"""
    # 用户程序在跑时绝不能抢焦点，否则 pygame 收不到 K_a/K_b
    if _user_code_running():
        return
    try:
        window.lift()
        window.update_idletasks()
        window.focus_force()
        wid = window.winfo_id()
        _x11_set_input_focus(wid)
        window.after_idle(lambda: (_x11_set_input_focus(window.winfo_id()), window.focus_force()))
    except tk.TclError:
        pass


def _debug_ab_key(msg):
    """板端排查：UNIHIKER_DEBUG_KEYS=1 时写入 /tmp/unihiker-ab-keys.log"""
    if os.environ.get("UNIHIKER_DEBUG_KEYS") != "1":
        return
    try:
        with open("/tmp/unihiker-ab-keys.log", "a", encoding="utf-8") as f:
            f.write(f"{time.time():.3f} {msg}\n")
    except OSError:
        pass


def switchMenu(targetMenu:tk.Frame):
    """
    Switches the current displayed menu to the specified targetMenu by lifting it and executing the switchMenuCallback function 
    of the targetMenu if it exists.

    Parameters:
    - targetMenu (tk.Frame): The menu to switch to.
    """
    global currentMenu
    global lastMenu
    lastMenu = currentMenu
    currentMenu = targetMenu
    callback = getattr(targetMenu, 'switchMenuCallback', None)
    if callback is not None:
        callback()
    targetMenu.lift()
    _ensure_menu_keyboard_focus()

# Homepage tkinter frame 
menuWelcome = tk.Frame(container, width=240, height=320)
if config["language"] == "zh-cn.json" :
    menuWelcomeImage = ImageTk.PhotoImage(Image.open("welcome.png"))
else:
    menuWelcomeImage = ImageTk.PhotoImage(Image.open("welcome_en.png"))
menuWelcomeLabel = tk.Label(menuWelcome, image = menuWelcomeImage)
menuWelcomeLabel.pack(side = "top", fill = "both")

menuWelcomeFirstRunLable = tk.Label(menuWelcome, text = "")
menuWelcomeFirstRunLable.place(x = 225, y = 0)

# Long press on on HOME to enter the main menu
menuWelcomeTipLable = ttk.Label(menuWelcome, text = (language_key_dic["welcome_text"]), font=('Noto Sans CJK SC', 11, 'bold'), foreground='#bbb')

# set the label's width to be equal to the screen width
screen_width_label = window.winfo_screenwidth()

# calculate the x coordinates to center the label on the screen
text_width = menuWelcomeTipLable.winfo_reqwidth()
x_label = (screen_width_label - text_width) // 2

menuWelcomeTipLable.place(x=x_label, y=260, anchor='w')

menuWelcomeFirstRunCounter = 6
menuWelcomeFirstRunTrigger = None

# Welcome menu(Homepage)
def menuWelcomeStart():
    """
    Starts the welcome menu and the initial run of the program if the AutoStart configuration is set to True.

    The function checks the value of the menuWelcomeFirstRunCounter and decrements it by 1 until it reaches 0.
    If the counter is greater than 1, the function updates the welcome menu with the counter value, 
    and sets up a timer to recall the function after a second. 
    If the counter is 1, the function sets up and runs the command specified in the configuration file, 
    clears the running console, and switches to the menuRunning frame. 
    If the counter is 0, the function clears the counter and trigger variables and returns.

    todo:
        The processing mechanism when the file does not exist

    """
    global menuWelcomeFirstRunCounter
    global menuWelcomeFirstRunTrigger
    if config["AutoStart"] == False:
        menuWelcomeFirstRunCounter = 0
        menuWelcomeFirstRunTrigger = None
        return
    if not os.path.exists(config["file"]):
        print("file not found:",config["file"])
        menuWelcomeFirstRunCounter = 0
        menuWelcomeFirstRunTrigger = None
        return
    if menuWelcomeFirstRunCounter > 1:
        menuWelcomeFirstRunTrigger = menuWelcome.after(1000, menuWelcomeStart)
        menuWelcomeFirstRunCounter -= 1
        menuWelcomeFirstRunLable.configure(text = str(menuWelcomeFirstRunCounter))
    elif menuWelcomeFirstRunCounter == 1:
        menuWelcomeFirstRunCounter -= 1
        menuRunningConsole.delete('1.0','end')
        # Use the same "system default python (pyenv global)" as shown in menu 7
        try:
            import shlex
            python_exec = shlex.quote(get_sys_python_exec())
        except Exception:
            python_exec = "python"
        if str(config["file"]).endswith('ipynb'):
            runCommand("cd '" + config["path"] + "' && " + str((pathlib.Path(__file__).parent/"cat_ipynb").resolve()) + " '" + config["file"] + "' | " + python_exec, lambda data: (menuRunningConsole.insert('end', data), menuRunningConsole.yview_moveto(1.0)))
        else:
            runCommand("cd '" + config["path"] + "' && " + python_exec + " '" + config["file"] + "'", lambda data: (menuRunningConsole.insert('end', data), menuRunningConsole.yview_moveto(1.0)))
        switchMenu(menuRunning)
    else:
        menuWelcomeFirstRunLable.configure(text = "")

setattr(menuWelcome, "switchMenuCallback", menuWelcomeStart)

menuWelcomeCommandTrigger = None

def menuWelcomeOnPress(event):
    """Handles the click event on the Welcome menu label, 
    stops the first run countdown and triggers the switch 
    to the main menu after a short delay."""
    global menuWelcomeCommandTrigger
    global menuWelcomeFirstRunCounter
    global menuWelcomeFirstRunTrigger
    menuWelcomeFirstRunCounter = 0
    if menuWelcomeFirstRunTrigger is not None:
        menuWelcome.after_cancel(menuWelcomeFirstRunTrigger)
    menuWelcomeCommandTrigger = menuWelcomeLabel.after(400, lambda : switchMenu(menuMain))

def menuWelcomeOnRelease(event):
    """Cancels the trigger for the command to switch to the main menu when the welcome label is released."""
    menuWelcomeLabel.after_cancel(menuWelcomeCommandTrigger)

menuWelcomeLabel.bind('<ButtonPress-1>', menuWelcomeOnPress)
menuWelcomeLabel.bind('<ButtonRelease-1>', menuWelcomeOnRelease)


def menuWelcomeClick(event):
    """
    This function is called when the menuWelcomeLabel is clicked. 
    It switches to the menuMain frame and cancels any running countdown timer.
    """
    global menuWelcomeFirstRunCounter
    global menuWelcomeFirstRunTrigger
    menuWelcomeFirstRunCounter = 0
    if menuWelcomeFirstRunTrigger is not None:
        menuWelcome.after_cancel(menuWelcomeFirstRunTrigger)
    switchMenu(menuMain)

menuWelcome.bind("<<MiddleLong>>", menuWelcomeClick)
menuWelcome.grid(row=0, column=0, sticky="nsew")

# Main Menu frame containing menu items
menuMain = tk.Frame(container, width=240, height=320)
# Top horizontal frame
top_frame = tk.Frame(menuMain)
top_frame.pack(side="top", fill="x")

# Left logo
menuMainImage = ImageTk.PhotoImage(Image.open("logo.png"))
tk.Label(top_frame, image=menuMainImage, width=50).pack(side="left", anchor=tk.NW )

# Language logo
earthImage = ImageTk.PhotoImage(Image.open("earth.png"))
image_label = tk.Label(top_frame, image=earthImage, width=50) 
image_label.pack(side="right", anchor=tk.N)  

earth_click_time=0
def on_image_press(event):
    global earth_click_time
    earth_click_time=time.time()
def on_image_release(event):
    global earth_click_time
    if (time.time()-earth_click_time) > 0.2:
        earth_click_time=time.time()
        switchMenu(menuLanguage)

image_label.bind("<ButtonPress-1>", on_image_press)  
image_label.bind("<ButtonRelease-1>", on_image_release)  


menuMainMultiNames = [[
                        language_key_dic["exit"],
                        "1-"+language_key_dic["home_menu1"],
                        "2-"+language_key_dic["home_menu2"],
                        "3-"+language_key_dic["home_menu3"],
                        "4-"+language_key_dic["home_menu4"],
                        "5-"+language_key_dic["home_menu5"],
                        "6-"+language_key_dic["home_menu6"],
                        "7-"+language_key_dic["home_menu7"],
                        "8-"+language_key_dic["home_menu8"],
                        "9-"+language_key_dic["home_menu9"],
                        "10-"+language_key_dic["home_menu10"],
                    ]]

menuMainNames = menuMainMultiNames[0]

def menuMainOnClick(index):
    """Switch to the appropriate menu based on the selected index."""
    if index == 0: # Exit
        switchMenu(menuWelcome)
    elif index == 1: # Get started
        switchMenu(menuHelp)
    elif index == 2: # Run programs
        switchMenu(menuSelect)
    elif index == 3: # Service Toggle
        switchMenu(menuApp)
    elif index == 4: # WiFi Connect
        switchMenu(menuWifiConnect)
    elif index == 5: # Network info
        switchMenu(menuNetworkInfo)
    elif index == 6: # Hotspot
        switchMenu(menuWifiAP)
    elif index == 7: # System info
        switchMenu(menuInfo)
        menuInfoInitStatic()
    elif index == 8: # Calibrate
        switchMenu(menuCalibrate)
    elif index == 9: # Language
        switchMenu(menuLanguage)
    elif index == 10: # System settings
        switchMenu(menuSystemSettings)

menuMainCanvas = VerticalScrolledFrame(menuMain, menuMainNames, True, menuMainOnClick)
menuMainCanvas.pack(side =tk.TOP, fill=tk.BOTH, expand=tk.TRUE)
menuMain.grid(row=0, column=0, sticky="nsew")


# -------------------------------------------------------------------------------------------------
# Get started
# Create the Get started menu and set its image, names and 
# images based on the current language configuration.
menuHelp = tk.Frame(container, width=240, height=320)
menuHelpImage = ImageTk.PhotoImage(Image.open("logo.png"))
tk.Label(menuHelp, image = menuHelpImage).pack(side = "top", anchor=tk.NW)
menuHelpMultiNames =[[language_key_dic["exit"]],
                    ["return"]]

if config["language"] == "zh-cn.json":
    menuHelpMultiImages = [["help_cn.png"],
                    ["help_cn.png"]]
else:
    menuHelpMultiImages = [["help_en.png"],
                    ["help_en.png"]]


menuHelpNames = menuHelpMultiNames[0]
menuHelpImages = menuHelpMultiImages[0]

def menuHelpOnClick(index):
    if index == 0: # Exit
        switchMenu(menuMain)


menuHelpCanvas = VerticalScrolledImageFrame(menuHelp, menuHelpNames, True, menuHelpOnClick, menuHelpImages)
menuHelpCanvas.pack(side =tk.TOP, fill=tk.BOTH, expand=tk.TRUE)
menuHelp.grid(row=0, column=0, sticky="nsew")


# ----------------------------------------------------------------------------------------------------
# Run programs
# Create the Run programs menu and set its items to the /media directory 
menuSelect = tk.Frame(container, width=240, height=320)
menuSelectImage = ImageTk.PhotoImage(Image.open("logo.png"))
menuSelectLabel = tk.Label(menuSelect, image = menuSelectImage)
menuSelectLabel.pack(side = "top", anchor=tk.NW)

menuSelectContainer = tk.Frame(menuSelect)
menuSelectContainer.pack(side="top", fill="both", expand=True)
menuSelectContainer.grid_rowconfigure(0, weight=1)
menuSelectContainer.grid_columnconfigure(0, weight=1)

#Point the default folder path to a folder with soft links to the /media and /root paths
menuSelectPath: pathlib.Path = pathlib.Path(run_dir) 
menuSelectFile: pathlib.Path = None
menuSelectCanvas: List[VerticalScrolledFrame] = []


def menuSelectCallback(index):
    """handles the menu item click events  in the select menu 
    and runs the selected Python file or goes up a directory.
    
    todo:
        Processing logic for files or folders that do not exist.
    """
    global menuSelectPath
    if index == 0: # Exit
        switchMenu(menuMain)
    elif index == 1: # upper Menu
        if menuSelectPath != pathlib.Path(run_dir):
            menuSelectPath = menuSelectPath.parent
            menuSelectDelMenu()
        menuSelectStart()
    else:
        menuSelectPath = menuSelectPath / menuSelectCanvas[-1].names[index]
        if menuSelectPath.is_dir():
            menuSelectAddMenu()
        else:
            menuSelectFile = menuSelectPath
            menuSelectPath = menuSelectPath.parent
            config["file"] = str(menuSelectFile)
            config["path"] = str(menuSelectPath)
            configSave()
            print("file:" + str(menuSelectFile))

            menuRunningConsole.delete('1.0','end')
            # Use the same "system default python (pyenv global)" as shown in menu 7
            try:
                import shlex
                python_exec = shlex.quote(get_sys_python_exec())
            except Exception:
                python_exec = "python"

            if str(menuSelectFile).endswith('ipynb'):
                runCommand("cd '" + config["path"] + "' && " + str((pathlib.Path(__file__).parent/"cat_ipynb").resolve()) + " '" + config["file"] + "' | " + python_exec, lambda data: (menuRunningConsole.insert('end', data), menuRunningConsole.yview_moveto(1.0)))
            else:
                runCommand("cd '" + config["path"] + "' && " + python_exec + " '" + config["file"] + "'", lambda data: (menuRunningConsole.insert('end', data), menuRunningConsole.yview_moveto(1.0)))
            switchMenu(menuRunning)


def menuSelectDelMenu():
    """deletes the current menu in the file selection menu and 
    rebinds the up, down, and middle keys to the previous menu."""
    menuSelect.unbind('<<Up>>')
    menuSelect.unbind('<<Down>>')
    menuSelect.unbind('<<Middle>>')
    menuSelectCanvas[-1].grid_forget()
    menuSelectCanvas[-1].destroy()
    menuSelectCanvas.pop()
    menuSelect.bind('<<Up>>', lambda event: menuSelectCanvas[-1].event_generate('<<UpInside>>'))
    menuSelect.bind('<<Down>>', lambda event:  menuSelectCanvas[-1].event_generate('<<DownInside>>'))
    menuSelect.bind('<<Middle>>', lambda event:  menuSelectCanvas[-1].event_generate('<<MiddleInside>>'))

def menuSelectAddMenu():
    """adds a menu to the menuSelect frame based on the current directory contents."""
    directoryNames = [x.name + '/' for x in menuSelectPath.iterdir() if x.is_dir() and not x.name.startswith('.')]
    directoryNames.sort()
    pyNames = [x.name for x in menuSelectPath.glob('*.py')] + [x.name for x in menuSelectPath.glob('*.ipynb')]
    pyNames.sort()

    menuSelectNames = [language_key_dic["exit"], ".."] + directoryNames + pyNames

    menuSelectCanvas.append(VerticalScrolledFrame(menuSelectContainer, menuSelectNames, False, menuSelectCallback))
    menuSelectCanvas[-1].grid(row=0, column=0, sticky="nsew")
    menuSelect.bind('<<Up>>', lambda event: menuSelectCanvas[-1].event_generate('<<UpInside>>'))
    menuSelect.bind('<<Down>>', lambda event:  menuSelectCanvas[-1].event_generate('<<DownInside>>'))
    menuSelect.bind('<<Middle>>', lambda event:  menuSelectCanvas[-1].event_generate('<<MiddleInside>>'))

menuSelectAddMenu()

def menuSelectStart():
    """Updates the list of files and directories displayed in the current menu.""" 
    directoryNames = [x.name + '/' for x in menuSelectPath.iterdir() if x.is_dir() and not x.name.startswith('.')]
    directoryNames.sort()
    pyNames = [x.name for x in menuSelectPath.glob('*.py')] + [x.name for x in menuSelectPath.glob('*.ipynb')]
    pyNames.sort()
    menuSelectNames = [language_key_dic["exit"], ".."] + directoryNames + pyNames
    menuSelectCanvas[-1].updateName(menuSelectNames)

setattr(menuSelect, "switchMenuCallback", menuSelectStart)

menuSelect.grid(row=0, column=0, sticky="nsew")

# sets up the user interface for the running console in the main application menu. 
# creates a frame, a logo image label, and a text widget with a vertical scrollbar for displaying console output
menuRunning = ttk.Frame(container, width=240, height=320)
menuRunningImage = ImageTk.PhotoImage(Image.open("logo.png"))
menuRunningLabel = tk.Label(menuRunning, image = menuRunningImage)
menuRunningLabel.pack(side = "top", anchor=tk.NW)


menuRunningConsoleFrame = ttk.Frame(menuRunning)
menuRunningConsoleFrame.pack(side = "top", expand= True, fill= 'both')

menuRunningConsole = ttk.Text(menuRunningConsoleFrame, font=('DejaVu Sans Mono', 8), autostyle = False)
vsb = ttk.Scrollbar(menuRunningConsoleFrame, command=menuRunningConsole.yview, orient="vertical")
menuRunningConsole.configure(yscrollcommand=vsb.set)

menuRunningConsoleFrame.grid_rowconfigure(0, weight=1)
menuRunningConsoleFrame.grid_columnconfigure(0, weight=1)

vsb.grid(row=0, column=1, sticky="ns")
menuRunningConsole.grid(row=0, column=0, sticky="nsew")


def menuRunningCallback(event):
    stopCommand()
    switchMenu(lastMenu)

menuRunning.bind("<<MiddleLong>>", menuRunningCallback)
#Upper left corner logo binding left mouse button  to achieve click exit console
menuRunningLabel.bind("<Button-1>", menuRunningCallback) 
menuRunning.grid(row=0, column=0, sticky="nsew")

pythonProcess :subprocess.Popen = None
pythonProcessPoll :select.poll = None


def millis():
    return round(time.time() * 1000)

def runCommand(command, callback=None):
    """
    Runs a shell command in a subprocess and continuously polls its output.
    
    Parameters:
    - command (str): The command to run.
    - callback (Optional[Callable[[str], None]]): A function to call with each line of output from the command.
        
    Returns:
        None
    """
    global pythonProcess
    global pythonProcessPoll
    # 设置环境变量，确保虚拟环境中的 Python 能找到共享库
    env = dict(os.environ)
    env['PYTHONUNBUFFERED'] = '1'
    # 添加 Python 3.12.7 共享库路径到 LD_LIBRARY_PATH
    python312_lib_dir = '/root/.pyenv/versions/3.12.7/lib'
    if os.path.exists(python312_lib_dir):
        current_ld_path = env.get('LD_LIBRARY_PATH', '')
        if python312_lib_dir not in current_ld_path:
            env['LD_LIBRARY_PATH'] = f"{python312_lib_dir}:{current_ld_path}" if current_ld_path else python312_lib_dir
    # 让 SDL/pygame 窗口能拿到 X 焦点；与 UI 共用 :0
    env.setdefault("DISPLAY", os.environ.get("DISPLAY", ":0"))
    env.setdefault("SDL_VIDEO_WINDOW_POS", "0,0")
    pythonProcess = subprocess.Popen(command, stdout=subprocess.PIPE, shell=True, stderr=subprocess.STDOUT, bufsize = 0, env=env)
    pythonProcessPoll=select.poll()
    pythonProcessPoll.register(pythonProcess.stdout, select.POLLIN)
    # 立刻把 UI 压下去，避免抢 Snake 键盘（延迟再让一次，等 pygame 建窗）
    try:
        window.lower()
    except tk.TclError:
        pass
    window.after(300, lambda: _yield_keyboard_to_clients())
    def _update():
        output = b''
        isRunning = True
        timer = millis()
        while pythonProcessPoll.poll(0):
            line = pythonProcess.stdout.read(1)
            if line == b'':
                isRunning = False
                break
            output += line
            if millis() - timer > 30:
                output += pythonProcess.stdout.readline()
                break
        if output:
            if callback is not None:
                callback(output.decode('UTF-8'))
        if isRunning:
            menuRunning.after(30, _update)
        else:
            # 子进程结束：收回菜单焦点
            window.after(100, _ensure_menu_keyboard_focus)
    menuRunning.after(30, _update)

def stopCommand():
    """
    Stop the currently running Python process.

    This function sends a kill signal to the process group of the currently running Python subprocess,
    effectively stopping the execution of the Python code.
    """
    command = 'bash -c \'list_descendants () {   local children=$(ps -o pid= --ppid "$1");    for pid in $children;   do     list_descendants "$pid";   done;    echo "$children"; } && kill -9 $(list_descendants ' + str(pythonProcess.pid) + ')\''
    subprocess.Popen(command, shell=True)

# -----------------------------------------------------------------------------------------------------
# Service Toggle
# Service Toggle options menu items
menuApp = tk.Frame(container, width=240, height=320)
menuAppImage = ImageTk.PhotoImage(Image.open("logo.png"))
tk.Label(menuApp, image = menuAppImage).pack(side = "top", anchor=tk.NW)

menuAppMultiNames = [[
                        language_key_dic["exit"],
                        language_key_dic["jupyter"]+": ",
                        language_key_dic["siot"]+": ",
                        language_key_dic["file_sharing"]+": ",
                        language_key_dic["screen_sharing"]+": ",
                        language_key_dic["auto_boot"]+": "
                    ]]
menuAppNames = menuAppMultiNames[0]

class menuAppHelper:
    """
    This class provides helper functions to manage a service in the menu app.

    Parameters:
    - thread (threading.Thread): A threading object representing the running service thread.
    - service (str): The name of the service to be managed.
    - serviceStatus (str): The expected status of the service after starting/stopping it.
    - active (bool): A flag indicating whether the service is currently active or not.
    - button (ttk.Button): The button in the UI associated with this helper instance.
    - buttonText (str): The text to display on the button.
    """
    thread :threading.Thread = None
    service = None
    serviceStatus = None
    active = None
    button :ttk.Button= None
    buttonText = None
    
    def __init__(self, service, serviceStatus, button, buttonText, config) -> None:
        self.service = service
        self.serviceStatus = serviceStatus
        self.button = button
        self.buttonText = buttonText
        self.config = config

        needActive = self.config[self.service]
        if ((self.checkActive() == "active\n") == needActive) | ((self.checkActive() == "activating\n") == needActive):
            self.updateButton()
        else:
            if needActive:
                self.start()
            else:
                self.stop()
    
    def checkActive(self):
        return subprocess.run("systemctl  is-active " + self.service, shell=True, stdout=subprocess.PIPE).stdout.decode('utf-8')

    def updateButton(self):
        if (self.checkActive() == "active\n") | (self.checkActive() == "activating\n"):
            self.button.configure(text = self.buttonText+ language_key_dic["text_enabled"]) # enabled
        else:
            self.button.configure(text = self.buttonText+ language_key_dic["text_disabled"]) # disabled

    def checkThread(self):
        if self.thread.is_alive():
            window.after(100, self.checkThread)
        else:
            self.updateButton()
            self.thread = None

    def stopThreadLoop(self):
        print("stopping " + self.service)
        subprocess.Popen("systemctl stop " + self.service, shell=True)
        while True:
            status = subprocess.run("systemctl is-active " + self.service, shell=True, stdout=subprocess.PIPE).stdout.decode('utf-8')
            if status == "inactive\n":
                break
            time.sleep(1)

    def stop(self):
        self.thread = threading.Thread(target=self.stopThreadLoop)
        self.thread.daemon = True
        self.thread.start()
        window.after(100, self.checkThread)

    def startThreadLoop(self):
        print("starting " + self.service)
        subprocess.Popen("systemctl  start " + self.service, shell=True)
        time.sleep(0.5)
        while True:
            if subprocess.run("systemctl  status -n99999 " + self.service +" | grep -q '"+ self.serviceStatus +"'", shell=True).returncode == 0:
                break
            time.sleep(1)

    def start(self):
        self.thread = threading.Thread(target=self.startThreadLoop)
        self.thread.daemon = True
        self.thread.start()
        window.after(100, self.checkThread)

    def switch(self):
        if self.thread is None:
            if self.checkActive() == "inactive\n":
                self.button.configure(text = self.buttonText+ language_key_dic["text_enabling"]) # enabling
                self.start()
                self.config[self.service] = True
            else:
                self.button.configure(text = self.buttonText+  language_key_dic["text_disabling"]) # disabling
                self.stop()
                self.config[self.service] = False
            configSave()

def menuAppStart():
    """
    Updates the status of menu app buttons and the AutoStart button based on the current state of the system.

    Parameters:
    - None

    Returns:
        None
    """
    menuAppHelperJupyter.updateButton()
    menuAppHelperSIoT.updateButton()
    menuAppHelperFileShare.updateButton()
    menuAppHelperScreenShare.updateButton()
    if config["AutoStart"]:
        menuAppCanvas.buttons[5].configure(text = menuAppNames[5]+ language_key_dic["text_enabled"])
    else:
        menuAppCanvas.buttons[5].configure(text = menuAppNames[5]+ language_key_dic["text_disabled"])


setattr(menuApp, "switchMenuCallback", menuAppStart)


def menuAppOnClick(index):
    """
    Handles button clicks in the menu app.
    
    Parameters:
    - index (int): The index of the button that was clicked.
        
    Returns:
        None
    """
    global menuAppJupyterThread
    global menuAppSiotThread

    if index == 0: # exit
        switchMenu(menuMain)
    elif index == 1: #Jupyter
        menuAppHelperJupyter.switch()
    elif index == 2: #SIoT
        menuAppHelperSIoT.switch()
    elif index == 3: #FileShare
        menuAppHelperFileShare.switch()
    elif index == 4: #ScreenShare
        menuAppHelperScreenShare.switch()
    elif index == 5:
        config["AutoStart"] = not config["AutoStart"] 
        if config["AutoStart"]:
            menuAppCanvas.buttons[5].configure(text = menuAppNames[5]+ language_key_dic["text_enabled"])
        else:
            menuAppCanvas.buttons[5].configure(text = menuAppNames[5]+ language_key_dic["text_disabled"])
        configSave()
        

menuAppCanvas = VerticalScrolledFrame(menuApp, menuAppNames, True, menuAppOnClick)

menuAppCanvas.pack(side =tk.TOP, fill=tk.BOTH, expand=tk.TRUE)
menuApp.grid(row=0, column=0, sticky="nsew")





# --------------------------------------------------------------------------------------------------
# WiFi
# GUI frame for WiFi Connect

menuWifiConnect = tk.Frame(container, width=240, height=320)
menuWifiConnectImage = ImageTk.PhotoImage(Image.open("logo.png"))
tk.Label(menuWifiConnect, image=menuWifiConnectImage).pack(side="top", anchor=tk.NW)

def _wifi_call(fn, *args, default=None, **kwargs):
    """Call unihiker_m10_network from the UI. Errors are logged and ``default`` is returned."""
    try:
        return fn(*args, **kwargs)
    except Exception as e:
        print(f"[WiFi] {getattr(fn, '__name__', fn)} failed: {e}")
        return default

def get_wifi_status():
    """WiFi 开关 = wlan0 客户端开关。热点在 p2p0 上，开关 WiFi 不影响热点。"""
    return bool(_wifi_call(wifi.is_enabled, default=False))

def _set_wifi_enabled(enabled: bool):
    print(f"[WiFi] set enabled={enabled}")
    if enabled:
        _wifi_call(wifi.enable)
    else:
        _wifi_call(wifi.disable)

def toggle_wifi():
    wifi_items = [
        language_key_dic["exit"], 
        language_key_dic["wifi_toggle"] + ": " + language_key_dic["wait_text"],
        language_key_dic["current_connection"],
        language_key_dic["known_networks"],
        language_key_dic["available_wifi"]
    ]
    menuWifiConnectCanvas.updateName(wifi_items)
    
    def do_toggle():
        current = get_wifi_status()
        target = not current
        _set_wifi_enabled(target)
        # 保存WiFi状态到配置文件（以便开机同步）
        config["wifi_enabled"] = target
        configSave()
        refresh_wifi_main_list()
    
    threading.Thread(target=do_toggle, daemon=True).start()

def refresh_wifi_main_list():
    def worker():
        wifi_items = [language_key_dic["exit"]]
        if get_wifi_status():
            wifi_items.append(language_key_dic["wifi_toggle"] + ": " + language_key_dic["wifi_enabled"])
        else:
            wifi_items.append(language_key_dic["wifi_toggle"] + ": " + language_key_dic["wifi_disabled"])
        ssid, _ = get_current_wifi_info()
        if ssid:
            wifi_items.append(language_key_dic["current_connection"] + ": " + ssid)
        else:
            wifi_items.append(language_key_dic["current_connection"] + ": " + language_key_dic["no_connection"])
        wifi_items.append(language_key_dic["known_networks"])
        wifi_items.append(language_key_dic["available_wifi"])
        menuWifiConnect.after(0, lambda: menuWifiConnectCanvas.updateName(wifi_items))

    threading.Thread(target=worker, daemon=True).start()

def get_current_wifi_info():
    """
    Get current WiFi connection information including SSID and IP address.

    Returns:
        tuple: (ssid, ip_address) - empty strings when not connected
    """
    st = _wifi_call(wifi.status)
    if not st or not st.connected:
        return "", ""
    return (st.ssid or st.connection or ""), (st.ip or "")

def menuWifiConnectOnClick(index):
    if index == 0: 
        menuWifiConnectStop()
        switchMenu(menuMain)
    elif index == 1:  
        toggle_wifi()
    elif index == 2: 
        switchMenu(menuWifiCurrentConnection) 
    elif index == 3: 
        switchMenu(menuWifiKnown) 
    elif index == 4: 
        switchMenu(menuWifiNearby) 
    else:
        pass

def init_wifi_menu_items():
    wifi_items = [language_key_dic["exit"]]
    
    if get_wifi_status():
        wifi_items.append(language_key_dic["wifi_toggle"] + ": " + language_key_dic["wifi_enabled"])
    else:
        wifi_items.append(language_key_dic["wifi_toggle"] + ": " + language_key_dic["wifi_disabled"])
    
    ssid, _ = get_current_wifi_info()
    if ssid:
        wifi_items.append(language_key_dic["current_connection"] + ": " + ssid)
    else:
        wifi_items.append(language_key_dic["current_connection"] + ": " + language_key_dic["no_connection"])
    
    wifi_items.append(language_key_dic["known_networks"])
    wifi_items.append(language_key_dic["available_wifi"])
    
    return wifi_items

menuWifiConnectCanvas = VerticalScrolledFrame(menuWifiConnect, init_wifi_menu_items(), True, menuWifiConnectOnClick)
menuWifiConnectCanvas.pack(side=tk.BOTTOM, fill=tk.BOTH, expand=True)

def apply_wifi_state_from_config():
    """
    根据配置文件中的wifi_enabled状态应用WiFi开关状态
    在系统启动时调用，确保WiFi状态与配置一致
    """
    try:
        # 重新加载配置，确保使用最新的配置值
        if os.path.exists('config.cfg'):
            with open('config.cfg', 'r') as f:
                config_content = f.read()
                loaded_config = json.loads(config_content)
                if "wifi_enabled" in loaded_config:
                    config["wifi_enabled"] = loaded_config["wifi_enabled"]
        
        # 检查配置中的期望状态
        expected_enabled = config.get("wifi_enabled", True)  # 默认为True以保持向后兼容
        
        print(f"Applying WiFi state from config: expected_enabled={expected_enabled}")
        
        # 根据配置应用 WiFi 状态（使用同一套逻辑，避免只刷新 UI 不执行底层命令）
        _set_wifi_enabled(bool(expected_enabled))
    except Exception as e:
        print(f"Error applying WiFi state from config: {e}")
        import traceback
        traceback.print_exc()

def menuWifiConnectStart():
    refresh_wifi_main_list()

def menuWifiConnectStop():
    pass

setattr(menuWifiConnect, "switchMenuCallback", menuWifiConnectStart)
menuWifiConnect.grid(row=0, column=0, sticky="nsew")





# --------------------------------------------------------------------------------------------------
# Current WiFi Connection Interface
# GUI frame for displaying current WiFi connection info

menuWifiCurrentConnection = tk.Frame(container, width=240, height=320)
menuWifiCurrentConnectionImage = ImageTk.PhotoImage(Image.open("logo.png"))
tk.Label(menuWifiCurrentConnection, image=menuWifiCurrentConnectionImage).pack(side="top", anchor=tk.NW)

# Global reference to the VerticalScrolledFrame
menuWifiCurrentConnectionCanvas = None


def menuWifiCurrentConnectionStart():
    """
    Initialize the current WiFi connection interface with connection info.
    """
    global menuWifiCurrentConnectionCanvas

    if menuWifiCurrentConnectionCanvas:
        menuWifiCurrentConnectionCanvas.pack_forget()
        menuWifiCurrentConnectionCanvas.destroy()
        menuWifiCurrentConnectionCanvas = None

    menuWifiCurrentConnectionCanvas = VerticalScrolledFrame(
        menuWifiCurrentConnection,
        [language_key_dic["exit"], language_key_dic["wait_text"]],
        True,
        menuWifiCurrentConnectionOnClick,
    )
    menuWifiCurrentConnectionCanvas.pack(side=tk.BOTTOM, fill=tk.BOTH, expand=True)

    def worker():
        ssid, ip_address = get_current_wifi_info()
        connection_items = [language_key_dic["exit"]]
        if ssid:
            connection_items.append(f"{language_key_dic['wifi_ssid']}: {ssid}")
        else:
            connection_items.append(
                f"{language_key_dic['wifi_ssid']}: {language_key_dic['no_connection']}"
            )
        if ip_address:
            connection_items.append(f"{language_key_dic['ip_address']}: {ip_address}")
        else:
            connection_items.append(
                f"{language_key_dic['ip_address']}: {language_key_dic['not_assigned']}"
            )
        if ssid:
            connection_items.append(language_key_dic["disconnect"])

        def apply():
            global menuWifiCurrentConnectionCanvas
            if menuWifiCurrentConnectionCanvas:
                menuWifiCurrentConnectionCanvas.updateName(connection_items)

        menuWifiCurrentConnection.after(0, apply)

    threading.Thread(target=worker, daemon=True).start()

def disconnect_wifi():
    """Leave the current WiFi network."""
    _wifi_call(wifi.disconnect)

def menuWifiCurrentConnectionOnClick(index):
    """
    Handle clicks on the current WiFi connection info items.
    """
    ssid, _ = get_current_wifi_info()
    
    if index == 0:  # Exit
        # Clear the interface
        if menuWifiCurrentConnectionCanvas:
            menuWifiCurrentConnectionCanvas.pack_forget()
            menuWifiCurrentConnectionCanvas.destroy()

        # Switch back to WiFi connect menu
        switchMenu(menuWifiConnect)
    elif ssid and index == 3: 
        disconnect_wifi()
        menuWifiCurrentConnectionStart()

# Set the callback for when this menu is switched to
setattr(menuWifiCurrentConnection, "switchMenuCallback", menuWifiCurrentConnectionStart)
menuWifiCurrentConnection.grid(row=0, column=0, sticky="nsew")


# --------------------------------------------------------------------------------------------------
# WiFi Nearby Networks
# GUI frame for displaying nearby WiFi networks

menuWifiNearby = tk.Frame(container, width=240, height=320)
menuWifiNearbyImage = ImageTk.PhotoImage(Image.open("logo.png"))
tk.Label(menuWifiNearby, image=menuWifiNearbyImage).pack(side="top", anchor=tk.NW)

# Global variables for nearby WiFi networks
menuWifiNearbyEnable = False
nearby_wifi_list = []  # [(ssid, strength, mac)]

def _text_cols(text):
    """Display width: CJK and other wide characters take two columns."""
    return sum(2 if unicodedata.east_asian_width(ch) in ("W", "F") else 1 for ch in text)

def _fit_cols(text, cols):
    """Cut ``text`` to at most ``cols`` display columns."""
    out = []
    used = 0
    for ch in text:
        w = _text_cols(ch)
        if used + w > cols:
            break
        out.append(ch)
        used += w
    return "".join(out)

def _pad_cols(text, cols):
    return text + " " * max(0, cols - _text_cols(text))

def scan_nearby_wifi():
    """
    Scan for nearby WiFi networks.
    Returns a list of tuples (ssid, signal_strength, mac_address).
    """
    aps = _wifi_call(wifi.scan, default=[])
    return [(ap.ssid, str(ap.signal), ap.bssid) for ap in aps]

def refresh_nearby_wifi_list_async():
    """
    Refresh the list of nearby WiFi networks in a separate thread.
    """
    global menuWifiNearbyEnable
    global nearby_wifi_list
    
    if menuWifiNearbyEnable:
        menuWifiNearby.after(0, lambda: menuWifiNearbyCanvas.updateName([
            language_key_dic["exit"], 
            language_key_dic["refresh_networks"],  
            language_key_dic["scanning_text"]
        ]))
    
    try:
        # Scan for WiFi networks
        nearby_wifi_list = scan_nearby_wifi()
        
        # Prepare items for display
        wifi_items = [language_key_dic["exit"]]
        wifi_items.append(language_key_dic["refresh_networks"]) 
        
        if nearby_wifi_list:
            for ssid, signal, mac in nearby_wifi_list:
                signal_text = f"{signal}%"
                
                line_text = _pad_cols(_fit_cols(ssid, 20), 20) + f"{signal_text:>6}"
                        
                wifi_items.append(line_text)
        else:
            wifi_items.append(language_key_dic["no_wifi_found"])
            
        # Update UI if still enabled
        if menuWifiNearbyEnable:
            menuWifiNearby.after(0, lambda: menuWifiNearbyCanvas.updateName(wifi_items))
    except Exception as e:
        print(f"Error refreshing WiFi list: {e}")
        if menuWifiNearbyEnable:
            menuWifiNearby.after(0, lambda: menuWifiNearbyCanvas.updateName([
                language_key_dic["exit"], 
                language_key_dic["refresh_networks"], 
                language_key_dic["scan_failed"]
            ]))

def menuWifiNearbyOnClick(index):
    """
    Handle clicks on the nearby WiFi networks list.
    """
    if index == 0:
        menuWifiNearbyStop()
        switchMenu(menuWifiConnect)
    elif index == 1: 
        if not get_wifi_status():
            menuWifiNearbyCanvas.updateName([
                language_key_dic["exit"], 
                language_key_dic["refresh_networks"],
                language_key_dic["wifi_disabled_text"]
            ])
            return
        
        threading.Thread(target=refresh_nearby_wifi_list_async, daemon=True).start()
    else:
        if index-2 < len(nearby_wifi_list):
            selected_ssid = nearby_wifi_list[index-2][0]
            selected_mac = nearby_wifi_list[index-2][2]
            show_wifi_connect_interface(selected_ssid, selected_mac)

# Create the VerticalScrolledFrame for displaying nearby WiFi networks
menuWifiNearbyCanvas = VerticalScrolledFrame(
    menuWifiNearby, 
    [language_key_dic["exit"], language_key_dic["scanning_text"]], 
    True, 
    menuWifiNearbyOnClick
)
menuWifiNearbyCanvas.pack(side=tk.BOTTOM, fill=tk.BOTH, expand=True)

def menuWifiNearbyStart():
    """
    Start the nearby WiFi networks display.
    """
    global menuWifiNearbyEnable
    menuWifiNearbyEnable = True
    
    if not get_wifi_status():
        menuWifiNearbyCanvas.updateName([
            language_key_dic["exit"], 
            language_key_dic["refresh_networks"],
            language_key_dic["wifi_disabled_text"]
        ])
        return
    
    menuWifiNearbyCanvas.updateName([
        language_key_dic["exit"], 
        language_key_dic["refresh_networks"],
        language_key_dic["scanning_text"]
    ])
    
    # Start scanning in a separate thread
    threading.Thread(target=refresh_nearby_wifi_list_async, daemon=True).start()
    
def menuWifiNearbyStop():
    """
    Stop the nearby WiFi networks display.
    """
    global menuWifiNearbyEnable
    menuWifiNearbyEnable = False

# Set the callback for when this menu is switched to
setattr(menuWifiNearby, "switchMenuCallback", menuWifiNearbyStart)
menuWifiNearby.grid(row=0, column=0, sticky="nsew")



# --------------------------------------------------------------------------------------------------
# Known WiFi Networks
# GUI frame for displaying known WiFi networks

menuWifiKnown = tk.Frame(container, width=240, height=320)
menuWifiKnownImage = ImageTk.PhotoImage(Image.open("logo.png"))
tk.Label(menuWifiKnown, image=menuWifiKnownImage).pack(side="top", anchor=tk.NW)

# Global reference to the VerticalScrolledFrame
menuWifiKnownCanvas = None
menuWifiKnownSsids = []
current_known_ssid = ""

def known_wifi_ssids():
    """SSIDs of saved networks, highest priority first."""
    return [n.ssid for n in _wifi_call(wifi.saved, default=[])]

def is_wifi_network_available(ssid):
    """Check the last scan results for ``ssid`` without starting a new scan."""
    aps = _wifi_call(wifi.scan, rescan=False, default=[])
    return any(ap.ssid == ssid for ap in aps)

def remove_network_from_config(ssid):
    """Forget a saved network."""
    _wifi_call(wifi.forget, ssid)

def connect_to_known_network(ssid):
    """Connect to a saved network with its stored password."""
    try:
        wifi.connect(ssid)
        return True
    except Exception as e:
        print(f"[WiFi] connect to known network {ssid!r} failed: {e}")
        return False

def show_known_network_detail(ssid):
    """
    Show the known network detail interface for a specific network.
    
    Parameters:
    - ssid (str): The SSID of the network to show details for
    """
    global current_known_ssid
    current_known_ssid = ssid
    switchMenu(menuWifiKnownDetail)

def menuWifiKnownStart():
    """
    Initialize the known WiFi networks interface.
    """
    global menuWifiKnownCanvas, menuWifiKnownSsids

    if menuWifiKnownCanvas:
        menuWifiKnownCanvas.pack_forget()
        menuWifiKnownCanvas.destroy()
        menuWifiKnownCanvas = None

    menuWifiKnownSsids = []
    menuWifiKnownCanvas = VerticalScrolledFrame(
        menuWifiKnown,
        [language_key_dic["exit"], language_key_dic["wait_text"]],
        True,
        menuWifiKnownOnClick,
    )
    menuWifiKnownCanvas.pack(side=tk.BOTTOM, fill=tk.BOTH, expand=True)

    def worker():
        ssids = known_wifi_ssids()
        items = [language_key_dic["exit"]] + ssids

        def apply():
            global menuWifiKnownCanvas, menuWifiKnownSsids
            menuWifiKnownSsids = ssids
            if menuWifiKnownCanvas:
                menuWifiKnownCanvas.updateName(items)

        menuWifiKnown.after(0, apply)

    threading.Thread(target=worker, daemon=True).start()

def menuWifiKnownOnClick(index):
    """
    Handle clicks on the known WiFi networks items.
    """
    if index == 0:  
        if menuWifiKnownCanvas:
            menuWifiKnownCanvas.pack_forget()
            menuWifiKnownCanvas.destroy()
        
        switchMenu(menuWifiConnect)
    elif index - 1 < len(menuWifiKnownSsids):
        selected_ssid = menuWifiKnownSsids[index - 1]
        show_known_network_detail(selected_ssid)

setattr(menuWifiKnown, "switchMenuCallback", menuWifiKnownStart)
menuWifiKnown.grid(row=0, column=0, sticky="nsew")


# --------------------------------------------------------------------------------------------------
# Known WiFi Network Detail
# GUI frame for displaying known WiFi network detail and actions

menuWifiKnownDetail = tk.Frame(container, width=240, height=320)
menuWifiKnownDetailImage = ImageTk.PhotoImage(Image.open("logo.png"))
tk.Label(menuWifiKnownDetail, image=menuWifiKnownDetailImage).pack(side="top", anchor=tk.NW)

# Global variables for known network detail
menuWifiKnownDetailCanvas = None

def get_network_priority_from_config(ssid):
    """Return the autoconnect priority of a saved network, or None."""
    for net in _wifi_call(wifi.saved, default=[]):
        if net.ssid == ssid:
            return net.priority
    return None

def menuWifiKnownDetailStart():
    """
    Initialize the known WiFi network detail interface.
    """
    global menuWifiKnownDetailCanvas, current_known_ssid

    if menuWifiKnownDetailCanvas:
        menuWifiKnownDetailCanvas.pack_forget()
        menuWifiKnownDetailCanvas.destroy()
        menuWifiKnownDetailCanvas = None

    ssid = current_known_ssid
    menuWifiKnownDetailCanvas = VerticalScrolledFrame(
        menuWifiKnownDetail,
        [
            language_key_dic["exit"],
            f"{language_key_dic['wifi_ssid']}: {ssid}",
            language_key_dic["wait_text"],
            language_key_dic["connect"],
            language_key_dic["delete_network"],
        ],
        True,
        menuWifiKnownDetailOnClick,
    )
    menuWifiKnownDetailCanvas.pack(side=tk.BOTTOM, fill=tk.BOTH, expand=True)

    def worker():
        is_available = is_wifi_network_available(ssid)
        availability_text = "" if is_available else f" ({language_key_dic['no_signal']})"
        priority = get_network_priority_from_config(ssid)
        priority_text = (
            f"{language_key_dic['priority']}: {priority}"
            if priority is not None
            else f"{language_key_dic['priority']}: --"
        )
        detail_items = [
            language_key_dic["exit"],
            f"{language_key_dic['wifi_ssid']}: {ssid}{availability_text}",
            priority_text,
            language_key_dic["connect"],
            language_key_dic["delete_network"],
        ]

        def apply():
            if menuWifiKnownDetailCanvas:
                menuWifiKnownDetailCanvas.updateName(detail_items)

        menuWifiKnownDetail.after(0, apply)

    threading.Thread(target=worker, daemon=True).start()

def menuWifiKnownDetailOnClick(index):
    """
    Handle clicks on the known WiFi network detail items.
    """
    global current_known_ssid, editing_ssid
    
    if index == 0: 
        if menuWifiKnownDetailCanvas:
            menuWifiKnownDetailCanvas.pack_forget()
            menuWifiKnownDetailCanvas.destroy()
        
        switchMenu(menuWifiKnown)
    elif index == 2:  
        editing_ssid = current_known_ssid
        switchMenu(menuWifiEditPriority)
    elif index == 3:  
        # Run the connect operation in a background thread to avoid blocking the UI
        def _connect_worker(ssid):
            success = connect_to_known_network(ssid)

            # Prepare update on main thread
            def _update_ui():
                status_text = language_key_dic["wifi_connect_success"] if success else language_key_dic["connect_failed"]
                detail_items = [
                    language_key_dic["exit"],
                    f"{language_key_dic['wifi_ssid']}: {ssid}",
                    f"{language_key_dic['priority']}: --",
                    status_text,
                    language_key_dic["delete_network"]
                ]
                if menuWifiKnownDetailCanvas:
                    try:
                        menuWifiKnownDetailCanvas.updateName(detail_items)
                    except Exception:
                        pass

                if success:
                    menuWifiKnownDetail.after(2000, lambda: switchMenu(menuWifiKnown))

            try:
                menuWifiKnownDetail.after(0, _update_ui)
            except Exception:
                pass

        if menuWifiKnownDetailCanvas:
            connecting_text = language_key_dic.get("connecting_text", "Connecting...")
            detail_items = [
                language_key_dic["exit"],
                f"{language_key_dic['wifi_ssid']}: {current_known_ssid}",
                f"{language_key_dic['priority']}: --",
                connecting_text,
                language_key_dic["delete_network"]
            ]
            menuWifiKnownDetailCanvas.updateName(detail_items)

        threading.Thread(target=_connect_worker, args=(current_known_ssid,), daemon=True).start()
    elif index == 4:  
        remove_network_from_config(current_known_ssid)
        if menuWifiKnownDetailCanvas:
            menuWifiKnownDetailCanvas.pack_forget()
            menuWifiKnownDetailCanvas.destroy()
        switchMenu(menuWifiKnown)

setattr(menuWifiKnownDetail, "switchMenuCallback", menuWifiKnownDetailStart)
menuWifiKnownDetail.grid(row=0, column=0, sticky="nsew")




# --------------------------------------------------------------------------------------------------
# Edit Network Priority Interface
# GUI frame for editing network priority

menuWifiEditPriority = tk.Frame(container, width=240, height=320)

# Global variables for edit priority interface
priority_entry = None
priority_keyboard_frame = None
editing_ssid = None

def update_network_priority_in_config(ssid, new_priority):
    """Set the autoconnect priority of a saved network (-999..999)."""
    try:
        wifi.set_priority(ssid, int(new_priority))
        print(f"Successfully updated priority for network '{ssid}' to {new_priority}")
        return True
    except Exception as e:
        print(f"Error updating priority for network {ssid}: {e}")
        return False

def menuWifiEditPriorityStart():
    """
    Callback when switching to the edit priority interface.
    Initialize the priority editing interface.
    """
    global priority_entry, priority_keyboard_frame, editing_ssid
    
    clear_priority_edit_interface()
    
    priority_entry = tk.Entry(menuWifiEditPriority, font=('Noto Sans CJK SC', 12), justify='left')
    
    current_priority = get_network_priority_from_config(editing_ssid)
    if current_priority is not None:
        priority_entry.insert(0, str(current_priority))
    else:
        priority_entry.insert(0, "")
        
    priority_entry.pack(side=tk.TOP, fill=tk.X, padx=10, pady=10)
    
    priority_keyboard_frame = tk.Frame(menuWifiEditPriority)
    priority_keyboard_frame._is_keyboard = True 
    
    def on_key_press(key):
        global editing_ssid
        print(f"Priority key pressed: {key}")
        if key == 'ENTER':  
            new_priority = priority_entry.get()
            if new_priority.isdigit() and int(new_priority) <= wifi.PRIORITY_MAX:
                update_network_priority_in_config(editing_ssid, new_priority)
            clear_priority_edit_interface()
            switchMenu(menuWifiKnownDetail)
        elif key == 'EXIT': 
            clear_priority_edit_interface()
            switchMenu(menuWifiKnownDetail)
        elif key == 'DELETE':
            current_text = priority_entry.get()
            priority_entry.delete(0, tk.END)
            priority_entry.insert(0, current_text[:-1])
        elif key not in ['SHIFT', 'SH', 'Nex']:
            if key.isdigit():
                current_text = priority_entry.get()
                priority_entry.delete(0, tk.END)
                priority_entry.insert(0, current_text + key)
    
    virtual_keyboard = SimpleVirtualKeyboard(priority_keyboard_frame, callback=on_key_press, page="123")
    virtual_keyboard.pack(fill=tk.BOTH, expand=True)
    priority_keyboard_frame.pack(side=tk.BOTTOM, fill=tk.BOTH, expand=True, padx=5, pady=5)
    menuWifiEditPriority.after(100, lambda: virtual_keyboard.focus_set())

def clear_priority_edit_interface():
    """
    Clear all components in the priority edit interface.
    """
    global priority_entry, priority_keyboard_frame
    
    if priority_entry:
        priority_entry.pack_forget()
        priority_entry.destroy()
        priority_entry = None
    
    if priority_keyboard_frame:
        for child in priority_keyboard_frame.winfo_children():
            child.destroy()
        priority_keyboard_frame.pack_forget()
        priority_keyboard_frame.destroy()
        priority_keyboard_frame = None

setattr(menuWifiEditPriority, "switchMenuCallback", menuWifiEditPriorityStart)

def menuWifiEditPriorityKeyUp(event):
    for widget in menuWifiEditPriority.winfo_children():
        if isinstance(widget, tk.Frame) and hasattr(widget, '_is_keyboard'):
            for child in widget.winfo_children():
                if isinstance(child, SimpleVirtualKeyboard):
                    child.event_generate('<<Up>>')
                    return

def menuWifiEditPriorityKeyDown(event):
    for widget in menuWifiEditPriority.winfo_children():
        if isinstance(widget, tk.Frame) and hasattr(widget, '_is_keyboard'):
            for child in widget.winfo_children():
                if isinstance(child, SimpleVirtualKeyboard):
                    child.event_generate('<<Down>>')
                    return

def menuWifiEditPriorityKeyMiddle(event):
    for widget in menuWifiEditPriority.winfo_children():
        if isinstance(widget, tk.Frame) and hasattr(widget, '_is_keyboard'):
            for child in widget.winfo_children():
                if isinstance(child, SimpleVirtualKeyboard):
                    child.event_generate('<<Middle>>')
                    return

menuWifiEditPriority.bind("<<Up>>", menuWifiEditPriorityKeyUp)
menuWifiEditPriority.bind("<<Down>>", menuWifiEditPriorityKeyDown)
menuWifiEditPriority.bind("<<Middle>>", menuWifiEditPriorityKeyMiddle)
menuWifiEditPriority.grid(row=0, column=0, sticky="nsew")







# --------------------------------------------------------------------------------------------------
# WiFi Connection Interface
# GUI frame for connecting to a specific WiFi network

menuWifiConnectSpecific = tk.Frame(container, width=240, height=320)
menuWifiConnectSpecificImage = ImageTk.PhotoImage(Image.open("logo.png"))
tk.Label(menuWifiConnectSpecific, image=menuWifiConnectSpecificImage).pack(side="top", anchor=tk.NW)

# Variables for WiFi connection
current_wifi_ssid = ""
current_wifi_mac = ""

menuWifiConnectSpecificCanvas = None

def show_wifi_connect_interface(ssid, mac=""):
    """
    Show the WiFi connection interface for a specific network.
    """
    global current_wifi_ssid, current_wifi_mac
    current_wifi_ssid = ssid
    current_wifi_mac = mac
    switchMenu(menuWifiConnectSpecific)

def menuWifiConnectSpecificStart():
    """
    Initialize the WiFi connection interface with the selected network info.
    """
    clear_wifi_info_interface()
    
    wifi_info_items = [
        language_key_dic["exit"],  
        f"{language_key_dic['wifi_ssid']}: {current_wifi_ssid}",
        f"{language_key_dic['wifi_mac_address']}: {current_wifi_mac if current_wifi_mac else '--'}",
        language_key_dic["wifi_password"] 
    ]
    
    global menuWifiConnectSpecificCanvas
    menuWifiConnectSpecificCanvas = VerticalScrolledFrame(
        menuWifiConnectSpecific, 
        wifi_info_items, 
        True, 
        menuWifiConnectSpecificOnClick
    )
    menuWifiConnectSpecificCanvas.pack(side=tk.BOTTOM, fill=tk.BOTH, expand=True)

def menuWifiConnectSpecificOnClick(index):
    """
    Handle clicks on the WiFi connection info items.
    """
    if index == 0:  
        switchMenu(menuWifiNearby)
    elif index == 3:
        switchMenu(menuNewPasswordInterface)

def clear_wifi_info_interface():
    """
    Clear the WiFi info interface if it exists.
    """
    global menuWifiConnectSpecificCanvas
    
    if menuWifiConnectSpecificCanvas:
        menuWifiConnectSpecificCanvas.pack_forget()
        menuWifiConnectSpecificCanvas.destroy()
        menuWifiConnectSpecificCanvas = None

setattr(menuWifiConnectSpecific, "switchMenuCallback", menuWifiConnectSpecificStart)
menuWifiConnectSpecific.grid(row=0, column=0, sticky="nsew")





# --------------------------------------------------------------------------------------------------
# New Password Interface
# GUI frame for displaying virtual keyboard when password is clicked

menuNewPasswordInterface = tk.Frame(container, width=240, height=320)
#menuNewPasswordInterfaceImage = ImageTk.PhotoImage(Image.open("logo.png"))
#tk.Label(menuNewPasswordInterface, image=menuNewPasswordInterfaceImage).pack(side="top", anchor=tk.NW)

password_entry = None
keyboard_frame = None
current_wifi_password = ""

def menuNewPasswordInterfaceStart():
    """
    Callback when switching to the new password interface.
    Initialize the virtual keyboard.
    """
    global password_entry, keyboard_frame
    
    clear_new_password_interface()
    
    password_entry = tk.Entry(menuNewPasswordInterface, font=('Noto Sans CJK SC', 12), justify='left')
    password_entry.pack(side=tk.TOP, fill=tk.X, padx=10, pady=10)
    
    keyboard_frame = tk.Frame(menuNewPasswordInterface)
    keyboard_frame._is_keyboard = True  
    
    def on_key_press(key):
        global current_wifi_password
        print(f"Key pressed: {key}")
        if key == 'EXIT':
            clear_new_password_interface()
            switchMenu(menuWifiConnectSpecific)
        elif key == 'DELETE':
            current_text = password_entry.get()
            password_entry.delete(0, tk.END)
            password_entry.insert(0, current_text[:-1])
        elif key == 'ENTER':
            current_wifi_password = password_entry.get()
            clear_new_password_interface()
            switchMenu(menuWifiConnectSpecific)
            show_wifi_connection_status()
        elif key not in ['SHIFT', 'SH']:
            current_text = password_entry.get()
            password_entry.delete(0, tk.END)
            password_entry.insert(0, current_text + key)
    
    virtual_keyboard = SimpleVirtualKeyboard(keyboard_frame, callback=on_key_press)
    virtual_keyboard.pack(fill=tk.BOTH, expand=True)
    keyboard_frame.pack(side=tk.BOTTOM, fill=tk.BOTH, expand=True, padx=5, pady=5)
    menuNewPasswordInterface.after(100, lambda: virtual_keyboard.focus_set())

def show_wifi_connection_status():
    """
    Show WiFi connection status in the previous interface.
    """
    global current_wifi_ssid, current_wifi_password
    
    if menuWifiConnectSpecificCanvas:
        connecting_text = language_key_dic.get("connecting_text", "Connecting...")
        
        wifi_info_items = [
            language_key_dic["exit"],  
            f"{language_key_dic['wifi_ssid']}: {current_wifi_ssid}",
            f"{language_key_dic['wifi_mac_address']}: {current_wifi_mac if current_wifi_mac else '--'}",
            f"{language_key_dic['wifi_password']}: {'*' * len(current_wifi_password)}",
            connecting_text 
        ]
        menuWifiConnectSpecificCanvas.updateName(wifi_info_items)
    threading.Thread(target=connect_to_wifi_background, daemon=True).start()

def connect_to_wifi_background():
    """
    Connect to the selected WiFi network with the entered password in background.
    A newly added network gets the highest priority, like before.
    """
    global current_wifi_ssid, current_wifi_password

    password = current_wifi_password or None
    bssid = current_wifi_mac or None
    try:
        saved = _wifi_call(wifi.saved, default=[])
        priority = None
        if not any(n.ssid == current_wifi_ssid for n in saved):
            priority = min(wifi.PRIORITY_MAX, max([n.priority for n in saved] + [0]) + 1)
        wifi.connect(current_wifi_ssid, password, priority=priority, bssid=bssid)
        status_text = language_key_dic.get("connect_success", "Connection successful")
        success = True
    except WifiTimeoutError:
        status_text = language_key_dic.get("connect_timeout", "Connection timeout")
        success = False
    except (WifiAuthError, WifiConnectionFailed, WifiNotFoundError) as e:
        print(f"[WiFi] connect failed: {e}")
        status_text = language_key_dic.get("connect_failed", "Connection failed")
        success = False
    except Exception as e:
        print(f"[WiFi] connect error: {e}")
        status_text = f"{language_key_dic.get('connect_error', 'Connection error')}: {e}"
        success = False

    def update_status():
        if menuWifiConnectSpecificCanvas:
            wifi_info_items = [
                language_key_dic["exit"],
                f"{language_key_dic['wifi_ssid']}: {current_wifi_ssid}",
                f"{language_key_dic['wifi_mac_address']}: {current_wifi_mac if current_wifi_mac else '--'}",
                f"{language_key_dic['wifi_password']}: {'*' * len(current_wifi_password)}",
                status_text
            ]
            menuWifiConnectSpecificCanvas.updateName(wifi_info_items)
            if success:
                menuWifiConnectSpecific.after(3000, lambda: switchMenu(menuWifiNearby))

    menuWifiConnectSpecific.after(0, update_status)

def clear_new_password_interface():
    """
    Clear all components in the new password interface.
    """
    global password_entry, keyboard_frame
    
    if password_entry:
        password_entry.pack_forget()
        password_entry.destroy()
        password_entry = None
    
    if keyboard_frame:
        for child in keyboard_frame.winfo_children():
            child.destroy()
        keyboard_frame.pack_forget()
        keyboard_frame.destroy()
        keyboard_frame = None

setattr(menuNewPasswordInterface, "switchMenuCallback", menuNewPasswordInterfaceStart)

def menuNewPasswordInterfaceKeyUp(event):
    for widget in menuNewPasswordInterface.winfo_children():
        if isinstance(widget, tk.Frame) and hasattr(widget, '_is_keyboard'):
            for child in widget.winfo_children():
                if isinstance(child, SimpleVirtualKeyboard):
                    child.event_generate('<<Up>>')
                    return

def menuNewPasswordInterfaceKeyDown(event):
    for widget in menuNewPasswordInterface.winfo_children():
        if isinstance(widget, tk.Frame) and hasattr(widget, '_is_keyboard'):
            for child in widget.winfo_children():
                if isinstance(child, SimpleVirtualKeyboard):
                    child.event_generate('<<Down>>')
                    return

def menuNewPasswordInterfaceKeyMiddle(event):
    for widget in menuNewPasswordInterface.winfo_children():
        if isinstance(widget, tk.Frame) and hasattr(widget, '_is_keyboard'):
            for child in widget.winfo_children():
                if isinstance(child, SimpleVirtualKeyboard):
                    child.event_generate('<<Middle>>')
                    return

menuNewPasswordInterface.bind("<<Up>>", menuNewPasswordInterfaceKeyUp)
menuNewPasswordInterface.bind("<<Down>>", menuNewPasswordInterfaceKeyDown)
menuNewPasswordInterface.bind("<<Middle>>", menuNewPasswordInterfaceKeyMiddle)

menuNewPasswordInterface.grid(row=0, column=0, sticky="nsew")



# ----------------------------------------------------------------------------------------------------------
# Network Info 
# GUI frame for displaying network information, including a logo image and a list of options.

menuNetworkInfo = tk.Frame(container, width=240, height=320)
menuNetworkInfoImage = ImageTk.PhotoImage(Image.open("logo.png"))
tk.Label(menuNetworkInfo, image = menuNetworkInfoImage).pack(side = "top", anchor=tk.NW)

menuNetworkInfoMultiNames = [[
                                language_key_dic["exit"],
                                language_key_dic["usb_port_text"]+":",
                                language_key_dic["wireless_connection_text"]+":",
                                language_key_dic["wireless_hotspot_text"]+":",
                                language_key_dic["other_devices_text"]+":"
                            ]]

menuNetworkInfoNames = menuNetworkInfoMultiNames[0]

menuNetworkInfoEnable = False

usbResetFlag = False
usb_reset_lock = threading.Lock()

def resetUsbGadget():
    global usbResetFlag
    with usb_reset_lock:
        usbResetFlag = True

    try:
        # Determine release
        subprocess.run("echo > /sys/kernel/config/usb_gadget/g1/UDC", shell=True, check=True, timeout=5)
        time.sleep(1.5)
        # First UDC controller
        result = subprocess.run("ls /sys/class/udc | head -n 1", shell=True, capture_output=True, text=True, timeout=5)
        udc_driver = result.stdout.strip()
        if udc_driver:
            # Heavy new construction
            subprocess.run(f"echo {udc_driver} > /sys/kernel/config/usb_gadget/g1/UDC", shell=True, check=True, timeout=5)
    except Exception as e:
        print(f"Error: {e}")

    time.sleep(0.5)
    with usb_reset_lock:
        usbResetFlag = False

def menuNetworkInfoOnClick(index):
    if index == 0: #Exit
        menuNetworkInfoStop()
        switchMenu(menuMain)
    else:
        if index == 1:  #reset usb network
            try:
                thread = threading.Thread(target=resetUsbGadget)
                thread.start()
            except Exception as e:
                print(f"Error: {e}")

menuNetworkInfoCanvas = VerticalScrolledFrame(menuNetworkInfo, menuNetworkInfoNames, True, menuNetworkInfoOnClick)

menuNetworkInfoCanvas.pack(side =tk.TOP, fill=tk.BOTH, expand=tk.TRUE)
menuNetworkInfo.grid(row=0, column=0, sticky="nsew")


def menuNetworkInfoUpdate():
    """Update the IP addresses of different network interfaces and stores them in variables."""
    usbIP = ""
    wifiIP = ""
    apIP = ""
    otherIP = ""

    def _get_ipv4_addr_via_ip(ifname: str) -> str:
        """Return IPv4 address of interface via `ip`, or empty string."""
        try:
            r = subprocess.run(["ip", "-4", "-o", "addr", "show", "dev", ifname],
                               capture_output=True, text=True, timeout=2)
            if r.returncode != 0 or not r.stdout:
                return ""
            # format: "2: p2p0    inet 192.168.123.1/24 ..."
            for line in r.stdout.strip().splitlines():
                parts = line.split()
                if "inet" in parts:
                    ip_cidr = parts[parts.index("inet") + 1]
                    return ip_cidr.split("/")[0]
        except Exception:
            pass
        return ""

    for net in netifaces.interfaces():
        try:
            if net in ['lo', 'eth0', 'usb0', 'usb1']:
                pass
            elif net == "br0":
                usbIP = netifaces.ifaddresses(net)[netifaces.AF_INET][0]["addr"]
            elif net == "wlan0":
                wifiIP = netifaces.ifaddresses(net)[netifaces.AF_INET][0]["addr"]
            elif net == "p2p0":
                # NetworkManager 只在热点运行时给 p2p0 配 192.168.123.1，关掉后会移除
                ip = _get_ipv4_addr_via_ip("p2p0")
                if ip.startswith("192.168.123."):
                    apIP = ip
            else:
                otherIP = netifaces.ifaddresses(net)[netifaces.AF_INET][0]["addr"]
        except:
            pass 

    with usb_reset_lock:
        if usbResetFlag:
            menuNetworkInfoCanvas.buttons[1].configure(text =language_key_dic["usb_port_text"]+":Resetting...")
        else:
            menuNetworkInfoCanvas.buttons[1].configure(text = language_key_dic["usb_port_text"]+":" + usbIP)

    menuNetworkInfoCanvas.buttons[2].configure(text = language_key_dic["wireless_connection_text"]+":" + wifiIP)
    menuNetworkInfoCanvas.buttons[3].configure(text = language_key_dic["wireless_hotspot_text"]+":" + apIP)
    menuNetworkInfoCanvas.buttons[4].configure(text = language_key_dic["other_devices_text"]+":" + otherIP)
    

    if menuNetworkInfoEnable:
        menuNetworkInfo.after(1000, menuNetworkInfoUpdate)
    pass

def menuNetworkInfoStart():
    global menuNetworkInfoEnable
    menuNetworkInfoEnable = True
    menuNetworkInfo.after(0, menuNetworkInfoUpdate)

def menuNetworkInfoStop():
    global menuNetworkInfoEnable
    menuNetworkInfoEnable = False

setattr(menuNetworkInfo, "switchMenuCallback", menuNetworkInfoStart)



# -----------------------------------------------------------------------------------------------------
# System info
# GUI frame for displaying OS information, including a logo image and a list of options.

menuInfo = tk.Frame(container, width=240, height=320)
menuInfoImage = ImageTk.PhotoImage(Image.open("logo.png"))
tk.Label(menuInfo, image = menuInfoImage).pack(side = "top", anchor=tk.NW)

menuInfoHasUpdate = False

# get the OS version
with open('/opt/unihiker/Version') as f:
    version_name = f.read().splitlines()[0]

menuInfoMultiNames = [
    [
        language_key_dic["exit"],
        language_key_dic["os_ver"] + ": " + version_name,
        language_key_dic["sys_cpu"] + ": " + "20%",
        language_key_dic["sys_memory"] + ": " + "20%",
        language_key_dic["sys_hdd"] + ": " + "10G/16G",
        # 初始值动态填充（menuInfoUpdate() 会每秒更新）
        language_key_dic["sys_cpu_freq"] + ": " + "",
        language_key_dic["sys_ram_size"] + ": " + "512MB",
        language_key_dic["sys_hdd_size"] + ": " + "16GB",
        language_key_dic["sys_kernel_ver"] + ": " + "debian 12",
        # 初始值动态填充（不要硬编码 3.11.2；UI 运行在 3.11 但系统 python 可能是 pyenv 3.12）
        language_key_dic["sys_python_ver"] + ": " + "",
        language_key_dic["SKU"] + ": " + "DFR0706"
    ]
]

menuInfoNames = menuInfoMultiNames[0]

menuInfoEnable = False
menuInfoUpdateEnsure = False
menuInfoVersionTarget = None


def menuInfoOnClick(index):
    """
    Handles the click events of menuInfoCanvas buttons.

    Parameters:
    - index (int): The index of the clicked button.

    Returns:
        None
    """

    global menuInfoUpdateEnsure
    if index == 0: #Exit
        menuInfoStop()
        switchMenu(menuMain)
    elif index == 1:
        if menuInfoHasUpdate:
            if menuInfoUpdateEnsure:
                menuRunningConsole.delete('1.0','end')
                runCommand("rm -rf .unihikerUpdate; mkdir .unihikerUpdate && cd .unihikerUpdate && wget https://download3.dfrobot.com.cn/unihiker/update/unihiker_update.sh && wget https://download3.dfrobot.com.cn/unihiker/update/unihiker_update.sh.md5 && md5sum -c unihiker_update.sh.md5 && bash unihiker_update.sh || echo Download failed, please check network and try again ; cd .. ; rm -rf .unihikerUpdate", lambda data: (menuRunningConsole.insert('end', data), menuRunningConsole.yview_moveto(1.0)))
                switchMenu(menuRunning)
                menuInfoUpdateEnsure = False
            else:
                menuInfoCanvas.buttons[1].configure(text = language_key_dic["confirm_update"] +str(menuInfoVersionTarget)) ## confirm_update_text = "确认更新至:"
                menuInfoUpdateEnsure = True

            
menuInfoCanvas = VerticalScrolledFrame(menuInfo, menuInfoNames, True, menuInfoOnClick)

menuInfoCanvas.pack(side =tk.TOP, fill=tk.BOTH, expand=tk.TRUE)
menuInfo.grid(row=0, column=0, sticky="nsew")

def get_capacity_band(total_bytes):
    """
    Returns the capacity tier based on the given total bytes.

    :param total_bytes: Total disk capacity (in bytes)
    :return: Capacity tier (e.g., "16GB", "32GB", etc.)
    """

    capacity_gb = total_bytes / (1024 ** 3)
    
    if capacity_gb < 16:
        return "16GB"
    elif capacity_gb < 32:
        return "32GB"
    elif capacity_gb < 64:
        return "64GB"
    elif capacity_gb < 128:
        return "128GB"
    return ""

def get_sys_python_ver():
    """
    Retrieves the **system default Python version managed by pyenv** (pyenv global),
    NOT the interpreter running PyboardUI itself.
    Returns:
        str: pyenv global version (e.g. "3.12.7"), or "" if unknown.
    """
    try:
        # We only want "pyenv global" version.
        # Prefer reading $PYENV_ROOT/version directly: it is the canonical source and does not
        # depend on shell init files or shims.
        import os
        import re

        candidates = []
        pyenv_root = os.environ.get("PYENV_ROOT") or "/root/.pyenv"
        pyenv_version_file = os.path.join(pyenv_root, "version")

        # If pyenv global is set, use the version string directly (fast and accurate).
        if os.path.exists(pyenv_version_file):
            try:
                pyenv_ver = open(pyenv_version_file, "r").read().strip()
            except Exception:
                pyenv_ver = ""
            if pyenv_ver:
                # pyenv can store e.g. "3.12.7", or "3.12.7/envs/foo"
                pyenv_ver_clean = pyenv_ver.split()[0].split("/", 1)[0].strip()
                if pyenv_ver_clean:
                    if pyenv_ver_clean != "system":
                        return pyenv_ver_clean
                    # pyenv global == system: return system python version (Debian default)
                    # Prefer querying python3.11 explicitly; fallback to current interpreter.
                    try:
                        r = subprocess.run(["python3.11", "-V"], capture_output=True, text=True, timeout=2)
                        out = ((r.stdout or "") + (r.stderr or "")).strip()
                        m2 = re.search(r"\bPython\s+([0-9]+(?:\.[0-9]+){1,2})\b", out, re.IGNORECASE)
                        if m2:
                            return m2.group(1)
                    except Exception:
                        pass
                    return sys.version.split()[0]

        # Fallback: try resolving the pyenv-managed interpreter and parse `-V`.
        # This covers edge cases where version file is missing or non-standard.
        candidates.extend([
            os.path.join(pyenv_root, "shims", "python"),
            os.path.join(pyenv_root, "versions", "3.12.7", "bin", "python"),
            os.path.join(pyenv_root, "versions", "3.12.7", "bin", "python3.12"),
        ])

        version_output = ""
        for python_path in [p for p in candidates if p]:
            try:
                # Use no-shell invocation for safety; capture both stdout/stderr.
                r = subprocess.run([python_path, "-V"], capture_output=True, text=True, timeout=2)
                out = (r.stdout or "") + (r.stderr or "")
                out = out.strip()
                if out:
                    version_output = out
                    break
            except Exception:
                continue

        # Parse "Python X.Y.Z" from anywhere in output
        m = re.search(r"\bPython\s+([0-9]+(?:\.[0-9]+){1,2})\b", version_output, re.IGNORECASE)
        if m:
            return m.group(1)

        # Unknown (do NOT fall back to PyboardUI's own python version)
        return ""
    
    except subprocess.CalledProcessError as e:
        return ""
    
    except FileNotFoundError:
        return ""

def get_sys_python_exec() -> str:
    """
    Return the python executable path corresponding to pyenv global (menu 7).
    - If pyenv global is X.Y.Z: return /root/.pyenv/versions/X.Y.Z/bin/python (or python3*)
    - If pyenv global is system: return /usr/bin/python3.11 (fallback to python3.11)
    """
    import os

    pyenv_root = os.environ.get("PYENV_ROOT") or "/root/.pyenv"
    pyenv_version_file = os.path.join(pyenv_root, "version")
    pyenv_ver_clean = ""
    try:
        if os.path.exists(pyenv_version_file):
            pyenv_ver = open(pyenv_version_file, "r").read().strip()
            pyenv_ver_clean = pyenv_ver.split()[0].split("/", 1)[0].strip()
    except Exception:
        pyenv_ver_clean = ""

    # pyenv global = system
    if not pyenv_ver_clean or pyenv_ver_clean == "system":
        for p in ["/usr/bin/python3.11", "python3.11", "/usr/bin/python3", "python3", "python"]:
            if p.startswith("/") and os.path.exists(p) and os.access(p, os.X_OK):
                return p
            if not p.startswith("/"):
                return p
        return "python"

    # pyenv global = specific version
    vbin = os.path.join(pyenv_root, "versions", pyenv_ver_clean, "bin")
    candidates = [
        os.path.join(vbin, "python"),
        os.path.join(vbin, "python3"),
        os.path.join(vbin, "python3.12"),
    ]
    for p in candidates:
        if os.path.exists(p) and os.access(p, os.X_OK):
            return p
    # fallback to shim / PATH
    shim = os.path.join(pyenv_root, "shims", "python")
    if os.path.exists(shim) and os.access(shim, os.X_OK):
        return shim
    return "python"

# RK3308 规格书标称主频。cpufreq 读到的是当时的调频档位，不拿来显示。
SYS_CPU_FREQ = "1.2GHz"

def menuInfoInitStatic():
    menuInfoCanvas.buttons[5].configure(text = language_key_dic["sys_cpu_freq"] + ": " + SYS_CPU_FREQ)
    menuInfoCanvas.buttons[7].configure(text = language_key_dic["sys_hdd_size"] + ": " + str(get_capacity_band(psutil.disk_usage('/').total)))
    
    

def menuInfoUpdate():
    if not menuInfoUpdateEnsure:
        if menuInfoHasUpdate:
            menuInfoCanvas.buttons[1].configure(text = language_key_dic["os_ver"] +": "+ version_name +" "+ language_key_dic["please_update"])
        else:
            menuInfoCanvas.buttons[1].configure(text = language_key_dic["os_ver"] +": "+ version_name)
            menuInfoCanvas.buttons[6].configure(text = language_key_dic["sys_ram_size"] + ": " + "512MB")
            menuInfoCanvas.buttons[8].configure(text = language_key_dic["sys_kernel_ver"] + ": " + "debian 12")
            menuInfoCanvas.buttons[10].configure(text = language_key_dic["SKU"] + ": " + "DFR0706")
    menuInfoCanvas.buttons[2].configure(text = language_key_dic["sys_cpu"] +": "+ str(psutil.cpu_percent()) + "%")
    menuInfoCanvas.buttons[3].configure(text = language_key_dic["sys_memory"] +": "+ str(psutil.virtual_memory().percent) + "%")
    menuInfoCanvas.buttons[4].configure(text = language_key_dic["sys_hdd"] +": "+ str(psutil.disk_usage('/').percent) + "%")
    menuInfoCanvas.buttons[9].configure(text = language_key_dic["sys_python_ver"] + ": " + str(get_sys_python_ver()))
        
    if menuInfoEnable:
        menuInfo.after(1000, menuInfoUpdate)
    pass


def checkUpdate():
    """
    Checks for updates and updates menuInfoHasUpdate and menuInfoVersionTarget accordingly.

    Raises:
        Exception: If fails to connect to server.

    """
    global version_name
    global menuInfoVersionTarget
    with open('/opt/unihiker/Version') as f:
        version_name = f.read().splitlines()[0]
    try:
        versionUpdateJson = urllib2.urlopen("https://download3.dfrobot.com.cn/unihiker/VersionUpdate.json").read()
        versionUpdate = json.loads(versionUpdateJson)

        if "latestVersion" in versionUpdate and "specialCase" in versionUpdate:
            with open('VersionUpdate.json', 'wb') as file:
                file.write(versionUpdateJson)
            os.sync()
    except Exception:
        with open('VersionUpdate.json', 'r') as file:
            versionUpdate = json.load(file) # load from file

    if "-" in version_name[1:]:
        version_current, channel = version_name[1:].split("-")
    else:
        version_current = version_name[1:]
        channel = "standard"

    if channel in versionUpdate["latestVersion"]:
        menuInfoVersionTarget = versionUpdate["latestVersion"][channel]["updateToVersion"]
    else:
        menuInfoVersionTarget = versionUpdate["latestVersion"]["standard"]["updateToVersion"]

    version_target, channelTarget = menuInfoVersionTarget[1:].split("-")

    global menuInfoHasUpdate
    if  version.parse(version_current) <  version.parse(version_target):
        menuInfoHasUpdate = True
    else:
        menuInfoHasUpdate = False


def menuInfoStart():
    global menuInfoEnable
    global menuInfoUpdateEnsure
    menuInfoEnable = True
    menuInfoUpdateEnsure = False
    menuInfoVersionThread = threading.Thread(target=checkUpdate, daemon=True)
    menuInfoVersionThread.start()
    menuInfo.after(0, menuInfoUpdate)

def menuInfoStop():
    global menuInfoEnable
    menuInfoEnable = False

setattr(menuInfo, "switchMenuCallback", menuInfoStart)


# --------------------------------------------------------------------------------------------------
# Hotspot
# GUI frame for displaying hotmode mode, including a logo image and a list of options.

menuWifiAP = tk.Frame(container, width=240, height=320)
menuWifiAPImage = ImageTk.PhotoImage(Image.open("logo.png"))
tk.Label(menuWifiAP, image = menuWifiAPImage).pack(side = "top", anchor=tk.NW)


def wifiProtoToSTR(proto):
    """
    Convert the wifi encryption method for easy display.

    Parameters:
    - proto (string): wifi proto

    Returns:
        WPA or WPA2 or original value.
    """
    if proto=="wpa":
        return "WPA"
    elif proto=="rsn":
        return "WPA2"
    elif proto=="wpa rsn":
        return "WPA/WPA2"
    else:
        return proto

menuWifiAPMultiNames = [[
                            language_key_dic["exit"], 
                            language_key_dic["hotspot_disabled"],
                            language_key_dic["hotspot_SSID"], 
                            language_key_dic["hotspot_PASS"],
                            language_key_dic["hotspot_mode"]+": "+wifiProtoToSTR(config["apProto"])
                        ]]

menuWifiAPNames = menuWifiAPMultiNames[0]

menuWifiAPThread :threading.Thread = None

menuWifiAPActive = "inactive\n"

# GUI 的加密方式名 -> unihiker_m10_network.hotspot 的 security
_AP_SECURITY = {"wpa": "wpa", "wpa rsn": "wpa-wpa2", "rsn": "wpa2"}

def _is_hotspot_active() -> bool:
    """Whether the NetworkManager hotspot on p2p0 is running."""
    return bool(_wifi_call(hotspot.is_active, default=False))

def menuWifiAPOnClick(index):
    """
    Function to handle button clicks in the Wi-Fi Access Point menu.

    Parameters:
    - index (int): Index of the button that was clicked.

    Returns:
        None.
    """
    global menuWifiAPThread
    global menuWifiAPResult

    def checkWifiAPThread():
        """
        Helper function to check if the menuWifiAPStartThreadLoop or menuWifiAPStopThreadLoop thread is still running.

        Returns:
            None.
        """
        global menuWifiAPActive
        global menuWifiAPThread
        global menuWifiAPResult
        if menuWifiAPThread.is_alive():
            menuWifiAP.after(100, checkWifiAPThread)
        else:
            # Use globals lookup to avoid any Python scoping surprises in nested functions
            result_text = globals().get("menuWifiAPResult", "")
            if menuWifiAPActive == "inactive\n":
                # Thread finished; only mark enabled if hotspot really came up
                if result_text == "" and _is_hotspot_active():
                    menuWifiAPActive = "active\n"
                    menuWifiAPCanvas.buttons[1].configure(text = language_key_dic["hotspot_enabled"])
                    menuWifiAPCanvas.buttons[2].configure(text = language_key_dic["hotspot_SSID"] + ": " +str(config["apName"]))
                    menuWifiAPCanvas.buttons[3].configure(text = language_key_dic["hotspot_PASS"] + ": " +str(config["apPassword"]))
                    config["ap"] = True
                else:
                    if result_text == "":
                        globals()["menuWifiAPResult"] = "Hotspot start verification failed"
                    menuWifiAPCanvas.buttons[1].configure(text = language_key_dic["hotspot_disabled"])
                    config["ap"] = False
                
            else:
                menuWifiAPActive = "inactive\n"
                menuWifiAPCanvas.buttons[1].configure(text = language_key_dic["hotspot_disabled"])
                config["ap"] = False
            configSave()
            menuWifiAPThread = None

    if index == 0: # Exit
        switchMenu(menuMain)
    elif index == 1:
        if menuWifiAPThread is None:
            if menuWifiAPActive == "inactive\n":
                menuWifiAPCanvas.buttons[1].configure(text = language_key_dic["hotspot_enabling"])
                # 初始化结果，避免 checkWifiAPThread 里 UnboundLocalError
                globals()["menuWifiAPResult"] = ""
                menuWifiAPThread = threading.Thread(target=menuWifiAPStartThreadLoop, daemon=True)
            else:
                menuWifiAPCanvas.buttons[1].configure(text = language_key_dic["hotspot_disabling"])
                menuWifiAPCanvas.buttons[2].configure(text = language_key_dic["hotspot_SSID"] + ": ")
                menuWifiAPCanvas.buttons[3].configure(text = language_key_dic["hotspot_PASS"] + ": ")
                globals()["menuWifiAPResult"] = ""
                menuWifiAPThread = threading.Thread(target=menuWifiAPStopThreadLoop, daemon=True)
            menuWifiAPThread.start()
            menuWifiAP.after(100, checkWifiAPThread)
    elif index == 4: # Security Protocol
        #If the hotspot is turned on, turn it off first.
        if config["ap"] == True:
            _wifi_call(hotspot.stop)
            config["ap"] = False

        if config["apProto"] == "rsn":
            config["apProto"] = "wpa"
            config["apPairwise"] = "tkip" 
            config["apName"] = "PB" + str(random.randint(100000,999999)) # name of access point
            config["apPassword"] = str(random.randint(10000000,99999999)) # password for access point
        elif config["apProto"] == "wpa":
            config["apProto"] = "wpa rsn"
            config["apPairwise"] = "tkip ccmp" 
            config["apName"] = "WR" + str(random.randint(100000,999999)) # name of access point
            config["apPassword"] = str(random.randint(10000000,99999999)) # password for access point
        elif config["apProto"] == "wpa rsn":
            config["apProto"] = "rsn"
            config["apPairwise"] = "ccmp" 
            config["apName"] = "UH" + str(random.randint(100000,999999)) # name of access point
            config["apPassword"] = str(random.randint(10000000,99999999)) # password for access point

        configSave()
        print(config["apProto"])
        time.sleep(1)
        print("language select, reboot")
        os.system("sudo reboot")

menuWifiAPCanvas = VerticalScrolledFrame(menuWifiAP, menuWifiAPNames, True, menuWifiAPOnClick)

def menuWifiAPStartThreadLoop():
    """
    Start the hotspot on p2p0 through NetworkManager with the name, password
    and security from config.cfg. wlan0 keeps its current connection.
    """
    global menuWifiAPResult
    try:
        hotspot.configure(
            ssid=config["apName"],
            password=config["apPassword"],
            security=_AP_SECURITY.get(config["apProto"], "wpa2"),
        )
        hotspot.start()
        menuWifiAPResult = ""
        print("AP started successfully on p2p0")
    except Exception as e:
        print(f"Error starting hotspot: {e}")
        menuWifiAPResult = str(e)

def menuWifiAPStopThreadLoop():
    """Stop the hotspot without touching the wlan0 connection."""
    global menuWifiAPResult
    try:
        hotspot.stop()
        menuWifiAPResult = ""
    except Exception as e:
        print(f"Error stopping AP: {e}")
        menuWifiAPResult = str(e)

menuWifiAPCanvas.pack(side =tk.TOP, fill=tk.BOTH, expand=tk.TRUE)
menuWifiAP.grid(row=0, column=0, sticky="nsew")

print("config[ap]=",config["ap"])
if config["ap"] == True:
    menuWifiAPOnClick(1)


def stopCommandTerm():
    command = 'bash -c \'list_descendants () {   local children=$(ps -o pid= --ppid "$1");    for pid in $children;   do     list_descendants "$pid";   done;    echo "$children"; } && kill $(list_descendants ' + str(pythonProcess.pid) + ')\''
    subprocess.Popen(command, shell=True)

# -----------------------------------------------------------------------------------------------
# Calibrate touch screen
# GUI frame for displaying calibrate touch screen

menuCalibrate = ttk.Frame(container, width=240, height=320)
menuCalibrateImage = ImageTk.PhotoImage(Image.open("logo.png"))
menuCalibrateLabel = tk.Label(menuCalibrate, image = menuSelectImage)
menuCalibrateLabel.pack(side = "top", anchor=tk.NW)

def menuCalibrateCallback(event):
    """
    This function is called when the '<<Middle>>' event occurs on the 'menuCalibrate' object.
    It stops the command terminal, switches the menu to 'menuMain', and prints 'stop' to the console.
    """
    print("stop")
    stopCommandTerm()
    switchMenu(menuMain)

menuCalibrate.bind("<<Middle>>", menuCalibrateCallback)
menuCalibrate.grid(row=0, column=0, sticky="nsew")

def menuCalibrateStart():
    """
    This function starts the 'ts_calibrate' command, waits 0.5 seconds, and then calls 'checkCalibrationProcess' function.
    """
    runCommand("sleep 0.5 && ts_calibrate")
    time.sleep(2)
    if pythonProcess is not None: 
        menuCalibrate.after(100, checkCalibrationProcess )
    else:
        print("Error: Failed to start the calibration process")

def checkCalibrationProcess():
    """
    This function checks if 'pythonProcess' is still running. If it is, it calls itself after 100ms.
    If it is not, it waits for 0.5 seconds and then restarts the lightdm service.
    """
    global pythonProcess
    if pythonProcess is None:
        print("WARNING: Calibration process not initialized")
        return
    if pythonProcess.poll() is None:
        menuCalibrate.after(100, checkCalibrationProcess )
    else:
        time.sleep(2)
        print("systemctl restart PyboardUI")
        runCommand("systemctl restart PyboardUI")
        pythonProcess = None  

setattr(menuCalibrate, "switchMenuCallback", menuCalibrateStart)


# --------------------------------------------------------------------------------------------------
# First-boot wait（firstRun 未完成时占屏，避免语言页抢重启）
menuFirstSetup = tk.Frame(container, width=240, height=320)
menuFirstSetupImage = ImageTk.PhotoImage(Image.open("logo.png"))
tk.Label(menuFirstSetup, image=menuFirstSetupImage).pack(side="top", anchor=tk.NW)
menuFirstSetupTip = ttk.Label(
    menuFirstSetup,
    text="Setting up…\nPlease wait",
    font=("DejaVu Sans", 11, "bold"),
    foreground="#bbb",
    justify=tk.CENTER,
)
menuFirstSetupTip.pack(side="top", expand=True)
menuFirstSetup.grid(row=0, column=0, sticky="nsew")

# --------------------------------------------------------------------------------------------------
# Language
# GUI frame for switching language

menuLanguage = tk.Frame(container, width=240, height=320)
menuLanguageImage = ImageTk.PhotoImage(Image.open("logo.png"))
menuLanguageLabel = tk.Label(menuLanguage, image = menuLanguageImage)
menuLanguageLabel.pack(side = "top", anchor=tk.NW)

menuLanguageContainer = tk.Frame(menuLanguage)
menuLanguageContainer.pack(side="top", fill="both", expand=True)
menuLanguageContainer.grid_rowconfigure(0, weight=1)
menuLanguageContainer.grid_columnconfigure(0, weight=1)

menuLanguagePath: pathlib.Path = pathlib.Path(locale_lang_dir)


def get_language_titles(file_name):
    """
    Reads the given JSON file located in the directory specified by 'locale_lang_dir' and returns the value of the "title"
    key in the JSON file, if it exists.

    parameters:
    - file_name (str): The name of the JSON file to be read.

    Returns:
        str: The value of the "title" key in the JSON file, or an empty string if the key is not present or an error occurs.
    """
    language_title=''
    with open(locale_lang_dir + file_name, 'r') as f:
        try:
            data = json.load(f)
            language_title = data.get("title")
        except json.JSONDecodeError as e:
            print(f"Error processing {file_name}: {e}")
    return(language_title)

filenames_list = [] #Stores the file name read from the folder

def showLangList():
    """
    Reads each JSON file in the directory specified by 'menuLanguagePath' and extracts the value of the "title"
    key from each file. Returns a list of the extracted titles.

    Returns:
        list of str: A list of the language titles extracted from the JSON files.

    """
    """
    For Example:
        filenames_list=["zh-cn.json","en.json"]
        title_list=["English","简体中文"]
    """
    global filenames_list
    title_list = [] 
    filenames_list.clear()
    for lang in os.listdir(menuLanguagePath):
        if os.path.isfile(os.path.join(menuLanguagePath, lang)):
            #Filter out default.json
            if not lang == "default.json":
                filenames_list.append(lang)
                title_list.append(get_language_titles(lang))
    return(title_list)


menuLanguageFile: pathlib.Path = showLangList()
menuLanguageCanvas: List[VerticalScrolledFrame] = []


def menuLanguageCallback(index):
    """
    Callback function for the language selection menu. Updates the system language and config file according to the selected language.

    Parameters:
    - index (int): The index of the selected language in the filenames list.

    Returns:
        None
    """
    """
    For Example:
        filenames_list=["zh-cn.json","en.json"]
        title_list=["English","简体中文"]
    """
    global filenames_list
    if index == 0:  # Exit
        switchMenu(menuMain)
    else:
        # Get the file name from the language_list according to the index in filenames[index]
        # The first term is exit, so minus 1
        config["language"] = filenames_list[index - 1]

        # if zh-cn.json file has the key OS_language key in it, change OS language to Chinese
        if config["language"] == 'zh-cn.json':
            os.environ['LANGUAGE'] = 'zh_CN.UTF-8'
            os.environ['LC_ALL'] = 'zh_CN.UTF-8'
            subprocess.Popen(['sudo', 'update-locale', 'LANG=zh_CN.UTF-8'])
                    
        # otherwise change OS language to English
        else:
            os.environ['LANGUAGE'] = 'en_US.UTF-8'
            os.environ['LC_ALL'] = 'en_US.UTF-8'
            subprocess.Popen(['sudo', 'update-locale', 'LANG=en_US.UTF-8'])
        # 语言默认源：中文→阿里，英文→官方（用户之后仍可在系统设置里改）
        try:
            mid = mirror_sources.default_mirror_for_language(config["language"])
            config["apt_mirror"] = mid
            config["pip_mirror"] = mid
            mirror_sources.apply_mirrors(mid, mid, do_apt_update=mirror_sources.is_online())
        except Exception as e:
            print("apply language default mirrors failed:", e)
        time.sleep(0.5)
        # update the language key in config.cfg according to the incoming file name
        configSave()
        time.sleep(0.5)
        # 语言重启仅用户选择触发；firstRun 未完成时禁止 reboot，以免打断 GD32/machine-id
        if not _first_run_done():
            print("language saved; firstRun not done — skip reboot, wait for setup")
            switchMenu(menuFirstSetup)
            window.after(1000, _wait_first_run_then_home)
            return
        print("language select, reboot")
        os.system("sudo reboot")
            
    menuLanguageStart()

def menuLanguageAddMenu():
    """
    Adds the language selection menu to the current menu. The list of languages is obtained using the showLangList() function.
    The function creates a new VerticalScrolledFrame widget to contain the language selection list, binds the scrolling events
    to the arrow keys on the menuLanguage widget, and appends the new widget to the menuLanguageCanvas list.

    Returns:
        None
    """
    langNames = showLangList()
    menuLanguageNames = [language_key_dic["exit"]] + langNames

    menuLanguageCanvas.append(VerticalScrolledFrame(menuLanguageContainer, menuLanguageNames, False, menuLanguageCallback))
    menuLanguageCanvas[-1].grid(row=0, column=0, sticky="nsew")
    menuLanguage.bind('<<Up>>', lambda event: menuLanguageCanvas[-1].event_generate('<<UpInside>>'))
    menuLanguage.bind('<<Down>>', lambda event:  menuLanguageCanvas[-1].event_generate('<<DownInside>>'))
    menuLanguage.bind('<<Middle>>', lambda event:  menuLanguageCanvas[-1].event_generate('<<MiddleInside>>'))

menuLanguageAddMenu()

def menuLanguageStart():
    langNames = showLangList()
    menuLanguageNames = [language_key_dic["exit"]] + langNames
    menuLanguageCanvas[-1].updateName(menuLanguageNames)

setattr(menuLanguage, "switchMenuCallback", menuLanguageStart)

menuLanguage.grid(row=0, column=0, sticky="nsew")

# 首次语言/欢迎跳转必须在全部菜单 Frame 创建并 grid 之后（见文件末尾）。
# 若在这里 switchMenu，后面再 grid 的系统设置/源选择会盖住语言页。

window.bind("<Up>", lambda event: currentMenu.event_generate('<<Up>>'))
window.bind("<Down>", lambda event: currentMenu.event_generate('<<Down>>'))
window.bind("<Return>", lambda event: currentMenu.event_generate('<<Middle>>'))

# 板载 A/B 与外接键盘：经 X 收到 keysym a/b（需 udev ID_INPUT_KEYBOARD + libinput）。
# 长按连发在 Tk 内用 after 实现；焦点在其它窗口（如 Snake）时本窗口收不到 KeyPress，不会抢键。
_ab_repeat_after_ms = 400
_ab_repeat_every_ms = 100
_ab_held = {"a": False, "b": False}
_ab_repeat_jobs = {"a": None, "b": None}


def _ab_cancel_repeat(key):
    job = _ab_repeat_jobs.get(key)
    if job is not None:
        try:
            window.after_cancel(job)
        except (tk.TclError, ValueError):
            pass
        _ab_repeat_jobs[key] = None


def _ab_menu_fire(direction):
    menu = currentMenu
    if menu is None:
        return
    try:
        menu.event_generate(f"<<{direction}>>")
    except tk.TclError:
        pass


def _ab_on_press(key, direction):
    # 示例（Snake）在跑时若焦点仍误在 UI，不要当菜单键；再让一次焦点给 pygame
    if _user_code_running():
        _debug_ab_key(f"press {key} ignored (user code running)")
        yield_fn = globals().get("_yield_keyboard_to_clients")
        if yield_fn:
            yield_fn()
        return "break"
    _debug_ab_key(f"press {key} -> {direction}")
    if _ab_held[key]:
        # 忽略 X/内核 autorepeat 的额外 KeyPress，改由软件节拍连发
        return "break"
    _ab_held[key] = True
    _ab_menu_fire(direction)

    def _tick():
        if not _ab_held[key]:
            return
        _ab_menu_fire(direction)
        _ab_repeat_jobs[key] = window.after(_ab_repeat_every_ms, _tick)

    _ab_repeat_jobs[key] = window.after(_ab_repeat_after_ms, _tick)
    return "break"


def _ab_on_release(key):
    _debug_ab_key(f"release {key}")
    _ab_held[key] = False
    _ab_cancel_repeat(key)
    return "break"


# bind_all：焦点在子控件上时也能收到；仍要求本应用持有 X 焦点（见 _ensure_menu_keyboard_focus）。
window.bind_all("<KeyPress-a>", lambda e: _ab_on_press("a", "Up"))
window.bind_all("<KeyRelease-a>", lambda e: _ab_on_release("a"))
window.bind_all("<KeyPress-b>", lambda e: _ab_on_press("b", "Down"))
window.bind_all("<KeyRelease-b>", lambda e: _ab_on_release("b"))
window.bind_all("<KeyPress-A>", lambda e: _ab_on_press("a", "Up"))
window.bind_all("<KeyRelease-A>", lambda e: _ab_on_release("a"))
window.bind_all("<KeyPress-B>", lambda e: _ab_on_press("b", "Down"))
window.bind_all("<KeyRelease-B>", lambda e: _ab_on_release("b"))

buttonHomeDev = GPIO(32, "in") #Home key
buttonHomeLast = True


def _menu_event(name):
    """从后台线程切回 Tk 主线程再投递虚拟键，避免跨线程 event_generate。"""
    menu = currentMenu
    if menu is None:
        return
    try:
        window.after(0, lambda m=menu, n=name: m.event_generate(n))
    except tk.TclError:
        pass


def loop():
    """
    The main loop of the program that continuously monitors the button and performs actions based on the button press.
    
    The loop continuously checks the state of the home button and performs actions based on the button's press. If the 
    button is pressed and released, the current menu generates a <<Middle>> event. If the button is held down for 3 
    seconds, the current menu generates a <<MiddleLong>> event. If the button is held down for 30 seconds, the loop 
    terminates all running Python processes except for the main process and Jupyter notebook processes. The loop also 
    restarts any running Jupyter notebooks to free up resources.
    
    Parameters:
    - None
        
    Returns:
        None
    """
    counter = 0
    while True:
        global buttonHomeLast
        global currentMenu
        global firstMenu

        buttonHome = buttonHomeDev.read()

        if not buttonHome and buttonHomeLast:
            firstMenu = currentMenu
            _menu_event("<<Middle>>")
            counter = 1
        elif buttonHome and not buttonHomeLast:
            pass
        else:
            pass
        
        if buttonHome:
            counter = 0
        else:
            counter += 1
            if counter == 3:
                if firstMenu == currentMenu:
                    _menu_event("<<MiddleLong>>")
            elif counter == 30:
                command = "for pid in $(ps axjf | grep python | grep -v '/usr/bin/python3 startServer.py' | grep -v '/usr/bin/python3 /usr/local/bin/jupyter-notebook' | grep -v 'grep python' | grep -v 'python3 pyboardgui.py' | grep -v '/usr/bin/python3 -m ipykernel_launcher' | awk '{print $3}'); do pkill -9 -g $pid; done"
                subprocess.Popen(command, shell=True)

                def get_process_id(name):
                    child = subprocess.Popen(['pgrep', '-f', name], stdout=subprocess.PIPE, shell=False)
                    response = child.communicate()[0]
                    return [int(pid) for pid in response.split()]

                ''' 
                def get_running_notebooks(host, port):
                    # find which kernel corresponds to which notebook
                    # by querying the notebook server api for sessions
                    sessions_url = posixpath.join('http://%s:%d' % (host, port), 'api', 'kernels')
                    response = urllib2.urlopen(sessions_url).read()
                    res = json.loads(response)
                    return res

                def restart_notebooks(host, port, notebookID):
                    # find which kernel corresponds to which notebook
                    # by querying the notebook server api for sessions
                    print("Another jupyter notebook is running. System will restart that kernel.")
                    time.sleep(0.05)
                    notebooks = get_running_notebooks(host, port)
                    execution_state = [value['execution_state'] for value in notebooks if value['id'] == notebookID]
                    # print(execution_state)
                    if('busy' in execution_state):
                        sessions_url = posixpath.join('http://%s:%d' % (host, port), 'api', 'kernels','%s' % (notebookID), 'interrupt')
                    # print(sessions_url)
                        request = urllib2.Request(sessions_url)
                        request.get_method = lambda: 'POST' # or 'DELETE'
                        response = urllib2.urlopen(request)
                        time.sleep(0.05)
                    sessions_url = posixpath.join('http://%s:%d' % (host, port), 'api', 'kernels','%s' % (notebookID), 'restart')
                    # print(sessions_url)
                    request = urllib2.Request(sessions_url)
                    request.get_method = lambda: 'POST' # or 'DELETE'
                    response = urllib2.urlopen(request)

                notebooks = get_running_notebooks('localhost', 8888) # get notebook's kernel_id
                notebookIDs = [get_process_id(notebook["id"]) for notebook in notebooks] # get notebook's python PID

                print(notebooks)
                print(notebookIDs)

                for index in range(0, len(notebookIDs)):
                    restart_notebooks('localhost', 8888, notebooks[index]['id'])
                '''
        buttonHomeLast = buttonHome

        time.sleep(0.1)

# target parameter specifies the function that the thread should run, which is loop in this case.
# the thread will automatically exit when the main program exits.
# start method is called on loopThread that starts the execution of the loop function in a new thread.
loopThread = threading.Thread(target=loop, daemon=True)
loopThread.start()

# main loop of the GUI thread
print("start main loop...")

def checkAlive():
    window.after(500, checkAlive)

window.after(500, checkAlive)

def _x_window_ids(prop):
    """Parse window ids from an xprop root property like _NET_CLIENT_LIST."""
    try:
        out = subprocess.check_output(
            ["xprop", "-root", prop],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=1,
        )
    except (FileNotFoundError, subprocess.SubprocessError, OSError):
        return None
    ids = []
    for part in out.replace(",", " ").split():
        if part.startswith("0x") or part.startswith("0X"):
            try:
                ids.append(int(part, 16))
            except ValueError:
                pass
    return ids


def _pin_main_window():
    window.geometry("240x320+0+0")


def _collect_foreign_windows(ours):
    """尽量找出非 UI 的客户窗口（EWMH + XQueryTree 兜底）。"""
    foreign = []
    for prop in ("_NET_CLIENT_LIST_STACKING", "_NET_CLIENT_LIST"):
        clients = _x_window_ids(prop)
        if clients:
            foreign = [wid for wid in clients if wid not in (0, ours)]
            if foreign:
                return foreign
    for wid in _x11_root_children():
        if wid not in (0, ours):
            foreign.append(wid)
    return foreign


_yield_state = None  # 避免调试日志每 500ms 刷屏


def _yield_keyboard_to_clients():
    """有 Snake/pygame 等客户或用户脚本在跑时：压低 UI、把 X 焦点交给对方；退出后再收回。"""
    global _yield_state
    try:
        ours = int(window.winfo_id())
        running = _user_code_running()
        foreign = _collect_foreign_windows(ours)
        if foreign or running:
            # 绝不能 _ensure_menu_keyboard_focus，否则每 500ms 抢走 pygame 的 K_a/K_b
            window.lower()
            if foreign:
                _x11_raise_and_focus(foreign[-1])
            state = (running, tuple(foreign[-3:]))
            if state != _yield_state:
                _yield_state = state
                _debug_ab_key(
                    f"yield running={running} foreign={[hex(w) for w in foreign[-3:]]}"
                )
            return True
        if _yield_state is not None:
            _debug_ab_key("yield end; restore menu focus")
            _yield_state = None
        _pin_main_window()
        window.lift()
        _ensure_menu_keyboard_focus()
        return False
    except tk.TclError:
        return False


def _yield_to_foreign_windows():
    _yield_keyboard_to_clients()
    window.after(500, _yield_to_foreign_windows)


window.after(200, _ensure_menu_keyboard_focus)
window.after(500, _yield_to_foreign_windows)

menuAppHelperJupyter = menuAppHelper("Jupyter", "Control-C", menuAppCanvas.buttons[1], menuAppNames[1], config)
#When SIoT starts, "工作线程数" is printed to determine if SIoT has started
menuAppHelperSIoT = menuAppHelper("SIoT", "工作线程数", menuAppCanvas.buttons[2], menuAppNames[2], config)
menuAppHelperFileShare = menuAppHelper("FileShare", "successfully started", menuAppCanvas.buttons[3], menuAppNames[3], config)
menuAppHelperScreenShare = menuAppHelper("ScreenShare", "on port 5900", menuAppCanvas.buttons[4], menuAppNames[4], config)


# -------------------------------------------------------------------------------------------------
# System settings → package mirrors (APT / PIP)
menuSystemSettings = tk.Frame(container, width=240, height=320)
menuSystemSettingsImage = ImageTk.PhotoImage(Image.open("logo.png"))
tk.Label(menuSystemSettings, image=menuSystemSettingsImage).pack(side="top", anchor=tk.NW)

_MIRROR_LABEL_KEYS = {
    "official": "mirror_official",
    "tuna": "mirror_tuna",
    "aliyun": "mirror_aliyun",
}
_mirror_pick_kind = None  # "apt" | "pip"


def _mirror_label(mirror_id):
    key = _MIRROR_LABEL_KEYS.get(mirror_id, "mirror_official")
    return language_key_dic.get(key, mirror_id)


def _sync_mirror_config_from_system():
    """Align config.cfg with real sources.list / pip.conf (fixes mid-update exit)."""
    changed = False
    apt_id = mirror_sources.detect_apt_mirror()
    pip_id = mirror_sources.detect_pip_mirror()
    if config.get("apt_mirror") != apt_id:
        config["apt_mirror"] = apt_id
        changed = True
    if config.get("pip_mirror") != pip_id:
        config["pip_mirror"] = pip_id
        changed = True
    if changed:
        try:
            configSave()
        except Exception as e:
            print("sync mirror config failed:", e)
    return apt_id, pip_id


def _resolved_apt_mirror():
    return mirror_sources.detect_apt_mirror()


def _resolved_pip_mirror():
    return mirror_sources.detect_pip_mirror()


def _system_settings_names(online):
    apt_id, pip_id = _sync_mirror_config_from_system()
    apt_l = _mirror_label(apt_id)
    pip_l = _mirror_label(pip_id)
    names = [
        language_key_dic["exit"],
        f"{language_key_dic['apt_mirror']}: {apt_l}",
        f"{language_key_dic['pip_mirror']}: {pip_l}",
    ]
    if not online:
        names.append(language_key_dic["mirror_offline"])
    return names


def _set_mirror_buttons_state(online):
    # index 1=APT, 2=PIP；离线置灰不可点
    for i in (1, 2):
        if i < len(menuSystemSettingsCanvas.buttons):
            menuSystemSettingsCanvas.buttons[i].configure(
                state=("normal" if online else "disabled")
            )


def menuSystemSettingsRefresh():
    online = mirror_sources.is_online()
    names = _system_settings_names(online)  # 内部会按 sources.list/pip.conf 校正 config
    menuSystemSettingsCanvas.updateName(names)
    _set_mirror_buttons_state(online)


def menuSystemSettingsStart():
    menuSystemSettingsRefresh()


def menuSystemSettingsOnClick(index):
    online = mirror_sources.is_online()
    if index == 0:
        switchMenu(menuMain)
        return
    if not online:
        return
    if index == 1:
        _open_mirror_pick("apt")
    elif index == 2:
        _open_mirror_pick("pip")


menuSystemSettingsCanvas = VerticalScrolledFrame(
    menuSystemSettings, _system_settings_names(False), True, menuSystemSettingsOnClick
)
menuSystemSettingsCanvas.pack(side=tk.TOP, fill=tk.BOTH, expand=tk.TRUE)
menuSystemSettings.grid(row=0, column=0, sticky="nsew")
setattr(menuSystemSettings, "switchMenuCallback", menuSystemSettingsStart)

menuMirrorPick = tk.Frame(container, width=240, height=320)
menuMirrorPickImage = ImageTk.PhotoImage(Image.open("logo.png"))
tk.Label(menuMirrorPick, image=menuMirrorPickImage).pack(side="top", anchor=tk.NW)


def _mirror_pick_names():
    cur = _resolved_apt_mirror() if _mirror_pick_kind == "apt" else _resolved_pip_mirror()
    names = [language_key_dic["exit"]]
    for mid in mirror_sources.MIRROR_IDS:
        mark = " *" if mid == cur else ""
        names.append(_mirror_label(mid) + mark)
    return names


def _open_mirror_pick(kind):
    global _mirror_pick_kind
    _mirror_pick_kind = kind
    menuMirrorPickCanvas.updateName(_mirror_pick_names())
    switchMenu(menuMirrorPick)


def menuMirrorPickOnClick(index):
    if index == 0:
        # 中途退出也按真实文件校正显示，避免 config 滞后于 sources.list
        switchMenu(menuSystemSettings)
        return
    if not mirror_sources.is_online():
        switchMenu(menuSystemSettings)
        return
    choice = mirror_sources.MIRROR_IDS[index - 1]
    kind = _mirror_pick_kind
    wait_names = [
        language_key_dic["exit"],
        language_key_dic["mirror_updating"],
    ]
    menuMirrorPickCanvas.updateName(wait_names)

    def worker():
        ok = True
        try:
            # 先改文件并立刻写入 config，再跑可能很久的 apt update，
            # 避免更新中途退出后 UI 仍显示旧源名。
            if kind == "apt":
                mirror_sources.set_apt_mirror(choice, do_update=False)
                config["apt_mirror"] = choice
                configSave()
                mirror_sources.apt_update()
            else:
                mirror_sources.set_pip_mirror(choice)
                config["pip_mirror"] = choice
                configSave()
        except Exception as e:
            ok = False
            print("mirror switch failed:", e)
            _sync_mirror_config_from_system()
        msg = language_key_dic["mirror_done"] if ok else language_key_dic["mirror_failed"]

        def done():
            menuMirrorPickCanvas.updateName([language_key_dic["exit"], msg])
            menuSystemSettings.after(800, lambda: switchMenu(menuSystemSettings))

        menuSystemSettings.after(0, done)

    threading.Thread(target=worker, daemon=True).start()


menuMirrorPickCanvas = VerticalScrolledFrame(
    menuMirrorPick, _mirror_pick_names(), True, menuMirrorPickOnClick
)
menuMirrorPickCanvas.pack(side=tk.TOP, fill=tk.BOTH, expand=tk.TRUE)
menuMirrorPick.grid(row=0, column=0, sticky="nsew")

# 所有菜单都 grid 完后再切首页，否则后创建的 Frame 会盖住当前页
def _boot_into_home_menus():
    print(config["language"])
    if config["language"] == "None":
        print("config language none,start menuLanguage")
        switchMenu(menuLanguage)
    else:
        print("config language full,start menuWelcome")
        switchMenu(menuWelcome)


def _wait_first_run_then_home():
    """firstRun 完成前不展示语言页，防止用户提前选语言触发 reboot。"""
    if _first_run_done():
        _boot_into_home_menus()
        return
    print("waiting for firstRun flag:", FIRST_RUN_FLAG)
    try:
        switchMenu(menuFirstSetup)
    except Exception:
        pass
    window.after(1000, _wait_first_run_then_home)


if _first_run_done():
    _boot_into_home_menus()
else:
    print("firstRun pending, show setup wait")
    switchMenu(menuFirstSetup)
    window.after(500, _wait_first_run_then_home)

window.mainloop()
