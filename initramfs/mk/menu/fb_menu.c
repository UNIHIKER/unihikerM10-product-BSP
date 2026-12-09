#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <fcntl.h>
#include <linux/fb.h>
#include <linux/input.h>
#include <sys/mman.h>
#include <sys/ioctl.h>
#include <stdint.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <errno.h>
#include <signal.h>
#include <dirent.h>
#include <ctype.h>
#include <libgen.h>
#include <linux/kd.h>
#include <linux/vt.h>

#include "recovery_ui.h"
#include "recovery_menu_display.h"
#include "recovery_text.h"

// ---------------- 屏幕参数（由 fb_init 从实际分辨率填充）----------------
int screen_width = 240;
int screen_height = 320;
#define SCREEN_WIDTH  screen_width
#define SCREEN_HEIGHT screen_height

// ---------------- 全局 framebuffer ----------------
static int fb_fd;
static struct fb_var_screeninfo vinfo;
static struct fb_fix_screeninfo finfo;
static long screensize;
static uint8_t *fb_ptr;     // 物理 framebuffer 映射
static uint8_t *fb_back;    // 双缓冲后端缓冲区（绘制到这里，最后 flush 到 fb_ptr）
static int tty_fd = -1;
static int saved_kd_mode = KD_TEXT;

// ---------------- 颜色 ----------------
#define COLOR_BLACK   0x0000
#define COLOR_WHITE   0xFFFF
#define COLOR_YELLOW  0xFFE0
#define COLOR_GRAY    0x8410
#define COLOR_BLUE    0x001F
#define COLOR_RED     0xF800
#define COLOR_GREEN   0x07E0
#define COLOR_CYAN    0x07FF
#define COLOR_ORANGE  0xFC00
#define COLOR_PURPLE  0xF81F

static inline uint16_t rgb565(uint8_t r, uint8_t g, uint8_t b) {
    return ((r & 0x1F) << 11) | ((g & 0x3F) << 5) | (b & 0x1F);
}

// ---------------- ASCII 8x8 点阵字模 ----------------
static unsigned char font8x8_basic[128][8] = {
    // 空格
    [' '] = {0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00},
    // 数字 0-9
    ['0'] = {0x3C,0x42,0x46,0x4A,0x52,0x62,0x3C,0x00},
    ['1'] = {0x18,0x38,0x18,0x18,0x18,0x18,0x7E,0x00},
    ['2'] = {0x3C,0x42,0x02,0x0C,0x30,0x40,0x7E,0x00},
    ['3'] = {0x3C,0x42,0x06,0x1C,0x02,0x42,0x3C,0x00},
    ['4'] = {0x0C,0x14,0x24,0x44,0x7E,0x04,0x04,0x00},
    ['5'] = {0x7E,0x40,0x7C,0x02,0x02,0x42,0x3C,0x00},
    ['6'] = {0x1C,0x20,0x40,0x7C,0x42,0x42,0x3C,0x00},
    ['7'] = {0x7E,0x42,0x04,0x08,0x10,0x10,0x10,0x00},
    ['8'] = {0x3C,0x42,0x42,0x3C,0x42,0x42,0x3C,0x00},
    ['9'] = {0x3C,0x42,0x42,0x3E,0x02,0x04,0x38,0x00},
    ['.'] = {0x00,0x00,0x00,0x00,0x00,0x18,0x18,0x00},
    ['-'] = {0x00,0x00,0x00,0x7E,0x00,0x00,0x00,0x00},

    // 大写 A-Z
    ['A'] = {0x18,0x24,0x42,0x7E,0x42,0x42,0x42,0x00},
    ['B'] = {0x7C,0x42,0x7C,0x42,0x42,0x42,0x7C,0x00},
    ['C'] = {0x3C,0x42,0x40,0x40,0x40,0x42,0x3C,0x00},
    ['D'] = {0x78,0x44,0x42,0x42,0x42,0x44,0x78,0x00},
    ['E'] = {0x7E,0x40,0x7C,0x40,0x40,0x40,0x7E,0x00},
    ['F'] = {0x7E,0x40,0x7C,0x40,0x40,0x40,0x40,0x00},
    ['G'] = {0x3C,0x42,0x40,0x4E,0x42,0x42,0x3C,0x00},
    ['H'] = {0x42,0x42,0x7E,0x42,0x42,0x42,0x42,0x00},
    ['I'] = {0x3C,0x18,0x18,0x18,0x18,0x18,0x3C,0x00},
    ['J'] = {0x0E,0x04,0x04,0x04,0x04,0x44,0x38,0x00},
    ['K'] = {0x42,0x44,0x78,0x48,0x44,0x42,0x42,0x00},
    ['L'] = {0x40,0x40,0x40,0x40,0x40,0x40,0x7E,0x00},
    ['M'] = {0x42,0x66,0x5A,0x5A,0x42,0x42,0x42,0x00},
    ['N'] = {0x42,0x62,0x52,0x4A,0x46,0x42,0x42,0x00},
    ['O'] = {0x3C,0x42,0x42,0x42,0x42,0x42,0x3C,0x00},
    ['P'] = {0x7C,0x42,0x42,0x7C,0x40,0x40,0x40,0x00},
    ['Q'] = {0x3C,0x42,0x42,0x42,0x4A,0x44,0x3A,0x00},
    ['R'] = {0x7C,0x42,0x42,0x7C,0x44,0x42,0x42,0x00},
    ['S'] = {0x3C,0x42,0x30,0x0C,0x02,0x42,0x3C,0x00},
    ['T'] = {0x7E,0x18,0x18,0x18,0x18,0x18,0x18,0x00},
    ['U'] = {0x42,0x42,0x42,0x42,0x42,0x42,0x3C,0x00},
    ['V'] = {0x42,0x42,0x42,0x42,0x42,0x24,0x18,0x00},
    ['W'] = {0x42,0x42,0x42,0x5A,0x5A,0x66,0x42,0x00},
    ['X'] = {0x42,0x24,0x18,0x18,0x18,0x24,0x42,0x00},
    ['Y'] = {0x42,0x24,0x18,0x18,0x18,0x18,0x18,0x00},
    ['Z'] = {0x7E,0x04,0x08,0x10,0x20,0x40,0x7E,0x00},

    // 小写 a-z
    ['a'] = {0x00,0x00,0x3C,0x02,0x3E,0x42,0x3E,0x00},
    ['b'] = {0x40,0x40,0x5C,0x62,0x42,0x62,0x5C,0x00},
    ['c'] = {0x00,0x00,0x3C,0x42,0x40,0x42,0x3C,0x00},
    ['d'] = {0x02,0x02,0x3A,0x46,0x42,0x46,0x3A,0x00},
    ['e'] = {0x00,0x00,0x3C,0x42,0x7E,0x40,0x3C,0x00},
    ['f'] = {0x0C,0x12,0x10,0x7C,0x10,0x10,0x10,0x00},
    ['g'] = {0x00,0x00,0x3A,0x46,0x46,0x3A,0x02,0x3C},
    ['h'] = {0x40,0x40,0x5C,0x62,0x42,0x42,0x42,0x00},
    ['i'] = {0x18,0x00,0x38,0x18,0x18,0x18,0x3C,0x00},
    ['j'] = {0x06,0x00,0x06,0x06,0x06,0x46,0x46,0x3C},
    ['k'] = {0x40,0x40,0x44,0x48,0x70,0x48,0x44,0x00},
    ['l'] = {0x38,0x18,0x18,0x18,0x18,0x18,0x3C,0x00},
    ['m'] = {0x00,0x00,0x6C,0x52,0x52,0x52,0x52,0x00},
    ['n'] = {0x00,0x00,0x5C,0x62,0x42,0x42,0x42,0x00},
    ['o'] = {0x00,0x00,0x3C,0x42,0x42,0x42,0x3C,0x00},
    ['p'] = {0x00,0x00,0x5C,0x62,0x62,0x5C,0x40,0x40},
    ['q'] = {0x00,0x00,0x3A,0x46,0x46,0x3A,0x02,0x02},
    ['r'] = {0x00,0x00,0x5C,0x62,0x40,0x40,0x40,0x00},
    ['s'] = {0x00,0x00,0x3E,0x40,0x3C,0x02,0x7C,0x00},
    ['t'] = {0x10,0x10,0x7C,0x10,0x10,0x12,0x0C,0x00},
    ['u'] = {0x00,0x00,0x42,0x42,0x42,0x46,0x3A,0x00},
    ['v'] = {0x00,0x00,0x42,0x42,0x42,0x24,0x18,0x00},
    ['w'] = {0x00,0x00,0x42,0x42,0x52,0x52,0x2C,0x00},
    ['x'] = {0x00,0x00,0x42,0x24,0x18,0x24,0x42,0x00},
    ['y'] = {0x00,0x00,0x42,0x42,0x46,0x3A,0x02,0x3C},
    ['z'] = {0x00,0x00,0x7E,0x04,0x18,0x20,0x7E,0x00},
};

// ---------------- 关闭 fbcon 光标 / 切到 graphics 模式 ----------------
// fbcon 默认会在 /dev/tty1 上画闪烁光标，并把 kernel 消息打到屏幕，
// 把当前 tty 切到 KD_GRAPHICS 后，fbcon 不再绘制光标和文字。
static void tty_to_graphics(void) {
    const char *ttys[] = { "/dev/tty0", "/dev/tty1", "/dev/console", NULL };
    for (int i = 0; ttys[i]; i++) {
        int fd = open(ttys[i], O_RDWR | O_NOCTTY);
        if (fd < 0) continue;
        if (ioctl(fd, KDGETMODE, &saved_kd_mode) == 0 &&
            ioctl(fd, KDSETMODE, KD_GRAPHICS) == 0) {
            tty_fd = fd;
            return;
        }
        close(fd);
    }
    // 兜底：通过 sysfs 关闭光标闪烁
    int f = open("/sys/class/graphics/fbcon/cursor_blink", O_WRONLY);
    if (f >= 0) { (void)write(f, "0\n", 2); close(f); }
}

static void tty_restore(void) {
    if (tty_fd >= 0) {
        ioctl(tty_fd, KDSETMODE, saved_kd_mode);
        close(tty_fd);
        tty_fd = -1;
    }
}

// ---------------- framebuffer 初始化 ----------------
int fb_init() {
    fb_fd = open("/dev/fb0", O_RDWR);
    if (fb_fd == -1) { perror("fb0 open"); return -1; }
    if (ioctl(fb_fd, FBIOGET_FSCREENINFO, &finfo)) { perror("finfo"); return -1; }
    if (ioctl(fb_fd, FBIOGET_VSCREENINFO, &vinfo)) { perror("vinfo"); return -1; }

    screensize = finfo.line_length * vinfo.yres_virtual;
    fb_ptr = (uint8_t*)mmap(NULL, screensize, PROT_READ | PROT_WRITE, MAP_SHARED, fb_fd, 0);
    if ((intptr_t)fb_ptr == -1) { perror("mmap"); return -1; }

    fb_back = (uint8_t*)malloc(screensize);
    if (!fb_back) { perror("back buffer"); return -1; }
    memset(fb_back, 0, screensize);

    screen_width = (int)vinfo.xres;
    screen_height = (int)vinfo.yres;
    if (screen_width <= 0) screen_width = 240;
    if (screen_height <= 0) screen_height = 320;

    tty_to_graphics();
    return 0;
}


// 把后端缓冲一次性推到屏幕，避免逐像素绘制产生撕裂/闪烁
void fb_flush(void) {
    if (fb_back && fb_ptr) memcpy(fb_ptr, fb_back, screensize);
}

void fb_close() {
    tty_restore();
    if (fb_back) { free(fb_back); fb_back = NULL; }
    if (fb_ptr) munmap(fb_ptr, screensize);
    close(fb_fd);
}

/* recovery_ui 显示后端（recovery_menu_display.h） */
int disp_init(void) { return fb_init(); }
void disp_get_screen_size(int *width, int *height) {
    if (width) *width = screen_width;
    if (height) *height = screen_height;
}
void disp_mark_dirty(void) {}
void disp_flush(void) { fb_flush(); }
void disp_close(void) { fb_close(); }
uint16_t disp_get_pixel565(int x, int y) {
    if (x < 0 || x >= screen_width || y < 0 || y >= screen_height || !fb_back)
        return 0;
    long location = y * finfo.line_length + x * 2;
    return *((uint16_t*)(fb_back + location));
}

// ---------------- 像素绘制（写入 back buffer，最后 fb_flush 推到屏幕）----------------
void put_pixel(int x, int y, uint16_t color) {
    if (x<0 || x>=SCREEN_WIDTH || y<0 || y>=SCREEN_HEIGHT) return;
    long location = y * finfo.line_length + x*2;
    *((uint16_t*)(fb_back + location)) = color;
}

