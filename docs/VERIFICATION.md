# 验证记录

日期：2026-12-25（Asia/Shanghai）。环境：macOS arm64、Xcode 27.3 (27C47)、Swift 6.4.4、iOS 27.3 Simulator runtime (24C64)。

## v4.2.0（统一 Wi-Fi 与蓝牙连接）

| 检查 | 结果 |
|---|---|
| Debug 模拟器构建（4.2.0） | **BUILD SUCCEEDED**；0 warnings；App + Widget |
| `Tests/run_ble_protocol_tests.sh` | `BLEProtocolSmoke: all assertions passed`（CRC32、api 分帧、j 头、状态行、OTA 进度、UUID） |
| `Tests/run_hybrid_transport_tests.sh` | `HybridTransportSmoke: all assertions passed`（默认 Wi-Fi 优先；12s 蓝牙兜底窗口；4s 探测节流；Wi-Fi 恢复后清掉窗口；设备重置清空） |
| `Tests/run_no_reboot_tests.sh` | `NoRebootTelemetrySmoke: all assertions passed`（仍通过） |
| Release 设备构建 | **BUILD SUCCEEDED**；arm64 主程序与 Widget；1 条上游既有方向声明警告 |
| `P4CANCompanion-v4.2.0-unsigned.ipa` | 版本 **4.2.0 (420)**；`unzip -tq` 通过；含蓝牙 HTML；未签名；SHA-256 `33cb72b4d213c5927c77821e757b2e349af0b55f8ecb69b56dca8f5197256b67` |
| 统一连接页（`P4CAN_TAB=3` → `P4CAN_CONNECTION_SCREEN=1`） | 截屏 `23`（链路状态/当前承载/Wi-Fi 表单）与 `24`（蓝牙段，真实 unsupported 反馈） |
| 顶层标签 | 回到 4 个：总览 / 控制 / 免重启 / 设置；`P4CAN_TAB=0...3`；无单独蓝牙标签 |
| Wi-Fi 优先（DEBUG transport mock） | host `127.0.0.1:8080` + `P4CAN_BLE_HYBRID_MOCK=1` 启动，总览显示“在线 · Wi-Fi · 127.0.0.1:8080”，截屏 `25` |
| Wi-Fi 传输失败 → 蓝牙兜底（DEBUG transport mock） | host `127.0.0.1:65534` + `P4CAN_BLE_HYBRID_MOCK=1`：首次 Wi-Fi 失败后由 mock BLE 路由接管，总览显示“在线 · 蓝牙”，截屏 `26`；绕过了 P4APIClient 之外的状态，选择/窗口/探测逻辑按真实代码执行 |
| 同时连接 UI（DEBUG `P4CAN_BLE_UI_CONNECTED=1`） | 连接段显示“已连接 · 可承载设备请求”`27`；总览显示“在线 · Wi-Fi + 蓝牙备用”`28`。只模拟 UI 状态，不是真实 BLE |
| 原版车控台（二级入口） | 连接页全屏打开，页面仍加载（截屏 `17`）；`18–22` 五标签 preview 仍通过 |
| 自动连接语义 | `autoConnectIfNeeded` 仅在已有 `p4can.ble.lastDevice` 时尝试；首次使用在连接页显式扫描，不因启动 App 弹蓝牙权限 |

## v4.1.0（之前的 BLE 协议验证，仍适用）

| 检查 | 结果 |
|---|---|
| `BLEProtocolSmoke` | CRC32 `123456789 → CBF43926`、GET/POST `api` 分帧、长 body 分片重装、非法 method/path/body 拒绝、`st` 状态、`j` 响应头、OTA 进度 |
| 固件协议核对 | v3.29.3-v99 OTA 镜像含 `ok who api=1 mtu=…`、`j %s %d %lu`、`j %s end`、`ok ota begin`、`p ota`、`ok ota done`、`err ota`；与作者 P4can-Bluetooth README / Android v4.0.07 P4Link.java 一致 |
| WKWebView 原版页面（真实 P4BLELink、模拟器无 BLE） | 页面正常，`api('/api/state')` 显示“本机不支持蓝牙”；截屏 `17` |
| 原版页面五标签 + 桥（`P4CAN_BLE_PREVIEW=1` + HTTP mock） | 总览 / 控制 / 设备 / 按键 / 维护均渲染；`/b/api/*` 转发、`/native/button-mappings` 默认映射正常；截图 `18–22` |
| v4.1.0 IPA | 9.7 MB；4.1.0 (410)；SHA-256 `d46bd21370630b2b3e484982319598efe0c608a63bf6d9fe5c38aedc0cfcd0a7` |

## 早前 v4.0.0（仍有效）

| 检查 | 结果 |
|---|---|
| Debug 模拟器构建 | **BUILD SUCCEEDED**，warning 0 |
| No-Reboot mock 端点 | `/api/feifan/status`、`/api/eap-nr/stats` 返回 v3.29.3-v99-mock 字段；`POST /api/feifan/config` 可切换并回读 |
| iPhone 18 Pro | 浅色 / 深色 / `large` / `accessibility-extra-extra-extra-large`；截屏 `01–15` |
| iPad Pro 11-inch (M5) | regular width、720pt 内容列、顶部标签栏（`14`） |
| v4.0.0 IPA | SHA-256 `a4b244b0dee865fd5be59bca7f1a4a8308cbc099f1097e81f44c60ec96430b22` |

## 没有执行 / 不能声称已验证

- **没有真实 iPhone 蓝牙 + P4-CAN 实机**：扫描、连接、配对、MTU、真实通知分片、重连、`api/apib` 实机往返和 OTA 均未做硬件回归。真机首次请只读验证 `who → st → /b/api/snapshot`。
- `P4CAN_BLE_HYBRID_MOCK` 只是把 `P4BLELink.hybridRequestJSON` 的后端换成 HTTP mock；它不模拟射频/配对/拆包；`P4CAN_BLE_UI_CONNECTED` 只模拟 UI 状态。两者是 DEBUG 分支，发布构建不包含。
- `downloadData`（CSV / 日志）与 `uploadFirmware`（multipart）没有原生 BLE 兜底，需要 Wi-Fi；原版控制台提供 BLE OTA。
- 原版页面的“界面资源远程更新”未实现；`/native/ui-update/*` 返回内置 / 无更新。
- 未测试 v99 新遥控器 55 项动作、原车帧学习、盲区氛围灯、21 款加热等无公开 HTTP 契约的能力。
- 未做 VoiceOver 人工走查、Switch Control、全键盘访问、Reduce Motion / Increase Contrast 逐项截图。
- 未拍 Mac Catalyst 截图；未测 iPad 横屏、Split View。
- 未跑 `xcodebuild test`（没有 XCTest target）；协议与策略测试是独立 `swiftc` smoke test，界面由 DEBUG mock 与截图验证，不是自动化 UI 测试。
