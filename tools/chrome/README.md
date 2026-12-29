# W603E #16：Chrome HEVC 绿屏（2026-12-29）

## 现场与修复

Chrome 159 用隔离配置、Wayland 和原启动器，从回环 HTTP Range 服务播放无声 MP4。旧驱动下 H.264 正常，HEVC Main 和 Main10 均能走进度条，但每次画布缩采样 32×18 都是 576 个绿色像素，均值 (0,136,0)。MPP 报 `invalid pps id 0`，无法解析切片。旧驱动从 FFmpeg 预加载库读取参数集，Chrome 提交的是 VA 图像参数、可选量化矩阵和 VCL 切片，没有这条原始参数集通道。VLC 使用另一套私有库。

`build.sh` 校验本地 rockchip-vaapi 基线，先在临时副本应用系统共用的 H.264 IQ 修复，再应用 VLC 的表面同步、DMA-BUF 和 P010 修复以及 Chrome 差异补丁。Chrome 专用差异不写入全局驱动，不在 Chrome 加载 FFmpeg 钩子。`hevc.h` 从首片读取 PPS ID，用 VA 图像参数和量化矩阵重建 VPS/SPS/PPS；按上下文缓存，首次、IRAP 和参数变化时重发。MPP 输出的 10 位紧凑数据转换为 P010。KDE 的 Chrome 入口仍为 `/usr/local/bin/chrome-hw`，仅改 LIBVA_DRIVERS_PATH 指向 `/usr/local/lib/w603e-chrome`。没有调整沙箱或放宽 DRM 权限。

## 实测与边界

见项目 `logs/chrome-hevc-20261229.log`。正式启动器重新启动的独立配置，网页每片取三次 Canvas RGB，核对 MPP `copied=1`、格式和步幅，而非只看播放进度。1080p24 Main、Main10 不再全绿；同一段 Main10 的 10 位表面创建请求从 19672 降至 24 次（不是同时分配量）。2560×1440 Main10 23.976 fps 和多切片、量化矩阵、B 帧的 1080p Main 均有正常色彩，另有 H.264、VP9 通过。两轮共 504 次 EndPicture，没有记录到参数集解析失败、同步超时或复制失败；存在丢帧，未证明全帧率。Windows ffmpeg 对多切片合成片有过一次 PPS changed between slices 提示，该片仅用于冒烟，不作逐像素精度依据。

仅针对 Chrome 的普通无加密 4:2:0 Main/Main10、单层 VCL、每个 VA 数据缓冲区一个切片。支持切片自带短期参考图像集。若 SPS 声明短期参考图像集或预定义长期参考图像，VA 不提供完整原表，当前明确返回解码错误，不猜参考帧。未验证 4K、HDR 色调映射、长时间串流或用户 NAS 原片。若仅某个片源失败，完全退出原 Chrome 后以桌面用户设置 RK_VAAPI_LOG 到私有可写文件并运行 `chrome-hw`，查看 `Chrome HEVC:` 的 rps、lt、scale、iq、ps（0 表示拒绝）。避免长期开日志。

## 构建、检查与回退

WSL Debian 项目根目录，`out` 指向 J 盘已有的专用临时构建目录：

```sh
gcc -O1 -Wall -Wextra -Werror -fsanitize=address,undefined -I/root/work/va-dev/usr/include tools/chrome/test-hevc.c -o "$out/test-hevc"
"$out/test-hevc"
bash tools/chrome/build.sh "$out"
```

`rootfs.sh` 在 mesa16 离线暂存树安装并校验真机测试二进制的 SHA256、动态依赖和文件权限。`check-mesa.sh` 仍允许未修改的原始底包，构建、回解和发布检查要求新驱动。已在临时 overlay 上完成安装与检查；本次没有生成或替换任何刷机镜像。现场原启动器备份在设备 `/root/w603e-chrome-backup.7n97PnMZ/chrome-hw`。需要回退时退出所有 Chrome 进程，以 root 将备份用 `install -m 0755` 恢复到 `/usr/local/bin/chrome-hw`，再从 KDE 菜单启动。私有库此时不会被选中。
