#include "recovery_ui.h"

#include "recovery_menu_display.h"
#include "recovery_menu_font.h"
#include "recovery_text.h"

#include <stdio.h>
#include <string.h>

/* 布局与配色摘自 external/recovery/recovery_menu.c */

static int ui_scale = 1;
static int font_cw = 10;
static int font_ch = 18;

static inline int sc(int v) { return rm_ui_sc(v); }

#define MENU_MARGIN  rm_ui.menu_margin
#define MENU_ITEM_W  rm_ui.menu_item_w
#define MENU_ITEM_H  rm_ui.menu_item_h
#define LINE_GAP     sc(8)
#define SAFE_CHARS   22

#define COLOR_BLACK   0x0000
#define COLOR_WHITE   0xFFFF

/* 入参按 0–255；旧写法用 &0x1F/&0x3F 截断，THEME_WARN(200,…) 会变成偏紫暗色 */
#define RGB565(r, g, b) \
    ((uint16_t)(((((r) & 0xFF) >> 3) << 11) | \
                ((((g) & 0xFF) >> 2) << 5) | \
                (((b) & 0xFF) >> 3)))

#define THEME_BG             COLOR_BLACK
#define THEME_TEXT           COLOR_WHITE
#define THEME_TEXT_DIM       RGB565(200, 200, 200)
#define THEME_ACCENT         COLOR_WHITE
#define THEME_SEL_BG         COLOR_WHITE
#define THEME_SEL_TEXT       COLOR_BLACK
#define THEME_LINE           RGB565(80, 80, 80)
#define THEME_OK             RGB565(80, 220, 120)
#define THEME_WARN           RGB565(255, 220, 0)   /* 黄：警告/提示，黑底可读 */
#define THEME_DANGER         RGB565(255, 72, 72)

static const char *menu_text[RM_MENU_ITEMS] = {
    RT_MENU_FACTORY,
    RT_MENU_UPDATE,
    RT_MENU_BACKUP,
    RT_MENU_RESTORE,
    RT_MENU_REBOOT,
};

static void fill_rect(int x, int y, int w, int h, uint16_t color)
{
    for (int i = 0; i < h; i++)
        for (int j = 0; j < w; j++)
            put_pixel(x + j, y + i, color);
}

static void draw_rect(int x, int y, int w, int h, uint16_t color)
{
    for (int i = 0; i < w; i++) {
        put_pixel(x + i, y, color);
        put_pixel(x + i, y + h - 1, color);
    }
    for (int i = 0; i < h; i++) {
        put_pixel(x, y + i, color);
        put_pixel(x + w - 1, y + i, color);
    }
}

static void ui_clear(void)
{
    fill_rect(0, 0, screen_width, screen_height, THEME_BG);
}

static int ui_title_bottom(const char *title, const char *subtitle)
{
    int y = sc(16);

    if (subtitle) {
        rm_font_draw_text_center(y, subtitle, THEME_TEXT_DIM);
        y += font_ch + sc(4);
    }
    rm_font_draw_text_center(y, title, THEME_TEXT);
    y += font_ch + sc(8);
    fill_rect((screen_width - sc(32)) / 2, y, sc(32), sc(1), THEME_TEXT);
    return y + sc(12);
}

static void ui_draw_footer(const char *hint)
{
    rm_font_draw_text_center(rm_ui_footer_y(6), hint, THEME_TEXT_DIM);
}

static void ui_draw_dual_footer(const char *upper, const char *lower)
{
    rm_font_draw_text_center(rm_ui_footer_y_upper(6), upper, THEME_TEXT_DIM);
    rm_font_draw_text_center(rm_ui_footer_y(6), lower, THEME_TEXT_DIM);
}

static void draw_menu_item(int y, int h, const char *label, int selected)
{
    int text_y = y + (h - font_ch) / 2;
    int x = MENU_MARGIN + sc(14);

    if (selected) {
        fill_rect(MENU_MARGIN, y, MENU_ITEM_W, h, THEME_SEL_BG);
        rm_font_draw_text(x, text_y, label, THEME_SEL_TEXT);
    } else {
        rm_font_draw_text(x, text_y, label, THEME_TEXT);
        fill_rect(MENU_MARGIN, y + h - sc(1), MENU_ITEM_W, sc(1), THEME_LINE);
    }
}

