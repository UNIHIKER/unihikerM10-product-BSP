obj-m += ns2009.o

ARCH            ?= arm64
CROSS_COMPILE   ?= /home/rockchip/rk3308bs_6.1/prebuilts/gcc/linux-x86/aarch64/gcc-arm-10.3-2021.07-x86_64-aarch64-none-linux-gnu/bin/aarch64-none-linux-gnu-

KDIR := /home/rockchip/rk3308bs_6.1/kernel-6.1

PWD := $(shell pwd)

all:
	$(MAKE) ARCH=$(ARCH) CROSS_COMPILE=$(CROSS_COMPILE) -C $(KDIR) M=$(PWD) modules

clean:
	$(MAKE) ARCH=$(ARCH) CROSS_COMPILE=$(CROSS_COMPILE) -C $(KDIR) M=$(PWD) clean
	rm -rf *.ko *.o *.mod *.mod.o .ns2009.* *.mod.c *.symvers modul* .tmp_* .*.cmd