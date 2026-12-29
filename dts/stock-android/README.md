# 原厂 Android 设备树（W603E V2）

## 来源

从设备刷机前的原厂 Android `boot_a.img` 中提取（该镜像是设备原始 eMMC 回读恢复得到的 ADB 备份）：

- 源文件：`/mnt/j/temp/ExportImage_parts/recovered/boot_a.img`
- 源文件 SHA-256：`4826562cea96c0f6e92d8ba5c7378dd2a7e6ad005d8df7f510e3d33819ac8c94`
- 格式：Android boot image，末尾附加 Rockchip 多板型 DTB 表（两段，共 29 个 FDT blob，去重后 14 个不同 DTB）

## 本目录内容

| 文件 | 说明 |
|---|---|
| `w603e-v2-stock-android.dts` | **W603E V2（board-version = 2）原厂 Android 设备树反编译后的可读 DTS** |
| `dtbs/stock-dtb-*.dtb` | 全部 14 个去重后的原厂 DTB |
| `MANIFEST.txt` | 源镜像信息、每个 DTB 的 sha256/大小/board-version、在 `boot_a.img` 中的偏移、29 个 FDT 出现顺序表 |

## 板型对照（14 个唯一 DTB）

| 文件 | 大小 | board-version |
|---|---|---|
| `stock-dtb-00-boardv0.dtb` | 138018 | 0 |
| `stock-dtb-05-boardv1.dtb` | 138042 | 1 |
| **`stock-dtb-10-boardv2.dtb`** | **138833** | **2（当前 W603E V2）** |
| `stock-dtb-12-boardv3.dtb` | 138833 | 3 |
| `stock-dtb-13-boardv4.dtb` | 138126 | 4 |
| `stock-dtb-11-boardv5.dtb` | 138833 | 5 |
| `stock-dtb-07-boardv6.dtb` | 139517 | 6 |
| `stock-dtb-08-boardv6-v10.dtb` | 139537 | 6, 10 |
| `stock-dtb-06-boardv7.dtb` | 138042 | 7 |
| `stock-dtb-09-boardv8.dtb` | 138130 | 8 |
| `stock-dtb-01..04-boardnov.dtb` | 134576~134930 | 无（其它板型） |

W603E V2 对应原厂 DTB：

- 在 `boot_a.img` 中的偏移：第一次出现 `0x70c7800`（第 11 个 FDT），第二次出现 `0x7ecae7e`（第 27 个 FDT）
- 原始大小：138833 字节
- SHA-256：`744aca3153272cf193f83289c0274fca133c1d4b2037f6e0d890c1dd837aecb6`
- 与之前 `w603e_dtbs/dtb27.dtb`（以及 `dtb11.dtb`）是同一份内容

注意：原厂 DTB 根节点仍然是 Rockchip 基础板型
`compatible = "rockchip,rk3568-evb1-ddr4-v10", "rockchip,rk3568"`，
ZTE 的板级改动在子节点中（如 `bq25700@6b` / `sc2021@21` 的 `board-version`、`zte,smart_battery`、`zte-usblimited`、`zte-gpio-ctl` 等）。

## 复现

```bash
python3 /mnt/j/项目/W603E-Linux/scripts/extract_stock_android_dtb.py \
  /mnt/j/temp/ExportImage_parts/recovered/boot_a.img \
  /mnt/j/项目/W603E-Linux/dts/stock-android
```

反编译 DTS：

```bash
dtc -I dtb -O dts -o w603e-v2-stock-android.dts dtbs/stock-dtb-10-boardv2.dtb
```