static void draw_progress_bar(int x, int y, int w, int h, int progress, uint16_t color)
{
    fill_rect(x, y, w, h, THEME_LINE);
    draw_rect(x, y, w, h, THEME_TEXT);
    int pw = (w * progress) / 100;
    if (pw > 0)
        fill_rect(x, y, pw, h, color ? color : THEME_TEXT);
}

static void draw_checkbox(int x, int y, int checked, uint16_t color)
{
    int box = sc(12);
    draw_rect(x, y, box, box, THEME_TEXT);
    if (checked)
        fill_rect(x + sc(2), y + sc(2), box - sc(4), box - sc(4),
                  color ? color : THEME_TEXT);
}

int rm_draw_init(void)
{
    ui_scale = rm_ui_init(screen_width, screen_height);
    rm_font_get_metrics(&font_cw, &font_ch);
    return ui_scale;
}

void rm_draw_main_menu(int selected)
{
    ui_clear();
    /* 上：Recovery（副标题）；下：UNIHIKER M10（主标题，大写） */
    int start_y = ui_title_bottom(RT_BRAND, RT_RECOVERY);

    int item_h = MENU_ITEM_H;
    int footer_h = font_ch + sc(20);
    int block_h = RM_MENU_ITEMS * item_h;
    int avail_h = screen_height - start_y - footer_h;

    if (block_h < avail_h)
        start_y += (avail_h - block_h) / 2;

    for (int i = 0; i < RM_MENU_ITEMS; i++)
        draw_menu_item(start_y + i * item_h, item_h, menu_text[i], i == selected);

    ui_draw_footer(RT_FOOTER_MAIN);
    disp_flush();
}

void rm_draw_factory_reset(int phase, int result)
{
    ui_clear();
    int msg_y = ui_title_bottom(RT_MENU_FACTORY, NULL);
    msg_y += sc(12);

    if (phase == RM_PHASE_CONFIRM) {
        const char *lines[] = {
            RT_RESET_Q1, RT_RESET_Q2, RT_RESET_Q3, RT_RESET_Q4
        };
        rm_font_draw_lines_center(msg_y, lines, 4, LINE_GAP, THEME_TEXT);
        ui_draw_footer(RT_FOOTER_HOME_CONFIRM_A);
    } else if (phase == RM_PHASE_WORKING) {
        rm_font_draw_text_center(msg_y, RT_RESETTING, THEME_TEXT_DIM);
        ui_draw_footer(RT_PLEASE_WAIT);
    } else {
        if (result == 0)
            rm_font_draw_text_center(msg_y, RT_RESET_OK, THEME_OK);
        else
            rm_font_draw_text_center(msg_y, RT_RESET_FAIL, THEME_DANGER);
        ui_draw_footer(RT_FOOTER_A_BACK);
    }
    disp_flush();
}

void rm_draw_reboot(int show_rebooting)
{
    ui_clear();
    int msg_y = ui_title_bottom(RT_MENU_REBOOT, NULL);
    msg_y += sc(28);
    rm_font_draw_text_center(msg_y, RT_REBOOT_Q, THEME_TEXT);
    if (show_rebooting) {
        rm_font_draw_text_center(msg_y + font_ch + sc(16),
                                 RT_REBOOTING, THEME_TEXT_DIM);
        ui_draw_footer(RT_PLEASE_WAIT);
    } else {
        ui_draw_footer(RT_FOOTER_HOME_REBOOT_A);
    }
    disp_flush();
}