// ---------------- 矩形绘制 ----------------
void fill_rect(int x, int y, int w, int h, uint16_t color){
    for(int i=0;i<h;i++)
        for(int j=0;j<w;j++)
            put_pixel(x+j,y+i,color);
}

void draw_rect(int x, int y, int w, int h, uint16_t color){
    for(int i=0;i<w;i++){ put_pixel(x+i,y,color); put_pixel(x+i,y+h-1,color); }
    for(int i=0;i<h;i++){ put_pixel(x,y+i,color); put_pixel(x+w-1,y+i,color); }
}

// ---------------- 字符绘制 (原始 8x8) ----------------
void draw_char(int x, int y, char c, uint16_t color){
    if(c<0||c>127) return;
    for(int row=0; row<8; row++){
        unsigned char bits = font8x8_basic[(int)c][row];
        for(int col=0; col<8; col++){
            if(bits & (1<<(7-col))){
                put_pixel(x+col, y+row, color);
            }
        }
    }
}

void draw_text(int x, int y, const char *text, uint16_t color){
    int dx=0;
    while(*text){ draw_char(x+dx, y, *text, color); dx+=8; text++; }
}

// ---------------- 进度条绘制 ----------------
void draw_progress_bar(int x, int y, int w, int h, int progress, uint16_t color) {
    // 绘制背景
    fill_rect(x, y, w, h, COLOR_GRAY);
    // 绘制进度
    int progress_width = (w * progress) / 100;
    if (progress_width > 0) {
        fill_rect(x, y, progress_width, h, color);
    }
    // 绘制边框
    draw_rect(x, y, w, h, COLOR_WHITE);
}

// ---------------- 勾选框绘制 ----------------
void draw_checkbox(int x, int y, int checked, uint16_t color) {
    int box_size = 12;
    // 绘制方框
    draw_rect(x, y, box_size, box_size, color);
    // 如果勾选，填充内部（留出边框）
    if (checked) {
        fill_rect(x + 2, y + 2, box_size - 4, box_size - 4, color);
    }
}

// ---------------- 菜单 ----------------
#define MENU_ITEMS 5
/* 主菜单文案以 recovery_ui.c / recovery_text.h 为准；此处仅保留占位避免未使用告警 */
const char *menu_text[MENU_ITEMS] = {
    "Factory Reset", "System Update", "Create Backup", "Restore Backup", "Reboot"
};
const uint16_t menu_icon[MENU_ITEMS] = { COLOR_RED, COLOR_BLUE, COLOR_GREEN, COLOR_ORANGE, COLOR_PURPLE };

void draw_menu_with_animation(int selected, int anim_counter){
    (void)anim_counter;
    rm_draw_main_menu(selected);
}

void umount_device(const char *mount_point);

// ---------------- Factory Reset 功能实现 ----------------
typedef struct {
    char *overlay_dev;
    char *overlay_fs;
} factory_reset_params_t;

// 解析内核命令行参数
int parse_cmdline(factory_reset_params_t *params) {
    // 初始化参数
    params->overlay_dev = NULL;
    params->overlay_fs = NULL;

    // 从 /proc/cmdline 读取
    FILE *fp = fopen("/proc/cmdline", "r");
    if (!fp) {
        fprintf(stderr, "Failed to open /proc/cmdline\n");
        return -1;
    }

    char line[1024];
    if (!fgets(line, sizeof(line), fp)) {
        fclose(fp);
        fprintf(stderr, "Failed to read /proc/cmdline\n");
        return -1;
    }
    fclose(fp);

    // 解析命令行
    char *token = strtok(line, " ");
    while (token != NULL) {
        if (strncmp(token, "overlay=", 8) == 0) {
            params->overlay_dev = strdup(token + 8);
        } else if (strncmp(token, "overlayfstype=", 14) == 0) {
            params->overlay_fs = strdup(token + 14);
        }
        token = strtok(NULL, " ");
    }

    // 如果没有解析到文件系统类型，使用默认值 ext4
    if (params->overlay_fs == NULL || strlen(params->overlay_fs) == 0) {
        if (params->overlay_fs) {
            free(params->overlay_fs);
        }
        params->overlay_fs = strdup("ext4");
    }

    return (params->overlay_dev != NULL) ? 0 : -1;
}

// 格式化 overlay 设备
int mkfs_overlay(const factory_reset_params_t *params) {
    if (params->overlay_dev == NULL) {
        fprintf(stderr, "No overlay device specified\n");
        return -1;
    }

    // 检查设备是否存在
    if (access(params->overlay_dev, F_OK) != 0) {
        fprintf(stderr, "Overlay device %s does not exist\n", params->overlay_dev);
        return -1;
    }

    // 确保文件系统类型不为空
    if (params->overlay_fs == NULL || strlen(params->overlay_fs) == 0) {
        fprintf(stderr, "No overlay filesystem type specified\n");
        return -1;
    }

    // 构建 mkfs 命令（添加 -F 强制格式化，-q 静默模式）
    char command[512];
    if (strcmp(params->overlay_fs, "ext4") == 0) {
        // ext4 使用 -F 强制，-q 静默
        snprintf(command, sizeof(command), "mkfs.ext4 -F -q %s >/dev/null 2>&1", 
                 params->overlay_dev);
    } else if (strcmp(params->overlay_fs, "ext2") == 0) {
        snprintf(command, sizeof(command), "mkfs.ext2 -F -q %s >/dev/null 2>&1", 
                 params->overlay_dev);
    } else if (strcmp(params->overlay_fs, "ext3") == 0) {
        snprintf(command, sizeof(command), "mkfs.ext3 -F -q %s >/dev/null 2>&1", 
                 params->overlay_dev);
    } else {
        // 其他文件系统类型
        snprintf(command, sizeof(command), "mkfs.%s -F %s >/dev/null 2>&1", 
                 params->overlay_fs, params->overlay_dev);
    }

    printf("Executing: %s\n", command);
    
    // 执行命令并检查返回值
    int result = system(command);
    int exit_status = WEXITSTATUS(result);
    
    if (result == -1 || exit_status != 0) {
        fprintf(stderr, "Failed to format overlay device %s with %s (exit code: %d)\n", 
                params->overlay_dev, params->overlay_fs, exit_status);
        return -1;
    }

    printf("Successfully formatted %s\n", params->overlay_dev);
    return 0;
}

/* 升级写死 eMMC(/dev/mmcblk0)；清数据的 overlay 也必须在同一块盘上，
 * 避免 TF 启动 Recovery 时 overlay= 指向 TF、却去刷 eMMC（或反过来）不一致。 */
static int overlay_dev_on_emmc(const char *dev)
{
    if (!dev || dev[0] == '\0')
        return 0;
    if (strcmp(dev, "/dev/mmcblk0") == 0)
        return 1;
    /* /dev/mmcblk0pN */
    if (strncmp(dev, "/dev/mmcblk0p", 13) == 0 && dev[13] != '\0')
        return 1;
    return 0;
}

// 执行 Factory Reset
int perform_factory_reset() {
    factory_reset_params_t params;
    
    // 解析内核命令行
    if (parse_cmdline(&params) != 0) {
        fprintf(stderr, "Failed to parse kernel command line\n");
        return -1;
    }

    printf("Overlay: %s (%s)\n", params.overlay_dev ? params.overlay_dev : "none", 
           params.overlay_fs ? params.overlay_fs : "none");

    // 检查是否有 overlay 设备
    if (params.overlay_dev == NULL) {
        fprintf(stderr, "No overlay device specified\n");
        free(params.overlay_dev);
        free(params.overlay_fs);
        return -1;
    }

    if (!overlay_dev_on_emmc(params.overlay_dev)) {
        fprintf(stderr,
                "Refuse reset: overlay %s is not on eMMC (/dev/mmcblk0*); "
                "upgrade target is eMMC — refusing mismatched wipe\n",
                params.overlay_dev);
        free(params.overlay_dev);
        free(params.overlay_fs);
        return -1;
    }

    // 先尝试卸载 overlay（如果已挂载）
    // 检查常见的 overlay 挂载点
    const char *overlay_mounts[] = {"/overlay", "/overlaymnt", "/rom", NULL};
    for (int i = 0; overlay_mounts[i] != NULL; i++) {
        // 先尝试正常卸载
        char umount_cmd[256];
        snprintf(umount_cmd, sizeof(umount_cmd), "umount %s 2>/dev/null", overlay_mounts[i]);
        system(umount_cmd);
        
        // 如果正常卸载失败，尝试强制卸载
        snprintf(umount_cmd, sizeof(umount_cmd), "umount -f %s 2>/dev/null", overlay_mounts[i]);
        system(umount_cmd);
        
        // 如果强制卸载也失败，尝试延迟卸载
        snprintf(umount_cmd, sizeof(umount_cmd), "umount -l %s 2>/dev/null", overlay_mounts[i]);
        system(umount_cmd);
    }
    
    // 同步文件系统，确保所有数据写入
    sync();
    
    // 等待一下确保卸载完成
    usleep(1000000); // 1秒

    // 格式化 overlay 设备
    int result = mkfs_overlay(&params);
    
    // 清理内存
    free(params.overlay_dev);
    free(params.overlay_fs);

    if (result != 0) {
        fprintf(stderr, "Factory reset failed\n");
        return -1;
    }

    printf("Factory reset completed successfully\n");
    return 0;
}


// ---------------- Factory Reset 页面显示（对齐 recovery_menu.c：先确认再执行）----------------
void show_factory_reset_page(int input_fd) {
    int running = 1;
    int result = -1;
    int phase = RM_PHASE_CONFIRM;
    pid_t child_pid = -1;

    while (running) {
        if (phase == RM_PHASE_WORKING && child_pid > 0 && result == -1) {
            int status;
            pid_t wait_result = waitpid(child_pid, &status, WNOHANG);
            if (wait_result > 0) {
                if (WIFEXITED(status))
                    result = WEXITSTATUS(status);
                else
                    result = 1;
                phase = RM_PHASE_DONE;
            }
        }

        rm_draw_factory_reset(phase, result);

        struct input_event ev;
        while (read(input_fd, &ev, sizeof(ev)) == sizeof(ev)) {
            if (ev.type != EV_KEY || ev.value != 1)
                continue;

            if (phase == RM_PHASE_CONFIRM) {
                if (ev.code == KEY_A) {
                    running = 0;
                } else if (ev.code == KEY_HOME) {
                    phase = RM_PHASE_WORKING;
                    result = -1;
                    child_pid = fork();
                    if (child_pid == 0)
                        exit(perform_factory_reset());
                    if (child_pid < 0) {
                        result = 1;
                        phase = RM_PHASE_DONE;
                    }
                }
            } else if (phase == RM_PHASE_DONE) {
                if (ev.code == KEY_A)
                    running = 0;
            }
        }
        usleep(100000);
    }
}

static void show_reboot_page(int input_fd)
{
    int running = 1;

    while (running) {
        rm_draw_reboot(0);

        struct input_event ev;
        while (read(input_fd, &ev, sizeof(ev)) == sizeof(ev)) {
            if (ev.type != EV_KEY || ev.value != 1)
                continue;
            if (ev.code == KEY_A) {
                running = 0;
            } else if (ev.code == KEY_HOME) {
                rm_draw_reboot(1);
                usleep(300000);
                FILE *fp = fopen("/proc/sysrq-trigger", "w");
                if (fp) {
                    fputc('b', fp);
                    fclose(fp);
                }
                usleep(2000000);
                running = 0;
            }
        }
        usleep(100000);
    }
}

// ---------------- 升级系统功能实现 ----------------
int is_removable_device(const char *device_path) {
    char sysfs_path[256];
    char removable[4] = {0};
    FILE *fp;

    const char *devname = strrchr(device_path, '/');
    devname = devname ? devname + 1 : device_path;

    /* aliases：mmc0=eMMC, mmc1=TF —— TF 视为可移动 */
    if (strcmp(devname, "mmcblk1") == 0) {
        printf("[is_removable_device] %s is mmcblk1(TF), treat as removable\n", device_path);
        return 1;
    }

    snprintf(sysfs_path, sizeof(sysfs_path), "/sys/block/%s/removable", devname);
    fp = fopen(sysfs_path, "r");
    if (fp) {
        if (fgets(removable, sizeof(removable), fp)) {
            fclose(fp);
            printf("[is_removable_device] %s removable=%d\n", device_path, atoi(removable));
            return atoi(removable);
        }
        fclose(fp);
        printf("[is_removable_device] Failed to read removable info for %s\n", device_path);
    } else {
        printf("[is_removable_device] Failed to open %s: %s\n", sysfs_path, strerror(errno));
    }

    return 0;
}

