#ifndef RECOVERY_MENU_FONT_H
#define RECOVERY_MENU_FONT_H

#include <stdint.h>

#define RM_UI_MENU_ITEMS 5

typedef struct {
    int screen_w;
    int screen_h;
    int scale;
    int title_h;
    int menu_margin;
    int menu_item_w;
    int menu_item_h;
    int font_cw;
    int font_ch;
} rm_ui_layout_t;

extern rm_ui_layout_t rm_ui;

int rm_ui_init(int screen_w, int screen_h);
int rm_ui_sc(int v);
int rm_ui_footer_y(int bottom_margin);
/* 双行底栏：上行为第二行之上（行间隔 8*scale），底部保留 bottom_margin */
int rm_ui_footer_y_upper(int bottom_margin);
int rm_ui_scale_for_screen(int screen_w, int screen_h);
void rm_font_init(int screen_w, int screen_h);
void rm_font_get_metrics(int *char_w, int *char_h);
int rm_font_text_width(const char *text);
int rm_font_center_x(const char *text);
void rm_font_draw_text(int x, int y, const char *text, uint16_t color);
void rm_font_draw_text_center(int y, const char *text, uint16_t color);
/* 多行居中；返回下一可用 y（最后一行之下 + line_gap） */
int rm_font_draw_lines_center(int y, const char *const *lines, int nlines,
                              int line_gap, uint16_t color);
/* 按 max_chars 固定宽度拆分，写入 out[]（最多 max_lines），返回行数 */
int rm_font_wrap_fixed(const char *text, int max_chars,
                       char out[][64], int max_lines);

#endif