void rm_draw_upgrade(int status, const char *status_msg, int progress,
                     int erase_overlay, const char *layout_err)
{
    ui_clear();
    int msg_y = ui_title_bottom(
        RT_UPDATE_TITLE,
        status == RM_UPGRADE_OPTIONS ? RT_UPDATE_OPTIONS : NULL);
    msg_y += sc(16);

    if (!status_msg)
        status_msg = "";

    if (status == RM_UPGRADE_OPTIONS) {
        /* 选项页不重复画 Select options...，状态区留给勾选说明 */
        const char *label_text = RT_ERASE_USER_DATA;
        int label_width = rm_font_text_width(label_text);
        int checkbox_size = sc(12);
        int spacing = sc(10);
        int total_width = checkbox_size + spacing + label_width;
        int row_x = (screen_width - total_width) / 2;
        int row_y = msg_y;

        draw_checkbox(row_x, row_y, erase_overlay, THEME_ACCENT);
        rm_font_draw_text(row_x + checkbox_size + spacing, row_y,
                          label_text, THEME_TEXT);

        if (erase_overlay) {
            const char *warn[] = { RT_ERASE_WARN_1, RT_ERASE_WARN_2 };
            rm_font_draw_lines_center(row_y + font_ch + sc(16), warn, 2,
                                      LINE_GAP, THEME_WARN);
        }
        ui_draw_dual_footer(RT_FOOTER_A_TOGGLE_B, RT_FOOTER_HOME_START);
    } else if (status == RM_UPGRADE_WRITE) {
        rm_font_draw_text_center(msg_y, status_msg, THEME_TEXT);
        int bar_y = msg_y + font_ch + sc(12);
        if (progress < 0)
            progress = 0;
        if (progress > 100)
            progress = 100;
        draw_progress_bar(MENU_MARGIN, bar_y, MENU_ITEM_W, sc(18), progress, THEME_ACCENT);
        char progress_text[16];
        snprintf(progress_text, sizeof(progress_text), "%d%%", progress);
        rm_font_draw_text_center(bar_y + sc(24), progress_text, THEME_TEXT_DIM);
        rm_font_draw_text_center(bar_y + sc(24) + font_ch + LINE_GAP,
                                 RT_DO_NOT_POWER_OFF, THEME_TEXT_DIM);
        ui_draw_footer(RT_PLEASE_WAIT);
    } else if (status == RM_UPGRADE_DONE || status == RM_UPGRADE_ERROR) {
        rm_font_draw_text_center(msg_y, status_msg, THEME_TEXT);
        int y = msg_y + font_ch + sc(12);
        if (status == RM_UPGRADE_ERROR && layout_err && layout_err[0] != '\0') {
            char lines[3][64];
            int n = rm_font_wrap_fixed(layout_err, SAFE_CHARS, lines, 3);
            for (int i = 0; i < n; i++) {
                rm_font_draw_text_center(y, lines[i], THEME_WARN);
                y += font_ch + LINE_GAP;
            }
            const char *pc[] = { RT_USE_PC_1, RT_USE_PC_2 };
            rm_font_draw_lines_center(y, pc, 2, LINE_GAP, THEME_TEXT_DIM);
        }
        ui_draw_footer(RT_FOOTER_A_BACK);
    } else {
        rm_font_draw_text_center(msg_y, status_msg, THEME_TEXT);
        if (status == RM_UPGRADE_SEARCH || status == RM_UPGRADE_FIND_IMAGE ||
            status == RM_UPGRADE_VERIFY || status == RM_UPGRADE_ERASE) {
            rm_font_draw_text_center(msg_y + font_ch + sc(16),
                                     RT_DO_NOT_POWER_OFF, THEME_TEXT_DIM);
        }
        ui_draw_footer(RT_PLEASE_WAIT);
    }
    disp_flush();
}

void rm_draw_no_storage(void)
{
    ui_clear();
    int msg_y = ui_title_bottom(RT_NO_STORAGE, NULL);
    msg_y += sc(24);
    const char *lines[] = { RT_INSERT_USB_1, RT_INSERT_USB_2 };
    rm_font_draw_lines_center(msg_y, lines, 2, LINE_GAP, THEME_TEXT_DIM);
    ui_draw_footer(RT_FOOTER_A_BACK);
    disp_flush();
}

