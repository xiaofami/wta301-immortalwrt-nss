# 官改研究配套文件

完整说明见 [`../docs/04-official-mod.md`](../docs/04-official-mod.md) 与 [`../docs/03-boot-chain.md`](../docs/03-boot-chain.md)。

## 目录

```
official-mod/
├── README.md
├── scripts/
│   ├── build_slot.py          # 1.0.12mod → r1 高槽镜像（仅改 +0xa0，头取自 r1 mtd13）
│   ├── build_slot_1018.py     # 1.0.18 原样 kernel+rootfs → r1 高槽镜像
│   └── build_low_slot.py      # 1.0.12mod / 1.0.18 → master/r2 低槽镜像
└── tools/
    ├── mtd                    # OpenWrt/LEDE 17.01.7 armel mtd（动态链接 musl 1.1.16）
    ├── bootflag_01.bin        # boot_flag = 1（低槽优先），128 KiB
    ├── bootflag_02.bin        # boot_flag = 2（高槽优先），128 KiB
    └── SHA256SUMS.txt
```

## 脚本说明

- 三个构建脚本来自研究环境，输入文件（设备备份 mtd5/mtd6/mtd9/mtd10/mtd11/mtd13 等、mksquashfs 产出的
  `rootfs_mod.squashfs`、1.0.18 拆分件）**未随本仓库分发**（含逐台唯一数据，或见 OpenList/私有研究环境）。
  脚本保留了生成槽镜像的精确算法，供复现与审计；路径为原研究环境绝对路径，移植时需修改。
- 核心算法与不变量：

```
单槽镜像 = tphdr(0x20000) + 0xFF 填充到 0x80000 + kernel(0x400000) + 0xFF 填充到 0x7C0000 + rootfs(0xC00000)
镜像长度 = 0x13C0000（20,709,376 B）
tphdr 来自目标设备非活跃槽自己的 /dev/mtd13 前 0x20000；只允许修改 +0xa0..+0xaf：
    +0xa0 = md5( kernel_region || rootfs_region )
    +0x90 = 模板原值（目标槽 u-boot 的 md5；三台非活跃槽均为 6a7785105b00d32ebf174f095ea51f32）
低槽几何：0x48=0x700000 0x4c=0x40000 0x50=0x800000 0x54=0x20000 0x58=0x880000 0x5c=0x400000 0x60=0xFC0000 0x64=0xC00000
高槽几何：0x48=0x4700000 0x4c=0x40000 0x50=0x4800000 0x54=0x20000 0x58=0x4880000 0x5c=0x400000 0x60=0x4FC0000 0x64=0xC00000
```

- 校验工具：`../tools/verify_slot_image.py --image SLOT.bin --template MTD13_HEADER.bin --slot low|high`
  按一级 u-boot 的逻辑校验几何、`+0x90`、`+0xa0`、FIT/SquashFS 头与长度。

## 工具说明

- `tools/mtd`：24,589 B，来自 OpenWrt/LEDE 17.01.7 `arm_arm926ej-s` 包（sha256 `e8b77f421950edc612ad69e4addae15154e2b8e61494f6e8f962634c453660e9`）。
  依赖原厂 rootfs 的 `libc.so`、`libgcc_s.so.1`、`usr/lib/libubox.so`；`libubox.so` 提供 `md5_begin/md5_hash/md5_end/md5sum`，
  未解析的 TRX 辅助符号是弱引用，不影响 erase/write/read。**未在真机上运行过该二进制**，只做离线依赖/符号检查。
- 命令形式：`mtd -f -e /dev/mtdN write IMAGE /dev/mtdN`。只用它写 **非活跃槽** `/dev/mtd13`，回读 md5 一致后再写
  `/dev/mtd14`（`bootflag_01/02.bin`）。**禁止 `dd of=/dev/mtd*`**。

## 未包含的成品

- 4 个官方改单镜像（`op_single_{high,low}_{1.0.12mod,1.0.18}_*.bin`）没有放入公开仓库：它们包含测试用
  root 口令哈希/自定义 rootfs，只保留在研究环境与私有存储（OpenList `/139/WTA301-build/stock-mod/no-ttl/`），
  哈希记录见 `docs/07-evidence-index.md`。
- 1.0.12mod 的 rootfs 重打包件 `rootfs_mod.squashfs` 同理未放入；可由文档 §4 的改动清单 + 1.0.12 基线重建。
