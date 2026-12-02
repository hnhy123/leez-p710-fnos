# Leez P710 (RK3399) fnOS Type-C 修复 v2 — 20261202

修复 fnOS 升级新内核后 Type-C 完全失效、以及此前"软重启不认盘、必须断电"的问题。

## 现象复盘

| 阶段 | 现象 |
|---|---|
| 旧 fnOS 内核 `6.18.18-trim` + v1 修复 dtb | Type-C 基本可用,但**软重启后不认盘,断电重启才认** |
| 升级新内核 `6.18.18.c1276-trim` 后 | Type-C **完全失效**(冷/热启动都不认),`/sys/class/typec` 为空 |

## 根因(直接证据)

新内核 dmesg:

```
i2c 4-0022: deferred probe pending: typec_fusb302: cannot register tcpm port
```

- `tcpm_register_port()` 内部会执行
  `fwnode_usb_role_switch_get(tcpc->fwnode)`:
  沿"连接器 → dwc3"的设备树连线查找 **usb-role-switch 提供者**;
- 旧内核的 dwc3 在 `dr_mode=host` 下**仍会注册**角色开关,所以 v1 dtb 可用;
- **新内核的 dwc3 在 `dr_mode=host` 下不再注册**,而 v1 dtb 中
  dwc3 节点还带着 `usb-role-switch` 属性 → 连线存在但提供者永远不出现
  → TCPM 永久 `-EPROBE_DEFER` → fusb302 探测失败
  → VBUS 稳压器无人使能 → **Type-C 端口全灭**
- 替代路径 `usb_role_switch_get()` 同样失败,故无回退。

## 修复(v2 dtb)

`dr_mode=host` 的 Type-C 口本来就不需要角色切换,因此**删除 dwc3 节点的
`usb-role-switch;` 属性**(保留端口连线,graph 完整性不受影响):

- TCPM 查找角色开关 → 无匹配 → 正常空值,不再 defer
- fusb302 正常探测 → TCPM 工作 → VBUS 按需使能
- dwc3 固定 host 模式 → U盘/硬盘/无线接收器即插即用

## 验证结果(实机)

| 项目 | 结果 |
|---|---|
| fusb302/TCPM 探测 | 正常(`/sys/class/typec/port0` + `port0-partner`) |
| 角色 | `data_role = [host] device`,`power_role = [source] sink` |
| 热插拔 | 立即枚举(Lexar RW330 → sda 233G) |
| **软重启(盘保持插入)** | **开机 4.5 秒自动枚举 ✓**(不再需要断电) |
| 新旧内核 | v2 dtb 在两者上通用(旧内核下属性本就多余) |

## 文件

```
rk3399-leez-p710-fnos-host-v2.dtb   v2 修复设备树 (md5 334c3aca…)
rk3399-leez-p710-fnos-host-v2.dts   源码
install.sh                          设备端一键安装
```

## 使用(重刷 fnOS 后)

```bash
scp -r 20261202 root@<设备IP>:/root/
# 设备上:
cd /root/20261202 && bash install.sh
reboot
```

## 关于你的三个猜想(结论)

1. **VBUS 重启不掉电?** —— 方向沾边:VBUS 由 GPIO2_A2 控制,暖重启时该
   GPIO 状态可能残留;但本次失效的直接原因是 TCPM 注册失败(VBUS 根本没被使能),
   v2 修复后软重启正常,暂无需额外断电逻辑。
2. **dts 缺 reset-gpios?** —— 不需要。RK3399 的 USB 复位走 CRU
   (dtb 中 resets 已配置),驱动每次启动都会重新初始化 PHY。
3. **CC/PD 芯片常供电不受系统复位?** —— fusb302 由 3.3V 常供电,
   它的 CC 状态机确实跨软重启保持,但 Linux 启动时 TCPM 会重新初始化;
   本次问题不在 fusb302 芯片本身,而在 TCPM 注册链。

## 备注

- 原始 v1 dtb 留档为 `rk3399-leez-p710-fnos-host.dtb`(仓库内),
  仅适用于旧内核;新内核请用 v2。
- 原版 stock dtb 备份在设备 `/boot/dtb/rockchip/rk3399-leez-p710.dtb.orig`。


---

## 补充修复(2026-12-02 午):软重启后硬盘不识别 — VBUS 不断电问题

### 现象
- Type-C 插 USB-SATA 硬盘盒(Blueendless / JMS578 桥 + 1TB 机械盘)
- **软重启后盘不识别**(dmesg: `Device not responding to setup address` /
  `config descriptor too short`),断电重启或拔插后正常
- 偶发: 盘在使用中自行断开后重枚举失败

### 根因
软重启时 VBUS(GPIO2_A2 控制)状态跨重启保留,硬盘盒桥带着旧状态进入新系统,
USB 枚举配置描述符读坏 → 存储驱动无法绑定 → 无 sd 设备。

### 修复(两个 systemd 服务)

1. **typec-vbus-drop.service**(关机/重启时)
   - 直接写 GPIO2 DR 寄存器把 VBUS 拉低(不解绑驱动,避免遗留异常引脚状态)
   - 让硬盘盒在下次开机时获得冷启动

2. **typec-vbus-check.service**(开机时,兜底)
   - 开机 20 秒后检查:CC 有设备但 USB/磁盘未就绪?
   - 只有异常时才给 VBUS 断电 10 秒再上电(1TB 机械盘需要 ~10 秒复位)
   - 正常枚举的盘绝不动作,不会打断已挂载的磁盘

### 验证结果(实机)
- 软重启 → 启动时服务自动检测到未枚举 → 断电复位 10s → **磁盘自动识别并挂载**
- 全程无需断电、无需拔插

### 文件
```
typec-vbus-drop.sh / .service     关机 VBUS 断电
typec-vbus-check.sh / .service    开机条件复位(兜底)
typec-vbus-cycle.py               VBUS 断电-上电循环工具(参数=断电秒数)
vbus_gpio.py / check_gpio.py      诊断工具(GPIO 强制开关/读状态)
```

### 使用(重装系统后恢复)
```bash
scp typec-vbus-*.sh typec-vbus-*.service typec-vbus-cycle.py root@<设备IP>:/tmp/
# 设备上:
sudo install -m0755 /tmp/typec-vbus-drop.sh /tmp/typec-vbus-check.sh /tmp/typec-vbus-cycle.py /usr/local/bin/
sudo install -m0644 /tmp/typec-vbus-drop.service /tmp/typec-vbus-check.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable typec-vbus-drop.service typec-vbus-check.service
```
