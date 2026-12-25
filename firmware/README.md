# 原厂固件目录

本目录保存用户提供的 5 个官方 WTA301 升级包（2026-12-25 整理），以及三台 `WTA301scv1` 共有的
1.0.12 原厂 kernel/rootfs 基线。

## 文件

| 路径 | 说明 |
|---|---|
| `WTA301_telecom_v1.1_1.0.18.bin` | 1.0.18（Build 230608）易展工厂容器 17,302,016 B；OEM `WTA301v1` / prodId `0x30101141` |
| `wta301e3tyv1_1.0.10.bin` | 1.0.10（Build 240415）17,302,016 B；OEM `WTA301v1` / prodId `0x30101041` |
| `wta301e3tymesh3v1_2.0.2.bin` | 2.0.2（Build 241204）17,302,016 B；OEM `WTA301v1` / prodId `0x30101041` |
| `wta301shv1_2.1.2_xiaoyi.bin` | 2.1.2 小翼管家（Build 241204）17,302,016 B；OEM `WTA301v1` / prodId `0x30101071` |
| `source-archives/WTA301_v1.1_1.0.18.7z` | 1.0.18 原始压缩包（内含同 md5 的 bin 与 `.mht` 升级说明） |
| `source-archives/wta301_v1.1_xiaoyi_2.1.2.rar` | 2.1.2 小翼管家原始压缩包（内含同 md5 的 bin） |
| `scv1-1.0.12-baseline/kernel-1.0.12.fit` | 三台 scv1 原厂 1.0.12 的 kernel FIT（mtd5，4 MiB，三台逐字节相同） |
| `scv1-1.0.12-baseline/rootfs-1.0.12.squashfs` | 三台 scv1 原厂 1.0.12 的 rootfs（mtd6，12 MiB，三台逐字节相同） |
| `MD5SUMS.txt` / `SHA256SUMS.txt` | 本目录所有数据文件的校验值（路径相对仓库根目录；在仓库根目录执行 `sha256sum -c firmware/SHA256SUMS.txt`） |
| `../tools/firmware_inspect.py` | 官方容器拆包/查看工具（u-boot、FIT、DTB md5、rootfs 信息） |

详细逐包分析见 [`../docs/02-firmware-branches.md`](../docs/02-firmware-branches.md)。

## 注意

- 官方 `.bin` 是 `55 AA 4C 5E` 工厂容器，**不是可直接写入 Flash 的槽镜像**，官方 Web 升级器还要求
  TP RSA-1024 签名与 productId/PN/HwID 匹配；不能把整个 `.bin` dd 到 mtd。
- 4 个 `.bin` 没有一个是三台设备实际使用的 `WTA301scv1`（prodId `0x30101151`）。只有 1.0.18 的 3 个 DTB 与
  scv1 的 1.0.12 逐字节相同；其余 3 个是另一套板级 DTB，不能作为 scv1 通用固件直接刷。
- `scv1-1.0.12-baseline/` 来自三台设备的原厂备份（mtd5/mtd6）；三台逐字节一致，因此不含逐台唯一数据。
  逐台唯一的 `mtd1 factory_info`、`mtd2 art`、`mtd3 config`、`mtd7 rootfs_data` 等不在本仓库中。
- `kernel-1.0.12.fit` 是 4 MiB 的 mtd5 整区（FIT `totalsize=0x27a034`，其余 0xFF）；
  `rootfs-1.0.12.squashfs` 是 12 MiB 的 mtd6 整区（SquashFS `bytes_used=0xaadfda`，其余 0xFF）。