int find_removable_devices(char devices[][32], int max_devices) {
    DIR *dir;
    struct dirent *entry;
    int count = 0;

    dir = opendir("/dev");
    if (!dir) {
        perror("opendir /dev");
        return 0;
    }

    while ((entry = readdir(dir)) != NULL && count < max_devices) {
        // 匹配 TF(mmcblk1) 分区
        if (strncmp(entry->d_name, "mmcblk1p", 8) == 0) {
            // 确保分区号是数字
            char *partition_num = entry->d_name + 8;
            if (*partition_num && strlen(partition_num) > 0) {
                int valid = 1;
                for (char *p = partition_num; *p; p++) {
                    if (!isdigit(*p)) {
                        valid = 0;
                        break;
                    }
                }
                if (valid) {
                    snprintf(devices[count], 32, "/dev/%s", entry->d_name);
                    printf("[find_removable_devices] Found partition: %s\n", devices[count]);
                    count++;
                }
            }
            continue;
        }

        // 匹配 sd 分区 (sda1, sdb10, ...) 或无分区整盘 (sda)
        if (strncmp(entry->d_name, "sd", 2) == 0 && strlen(entry->d_name) >= 3) {
            char *p = entry->d_name + 2;
            if (*p && isalpha(*p)) {
                p++;
                int valid = 1;
                if (*p) {
                    /* sdXn：分区号须全为数字 */
                    for (char *digit = p; *digit; digit++) {
                        if (!isdigit(*digit)) {
                            valid = 0;
                            break;
                        }
                    }
                }
                /* else：整盘名 sdX，部分 U 盘无分区表 */
                if (valid) {
                    snprintf(devices[count], 32, "/dev/%s", entry->d_name);
                    printf("[find_removable_devices] Found: %s\n", devices[count]);
                    count++;
                }
            }
        }
    }

    closedir(dir);
    return count;
}
// 检查挂载点是否已被挂载
static int is_mounted(const char *mount_point) {
    FILE *fp = fopen("/proc/mounts", "r");
    if (!fp) {
        return 0;
    }
    
    char line[256];
    int mounted = 0;
    while (fgets(line, sizeof(line), fp)) {
        char mount_path[256];
        if (sscanf(line, "%*s %255s", mount_path) == 1) {
            if (strcmp(mount_path, mount_point) == 0) {
                mounted = 1;
                break;
            }
        }
    }
    fclose(fp);
    return mounted;
}

// 获取挂载点当前挂载的设备
static int get_mounted_device(const char *mount_point, char *device, size_t device_len) {
    FILE *fp = fopen("/proc/mounts", "r");
    if (!fp) {
        return 0;
    }
    
    char line[256];
    int found = 0;
    while (fgets(line, sizeof(line), fp)) {
        char mount_dev[256], mount_path[256];
        if (sscanf(line, "%255s %255s", mount_dev, mount_path) == 2) {
            if (strcmp(mount_path, mount_point) == 0) {
                snprintf(device, device_len, "%s", mount_dev);
                found = 1;
                break;
            }
        }
    }
    fclose(fp);
    return found;
}

/* 尝试指定类型挂载；成功返回 1 */
static int try_mount_type(const char *device, const char *mount_point, const char *fstype)
{
    char cmd[256];
    int ret;

    if (fstype && fstype[0])
        snprintf(cmd, sizeof(cmd), "mount -t %s %s %s", fstype, device, mount_point);
    else
        snprintf(cmd, sizeof(cmd), "mount %s %s", device, mount_point);

    ret = system(cmd);
    if (ret == 0) {
        printf("[mount_device] Mounted %s -> %s (type=%s)\n",
               device, mount_point, fstype && fstype[0] ? fstype : "auto");
        return 1;
    }
    printf("[mount_device] mount -t %s %s failed, ret=%d\n",
           fstype && fstype[0] ? fstype : "auto", device, ret);
    return 0;
}

// 挂载设备。update.img ~8GiB 超过 FAT32 单文件上限，升级介质常用 exFAT；
// 裸 mount 在 busybox 上常探测失败，必须按类型显式尝试。
int mount_device(const char *device, const char *mount_point) {
    char cmd[256];
    char probed[64] = {0};
    FILE *fp;
    
    // 检查挂载点是否已被挂载
    if (is_mounted(mount_point)) {
        char current_device[256];
        if (get_mounted_device(mount_point, current_device, sizeof(current_device))) {
            // 如果已经挂载的是目标设备，直接返回成功
            if (strcmp(current_device, device) == 0) {
                printf("[mount_device] Device %s already mounted at %s\n", device, mount_point);
                return 1;
            }
            // 如果挂载的是其他设备，先卸载
            printf("[mount_device] Unmounting existing device %s from %s\n", current_device, mount_point);
            umount_device(mount_point);
        }
    }
    
    // 创建挂载点
    snprintf(cmd, sizeof(cmd), "mkdir -p %s", mount_point);
    int ret = system(cmd);
    if (ret != 0) {
        printf("[mount_device] Failed to create mount point %s, ret=%d\n", mount_point, ret);
        return 0;
    }

    /* blkid 探测（exfat/vfat/ntfs…） */
    snprintf(cmd, sizeof(cmd), "blkid -o value -s TYPE %s 2>/dev/null", device);
    fp = popen(cmd, "r");
    if (fp) {
        if (fgets(probed, sizeof(probed), fp)) {
            size_t n = strlen(probed);
            while (n > 0 && (probed[n - 1] == '\n' || probed[n - 1] == '\r'))
                probed[--n] = '\0';
        }
        pclose(fp);
    }
    if (probed[0])
        printf("[mount_device] blkid %s => %s\n", device, probed);

    if (probed[0] && try_mount_type(device, mount_point, probed))
        return 1;

    /* 探测失败或挂载失败：按常见类型回退。exFAT 放最前（大 update.img 场景） */
    {
        const char *fallbacks[] = {
            "exfat", "vfat", "msdos", "ntfs3", "ntfs", NULL
        };
        int i;
        for (i = 0; fallbacks[i]; i++) {
            if (probed[0] && strcmp(probed, fallbacks[i]) == 0)
                continue; /* 刚试过 */
            if (try_mount_type(device, mount_point, fallbacks[i]))
                return 1;
        }
    }

    /* 最后再试一次无类型 */
    if (try_mount_type(device, mount_point, NULL))
        return 1;

    printf("[mount_device] Failed to mount %s to %s\n", device, mount_point);
    return 0;
}

// 卸载设备
void umount_device(const char *mount_point) {
    char cmd[256];
    snprintf(cmd, sizeof(cmd), "umount %s 2>/dev/null", mount_point);
    system(cmd);
}

/* 排序：U 盘分区(sdXn) > U 盘整盘(sdX) > TF(mmcblk1p*) */
static int storage_pref(const char *path)
{
    const char *name = strrchr(path, '/');
    name = name ? name + 1 : path;
    if (strncmp(name, "sd", 2) == 0) {
        size_t n = strlen(name);
        if (n > 3)
            return 0;
        return 1;
    }
    if (strstr(path, "mmcblk1p"))
        return 2;
    return 9;
}

static void sort_storage_devices(char devices[][32], int count)
{
    int i, j;
    for (i = 0; i < count; i++) {
        for (j = i + 1; j < count; j++) {
            if (storage_pref(devices[j]) < storage_pref(devices[i])) {
                char tmp[32];
                memcpy(tmp, devices[i], sizeof(tmp));
                memcpy(devices[i], devices[j], sizeof(tmp));
                memcpy(devices[j], tmp, sizeof(tmp));
            }
        }
    }
}

// 选择并可挂载的备份/升级介质：
// - 轮询等待 USB 枚举（recovery 里插拔常有延迟）
// - 按优先级逐个尝试挂载，避免「选到 U 盘却挂不上、TF 明明可用」
// 成功：设备已挂到 mount_point，路径写入 out_device，返回 1
// 失败：返回 0；若曾发现节点但都挂不上，*saw_device=1
/* retries：升级可多等 USB 枚举；备份/恢复入口应小（避免一进页面就卡住数秒） */
int select_and_mount_storage(char *out_device, size_t out_len,
                             const char *mount_point, int *saw_device,
                             int retries)
{
    char devices[8][32];
    int attempt;
    int max_attempts = retries > 0 ? retries : 1;

    if (saw_device)
        *saw_device = 0;
    if (out_device && out_len)
        out_device[0] = '\0';

    for (attempt = 0; attempt < max_attempts; attempt++) {
        int device_count = find_removable_devices(devices, 8);
        int i;

        if (device_count > 0 && saw_device)
            *saw_device = 1;

        sort_storage_devices(devices, device_count);

        for (i = 0; i < device_count; i++) {
            printf("[select_and_mount_storage] try %s (attempt %d/%d)\n",
                   devices[i], attempt + 1, max_attempts);
            if (mount_device(devices[i], mount_point)) {
                snprintf(out_device, out_len, "%s", devices[i]);
                printf("[select_and_mount_storage] mounted %s -> %s\n",
                       out_device, mount_point);
                return 1;
            }
        }

        /* 已有节点却挂不上时不必空等满 retries；无节点才 sleep 再扫 */
        if (device_count > 0)
            break;
        if (attempt + 1 < max_attempts)
            usleep(500 * 1000);
    }

    printf("[select_and_mount_storage] no usable storage after retries\n");
    return 0;
}

/* 兼容旧调用：只挑设备名，不挂载（优先 USB）；快速返回，不空等 */
int select_backup_device(char *out_device, size_t out_len) {
    char devices[8][32];
    int device_count = find_removable_devices(devices, 8);

    if (device_count > 0) {
        sort_storage_devices(devices, device_count);
        snprintf(out_device, out_len, "%s", devices[0]);
        printf("[select_backup_device] Selected %s\n", out_device);
        return 1;
    }

    printf("[select_backup_device] No removable devices found\n");
    return 0;
}

// ---------------- 查找更新包文件 ----------------
// 新版：使用 RK 工具打包的 update.img（RKFW + RKAF 格式，单文件）。
// 兼容查找：优先 update.img，找不到再退回旧版命名:
//      <prefix>_v<VERSION>.md5.<HASH>.img
// 其中 <prefix> 以 "unihiker" 开头，允许带型号后缀：
//      unihiker_v0.5.0.md5.<hash>.img
//      unihikerM10_v0.5.0.md5.<hash>.img
//      unihikerM20_v0.5.0.md5.<hash>.img
// 板子型号匹配通过升级前的分区表对比 (check_partition_layout) 兜底，
// 所以这里只放宽文件名识别，不在文件名层面校验型号。
// 版本号采用点分十进制数值比较 (semver 风格)，避免 v10.0.0 < v2.0.0 的字典序坑。

// 比较 a 与 b 两个点分十进制版本字符串。a>b 返回正，a<b 返回负，相等返回 0
static int version_cmp(const char *a, const char *b) {
    while (*a || *b) {
        unsigned long va = 0, vb = 0;
        while (*a >= '0' && *a <= '9') { va = va * 10 + (unsigned long)(*a - '0'); a++; }
        while (*b >= '0' && *b <= '9') { vb = vb * 10 + (unsigned long)(*b - '0'); b++; }
        if (va != vb) return (va < vb) ? -1 : 1;
        if (*a == '.') a++;
        if (*b == '.') b++;
        if (*a == '\0' && *b == '\0') break;
        if (*a == '\0') return -1;
        if (*b == '\0') return 1;
    }
    return 0;
}

char* find_update_image(const char *mount_point) {
    DIR *dir;
    struct dirent *entry;
    static char image_path[256];

    // 1. 优先找 update.img
    snprintf(image_path, sizeof(image_path), "%s/update.img", mount_point);
    if (access(image_path, R_OK) == 0) {
        printf("[find_update_image] Found update.img: %s\n", image_path);
        return strdup(image_path);
    }

    // 2. 退回兼容旧版命名 unihiker*_v<VER>.md5.<HASH>.img
    dir = opendir(mount_point);
    if (!dir) {
        printf("[find_update_image] Failed to open %s: %s\n", mount_point, strerror(errno));
        return NULL;
    }

    char *latest_version = NULL;
    char *latest_path = NULL;
    while ((entry = readdir(dir)) != NULL) {
        const char *name = entry->d_name;
        size_t nlen = strlen(name);

        // 必须以 "unihiker" 开头
        if (strncmp(name, "unihiker", 8) != 0) continue;
        // 必须以 ".img" 结尾
        if (nlen < 4 || strcmp(name + nlen - 4, ".img") != 0) continue;
        // 必须含 "_v" 作为版本号起点（在 unihiker 前缀之后）
        const char *vmark = strstr(name + 8, "_v");
        if (!vmark) continue;
        const char *vstart = vmark + 2;
        // 必须含 ".md5." 紧随版本号
        const char *mdot = strstr(vstart, ".md5.");
        if (!mdot) continue;
        // 截出版本字符串
        size_t vlen = (size_t)(mdot - vstart);
        if (vlen == 0 || vlen >= 32) continue;
        char v[32];
        memcpy(v, vstart, vlen);
        v[vlen] = '\0';

        if (!latest_version || version_cmp(v, latest_version) > 0) {
            if (latest_version) free(latest_version);
            if (latest_path) free(latest_path);
            latest_version = strdup(v);
            snprintf(image_path, sizeof(image_path), "%s/%s", mount_point, name);
            latest_path = strdup(image_path);
        }
    }
    closedir(dir);
    if (latest_version) free(latest_version);
    if (latest_path) {
        printf("[find_update_image] Found legacy image: %s\n", latest_path);
        return latest_path;
    }
    return NULL;
}


