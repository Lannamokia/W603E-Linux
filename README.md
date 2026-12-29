# W603E V2 Linux

> [!CAUTION]
> **已开启安全启动（Secure Boot）的设备严禁刷写本固件，否则会变砖。**
>
> W603E 有多个硬件版本，部分设备的 CPU（SoC）可能已烧录安全启动熔丝。不能仅凭型号判断是否可刷。刷机前必须在原厂 Android 下通过 ADB root shell 核验本机的启动参数。
>
> 只要看到 `fuse.programmed=1` 或 `androidboot.secureboot=1` 中的任意一项，**立即停止，不要刷写**。无法取得 root 权限、字段缺失、结果不一致或无法确认安全启动已关闭时，也不要刷写。**未找到字段不等于安全启动已关闭。**

中兴 W603E V2（W603E_MH / RK3568 / MT7663S）的 Debian 13 arm64 桌面移植。当前发行配置为 Linux 6.12.69 #16、KDE Plasma 6.3.6 Wayland 和 Mesa Panfrost。非原厂固件，不适用于仅型号相似的设备。

**刷写 `update.img` 会重建 GPT，覆盖 eMMC 上的系统和用户数据。** 先离线备份，核对主板、屏幕、电池及充电控制器。自动验证不等于实机冷启动或充电安全验收，初次测试请现场看护。详见[刷机及验收说明](tools/release/README_mesa16_zh-CN.txt)。首次启动需为 `w603e` 设置密码，默认锁定 root 密码，SSH 不自动启动。

## 刷机前核验安全启动

在原厂 Android 中开启 USB 调试，连接电脑并授权。进入 Loader 或擦除 eMMC **之前**，在电脑终端依次执行：

```sh
adb root
adb wait-for-device
adb shell
```

进入 Android shell 后先执行 `id`，确认输出包含 `uid=0`，再读取启动参数：

```sh
cat /proc/cmdline
if [ -r /proc/bootconfig ]; then cat /proc/bootconfig; fi
```

检查全部输出中的 `fuse.programmed` 和 `androidboot.secureboot`。`bootconfig` 中的值可能带引号，例如 `androidboot.secureboot = "1"` 同样表示已开启，禁止刷写。

## 下载

- [Releases](https://github.com/Lannamokia/W603E-Linux/releases)：新标签对应的正式下载入口。GitHub 自动生成的 **Source code** 不是刷机镜像。
- [Actions](https://github.com/Lannamokia/W603E-Linux/actions/workflows/firmware.yml)：分支推送的测试包在对应运行的 Artifacts 中，保留 3 天。先解开 Artifact 外层 ZIP。
- 用 `sha256sum -c 文件名.7z.sha256` 验证下载，再用 7-Zip 解压。发行包内含 `update.img`、`SHA256SUMS.txt`、`BUILDINFO.txt`、`packages.tsv` 和 `README_zh-CN.txt`。在解压目录运行 `sha256sum -c SHA256SUMS.txt` 验证内容。

## 自动构建

[工作流](.github/workflows/firmware.yml) 在每次分支 push 时为推送的 HEAD 构建一次，文件名用提交 SHA 前 12 位；**不创建或更新 Release**。新建并推送任意标签（无需 `v` 前缀），或在 GitHub 发布 Release 时，生成 `W603E-V2-<tag>.7z` 及同名 `.sha256`，发布到原标签。标签删除或移动不会触发标签构建。文件名中的斜杠等字符编码为 `_HH`，过长的名字截短并附摘要；Git 标签和包内记录保留原文。上传前复核提交，同一标签的发布串行化，已齐全的同名附件不会重复覆盖。只有发布任务获 `contents: write`。

构建使用锁定的 ARM64 基础文件系统、#16 FIT 和板级组件，**不是从零编译内核和全部 Debian 软件**。每次在 Debian 13 容器中交叉编译 VA-API、KIO SMB、Xwayland 等组件，安装桌面与板级配置，生成 ext4；随后用 Wine 运行 Rockchip 工具组装 RKAF/RKFW，再回解、比较分区、在 QEMU 下检查首次设密、服务和图形栈并执行 `7za t`。内核或设备树补丁变更必须另行重建 FIT、配套模块与输入校验清单；单独修改补丁不会自动替换已锁定的内核。

## 本地构建

仅在可信、一次性的 x86-64 Linux 虚拟机运行。需要 Git LFS、Docker、loop/overlayfs、binfmt_misc 和约 40 GiB 空闲空间。容器需要特权以便挂载临时镜像和注册 ARM64 模拟器，不要在存有重要数据的机器运行不受信任的分支。不要直接在宿主机运行 `ci/prepare.sh`。

```bash
git lfs install
git clone https://github.com/Lannamokia/W603E-Linux.git
cd W603E-Linux
git lfs pull
(cd inputs && sha256sum -c debian.sha256)
sha256sum -c inputs/board.sha256
docker build -t w603e-builder ci
export COMMIT=$(git rev-parse HEAD) TAG=''
export STEM=$(python3 ci/name.py)
mkdir -p dist
docker run --rm --privileged --network none --shm-size 1g \
  -e COMMIT -e STEM -e TAG -v "$PWD:/src:ro" -v "$PWD/dist:/export" \
  --mount type=volume,destination=/mnt/j w603e-builder
```

构建目录使用一次性匿名卷，产物写入 `dist/`。只读代码可在克隆时设置 `GIT_LFS_SKIP_SMUDGE=1`，实际构建前再执行 `git lfs pull`。

## 目录

| 路径 | 用途 |
| --- | --- |
| `patches/`、`configs/`、`dts/` | 内核、U-Boot 补丁、配置、设备树和原厂参考；有些文件用于历史版本，不是当前启动镜像 |
| `firmware/`、`rockchip-firmware/` | MediaTek 无线固件与 Rockchip 引导及分区输入 |
| `tools/kde-rootfs-overlay/`、`tools/release/` | KDE、音频、电源、快捷键、网络、镜像构建和校验 |
| `tools/vaapi/`、`tools/chrome/`、`tools/vlc/`、`tools/wiliwili/` | Rockchip MPP 和不同应用的硬解适配、测试 |
| `tools/smb/`、`tools/kscreen/`、`tools/drm-mem/` | SMB 登录、投屏和 Xwayland 修复 |
| `inputs/`、`ci/` | 固定构建输入、校验清单和隔离构建入口 |

## 输入与许可

`inputs/debian.sha256` 列出按顺序拼接的 Git LFS 分片。基础系统已去除设备主机密钥、联网配置和运行日志，机器标识置空、账户锁定。`inputs/board.tar.zst` 含 FIT、模块与内核元数据、交叉开发头文件、KIO 源包与依赖、Flatpak/SMB 软件包、音频及 wiliwili 组件，`inputs/board.sha256` 同时锁定引导和官方打包工具。更新输入时应重新进行身份清理、许可核对和离线验证，不要提交设备现场、原始转储、私钥或历史发行镜像。

本仓库不是对全部内容的统一开源授权。各组件保留原许可，见源码文件头、`inputs/va-src/LICENSE` 及目标系统 `/usr/share/doc/*/copyright`。引导、无线固件、Chrome、打包工具等包含第三方二进制；项目尚未完成全部第三方再分发授权及对应源码审查。
