#include "recovery_menu_font.h"

#include "minui/font_10x18.h"
#include "recovery_menu_display.h"
#include "recovery_text.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define FONT_FIRST 0x20
#define FONT_LAST  0x7e
#define FONT_COUNT (FONT_LAST - FONT_FIRST + 1)
#define FONT_BASE_W 10
#define FONT_BASE_H 18
#define MAX_FONT_PX 36
#define MAX_UI_SCALE 2

rm_ui_layout_t rm_ui;

static unsigned char *font_bits;
static int font_src_w;
static int font_src_h;
static int font_cell_w;
static int font_cell_h;
static int font_scale = 1;

static inline uint16_t blend_rgb565(uint16_t fg, uint16_t bg, uint8_t alpha)
{
    if (alpha == 0)
        return bg;
    if (alpha >= 255)
        return fg;

    int fr = (fg >> 11) & 0x1f;
    int fg_g = (fg >> 5) & 0x3f;
    int fb = fg & 0x1f;
    int br = (bg >> 11) & 0x1f;
    int bg_g = (bg >> 5) & 0x3f;
    int bb = bg & 0x1f;
    int inv = 255 - alpha;

    int r = (fr * alpha + br * inv) / 255;
    int g = (fg_g * alpha + bg_g * inv) / 255;
    int b = (fb * alpha + bb * inv) / 255;
    return (uint16_t)((r << 11) | (g << 5) | b);
}

static void unpack_font(void)
{
    font_src_w = font.width;
    font_src_h = font.height;

    font_bits = malloc((size_t)font_src_w * font_src_h);
    if (!font_bits)
        return;

    unsigned char *out = font_bits;
    const unsigned char *in = font.rundata;
    unsigned char data;

    while ((data = *in++)) {
        memset(out, (data & 0x80) ? 255 : 0, data & 0x7f);
        out += data & 0x7f;
    }
}

static void layout_at_scale(int screen_w, int screen_h, int scale, rm_ui_layout_t *out)
{
    out->screen_w = screen_w;
    out->screen_h = screen_h;
    out->scale = scale;
    out->font_cw = FONT_BASE_W * scale;
    out->font_ch = FONT_BASE_H * scale;
    /* subtitle + title + divider spacing */
    out->title_h = 2 * out->font_ch + 28 * scale;
    out->menu_margin = 8 * scale;
    out->menu_item_h = out->font_ch + 6 * scale;
    out->menu_item_w = screen_w - 2 * out->menu_margin;
}

static int layout_fits(const rm_ui_layout_t *layout)
{
    /* Longest fixed strings that must stay on-screen (incl. footers). */
    static const char *const wide_texts[] = {
        RT_FOOTER_MAIN,
        RT_FOOTER_HOME_CONFIRM_A,
        RT_FOOTER_HOME_REBOOT_A,
        RT_FOOTER_HOME_START_A,
        RT_FOOTER_A_BACK,
        RT_FOOTER_A_TOGGLE_B,
        RT_MENU_RESTORE,
        RT_RESTORE_CONFIRM,
        RT_RESET_Q2,
        RT_USER_DATA_UNAVAIL,
        RT_CHECKING_LAYOUT,
        RT_UPDATE_NOT_FOUND,
        RT_WRITE_FAILED,
        RT_RESTORE_WARN_2,
        RT_RESTORE_WARN_3,
        RT_RESTORE_PHASE_STAGE,
        RT_RESTORE_ERR_USE_LARGE,
        RT_RESTORE_ERR_STAGE,
        RT_CANNOT_MOUNT,
        NULL
    };

    if (layout->scale > MAX_UI_SCALE)
        return 0;
    if (layout->font_ch > MAX_FONT_PX)
        return 0;
    if (layout->menu_margin < 4)
        return 0;

    for (int i = 0; wide_texts[i]; i++) {
        int tw = (int)strlen(wide_texts[i]) * layout->font_cw;
        if (tw > layout->screen_w - 2 * layout->menu_margin)
            return 0;
    }

    int block_h = RM_UI_MENU_ITEMS * layout->menu_item_h;
    int footer_h = layout->font_ch + 12 * layout->scale;
    int total_h = layout->title_h + block_h + footer_h + 16 * layout->scale;
    if (total_h > layout->screen_h)
        return 0;

    return 1;
}

int rm_ui_scale_for_screen(int screen_w, int screen_h)
{
    rm_ui_layout_t trial;
    int best = 1;
    int max_scale = MAX_UI_SCALE;

    for (int scale = 1; scale <= max_scale; scale++) {
        layout_at_scale(screen_w, screen_h, scale, &trial);
        if (!layout_fits(&trial))
            break;
        best = scale;
    }

    return best;
}

