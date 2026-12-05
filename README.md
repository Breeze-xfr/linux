# lightlinux

GitHub Actions 构建的轻量 Linux：自定义 x86_64 内核 + Debian 12 (bookworm)
minimal + LXDE + Firefox ESR 的 live ISO。

## 构成

- **内核**：最新 6.12.y LTS，`defconfig` + `config/kernel-fragment.config`
  - Intel/Realtek/MediaTek/Atheros/Broadcom 无线网卡驱动与蓝牙
  - i915 / amdgpu / nouveau / vmwgfx(VirtualBox) / virtio-gpu 图形
  - HDA/USB 声卡、触摸板、ext4/btrfs/xfs/exfat/ntfs3、zram/zswap
  - 无模块签名、无调试信息（体积小、开箱即用）
- **用户态**：Debian 12 minimal + LXDE + LightDM 自动登录
  - zsh（默认 shell）+ bash
  - Firefox ESR（简体中文）
  - NetworkManager + wpa_supplicant + 常见无线固件
  - fcitx5 中文输入法、Noto CJK 字体、PipeWire 音频
- **镜像**：live ISO（BIOS + UEFI 双启动），`boot=live` 直接运行，
  也可用于安装或写入 U 盘

## 使用

1. Actions 页面运行 `build-light-linux`
2. 产物：`kernel`（内核 tar.zst）与 `iso`（可启动镜像）
3. 写入 U 盘：`sudo dd if=lightlinux-*.iso of=/dev/sdX bs=4M status=progress oflag=sync`
4. 或直接在 VirtualBox / QEMU 中挂载 ISO 启动

默认账号：`breeze`（密码 `breeze`，sudo 免密），root 无密码（live 环境）。

## 目录

- `.github/workflows/build.yml` — 内核 + 镜像两阶段构建
- `config/kernel-fragment.config` — 内核配置片段
- `image/build-image.sh` — 根文件系统与 ISO 组装
