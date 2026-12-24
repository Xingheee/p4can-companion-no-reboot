# 蓝牙直连与控制台（v4.1.0）

目标：不经过 F50 / OpenWrt 网关，让 iPhone **直接通过 BLE 连接 P4-CAN**，并完整使用 baicyber 蓝牙 App `v3.17.1` 的页面与功能。

## 怎么用

1. 主 App 新增第五个标签「蓝牙」。打开后会自动尝试连接上次的 P4-CAN，也可手动扫描。
2. 连接成功且固件报告 `api=1` 后，点击「打开完整蓝牙车控台」。
3. 控制台以全屏 cover 打开，**保留原版页面自己的五个标签**：总览 / 控制 / 设备 / 按键 / 维护。这样不会与主 App 的底部标签栏叠两层。
4. 左上角原生「完成」关闭控制台，主 App 的蓝牙标签继续显示当前连接；再次打开控制台不会重新扫描。
5. 旧固件仅支持 `who/st/set` 链路命令、不返回 `api=1` 时，Hub 会显示“已连接，控制通道未就绪”，提示刷支持蓝牙隧道的 P4can-No-Reboot。

首次打开蓝牙标签或控制台会触发 iOS 蓝牙权限提示（`NSBluetoothAlwaysUsageDescription`）。模拟器没有 BLE 硬件，Hub 会说明“本机不支持蓝牙”；真机才可使用。

## 架构

```
BluetoothHubView（原生 SwiftUI；扫描/连接/进入控制台）
        │ 共享同一个 P4BLELink（AppEnvironment.ble）
        ▼
BluetoothConsoleView（WKWebView，全屏）
   └ 原版 BluetoothConsole.html（v3.17.1，未修改）
        │ window.webkit.messageHandlers.p4.postMessage({path,method,body}) → Promise
        ▼
P4BluetoothBridge（WKScriptMessageHandlerWithReply 的 Swift 路由）
   ├ 原生：外观/码表布局与样式/常亮/按键映射/固件最新版/OTA 下载与选文件/导出/打开链接
   └ /api/state、/api/scan、/api/connect|disconnect|cmd、/b/api/* → P4BLELink
        ▼
P4BLELink（CoreBluetooth；iOS 15+ API，主 App 部署目标 iOS 17）
   ├ GATT 发现、通知订阅、who/st 文本命令、命令队列
   ├ HTTP-over-BLE（api / apib / j / end）
   └ OTA 特征（offset LE32 + payload；进度/CRC 校验）
        ▼
P4-CAN 固件 BLE peripheral（5043414e-…）
```

### 文件

| 文件 | 职责 |
|---|---|
| `Core/AppEnvironment.swift` | 新增 `let ble = P4BLELink()`，在 App 生命周期内共享 |
| `Features/BluetoothConsole/P4BLELink.swift` | CoreBluetooth 链路与状态机（移植自作者 Android `P4Link.java` v4.0.07 的主流程） |
| `Features/BluetoothConsole/P4BLEProtocol.swift` | 纯协议辅助：API 分帧、状态行、`j` 头、OTA 进度、CRC32 |
| `Features/BluetoothConsole/P4BluetoothBridge.swift` | 页面 `p4` 桥；原生端点；固件下载/文件选择/导出/提示框 |
| `Features/BluetoothConsole/BluetoothConsoleView.swift` | WKWebView 宿主、JS alert/confirm 原生弹窗、调试截图钩子 |
| `Features/BluetoothConsole/BluetoothHubView.swift` | 第五标签的原生中心（扫描/连接/入口/说明） |
| `Resources/BluetoothConsole.html` | 原版 v3.17.1 页面，原样打包 |
| `Tests/BLEProtocolSmoke/main.swift` | 不依赖 BLE 的协议辅助回归 |

### 固件协议（已核对）

