from flask import Flask
from flask import request, url_for, redirect, flash
import select
import subprocess
import threading
import time
import netifaces
from flask_cors import CORS
app = Flask(__name__, static_folder='./build', static_url_path='/')
CORS(app, resources=r'/*')
from unihiker_m10_network import wifi
from unihiker_m10_network import (
    AuthError as WifiAuthError,
    InvalidArgumentError as WifiInvalidArgumentError,
    WifiError,
)
from pathlib import Path
import shutil
import os
import json
import re

config = {}
config_dir='/opt/unihiker/pyboardUI/config.cfg'
def configSave():
    global config
    if os.path.exists(config_dir):
        with open(config_dir, 'w') as settings_file:
            json.dump(config, settings_file)  # write to file
        
def configLoad():
    global config
    if os.path.exists(config_dir):
        with open(config_dir, 'r') as settings_file:
            config = json.load(settings_file) # load from file

@app.route('/')
def index():
    return app.send_static_file('index.html')

@app.errorhandler(404)
def not_found(e):
    return app.send_static_file('index.html')

from flask import url_for
from markupsafe import escape


wifiConnectThread :threading.Thread = None
wifiConnectSSID = None
wifiConnectPassword = None
wifiConnectResult = None
wifiConnectStop = None


@app.route('/jupyter')
def jupyter():
    jupyterEnable = request.args.get('enable')
    result = {"status" : "none", "result" : ""}
    if jupyterEnable is None:
        status = subprocess.run("systemctl is-active Jupyter", shell=True, stdout=subprocess.PIPE).stdout.decode('utf-8')
        if status == "active\n":
            if subprocess.run("systemctl status -n99999 Jupyter | grep -q 'Control-C'", shell=True).returncode == 0:
                result['status'] = "enabled"
            else:
                result['status'] = "enabling"
        elif status == "inactive\n":
            result['status'] = "disabled"
        elif status == "deactivating\n":
            result['status'] = "disabling"
        else:
            result['status'] = "unknown"
    else:
        print(jupyterEnable)
        if jupyterEnable == "true":
            configLoad()
            config["Jupyter"] = True
            configSave()
            print("start")
            subprocess.Popen("systemctl start Jupyter", shell=True)
            result['status'] = "enabling"
        else:
            configLoad()
            config["Jupyter"] = False
            configSave()
            print("end")
            subprocess.Popen("systemctl stop Jupyter", shell=True)
            result['status'] = "disabling"
    return result



@app.route('/uploadLabel',methods=[ "GET",'POST'])
def uploadLabel():
    result=request.files.get('file')
    folder = request.form.get('folder')
    print(folder)
    if result is not None:
        Path("/root/"+ folder).mkdir(parents=True, exist_ok=True)
        result.save("/root/"+ folder +"/"+result.filename)
    return {"status" : "uploaded"}

@app.route('/removeLabel')
def removeLabel():
    removeFolder = request.args.get('folder')
    dirpath = Path('/root') / removeFolder
    if dirpath.exists() and dirpath.is_dir():
        shutil.rmtree(dirpath)
        result = {"status" : "remove " + removeFolder + " success"}
    else:
        result = {"status" : "remove " + removeFolder + " fail"}
    return result

def get_siot_status():
    status = subprocess.run("systemctl is-active SIoT", shell=True, stdout=subprocess.PIPE).stdout.decode('utf-8').strip()
    if status == "active":
        if subprocess.run("systemctl status -n99999 SIoT| grep -q '工作线程数:'", shell=True).returncode == 0:
            return "enabled"
        else:
            return "enabling"
    elif status == "inactive":
        return "disabled"
    elif status == "deactivating":
        return "disabling"
    else:
        return "unknown"

@app.route('/siot')
def siot():
    siot_enable = request.args.get('enable')
    siot_version = request.args.get('version')
    result = {"status": "none", "version": "none", "result": ""}

    configLoad()
    current_version = config.get("siotVersion", "none")

    if siot_version is None :
        result['version'] = current_version
    elif siot_version != current_version:
        config["siotVersion"] = siot_version
        if config.get("SIoT", False):
            subprocess.run("systemctl stop SIoT", shell=True)
            config["SIoT"] = False
        result["status"] = "disabled"
        result['version'] = siot_version
    else:
        result['version'] = siot_version
    
    time.sleep(1)
    siot_status = get_siot_status()
    if siot_enable is None:
        result['status'] = siot_status
    else:
        if siot_enable == "true":
            if siot_status == "enabled":
                result['status'] = "enabled"
            elif siot_status == "disabled":
                config["SIoT"] = True
                subprocess.Popen("systemctl start SIoT", shell=True)
                result['status'] = "enabling"
        else:
            if siot_status == "enabled":
                config["SIoT"] = False
                subprocess.Popen("systemctl stop SIoT", shell=True)
                result['status'] = "disabling"
            elif siot_status == "disabled":
                result['status'] = "disabled"

    configSave()
    print(result)
    return result

