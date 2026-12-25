#!/bin/bash
# ============================================================================
# RockOS Slate ARM64 - Full Build Script for RMX2185
# Builds: ARM64 rootfs + initramfs + boot image + TWRP flashable zip
# 
# Prerequisites:
#   - x86_64 Linux machine with internet access
#   - rmx2185.tar from phone (contains boot.img + modules + firmware)
#   - Perl 5.30+ installed
#   - dpkg-deb, wget, tar, gzip installed
#
# Usage: ./build-all.sh [path-to-rmx2185.tar] [output-dir]
# ============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RMMX_TAR="${1:-/tmp/rmx2185.tar}"
OUT_DIR="${2:-$(pwd)}"
ISO_URL="https://github.com/drippydingus/RockOS-Slate-ARM64/releases/download/test/rockos-slate-x86_64.1.iso"
ISO_SHA256="10c2e23db57e2b81412da2b381f8bff4fcdc4e081570d58629ebbe58801c69e5"

mkdir -p "$OUT_DIR"
cd "$OUT_DIR"

echo "============================================"
echo " RockOS Slate ARM64 Full Build"
echo " Output: $OUT_DIR"
echo "============================================"

# ============================================================================
# Step 1: Download and verify ISO
# ============================================================================
echo "=== Step 1: Downloading ISO ==="
ISO_FILE="$OUT_DIR/rockos-slate-x86_64.1.iso"
if [ ! -f "$ISO_FILE" ]; then
    wget -O "$ISO_FILE" "$ISO_URL"
    echo "  Downloaded"
fi
echo "  Verifying SHA-256..."
ACTUAL_SHA=$(sha256sum "$ISO_FILE" | awk '{print $1}')
if [ "$ACTUAL_SHA" = "$ISO_SHA256" ]; then
    echo "  SHA-256 OK"
else
    echo "  WARNING: SHA-256 mismatch (expected $ISO_SHA256, got $ACTUAL_SHA)"
fi

# ============================================================================
# Step 2: Extract ISO squashfs
# ============================================================================
echo "=== Step 2: Extracting ISO ==="
ROOTFS_AMD64="$OUT_DIR/rootfs-amd64"
if [ ! -d "$ROOTFS_AMD64" ]; then
    mkdir -p "$ROOTFS_AMD64"
    # Use 7z or squashfs-tools to extract
    if command -v unsquashfs &>/dev/null; then
        # Find squashfs in ISO
        mkdir -p "$OUT_DIR/iso-mount"
        # Mount ISO (requires root) or use 7z
        if command -v 7z &>/dev/null; then
            7z x "$ISO_FILE" -o"$OUT_DIR/iso-extract" >/dev/null 2>&1
            unsquashfs -d "$ROOTFS_AMD64" "$OUT_DIR/iso-extract/casper/filesystem.squashfs" 2>/dev/null || true
        fi
    else
        echo "  WARNING: unsquashfs not found. Install squashfs-tools."
        echo "  Skipping ISO extraction - you need /tmp/rootfs with Slate files"
    fi
fi

# ============================================================================
# Step 3: Find/extract rmx2185.tar (boot.img + modules + firmware)
# ============================================================================
echo "=== Step 3: Locating rmx2185 data ==="
RMMX_DIR=""

# Check if already extracted in common locations
for cand in "$OUT_DIR/rmx2185" "$HOME/tmp" "$HOME/rmx2185" "./rmx2185" "/tmp/rmx2185"; do
    if [ -f "$cand/sdcard/boot.img" ]; then
        RMMX_DIR="$cand"
        echo "  Found extracted data at $RMMX_DIR"
        break
    elif [ -f "$cand/boot.img" ]; then
        RMMX_DIR="$cand"
        echo "  Found extracted data at $RMMX_DIR"
        break
    fi
done

# If not found, try to extract from tar
if [ -z "$RMMX_DIR" ]; then
    if [ -f "$RMMX_TAR" ]; then
        RMMX_DIR="$OUT_DIR/rmx2185"
        mkdir -p "$RMMX_DIR"
        tar -xf "$RMMX_TAR" -C "$RMMX_DIR"
        echo "  Extracted from $RMMX_TAR"
    else
        # Search for rmx2185.tar
        FOUND_TAR=$(find / -name "rmx2185.tar" 2>/dev/null | head -1)
        if [ -n "$FOUND_TAR" ]; then
            RMMX_DIR="$OUT_DIR/rmx2185"
            mkdir -p "$RMMX_DIR"
            tar -xf "$FOUND_TAR" -C "$RMMX_DIR"
            echo "  Extracted from $FOUND_TAR"
        else
            echo "  ERROR: rmx2185.tar not found"
            exit 1
        fi
    fi
