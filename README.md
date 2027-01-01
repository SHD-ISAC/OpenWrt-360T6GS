# OpenWrt CI for Qihoo 360 T6GS (128MB NAND)

基于 **OpenWrt 官方主线（`openwrt/openwrt`）** 的 **Qihoo 360 T6GS**（MT7621AT + 256MB DDR3 + 128MB NAND + MT7915D 双频 Wi-Fi 6）纯净固件自编译仓库，面向有线回程 Dumb AP（同时保留完整常规路由与 IPv6 功能），支持开源 `mt76` 驱动与标准 `802.11k/v/r` + `WPA3-SAE` + `usteer` 无线漫游。

## 仓库结构

- `.github/workflows/build-360t6gs.yml`：支持定期定时检查编译（UTC 每月 1/6/11/16/21/26 日 `19:23`，对应北京时间每月 2/7/12/17/22/27 日 `03:23`，相邻间隔 3–6 天以保活 `ccache` 并避开 UTC 整点高峰，仅在 `openwrt/openwrt` `main` 有新提交时编译并自动发布正式 Release）与 `workflow_dispatch` 手动触发（所有第三方 Actions 均锁定至 40 位 Commit SHA，启用 `CONFIG_DEVEL=y` + `CONFIG_CCACHE=y` 加速编译，Artifact 保留 7 天，构建完成后自动清理旧 Release（保留最新 15 个）、14 天前运行记录与旧 ccache 缓存）。
- `.github/workflows/publish-release.yml`：手动指定已有构建的 `run_id` 直接将其 Artifact 发布为 GitHub Release（默认正式发布，可选 `draft`），无需重复编译。
- `patches/0001-ramips-add-support-for-360-T6GS.patch`：基于未合入主线的官方 PR `openwrt/openwrt#23138` 整理并修正后的独立补丁（**严格针对 128MB NAND 原厂闪存布局**，非 16MB SPI NOR 改机版）。
- `config/360t6gs.seed`：单设备 Profile 精简配置（`wpad-mbedtls` + `usteer` + `luci-ssl` + 中文语言包 + 完整 IPv6 + 基础工具，无任何代理/Docker/Samba/USB 臃肿插件）。启用原生 OpenWrt 版本品牌签名（`CONFIG_IMAGEOPT=y` / `CONFIG_VERSIONOPT=y`，`CONFIG_VERSION_MANUFACTURER="SHD-ISAC"`），CI 会按北京时间（`Asia/Shanghai`）动态注入 `CONFIG_VERSION_CODE="<rev> / SHD-ISAC-YY.MM.DD-HH.MM.SS"` 并保持固件文件名稳定。
- `scripts/verify-config.sh`：编译前强校验 `.config` 的防静默丢包门禁脚本（同时验证版本品牌元数据与 `CONFIG_VERSION_CODE` 格式；本地可运行 `bash scripts/verify-config.sh --seed config/360t6gs.seed` 对 seed 文件执行静态校验，跳过动态 `CONFIG_VERSION_CODE` 检查）。

## 补丁审计说明（相对 `openwrt/openwrt#23138`）

