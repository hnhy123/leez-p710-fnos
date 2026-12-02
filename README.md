# Leez P710 (RK3399) 飞牛OS(fnOS) Type-C + WiFi 修复

> **Fix Type-C USB and onboard WiFi (AP6256) for 飞牛OS(fnOS) on Leez P710 (RK3399)** —
> two independent problems in fnOS's trimmed kernel `6.18.18-trim`, solved with a
> device-tree patch and an out-of-tree kernel module respectively.

适配版本:fnOS 内核 `6.18.18-trim`(arm64)。已在实机验证:Type-C 识别外设及U盘、WiFi 连网均正常。

---

## 问题一:Type-C 口无法识别 外设/U盘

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
| `firmware/brcmfmac43456-sdio.txt` | 板级 NVRAM,取自该板 Android 固件 `nvram_ap6256.txt`(AP6256 V1.4);**ccode=US**(覆盖 36-64 + 149-165 全部常用 5G 信道,DE 会丢 149+) |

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

## ⚠️ 注意

- 仅适配 fnOS 内核 `6.18.18-trim`;fnOS 升级内核后需用新版本源码重新编译 WiFi 模块,
  dtb 也建议按新基线重新核对。
- Type-C 修复为 host-only;Armbian 上的完整 OTG 方案见
  [leez-p710-typec-usb-fix](https://github.com/hnhy123/leez-p710-typec-usb-fix)。

## License

GPL-2.0(模块与设备树源自 Linux 内核)

## ⚠️ 重要更新:v2 dtb(2026-12-02,推荐所有用户使用)

fnOS 升级到新内核 `6.18.18.c1276-trim` 后,原 v1 dtb 会导致 Type-C **完全失效**
(dmesg 显示 `typec_fusb302: cannot register tcpm port` 永久 deferred)。

- **原因**:TCPM 注册时沿"连接器 → dwc3"的设备树连线查找 usb-role-switch
  提供者;新内核的 dwc3 在 `dr_mode=host` 下不再注册角色开关,
  但 v1 dtb 里节点还带着 `usb-role-switch` 属性 → 永久 `-EPROBE_DEFER`
- **修复**:`rk3399-leez-p710-fnos-host-v2.dtb`
  —— 删除 dwc3 节点的 `usb-role-switch` 属性(host-only 用不到角色切换)
- **同时修复**:"软重启后 U盘不识别、必须断电"的问题
  (实测软重启后开机 4.5 秒自动枚举)
- v2 与旧内核同样兼容;v1 文件保留仅供旧内核排障参考

安装 v2:
```bash
scp rk3399-leez-p710-fnos-host-v2.dtb root@<设备IP>:/tmp/
sudo cp /tmp/rk3399-leez-p710-fnos-host-v2.dtb /boot/dtb/rockchip/rk3399-leez-p710.dtb
sudo reboot
```
(v2 dtb md5: `334c3acaf91f2270e30c1b99a8f62a60`)


## 🆕 2026-12-02 更新:软重启后 USB-SATA 硬盘盒不识别 — VBUS 复位服务

Type-C 插 USB-SATA 硬盘盒(Blueendless/JMS578 等)时,**软重启后盘不识别**
(dmesg: `Device not responding to setup address` / `config descriptor too short`),
断电重启或拔插才正常。

- **根因**:软重启时 VBUS(GPIO2_A2)状态跨重启保留,桥芯片带旧状态进入新系统,
  USB 枚举配置描述符读坏
- **修复**:两个 systemd 服务(见 [`20261202/`](20261202/) 目录)
  - `typec-vbus-drop`  — 关机/重启时给 VBUS 断电,让硬盘盒下次冷启动
  - `typec-vbus-check` — 开机 20 秒后检查,仅当"CC 有设备但无磁盘"时
    断电 10 秒复位兜底(正常挂载的盘绝不打扰)
- **已实测**:软重启后系统自动恢复磁盘,无需断电/拔插
- **安装**(拷贝 `20261202/` 到设备后):
  ```bash
  sudo bash 20261202/install-vbus-services.sh
  ```
- ⚠️ 注意:机械硬盘(如 1TB)需要约 10 秒断电才能完整复位;小 U盘/读卡器 2-3 秒即可
