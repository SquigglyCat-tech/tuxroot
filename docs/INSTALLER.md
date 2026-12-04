# The TuxRoot installer

Two installers, one penguin:

1. **`tuxroot-installer`** — the graphical zenity wizard (primary).
   Launched from the boot menu entry "TuxRoot Installer" (live session
   starts X + JWM + the wizard automatically) or from the desktop root menu.
2. **`tuxroot-install-text`** — a pure-shell fallback for serial consoles,
   headless machines and rescue installs. Same layout, same safety rules.

## Wizard flow

```
 welcome -> disk -> layout -> account -> confirm ("type INSTALL")
         -> progress (partition, mkfs, rsync, configure, grub) -> done
```

* **Disk step** lists non-removable disks from `lsblk` (demo mode shows
  fake "TUXROOT DEMO" disks and touches nothing).
* **Layout step** shows the plan; confirm step demands the literal string
  `INSTALL`. Both installers refuse to proceed otherwise.
* **Progress** is a fifo-fed `zenity --progress` so each real stage moves
  the bar.

## Target layout (UEFI)

```
${DISK}1   512 MiB   vfat   EFI system partition  -> /boot/efi
${DISK}2   rest      ext4   TuxRoot root (label TUXROOT_ROOT) -> /
```

Installed system details:

* `grub-install --target=x86_64-efi --bootloader-id=TuxRoot` +
  `grub-mkconfig` inside a chroot (splash theme included);
* `/etc/fstab` written by UUID;
* user account + hashed password (user and root), `doas` rule for `wheel`;
* hostname set from the wizard;
* logs: `/tmp/tuxroot-install.log` (shown on failure).

## Demo mode

```sh
TUXROOT_INSTALL_DEMO=1 tuxroot-installer      # GUI, no disk touched
tuxroot-install-text --demo                   # scripted text demo (CI/tour)
```

Demo mode is what the screenshots in `demo/screenshots/` were taken with;
it exercises every dialog and code path except the destructive ones.

## Text installer

` tuxroot-install-text ` walks the same steps with `read` prompts and the
same INSTALL confirmation. It is the fallback the GUI installer execs into
when zenity is missing, and the demo ISO's "Installer" boot entry runs its
`--demo` variant.
