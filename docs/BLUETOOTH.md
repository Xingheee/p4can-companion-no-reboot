# 蓝牙直连与统一连接（v4.2.0）

目标：不经过 F50 / OpenWrt 网关，让 iPhone 直接通过 BLE 连接 P4-CAN；并且**蓝牙不是独立标签**，它和 Wi-Fi 是同一台设备的两种传输方式。

## 现在的使用方式

1. 在「设置 › 设备连接」或总览右上角的连接按钮进入统一连接页。顶部「链路状态」始终显示当前实际承载：`Wi-Fi` 或 `蓝牙`。
2. 连接 Wi-Fi（照旧填写 192.168.4.1 / host:port）后，页面同屏有「蓝牙 · 备用链路」段。首次使用在这里点「扫描蓝牙设备」，或点「连接 P4-CAN」让 App 扫描并选最强信号。
3. 连接一次后 App 会记住 `CBPeripheral.identifier`，后续启动自动连接蓝牙；Wi-Fi 和蓝牙可以**同时保持在线**。
4. 两者都在线时，所有原生设备请求**优先走 Wi-Fi**。Wi-Fi 在传输层失败（不是 401/404/500 这类固件响应）时自动改走蓝牙；Wi-Fi 恢复后自动切回。总览顶部会显示「在线 · Wi-Fi + 蓝牙备用」或「在线 · 蓝牙」。
5. 「蓝牙专属功能 › 原版蓝牙车控台」是二级兼容入口，保留原版 v3.17.1 的虚拟 S3XY 按键、蓝牙 OTA、仪表台布局等。它**不是蓝牙标签**，而是从统一连接页打开的全屏页面。

连接页、蓝牙段、扫描结果与错误提示都用原生 SwiftUI/List，遵循本仓库的 Apple Design Skill 记录（系统语义色、Dynamic Type、44pt 热区、文字配图标、单个 5 项上限内的四条主标签）。原版控制台的自带视觉作为明确标识的兼容页面保留，不冒充重设计的一部分。

## 传输策略（`P4APIClient` + `P4HybridState`）

| 场景 | 行为 |
|---|---|
| 两者都可用 | 每次请求先走 Wi-Fi。Wi-Fi 返回 HTTP 错误也视为“Wi-Fi 存活”，不会切到蓝牙。 |
| Wi-Fi 传输失败，蓝牙 `connected && apiReady` | 同一请求立即经 `P4BLELink.hybridRequestJSON`（HTTP-over-BLE）重试；成功后进入 12 秒 Wi-Fi 跳窗。 |
| 12 秒窗口内 | 后续 `get/post/postForm` 直接走蓝牙，不再每次等待 Wi-Fi 超时（避免 8 秒级卡顿）。 |
| 蓝牙承载期间 | 每 ≥4 秒做一次轻量 Wi-Fi 可达性探测（`/api/profile/status`，不触发 BLE 兜底）；探测到响应后下一次请求回到 Wi-Fi。 |
| 窗口过期或蓝牙断开 | 下一次请求重试 Wi-Fi；只有传输失败才再兜底。 |
| 蓝牙已连接但 `api=1` 未出现 | 不视为可用传输；UI 提示固件需要支持蓝牙控制通道。 |
| HTTP 401 / 404 / 500 | 固件已经回答，不切传输，交给原本的错误/密码流程。 |
| 切换设备地址 | 新 `P4APIClient` 与新的策略状态；`activeTransport` 清空。 |

实现位置：

- `Core/P4HybridTransport.swift`：纯策略 actor（首选 Wi-Fi / 兜底 / 12 秒窗口 / 探测节流 / 最近传输）。
- `Core/P4APIClient.swift`：`get`、`post`、`postForm` 的混合路径；`activeTransport()` 给 UI；BLE 调用走同一个 `P4BLELink`。
- `Core/AppEnvironment.swift`：轮询后把 `activeTransport` 标成 `@Observable`；启动时仅在已记住设备的情况下自动连接蓝牙。
- `Features/BluetoothConsole/BluetoothConnectionSection.swift`：连接页里的原生蓝牙段（扫描 / 连接 / 取消 / 断开 / 固件与 MTU / 错误）。
- `Features/Overview/OverviewView.swift`：在线状态显示实际承载及“蓝牙备用”。
- `Features/System/SettingsHomeView.swift`：统一连接页；Wi-Fi 地址表单、蓝牙段、链路状态、访问控制同页。

### 范围边界（这次明确没有假装完成）

- 原生 `get` / `post` / `postForm` 与轮询、绝大多数车控已支持 Wi-Fi→蓝牙兜底。
- `downloadData`（CSV / 日志）与 `uploadFirmware`（multipart 固件上传）仍是 Wi-Fi-only，因为它们不是普通 JSON 请求；需要时请连 Wi-Fi，或从连接页的「原版蓝牙车控台」使用蓝牙 OTA。
- App 不主动断开任何一个链路：Wi-Fi 恢复不会断开蓝牙，蓝牙连接也不会断开 Wi-Fi。
- 自动化测试使用 DEBUG transport mock 验证了 **Wi-Fi 优先 & 兜底切换** 的应用级路径（见下），但没有验证真实射频/MTU/配对。