int rm_ui_init(int screen_w, int screen_h)
{
    int scale = rm_ui_scale_for_screen(screen_w, screen_h);
    layout_at_scale(screen_w, screen_h, scale, &rm_ui);
    rm_font_init(screen_w, screen_h);
    return scale;
}

int rm_ui_sc(int v)
{
    return v * rm_ui.scale;
}

int rm_ui_footer_y(int bottom_margin)
{
    if (bottom_margin < 0)
        bottom_margin = 0;
    return rm_ui.screen_h - rm_ui.font_ch - bottom_margin * rm_ui.scale;
}

int rm_ui_footer_y_upper(int bottom_margin)
{
    /* lower line at footer_y(bottom_margin); gap 8*scale between lines */
    return rm_ui_footer_y(bottom_margin) - rm_ui.font_ch - 8 * rm_ui.scale;
}

void rm_font_init(int screen_w, int screen_h)
{
    (void)screen_w;
    (void)screen_h;

    if (!font_bits)
        unpack_font();
    if (!font_bits)
        return;

    font_scale = rm_ui.scale > 0 ? rm_ui.scale : 1;
    font_cell_w = font.char_width * font_scale;
    font_cell_h = font.char_height * font_scale;
}

void rm_font_get_metrics(int *char_w, int *char_h)
{
    if (char_w)
        *char_w = font_cell_w;
    if (char_h)
        *char_h = font_cell_h;
}

int rm_font_text_width(const char *text)
{
    if (!text || !font_cell_w)
        return 0;
    return (int)strlen(text) * font_cell_w;
}

int rm_font_center_x(const char *text)
{
    return rm_ui.screen_w / 2 - rm_font_text_width(text) / 2;
}

static void draw_glyph(int x, int y, unsigned char ch, uint16_t color)
{
    if (!font_bits || ch < FONT_FIRST || ch > FONT_LAST)
        return;

    int glyph_x = (ch - FONT_FIRST) * font.char_width;
    int dst_w = font_cell_w;
    int dst_h = font_cell_h;

    for (int dy = 0; dy < dst_h; dy++) {
        int sy = dy / font_scale;
        if (sy >= font.char_height)
            sy = font.char_height - 1;

        for (int dx = 0; dx < dst_w; dx++) {
            int sx = dx / font_scale;
            if (sx >= font.char_width)
                sx = font.char_width - 1;

            uint8_t alpha = font_bits[(glyph_x + sx) + sy * font_src_w];
            if (!alpha)
                continue;

            int px = x + dx;
            int py = y + dy;
            uint16_t bg = disp_get_pixel565(px, py);
            put_pixel(px, py, blend_rgb565(color, bg, alpha));
        }
    }
}

void rm_font_draw_text(int x, int y, const char *text, uint16_t color)
{
    if (!text || !font_cell_w)
        return;

    /* Keep glyphs on-screen; truncate rather than wrap/overflow. */
    while (*text) {
        if (x + font_cell_w > rm_ui.screen_w)
            break;
        if (y + font_cell_h > rm_ui.screen_h)
            break;
        unsigned char ch = (unsigned char)*text++;
        if (ch < FONT_FIRST || ch > FONT_LAST)
            ch = '?';
        draw_glyph(x, y, ch, color);
        x += font_cell_w;
    }
}

void rm_font_draw_text_center(int y, const char *text, uint16_t color)
{
    int x = rm_font_center_x(text);
    if (x < rm_ui.menu_margin)
        x = rm_ui.menu_margin;
    rm_font_draw_text(x, y, text, color);
}

int rm_font_draw_lines_center(int y, const char *const *lines, int nlines,
                              int line_gap, uint16_t color)
{
    if (!lines || nlines <= 0)
        return y;
    for (int i = 0; i < nlines; i++) {
        if (lines[i])
            rm_font_draw_text_center(y, lines[i], color);
        y += rm_ui.font_ch + line_gap;
    }
    return y;
}

int rm_font_wrap_fixed(const char *text, int max_chars,
                       char out[][64], int max_lines)
{
    int n = 0;
    size_t len;

    if (!text || max_chars < 1 || !out || max_lines < 1)
        return 0;
    len = strlen(text);
    while (len > 0 && n < max_lines) {
        size_t take = len;
        if (take > (size_t)max_chars)
            take = (size_t)max_chars;
        if (take >= sizeof(out[0]))
            take = sizeof(out[0]) - 1;
        memcpy(out[n], text, take);
        out[n][take] = '\0';
        text += take;
        len -= take;
        n++;
    }
    return n;
}
