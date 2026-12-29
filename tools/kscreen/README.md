# W603E — KScreen 6.3.6 复制模式

基于 Debian 的 `kscreen_6.3.6.orig.tar.xz`。`build.sh` 校验上游归档及 `trixie-arm64.lock` 中的 ARM64 开发包，应用 `kscreen-6.3.6.patch`，加入 `w603emirror.h`，只重新编译 OSD 和托盘入口。在 WSL Debian 13 上需要 `g++-aarch64-linux-gnu`、`qemu-user-static`、`patch`、`curl`、`dpkg`、`xz-utils`，以及装有同版运行库的 ARM64 rootfs。对应源码、版权和许可见归档的 common、osd、plasmoid 及 LICENSES 目录。归档/开发包在 J 盘缓存，临时解压在 tmpfs，用完清理。不需要在目标机上装编译器。

```bash
# 工程根目录执行；仅构建这两个用户态组件，绝不生成刷机镜像。
R=/root/work/w603e-mesa16/rootfs
D=/mnt/j/w603e-mesa16c/checks/kscreen-src
bash tools/kscreen/build.sh "$R" "$D"
O=tools/kde-rootfs-overlay/usr/local
cmp "$D/obj/w603e-kscreen-osd" "$O/libexec/w603e-kscreen-osd"
cmp "$D/obj/org.kde.kscreen.so" "$O/lib/w603e/qt6/plugins/plasma/applets/org.kde.kscreen.so"
python3 tools/release/test-display.py
bash tools/release/display-rootfs.sh check "$R"
```

变更源码后人工核验再将两个新文件分别复制至上述 overlay 路径，并运行 `display-rootfs.sh install` 更新离线树。发行时仍保留系统原有 KScreen 文件。systemd 用户级 drop-in 只替换选择器的 ExecStart、为 plasmashell 添加插件搜索路径；原插件不删除。Plasma/KScreen 升级时先复查上游是否已支持跨分辨率的原生复制。

- 原版 `OsdAction::applyAction(Clone)` 找不到相同物理分辨率会直接返回。仅对 Wayland、未旋转的 eDP-1 (1920×1200) + HDMI-A-1 无共同模式组合启用回退。外屏需有 1280 至 1920 像素宽、16:10、约 60 Hz 模式，优先选较大者。不写 EDID，不强制显示器接受未知时序，不重启 KWin。
- 同原点还不够：两屏都要得到同一整数逻辑宽高。保存原缩放及 HDMI 分辨率和刷新率到用户 `XDG_STATE_HOME/w603e/kscreen-mirror.ini`（默认 `~/.local/state/w603e/`）；重复选择不会覆盖原值。退出仅在外屏身份、临时模式、缩放及位置符合时恢复。下一次启动 plasmashell 后托盘才会加载新版插件。
- 板上回归用 F10/Meta+P 或 `/usr/local/libexec/w603e-kscreen-osd --layout mirror`，用同一选择器的向右扩展或 `--layout right` 退出。用 `kscreen-doctor -j` 比较两次切换前后。测试前应保存现有布局，并为无人值守试验准备自动回退。不要直接改正在运行的 KWin 配置文件。