## 架构

```
「设置 › 设备连接」/ Overview 的连接按钮
        │
        ├─ Wi-Fi 地址表单 ─────── P4APIClient（Wi-Fi URLSession，默认优先）
        │                              │  传输层失败且 BLE ready
        │                              ▼
        └─ 蓝牙段（同一个 P4BLELink）  P4BLELink.hybridRequestJSON
                  │                     │
                  ▼                     ▼
           GATT 发现 / 命令队列   HTTP-over-BLE（api / apib / j / end）
                  │
                  └── 原版车控台（二级入口；同一连接）
```

`P4BLELink` 仍是作者 Android `P4Link.java` v4.0.07 主流程的 Swift 移植：CoreBluetooth 扫描、连接、GATT、MTU 校准、`who/st/set`、HTTP-over-BLE 与 OTA。蓝牙连接状态、扫描结果、错误提示直接由这个共享对象驱动。

## 文件

| 文件 | 职责 |
|---|---|
| `Core/P4HybridTransport.swift` | 传输优先级策略 actor（纯逻辑，可单测） |
| `Core/P4APIClient.swift` | Wi-Fi 优先、BLE 兜底；`activeTransport()`；保持原有接口 |
| `Core/AppEnvironment.swift` | 共享 `P4BLELink`；`activeTransport` 可观察；已保存设备时启动自动重连 |
| `Features/BluetoothConsole/P4BLELink.swift` | CoreBluetooth 链路、命令队列、HTTP-over-BLE、OTA |
| `Features/BluetoothConsole/P4BLEProtocol.swift` | 纯协议辅助（CRC、api 分帧、状态行、j 头、OTA 进度） |
| `Features/BluetoothConsole/BluetoothConnectionSection.swift` | 统一连接页的蓝牙段（扫描/连接/状态） |
| `Features/BluetoothConsole/P4BluetoothBridge.swift` | 原版车控台的原生 JS 桥（二级入口） |
| `Features/BluetoothConsole/BluetoothConsoleView.swift` | 原版车控台 WKWebView 宿主 |
| `Resources/BluetoothConsole.html` | 原版 v3.17.1 页面，原样打包 |
| `Tests/BLEProtocolSmoke`、`Tests/HybridTransportSmoke` | 无硬件回归 |

> v4.1.0 的独立「蓝牙」标签与 `BluetoothHubView` 已在 v4.2.0 删除；不要参考旧截图 `16-bluetooth-hub.png`（已删）。

## 固件协议（核对依据）

