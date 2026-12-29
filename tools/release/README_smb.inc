
06  NAS 访问（SMB 客户端）

• Dolphin 按 Ctrl+L，输入 smb://服务器地址/共享名/。通过 KDE 的 kio-extras 访问，不需要 root。
• 系统挂载另有 cifs-utils、keyutils 与按需加载的 cifs.ko；支持 SMB 2.1 和 SMB 3.x，未启用内核旧协议或服务端。
  沿用 #15 boot，/proc/config.gz 仍记录原内核构建选项。新增模块是否可用以 modprobe -n -v fs-cifs、
  sudo modprobe cifs 和实际挂载结果为准。不要将密码放在命令行、URL 或镜像内。
• 仅做过离线检查，不表示已接入你的 NAS。若网络列表未发现设备，先用 IP 和共享名直接访问。