// ---------------- 把 update.img 中的一个分区写入 mmc ----------------
// 从 img_fd 的 src_off 起读 size 字节，写入 mmc_fd 的 dst_off。
// U 盘读大包时 EHCI 易 reset/EIO：读失败短退避重试，块稍小减轻总线压力。
#define COPY_IMG_BUF       (64 * 1024)
#define COPY_IMG_READ_TRY  8

static int copy_image_region(int img_fd, off_t src_off, off_t size,
                             int mmc_fd, off_t dst_off,
                             off_t *bytes_done, off_t total_bytes,
                             const char *progress_file)
{
    if (lseek(img_fd, src_off, SEEK_SET) == (off_t)-1) {
        perror("lseek img");
        return -1;
    }
    if (lseek(mmc_fd, dst_off, SEEK_SET) == (off_t)-1) {
        perror("lseek mmc");
        return -1;
    }

    char buf[COPY_IMG_BUF];
    off_t left = size;
    off_t img_pos = src_off;
    off_t last_report = -1;
    while (left > 0) {
        size_t want = (left > (off_t)sizeof(buf)) ? sizeof(buf) : (size_t)left;
        ssize_t r = -1;
        int try;

        for (try = 0; try < COPY_IMG_READ_TRY; try++) {
            if (lseek(img_fd, img_pos, SEEK_SET) == (off_t)-1) {
                perror("lseek img retry");
                return -1;
            }
            r = read(img_fd, buf, want);
            if (r > 0)
                break;
            if (r == 0) {
                printf("[copy_image_region] unexpected EOF at off=%lld left=%lld\n",
                       (long long)img_pos, (long long)left);
                return -1;
            }
            /* EINTR/EIO/EAGAIN：U 盘抖动时常见，退避再读 */
            printf("[copy_image_region] read fail try=%d/%d off=%lld: %s\n",
                   try + 1, COPY_IMG_READ_TRY, (long long)img_pos, strerror(errno));
            usleep(200000 * (try + 1)); /* 0.2s, 0.4s, ... */
        }
        if (r <= 0) {
            perror("read img");
            return -1;
        }

        ssize_t w = 0;
        while (w < r) {
            ssize_t n = write(mmc_fd, buf + w, (size_t)(r - w));
            if (n <= 0) { perror("write mmc"); return -1; }
            w += n;
        }
        left -= r;
        img_pos += r;

        if (bytes_done && total_bytes > 0) {
            *bytes_done += r;
            int p = (int)((*bytes_done) * 100 / total_bytes);
            if (p > 99) p = 99;
            if (p != last_report) {
                last_report = p;
                FILE *fp = fopen(progress_file, "w");
                if (fp) { fprintf(fp, "%d\n", p); fclose(fp); }
            }
        }
    }
    return 0;
}

// ---------------- RKFW/RKAF 解析并烧录 update.img ----------------
// update.img 布局：
//   [0x00] RKFW header (0x66 bytes)
//          @0x19: u32 boot_offset = 0x66
//          @0x1D: u32 boot_size  (= MiniLoaderAll.bin 大小)
//   [boot_offset .. boot_offset+boot_size]  loader file
//   [boot_offset+boot_size ..]              firmware.img (RKAF):
//          [0x00] "RKAF"
//          [0x88] u32 num_parts
//          [0x8C + i*112] part[i] (每个 112 字节，afptool/update_part_t)：
//                  [0]   name[32]
//                  [32]  file[60]
//                  [92]  u32 nand_size      (sectors，分区容量)
//                  [96]  u32 pos            (offset in firmware.img, bytes)
//                  [100] u32 nand_addr      (sectors, 0xFFFFFFFF = loader area)
//                  [104] u32 padded_size    (sectors)
//                  [108] u32 image_size     (bytes，仅低 32 位；>4GiB 时为 size mod 2^32)
//
// 处理策略（白名单，确保 recovery 路径不被破坏）：
//   - 只烧 name == "boot" 和 name == "rootfs"
//   - 其它一律跳过（uboot/trust/misc/recovery/parameter/bootloader 都保留原值）
//   - 这样即使新固件有问题，按 RST 按钮仍能进 recovery 重新升级
//   - image_size 仅有 u32：用包内该 part 实际跨度算出真实长度（见 rkaf_effective_image_size）
static uint32_t le32_at(const unsigned char *p) {
    return (uint32_t)p[0] |
           ((uint32_t)p[1] << 8) |
           ((uint32_t)p[2] << 16) |
           ((uint32_t)p[3] << 24);
}

/* 计算 RKAF part 的实际写入长度（由包内布局得出，不是瞎加 4GiB）。
 *
 * 事实：
 *   - afptool 会把完整文件打进包；
 *   - 但表项 image_size 只有 u32，真长 >= 4GiB 时存的是低 32 位；
 *   - 包内「本 part 起点 → 下一 part / EOF」的跨度才是数据占位上界
 *     （末尾可能有对齐空洞或 rkImageMaker 的 MD5 尾，通常远小于 4GiB）。
 *
 * 算法：
 *   lim  = min(包内跨度, 分区容量)     ← 实际上界
 *   size = lim - (lim - size_lo) % 2^32 ← 从跨度去掉尾部碎片，使低 32 位与表项一致
 *
 * 不会写穿分区（有 cap），也不会把小 part 的对齐填充当成数据
 * （填充 << 4GiB 时 size 就等于 size_lo）。 */
static uint64_t rkaf_effective_image_size(uint32_t size_lo,
                                          uint64_t avail_bytes,
                                          uint64_t part_cap_bytes)
{
    uint64_t lim = avail_bytes;
    if (part_cap_bytes > 0 && part_cap_bytes < lim)
        lim = part_cap_bytes;
    if (lim < (uint64_t)size_lo)
        return (uint64_t)size_lo; /* 包被截断等异常：退回表项，后续拷贝会失败 */
    /* 与 size_lo + (((lim-size_lo)>>32)<<32) 等价，但语义是「从实际跨度扣尾部」 */
    return lim - ((lim - (uint64_t)size_lo) & 0xffffffffULL);
}

static uint64_t le64_at(const unsigned char *p) {
    return (uint64_t)le32_at(p) | ((uint64_t)le32_at(p + 4) << 32);
}

// ---------------- 分区表兼容性检查 ----------------
// 升级前对比 update.img 内 parameter.txt 描述的分区布局
// 与板子 /dev/mmcblk0(eMMC) 上当前 GPT 是否一致；不一致则禁止升级。

struct layout_entry {
    char     name[33];
    uint32_t start_lba;
    uint32_t size_lba;   // 0xFFFFFFFF 表示 "-@offset" 即扩展到磁盘末尾
};

// 把 RKAF 里某个 part 整片读到内存（用于读 parameter.txt 内容）
static int extract_part_data(int img_fd, off_t fw_off,
                              uint32_t num_parts, const char *target_name,
                              char **out_buf, size_t *out_size) {
    for (uint32_t i = 0; i < num_parts; i++) {
        off_t poff = fw_off + 0x8c + (off_t)i * 112;
        if (lseek(img_fd, poff, SEEK_SET) == (off_t)-1) return -1;
        unsigned char pe[112];
        if (read(img_fd, pe, sizeof(pe)) != (ssize_t)sizeof(pe)) return -1;
        char name[33] = {0};
        memcpy(name, pe, 32);
        if (strcmp(name, target_name) != 0) continue;
        uint32_t pos  = le32_at(pe + 96);
        uint32_t size = le32_at(pe + 108);
        if (size == 0 || size > 1 * 1024 * 1024) return -1;  // parameter 不可能 >1MB
        char *buf = (char *)malloc(size + 1);
        if (!buf) return -1;
        if (lseek(img_fd, fw_off + pos, SEEK_SET) == (off_t)-1) { free(buf); return -1; }
        if (read(img_fd, buf, size) != (ssize_t)size) { free(buf); return -1; }
        buf[size] = '\0';
        *out_buf = buf;
        *out_size = size;
        return 0;
    }
    return -1;
}

// 解析 parameter.txt 的 mtdparts= 段，得到分区布局
// 形如: mtdparts=rk29xxnand:0x1000@0x2000(uboot),...,-@0x1056000(overlayfs)
static int parse_parameter_layout(const char *buf,
                                   struct layout_entry *out, int max_n, int *out_n) {
    *out_n = 0;
    const char *p = strstr(buf, "mtdparts=");
    if (!p) return -1;
    p = strchr(p, ':');
    if (!p) return -1;
    p++;
    int n = 0;
    while (*p && n < max_n) {
        while (*p == ' ' || *p == ',') p++;
        if (*p == '\0' || *p == '\n' || *p == '\r') break;
        uint32_t sz;
        char *endp;
        if (*p == '-') {
            sz = 0xFFFFFFFFu;
            p++;
        } else {
            sz = (uint32_t)strtoul(p, &endp, 0);
            if (endp == p) return -1;
            p = endp;
        }
        if (*p != '@') return -1;
        p++;
        uint32_t off = (uint32_t)strtoul(p, &endp, 0);
        if (endp == p) return -1;
        p = endp;
        if (*p != '(') return -1;
        p++;
        int i = 0;
        // Rockchip 允许在分区名后加 ":grow"/":fixed" 等修饰符（例如
        // overlayfs:grow），表示该分区应扩展到剩余空间。比对 GPT 时这些
        // 修饰符不参与名字，所以解析时遇到 ':' 就截断。
        while (*p && *p != ')' && *p != ':' && i < 32) {
            out[n].name[i++] = *p++;
        }
        out[n].name[i] = '\0';
        // 把括号内剩余的修饰符（包括前导 ':'）跳掉
        while (*p && *p != ')') p++;
        if (*p != ')') return -1;
        p++;
        out[n].start_lba = off;
        out[n].size_lba  = sz;
        n++;
    }
    *out_n = n;
    return (n > 0) ? 0 : -1;
}

// 读 /dev/mmcblk0(eMMC) GPT 得到当前分区布局
static int read_gpt_layout(const char *device,
                            struct layout_entry *out, int max_n, int *out_n) {
    *out_n = 0;
    int fd = open(device, O_RDONLY);
    if (fd < 0) return -1;

    unsigned char hdr[512];
    if (lseek(fd, 512, SEEK_SET) == (off_t)-1 || read(fd, hdr, 512) != 512) {
        close(fd); return -1;
    }
    if (memcmp(hdr, "EFI PART", 8) != 0) { close(fd); return -1; }
    uint64_t pe_lba  = le64_at(hdr + 72);
    uint32_t pe_num  = le32_at(hdr + 80);
    uint32_t pe_size = le32_at(hdr + 84);
    if (pe_num == 0 || pe_num > 128) pe_num = 128;
    if (pe_size < 128 || pe_size > 512) { close(fd); return -1; }
    if (lseek(fd, (off_t)pe_lba * 512, SEEK_SET) == (off_t)-1) { close(fd); return -1; }

    int n = 0;
    for (uint32_t i = 0; i < pe_num && n < max_n; i++) {
        unsigned char ent[512];
        if (read(fd, ent, pe_size) != (ssize_t)pe_size) break;
        int type_empty = 1;
        for (int k = 0; k < 16; k++) if (ent[k] != 0) { type_empty = 0; break; }
        if (type_empty) continue;
        uint64_t first = le64_at(ent + 32);
        uint64_t last  = le64_at(ent + 40);
        if (first == 0 && last == 0) continue;
        char name[37] = {0};
        for (int k = 0; k < 36; k++) {
            uint16_t c = (uint16_t)ent[56 + k * 2] | ((uint16_t)ent[56 + k * 2 + 1] << 8);
            if (c == 0) break;
            name[k] = (c < 128) ? (char)c : '?';
        }
        strncpy(out[n].name, name, 32);
        out[n].name[32] = '\0';
        out[n].start_lba = (uint32_t)first;
        out[n].size_lba  = (uint32_t)(last - first + 1);
        n++;
    }
    close(fd);
    *out_n = n;
    return 0;
}