来自作者发布的 [P4can-Bluetooth 协议说明](https://github.com/baicyber/P4can-Bluetooth) 与 v3.29.3-v99 OTA 镜像中的实际命令字符串：

| 特征 | UUID | 方向 / 用途 |
|---|---|---|
| Service | `5043414e-0001-4e00-8000-00805f9b34fb` | 主服务 |
| CMD | `5043414e-0002-…` | 写文本行 / 命令；使用 with-response 写，ACL 回调驱动队列 |
| RSP | `5043414e-0003-…` | 通知；一行应答、原始 body（可分片）、`j <id> end` |
| OTA | `5043414e-0004-…` | 写（无响应）：`offset u32 LE + payload` |

启动：

1. 扫描 service UUID（可按名称过滤）；连接后 `discoverServices` / `discoverCharacteristics`。
2. 订阅 RSP 通知；发送 `who\n`；固件回 `ok who api=1 mtu=247 fw=… proto=… name=P4-CAN chunk=… ota=…`。
3. 读取 `mtu` 后：`maxPacket = min(191, max(20, mtu - 3))`。iOS 无法像 Android 一样主动 `requestMtu`，因此用系统中的 `maximumWriteValueLength` 先估值，收到 `who` 后再校准。
4. 周期 `st` 状态：`st fw=… up=…s heap=… can=… perm=… hs=… fog=… amb=… ambp=… ash=… ota=… ws=… wsp=…`。

HTTP-over-BLE（与固件 `web_api.h` 的同一个本机 Web API 语义，**不重新实现 API**）：

```
api <id> <METHOD> <path> [<bodyLen>]\n
apib <id> <chunk>\n            # 可分多片；chunk <= 160 且每片 <= maxPacket
j <id> <httpCode> <length>\n   # 原始 body 随后、可能以 RSP 分片到达
j <id> end\n
```

- 默认序列化请求；`GET` 无 body；`POST` 参数优先放在 URL query（原页面 `bridgePost` 已这样做），JSON body（如 `/api/feifan/action`）也走 `apib` 原样传输，body 中的换行替换为空格。
- 出错时固件回 `err …`；失败会作为 `{ok:false,error:…}` 返回给页面；`HTTP 4xx/5xx` 也会提取 `error` 字段。
- 超过 8 KB body、超过最大包长、ASCII 非法 path 会在客户端被拒绝，不发送半截请求。

OTA：

- `ota begin size=<n> crc=<HEX8>`，固件回 `ok ota begin size=… mtu=…`。
- 首包写 offset 0 后 `ota status` 确认已推进；没推进则把 chunk 减半（首包最多 4 次）。
- 以绝对 offset 续写；`err ota … expect=<offset>` 时回到该 offset 继续。
- chunk 上限 480 B（在保证无响应写长度下取 `mtu-7` 或最大写长 -4）；进度 `p ota x/y`；结束 `ok ota done bytes=… crc=…`。
- CRC32 在本地计算（IEEE，已用 `123456789 → CBF43926` 验证）；固件不匹配则 abort。
- 成功后等待 P4 重启自动断开，并自动扫描重连一次；失败信息保存在 OTA 状态中。

> Android 在 240 B 与 480 B 边界和丢包续传上有实测注释（P4can-Bluetooth README §4）。Swift 移植沿用同样的上限、绝对 offset 与首包确认逻辑，但**没有实机 BLE 验证**，见“验证边界”。

## 原版功能覆盖

页面本身完整打包，所以页面里的全部控件、布局、手势、样式、轮询和 API 逻辑都保持原样：

| 原版 v3.17.1 页面 / 能力 | 本分支 |
|---|---|
| 首页：链路 / 概览（固件、运行时长、3 路 CAN、空闲堆）/ 快捷控制（远光/后雾/氛围灯/AP 远光/自动挂挡/立即停止）/ 仪表台入口 | 页面原样；数据经 BLE `/b/api/*` |
| 控制：灯光与爆闪、座椅、预热、行车、驾驶辅助、维护模式 | 页面原样；含按原版 UI 的确认弹窗 |
| 设备：系统维护、模块总开关、重启记录、重启、外观、连接安全、Wi-Fi、S3XY | 页面原样；`/native/appearance`、按钮映射、clusters 等由原生桥提供 |
| 按键：虚拟 S3XY 按键、单击/双击/长按映射 | 页面原样；`/native/button-mappings` GET/POST 持久化；点击通过 `/b/api/feifan/action` 发送 |
| 维护：固件升级、APP 更新卡片、赞助者入口、日志、需求板 | 固件检查/下载/选文件/OTA、日志、打开链接、导出均已实现；**APP 界面远程更新未实现**（见下） |
| 仪表台全屏：车速、挡位、温度、主题与布局 | 页面原样；`/native/cluster-layout|style|awake` 持久化 / 屏幕常亮 |
| 外观：跟随系统 / 浅色 / 深色 | 页面自身主题原样；写入 `p4can.ble.appearance`，下次打开注入 `window.p4InitialAppearance`；不改变主 App 系统外观 |
| 连接安全（`/api/access/*`） | 页面原样覆盖 BLE；固件校验 |
| 导出上电 30 秒 CSV / 重启记录 JSON | `/app/export-*` 写临时文件并打开系统分享面板 |
| 作者支付宝支持 / 项目链接 | 校验 URL 后在 Safari 打开 |
| 最新固件：GitHub API、缓存 25 分钟、`.bin` 选择、下载进度 | 原生实现（`/native/firmware/latest`、`/native/ota/download-status`） |
| 选择本地固件 > 8MB / 非 OTA | 校验 ≥1KB、≤8MB、首字节 0xE9；随后弹原生确认框 |
| UI 页面热更新（签名 JSON 包） | **未移植**：`/native/ui-update/*` 返回“无更新 / 内置 v3.17.1 页面”，不下载替换页面。车控功能不受影响。 |

## 原版 page provenance 与版权

- `Resources/BluetoothConsole.html` 的 SHA-256：`9aa5c347e0e3fb746c9fa1678d866acbbd2438477b3b33f9278308e64e55a0b6`
- 来源：用户提供的 `P4-CAN-v3.17.1 (1).ipa`（`local.p4can.bluetooth`，Bundle Version 43）；未修改文件内容，只在宿主注入 `window.p4InitialAppearance`。
- 作者：baicyber；P4can-Bluetooth 协议说明为 MIT，No-Reboot 仓库也标注 MIT。详见 `NOTICE.md`。

## 调试与验证

真机之外，模拟器里可用 **DEBUG mock 桥**验证页面、JS 与原生桥（不会绕过真实 BLE 状态机的代码路径）：

```bash
# 启动 HTTP mock（提供 /api/* 的车载数据）
python3 build/mock/mock_p4can.py

# 安装 Debug 构建后，直接进入蓝牙 Hub 并打开控制台：
SIMCTL_CHILD_P4CAN_TAB=3 \
SIMCTL_CHILD_P4CAN_BLE_CONSOLE=1 \
SIMCTL_CHILD_P4CAN_BLE_PREVIEW=1 \
xcrun simctl launch --terminate-running-process booted com.p4can.companion

# 检查原版页面的某个标签：
# P4CAN_BLE_CONSOLE_TAB=home|drive|device|keys|net
```

`P4CAN_BLE_PREVIEW=1` 只会在 DEBUG 构建生效，且只接管 `/api/state|scan|connect|disconnect|cmd` 和 `/b/api/*`：它把 `/b/api/*` 转发到 `http://127.0.0.1:8080` 的 mock，并返回合成的 `connected=true` 链路状态。生产构建不包含该分支。

截图（均用本机 iPhone 18 Pro / iOS 27.3 模拟器 + mock 数据）：

- `16-bluetooth-hub.png`：第五标签原生 Hub（模拟器没有 BLE 时的“不支持”状态是真实反馈）。
- `17-bluetooth-console.png`：不设 mock 时打开原版控制台——页面正常加载，真实 BLE 状态显示“本机不支持蓝牙”。
- `18-bluetooth-console-preview.png` ～ `22-bluetooth-console-net.png`：`P4CAN_BLE_PREVIEW=1` 下原版五标签的页面桥工作验证。

## 验证边界（请不要过度解读）

**已验证**
- 工程 Debug/Release 编译；`P4BLEProtocol` 的 CRC32、API 请求分帧、状态解析、API 响应头、OTA 进度回归测试全部断言通过。
- 原版 HTML 在 WKWebView 中加载；`WKScriptMessageHandlerWithReply` 的 Promise 桥工作；页面 `/api/state`、`/b/api/*` 通过原生路由到 HTTP mock；`/native/button-mappings` 读取到了默认映射（按键页显示 4 个虚拟按键），`/native/cluster-*` 等返回正常。
- 原版页面五个标签都能渲染（`18–22`），没有 JS 页面崩溃或白屏。
- Swift 侧状态机与作者 Android 实现逐步对照：命令 framing、请求超时、通知分片、重试、扫描/连接/断开、状态字段、OTA 状态转换。

**未验证 / 限制**
- **没有真实 iPhone 蓝牙和 P4-CAN 实机**：连接、配对、MTU、真实固件的通知分片、重连、OTA 都没有硬件回归。首次上真机应先验证 `who → st → /b/api/snapshot →` 单个只读请求，再触碰车控。
- iOS 无法用 MAC 地址来匹配设备：扫描结果里的 `address` 用 `CBPeripheral.identifier.uuidString`；持久化也用该 UUID。F50 网关释放连接仍是前提。
- 原版页面的**界面资源远程更新**未实现（不下载/不执行签名页面包）；页面本身固定为 v3.17.1。
- 真机配对失败时会在第 2 次重试后给出“等待手机完成蓝牙配对”的日志；与 Android 一样在 8 次失败后提示去系统蓝牙取消配对再连接；iOS 无法主动 `createBond`。
- 原版页面的底层行为、样式和部分汉语文案来自作者，不属于本次 apple-design 重构范围；它是在原生 Hub 内打开的“原版功能控制台”。