@app.route('/wifi/status')
def wifiStatus():
    result = {"status": "none", "result": "", "ip": ""}
    try:
        st = wifi.status()
    except Exception as e:
        print("wifi status failed:", e)
        st = None
    if st and st.connected and st.ip:
        result["status"] = "connected"
        result["ip"] = st.ip
        result["result"] = st.ssid or st.connection or ""
    else:
        result["status"] = "unconnected"
    return result


@app.route('/wifi/connect')
def wifiConnect():
    global wifiConnectThread
    global wifiConnectSSID
    global wifiConnectPassword
    global wifiConnectResult
    global wifiConnectStop
    wifiConnectSSID = request.args.get('ssid')
    wifiConnectPassword = request.args.get('password')
    wifiConnectStop = request.args.get('stop')
    result = {"status": "none", "result": ""}
    def wifiConnectThreadLoop():
        global wifiConnectResult
        print(wifiConnectSSID)
        try:
            wifiConnectResult = "Connecting..."
            # 新网络排在已保存网络的最前面，和以前写 wpa_supplicant.conf 时一样
            saved = wifi.saved()
            priority = None
            if not any(n.ssid == wifiConnectSSID for n in saved):
                priority = min(wifi.PRIORITY_MAX, max([n.priority for n in saved] + [0]) + 1)
            bssid = None
            for ap in wifi.scan(rescan=False):
                if ap.ssid == wifiConnectSSID:
                    bssid = ap.bssid
                    break
            st = wifi.connect(
                wifiConnectSSID, wifiConnectPassword or None, priority=priority, bssid=bssid
            )
            print("connect success!")
            wifiConnectResult = "Connected! IP:" + str(st.ip or "")
        except WifiAuthError:
            wifiConnectResult = "password error!"
        except WifiInvalidArgumentError as e:
            wifiConnectResult = "password error! " + str(e)
        except WifiError as e:
            print("connect error:", e)
            # 两个空格：编译好的前端按 "connect  error" 匹配
            wifiConnectResult = "connect  error!"
        except Exception as e:
            print(str(e))
            wifiConnectResult = str(e)

    if wifiConnectThread is None:
        wifiConnectResult = ""
        wifiConnectThread = threading.Thread(target=wifiConnectThreadLoop)
        wifiConnectThread.start()
        result["status"] = "start"
    elif wifiConnectThread.is_alive():
        result["status"] = "busy"
        result["result"] = wifiConnectResult
    else:
        result["status"] = "finish"
        result["result"] = wifiConnectResult
        wifiConnectThread = None        
    return result



wifiScanThread :threading.Thread = None
wifiScanThreadSSID = []


@app.route('/wifi/scan')
def wifiScan():
    global wifiScanThread
    global wifiScanThreadSSID
    result = {"status" : "none", "ssid" : [], "result" : ""}

    def wifiScanThreadLoop():
        global wifiScanThreadSSID
        try:
            # 本机热点也会出现在扫描结果里，过滤掉
            apName = ""
            if os.path.exists(config_dir):
                with open(config_dir,'r') as f:
                    configcfg = json.load(f)
                apName = configcfg.get('apName', '')
            wifiScanThreadSSID = [ap.ssid for ap in wifi.scan() if ap.ssid != apName]
        except Exception as e:
            print("Exception:",e)
            result["result"] = "scan failed!"

    if wifiScanThread is None:
        wifiScanThreadSSID.clear()
        wifiScanThread = threading.Thread(target=wifiScanThreadLoop)
        wifiScanThread.start()
        result["status"] = "start"
    elif wifiScanThread.is_alive():
        result["status"] = "busy"
    else:
        result["status"] = "finish"
        result["ssid"] = wifiScanThreadSSID
        wifiScanThread = None        
    return result


#app.run(host='0.0.0.0', threaded=True,debug=True)
