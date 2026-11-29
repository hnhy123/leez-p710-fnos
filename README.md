# Leez P710 (RK3399) 飞牛OS(fnOS) Type-C + WiFi 修复

> **Fix Type-C USB and onboard WiFi (AP6256) for 飞牛OS(fnOS) on Leez P710 (RK3399)** —
> two independent problems in fnOS's trimmed kernel `6.18.18-trim`, solved with a
> device-tree patch and an out-of-tree kernel module respectively.

适配版本:fnOS 内核 `6.18.18-trim`(arm64)。已在实机验证:Type-C U盘识别、WiFi 连网均正常。

---

## 问题一:Type-C 口无法识别 U盘

### 根因

fnOS 内核上,dwc3_0(usb@fe800000)为 `dr_mode = "otg"` 时,U2 PHY
(`phy-rockchip-inno-usb2`)的 OTG 状态机会被**自己输出的 VBUS** 干扰:

1. TCPM(fusb302)检测到 U盘 → 角色切到 host → 打开 VBUS 5V 输出;
2. u2phy0_otg 检测到 VBUS(bvalid)→ OTG 状态机误判为"被供电,进入 B_PERIPHERAL
   (设备模式)"/充电检测分支 → USB2 模拟位留在设备侧;
3. xhci host 已注册但物理端口永远收不到连接事件,U盘不枚举。

两个方向的插法、USB2/USB3 设备均复现(与 Armbian 6.18.56 上同一 dtb 行为不同,
Armbian 的 OTG 状态机时序恰好避开了该分支)。

### 修复

把 dwc3_0 的 `dr_mode` 从 `otg` 改为 **`host`**(见 `rk3399-leez-p710-fnos-host.dts`):

- inno-usb2 走 "host-only 什么都不做" 分支,GRF 默认模拟位即 host,彻底绕开 OTG 状态机;
- TCPM(fusb302)继续负责 CC 检测与 VBUS 输出,插 U盘 即可枚举;
- **代价**:该口不再支持连接 PC 的 gadget(设备)模式 —— NAS 场景无影响;
  如需完整 OTG,参考姊妹仓库 [leez-p710-typec-usb-fix](https://github.com/hnhy123/leez-p710-typec-usb-fix)
  (Armbian 上的完整方案)。

### 验证

- Type-C 直插 U盘 / USB Hub 均正常枚举(SuperSpeed 总线 xhci-hcd.8.auto)。

---

## 问题二:板载 WiFi (AP6256) 无 wlan0

### 根因(三层)

1. **fnOS 内核没有编译 WiFi 驱动**:`CONFIG_BRCMFMAC is not set`
   (SDIO 总线能检测到芯片,蓝牙 BCM4345C5 也正常,唯独 WiFi 驱动被裁剪);
2. **芯片在 Linux 里的名字是 BCM43456**:`dmesg` 显示 `chip BCM4345/9`,
   固件名应为 `brcmfmac43456-sdio.*`(不是 43455);
3. **6.18 的 brcmfmac 拆分出厂商子模块**(`brcmfmac-wcc` 等),
   仅拷贝 `brcmfmac.ko` 会报 `brcmf_fwvid_request_module: mod=wcc failed`。

### 修复

用 mainline 6.18.18 源码 + fnOS 内核配置单独编译驱动模块
(vermagic 匹配 `6.18.18-trim`,fnOS 内核未开启 MODVERSIONS):

| 文件 | 说明 |
|---|---|
| `brcmutil.ko` / `brcmfmac.ko` | 主驱动(含 SDIO+BCDC 支持) |
| `brcmfmac-wcc.ko` / `brcmfmac-bca.ko` / `brcmfmac-cyw.ko` | 厂商子模块(必须,wcc 对应 BCM4345) |
| `firmware/brcmfmac43456-sdio.bin` | 固件,取自该板 Android 固件 `fw_bcm43456c5_ag.bin` |
| `firmware/brcmfmac43456-sdio.txt` | 板级 NVRAM,取自该板 Android 固件 `nvram_ap6256.txt`(AP6256 V1.4) |

fnOS 自带 `cfg80211`/`mac80211`/`brcmfmac43456-sdio.clm_blob`,无需额外部署。

### 验证

- `modprobe brcmfmac` → `wlan0` 出现,固件加载成功
  (`Firmware: BCM4345/9 wl0: ... version 7.45.96.150`),WiFi 可正常连接。

---

## 一键安装

烧写/重装 fnOS 后,设备联网执行:

```bash
wget -qO install.sh https://cdn.jsdelivr.net/gh/hnhy123/leez-p710-fnos@main/install.sh
bash install.sh
```

脚本自动完成:Type-C dtb 替换(自动备份原版)+ WiFi 模块/固件安装 + depmod/modprobe。
`DRYRUN=1 bash install.sh` 可只检查不写入。dtb 部分需重启生效。

> 说明:固件下载优先走 jsdelivr;若直连 GitHub raw 可达,也可改用 raw 地址。

## 文件清单

```
rk3399-leez-p710-fnos-host.dtb/.dts   Type-C 修复设备树(dr_mode=host,md5 bc989478…)
brcmfmac.ko / brcmutil.ko             WiFi 主驱动(vermagic 6.18.18-trim)
brcmfmac-{wcc,bca,cyw}.ko             WiFi 厂商子模块
firmware/brcmfmac43456-sdio.bin/.txt  WiFi 固件 + NVRAM
install.sh                            一键安装脚本
```

## 关于 M.2 插槽(重要选购提示)

实测结论(2026-11-29,PCIe 启用后用 B-key SATA 盘验证):

- M.2 插槽为 **B-key**,物理上 NVMe(M-key)盘**插不进**;
- 板上**没有 PCIe→SATA 桥接芯片**(插入 SATA 盘后 PCIe 链路训练超时,
  因为 SATA 盘不是 PCIe 设备),且 RK3399 SoC 本身无 SATA 控制器;
- **结论:M.2 SATA 盘永远无法使用;M.2 NVMe(M-key)盘插不进去。**
  这个槽基本只能配 B-key PCIe 卡(少见)或 WWAN/4G 模块;
- **NAS 存储建议直接走 USB3**:Type-C 口与 USB-A 口修复后均可正常使用
  USB 硬盘盒 / USB SSD / USB 网卡;
- `rk3399-leez-p710-fnos-pcie.dtb` 为 PCIe 启用实验版(status=okay),
  保留备用(启动时链路训练失败会有约 1 秒延迟,无其他影响);
  当前默认安装仍使用 `rk3399-leez-p710-fnos-host.dtb`。

## ⚠️ 注意

- 仅适配 fnOS 内核 `6.18.18-trim`;fnOS 升级内核后需用新版本源码重新编译 WiFi 模块,
  dtb 也建议按新基线重新核对。
- Type-C 修复为 host-only;Armbian 上的完整 OTG 方案见
  [leez-p710-typec-usb-fix](https://github.com/hnhy123/leez-p710-typec-usb-fix)。

## License

GPL-2.0(模块与设备树源自 Linux 内核)
