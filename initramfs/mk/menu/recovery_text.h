#ifndef RECOVERY_TEXT_H
#define RECOVERY_TEXT_H

/*
 * Recovery 固定文案（ASCII）。改文案只改这里，避免 UI / 流程层字符串漂移。
 * 字符宽度按 10px 计；普通安全单行约 22 字符。
 */

/* 品牌与主菜单 */
#define RT_BRAND                 "UNIHIKER M10"
#define RT_RECOVERY              "Recovery"
#define RT_MENU_FACTORY          "Factory Reset"
#define RT_MENU_UPDATE           "System Update"
#define RT_MENU_BACKUP           "Create Backup"
#define RT_MENU_RESTORE          "Restore Backup"
#define RT_MENU_REBOOT           "Reboot"
#define RT_FOOTER_MAIN           "A/B: Move  HOME: Select"

/* 公共底栏 / 状态
 * 按键约定（子功能页统一）：
 *   A    = Back（返回）；若本页 A 另有用途（如 Toggle），则 B = Back
 *   HOME = 主操作（Confirm / Start / Select / Reboot）
 *   B    = 次要操作或列表下移
 */
#define RT_PLEASE_WAIT           "Please wait..."
#define RT_DO_NOT_POWER_OFF      "Do not power off"
#define RT_FOOTER_A_BACK         "A: Back"
#define RT_FOOTER_HOME_CONFIRM_A "HOME: Confirm A: Back"
#define RT_FOOTER_HOME_REBOOT_A  "HOME: Reboot A: Back"
#define RT_FOOTER_HOME_START_A   "HOME: Start A: Back"
#define RT_FOOTER_A_TOGGLE_B     "A: Toggle  B: Back"
#define RT_FOOTER_HOME_START     "HOME: Start"

/* Factory Reset */
#define RT_RESET_Q1              "Reset this device?"
#define RT_RESET_Q2              "User data and settings"
#define RT_RESET_Q3              "will be erased."
#define RT_RESET_Q4              "This cannot be undone"
#define RT_RESETTING             "Resetting..."
#define RT_RESET_OK              "Reset complete"
#define RT_RESET_FAIL            "Reset failed"

/* Reboot */
#define RT_REBOOT_Q              "Reboot this device?"
#define RT_REBOOTING             "Rebooting..."

/* System Update */
#define RT_UPDATE_TITLE           "System Update"
#define RT_UPDATE_OPTIONS         "Update options"
#define RT_ERASE_USER_DATA       "Erase user data"
#define RT_ERASE_WARN_1          "User data and settings"
#define RT_ERASE_WARN_2          "will be erased."
#define RT_FINDING_STORAGE       "Finding storage..."
#define RT_FINDING_UPDATE        "Finding update..."
#define RT_ERASING_DATA          "Erasing user data..."
#define RT_ERASE_DATA_FAIL       "Data erase failed"
#define RT_CANNOT_MOUNT          "Cannot mount storage"
#define RT_NO_STORAGE            "No storage found"
#define RT_CHECKING_LAYOUT       "Checking image layout"
#define RT_UPDATE_NOT_FOUND       "Update image not found"
#define RT_WRITING_FW            "Writing firmware..."
#define RT_UPDATE_COMPLETE       "Update complete"
#define RT_WRITE_FAILED          "Firmware write failed"
#define RT_CHECKING_PARTITIONS   "Checking partitions..."
#define RT_PARTITION_MISMATCH    "Partition mismatch!"
#define RT_USE_PC_1              "Use PC tool"
#define RT_USE_PC_2              "to upgrade."

/* Create Backup */
#define RT_BACKUP_TITLE          "Create Backup"
#define RT_BACKUP_READY          "Ready to back up"
#define RT_BACKUP_SCOPE_1        "User data and settings"
#define RT_BACKUP_SCOPE_2        "Not a full disk image"
#define RT_BACKING_UP            "Backing up..."
#define RT_BACKUP_OK             "Backup complete"
#define RT_BACKUP_FAIL           "Backup failed"
#define RT_BACKUP_TAR_FAIL       "Archive write failed"
#define RT_BACKUP_OVERLAY_FAIL   "Cannot mount user data"
#define RT_USER_DATA_UNAVAIL     "User data unavailable"

/* Restore Backup
 * 备份介质多为 exFAT，不能在上面完整解出 Linux overlay（冒号文件名、特殊节点等）。
 * 流程：校验 tar（存在 + tar -t）→ 再 mkfs overlay → 直接 tar -x 到板上 ext4。
 * USB/SD 均可（挂到 /mnt）；不要在介质上做目录树 staging。
 */
#define RT_RESTORE_TITLE         "Restore Backup"
#define RT_SELECT_BACKUP         "Select a backup"
#define RT_BACK                  "Back"
#define RT_RESTORE_CONFIRM       "Restore this backup?"
#define RT_RESTORE_WARN_1        "Checks backup first,"
#define RT_RESTORE_WARN_2        "then erases user data"
#define RT_RESTORE_WARN_3        "and restores from"
#define RT_RESTORE_WARN_4        "USB or microSD."
#define RT_RESTORING             "Restoring..."
#define RT_RESTORE_PHASE_CHECK   "Checking backup..."
#define RT_RESTORE_PHASE_STAGE   "Backup looks OK..."
#define RT_RESTORE_PHASE_ERASE   "Erasing user data..."
#define RT_RESTORE_PHASE_APPLY   "Writing user data..."
#define RT_RESTORE_OK            "Restore complete"
#define RT_RESTORE_FAIL          "Restore failed"
#define RT_RESTORE_ERR_NO_TAR    "Backup file missing"
#define RT_RESTORE_ERR_BAD_TAR   "Backup archive bad"
#define RT_RESTORE_ERR_NO_SPACE  "Not enough free space"
#define RT_RESTORE_ERR_USE_LARGE "Use a larger USB/SD"
#define RT_RESTORE_ERR_STAGE     "Backup check failed"
#define RT_RESTORE_ERR_RESET     "Erase data failed"
#define RT_RESTORE_ERR_APPLY     "Write data failed"
#define RT_RESTORE_ERR_OVERLAY   "Cannot mount user data"
#define RT_NO_BACKUPS            "No backups found"
#define RT_CONFIRM               "Confirm"

/* imageRecover 退出码（与 UI 映射） */
#define RR_OK              0
#define RR_NO_TAR          1
#define RR_BAD_TAR         2
#define RR_NO_SPACE        3
#define RR_STAGE_FAIL      4
#define RR_RESET_FAIL      5
#define RR_APPLY_FAIL      6
#define RR_OVERLAY_FAIL    7

/* /tmp/restore_phase 阶段号 */
#define RP_CHECK 1
#define RP_STAGE 2
#define RP_ERASE 3
#define RP_APPLY 4

/* Storage（备份/恢复挂载失败：不要提 update.img） */
#define RT_INSERT_USB_1          "Insert a USB drive"
#define RT_INSERT_USB_2          "or a microSD card."
#define RT_CHECK_FS_1            "Check the device"
#define RT_CHECK_FS_2            "and its filesystem."

/* 仅升级流程使用 */
#define RT_UPGRADE_EXFAT_1       "Large image: use exFAT"
#define RT_UPGRADE_EXFAT_2       "Put update.img in root"

#endif
