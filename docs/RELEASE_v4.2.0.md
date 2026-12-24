# P4CAN Companion · No-Reboot Edition v4.2.0 — Wi-Fi 与蓝牙统一连接

- 版本：**4.2.0 (420)**
- 最低系统：iOS / iPadOS 17.0
- 架构：arm64（`iphoneos` Release）
- 状态：**未签名 IPA**
- 文件：`P4CANCompanion-v4.2.0-unsigned.ipa`
- SHA-256：`33cb72b4d213c5927c77821e757b2e349af0b55f8ecb69b56dca8f5197256b67`

## 这版改变

- **删除独立「蓝牙」标签**，顶层回到 总览 / 控制 / 免重启 / 设置。蓝牙与 Wi-Fi 统一在「设置 › 设备连接」里管理；总览的连接按钮也可进入。
- **Wi-Fi 与蓝牙可以同时保持连接**，连接页顶部「链路状态」显示当前实际承载。
- **统一传输策略（P4APIClient）**：
  - 两者都可用：优先 Wi-Fi；
  - Wi-Fi 传输失败且蓝牙 `connected && apiReady`：同一请求自动经蓝牙 HTTP-over-BLE 重试；
  - 兜底后 12 秒窗口内直接走蓝牙，避免反复等待 Wi-Fi 超时；每 ≥4 秒轻量探测 Wi-Fi；
  - Wi-Fi 恢复：下一次请求自动切回 Wi-Fi；Wi-Fi 的 HTTP 401/404/500 视为“Wi-Fi 正常”，不触发蓝牙；
  - 总览只显示真实承载：`在线 · Wi-Fi · host` / `在线 · Wi-Fi + 蓝牙备用` / `在线 · 蓝牙`。
- **蓝牙连接段按 Apple Design Skill 重绘**：系统 Inset Grouped List、语义色 `NRCard`/SF Symbol、Dynamic Type、44pt 行高、文字状态 + 图标；连接、扫描、取消、断开、候选列表、错误与固件/MTU 信息都在同一连接页。
- 首次使用仍在连接页显式扫描/授权；成功连接后记住 `CBPeripheral.identifier`，之后启动自动连接蓝牙。
- 上一版的完整原版 v3.17.1 蓝牙车控台（虚拟 S3XY 按键、蓝牙 OTA、仪表台布局等）保留为连接页内的**二级兼容入口**，不再是独立标签。

## 已知边界

- **没有真实 iPhone / P4-CAN BLE 硬件回归**。协议移植依据作者 P4can-Bluetooth README、Android v4.0.07 `P4Link.java` 与 v3.29.3-v99 固件 OTA 镜像内字符串；首次真机请只读验证 `who → st → /api/snapshot`。
- 原生 `get/post/postForm` 与自动刷新/绝大多数车控支持 Wi-Fi→蓝牙兜底；`downloadData`（CSV 日志）与 `uploadFirmware`（multipart）仍只走 Wi-Fi。需要蓝牙 OTA 可用原版二级入口。
- 同时连接 / Wi-Fi 优先 / 蓝牙兜底在模拟器里由 DEBUG transport mock（`P4CAN_BLE_HYBRID_MOCK`）和 UI 模拟（`P4CAN_BLE_UI_CONNECTED`）验证，不代表射频验证。
- 原版页面的签名「界面资源远程更新」仍未移植；页面固定 v3.17.1。
- iOS 无法取 MAC，address 是 `CBPeripheral.identifier` UUID。

## 安装

下载 IPA 后使用 AltStore / Sideloadly / zsign 按自己的 Apple ID 重签。主 App 与 `P4CANWidgetExtension` 必须用同一 Team / 证书签名。详见 [README](../README.md) 与 [BLUETOOTH.md](BLUETOOTH.md)。

> 与 Tesla, Inc. 无关联。CAN 注入 / TLSSC 恢复有风险，只在驻车或封闭场地使用。