1. **PR 状态**：`openwrt/openwrt#23138` 截至目前尚未合入 `openwrt/openwrt` `main` 分支；实机测试与 3 处修复说明已反馈至上游评论 [openwrt/openwrt#23138 (comment)](https://github.com/openwrt/openwrt/pull/23138#issuecomment-8041135181)。
2. **已修正的问题**：
   - 补全 `target/linux/ramips/mt7621/base-files/lib/upgrade/platform.sh` 中 `qihoo,360t6gs` 的 `nand_do_upgrade` 分支（显式指定 `CI_UBIPART="firmware"`、`CI_KERNPART="kernel"`），避免 `initramfs` 过渡 `sysupgrade` 时落入 `default_do_upgrade` 导致失败。
   - 修正 `02_network` 中缺失的 `;;` 语法错误并 rebase 至当前 `main`。
   - 移除 DTS 中多余且未连接物理 PHY 的 `&gmac1` `fixed-link` 节点，将 WAN 口 MAC `nvmem-cells` 正确挂载至 `switch0` `port@3`。

## MTD 分区布局与 U-Boot 说明

本固件的 DTS 分区表（`mt7621_qihoo_360t6gs.dts`）**必须配合社区第三方不死 U-Boot（`u-boot-T6GS.bin`）使用**，不可在未刷入 `u-boot-T6GS.bin` 的原厂 U-Boot 下直接强刷。

> **重要提示**：本仓库镜像仅匹配内核起始偏移为 `0x180000` 的 `u-boot-T6GS.bin`（无 NMBM）；若设备刷入的是早期 `0x200000` 偏移的 360 T6M / Padavan U-Boot，请勿直接刷入，需先更换匹配的 U-Boot 或自行调整 DTS 分区偏移与 `firmware` 大小。

| MTD | 偏移 | 大小 | 名称 | 说明 |
| --- | --- | --- | --- | --- |
| `mtd0` | `0x000000` | `0x080000` (512 KiB) | `u-boot` | 只读，需提前通过 TTL/Telnet 刷入 `u-boot-T6GS.bin` |
| `mtd1` | `0x080000` | `0x040000` (256 KiB) | `u-boot-env` | U-Boot 环境变量 |
| `mtd2` | `0x0c0000` | `0x040000` (256 KiB) | `Factory` | 只读，无线 EEPROM 校准数据（`0x0..0x1000`） |
| *(保留)* | `0x100000` | `0x080000` (512 KiB) | — | 原厂 Config/Log 区间，OpenWrt 保持未占用 |
| `mtd3` | `0x180000` | `0x400000` (4 MiB) | `kernel` | OpenWrt 内核分区 |
| `mtd4` | `0x580000` | `0x7a80000` (122.5 MiB) | `firmware` | UBI 容器（`rootfs` + `rootfs_data`） |

## 实机验证记录

已在 **Qihoo 360 T6GS**（128 MiB SLC NAND，搭配 `2026-01-05` 版 `u-boot-T6GS.bin`）实机完成 `initramfs` 过渡与 `sysupgrade -n` 落盘验证：

- **内核与运行状态**：Linux `6.18.68` 内核运行稳定；
- **存储空间**：UBI `/overlay` 可用约 `99.45 MiB`；
- **网络与无线**：4 个物理网口与双频 `mt7915e` 无线均正常工作。

![Qihoo 360 T6GS OpenWrt 实机状态总览](docs/images/status-overview.png)

## 硬件与 MAC 备注

- **无线校准分区（`mtd2-Factory.bin`）**：原厂 `mtd2-Factory.bin` 开头为 `15 79`，包含真实的 MT7915 无线校准数据，`mt7915e` 驱动从偏移 `0x0` 正常加载。
- **公版参考 MAC 与真实机身 MAC**：实测 `mtd2-Factory.bin` 的 `0x04..0x09` 偏移处存放的是联发科公版参考 MAC（`00:0C:43:26:46:30`，合法单播地址，不影响正常联网）；设备真实的机身 MAC（`lanMac`）与 SN 存放在原厂 `mtd5-factory.bin` 的明文中。
- **自定义机身 MAC**：如需使用机身贴纸对应的 MAC 地址（例如局域网内存在多台同款 T6GS 避免冲突），可在 `/etc/config/network` 与 `/etc/config/wireless` 中手动指定 `macaddr`（请勿将个人设备的真实 MAC 或 SN 提交至公开仓库）。

## 首次刷机步骤（简述）

1. **前置准备（如尚未刷入 `u-boot-T6GS.bin`）**：
   - 降级原厂固件至 `T6GS-4.1.0.2669-rel-upgrade.bin`。
   - **TTL 焊盘位置与接线（115200 8N1）**：主板背面黄色 WAN 口左侧 `J3` 处为 4 脚 TTL 焊盘，**包含 `VCC` 引脚**（靠近黄色 WAN 口一侧依次为 `GND`、`TX`、`RX`，以主板背面丝印为准）；**接线时切勿连接 `VCC`**，仅接 `RX`、`TX`、`GND` 三根线即可（免焊按压时建议用绝缘胶带遮盖 `VCC` 触点以防误触短路）。
   - **冷上电与热重启实测技巧**：MT7621 冷上电（断电重插）时接 TTL 会卡住无法开机，需先正常通电开机后再接入 TTL；开机后**保持 TTL 连接不拔**，在原厂 Web 后台点击重启或在命令行执行 `reboot` 进行**热重启**不会卡机（以 CH347T 实测为准；若个别串口模块因电平倒灌导致热重启仍卡住，临时断开 TX/RX 即可）。利用这一特性，无需拼手速即可从容连按 `f` + Enter 进入 failsafe，写入 `u-boot-T6GS.bin` 后也可直接 `reboot` 完整捕获新 U-Boot 启动日志。
   - **failsafe 开启 Telnet 与修改密码**：在 failsafe 中修改 `/etc/init.d/telnet` 开启 Telnet 后，务必同步执行 `passwd root` 设定密码，否则重启回原厂系统后无法登录 Telnet。
   - **完整备份分区**：登录 Telnet 后，切勿遗漏备份 `mtd0`–`mtd5`（乃至完整 `mtd0`–`mtd12`，尤其是包含无线校准数据的 `mtd2-Factory.bin` 与含机身真实 `lanMac`/SN 的 `mtd5-factory.bin`）。
   - 执行 `mtd write u-boot-T6GS.bin u-boot` 刷入不死 U-Boot。
2. **刷入 OpenWrt**：
   - 断电按住 Reset 键通电进入 `u-boot-T6GS.bin` Web 恢复界面（`192.168.1.1`）。
   - **方式 A（推荐，经由 `initramfs` 过渡）**：需切换到专门的 `initramfs` 页签上传 `*-qihoo_360t6gs-initramfs-kernel.bin`（不要误传到常规 `Firmware` 上传框）以启动内存系统；进入 OpenWrt 后通过 SSH/SCP 将 `*-qihoo_360t6gs-squashfs-sysupgrade.bin` 传至 `/tmp/`，执行：
     ```sh
     sysupgrade -n /tmp/openwrt-ramips-mt7621-qihoo_360t6gs-squashfs-sysupgrade.bin
     ```
     > 注意：切勿在 U-Boot Web 界面直接上传 `squashfs-sysupgrade.bin`（它是 tar 格式）；若要在 U-Boot Web 界面一步刷入，请使用 `*-squashfs-firmware.bin`。
   - **方式 B（U-Boot Web 直刷）**：在 `u-boot-T6GS.bin` Web 界面直接上传 `*-qihoo_360t6gs-squashfs-firmware.bin`。
   - 刷完 OpenWrt 后若需断电重插（冷上电），记得先拔掉 TTL 线。
3. **后续升级**：直接在 OpenWrt LuCI 或 SSH 下使用 `*-qihoo_360t6gs-squashfs-sysupgrade.bin` 升级即可。
