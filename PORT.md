# RockOS Slate → RMX2185 port notes

## Target

- Realme G35 (RMX2185), MediaTek MT6765, `aarch64`
- Android 12 custom ROM, unlocked bootloader, TWRP already flashed
- Single `boot`/`recovery` (no A/B slots shown)
- Partitions include `boot`, `recovery`, `dtbo`, `vbmeta`, `vbmeta_system`, `super`, `userdata`
- Stock ROM available for rollback

## What the ISO actually is

`rockos-slate-x86_64.1.iso` is an **amd64** Ubuntu 24.04 live image (Casper), not a generic desktop:

- 453 packages in the squashfs rootfs
- Custom kiosk session: `cage` → `/usr/libexec/slate-app` → `slated.py` (Python hardware/system bridge) + Firefox
- Slate configs under `/etc/sysctl.d/99-slate.conf`, `/etc/systemd/system/slate-session.service`, `/etc/udev/rules.d/70-rockos-slate.rules`, polkit rules
- Firefox is a conda-forge `linux-64` build in `/opt/firefox` (amd64)
- x86-only packages to skip on ARM: `amd64-microcode`, `intel-microcode`, `libdrm-intel1`, Intel firmware packages
- The ISO kernel/initrd are amd64; they cannot boot the ARM64 phone
- No RockOS source and no ARM64 build are available

## Plan

1. **Rebuild the userland for arm64**
   - Bootstrap an arm64 Ubuntu 24.04 rootfs from the ISO's package list.
   - Skip x86-only microcode/firmware packages.
   - Copy/adapt the Slate shell, session, udev, polkit, and scale scripts (mostly shell/Python/text).
   - Replace the conda amd64 Firefox with an ARM64 build (conda-forge `linux-aarch64` or an ARM64 package).
   - Add the phone's kernel modules/firmware (from the custom ROM/system) as needed.

2. **Get an ARM64 kernel/boot path**
   - Extract the kernel and modules from the custom ROM's `boot` image and `/lib/modules` or `/vendor/lib/modules`.
   - Build a Linux initramfs/boot image that boots the new rootfs (`root=` to the new partition), preserving required `/proc/cmdline` parameters.
   - Handle AVB/vbmeta: unlocked bootloader may allow disabling verification or using a properly signed boot image.
   - If the ROM's kernel lacks required drivers/modules, build a kernel from the ROM's source/device tree for MT6765.

3. **Install and dualboot**
   - Allocate a partition (logical partition in `super` if there is free space; otherwise shrink `userdata`).
   - Format ext4/f2fs, install the rootfs, and configure the boot image/initramfs to mount it.
   - Because there is a single `boot`, keep both Android and Linux boot images and a switcher (TWRP script or root script/app), or a boot manager.
   - Include a rollback/test plan and stock-ROM recovery steps.

4. **Package and test**
   - TWRP zip containing the rootfs, kernel/initrd, boot images, partition/switch scripts, and documentation.
   - Test boot, display/touch, hardware keys, flash LED, audio, network/telephony, and switching back to Android.
   - Fall back to stock ROM if the kernel/driver support is insufficient.

## Blockers

- ARM64 kernel/modules/boot image for MT6765 (the ISO's kernel is amd64)
- Free space in `super` or a safe way to shrink `userdata`
- Confirmed driver coverage for display/touch/audio/modem on this specific device
- No RockOS source; the userland must be reconstructed from the ISO package list/configs