/* 按名查找 GPT 分区；找到返回 0 并写入 *out，未找到返回 -1。 */
static int gpt_find_part(const struct layout_entry *gpt, int gpt_n,
                         const char *name, struct layout_entry *out)
{
    if (!gpt || !name || !out)
        return -1;
    for (int i = 0; i < gpt_n; i++) {
        if (strcmp(gpt[i].name, name) != 0)
            continue;
        *out = gpt[i];
        return 0;
    }
    return -1;
}

/* -------- 写入计划：RKAF boot/rootfs 必须落在已核对的板上 GPT 分区内 -------- */
#define FW_PART_MAX 64

struct fw_part_desc {
    char name[33];
    char path[61];
    uint32_t nand_addr;
    uint32_t nand_size;    /* RKAF 表项 sectors，仅作参考 */
    uint32_t image_pos;
    uint32_t image_size_lo;
    uint64_t image_size;   /* 按包内跨度算出的有效长度 */
    int      skip;         /* 非 boot/rootfs 或不可写 */
};

/* 校验可写计划：boot、rootfs 须恰好各一条，且地址/长度落在同名 GPT 内。 */
static int validate_fw_write_plan(const struct fw_part_desc *parts, uint32_t num_parts,
                                  const struct layout_entry *gpt, int gpt_n,
                                  char *errmsg, size_t errsize)
{
    int boot_i = -1, rootfs_i = -1;

    for (uint32_t i = 0; i < num_parts; i++) {
        if (parts[i].skip)
            continue;
        if (strcmp(parts[i].name, "boot") == 0) {
            if (boot_i >= 0) {
                snprintf(errmsg, errsize, "duplicate boot");
                return -1;
            }
            boot_i = (int)i;
        } else if (strcmp(parts[i].name, "rootfs") == 0) {
            if (rootfs_i >= 0) {
                snprintf(errmsg, errsize, "duplicate rootfs");
                return -1;
            }
            rootfs_i = (int)i;
        } else {
            snprintf(errmsg, errsize, "unexpected part");
            return -1;
        }
    }

    if (boot_i < 0 && rootfs_i < 0) {
        snprintf(errmsg, errsize, "need boot+rootfs");
        return -1;
    }
    if (boot_i < 0) {
        snprintf(errmsg, errsize, "missing boot");
        return -1;
    }
    if (rootfs_i < 0) {
        snprintf(errmsg, errsize, "missing rootfs");
        return -1;
    }

    const int idxs[2] = { boot_i, rootfs_i };
    for (int k = 0; k < 2; k++) {
        const struct fw_part_desc *p = &parts[idxs[k]];
        struct layout_entry ge;
        if (gpt_find_part(gpt, gpt_n, p->name, &ge) != 0) {
            snprintf(errmsg, errsize, "%s missing", p->name);
            return -1;
        }
        if (p->nand_addr != ge.start_lba) {
            printf("[write-plan] %s addr: rkaf=0x%x gpt=0x%x\n",
                   p->name, p->nand_addr, ge.start_lba);
            snprintf(errmsg, errsize, "%s addr mismatch", p->name);
            return -1;
        }
        uint64_t part_bytes = (uint64_t)ge.size_lba * 512ULL;
        if (p->image_size == 0 || p->image_size > part_bytes) {
            printf("[write-plan] %s size %llu > gpt %llu\n",
                   p->name,
                   (unsigned long long)p->image_size,
                   (unsigned long long)part_bytes);
            snprintf(errmsg, errsize, "%s too large", p->name);
            return -1;
        }
        /* 终点不越出分区（与 size 检查等价，显式断言） */
        uint64_t end = (uint64_t)p->nand_addr * 512ULL + p->image_size;
        uint64_t part_end = (uint64_t)ge.start_lba * 512ULL + part_bytes;
        if (end > part_end) {
            snprintf(errmsg, errsize, "%s too large", p->name);
            return -1;
        }
        printf("[write-plan] %s OK LBA=0x%x size=%llu / gpt=%llu\n",
               p->name, p->nand_addr,
               (unsigned long long)p->image_size,
               (unsigned long long)part_bytes);
    }
    return 0;
}

/*
 * 从已定位的 RKAF 填 parts[]：白名单标记 skip，并按包内跨度算有效 image_size。
 * 成功返回 0，*out_n = num_parts；失败返回 -1。
 */
static int prepare_fw_write_parts(int img_fd, off_t fw_off, uint32_t num_parts,
                                  off_t img_file_size,
                                  struct fw_part_desc *parts, uint32_t *out_n,
                                  off_t *total_bytes_out)
{
    if (num_parts == 0 || num_parts > FW_PART_MAX)
        return -1;
    memset(parts, 0, sizeof(*parts) * num_parts);

    for (uint32_t i = 0; i < num_parts; i++) {
        off_t poff = fw_off + 0x8c + (off_t)i * 112;
        if (lseek(img_fd, poff, SEEK_SET) == (off_t)-1)
            return -1;
        unsigned char pe[112];
        if (read(img_fd, pe, sizeof(pe)) != (ssize_t)sizeof(pe))
            return -1;
        memcpy(parts[i].name, pe, 32);
        memcpy(parts[i].path, pe + 32, 60);
        parts[i].nand_size     = le32_at(pe + 92);
        parts[i].image_pos     = le32_at(pe + 96);
        parts[i].nand_addr     = le32_at(pe + 100);
        parts[i].image_size_lo = le32_at(pe + 108);
        parts[i].image_size    = parts[i].image_size_lo;

        if (!(strcmp(parts[i].name, "boot")   == 0 ||
              strcmp(parts[i].name, "rootfs") == 0) ||
            parts[i].nand_addr == 0xFFFFFFFFu)
        {
            parts[i].skip = 1;
        }
    }

    off_t total = 0;
    for (uint32_t i = 0; i < num_parts; i++) {
        if (parts[i].skip)
            continue;

        off_t src = fw_off + (off_t)parts[i].image_pos;
        if (src < fw_off || src >= img_file_size)
            return -1;
        off_t limit = img_file_size;
        for (uint32_t j = 0; j < num_parts; j++) {
            if (j == i)
                continue;
            off_t other = fw_off + (off_t)parts[j].image_pos;
            if (other > src && other < limit)
                limit = other;
        }
        uint64_t avail = (uint64_t)(limit - src);
        uint64_t part_cap = (uint64_t)parts[i].nand_size * 512ULL;
        uint64_t size = rkaf_effective_image_size(parts[i].image_size_lo, avail, part_cap);
        parts[i].image_size = size;
        if (size == 0) {
            parts[i].skip = 1;
            continue;
        }
        if (size > avail)
            return -1;
        total += (off_t)size;
    }

    *out_n = num_parts;
    if (total_bytes_out)
        *total_bytes_out = total;
    return 0;
}

/* 打开镜像，解析 RKFW/RKAF，准备 parts（供预检/写入共用）。失败时写 errmsg。 */
static int open_fw_image_parts(const char *image_path,
                               int *out_fd, off_t *out_fw_off,
                               struct fw_part_desc *parts, uint32_t *out_n,
                               off_t *total_bytes_out,
                               char *errmsg, size_t errsize)
{
    int img_fd = open(image_path, O_RDONLY);
    if (img_fd < 0) {
        snprintf(errmsg, errsize, "open update.img fail");
        return -1;
    }

    unsigned char rkfw[0x66];
    if (read(img_fd, rkfw, sizeof(rkfw)) != (ssize_t)sizeof(rkfw) ||
        memcmp(rkfw, "RKFW", 4) != 0) {
        close(img_fd);
        snprintf(errmsg, errsize, "bad RKFW header");
        return -1;
    }
    uint32_t boot_off = le32_at(rkfw + 0x19);
    uint32_t boot_sz  = le32_at(rkfw + 0x1D);
    off_t fw_off = (off_t)boot_off + (off_t)boot_sz;

    if (lseek(img_fd, fw_off, SEEK_SET) == (off_t)-1) {
        close(img_fd);
        snprintf(errmsg, errsize, "bad RKAF header");
        return -1;
    }
    unsigned char rkaf[0x8c];
    if (read(img_fd, rkaf, sizeof(rkaf)) != (ssize_t)sizeof(rkaf) ||
        memcmp(rkaf, "RKAF", 4) != 0) {
        close(img_fd);
        snprintf(errmsg, errsize, "bad RKAF header");
        return -1;
    }
    uint32_t num_parts = le32_at(rkaf + 0x88);
    if (num_parts == 0 || num_parts > FW_PART_MAX) {
        close(img_fd);
        snprintf(errmsg, errsize, "bad num_parts");
        return -1;
    }

    struct stat img_st;
    if (fstat(img_fd, &img_st) != 0 || img_st.st_size <= 0) {
        close(img_fd);
        snprintf(errmsg, errsize, "bad image size");
        return -1;
    }

    if (prepare_fw_write_parts(img_fd, fw_off, num_parts, img_st.st_size,
                               parts, out_n, total_bytes_out) != 0) {
        close(img_fd);
        snprintf(errmsg, errsize, "bad part table");
        return -1;
    }

    *out_fd = img_fd;
    *out_fw_off = fw_off;
    return 0;
}

/* 预检：只验证写入计划，不写盘。0=可写，-1=拒绝（errmsg 供 UI）。 */
static int check_firmware_write_plan(const char *image_path,
                                     char *errmsg, size_t errsize)
{
    struct fw_part_desc parts[FW_PART_MAX];
    uint32_t num_parts = 0;
    off_t total = 0;
    int img_fd = -1;
    off_t fw_off = 0;

    if (open_fw_image_parts(image_path, &img_fd, &fw_off, parts, &num_parts,
                            &total, errmsg, errsize) != 0)
        return -1;
    close(img_fd);

    struct layout_entry gpt[16];
    int gpt_n = 0;
    if (read_gpt_layout("/dev/mmcblk0", gpt, 16, &gpt_n) != 0) {
        snprintf(errmsg, errsize, "read board GPT fail");
        return -1;
    }
    return validate_fw_write_plan(parts, num_parts, gpt, gpt_n, errmsg, errsize);
}

// 主入口：返回 0 表示一致可以升级；返回 -1 并把详细原因写到 errmsg
// 对比规则：以 update.img 的 parameter.txt 为基准，每个分区都必须在板子 GPT 中
// 存在，且 start_lba 一致；非 "-@" 的还必须 size_lba 一致。
int check_partition_layout(const char *image_path, char *errmsg, size_t errsize) {
    int img_fd = open(image_path, O_RDONLY);
    if (img_fd < 0) { snprintf(errmsg, errsize, "open update.img fail"); return -1; }

    unsigned char rkfw[0x66];
    if (read(img_fd, rkfw, sizeof(rkfw)) != (ssize_t)sizeof(rkfw) ||
        memcmp(rkfw, "RKFW", 4) != 0) {
        close(img_fd); snprintf(errmsg, errsize, "bad RKFW header"); return -1;
    }
    uint32_t boot_off = le32_at(rkfw + 0x19);
    uint32_t boot_sz  = le32_at(rkfw + 0x1D);
    off_t fw_off = (off_t)boot_off + (off_t)boot_sz;

    if (lseek(img_fd, fw_off, SEEK_SET) == (off_t)-1) { close(img_fd); return -1; }
    unsigned char rkaf[0x8c];
    if (read(img_fd, rkaf, sizeof(rkaf)) != (ssize_t)sizeof(rkaf) ||
        memcmp(rkaf, "RKAF", 4) != 0) {
        close(img_fd); snprintf(errmsg, errsize, "bad RKAF header"); return -1;
    }
    uint32_t num_parts = le32_at(rkaf + 0x88);
    if (num_parts == 0 || num_parts > 64) {
        close(img_fd); snprintf(errmsg, errsize, "bad num_parts"); return -1;
    }

    char *param_buf = NULL;
    size_t param_size = 0;
    if (extract_part_data(img_fd, fw_off, num_parts, "parameter",
                          &param_buf, &param_size) != 0) {
        close(img_fd); snprintf(errmsg, errsize, "no parameter in img"); return -1;
    }
    close(img_fd);

    // 兼容带 'PARM' 8 字节头的情况
    const char *text = param_buf;
    if (param_size > 8 && memcmp(param_buf, "PARM", 4) == 0) {
        text = param_buf + 8;
    }

    struct layout_entry desired[16];
    int desired_n = 0;
    if (parse_parameter_layout(text, desired, 16, &desired_n) != 0) {
        free(param_buf);
        snprintf(errmsg, errsize, "parse mtdparts fail");
        return -1;
    }
    free(param_buf);

    struct layout_entry current[16];
    int current_n = 0;
    if (read_gpt_layout("/dev/mmcblk0", current, 16, &current_n) != 0) {
        snprintf(errmsg, errsize, "read board GPT fail");
        return -1;
    }

    printf("[layout-check] desired %d parts, current %d parts\n", desired_n, current_n);
    for (int i = 0; i < desired_n; i++) {
        // overlay/overlayfs 是用户数据分区，尺寸/位置可能因 SD/eMMC 容量不同，
        // 跳过对比，避免误判。
        if (strcmp(desired[i].name, "overlay")   == 0 ||
            strcmp(desired[i].name, "overlayfs") == 0 ||
            strcmp(desired[i].name, "userdata")  == 0) {
            printf("[layout-check] skip %s\n", desired[i].name);
            continue;
        }
        int found = 0;
        for (int j = 0; j < current_n; j++) {
            if (strcmp(desired[i].name, current[j].name) != 0) continue;
            found = 1;
            if (desired[i].start_lba != current[j].start_lba) {
                printf("[layout-check] %s start: img=0x%x board=0x%x\n",
                       desired[i].name, desired[i].start_lba, current[j].start_lba);
                snprintf(errmsg, errsize, "%s start differ", desired[i].name);
                return -1;
            }
            if (desired[i].size_lba != 0xFFFFFFFFu &&
                desired[i].size_lba != current[j].size_lba) {
                printf("[layout-check] %s size: img=0x%x board=0x%x\n",
                       desired[i].name, desired[i].size_lba, current[j].size_lba);
                snprintf(errmsg, errsize, "%s size differ", desired[i].name);
                return -1;
            }
            break;
        }
        if (!found) {
            printf("[layout-check] %s missing on board\n", desired[i].name);
            snprintf(errmsg, errsize, "%s missing", desired[i].name);
            return -1;
        }
    }
    printf("[layout-check] OK\n");
    return 0;
}

