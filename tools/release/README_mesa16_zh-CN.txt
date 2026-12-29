中兴 W603E V2 · Debian 13 KDE Wayland
2026-12-29  |  TEST16_MESA_SMB_R5  |  RK3568  |  arm64  |  仅供单机验证，非原厂固件

重要：这是写入整机 eMMC 的 Rockchip 全量固件。会重建 GPT，覆盖原系统、引导及用户数据。
仅面向本项目的 W603E V2（W603E_MH，RK3568，MT7663S）。不同主板、面板或无线方案不保证兼容。
充电策略仅针对本项目 V2、0x6601 控制器和 NB0247-26A589 电池。其他硬件可能无法充电或显示电池。
R5 全量镜像尚未刷机验收，冷启动、显示和充电仍需实测。首次测试须有人看护，不要无人值守充电或批量部署。

【变砖警告】已开启安全启动（Secure Boot）的设备严禁刷写本固件，否则会变砖！

W603E 有多个硬件版本，部分设备的 CPU（SoC）可能已烧录安全启动熔丝。不能仅凭型号判断是否可刷。
进入 Loader 或擦除 eMMC 之前，必须在原厂 Android 下通过 ADB root shell 核验本机的启动参数。

1. 在原厂 Android 中开启 USB 调试，连接电脑并授权。在电脑终端依次执行：
   adb root
   adb wait-for-device
   adb shell
2. 进入 Android shell 后先执行 id，确认输出包含 uid=0，再执行：
   cat /proc/cmdline
   if [ -r /proc/bootconfig ]; then cat /proc/bootconfig; fi
3. 检查全部输出。只要看到 fuse.programmed=1 或 androidboot.secureboot=1 中的任意一项，立即停止，不要刷写。
   bootconfig 中的值可能带引号，例如 androidboot.secureboot = "1" 同样表示已开启，禁止刷写。
   无法取得 root 权限、字段缺失、结果不一致或无法确认安全启动已关闭时，也不要刷写。
   未找到字段不等于安全启动已关闭。

01  刷机前

• 将原系统、个人文件及设备专属数据备份到其他介质，准备好可用的恢复固件和进入 Loader 的方法。
• 连接稳定电源。准备 Windows 电脑、可靠的 USB 数据线、Rockchip USB 驱动和 RKDevTool。
  本包不含 Windows 驱动或刷机工具。不要在未识别目标板时强行写入。
• 用 7-Zip 完整解压到短英文路径，例如 J:\W603E\。镜像大于 4 GiB，请使用 NTFS 或 exFAT，
  建议在电脑上预留 10 GiB。不要直接刷 .7z，也不要把 update.img 当成可用 dd 写入的磁盘镜像。
• 在 update.img 所在目录打开 PowerShell，执行：
    Get-FileHash .\update.img -Algorithm SHA256
  将结果与 SHA256SUMS.txt 中 update.img 一行逐位比对。Linux 下可执行 sha256sum -c SHA256SUMS.txt。
  校验不一致请停止。校验值用于核对文件完整性，不是数字签名。

02  写入全量固件

1. 保存工作，断开无关的 Rockchip 设备。按该机已有方式进入 Loader，或使用已确认的 MaskROM 恢复方式。
   若已运行本项目旧版 KDE，可从桌面「重启到 Loader」入口进入。先等系统退出、进入 Loader 后，再用刷机接口连接 Windows 电脑。
2. 确认 RKDevTool 只识别到目标板。在「升级固件」页点「固件」，选择本目录的 update.img。
3. 再次确认安全启动已关闭，并核对机型、备份和供电后点「升级」。不要在「下载镜像」里把本文件写到 boot 分区。
   写入、校验期间不要断电、拔线或合盖。等待工具报告成功；失败时保留日志，先排查再恢复。
