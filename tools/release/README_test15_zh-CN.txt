中兴 W603E V2 · Debian 13 KDE Wayland
2026-12-29  |  TEST15_SC8886  |  RK3568  |  arm64  |  仅供单机验证，非原厂固件

重要：这是写入整机 eMMC 的 Rockchip 全量固件。会重建 GPT，覆盖原系统、引导及用户数据。
仅面向本项目的 W603E V2（W603E_MH，RK3568，MT7663S）。不同主板、面板或无线方案不保证兼容。
充电策略仅针对本项目 V2、0x6601 控制器和 NB0247-26A589 电池。其他硬件可能无法充电或显示电池。
此版未完成真机冷启动和充电验收。首次测试须有人看护，不要无人值守充电或批量部署。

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
3. 再次确认机型、备份和供电后点「升级」。不要在「下载镜像」里把本文件写到 boot 分区。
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

• Debian GNU/Linux 13.8，KDE Plasma 6.3.6、Wayland、SDDM、Mali-G52，内核 6.12.69-g470f9dccbdc4-dirty #15。
• 集成 VOP2 Gamma 修复、HDMI 音频、PDM 内置麦、耳机插拔与四段耳麦偏置/ADC 检测。
  音频 v3 使用 ALSA UCM 与 WirePlumber，耳麦取硬件时隙 0 作为单声道输入。未实现耳机线控按键。
  内置麦显示为 Internal Microphone (PDM)，仅该输入预放大约 15.6 dB。近距离大声时可调低录音音量。
  未接四段耳麦时只有一个板载录音输入；普通三段耳机不会新增麦克风。
• HDMI 旁的左侧刷机口在 Linux 下由 w603e-usb-host 服务设为主机。不要在主机模式下用刷机线对接电脑。
  刷机前先弹出并拔掉该口的外设。要恢复自动 OTG，执行 sudo systemctl disable --now w603e-usb-host。
• #15 使用原生充电驱动和 SBS 通知，USB0 角色不再控制充电。不要手动加载 #14 的两个临时模块。
  已集成双版本 USB 脚本、只读检测工具及单电池配置。充电器驱动未通过检查时保留 OTG。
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
Mali 用户态驱动、无线固件、Google Chrome、启动图等第三方内容。各组件遵循各自许可，相关包的版权
信息可在系统 /usr/share/doc/ 下查看。公开发布前请核对授权及对应源码提供要求；本包未做授权审查。
