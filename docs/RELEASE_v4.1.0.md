# P4CAN Companion · No-Reboot Edition v4.1.0 — 蓝牙直连

- 版本：**4.1.0 (410)**
- 最低系统：iOS / iPadOS 17.0
- 架构：arm64（`iphoneos` Release）
- 状态：**未签名 IPA**
- 文件：`P4CANCompanion-v4.1.0-unsigned.ipa`（9.7 MB）
- SHA-256：`d46bd21370630b2b3e484982319598efe0c608a63bf6d9fe5c38aedc0cfcd0a7`

## 这版新增

- 新增第五个标签「蓝牙」：原生扫描/连接 P4-CAN，无需 F50 网关，连接后打开完整蓝牙车控台。
- 原生 Swift CoreBluetooth 实现 P4can-No-Reboot 的 BLE 协议：`who` 握手、`st` 状态、`set` 命令、`api/apib/j/end` HTTP-over-BLE 隧道、RSP 通知分片、配对重试。
- 独立 OTA 特征支持：CRC32、首包确认、chunk 减半、偏移续传、进度通知与完成确认。
- 原版 v3.17.1 的 `index.html` 原样打包到 App，用 `WKScriptMessageHandlerWithReply` 桥接本地端点：
  - 外观、仪表台布局/样式/常亮、虚拟 S3XY 按键映射的持久化；
  - 固件最新版检查（GitHub API 缓存）、下载、选择本地固件、升级确认；
  - 重启 CSV / JSON 导出、系统分享、打开项目/支持作者链接；
  - 原版 5 个页面标签（总览 / 控制 / 设备 / 按键 / 维护）完整保留。
- 新增 `P4BLEProtocol` 纯协议回归测试（CRC32、`api` 请求分帧、`j` 头、状态/OTA 进度解析）。

## 已知边界

- **未在真实 iPhone / P4-CAN 硬件上验证 BLE**；本机没有蓝牙外设。协议移植依据为作者的 P4can-Bluetooth 协议文档、Android v4.0.07 `P4Link.java` 与 v3.29.3-v99 固件 OTA 镜像内字符串。真机首次测试请先只读：`who → st → /api/snapshot`。
- 原版页面的签名「界面资源远程更新」未移植；`/native/ui-update/*` 返回内置页面、无更新。
- iOS 无法取得外设 MAC 地址，扫描结果的 address 是 `CBPeripheral.identifier` UUID。
- 其余与前版相同：没有实车验证；55 项新遥控器动作 / 盲区氛围灯等无公开 HTTP 契约的能力未加入。

## 安装

下载 IPA 后使用 AltStore / Sideloadly / zsign 按自己的 Apple ID 重签。主 App 与 `P4CANWidgetExtension` 必须用同一 Team / 证书签名。

1. 在「蓝牙」标签允许蓝牙权限并连接 P4-CAN（若 F50 网关占用蓝牙，请先断开）。
2. 固件返回 `api=1` 后点击「打开完整蓝牙车控台」。
3. 首次真机使用只做只读操作；确认链路稳定后再触碰车控/OTA。

> 与 Tesla, Inc. 无关联。CAN 注入 / TLSSC 恢复有风险，只在驻车或封闭场地使用。