4. 本包包括 MiniLoader、分区参数、U-Boot、misc、resource、boot 和 ext4 rootfs。
   不必另刷设备树、安装音频补丁或旧系统用的 USB 兼容包。此包不更新键盘 EC 固件，也不是原厂 Android 恢复包。

03  第一次开机

• 打开内屏，建议先不接 HDMI。系统在本机 tty1 显示英文 First start 提示。账户为 w603e，
  没有预设通用密码。看到 New password: 输入新密码，Retype new password: 再输一遍。
  按美式键盘布局输入，屏幕不显示字符或星号是正常现象。两次不一致会重试。
• 设密后等待 SDDM 登录界面，用 w603e 和刚设置的密码进入 Plasma（Wayland）。后续开机无需再次设密。
  若误切到其他控制台，可按 Ctrl+Alt+F1 返回。若内置键盘未响应，可接 USB 键盘再试。
• root 密码登录已锁定；用 sudo 管理系统，需要输入 w603e 的密码。默认不启动 SSH，不接受远程密码登录。
  machine-id 由系统在设备上初始化，不分发固定 SSH 主机密钥。需要远程维护时先配置个人公钥再启用服务。
• rootfs 从 LBA 0x52000 开始，首启服务会尝试扩展文件系统到剩余分区。可用 df -h / 和 lsblk 核实。
  若空间没有扩展，先查看 systemctl status w603e-growfs 和 journalctl -b -u w603e-growfs。

04  版本与验收

• Debian GNU/Linux 13.8，KDE Plasma 6.3.6、Wayland、SDDM、Mali-G52，内核 6.12.69-g470f9dccbdc4-dirty #16。
• R4 更新 MT7663S 的 Wi-Fi 与蓝牙模块，沿用 #16 内核和设备树。Wi-Fi 增加 64 KiB 接收备用区，
  蓝牙修正超时循环和寄存器错误处理。不改变 SDIO 频率，不会自动给组合芯片断电。尚未验证长期稳定性。
  刷机后可用 cat /sys/module/mt7663s/parameters/rx_bounce_* 确认新模块，零计数也正常。
  建议同时测试 Wi-Fi 下载和蓝牙扫描，若再掉线，重启前保存 sudo journalctl -k -b -o short-monotonic > ~/wifi.log 。
• GPU 使用内核内建 Panfrost 和 Debian trixie-backports 的 Mesa 26.1.6，移除了私有 libmali 和 kbase。
  请整包刷写，不要与 #14、#15 的内核、设备树、模块或根文件系统混搭，即使 uname -r 相同也不行。
  在 KDE 的 Konsole 中用普通用户运行 w603e-gpu-check，查看实际驱动、KWin、Wayland EGL、XWayland GLX 和 VA-API。
  预期渲染器包含 Mali-G52 / Panfrost。若桌面报告 llvmpipe、softpipe，说明回落到了软件渲染。
  如进不了桌面，按 Ctrl+Alt+F3 登录，检查 sudo journalctl -b -k | grep -Ei 'panfrost|gpu|opp|drm'
  及 journalctl --user -b -u plasma-kwin_wayland.service。不要把只出现渲染节点当成已启用硬加速。
• KDE 内屏默认缩放 125%（1920×1200，逻辑尺寸 1536×960）。可在显示设置中自行调整，重新登录时保留。
  扩展模式下 HDMI 从内屏逻辑右边缘开始。X11 程序若仍报告 CREATE_DUMB 失败，可用 w603e-x11-run 程序名 启动。
• 重新检查 100% 和分数缩放下桌面框选、托盘浮窗、双屏切换和挂起恢复。可用 sudo w603e-gamma-check 查看显示端状态。
  Chrome 从 KDE 菜单或 chrome-hw 启动，使用独立的 Rockchip VA-API 驱动，保留 Wayland/ANGLE 和自动渲染节点选择。
  HEVC Main/Main10 由驱动补齐参数集；已测试 1080p 和 1440p Main10 短片。引用 SPS 内参考图像集的码流尚不支持。
  用实际视频验证 Chrome 解码、VLC 播放与 Moonlight 串流。未验证 4K、Vulkan、功耗或性能提升。
