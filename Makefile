# TuxRoot Linux 1.0 "Emperor" -- top-level build
KERNEL_DIR := build/demo/linux-6.12.120
BUSYBOX_DIR := build/demo/busybox-1.38.0

.PHONY: all demo full splash busybox kernel qemu clean shots

all: demo

## text-first demo ISO (the boot-tested artifact)
demo: splash busybox
	sh build/demo/build-iso.sh

## full desktop ISO (Alpine-based; needs network)
## reuses the boot skeleton (kernel/GRUB/theme/El Torito images) from the
## demo ISO -- build that first; the rootfs itself comes from Alpine repos
full: splash
	sh build/build-full.sh

## tuxsplash (framebuffer splash animator)
splash:
	$(MAKE) -C initramfs/tuxsplash

## static busybox 1.38 (CONFIG_TC must stay off -- see docs/BUILD.md FAQ)
busybox:
	@[ -x $(BUSYBOX_DIR)/busybox ] || { \
	  echo "build $(BUSYBOX_DIR) first -- commands in docs/BUILD.md"; exit 1; }

## custom 6.12 LTS kernel
kernel:
	@[ -f $(KERNEL_DIR)/arch/x86/boot/bzImage ] || { \
	  echo "build $(KERNEL_DIR) first -- commands in docs/BUILD.md"; exit 1; }

## boot the demo ISO in QEMU (headless, serial log + screenshots via demo/qemu-ctl.sh)
qemu:
	sh demo/qemu-run.sh

clean:
	rm -rf build/demo/work build/demo/work-full
	$(MAKE) -C initramfs/tuxsplash clean
