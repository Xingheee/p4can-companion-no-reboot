# 验证记录

日期：2026-12-24（Asia/Shanghai）。环境：macOS arm64、Xcode 27.3 (27C47)、Swift 6.4.4、iOS 27.3 Simulator runtime (24C64)。

## 已执行

| 检查 | 结果 |
|---|---|
| `xcodebuild -project P4CANCompanion.xcodeproj -scheme P4CANCompanion -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/p4can-nr-derived CODE_SIGNING_ALLOWED=NO build` | **BUILD SUCCEEDED**；构建日志 `warning:` 数 **0**；App 与 Widget target 都编过 |
| `Tests/run_no_reboot_tests.sh` | `NoRebootTelemetrySmoke: all assertions passed`（包含空响应 / 缺字段 / enabled-off / 缺前提 / 等待首帧 / 回放中 / 就绪 / 失败 / TX-busy 让位 / 可选字段 / 缓存帧格式化 / 回放年龄） |
| `python3 -m py_compile build/mock/mock_p4can.py` | 通过 |
| `xcodebuild ... -configuration Release -sdk iphoneos ... build` | **BUILD SUCCEEDED**；arm64 主程序 + Widget 扩展；有 1 条上游既有的方向声明警告 |
| 打包 `P4CANCompanion-v4.0.0-unsigned.ipa` | 9.5 MB；`unzip -tq` 通过；版本 4.0.0 (400)，`MinimumOSVersion=17.0`；`codesign` 确认未签名 |
| IPA SHA-256 | `a4b244b0dee865fd5be59bca7f1a4a8308cbc099f1097e81f44c60ec96430b22` |
| mock 端点 `GET /api/feifan/status` | 返回 `fw=v3.29.3-v99-mock`、`enabled=true`、`prereq=true`、`cacheHex=1B0A2F0011223344` |
| mock 端点 `GET /api/eap-nr/stats` | 返回 4 条日志 |
| `POST /api/feifan/config?id=eapNr&value=0` | 随后 GET 中 `eapNr.enabled=false`，模拟器重新进入免重启页后显示「已关闭」；再 POST `value=1` 恢复 |
| 模拟器安装 / 启动 | iPhone 18 Pro（iOS 27.3）、iPad Pro 11-inch (M5)（iOS 27.3）均安装启动成功 |
| 截屏 | 15 张本次截图：`docs/screenshots/01–15`（含空状态、关闭状态、深色、最大动态字体、iPad regular width）；全部来自当前构建 + mock 数据 |
| 对比度 | 以 HIG `color.md › Specifications` 的系统色参考值与语义 `label` 不透明度计算；明细见 [DESIGN_SYSTEM.md](design/DESIGN_SYSTEM.md) §4.3 |

## 运行过的模拟器组合

- iPhone 18 Pro：浅色 / 深色；content size `large` 与 `accessibility-extra-extra-extra-large`；`P4CAN_TAB=0…3`；`P4CAN_SCROLL=bottom`。
- iPhone 18 Pro：mock host `127.0.0.1:8080` 与不可达 host `127.0.0.1:65534`（空状态）。
- iPad Pro 11-inch (M5)：regular width、浅色、默认字号、总览页。
- mock `eapNr.enabled=0` 与 `1` 两个状态。

## 未执行 / 不能声称已验证

- 未连接实车或真实 P4can-No-Reboot 固件；未验证 CAN 注入时序、真实 0x331 缓存帧或任何道路场景。
- 未测试 BLE 直连（协议不在本仓库）；未测试 v99 新遥控器动作、盲区氛围灯等无公开 HTTP 契约的能力。
- 未做 VoiceOver 人工走查、Switch Control、全键盘访问、Reduce Motion / Increase Contrast 的逐项截图；代码只提供对应的系统语义与适配路径。
- 未拍 Mac Catalyst 截图；未测 iPad 横屏、Split View、iPhone Duo。
- 未跑 `xcodebuild test`（工程未新增 XCTest target）；适配层测试是独立的 `swiftc` smoke test。
- 未做真实设备的连接密码 401 流程 / OTA / 长时可重复回归；沿用上游实现。