来自作者发布的 [P4can-Bluetooth 协议说明](https://github.com/baicyber/P4can-Bluetooth) 与 v3.29.3-v99 OTA 镜像中的实际命令字符串：

| 特征 | UUID | 用途 |
|---|---|---|
| Service | `5043414e-0001-4e00-8000-00805f9b34fb` | 主服务 |
| CMD | `5043414e-0002-…` | 写文本行 / 命令；with-response 写，写成功驱动队列 |
| RSP | `5043414e-0003-…` | 通知；一行应答、原始 body（可分片）、`j <id> end` |
| OTA | `5043414e-0004-…` | 写（无响应）：offset u32 LE + payload |

- 启动：扫描 service UUID → 连接 → 发现三个特征 → 订阅 RSP → `who\n` → `ok who api=1 mtu=… fw=…` → `maxPacket = min(191, max(20, mtu-3))`。
- HTTP-over-BLE：`api <id> <METHOD> <path> [len]\n` / `apib <id> <chunk>\n` / `j <id> <code> <len>\n` + 原始 body + `j <id> end\n`；body 最大 8KB，path 必须可打印 ASCII，query item 全部 URL 编码。
- POST 与固件网页同源：普通写操作把表单放 query（`pathWithQuery`）；原版 `/api/access/login|resume|change` 特例按原版页面发送 raw password/token 或 urlencoded form。
- 与 BLE 相关的状态行：`st fw=… up=… heap=… can=… perm=… hs=… fog=… amb=… ambp=… ash=… ota=… ws=… wsp=…`。
- 写入第 2/3 次失败会重试并等待手机配对；提示同 Android：去 系统 > 蓝牙 取消配对 P4-CAN 后再连接。
- OTA：`ota begin size=… crc=…`；首包确认后继续，chunk 最大 480B，offset 续传，CRC32 本地计算；`ok ota done` 后等固件断开重启并自动重连。
- Android 在 240/480B、丢包续传有实测注释；Swift 沿用同一绝对 offset 与确认逻辑但**没有真实 BLE 回归**。

## 原版车控台的定位与未移植项

为了不丢上一版已提供的“完全复刻原蓝牙 App 功能”，原版 `index.html` 仍原样打包，在统一连接页「蓝牙专属功能」打开。它支持：

- 首页、控制、设备、按键、维护五个标签；虚拟 S3XY 按键与映射；
- 原版 `index.html` 的 `/b/api/*` 请求走同一个 `P4BLELink`；
- 原生桥 `/native/appearance`、`/native/cluster-layout|style|awake`、`/native/button-mappings`、最新固件检查/下载/选择、导出、打开链接。

**未移植**：签名页面资源热更新（`/native/ui-update/*` 返回内置/无更新）；因此原版页面的“APP 更新”只显示“界面已是最新”，不会下载签名页面包。原版页面固定为 v3.17.1；iOS 无法取蓝牙 MAC，扫描结果的 address 是 `CBPeripheral.identifier` UUID。

原版页面的视觉是作者的作品，不是本 App 的 design system；它是明确标注的二级兼容入口，而新的统一连接 UI 是原生 SwiftUI。两者共用同一个 `P4BLELink`，不会重复扫描或抢连接。

## 调试与验证（DEBUG 专用）

```bash
# 启动 HTTP mock
python3 build/mock/mock_p4can.py

# 打开统一连接页（从设置标签）
SIMCTL_CHILD_P4CAN_TAB=3 \
SIMCTL_CHILD_P4CAN_CONNECTION_SCREEN=1 \
SIMCTL_CHILD_P4CAN_HOST=127.0.0.1:8080 \
xcrun simctl launch --terminate-running-process booted com.p4can.companion

# 连接页滚到蓝牙段
... SIMCTL_CHILD_P4CAN_CONNECTION_SCROLL=bluetooth

# 模拟 Wi-Fi 不可用 → 蓝牙兜底（“蓝牙”后端是 HTTP mock，不是真实 BLE）
SIMCTL_CHILD_P4CAN_HOST=127.0.0.1:65534 \
SIMCTL_CHILD_P4CAN_BLE_HYBRID_MOCK=1 \
SIMCTL_CHILD_P4CAN_TAB=0 \
xcrun simctl launch --terminate-running-process booted com.p4can.companion

# 模拟“蓝牙已连接 + Wi-Fi 在线”的 UI（不改链路状态；P4CAN_BLE_UI_CONNECTED=1）
SIMCTL_CHILD_P4CAN_BLE_UI_CONNECTED=1 \
SIMCTL_CHILD_P4CAN_HOST=127.0.0.1:8080 \
SIMCTL_CHILD_P4CAN_TAB=0 \
xcrun simctl launch --terminate-running-process booted com.p4can.companion

# 原版控制台（需同时先打开连接页）
SIMCTL_CHILD_P4CAN_TAB=3 SIMCTL_CHILD_P4CAN_CONNECTION_SCREEN=1 \
SIMCTL_CHILD_P4CAN_BLE_CONSOLE=1 SIMCTL_CHILD_P4CAN_BLE_PREVIEW=1 \
xcrun simctl launch --terminate-running-process booted com.p4can.companion
```

| 截图 | 内容 |
|---|---|
| `23-connection-top.png` | 统一连接页顶部：链路状态、当前承载 Wi-Fi、Wi-Fi 表单 |
| `24-connection-bluetooth.png` | 蓝牙段（模拟器真实 unsupported：本机不支持蓝牙） |
| `25-priority-wifi.png` | 蓝牙后端可用 + Wi-Fi 可用 → 仍优先 Wi-Fi |
| `26-fallback-bluetooth.png` | Wi-Fi host 不可达 → 自动蓝牙承载（总览显示“在线 · 蓝牙”） |
| `27-bluetooth-connected-mock.png` | DEBUG UI 模拟的蓝牙已连接状态（连接段） |
| `28-both-connected-wifi-priority.png` | DEBUG 模拟同时连接 → 总览“在线 · Wi-Fi + 蓝牙备用” |
| `17`–`22` | 原版车控台及五标签预览（二级兼容入口） |

**已验证**：Debug/Release 编译；CRC32/分帧/状态/OTA 解析回归；`HybridTransportSmoke`（Wi-Fi 优先、12 秒窗口、4 秒探测节流、恢复）；用 DEBUG mock 实测 `P4APIClient` 在 Wi-Fi 可用时选择 Wi-Fi、Wi-Fi 不可达时自动走蓝牙路由；原版页面/桥仍可加载。

**未验证 / 限制**：真实 iPhone + P4-CAN 的配对、MTU、RSSI、连接重试、通知分片与 OTA；没有真实 BLE 传输证据。`P4CAN_BLE_HYBRID_MOCK` 仅替换 `hybridRequestJSON` 的后端，不改变 `P4APIClient` 的选择、超时、兜底和探测代码；`P4CAN_BLE_UI_CONNECTED` 只把 UI 状态置为已连接，不接触 CoreBluetooth。发布构建不包含这两个分支。