int write_firmware(const char *image_path, int *progress) {
    const char *target_device = "/dev/mmcblk0"; /* eMMC */
    const char *progress_file = "/tmp/fw_progress";

    *progress = 0;
    FILE *fp0 = fopen(progress_file, "w");
    if (fp0) { fprintf(fp0, "0\n"); fclose(fp0); }

    struct fw_part_desc parts[FW_PART_MAX];
    uint32_t num_parts = 0;
    off_t total_bytes = 0;
    int img_fd = -1;
    off_t fw_off = 0;
    char plan_err[64];

    if (open_fw_image_parts(image_path, &img_fd, &fw_off, parts, &num_parts,
                            &total_bytes, plan_err, sizeof(plan_err)) != 0) {
        printf("[write_firmware] open/parse fail: %s\n", plan_err);
        return -1;
    }
    printf("[write_firmware] fw_off=0x%llx num_parts=%u total=%lld\n",
           (long long)fw_off, num_parts, (long long)total_bytes);

    for (uint32_t i = 0; i < num_parts; i++) {
        if (parts[i].skip) {
            printf("[write_firmware] part[%u] name=%-12s (skip)\n",
                   i, parts[i].name);
            continue;
        }
        printf("[write_firmware] part[%u] name=%-12s nand_addr=0x%08x "
               "image_pos=0x%08x size=%llu (lo=%u)\n",
               i, parts[i].name, parts[i].nand_addr, parts[i].image_pos,
               (unsigned long long)parts[i].image_size, parts[i].image_size_lo);
    }

    /* 开盘前：boot/rootfs 各一，且完全落在板上 GPT 同名分区内 */
    struct layout_entry gpt[16];
    int gpt_n = 0;
    if (read_gpt_layout(target_device, gpt, 16, &gpt_n) != 0) {
        printf("[write_firmware] read board GPT fail\n");
        close(img_fd);
        return -1;
    }
    if (validate_fw_write_plan(parts, num_parts, gpt, gpt_n,
                               plan_err, sizeof(plan_err)) != 0) {
        printf("[write_firmware] write plan rejected: %s\n", plan_err);
        close(img_fd);
        return -1;
    }
    if (total_bytes == 0) {
        printf("[write_firmware] nothing to write\n");
        close(img_fd);
        return -1;
    }

    // ---- 打开 mmc 设备并依次写入各 part ----
    int mmc_fd = open(target_device, O_WRONLY);
    if (mmc_fd < 0) {
        printf("[write_firmware] open %s: %s\n", target_device, strerror(errno));
        close(img_fd); return -1;
    }

    off_t done = 0;
    for (uint32_t i = 0; i < num_parts; i++) {
        if (parts[i].skip) continue;
        off_t src = fw_off + (off_t)parts[i].image_pos;
        off_t dst = (off_t)parts[i].nand_addr * 512;
        printf("[write_firmware] writing %s -> %s @LBA 0x%x (size %llu)\n",
               parts[i].name, target_device, parts[i].nand_addr,
               (unsigned long long)parts[i].image_size);
        if (copy_image_region(img_fd, src, (off_t)parts[i].image_size,
                              mmc_fd, dst, &done, total_bytes, progress_file) != 0) {
            printf("[write_firmware] copy %s failed\n", parts[i].name);
            (void)fsync(mmc_fd); /* 尽力落盘，仍按失败返回 */
            close(mmc_fd);
            close(img_fd);
            return -1;
        }
        /* 每写完一个分区刷一次，降低中途掉电窗口；失败则整次升级失败 */
        if (fsync(mmc_fd) != 0) {
            printf("[write_firmware] fsync after %s failed: %s\n",
                   parts[i].name, strerror(errno));
            close(mmc_fd);
            close(img_fd);
            return -1;
        }
    }
    if (fsync(mmc_fd) != 0) {
        printf("[write_firmware] final fsync failed: %s\n", strerror(errno));
        close(mmc_fd);
        close(img_fd);
        return -1;
    }
    close(mmc_fd);
    close(img_fd);

    *progress = 100;
    FILE *fp = fopen(progress_file, "w");
    if (fp) { fprintf(fp, "100\n"); fclose(fp); }
    return 0;
}

// ---------------- 兼容旧版升级流程（保留，目前 show_upgrade_page 已不调用）----------------
__attribute__((unused))
static int write_firmware_legacy_dd(const char *image_path, int *progress) {
    const int skip_bytes = 29 * 1024 * 1024;
    const char *target_device = "/dev/mmcblk0"; /* eMMC */
    const int total_seconds = 600;
    const char *progress_file = "/tmp/fw_progress";

    const char *block_size = "2M";
    const int block_size_bytes = 2 * 1024 * 1024;

    char dd_cmd[512];
    snprintf(dd_cmd, sizeof(dd_cmd),
        "dd if='%s' of='%s' bs=%s seek=%d skip=%d conv=fsync 2>&1",
        image_path, target_device, block_size,
        skip_bytes/block_size_bytes, skip_bytes/block_size_bytes);
    printf("[write_firmware_legacy_dd] Executing: %s\n", dd_cmd);

    pid_t dd_pid = fork();
    if (dd_pid == 0) {
        execl("/bin/sh", "sh", "-c", dd_cmd, NULL);
        exit(127);
    }

    int status = 0;
    int sec;
    for (sec = 0; sec < total_seconds; sec++) {
        pid_t wait_result = waitpid(dd_pid, &status, WNOHANG);
        if (wait_result > 0) {
            *progress = 100;
            FILE *fp = fopen(progress_file, "w");
            if (fp) { fprintf(fp, "%d\n", *progress); fclose(fp); }
            break;
        } else {
            *progress = (sec * 100) / total_seconds;
            if (*progress > 99) *progress = 99;
            FILE *fp = fopen(progress_file, "w");
            if (fp) { fprintf(fp, "%d\n", *progress); fclose(fp); }
            sleep(1);
        }
    }
    if (*progress < 100) {
        waitpid(dd_pid, &status, 0);
        *progress = 100;
        FILE *fp = fopen(progress_file, "w");
        if (fp) { fprintf(fp, "%d\n", *progress); fclose(fp); }
        printf("[write_firmware] progress : %d\n", *progress);
    }
    if (WIFEXITED(status) && WEXITSTATUS(status) == 0) {
        printf("[write_firmware] Firmware written successfully to %s\n", target_device);
        return 0;
    } else {
        printf("[write_firmware] dd failed\n");
        return -1;
    }
}
// ---------------- 升级系统页面显示 ----------------
void show_upgrade_page(int input_fd) {
    int running = 1;
    int anim_counter = 0;
    int progress = 0;
    int status = -1; // -1: 选择选项, 0: 查找设备, 1: 查找镜像, 2: 验证MD5, 3: 写入固件, 4: 完成, 5: 错误
    int erase_overlay = 0; // 是否擦除 overlay 用户分区，默认不勾选
    int result_keys_armed = 0; /* 进入完成/错误页后先清空缓冲，再接受按键 */
    char status_msg[64] = "";
    char layout_err[64] = {0};  // 分区表不一致时的具体原因
    char *image_path = NULL;
    pid_t child_pid = -1;

    /* 升级进行中丢弃输入，避免结束后被缓冲按键误触 */
    #define UPGRADE_DISCARD_KEYS() do { \
        struct input_event _ev; \
        while (read(input_fd, &_ev, sizeof(_ev)) == sizeof(_ev)) { } \
    } while (0)
    
    while (running) {
        anim_counter++;
        if (status == 3) { // 写入固件中
            FILE *fp = fopen("/tmp/fw_progress", "r");
            if (fp) {
                int p = 0;
                fscanf(fp, "%d", &p);
                progress = p;
                fclose(fp);
            }
        }
        /* 结果页文字统一由 rm_draw_upgrade 绘制，不再用旧 8x8 draw_text 叠一层 */
        rm_draw_upgrade(status, status_msg, progress, erase_overlay, layout_err);

        // 状态机处理
        if (status == -1) { // 选择选项界面
            result_keys_armed = 0;
            // 非阻塞按键读取
            struct input_event ev;
            while (read(input_fd, &ev, sizeof(ev)) == sizeof(ev)) {
                if (ev.type == EV_KEY && ev.value == 1) {
                    if (ev.code == KEY_A) {
                        // A键：切换勾选状态
                        erase_overlay = !erase_overlay;
                    } else if (ev.code == KEY_B) {
                        // B键：返回上一界面
                        running = 0;
                        break;
                    } else if (ev.code == KEY_HOME) {
                        // HOME：先找包并刷写，成功后再按勾选擦除 overlay
                        strcpy(status_msg, RT_FINDING_STORAGE);
                        status = 0;
                        UPGRADE_DISCARD_KEYS();
                    }
                }
            }
        } else if (status == 0) { // 查找并挂载设备（升级可多等 USB 枚举）
            UPGRADE_DISCARD_KEYS();
            char upgrade_device[32] = {0};
            int saw_device = 0;
            if (select_and_mount_storage(upgrade_device, sizeof(upgrade_device),
                                        "/mnt/", &saw_device, 10)) {
                strcpy(status_msg, RT_FINDING_UPDATE);
                status = 1;
            } else if (saw_device) {
                strcpy(status_msg, RT_CANNOT_MOUNT);
                snprintf(layout_err, sizeof(layout_err), "%s", RT_UPGRADE_EXFAT_1);
                status = 5;
            } else {
                strcpy(status_msg, RT_NO_STORAGE);
                status = 5;
            }
        } else if (status == 1) { // 查找镜像
            UPGRADE_DISCARD_KEYS();
            image_path = find_update_image("/mnt/");
            if (image_path) {
                strcpy(status_msg, RT_CHECKING_LAYOUT);
                status = 2;
            } else {
                /* 设备已挂上但根目录没有 update.img —— 与「识别不到 U 盘」区分开 */
                snprintf(status_msg, sizeof(status_msg), "%s", RT_UPDATE_NOT_FOUND);
                snprintf(layout_err, sizeof(layout_err), "%s", RT_UPGRADE_EXFAT_2);
                umount_device("/mnt/");
                status = 5;
            }
        } else if (status == 2) { // 验证MD5 + 分区表兼容性
            UPGRADE_DISCARD_KEYS();
            unsigned char calculated_md5[16];
            unsigned char expected_md5[16];
            (void)calculated_md5; (void)expected_md5;

            //if (calculate_md5(image_path, calculated_md5) == 0 &&
            //    extract_md5_from_filename(image_path, expected_md5) == 0 &&
            //    compare_md5(calculated_md5, expected_md5)) {

                // 升级前：1) parameter vs GPT  2) 写入计划（boot/rootfs 范围）
                strcpy(status_msg, RT_CHECKING_PARTITIONS);
                if (check_partition_layout(image_path, layout_err, sizeof(layout_err)) != 0) {
                    snprintf(status_msg, sizeof(status_msg), "%s", RT_PARTITION_MISMATCH);
                    status = 5;
                } else if (check_firmware_write_plan(image_path, layout_err,
                                                    sizeof(layout_err)) != 0) {
                    snprintf(status_msg, sizeof(status_msg), "%s", RT_PARTITION_MISMATCH);
                    status = 5;
                } else {
                    strcpy(status_msg, RT_WRITING_FW);
                    status = 3;

                    // 创建子进程执行写入操作（子进程内再校验一次计划）
                    child_pid = fork();
                    if (child_pid == 0) {
                        exit(write_firmware(image_path, &progress));
                    }
                    if (child_pid < 0) {
                        printf("[upgrade] fork write_firmware failed: %s\n",
                               strerror(errno));
                        strcpy(status_msg, RT_WRITE_FAILED);
                        status = 5;
                    }
                }
            //} else {
            //    strcpy(status_msg, "MD5 verification failed!");
            //    status = 5;
            //}
        } else if (status == 3) { // 写入固件中
            UPGRADE_DISCARD_KEYS();
            // 检查子进程状态
            strcpy(status_msg, RT_WRITING_FW);
            int child_status;
            pid_t wait_result = waitpid(child_pid, &child_status, WNOHANG);
            if (wait_result > 0) {
                if (WIFEXITED(child_status)) {
                    if (WEXITSTATUS(child_status) == 0) {
                        if (erase_overlay) {
                            strcpy(status_msg, RT_ERASING_DATA);
                            status = RM_UPGRADE_ERASE;
                        } else {
                            strcpy(status_msg, RT_UPDATE_COMPLETE);
                            status = RM_UPGRADE_DONE;
                        }
                    } else {
                        strcpy(status_msg, RT_WRITE_FAILED);
                        status = 5;
                    }
                } else {
                    strcpy(status_msg, RT_WRITE_FAILED);
                    status = 5;
                }
            }
        } else if (status == RM_UPGRADE_ERASE) { // 刷写成功后擦除 overlay
            UPGRADE_DISCARD_KEYS();
            int erase_result = perform_factory_reset();
            if (erase_result != 0) {
                strcpy(status_msg, RT_ERASE_DATA_FAIL);
                status = RM_UPGRADE_ERROR;
            } else {
                strcpy(status_msg, RT_UPDATE_COMPLETE);
                status = RM_UPGRADE_DONE;
            }
        } else if (status == 4 || status == 5) { // 完成或错误：A 返回
            if (!result_keys_armed) {
                /* 刚进入结果页：清掉升级过程中积压的按键，下一拍再响应 */
                UPGRADE_DISCARD_KEYS();
                result_keys_armed = 1;
            } else {
                struct input_event ev;
                while (read(input_fd, &ev, sizeof(ev)) == sizeof(ev)) {
                    if (ev.type == EV_KEY && ev.value == 1 && ev.code == KEY_A) {
                        running = 0;
                    }
                }
            }
        }
        
        fb_flush();
        usleep(100000);
    }
    #undef UPGRADE_DISCARD_KEYS
    
    // 清理：卸载设备
    umount_device("/mnt/");
    
    // 清理：释放镜像路径（find_update_image 返回的是动态分配的内存）
    if (image_path) {
        free(image_path);
        image_path = NULL;
    }
}


