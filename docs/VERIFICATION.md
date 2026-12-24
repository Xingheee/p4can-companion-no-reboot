# 验证记录

日期：2026-12-25（Asia/Shanghai）。环境：macOS arm64、Xcode 27.3 (27C47)、Swift 6.4.4、iOS 27.3 Simulator runtime (24C64)。

## v4.1.0（蓝牙直连）

| 检查 | 结果 |
|---|---|
| Debug 模拟器构建（4.1.0） | **BUILD SUCCEEDED**；0 warnings；App + Widget |
| `Tests/run_ble_protocol_tests.sh` | `BLEProtocolSmoke: all assertions passed`：CRC32 KAT、GET/POST `api` 分帧、长 body 分片重装、非法 method/path/body 拒绝、`st` 状态、`j` 响应头、OTA 进度、UUID |
| `Tests/run_no_reboot_tests.sh` | `NoRebootTelemetrySmoke: all assertions passed`（仍通过） |
| `python3 -m py_compile build/mock/mock_p4can.py` | 通过 |
| Release 设备构建 | **BUILD SUCCEEDED**；arm64 主程序与 Widget；1 条上游既有方向声明警告 |
| `P4CANCompanion-v4.1.0-unsigned.ipa` | 9.7 MB；`unzip -tq` 通过；版本 **4.1.0 (410)**，`MinimumOSVersion=17.0`；包含 `BluetoothConsole.html`；未签名 |
| IPA SHA-256 | `d46bd21370630b2b3e484982319598efe0c608a63bf6d9fe5c38aedc0cfcd0a7` |
| 原版 `BluetoothConsole.html` SHA-256 | `9aa5c347e0e3fb746c9fa1678d866acbbd2438477b3b33f9278308e64e55a0b6` |
| WKWebView 加载原版页面（真实 P4BLELink，无 BLE 硬件） | 页面正常；`api('/api/state')` 返回到页面，显示“本机不支持蓝牙”；截屏 `17` |
| 原版页面五标签 + 原生桥（`P4CAN_BLE_PREVIEW=1` + HTTP mock） | `总览`、`控制`、`设备`、`按键`、`维护` 均渲染成功；`/b/api/*` 转发到 mock、`/native/button-mappings` 读到默认映射；截屏 `18–22` |
| 原生蓝牙 Hub 第五标签 | iPhone 18 Pro 截屏 `16`；模拟器无 BLE 时的提示真实；“连接 P4-CAN / 扫描蓝牙设备”按钮与无法连接提示可用 |
| 模拟器组合 | iPhone 18 Pro（iOS 27.3）；`P4CAN_TAB=0…4`；`P4CAN_BLE_CONSOLE=1`；`P4CAN_BLE_PREVIEW=1`；`P4CAN_BLE_CONSOLE_TAB=home|drive|device|keys|net` |
| 协议核对 | v3.29.3-v99 OTA 镜像含 `ok who api=1 mtu=…`、`j %s %d %lu`、`j %s end`、`ok ota begin`、`p ota`、`ok ota done`、`err ota`；与作者 P4can-Bluetooth README 和 Android v4.0.07 P4Link.java 一致 |
| 截屏 | 本次共 22 张：`01–15` 原生重构、`16–22` 蓝牙 Hub / 原版控制台（17 为真实 unsupported BLE；18–22 为 DEBUG mock 桥） |

## 早前 v4.0.0 仍有效的验证

| 检查 | 结果 |
|---|---|
| Debug 模拟器构建 | **BUILD SUCCEEDED**，warning 0 |
| No-Reboot mock 端点 `/api/feifan/status`、`/api/eap-nr/stats` | 返回预期的 v3.29.3-v99-mock 字段与日志 |
| `POST /api/feifan/config?id=eapNr&value=0` | 随后 GET `eapNr.enabled=false`，模拟器免重启页显示「已关闭」；再写 1 恢复 |
| iPhone 18 Pro：浅色 / 深色 / `large` / `accessibility-extra-extra-extra-large` | 截屏 `01–15`；正常宽度与最大动态字体均可读、无横向溢出 |
| iPad Pro 11-inch (M5) regular width | 截屏 `14`：顶部标签栏、720pt 内容列、栅格自适应正常 |
| 对比度 | 详见 [DESIGN_SYSTEM.md](design/DESIGN_SYSTEM.md) §4.3 |
| 打包 v4.0.0 | BUILD SUCCEEDED；SHA-256 `a4b244b0dee865fd5be59bca7f1a4a8308cbc099f1097e81f44c60ec96430b22` |

## 没有执行 / 不能声称已验证

- **没有真实 iPhone 蓝牙 + P4-CAN 实机**：扫描、连接、配对、MTU、真实通知分片、重连、实际 `api/apib` 往返和 OTA 均未做硬件回归。真机首次应先只读验证 `who → st → /b/api/snapshot`。
- 原版页面的「界面资源远程更新」未实现；`/native/ui-update/*` 返回内置页面/无更新。
- 未测试 v99 新遥控器 55 项动作、原车帧学习、盲区氛围灯、21 款加热等无公开 HTTP 契约的能力。
- 未做 VoiceOver 人工走查、Switch Control、全键盘访问、Reduce Motion / Increase Contrast 逐项截图。
- 未拍 Mac Catalyst 截图；未测 iPad 横屏、Split View、iPhone Duo。
- 未跑 `xcodebuild test`（工程没有新增 XCTest target）；协议测试是独立 `swiftc` smoke test，WebView 桥由 DEBUG mock 与截图验证，不是自动化 UI 测试。
- 未做真实设备的连接密码 401 / OTA / 长时可重复回归；沿用上游实现。