fi

# Find boot.img
BOOT_IMG=""
for cand in "$RMMX_DIR/sdcard/boot.img" "$RMMX_DIR/boot.img"; do
    if [ -f "$cand" ]; then
        BOOT_IMG="$cand"
        break
    fi
done
if [ -z "$BOOT_IMG" ]; then
    echo "  ERROR: boot.img not found in $RMMX_DIR"
    exit 1
fi
echo "  Found boot.img at $BOOT_IMG"

# Find modules
MODULES_DIR=""
for cand in "$RMMX_DIR/vendor/lib/modules" "$RMMX_DIR/lib/modules"; do
    if [ -d "$cand" ]; then
        MODULES_DIR="$cand"
        break
    fi
done
echo "  Found modules at $MODULES_DIR"

# Find firmware
FIRMWARE_TAR=""
for cand in "$RMMX_DIR/sdcard/firmware.tar" "$RMMX_DIR/firmware.tar"; do
    if [ -f "$cand" ]; then
        FIRMWARE_TAR="$cand"
        break
    fi
done
echo "  Found firmware at ${FIRMWARE_TAR:-not found}"

# Use the included perl script to parse boot.img
if [ -f "$SCRIPT_DIR/parse-boot.pl" ]; then
    cd "$RMMX_DIR" && perl "$SCRIPT_DIR/parse-boot.pl" >/dev/null 2>&1
    cd "$OUT_DIR"
fi

# ============================================================================
# Step 4: Bootstrap ARM64 rootfs
# ============================================================================
echo "=== Step 4: Bootstrapping ARM64 rootfs ==="
ROOTFS_DIR="$OUT_DIR/rootfs-arm64"
if [ ! -d "$ROOTFS_DIR" ]; then
    # Get debootstrap
    mkdir -p /tmp/debootstrap-work
    cd /tmp/debootstrap-work
    if ! command -v debootstrap &>/dev/null; then
        # Clean up any broken previous extraction
        rm -rf /tmp/debootstrap-work/dbd
        mkdir -p /tmp/debootstrap-work
        cd /tmp/debootstrap-work
        wget -q "http://ftp.debian.org/debian/pool/main/d/debootstrap/debootstrap_1.0.145_all.deb" -O debootstrap.deb
        dpkg-deb -x debootstrap.deb /tmp/debootstrap-work/dbd
        cd "$OUT_DIR"
        DEBOOTSTRAP_DIR="/tmp/debootstrap-work/dbd/usr/share/debootstrap"
        DEBOOTSTRAP_BIN="/tmp/debootstrap-work/dbd/usr/sbin/debootstrap"
        # Remove root check (pattern-based, not line-number based)
        sed -i '/debootstrap can only run as root/d' "$DEBOOTSTRAP_BIN"
        sed -i '/if in_path id && \[ "\$(id -u)" -ne 0 \]; then/,/^fi$/d' "$DEBOOTSTRAP_BIN"
    else
        DEBOOTSTRAP_DIR=""
        DEBOOTSTRAP_BIN="debootstrap"
    fi
    cd "$OUT_DIR"

    rm -rf "$ROOTFS_DIR"
    if [ -n "$DEBOOTSTRAP_DIR" ]; then
        DEBOOTSTRAP_DIR="$DEBOOTSTRAP_DIR" "$DEBOOTSTRAP_BIN" --foreign --arch arm64 --no-check-gpg noble "$ROOTFS_DIR" http://ports.ubuntu.com/ubuntu-ports/
    else
        debootstrap --foreign --arch arm64 --no-check-gpg noble "$ROOTFS_DIR" http://ports.ubuntu.com/ubuntu-ports/
    fi
fi

