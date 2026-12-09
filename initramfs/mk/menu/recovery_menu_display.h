#ifndef RECOVERY_MENU_DISPLAY_H
#define RECOVERY_MENU_DISPLAY_H

#include <stdint.h>

extern int screen_width;
extern int screen_height;

int disp_init(void);
void disp_get_screen_size(int *width, int *height);
void disp_mark_dirty(void);
void disp_flush(void);
void disp_close(void);
void put_pixel(int x, int y, uint16_t color);
uint16_t disp_get_pixel565(int x, int y);

#endif
