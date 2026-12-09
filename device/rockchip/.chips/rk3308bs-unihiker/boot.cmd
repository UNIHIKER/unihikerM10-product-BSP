# /boot/boot.cmd
# 动态设备检测和参数设置

setenv load_addr "0x05000000"
setenv overlay_error "false"

echo "=== Unihiker boot.cmd (full, expect boot.scr ~9KB) ==="
echo "Boot script loaded from ${devtype} ${devnum}"
echo "U-Boot/Linux: mmc0=eMMC mmc1=TF (mmcblk 同号)"
echo "prefix=${prefix}"
echo "distro_bootpart=${distro_bootpart}"

# 保存按钮触发的recover值
setenv button_recover "${recover}"

# 加载 uEnv.txt 中的静态配置（如果存在）
if fatload ${devtype} ${devnum}:${distro_bootpart} ${load_addr} ${prefix}uEnv.txt; then
    env import -t ${load_addr} ${filesize}
    echo "uEnv.txt loaded"
else
    echo "uEnv.txt not found, using default environment"
fi

# 实现"或"逻辑：按钮或uEnv.txt有1即为1
if test "${button_recover}" = "1" -o "${recover}" = "1"; then
    setenv recover "1"
    echo "进入恢复模式（按钮或配置触发）"
else
    setenv recover "0"
    echo "正常启动模式"
fi

# 清理临时变量
setenv button_recover

# 分区号与 parameter-8G 一致：
# p4=recovery，p5=swap(512MiB)，p6=boot，p7=rootfs，p8=overlay。
# 设备号跟 U-Boot 实际启动的那块盘，不写死 eMMC。
# mmc0=eMMC→mmcblk0，mmc1=TF→mmcblk1；usb/scsi 0→sda，1→sdb。
if test "${devtype}" = "mmc"; then
    setenv boot_dev "/dev/mmcblk${devnum}p6"
    setenv root_dev "/dev/mmcblk${devnum}p7"
    setenv overlay_dev "/dev/mmcblk${devnum}p8"
    echo "boot on mmc${devnum}: ${boot_dev}"
fi
if test "${devtype}" = "usb" -o "${devtype}" = "scsi"; then
    if test "${devnum}" = "1"; then
        setenv linux_disk sdb
    elif test "${devnum}" = "2"; then
        setenv linux_disk sdc
    else
        setenv linux_disk sda
    fi
    setenv boot_dev "/dev/${linux_disk}6"
    setenv root_dev "/dev/${linux_disk}7"
    setenv overlay_dev "/dev/${linux_disk}8"
    echo "boot on ${linux_disk}: ${boot_dev}"
fi
# echo "根设备: ${root_dev}"
# echo "Overlay 设备: ${overlay_dev}"

# 检查是否进入恢复模式
if test "${recover}" = "1"; then
    echo "进入恢复模式..."
    
    # recovery 固定 p4（中间隔了 p5=swap，不能再用 boot_part-1）
    setenv recovery_part 4

    
    # 设置恢复模式的文件名
    setenv kernelimg_recovery "Image_recovery"
    setenv fdtfile_recovery "rk3308bs-unihikerM10-recovery.dtb"
    setenv initrdimg_recovery "initramfs_recovery.cpio.gz"
    
    # 加载恢复模式的内核
    echo "加载恢复内核: ${kernelimg_recovery}"
    echo "${devtype} ${devnum}:${recovery_part} ${kernel_addr_r} ${kernelimg_recovery}"
    if fatload ${devtype} ${devnum}:${recovery_part} ${kernel_addr_r} ${kernelimg_recovery}; then
        echo "恢复内核加载成功"
    else
        echo "Failed to load recovery kernel!"
        # 如果恢复分区加载失败，尝试从当前分区加载
        if fatload ${devtype} ${devnum}:${distro_bootpart} ${kernel_addr_r} ${prefix}${kernelimg_recovery}; then
            echo "从当前分区加载恢复内核成功"
        else
            echo "完全无法加载恢复内核!"
            setenv recover "0"  # 恢复模式失败，回退到正常模式
        fi
    fi
    
    # 加载恢复模式的设备树
    setenv boot_fdt_ok 0
    echo "加载恢复设备树: ${fdtfile_recovery}"
    if fatload ${devtype} ${devnum}:${recovery_part} ${fdt_addr_r} ${fdtfile_recovery}; then
        echo "恢复设备树加载成功"
        setenv boot_fdt_ok 1
    else
        echo "Failed to load recovery device tree!"
        # 尝试从当前分区加载
        if fatload ${devtype} ${devnum}:${distro_bootpart} ${fdt_addr_r} ${prefix}dtb/${kernelversion}/${fdtfile_recovery}; then
            echo "从当前分区加载恢复设备树成功"
            setenv boot_fdt_ok 1
        else
            echo "完全无法加载恢复设备树!"
            setenv recover "0"  # 恢复模式失败，回退到正常模式
        fi
    fi
    
    # 加载恢复模式的 initramfs
    echo "加载恢复 initrd: ${initrdimg_recovery}"
    if fatload ${devtype} ${devnum}:${recovery_part} ${ramdisk_addr_r} ${initrdimg_recovery}; then
        setenv initrdsize ${filesize}
        echo "恢复 initrd 加载成功"
    else
        echo "Failed to load recovery initrd!"
        # 尝试从当前分区加载
        if fatload ${devtype} ${devnum}:${distro_bootpart} ${ramdisk_addr_r} ${prefix}${initrdimg_recovery}; then
            setenv initrdsize ${filesize}
            echo "从当前分区加载恢复 initrd 成功"
        else
            echo "完全无法加载恢复 initrd!"
            setenv recover "0"  # 恢复模式失败，回退到正常模式
        fi
    fi
    
    # 如果恢复模式成功，设置恢复模式的根设备
    if test "${recover}" = "1"; then
        # 设置恢复模式的启动参数
        setenv bootargs "initrd=${initrdimg_recovery} console=ttyS0,1500000n8 panic=10 consoleblank=0 loglevel=${verbosity} init=/init rw recovery  boot=${boot_dev} root=${root_dev} rootfstype=${rootfstype} overlay=${overlay_dev} overlayfstype=${overlayfstype} "
    fi