# ============================================================================
# Step 5: Copy Slate files
# ============================================================================
echo "=== Step 5: Copying Slate files ==="
if [ -d "$ROOTFS_AMD64" ]; then
    # Copy all Slate-related files
    for f in etc/apt/apt.conf.d/99slate etc/initramfs-tools/conf.d/slate.conf \
             etc/polkit-1/rules.d/50-rockos-slate.rules etc/sysctl.d/99-slate.conf \
             etc/systemd/system/slate-session.service etc/udev/rules.d/70-rockos-slate.rules; do
        mkdir -p "$ROOTFS_DIR/$(dirname "$f")"
        cp "$ROOTFS_AMD64/$f" "$ROOTFS_DIR/$f" 2>/dev/null || true
    done
    # Copy directories
    for d in usr/libexec/slate-app usr/libexec/slated.py usr/libexec/slate-session \
             usr/share/slate usr/src/rockos-slate var/spool/slate; do
        mkdir -p "$ROOTFS_DIR/$(dirname "$d")"
        cp -a "$ROOTFS_AMD64/$d" "$ROOTFS_DIR/$d" 2>/dev/null || true
    done
    # systemd symlink
    mkdir -p "$ROOTFS_DIR/etc/systemd/system/graphical.target.wants"
    ln -sf /etc/systemd/system/slate-session.service "$ROOTFS_DIR/etc/systemd/system/graphical.target.wants/slate-session.service" 2>/dev/null || true
    echo "  Slate files copied"
fi

# ============================================================================
# Step 6: Install Firefox ARM64
# ============================================================================
echo "=== Step 6: Installing Firefox ARM64 ==="
mkdir -p "$ROOTFS_DIR/opt"
wget -q "https://archive.mozilla.org/pub/firefox/releases/162.0/linux-aarch64/en-US/firefox-162.0.tar.xz" -O /tmp/firefox-162.0-aarch64.tar.xz
tar -xf /tmp/firefox-162.0-aarch64.tar.xz -C "$ROOTFS_DIR/opt" --strip-components=1
mkdir -p "$ROOTFS_DIR/opt/firefox/bin"
ln -sf ../firefox "$ROOTFS_DIR/opt/firefox/bin/firefox" 2>/dev/null || true
ln -sf ../firefox "$ROOTFS_DIR/opt/firefox/bin/firefox-bin" 2>/dev/null || true

# Firefox ESR wrapper
mkdir -p "$ROOTFS_DIR/usr/local/bin"
cat > "$ROOTFS_DIR/usr/local/bin/firefox-esr" <<'FIREFOX_WRAPPER'
#!/bin/sh
export MOZ_ENABLE_WAYLAND=1
P="$HOME/.mozilla-browser"; mkdir -p "$P"
SCALE="$(cat "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/slate-scale" 2>/dev/null || echo 1.0)"
exec /opt/firefox/bin/firefox --profile "$P" "$@"
FIREFOX_WRAPPER
chmod 755 "$ROOTFS_DIR/usr/local/bin/firefox-esr"

# ============================================================================
# Step 7: Add kernel modules
# ============================================================================
echo "=== Step 7: Adding kernel modules ==="
KVER="4.19.128-MinatiKernel-Karashi-2.0"
mkdir -p "$ROOTFS_DIR/lib/modules/$KVER"
if [ -n "$MODULES_DIR" ] && [ -d "$MODULES_DIR" ]; then
    cp -a "$MODULES_DIR/"*.ko "$ROOTFS_DIR/lib/modules/$KVER/" 2>/dev/null || true
    cp -a "$MODULES_DIR"/modules.* "$ROOTFS_DIR/lib/modules/$KVER/" 2>/dev/null || true
    echo "  Modules copied"
fi

# ============================================================================
# Step 8: Add firmware
# ============================================================================
echo "=== Step 8: Adding firmware ==="
FIRMWARE_DIR="$OUT_DIR/firmware"
if [ -n "$FIRMWARE_TAR" ] && [ -f "$FIRMWARE_TAR" ]; then
    mkdir -p "$FIRMWARE_DIR"
    tar -xf "$FIRMWARE_TAR" -C "$FIRMWARE_DIR" 2>/dev/null || true
fi
# Also check if firmware.tar was in the tar root
if [ -f "$RMMX_DIR/firmware.tar" ]; then
    mkdir -p "$FIRMWARE_DIR"
    tar -xf "$RMMX_DIR/firmware.tar" -C "$FIRMWARE_DIR" 2>/dev/null || true
fi
if [ -d "$FIRMWARE_DIR/vendor/firmware" ]; then
    mkdir -p "$ROOTFS_DIR/vendor/firmware" "$ROOTFS_DIR/lib/firmware" "$ROOTFS_DIR/lib/firmware/$KVER"
    cp -a "$FIRMWARE_DIR/vendor/firmware/"* "$ROOTFS_DIR/vendor/firmware/"
    cp -a "$FIRMWARE_DIR/vendor/firmware/"* "$ROOTFS_DIR/lib/firmware/"
    cp -a "$FIRMWARE_DIR/vendor/firmware/"* "$ROOTFS_DIR/lib/firmware/$KVER/"
    echo "  Firmware copied"