// -------------------- 系统备份 -------------------
/* mount_failed=0：未检测到设备；=1：已插入但挂载失败 */
static void show_storage_error_page(int input_fd, int mount_failed)
{
    int running = 1;
    while (running) {
        if (mount_failed)
            rm_draw_mount_failed();
        else
            rm_draw_no_storage();
        struct input_event ev;
        while (read(input_fd, &ev, sizeof(ev)) == sizeof(ev)) {
            if (ev.type == EV_KEY && ev.value == 1) {
                if (ev.code == KEY_A) {
                    running = 0;
                }
            }
        }
        usleep(100000);
    }
}

void show_no_sd_card_page(int input_fd)
{
    show_storage_error_page(input_fd, 0);
}

static void show_mount_failed_page(int input_fd)
{
    show_storage_error_page(input_fd, 1);
}

/* 返回值：0 成功；1 打包失败；2 用户数据不可用 */
int imageBackup(void){
    // 备份介质已在 show_image_backup_page() 中挂到 /mnt。
    char cmd[256];
    struct stat st;

    if (stat("/overlaymnt", &st) != 0 || !S_ISDIR(st.st_mode)) {
        printf("Backup failed: /overlaymnt missing\n");
        return 2;
    }

    // 创建备份路径，确保存在
    snprintf(cmd, sizeof(cmd), "mkdir -p /mnt/backup/");
    if (system(cmd) != 0) {
        printf("Backup failed: mkdir /mnt/backup\n");
        return 1;
    }
    //读取/mnt/backup/下面的文件名称，创建一个新的备份文件夹，以backup_数字命名，如果是第一个备份就是backup_1
    int backup_index = 1;
    DIR *dir = opendir("/mnt/backup/");
    if(dir){
        struct dirent *entry;
        int found_backup = 0;
        while((entry = readdir(dir)) != NULL){
            if(strncmp(entry->d_name, "backup_", 7) == 0){
                found_backup = 1;
                int index = atoi(entry->d_name + 7);
                if(index >= backup_index){
                    backup_index = index + 1;
                }
            }
        }
        // 如果没有找到任何backup目录，则从1开始
        if(!found_backup){
            backup_index = 1;
        }
        printf("backup_%d\n", backup_index);
        snprintf(cmd, sizeof(cmd), "mkdir -p /mnt/backup/backup_%d", backup_index);
        if (system(cmd) != 0) {
            closedir(dir);
            printf("Backup failed: mkdir backup_%d\n", backup_index);
            return 1;
        }
        closedir(dir);
    } else {
        printf("Backup failed: open /mnt/backup\n");
        return 1;
    }
    //将/overlaymnt/下面的所有文件夹打包为tar，然后复制到/mnt/backup/backup_数字/下面
    memset(cmd, 0, sizeof(cmd));

    snprintf(cmd, sizeof(cmd),
             "tar -cf /mnt/backup/backup_%d/overlay_backup.tar -C /overlaymnt/ .",
             backup_index);
    int ret = system(cmd);
    if(ret != 0){
        printf("Backup failed: tar exit %d\n", ret);
        return 1;
    }
    //卸载SD卡
    memset(cmd, 0, sizeof(cmd));
    snprintf(cmd, sizeof(cmd), "umount /mnt/");
    system(cmd);
    return 0;
}

void show_image_backup_page(int input_fd) {
    int running = 1;
    int anim_counter = 0;
    int result = -1;      // -1: 未完成; 0: 成功; 其他: 失败
    int started = 0;      // 0: 未开始; 1: 已经开始备份
    pid_t child_pid = -1;
    const char *fail_detail = NULL;

    int backup_index = 1;

    char *overlay_fs = getenv("OVERLAY_FS");
    char *overlay_dev = getenv("OVERLAY_DEV");

    // 挂载 overlay 文件系统
    if (!overlay_fs || !overlay_dev) {
        printf("OVERLAY_FS/OVERLAY_DEV missing in environment\n");
        while (1) {
            rm_draw_backup_overlay_missing();
            struct input_event ev;
            while (read(input_fd, &ev, sizeof(ev)) == sizeof(ev)) {
                if (ev.type == EV_KEY && ev.value == 1 && ev.code == KEY_A)
                    return;
            }
            usleep(100000);
        }
    } else {
        char cmd[256];
        snprintf(cmd, sizeof(cmd), "mount -t %s %s /overlaymnt", overlay_fs, overlay_dev);
        int ret = system(cmd);
        if (ret != 0) {
            printf("Failed to mount overlay filesystem: %s on /overlaymnt type %s\n",
                   overlay_dev, overlay_fs);
            while (1) {
                rm_draw_backup_overlay_missing();
                struct input_event ev;
                while (read(input_fd, &ev, sizeof(ev)) == sizeof(ev)) {
                    if (ev.type == EV_KEY && ev.value == 1 && ev.code == KEY_A)
                        return;
                }
                usleep(100000);
            }
        }
        printf("Successfully mounted %s (%s) to /overlaymnt\n", overlay_dev, overlay_fs);
    }

    // 选择备份设备（优先 U 盘，其次 SD 卡），并挂载到 /mnt
    char backup_device[32] = {0};
    int saw_device = 0;

    /* 备份入口：最多快速重试 2 次，避免一进页面就空等数秒 */
    if (!select_and_mount_storage(backup_device, sizeof(backup_device),
                                  "/mnt/", &saw_device, 2)) {
        if (saw_device)
            show_mount_failed_page(input_fd);
        else
            show_no_sd_card_page(input_fd);
        umount_device("/overlaymnt");
        return;
    }

    //找到当前的备份索引
    DIR *dir = opendir("/mnt/backup/");
    if(dir){
        struct dirent *entry;
        int found_backup = 0;
        while((entry = readdir(dir)) != NULL){
            if(strncmp(entry->d_name, "backup_", 7) == 0){
                found_backup = 1;
                int index = atoi(entry->d_name + 7);
                if(index >= backup_index){
                    backup_index = index + 1;
                }
            }
        }
        // 如果没有找到任何backup目录，则从1开始
        if(!found_backup){
            backup_index = 1;
        }
        closedir(dir);
    }
    
    while (running) {
        anim_counter++;
        rm_draw_backup(started, result, backup_index, fail_detail);
        // 检查子进程状态（仅在已开始且尚未完成时）
        if (started && child_pid > 0 && result == -1) {
            int status;
            pid_t wait_result = waitpid(child_pid, &status, WNOHANG);
            if (wait_result > 0) {
                if (WIFEXITED(status)) {
                    result = WEXITSTATUS(status);
                    if (result == 1)
                        fail_detail = RT_BACKUP_TAR_FAIL;
                    else if (result == 2)
                        fail_detail = RT_BACKUP_OVERLAY_FAIL;
                    else if (result != 0)
                        fail_detail = RT_BACKUP_FAIL;
                } else {
                    result = 1;
                    fail_detail = RT_BACKUP_FAIL;
                }
            }
        }
        
        // 非阻塞按键读取
        struct input_event ev;
        while (read(input_fd, &ev, sizeof(ev)) == sizeof(ev)) {
            if (ev.type != EV_KEY || ev.value != 1)
                continue;

            // 1) 未开始且未完成：允许 HOME 开始备份，A 返回
            if (!started && result == -1) {
                if (ev.code == KEY_HOME) {
                    // 创建子进程执行备份
                    child_pid = fork();
                    if (child_pid == 0) {
                        // 子进程执行实际备份逻辑
                        exit(imageBackup());
                    }
                    if (child_pid < 0) {
                        printf("[backup] fork failed: %s\n", strerror(errno));
                        started = 1;
                        result = 1;
                        fail_detail = RT_BACKUP_FAIL;
                    } else {
                        started = 1;
                    }
                } else if (ev.code == KEY_A) {
                    // 直接返回主界面
                    umount_device("/mnt/");
                    umount_device("/overlaymnt");
                    running = 0;
                }
            }
            // 2) 已开始但未完成：不响应任何按键，完全忽略
            else if (started && result == -1) {
                // do nothing, ignore keys while backing up
            }
            // 3) 已完成（成功或失败）：仅在按 A 时返回主界面
            else { // result != -1
                if (ev.code == KEY_A) {
                    umount_device("/mnt/");
                    umount_device("/overlaymnt");
                    running = 0;
                }
            }
        }
        
        fb_flush();
        usleep(100000);
    }
}

// -------------------- 恢复系统备份 -------------------
// 因为第一个固定为 Back，可以有很多个备份，这里仅限制最大数量，
// 界面单页最多显示 RM_VISIBLE_BACKUP_ITEMS 个，与绘制层共用同一常量。
#define MAX_BACKUP 64
#define VISIBLE_BACKUP_ITEMS RM_VISIBLE_BACKUP_ITEMS
const uint16_t backup_icon[5] = {
    COLOR_RED, COLOR_BLUE, COLOR_GREEN, COLOR_ORANGE, COLOR_PURPLE
};
const char *backup_text[MAX_BACKUP];

// selected  : 当前选中的全局索引（0..total_items-1）
// total_items: 总项目数（含 Back）
// top_index : 当前页面显示的第一个项目索引
void draw_recover_menu_with_animation(int selected, int anim_counter, int total_items, int top_index){
    (void)anim_counter;
    rm_draw_recover_list(selected, total_items, top_index, backup_text);
}

#define RESTORE_PHASE_FILE "/tmp/restore_phase"

static void restore_set_phase(int phase)
{
    FILE *fp = fopen(RESTORE_PHASE_FILE, "w");
    if (fp) {
        fprintf(fp, "%d\n", phase);
        fclose(fp);
    }
}

static int restore_read_phase(void)
{
    FILE *fp = fopen(RESTORE_PHASE_FILE, "r");
    if (!fp)
        return 0;
    int phase = 0;
    if (fscanf(fp, "%d", &phase) != 1)
        phase = 0;
    fclose(fp);
    return phase;
}

