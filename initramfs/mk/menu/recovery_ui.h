#ifndef RECOVERY_UI_H
#define RECOVERY_UI_H

/*
 * Recovery 菜单的界面层。
 * 从 external/recovery/recovery_menu.c 抽出绘制与页面状态，
 * 不包含擦除、刷机、备份、重启等动作。
 */

#define RM_MENU_ITEMS 5
/* 240x320：列表区留给警告与底栏，可见行由 10 调为 6（不减少备份上限） */
#define RM_VISIBLE_BACKUP_ITEMS 6

/* 升级页 status，与 recovery_menu.c show_upgrade_page 一致 */
#define RM_UPGRADE_OPTIONS   (-1)
#define RM_UPGRADE_SEARCH      0
#define RM_UPGRADE_FIND_IMAGE  1
#define RM_UPGRADE_VERIFY      2
#define RM_UPGRADE_WRITE       3
#define RM_UPGRADE_DONE        4
#define RM_UPGRADE_ERROR       5
#define RM_UPGRADE_ERASE       6  /* 刷写成功后擦除 overlay */

/* 确认类页面：0 询问，1 进行中，2 结束 */
#define RM_PHASE_CONFIRM 0
#define RM_PHASE_WORKING 1
#define RM_PHASE_DONE    2

int rm_draw_init(void);

void rm_draw_main_menu(int selected);

void rm_draw_factory_reset(int phase, int result);

/* show_rebooting 为 0 时只画确认句；为 1 时追加 Rebooting... */
void rm_draw_reboot(int show_rebooting);

void rm_draw_upgrade(int status, const char *status_msg, int progress,
                     int erase_overlay, const char *layout_err);

/* 未检测到存储设备 */
void rm_draw_no_storage(void);
/* 检测到设备但挂载失败 */
void rm_draw_mount_failed(void);

void rm_draw_backup_overlay_missing(void);

/* started=0 且 result=-1 为就绪；started=1 且 result=-1 为进行中；result 0 成功，其他失败。
 * detail 在失败时显示额外原因（可 NULL）。 */
void rm_draw_backup(int started, int result, int backup_index, const char *detail);

void rm_draw_recover_list(int selected, int total_items, int top_index,
                          const char *const *labels);

void rm_draw_recover_confirm(const char *slot);
/* phase: RP_*；未知时显示通用 Restoring... */
void rm_draw_recover_working(int phase);
void rm_draw_recover_result(int result);

#endif
