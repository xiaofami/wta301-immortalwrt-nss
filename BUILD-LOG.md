# 构建迭代日志（2026-12-24）

> 目标：ImmortalWrt `v25.12.2`（Linux 6.12）+ IPQ5018 NSS 回移 + TP-Link WTA301。
> 本文件是**活文档**：每轮 CI 结果、修了什么、学到什么，回家接着干从这里开始。

## 当前状态速览

| 项 | 状态 |
|---|---|
| 工程骨架 / 板级文件 / BDF（r1 ART 生成） | ✅ 就绪 |
| 6.12 基座（0920-0926 uniphy/dwmac/realktek DSA） | ✅ 全部成功应用 |
| feeds（LuCI/packages + nss feed 全套注册） | ✅ 已修复（`feeds update -a`） |
| NSS 内核补丁回移 | 🟡 `0956` `0957` `0958` `0958a×2` `0958b` 已过；**`0958c` 拆分修正版待 CI 验证**（本地模拟 7/7 hunk OK）；`0958d/e` `0959a/b` `096x` 待验证 |
| toolchain 缓存 | ✅ 已命中（第二轮起每轮省 ~45min） |
| 可刷固件 | ⏳ 未产出 |

## 云编译使用

```bash
# 触发：push 到 main 自动跑，或 Actions 页面手动 Run workflow
gh run list --limit 3                       # 看最近构建
gh run watch <run-id> --exit-status         # 跟踪（本机网络抖动时多试几次）
gh run view <run-id> --log > run.log        # 拉完整日志（run 结束后才可用）
gh run download <run-id> -n wta301-immortalwrt-nss   # 拉固件产物（成功才有）
```

定位内核补丁失败：`grep -nE 'FAILED at|Patch failed' run.log`；
定位软件包编译失败：`grep -nE 'ERROR: package|collect2: error' run.log`。

## 迭代记录

### R1（run 51497890900，56m，❌）
- 首轮只放了 kuncy7 的 6.18 原版补丁。
- 卡点：`0951-net-pcs-Enable-for-QCA-UNIPHY-PCS-driver.patch` 在 `drivers/net/pcs/Makefile` hunk 失败。
- 教训：**Linux 6.12 没有 `pcs-qca-uniphy.c`**，该驱动必须从别处补。

### R2（run 51513951273，51m，❌）
- 修复：引入 HeRockOne 的 6.12 基座（`0920-0926` 七补丁 + `files/` 里的
  `pcs-qca-uniphy.c`、`dwmac-ipq5018.c`、realtek DSA 拆分版、qca-uniphy dt-bindings），
  全部按 6.12 重命名编号 `0920-0926`。
- 卡点：`0958a-refuse-ring` hunk 失败（6.18 的 `stmmac_reinit_queues` 有 `xmit_qdisc`，6.12 没有）。
- 教训：kuncy7 树里 `0956`/`0957`/`0958` 能直接打上（0926 铺垫起效）；`0958a` 起要 rebase。
- 又发现：**`feeds update -i` 只建索引不下载**，导致 LuCI 和 NSS feed 全没装
  （warning 里满屏 `kmod-qca-nss-drv does not exist` 的根因）。

### R3（run 51522092166，47m，❌）
- 修复：`feeds update -a`（NSS 全套包注册成功 ✓）；`0958a-refuse` 按 6.12 上下文重写 ✓。
- 卡点：`0958c` hunk #5 失败（`stmmac_xmit` 声明块上下文，6.18 独有 `u32 tx_coal, sdu_len;`）。
- 教训：toolchain 缓存上线（每轮省 ~45 分钟）。

### R4（run 51528747524，38m，❌）
- 尝试：`0958c` 修正版 + 顺序模拟报告。
- 卡点：**`0958c` 修正版没进仓库**——commit 在文件写盘之前打的（时序失误），CI 仍用 6.18 原版。
- 教训：push 前用 `git show --stat HEAD` 确认改动真的进了提交。

### R5（run 51535099478，47m，❌）
- 修复：`0958c` 修正版真正入库；模拟树改为「复制 NSS 补丁之后」构建。
- 卡点：`0958c` hunk #5 仍失败（FAILED at 4894）。
- 教训：模拟树的 KSRC 来自 `make target/linux/prepare`，而该步骤因 `0958c` 失败产生
  **半应用状态的树**——模拟结果失真。且 CI 树的 `stmmac_xmit` 声明块与纯 6.12 存在
  ImmortalWrt backport 差异，手工拼统一大 hunk 不可靠。

### R6（run 51543302719，🔄 进行中）
- 修复：
  1. `0958c` 的 xmit hunk **拆成两个最小上下文 hunk**（A：在 `stmmac_tx_queue *tx_q` 后
     插入 `owner` 声明；B：替换 `READ_ONCE(dp_owner)` 两行为 acquire 版），不再依赖声明块布局；
     本地干净序列模拟 7/7 hunk 全部成功。
  2. 模拟树构建移到补丁复制之后（R5 的教训）。
- 预期：过了 `0958c` 之后下一个候选失败点是 `0958d`（`stmmac_get_stats64`/`xsk_wakeup`）
  和 `0959a/b`（net/dsa tag_8021q）。

## 回家继续清单

1. `gh run list` 看最新一轮结果；若 ❌，拉日志 `grep -E 'FAILED at|Patch failed'` 找下一个补丁。
2. rebase 方法（已验证有效）：
   - `gh api repos/kuncy7/openwrt-nss-edma/contents/target/linux/qualcommax/patches-6.18/<补丁名>?ref=c3po-tag-8021q --jq .content | base64 -d` 拿原版；
   - 在干净 6.12 文件上按序列应用 `0924 → 0956 → 0957 → 0958 → 0958a×2 → 0958b` 后，
     对目标补丁 dry-run，用 python 精确改写失败 hunk（参考 `0958a-refuse` 与 `0958c` 拆分版）；
   - 把 6.12 适配版放进 `patches/kernel-6.12/`（同名文件优先于 kuncy7 原版，`backport-nss.sh` 已支持）。
3. 内核补丁全绿后，下一关大概率是：
   - `qca-nss-drv` / `qca-nss-ecm` / `qca-nss-clients` 的 6.18 兼容补丁队列在 6.12 上的编译错误
     （feed 里 `0000-treewide-build-only-for-Linux-6.18-and-7.3.patch` 需要重写成 6.12 版）；
   - `qca-dwmac-nss` 胶水模块对 6.12 stmmac 内部 API 的适配；
   - `.config` 符号核对（`make defconfig` 后逐个确认 `CONFIG_PACKAGE_kmod-qca-nss-drv` 等仍是 `=y`）。
4. 编译通过 ≠ 可用：真机刷写前重读 `README.md` 的「刷机前置与风险」，
   TTL 兜底、双槽备份、逐台 BDF 三件事一个都不能省。

## 网络与环境备忘（本机）

- 本机直连 github.com 仅 ~5-8 KB/s；`https://gh-proxy.com/https://github.com/...` 约 70-170 KB/s 可用。
- 大仓库建议走云端（Actions 内网秒拉）；本机只需 `gh run download` 拉最终固件（~15MB）。
- `gh`/api.github.com 偶发 `TLS handshake timeout`，重试即可，不是认证问题。