fi

# ============================================================================
# Step 9: Build initramfs
# ============================================================================
echo "=== Step 9: Building initramfs ==="
INITRAMFS_DIR="$OUT_DIR/initramfs"
if [ ! -d "$INITRAMFS_DIR" ]; then
    mkdir -p "$INITRAMFS_DIR"/{bin,usr/sbin,proc,sys,dev,mnt/root,etc,lib/aarch64-linux-gnu}

    # Copy binaries from rootfs
    cp "$ROOTFS_DIR/bin/dash" "$INITRAMFS_DIR/bin/"
    cp "$ROOTFS_DIR/bin/mount" "$INITRAMFS_DIR/bin/"
    cp "$ROOTFS_DIR/usr/sbin/switch_root" "$INITRAMFS_DIR/usr/sbin/"
    # Copy needed libs
    for lib in libc.so.6 ld-linux-aarch64.so.1 libmount.so.1.1.0 libselinux.so.1 \
               libblkid.so.1.1.0 libpcre2-8.so.0.11.2 libuuid.so.1.3.0; do
        cp "$ROOTFS_DIR/lib/aarch64-linux-gnu/$lib" "$INITRAMFS_DIR/lib/aarch64-linux-gnu/" 2>/dev/null || true
    done
    # Symlinks
    cd "$INITRAMFS_DIR/lib/aarch64-linux-gnu"
    ln -sf libmount.so.1.1.0 libmount.so.1 2>/dev/null || true
    ln -sf libblkid.so.1.1.0 libblkid.so.1 2>/dev/null || true
    ln -sf libpcre2-8.so.0.11.2 libpcre2-8.so.0 2>/dev/null || true
    ln -sf libuuid.so.1.3.0 libuuid.so.1 2>/dev/null || true
    cd "$OUT_DIR"
    ln -sf aarch64-linux-gnu/ld-linux-aarch64.so.1 "$INITRAMFS_DIR/lib/ld-linux-aarch64.so.1" 2>/dev/null || true

    # Write init script
    cat > "$INITRAMFS_DIR/init" <<'INIT_SCRIPT'
#!/bin/sh
export PATH=/bin:/usr/sbin:/sbin
export ROOT=""
for kv in $(cat /proc/cmdline 2>/dev/null); do
    case "$kv" in root=*) ROOT="${kv#root=}";; esac
done
[ -z "$ROOT" ] && ROOT="/dev/block/by-name/linuxroot"
mount -t proc proc /proc 2>/dev/null
mount -t sysfs sys /sys 2>/dev/null
mount -t devtmpfs dev /dev 2>/dev/null || true
mkdir -p /mnt/root
try_mount() {
    for dev in "$@"; do [ -b "$dev" ] || continue
        if mount -t ext4 "$dev" /mnt/root 2>/dev/null; then echo "mounted root on $dev"; return 0; fi
    done; return 1
}
if [ -n "$ROOT" ] && [ -b "$ROOT" ]; then try_mount "$ROOT" || true
else try_mount /dev/block/by-name/linuxroot /dev/block/by-name/userdata || true; fi
if [ ! -x /mnt/root/sbin/init ]; then echo "no rootfs; dropping to shell"; exec /bin/sh; fi
exec /usr/sbin/switch_root /mnt/root /sbin/init
INIT_SCRIPT
    chmod 755 "$INITRAMFS_DIR/init"
fi

# Build cpio
perl "$SCRIPT_DIR/mkcpio.pl" "$INITRAMFS_DIR" > "$OUT_DIR/initramfs.cpio" 2>/dev/null
gzip -c "$OUT_DIR/initramfs.cpio" > "$OUT_DIR/initramfs.cpio.gz"

# ============================================================================
# Step 10: Repack boot image
# ============================================================================
echo "=== Step 10: Repacking boot image ==="
# Extract kernel from boot.img
EXTRACTED_DIR="$OUT_DIR/extracted"
mkdir -p "$EXTRACTED_DIR"
if [ ! -f "$EXTRACTED_DIR/kernel" ]; then
    perl -e '
        my $f = shift;
        open my $fh, "<:raw", $f or die $!;
        read $fh, my $hdr, 2048;
        my $ksz = unpack("V", substr($hdr,8,4));
        my $ps = unpack("V", substr($hdr,36,4));
        seek $fh, $ps, 0;
        read $fh, my $k, $ksz;
        open my $o, ">:raw", shift; print $o $k; close $o;
        print "kernel extracted: $ksz bytes\n";
    ' "$BOOT_IMG" "$EXTRACTED_DIR/kernel"