fi

# 如果不是恢复模式或恢复模式失败，使用正常启动流程
if test "${recover}" != "1"; then
    echo "使用正常启动模式..."
    
    # 动态设备检测和参数设置
    echo "动态检测设备并设置参数..."

    # 设置启动参数
    setenv bootargs "initrd=${initrdimg} console=tty1 console=${console} panic=10 consoleblank=0 loglevel=${verbosity} init=/init boot=${boot_dev} root=${root_dev} rootfstype=${rootfstype} overlay=${overlay_dev} overlayfstype=${overlayfstype} rw"

    # 加载 initrd
    echo "加载 initrd: ${initrdimg}"
    if fatload ${devtype} ${devnum}:${distro_bootpart} ${ramdisk_addr_r} ${prefix}${initrdimg}; then
        setenv initrdsize ${filesize}
    else
        echo "Failed to load initrd!"
    fi

    # 加载内核
    if fatload ${devtype} ${devnum}:${distro_bootpart} ${kernel_addr_r} ${prefix}${kernelimg}; then
        echo "内核加载成功"
    else
        echo "Failed to load kernel!"
    fi

    # 加载设备树
    setenv boot_fdt_ok 0
    if fatload ${devtype} ${devnum}:${distro_bootpart} ${fdt_addr_r} ${prefix}dtb/${kernelversion}/${fdtfile}; then
        echo "设备树加载成功"
        setenv boot_fdt_ok 1
    else
        echo "Failed to load device tree!"
    fi
    
fi

# ==================== 设备树 Overlay 加载 ====================
if test "${boot_fdt_ok}" = "1"; then
fdt addr ${fdt_addr_r}
fdt resize 65536
fi

if test "${recover}" != "1"; then
    # 检查是否定义了 overlays 变量
    if test -n "${overlays}"; then
        echo "加载设备树 Overlays: ${overlays}"

        # 设置 overlay 加载地址（在设备树之后）
        setenv overlay_addr ${fdt_addr_r}
        setexpr overlay_addr ${fdt_addr_r} + 70000

        # 逐个加载和应用 overlay
        setenv overlay_list "${overlays}"
        setenv i 1

        # 新的循环方式，避免使用 break
        while test -n "${overlay_list}"; do
            # 获取第一个 overlay 文件名
            setenv overlay_name
            setenv new_list
            setenv first_item "1"

            for name in ${overlay_list}; do
                if test "${first_item}" = "1"; then
                    setenv overlay_name "${name}"
                    setenv first_item "0"
                else
                    setenv new_list "${new_list} ${name}"
                fi
            done

            setenv overlay_list "${new_list}"
            setenv new_list
            setenv first_item

            echo "加载 Overlay [${i}]: ${overlay_name}"

            # 尝试从多个位置加载 overlay
            # 注意：使用正确的路径前缀
            if fatload ${devtype} ${devnum}:${distro_bootpart} ${overlay_addr} ${prefix}dtb/${kernelversion}/rockchip/overlays/${overlay_name}; then
                echo "Overlay 加载成功，正在应用..."
                fdt apply ${overlay_addr} || setenv overlay_error "true"
            elif fatload ${devtype} ${devnum}:${distro_bootpart} ${overlay_addr} ${prefix}overlays/${overlay_name}; then
                echo "Overlay 加载成功，正在应用..."
                fdt apply ${overlay_addr} || setenv overlay_error "true"
            elif fatload ${devtype} ${devnum}:${distro_bootpart} ${overlay_addr} ${prefix}${overlay_name}; then
                echo "Overlay 加载成功，正在应用..."
                fdt apply ${overlay_addr} || setenv overlay_error "true"
            else
                echo "错误：无法加载 Overlay: ${overlay_name}"
                setenv overlay_error "true"
            fi

            # 增加计数器
            setexpr i ${i} + 1
        done

        # 清理临时变量
        setenv overlay_list
        setenv overlay_name
        setenv i
        setenv overlay_addr
    fi

    if test "${overlay_error}" = "true"; then
        echo "警告：部分 Overlay 加载或应用失败"
    else
        if test -n "${overlays}"; then
            echo "所有 Overlay 加载完成"
        fi
    fi
    # ==================== Overlay 加载结束 ====================
fi

# 启动系统
echo "启动系统..."
if test "${recover}" = "1"; then
    echo "启动恢复系统..."
    booti ${kernel_addr_r} ${ramdisk_addr_r}:${initrdsize} ${fdt_addr_r}
else
    echo "启动正常系统..."
    booti ${kernel_addr_r} ${ramdisk_addr_r}:${initrdsize} ${fdt_addr_r}
fi