void rm_draw_mount_failed(void)
{
    ui_clear();
    int msg_y = ui_title_bottom(RT_CANNOT_MOUNT, NULL);
    msg_y += sc(24);
    /* 备份/恢复共用：只提示检查介质，不提 update.img */
    const char *lines[] = { RT_CHECK_FS_1, RT_CHECK_FS_2 };
    rm_font_draw_lines_center(msg_y, lines, 2, LINE_GAP, THEME_WARN);
    ui_draw_footer(RT_FOOTER_A_BACK);
    disp_flush();
}

void rm_draw_backup_overlay_missing(void)
{
    ui_clear();
    int msg_y = ui_title_bottom(RT_BACKUP_TITLE, NULL);
    msg_y += sc(28);
    rm_font_draw_text_center(msg_y, RT_USER_DATA_UNAVAIL, THEME_DANGER);
    ui_draw_footer(RT_FOOTER_A_BACK);
    disp_flush();
}

void rm_draw_backup(int started, int result, int backup_index, const char *detail)
{
    ui_clear();
    int msg_y = ui_title_bottom(RT_BACKUP_TITLE, NULL);
    msg_y += sc(20);

    if (!started && result == -1) {
        rm_font_draw_text_center(msg_y, RT_BACKUP_READY, THEME_TEXT_DIM);
        msg_y += font_ch + LINE_GAP;
        const char *scope[] = { RT_BACKUP_SCOPE_1, RT_BACKUP_SCOPE_2 };
        msg_y = rm_font_draw_lines_center(msg_y, scope, 2, LINE_GAP, THEME_TEXT_DIM);
        char data[64];
        snprintf(data, sizeof(data), "backup_%d", backup_index);
        rm_font_draw_text_center(msg_y + sc(4), data, THEME_TEXT);
        ui_draw_footer(RT_FOOTER_HOME_START_A);
    } else if (started && result == -1) {
        rm_font_draw_text_center(msg_y, RT_BACKING_UP, THEME_TEXT_DIM);
        rm_font_draw_text_center(msg_y + font_ch + sc(16),
                                 RT_DO_NOT_POWER_OFF, THEME_TEXT_DIM);
        ui_draw_footer(RT_PLEASE_WAIT);
    } else if (result == 0) {
        rm_font_draw_text_center(msg_y, RT_BACKUP_OK, THEME_OK);
        ui_draw_footer(RT_FOOTER_A_BACK);
    } else {
        rm_font_draw_text_center(msg_y, RT_BACKUP_FAIL, THEME_DANGER);
        if (detail && detail[0]) {
            char lines[3][64];
            int n = rm_font_wrap_fixed(detail, SAFE_CHARS, lines, 3);
            int y = msg_y + font_ch + sc(12);
            for (int i = 0; i < n; i++) {
                rm_font_draw_text_center(y, lines[i], THEME_WARN);
                y += font_ch + LINE_GAP;
            }
        }
        ui_draw_footer(RT_FOOTER_A_BACK);
    }
    disp_flush();
}

void rm_draw_recover_list(int selected, int total_items, int top_index,
                          const char *const *labels)
{
    ui_clear();
    int start_y = ui_title_bottom(RT_RESTORE_TITLE, RT_SELECT_BACKUP);
    int item_h = MENU_ITEM_H;

    /* 仅 Back、无备份条目时提示空列表 */
    if (total_items <= 1) {
        rm_font_draw_text_center(start_y + sc(24), RT_NO_BACKUPS, THEME_TEXT_DIM);
        ui_draw_footer(RT_FOOTER_A_BACK);
        disp_flush();
        return;
    }

    if (top_index < 0)
        top_index = 0;
    if (total_items > 0 && top_index >= total_items)
        top_index = total_items - 1;
    int visible = total_items - top_index;
    if (visible > RM_VISIBLE_BACKUP_ITEMS)
        visible = RM_VISIBLE_BACKUP_ITEMS;
    if (visible < 0)
        visible = 0;

    for (int i = 0; i < visible; i++) {
        int item_idx = top_index + i;
        const char *label = (labels && labels[item_idx]) ? labels[item_idx] : "";
        draw_menu_item(start_y + i * item_h, item_h, label, item_idx == selected);
    }

    /* 空间提示两行 + 底栏，避免与列表重叠 */
    rm_font_draw_text_center(rm_ui_footer_y_upper(6) - font_ch - LINE_GAP,
                             RT_RESTORE_WARN_1, THEME_TEXT_DIM);
    rm_font_draw_text_center(rm_ui_footer_y_upper(6),
                             RT_RESTORE_WARN_2, THEME_TEXT_DIM);
    ui_draw_footer(RT_FOOTER_MAIN);
    disp_flush();
}

