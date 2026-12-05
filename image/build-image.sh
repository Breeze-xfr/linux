#!/usr/bin/env bash
# 构建 Debian 12 (bookworm) minimal + LXDE + Firefox 的 live ISO
# 使用 GitHub Actions 编出的自定义内核（kernel/ 目录）
set -euxo pipefail
export DEBIAN_FRONTEND=noninteractive

cd "$(dirname "$0")/.."
ROOTFS="$PWD/rootfs"
KREL="$(cat kernel/KERNELRELEASE)"
MIRROR="${MIRROR:-http://deb.debian.org/debian}"
SECURITY="${SECURITY:-http://security.debian.org/debian-security}"

echo "== kernel release: $KREL"

# ---------- 1. 基础系统 ----------
rm -rf "$ROOTFS"
debootstrap --arch=amd64 --variant=minbase \
    --include=ca-certificates,gnupg,dbus \
    bookworm "$ROOTFS" "$MIRROR"

cp -f /etc/resolv.conf "$ROOTFS/etc/resolv.conf"

mount -t proc proc "$ROOTFS/proc"
mount -t sysfs sys "$ROOTFS/sys"
mount --bind /dev "$ROOTFS/dev"
mount -t devpts devpts "$ROOTFS/dev/pts"

cat > "$ROOTFS/etc/apt/sources.list" <<EOF
deb $MIRROR bookworm main contrib non-free non-free-firmware
deb $MIRROR bookworm-updates main contrib non-free non-free-firmware
deb $SECURITY bookworm-security main contrib non-free non-free-firmware
EOF

chroot "$ROOTFS" apt-get update

# ---------- 2. 安装软件包 ----------
PKGS="systemd-sysv initramfs-tools live-boot kmod \
    xorg xserver-xorg-video-intel xserver-xorg-video-vesa xserver-xorg-video-fbdev \
    xserver-xorg-video-vmware xserver-xorg-input-libinput \
    lxde-core lxterminal lxrandr lxinput lightdm lightdm-gtk-greeter \
    firefox-esr firefox-esr-l10n-zh-cn \
    zsh bash bash-completion \
    network-manager network-manager-gnome wpasupplicant rfkill iw \
    firmware-iwlwifi firmware-realtek firmware-atheros firmware-misc-nonfree firmware-linux-free \
    fonts-noto-cjk fonts-noto-color-emoji fonts-dejavu-core \
    fcitx5 fcitx5-chinese-addons fcitx5-frontend-gtk3 \
    pipewire pipewire-pulse wireplumber alsa-utils pavucontrol \
    sudo curl wget nano vim-tiny htop pciutils usbutils rsync unzip zip file less \
    locales tzdata keyboard-configuration console-setup \
    dbus-x11 policykit-1 xdg-utils gvfs-backends \
    bluez bluez-tools wireless-regdb systemd-timesyncd \
    grub-pc-bin grub-efi-amd64-bin grub2-common parted dosfstools mtools e2fsprogs \
    intel-microcode firmware-sof-signed firmware-brcm80211"

INSTALL=""
for p in $PKGS; do
    if chroot "$ROOTFS" apt-cache show "$p" >/dev/null 2>&1; then
        INSTALL="$INSTALL $p"
    else
        echo "WARN: package not found, skipping: $p"
    fi
done

chroot "$ROOTFS" env DEBIAN_FRONTEND=noninteractive apt-get -y --no-install-recommends \
    -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold install $INSTALL

# ---------- 3. 系统配置 ----------
# 中文环境
echo "zh_CN.UTF-8 UTF-8" > "$ROOTFS/etc/locale.gen"
chroot "$ROOTFS" locale-gen
cat > "$ROOTFS/etc/default/locale" <<EOF
LANG=zh_CN.UTF-8
LC_TIME=zh_CN.UTF-8
EOF

# 时区 / 主机名
ln -sf /usr/share/zoneinfo/Asia/Shanghai "$ROOTFS/etc/localtime"
echo "Asia/Shanghai" > "$ROOTFS/etc/timezone"
echo "lightlinux" > "$ROOTFS/etc/hostname"
printf '127.0.0.1 localhost\n127.0.1.1 lightlinux\n' > "$ROOTFS/etc/hosts"

# 输入法环境
cat > "$ROOTFS/etc/environment" <<EOF
GTK_IM_MODULE=fcitx
QT_IM_MODULE=fcitx
XMODIFIERS=@im=fcitx
EOF