/* 仅允许 backup_<digits>，避免拼进 shell 路径 */
static int restore_slot_ok(const char *name)
{
    if (!name || strncmp(name, "backup_", 7) != 0)
        return 0;
    const char *p = name + 7;
    if (!*p)
        return 0;
    for (; *p; p++) {
        if (*p < '0' || *p > '9')
            return 0;
    }
    return 1;
}

/*
 * 恢复：不可在 exFAT 介质上解出完整 Linux 树（如 unihiker:0.log、特殊节点会失败）。
 * 1) 校验 archive（存在 + tar -t）——失败则不动板上 overlay
 * 2) mkfs overlay
 * 3) 从介质上的 tar 直接解到板上 ext4 overlay（勿先 cp tar 进 overlay）
 */
int imageRecover(const char *backup_name)
{
    char tar_path[192];
    char stage_dir[192];
    char cmd[640];

    if (!restore_slot_ok(backup_name))
        return RR_NO_TAR;

    unlink(RESTORE_PHASE_FILE);
    restore_set_phase(RP_CHECK);

    snprintf(tar_path, sizeof(tar_path),
             "/mnt/backup/%s/overlay_backup.tar", backup_name);
    snprintf(stage_dir, sizeof(stage_dir),
             "/mnt/backup/%s/.staging", backup_name);

    /* 清掉旧版方案 A 残留的 .staging，避免占空间 */
    snprintf(cmd, sizeof(cmd), "rm -rf '%s'", stage_dir);
    system(cmd);

    if (access(tar_path, R_OK) != 0) {
        printf("[restore] missing %s\n", tar_path);
        return RR_NO_TAR;
    }

    struct stat st;
    if (stat(tar_path, &st) != 0 || st.st_size <= 0) {
        printf("[restore] bad tar stat\n");
        return RR_NO_TAR;
    }

    /* 浅校验：能列出内容再 erase（仍无法保证解压中途不失） */
    snprintf(cmd, sizeof(cmd), "tar -tf '%s' >/dev/null 2>&1", tar_path);
    if (system(cmd) != 0) {
        printf("[restore] tar -t failed\n");
        return RR_BAD_TAR;
    }

    restore_set_phase(RP_STAGE);
    printf("[restore] archive OK (%lld bytes), erasing overlay next\n",
           (long long)st.st_size);

    restore_set_phase(RP_ERASE);
    if (perform_factory_reset() != 0) {
        printf("[restore] factory reset failed\n");
        return RR_RESET_FAIL;
    }

    restore_set_phase(RP_APPLY);
    char *overlay_fs = getenv("OVERLAY_FS");
    char *overlay_dev = getenv("OVERLAY_DEV");
    if (!overlay_fs || !overlay_dev) {
        printf("[restore] OVERLAY_FS/DEV missing\n");
        return RR_OVERLAY_FAIL;
    }
    snprintf(cmd, sizeof(cmd), "mount -t %s %s /overlaymnt", overlay_fs, overlay_dev);
    if (system(cmd) != 0) {
        printf("[restore] mount overlay failed\n");
        return RR_OVERLAY_FAIL;
    }

    /* 直接从 USB/SD 上的 tar 解到 ext4 overlay */
    printf("[restore] extracting %s -> /overlaymnt\n", tar_path);
    snprintf(cmd, sizeof(cmd), "tar -xf '%s' -C /overlaymnt/", tar_path);
    if (system(cmd) != 0) {
        printf("[restore] tar -x to overlay failed\n");
        umount_device("/overlaymnt");
        return RR_APPLY_FAIL;
    }

    umount_device("/overlaymnt");
    printf("[restore] OK\n");
    return RR_OK;
}

//-1 挂载SD失败 0 成功 -2 解压缩失败
int imageRecoverShow(int input_fd){ 
    int selected = 0;
    int running = 1;
    int anim_counter = 0;
    int index = 1;           // 实际项目数量计数用（扫描时）
    int total_items = 1;     // 总项目数（扫描后得到，包含 Return）
    int top_index = 0;       // 当前页面第一个显示项目的索引
    int recover_result = -1; // -1: 未执行; 0: 成功; 其他: 失败
    // 选择恢复设备（优先 U 盘，其次 SD 卡），并挂载到 /mnt
    char recover_device[32] = {0};
    int ret;

    if (!select_backup_device(recover_device, sizeof(recover_device))) {
        printf("No backup device (USB/SD) found\n");
        show_no_sd_card_page(input_fd);
        return -1;
    }

    ret = mount_device(recover_device, "/mnt/");
    if(ret != 1){
        printf("Mount %s failed\n", recover_device);
        show_mount_failed_page(input_fd);
        return -1;
    }
    //读取/mnt/backup文件夹下面的所有文件夹名称，存入backup_text数组
    backup_text[0] = RT_BACK;
    DIR *dir = opendir("/mnt/backup/");
    if(dir){
        struct dirent *entry;
        while((entry = readdir(dir)) != NULL && index < MAX_BACKUP){
            if(strncmp(entry->d_name, "backup_", 7) == 0){
                backup_text[index] = strdup(entry->d_name);
                index++;
            }
        }
        closedir(dir);
    }
    total_items = index; // 包含 Back 在内的总项目数

    while(running){
        anim_counter++;
        draw_recover_menu_with_animation(selected, anim_counter, total_items, top_index);
        struct input_event ev;
        while (read(input_fd, &ev, sizeof(ev)) == sizeof(ev)) {
            if (ev.type == EV_KEY && ev.value == 1) {
                if (ev.code == KEY_A) {
                    /* 无备份时列表只有 Back：A 直接返回（与底栏 A: Back 一致） */
                    if (total_items <= 1) {
                        running = 0;
                        break;
                    }
                    // 向上移动（循环）
                    selected = (selected - 1 + total_items) % total_items;

                    // 调整滚动窗口，使选中项始终在可视区域内
                    if (selected < top_index) {
                        top_index = selected;
                    }
                    // 确保 top_index 不超过最大允许值
                    if (total_items > VISIBLE_BACKUP_ITEMS &&
                        top_index > total_items - VISIBLE_BACKUP_ITEMS) {
                        top_index = total_items - VISIBLE_BACKUP_ITEMS;
                    }
                    if (top_index < 0) top_index = 0;
                } else if(ev.code == KEY_B) {
                    // 向下移动（循环）
                    selected = (selected + 1) % total_items;
                    // 如果选中项超过当前页底部，则向下滚动
                    if (selected >= top_index + VISIBLE_BACKUP_ITEMS) {
                        top_index = selected - VISIBLE_BACKUP_ITEMS + 1;
                    }
                    // 边界保护
                    if (top_index < 0) top_index = 0;
                    if (total_items > VISIBLE_BACKUP_ITEMS &&
                        top_index > total_items - VISIBLE_BACKUP_ITEMS) {
                        top_index = total_items - VISIBLE_BACKUP_ITEMS;
                    }
                }else if (ev.code == KEY_HOME) {
                    if (selected == 0){ //返回
                        running = 0;
                    } else{
                        const char *slot = backup_text[selected];
                        int confirm = 1;
                        int do_restore = 0;
                        while (confirm) {
                            rm_draw_recover_confirm(slot);
                            struct input_event cev;
                            while (read(input_fd, &cev, sizeof(cev)) == sizeof(cev)) {
                                if (cev.type != EV_KEY || cev.value != 1)
                                    continue;
                                if (cev.code == KEY_A) {
                                    confirm = 0;
                                } else if (cev.code == KEY_HOME) {
                                    do_restore = 1;
                                    confirm = 0;
                                }
                            }
                            usleep(50000);
                        }
                        if (!do_restore)
                            continue;

                        /* 正在恢复：读子进程写入的阶段，提示 Preparing/Erasing/... */
                        int recovering = 1;
                        pid_t recover_pid = -1;
                        unlink(RESTORE_PHASE_FILE);

                        recover_pid = fork();
                        if (recover_pid == 0) {
                            exit(imageRecover(slot));
                        }
                        if (recover_pid < 0) {
                            recover_result = RR_STAGE_FAIL;
                            recovering = 0;
                        }

                        while (recovering) {
                            anim_counter++;
                            rm_draw_recover_working(restore_read_phase());

                            if (recover_pid > 0) {
                                int status;
                                pid_t wait_result = waitpid(recover_pid, &status, WNOHANG);
                                if (wait_result > 0) {
                                    if (WIFEXITED(status))
                                        recover_result = WEXITSTATUS(status);
                                    else
                                        recover_result = RR_STAGE_FAIL;
                                    recovering = 0;
                                }
                            }

                            struct input_event ev_discard;
                            while (read(input_fd, &ev_discard, sizeof(ev_discard)) == sizeof(ev_discard)) {
                            }

                            fb_flush();
                            usleep(100000);
                        }

                        // 恢复完成后，显示结果并等待用户按下 A 键返回
                        int wait_running = 1;
                        while (wait_running) {
                            anim_counter++;
                            rm_draw_recover_result(recover_result);

                            struct input_event ev2;
                            while (read(input_fd, &ev2, sizeof(ev2)) == sizeof(ev2)) {
                                if (ev2.type == EV_KEY && ev2.value == 1) {
                                    if (ev2.code == KEY_A) {
                                        wait_running = 0;
                                        running = 0;
                                        break;
                                    }
                                }
                            }
                            fb_flush();
                            usleep(100000);
                        }
                    }
                }
            }
        }
        fb_flush();
        usleep(100000);
    }
    // 卸载设备（如果之前成功挂载）
    umount_device("/mnt/");
    return (recover_result == 0) ? 0 : -1;
}


// ---------------- 按键输入设备查找 ----------------
// 通过遍历 /dev/input/event* 并匹配设备名（"gpio-keys"）来定位按键节点，
// 避免触摸屏(ns2009_ts)抢占 event0 导致按键失效。
static int open_keys_input(void) {
    DIR *dir = opendir("/dev/input");
    if (!dir) return -1;

    int found_fd = -1;
    struct dirent *de;
    while ((de = readdir(dir)) != NULL) {
        if (strncmp(de->d_name, "event", 5) != 0) continue;

        char path[300];
        snprintf(path, sizeof(path), "/dev/input/%s", de->d_name);

        int fd = open(path, O_RDONLY | O_NONBLOCK);
        if (fd < 0) continue;

        char name[64] = {0};
        if (ioctl(fd, EVIOCGNAME(sizeof(name) - 1), name) < 0) {
            close(fd);
            continue;
        }

        if (strstr(name, "gpio-keys") != NULL) {
            printf("fb_menu: keys device = %s (%s)\n", path, name);
            found_fd = fd;
            break;
        }
        close(fd);
    }
    closedir(dir);
    return found_fd;
}

// ---------------- 主程序 ----------------
int main() {

    // recovery initramfs 默认没有 /tmp 目录，write_firmware 等子进程
    // 会把进度写入 /tmp/fw_progress 与父进程共享，所以必须先建好。
    mkdir("/tmp", 0777);

    if (fb_init() < 0) return 1;
    rm_draw_init();

    int input_fd = open_keys_input();
    if (input_fd < 0) {
        // 兜底：保留旧行为
        input_fd = open("/dev/input/event0", O_RDONLY | O_NONBLOCK);
    }
    if (input_fd < 0) { perror("input open"); fb_close(); return 1; }

    int selected = 0;
    int running = 1;
    int anim_counter = 0;
    int last_drawn = -1;

    /* A/B：value 1=按下，2=长按重复（依赖 DTS gpio-keys 的 autorepeat）
     * HOME：只响应 value 1，避免长按重复进入子功能 */
    while (running) {
        struct input_event ev;

        while (read(input_fd, &ev, sizeof(ev)) == sizeof(ev)) {
            if (ev.type != EV_KEY)
                continue;

            if (ev.code == KEY_HOME) {
                if (ev.value != 1)
                    continue;
                if (selected == 0) {
                    show_factory_reset_page(input_fd);
                } else if (selected == 1) {
                    show_upgrade_page(input_fd);
                } else if (selected == 2) {
                    show_image_backup_page(input_fd);
                } else if (selected == 3) {
                    imageRecoverShow(input_fd);
                } else if (selected == 4) {
                    show_reboot_page(input_fd);
                }
                last_drawn = -1;
                continue;
            }

            if ((ev.code == KEY_A || ev.code == KEY_B) &&
                (ev.value == 1 || ev.value == 2)) {
                if (ev.code == KEY_A)
                    selected = (selected == 0) ? (MENU_ITEMS - 1) : (selected - 1);
                else
                    selected = (selected + 1) % MENU_ITEMS;
            }
        }

        if (selected != last_drawn) {
            anim_counter++;
            draw_menu_with_animation(selected, anim_counter);
            last_drawn = selected;
        }
        usleep(50000);
    }

    close(input_fd);
    fb_close();
    return 0;
}