• 沿用 R2 的修复，解决 Xwayland 在 Rockchip 显示渲染节点上未释放 PRIME 导入句柄的问题。修复仅对 Xwayland 生效，
  不放宽内核权限，不影响 KWin 原有补丁。它不解决所有应用的高内存占用或所有网络掉线问题。
• VLC 从 KDE 菜单、关联文件或 vlc-hw 启动；直接执行 /usr/bin/vlc 会绕过本机专用配置。
  专用 VA-API 驱动配合 Xwayland/EGL 输出，修复 HEVC Main10 步幅和像素转换，与 Chrome 专用驱动及 Moonlight 全局驱动互不替换。
  系统、Chrome、VLC 和 wiliwili 适配包共用 H.264 自定义量化矩阵修复，避免部分蓝光视频出现大块模糊色斑。
  同版组件在目标机独立 Xwayland 下通过 H.264、HEVC Main、Main10 的 1080p24 短片测试。不是 4K 或长期稳定性保证。
• 保留 1536 MiB zstd zram（优先级 100），文件系统扩展后可用空间不少于 5 GiB 时，w603e-swapfile.service
  首次创建 2560 MiB 的 /swapfile（优先级 10），后续启动复用。不会覆盖异常同名文件。使用 swapon --show 和
  systemctl status w603e-swapfile 核实。交换总容量约 4 GiB，不等于增加物理内存；频繁使用磁盘交换会增加 eMMC 写入。
• 已安装 Flatpak、Discover 后端和 KDE 权限管理。系统级 Flathub 指向中国科学技术大学镜像，保留上游签名检查。
  联网后首次打开 Discover 需要刷新元数据。可运行 flatpak remotes --system --show-details 核实。
  不包括个人应用或应用数据；沙箱播放器不自动继承本机 VLC 的硬解配置。
• 桌面双击「wiliwili 硬解助手」（也可从应用菜单打开）。请先退出正在运行的 wiliwili。
  未安装时，点「安装并启用」会联网从系统 Flathub 源安装应用和所需运行时，可能需要管理员授权。
  已安装时直接检查沙箱里的 FFmpeg、HEVC 过滤器和设备权限，通过后配置当前用户的私有驱动和播放器硬解开关。
  看到「硬件解码已启用」再打开 wiliwili。若提示手动开启，请在播放设置中打开硬件解码。更新应用或运行时后请复查。
  不会覆盖系统库或更改其他应用。预检失败不会改动现有覆盖；已装旧适配者的还原方法见
  /usr/local/lib/w603e-wiliwili/README_R2_zh-CN.txt 。本镜像不预装应用本体、运行时、登录信息或个人配置。
• 内置功能键：F1 留空，F2–F4 静音/音量减/加，F5 刷新当前应用，F6 和 F11 打开系统设置，
  F7/F8 亮度减/加，F9 查看电池电量，F10 调出 KDE 多屏选择器（同 Meta+P，需连接外屏）。
• F10 / Meta+P 的「统一输出」：无共同分辨率时可使用外屏提供的 16:10、约 60Hz 模式，临时调整双屏缩放。
  例如内屏 1920×1200 120%、外屏 1680×1050 105%，共享 1600×1000 桌面。用同一选择器退出复制恢复原缩放。
  无适配模式则保留原布局。若外屏把 16:10 横向拉宽，请在显示器菜单选择保持宽高比。
• 集成 VOP2 Gamma 修复、HDMI 音频、PDM 内置麦、耳机插拔与四段耳麦偏置/ADC 检测。
  音频 v3 使用 ALSA UCM 与 WirePlumber，耳麦取硬件时隙 0 作为单声道输入。未实现耳机线控按键。
  内置麦显示为 Internal Microphone (PDM)，仅该输入预放大约 15.6 dB。近距离大声时可调低录音音量。
  未接四段耳麦时只有一个板载录音输入；普通三段耳机不会新增麦克风。