# 默认用户
chroot "$ROOTFS" useradd -m -s /usr/bin/zsh -G sudo,audio,video,netdev,plugdev,bluetooth breeze
echo 'breeze:breeze' | chroot "$ROOTFS" chpasswd
echo 'breeze ALL=(ALL) NOPASSWD:ALL' > "$ROOTFS/etc/sudoers.d/90-breeze"
chmod 440 "$ROOTFS/etc/sudoers.d/90-breeze"

# 启用服务（chroot 内离线 enable）
chroot "$ROOTFS" systemctl enable systemd-timesyncd NetworkManager bluetooth lightdm 2>/dev/null || true
ln -sf /lib/systemd/system/lightdm.service "$ROOTFS/etc/systemd/system/display-manager.service"

# 安装器与桌面入口
install -Dm755 "$PWD/tools/lightlinux-install" "$ROOTFS/usr/local/sbin/lightlinux-install"
cat > "$ROOTFS/usr/share/applications/lightlinux-install.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=安装 Light Linux 到硬盘
Comment=把当前系统安装到磁盘（会清空目标磁盘）
Exec=lxterminal -e "sudo lightlinux-install"
Icon=drive-harddisk
Terminal=false
Categories=System;
DESK
mkdir -p "$ROOTFS/home/breeze/Desktop"
cp "$ROOTFS/usr/share/applications/lightlinux-install.desktop" "$ROOTFS/home/breeze/Desktop/"
chmod +x "$ROOTFS/home/breeze/Desktop/lightlinux-install.desktop"
chown -R 1000:1000 "$ROOTFS/home/breeze/Desktop" 2>/dev/null || true

# LightDM 自动登录
mkdir -p "$ROOTFS/etc/lightdm/lightdm.conf.d"
cat > "$ROOTFS/etc/lightdm/lightdm.conf.d/50-autologin.conf" <<EOF
[Seat:*]
autologin-user=breeze
autologin-user-timeout=0
user-session=LXDE
EOF

# ---------- 4. 安装自定义内核 ----------
install -Dm644 "kernel/boot/vmlinuz-$KREL"        "$ROOTFS/boot/vmlinuz-$KREL"
install -Dm644 "kernel/boot/System.map-$KREL"     "$ROOTFS/boot/System.map-$KREL"
install -Dm644 "kernel/boot/config-$KREL"         "$ROOTFS/boot/config-$KREL"
mkdir -p "$ROOTFS/lib/modules"
cp -a "kernel/lib/modules/$KREL" "$ROOTFS/lib/modules/$KREL"

chroot "$ROOTFS" depmod -a "$KREL"
chroot "$ROOTFS" update-initramfs -c -k "$KREL"

test -s "$ROOTFS/boot/initrd.img-$KREL"
echo "== initrd: $(du -h "$ROOTFS/boot/initrd.img-$KREL" | cut -f1)"

# ---------- 5. 清理 ----------
chroot "$ROOTFS" apt-get clean
rm -rf "$ROOTFS/var/lib/apt/lists/"*
rm -f "$ROOTFS/etc/machine-id"
: > "$ROOTFS/etc/machine-id"
rm -rf "$ROOTFS/tmp/"*

umount "$ROOTFS/dev/pts" "$ROOTFS/dev" "$ROOTFS/sys" "$ROOTFS/proc"

# ---------- 6. 生成 ISO ----------
rm -rf iso out
mkdir -p iso/live iso/boot/grub out

mksquashfs "$ROOTFS" iso/live/filesystem.squashfs \
    -comp zstd -Xcompression-level 15 -noappend \
    -e boot -e var/cache/apt -e usr/share/doc

cp "$ROOTFS/boot/vmlinuz-$KREL"     iso/live/vmlinuz
cp "$ROOTFS/boot/initrd.img-$KREL"  iso/live/initrd.img

cat > iso/boot/grub/grub.cfg <<EOF
set default=0
set timeout=5

menuentry "Light Linux (Debian 12 + LXDE, 内核 $KREL)" {
    linux /live/vmlinuz boot=live quiet splash
    initrd /live/initrd.img
}

menuentry "Light Linux - 安全模式 (nomodeset)" {
    linux /live/vmlinuz boot=live nomodeset
    initrd /live/initrd.img
}
EOF

grub-mkrescue -o "out/lightlinux-$KREL.iso" iso -- -volid LIGHTLINUX

ls -lh out/
