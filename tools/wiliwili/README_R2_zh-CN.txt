W603E V2 · wiliwili Flatpak 硬解适配包（ARM64 / LIBAVCODEC_62 自动检测）

这是独立适配包，不是刷机镜像。适用 RK3568 上的 cn.xfangfang.wiliwili。
不替换系统或 Flatpak 自带的 FFmpeg，不修改 VLC、其他应用或全局权限。

使用
  1. 在 KDE 的 Discover 安装 wiliwili。把整个压缩包解压到普通目录，保留所有文件。
  2. 在包含 apply.sh 的目录用当前桌面用户打开 Konsole。不要使用 sudo。
  3. 只检查兼容性（可选，不安装私有库，不写 override）：
       bash ./apply.sh --check
  4. 退出 wiliwili 后执行安装（自动重复预检，不用手工复制库）：
       bash ./apply.sh
  5. 重新启动 wiliwili，在应用内开启硬件解码。已使用旧 R2 包的用户可直接复查。

检查范围
  不按 wiliwili 或 Freedesktop Runtime 版本号放行。在应用沙箱里用动态加载器
  解析实际入口的依赖，临时取消 LD_PRELOAD，检查唯一的 libavcodec，避免误查
  宿主机、另一份 mpv 或适配库本身。不会启动图形界面或播放视频。
  以下 6 个函数必须由同一库以 LIBAVCODEC_62 版本提供：
    avcodec_open2、av_bsf_get_by_name、av_bsf_alloc、av_bsf_init、av_bsf_free、
    avcodec_parameters_from_context。另须能查到 hevc_mp4toannexb 过滤器。
  同名但符号版本不匹配不能混用；若仅提供 LIBAVCODEC_63 等新 ABI，需按新头文件
  重新适配 HEVC 库，不能靠改文件名或软链接解决。入口改成脚本、静态链接或解析到
  多套 FFmpeg 时无法可靠判定，也会停止。还会检查板型、设备访问和包内文件。

升级和恢复
  每次运行本脚本都会检测，不会在后台拦截 Flatpak 更新。更新应用或运行时后、
  重新播放前请再次执行 --check。检查失败会保留原状，不会自动停用旧覆盖层；
  如果旧适配已不兼容，可按下方说明还原。检测通过不代表每种视频都能硬解。
  安装只在 ~/.var/app/cn.xfangfang.wiliwili/data/w603e-vaapi/ 放三份私有库和校验表。
  已有库一致则复用。仅对已知旧版且校验完整的覆盖层升级 H.264 量化矩阵驱动，其他差异则停止。保留其他加载器定制。写入覆盖层后再检查沙箱，
  验证失败恢复本次执行前的应用 override；首次成功安装前的配置另行保留。
  还原前退出应用。默认路径下查看 ~/.local/state/w603e-wiliwili/：
  · 有 before-vaapi：将它复制回 ~/.local/share/flatpak/overrides/cn.xfangfang.wiliwili 。
  · 只有 no-override 标记：执行 flatpak override --user --reset cn.xfangfang.wiliwili 。
  如果之后另改过此应用权限，先比对文件以保留后来的定制，不要直接复位。
  不需要删除应用数据。系统库、应用本体及用户登录信息均不在本包中。

验证基线
  W603E #16 Mesa，wiliwili 1.6.0 / Freedesktop 26.08 / FFmpeg 8.1.4 实机预检通过。
  三份私有库与旧 R2 适配包相同，先前已验证 H.264 实播及 1080p 8-bit HEVC 短片。
  其他运行时版本、Main10、4K 和长时间播放没有逐项实测。