• HDMI 旁的左侧刷机口在 Linux 下由 w603e-usb-host 服务设为主机。不要在主机模式下用刷机线对接电脑。
  刷机前先弹出并拔掉该口的外设。要恢复自动 OTG，执行 sudo systemctl disable --now w603e-usb-host。
• #16 使用原生充电驱动和 SBS 通知，USB0 角色不再控制充电。不要手动加载 #14 的两个临时模块。
  已集成带内核版本检查的 USB 脚本、只读检测工具及单电池配置。充电器驱动未通过检查时保留 OTG。
  测试限制：常温 10–40 °C，输入上限 1 A，充电设定不超过 1472 mA / 8640 mV，并服从电池的更低请求。
  挂起或关机前主动停充，唤醒重新评估；不支持深度亏电恢复。使用本机已核实的适配器和电池。
  在终端运行 sudo /usr/local/sbin/w603e-charge-monitor -n 120，间隔几秒拔插至少三轮。
  未满且请求有效时，以 sbs=Charging 和 actual_uA 持续为正为准，不以 KDE 图标或 set_uA 代替。
  读数 ? 表示不可用。异常温升、保护告警或电流异常应拔电并停止测试，记录日志，不要绕过保护。
  Linux 运行时按 SBS 状态显示：正在充电亮红灯、充满亮绿灯、放电两灯灭。深睡时指示灯保持睡前状态。
• 默认使用 deep 挂起到内存，不支持休眠到磁盘。无外屏时合盖策略为挂起，接 HDMI 时默认不自动挂起。
  默认闲置 5 分钟锁屏、挂起唤醒需密码。合盖与开盖唤醒仍需实机验证，装包携带前请关机。
• 构建检查：FIT 四段哈希及内外 DTB、ext4 文件系统与文件内容、权限、systemd 单元、ARM64 PAM
  设密流程、RKFW/RKAF 回解与分区比对。详细版本、分区源摘要见 BUILDINFO.txt；已安装包见 packages.tsv。
• 上述检查不替代实机测试。刷后请核实首次设密、再次冷启动、内外屏切换、网络、HDMI 出声、耳机
  插拔、内置麦和耳麦自动切换。旧系统临时配置下的实测不代表此版本已通过整机验收。
• 回退需使用你自己备份的整机恢复方案；单独刷旧 boot 不能还原已覆盖的分区表和个人文件。

05  分发说明

本包未附完整对应源码或第三方再分发授权。系统含 Debian 软件、Linux 内核及板级改动、Rockchip 引导、
Mesa 图形库、无线固件、Google Chrome、启动图等第三方内容。各组件遵循各自许可，相关包的版权
信息可在系统 /usr/share/doc/ 下查看。公开发布前请核对授权及对应源码提供要求；本包未做授权审查。

06  NAS 访问（SMB 客户端）

• 在 Dolphin 按 Ctrl+L，输入 smb://服务器地址/共享名/，按提示认证。共享未自动发现时可直接用 IP。
• 默认要求账号认证。仅在确认服务器支持匿名共享时，使用 smb://anonymous@服务器地址/共享名/ 。
  也可从应用菜单启动「连接 SMB 共享」，经 GVfs 挂载后在 Dolphin 中打开。
• 已装 kio-extras、smbclient、cifs-utils、keyutils。内核 CONFIG_CIFS=m，按需加载 CIFS/SMB3 及依赖；
  未开启内核 SMB1 等旧协议或 SMB 服务端。可用 modprobe -n -v fs-cifs 检查依赖，用 smbclient -L 服务器地址 -U 用户名
  测试连接，不要把密码写进命令或 URL。离线检查不代替真实 NAS 的认证和读写测试。