void rm_draw_recover_confirm(const char *slot)
{
    ui_clear();
    int msg_y = ui_title_bottom(RT_RESTORE_TITLE, RT_CONFIRM);
    msg_y += sc(8);
    rm_font_draw_text_center(msg_y, RT_RESTORE_CONFIRM, THEME_TEXT);
    msg_y += font_ch + LINE_GAP;
    if (slot)
        rm_font_draw_text_center(msg_y, slot, THEME_TEXT_DIM);
    msg_y += font_ch + sc(10);
    const char *warn[] = {
        RT_RESTORE_WARN_1, RT_RESTORE_WARN_2,
        RT_RESTORE_WARN_3, RT_RESTORE_WARN_4
    };
    rm_font_draw_lines_center(msg_y, warn, 4, LINE_GAP, THEME_WARN);
    ui_draw_footer(RT_FOOTER_HOME_CONFIRM_A);
    disp_flush();
}

void rm_draw_recover_working(int phase)
{
    ui_clear();
    int msg_y = ui_title_bottom(RT_RESTORE_TITLE, RT_RESTORING);
    msg_y += sc(24);
    const char *phase_msg = RT_PLEASE_WAIT;
    if (phase == RP_CHECK)
        phase_msg = RT_RESTORE_PHASE_CHECK;
    else if (phase == RP_STAGE)
        phase_msg = RT_RESTORE_PHASE_STAGE;
    else if (phase == RP_ERASE)
        phase_msg = RT_RESTORE_PHASE_ERASE;
    else if (phase == RP_APPLY)
        phase_msg = RT_RESTORE_PHASE_APPLY;
    rm_font_draw_text_center(msg_y, phase_msg, THEME_TEXT);
    rm_font_draw_text_center(msg_y + font_ch + sc(16),
                             RT_DO_NOT_POWER_OFF, THEME_TEXT_DIM);
    ui_draw_footer(RT_PLEASE_WAIT);
    disp_flush();
}

void rm_draw_recover_result(int result)
{
    ui_clear();
    int msg_y = ui_title_bottom(RT_RESTORE_TITLE, NULL);
    msg_y += sc(20);
    if (result == RR_OK) {
        rm_font_draw_text_center(msg_y, RT_RESTORE_OK, THEME_OK);
    } else {
        rm_font_draw_text_center(msg_y, RT_RESTORE_FAIL, THEME_DANGER);
        msg_y += font_ch + sc(12);
        const char *detail = NULL;
        const char *hint = NULL;
        switch (result) {
        case RR_NO_TAR:       detail = RT_RESTORE_ERR_NO_TAR; break;
        case RR_BAD_TAR:      detail = RT_RESTORE_ERR_BAD_TAR; break;
        case RR_NO_SPACE:
            detail = RT_RESTORE_ERR_NO_SPACE;
            hint = RT_RESTORE_ERR_USE_LARGE;
            break;
        case RR_STAGE_FAIL:   detail = RT_RESTORE_ERR_STAGE; break;
        case RR_RESET_FAIL:   detail = RT_RESTORE_ERR_RESET; break;
        case RR_APPLY_FAIL:   detail = RT_RESTORE_ERR_APPLY; break;
        case RR_OVERLAY_FAIL: detail = RT_RESTORE_ERR_OVERLAY; break;
        default:              break;
        }
        if (detail) {
            rm_font_draw_text_center(msg_y, detail, THEME_WARN);
            msg_y += font_ch + LINE_GAP;
        }
        if (hint)
            rm_font_draw_text_center(msg_y, hint, THEME_TEXT_DIM);
    }
    ui_draw_footer(RT_FOOTER_A_BACK);
    disp_flush();
}