fi
if [ ! -f "$EXTRACTED_DIR/dtb.img" ]; then
    perl -e '
        my $f = shift;
        open my $fh, "<:raw", $f or die $!;
        read $fh, my $hdr, 2048;
        my $ksz = unpack("V", substr($hdr,8,4));
        my $rsz = unpack("V", substr($hdr,16,4));
        my $ps = unpack("V", substr($hdr,36,4));
        my $hv = unpack("V", substr($hdr,40,4));
        my $koff = $ps;
        my $roff = $koff + int(($ksz+$ps-1)/$ps)*$ps;
        my $soff = $roff + int(($rsz+$ps-1)/$ps)*$ps;
        my $dtoff = $soff;
        my $dsz = 0;
        if ($hv >= 2) { $dsz = unpack("V", substr($hdr,1648,4)); }
        seek $fh, $dtoff, 0;
        read $fh, my $d, $dsz;
        open my $o, ">:raw", shift; print $o $d; close $o;
        print "dtb extracted: $dsz bytes\n";
    ' "$BOOT_IMG" "$EXTRACTED_DIR/dtb.img"
fi
KERNEL_GZ="$OUT_DIR/kernel.gz"
gzip -c "$EXTRACTED_DIR/kernel" > "$KERNEL_GZ"
DTB="$EXTRACTED_DIR/dtb.img"
CMDLINE="bootopt=64S3,32N2,64N2 androidboot.init_fatal_reboot_target=recovery buildvariant=userdebug androidboot.hardware=mt6765 androidboot.verifiedbootstate=orange root=/dev/block/by-name/linuxroot rootwait"
perl "$SCRIPT_DIR/mkbootimg.pl" "$KERNEL_GZ" "$OUT_DIR/initramfs.cpio.gz" "$DTB" "$OUT_DIR/boot-new.img" "$CMDLINE" 0x40080000 2048 0 2

# ============================================================================
# Step 11: Create TWRP flashable zip
# ============================================================================
echo "=== Step 11: Creating TWRP zip ==="
TWRP_DIR="$OUT_DIR/twrp"
rm -rf "$TWRP_DIR"
mkdir -p "$TWRP_DIR/META-INF/com/google/android"
cp "$OUT_DIR/boot-new.img" "$TWRP_DIR/boot-new.img"

cat > "$TWRP_DIR/META-INF/com/google/android/updater-script" <<'UPDATER'
ui_print("RockOS Slate ARM64 for RMX2185");
ui_print("Flashing boot image...");
package_extract_file("boot-new.img", "/dev/block/by-name/boot");
ui_print("Boot image flashed.");
ui_print("Reboot to use RockOS Slate.");
UPDATER

cat > "$TWRP_DIR/META-INF/com/google/android/update-binary" <<'UPDATEBINARY'
#!/sbin/sh
OUTFD=$2
ZIP=$3
ui_print() { echo "ui_print $1" > /proc/self/fd/$OUTFD; }
ui_print "RockOS Slate ARM64 for RMX2185"
ui_print "Flashing boot image..."
dd if=/tmp/boot-new.img of=/dev/block/by-name/boot bs=4096
ui_print "Boot image flashed successfully."
ui_print "Reboot to use RockOS Slate."
UPDATEBINARY
chmod 755 "$TWRP_DIR/META-INF/com/google/android/update-binary"

perl "$SCRIPT_DIR/mkzip.pl" "$TWRP_DIR" "$OUT_DIR/rockos-slate-arm64-twrp.zip"

# ============================================================================
# Done
# ============================================================================
echo ""
echo "============================================"
echo " BUILD COMPLETE"
echo "============================================"
echo " Output directory: $OUT_DIR"
echo " TWRP zip: $OUT_DIR/rockos-slate-arm64-twrp.zip"
echo " Boot image: $OUT_DIR/boot-new.img"
echo " Initramfs: $OUT_DIR/initramfs.cpio.gz"
echo " Rootfs: $ROOTFS_DIR"
echo "============================================"
echo ""
echo "Next steps:"
echo "1. Upload artifacts to GitHub"
echo "2. Flash TWRP zip on phone"
echo "3. Create linuxroot partition in super"
echo "4. Copy rootfs to linuxroot partition"
echo "5. Reboot"
