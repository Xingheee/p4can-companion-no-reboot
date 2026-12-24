# P4CAN Companion · No-Reboot Edition

**基于 [Kaiser-DMr/p4can-companion](https://github.com/Kaiser-DMr/p4can-companion) 的 iOS 应用适配 [baicyber/P4can-No-Reboot](https://github.com/baicyber/P4can-No-Reboot) 固件，并按 [dickwu/apple-design-skill](https://github.com/dickwu/apple-design-skill) 完成界面与信息架构重构。**

- 版本：4.0.0 (400)，最低 iOS / iPadOS 17，Mac Catalyst 14+
- 原生 SwiftUI / UIKit，无 SPM / CocoaPods 依赖
- 许可证：GNU GPL v3.0（派生自 P4CAN Companion 3.91；保留上游版权与 NOTICE）

> [!WARNING]
> 本项目与 Tesla, Inc. 无关联。CAN 注入与 TLSSC 恢复有风险，只应在驻车或封闭场地使用，并遵守当地法律。所有截图使用 mock 数据，**不是实车读数**。

![Overview · light](docs/screenshots/01-overview.png)

## 本次交付

| | |
|---|---|
| **适配层** | 新增 `NoRebootTelemetry`：只投影固件真实返回的 `eapNr` 字段，可容忍跨版本增删；缺字段用 `nil`，不补零、不编造状态。 |
| **专属页面** | 新的「免重启」标签：开关、安全前提、上电补发过程、缓存帧、计数、诊断行、动作日志。 |
| **重设计** | 新的四个稳定标签：总览 / 控制 / 免重启 / 设置；统一语义色、文字层级、间距、卡片、搜索与导航。 |
| **设计方法** | 按 Apple Design Skill 的改善模式先制定 token 与线框，再用可访问性、平台惯例、视觉、交互、文案五镜审查并复核。见 [设计系统与记录](docs/design/DESIGN_SYSTEM.md) 与 [设计评审](docs/design/DESIGN_REVIEW.md)。 |
| **验证** | iOS 27.3 模拟器构建成功；iPhone 18 Pro 截屏（浅色、深色、最大动态字体）与 iPad Pro 11-inch (M5) regular-width 截屏；`NoRebootTelemetrySmoke` 全部断言通过。完整记录见 [docs/VERIFICATION.md](docs/VERIFICATION.md)。 |

### 下载未签名 IPA

- [GitHub Release v4.0.0](https://github.com/Xingheee/p4can-companion-no-reboot/releases/tag/v4.0.0) → `P4CANCompanion-v4.0.0-unsigned.ipa`
- SHA-256：`a4b244b0dee865fd5be59bca7f1a4a8308cbc099f1097e81f44c60ec96430b22`
- 这是 **未签名** 的 arm64 iPhoneOS 包（iOS 17+）。请用 AltStore / Sideloadly / zsign 按自己的 Apple ID 重签；主 App 与 `P4CANWidgetExtension` 必须使用同一个 Team / 证书签名。详见 [v4.0.0 发布与安装说明](docs/RELEASE_v4.0.0.md)。

### 截图（iPhone 18 Pro · iOS 27.3 模拟器 · mock 数据）

| 总览 | 控制 | 免重启 | 设置 |
|---|---|---|---|
| ![](docs/screenshots/01-overview.png) | ![](docs/screenshots/02-controls.png) | ![](docs/screenshots/03-no-reboot.png) | ![](docs/screenshots/04-settings.png) |

| 免重启 · 诊断明细 | 深色模式 | 最大动态字体 | 最大动态字体 · 计数 |
|---|---|---|---|
| ![](docs/screenshots/05-no-reboot-detail.png) | ![](docs/screenshots/07-dark-overview.png) | ![](docs/screenshots/08-large-text-overview.png) | ![](docs/screenshots/09-large-text-no-reboot.png) |

[iPad Pro 11-inch (M5) · regular width](docs/screenshots/14-ipad-overview.png)：顶部自适应标签栏，内容列 720pt 居中，车辆图/读数条/快捷控制保持同一层级；空白是阅读列之外的容器留白，不是缺失内容。

边界状态也已截屏：[未连接 / 首次使用 · 12](docs/screenshots/12-offline-overview.png)、[免重启关闭 · 13](docs/screenshots/13-no-reboot-off.png)。两者均保留下一步动作和真实状态，不显示假数据。

## 与 P4can-No-Reboot 的接口适配

### 新增的 No-Reboot 数据投影

`P4CANCompanion/Design/NoRebootTelemetry.swift` 投影 `/api/feifan/status` 中的 `eapNr`：

- `enabled`、`prereq`、`banned`、`restore`、`cacheValid`、`cacheHex`
- `stockRx`、`replayOk`、`replayFail`、`replayBusy`、`replaySkip`、`burst`
- 可选的新固件字段：`windowActive`、`armReason`、`endReason`、`wakeRearms`、`echoOk`、`echoMissStreak`、`wakeCount`

派生状态 `phase` 只有六个明确分支：未提供 / 已关闭 / 缺前提 / 等待首帧 / 补发中 / 已就绪 / 需检查。所有计数和“当前是否补发中”均来自固件；界面不推算补发窗口，也不把缺失字段当作成功。

### 读、写与验证路径

| 操作 | 固件接口 | 本分支行为 |
|---|---|---|
| 读取免重启状态 | `GET /api/feifan/status` → `eapNr` | 总览可见时 3 秒节流读取；免重启标签 2 秒读取 |
| 读取动作日志 | `GET /api/eap-nr/stats` | 仅当端点实际返回数据时显示入口 |
| 开启 / 关闭免重启 | `POST /api/feifan/config?id=eapNr&value=1|0` | **开启**前二次确认；写入后重新读取 `/api/feifan/status` 回读；UI 不乐观伪造 `enabled` |
| 安全前提 | `POST /api/features/banned`、`/api/features/tlssc-restore` | 新 `SafetyGatesView`；开启前确认，关闭立即写入，随后刷新 features 与 feifan/status |
| 已存在的 No-Reboot 功能 | seats、SRU、TPMS、Wi-Fi 中继/电源、功能开关、抓包、重启记录、实验功能等 | 保留上游 3.91 对 baicyber 接口的能力探测与详情页；新控制页按接口能力过滤显示 |
| 连接密码 | `/api/access/*` | 保留上游的钥匙串存储、401 续会话与密码输入 sheet |

**固件能力过滤**：控制页只在接口探测为可用时展示模块；固件不支持时隐藏入口（例如旧版 P4-CAN / T2CAN），免重启标签也保留明确的“不提供该接口”状态。

### 明确不在本次范围

- **BLE 直连**：baicyber 的独立 `P4Bluetooth` v4.0.07 封装使用自定义 BLE 服务，源码/协议未在本仓库公开；本分支继续通过 P4-CAN 的局域网 HTTP API 连接。
- **v99 新遥控器 55 项动作、原车帧学习回放、盲区氛围灯、21 款加热**：截至上游仓库当前提交，缺少公开的 HTTP 契约；没有猜接口或生成假 UI。上游已有的座椅、SRU、TPMS、灯光、实验/自动换挡等能力继续保留。
- **所有深层详情页的像素级重做**：本次重构覆盖四个顶层页面、No-Reboot 专属流程与共享组件；`FeatureDetailView` 等既有深层设置页保留验证过的交互与控件，后续可继续套用新 token。见评审中的剩余问题。

## 设计重构摘要

- **总览**：连接 → 车型 → 车辆图 → 四项实时读数（挡位/车速/扭矩/电量）→ AP/NOA/CAN → No-Reboot 核心卡 → 快捷控制 → 能源 → CAN。
- **免重启**：把 fork 的“为什么存在”做成可见的信息结构，而不是埋在设置里的开关。标志性组件是 **`NRBootReplayRail`**：启用 → 前提 → 0x331 缓存 → 补发，所有步骤都由设备字段驱动。
- **控制**：告别 20 多个同权重两列卡片；改为分组列表 + 一级搜索 + 快捷控制。模块摘要最多两行，辅助功能字号下自动改为完整多行。
- **设置**：稳定的四项标签、原生 Picker、按场景分组（设备 / 车辆 / No-Reboot / 固件 / App / 扩展硬件 / 维护 / 关于）；移除 app 内“外观”开关，跟随系统浅色/深色。
- **可访问性**：44pt 热区；Dynamic Type；VoiceOver 合并标签；颜色始终配合文字与 SF Symbol；最大字号下单位换行、仪表条回退两列、No-Reboot 流程改为纵向、连接信息收起非必要元数据并保留完整无障碍标签；不使用 `Liquid Glass` 做内容层；不新增重复的动效。

完整 token、线框、对比度和复核见 [docs/design/DESIGN_SYSTEM.md](docs/design/DESIGN_SYSTEM.md) 和 [docs/design/DESIGN_REVIEW.md](docs/design/DESIGN_REVIEW.md)。

## 构建

要求 Xcode 16+（本分支在 Xcode 27.3 验证），iOS 17+ SDK；无第三方依赖。

```bash
cd p4can-companion-no-reboot   # 本交付目录已是完整工程
open P4CANCompanion.xcodeproj
```

命令行构建：

```bash
xcodebuild -project P4CANCompanion.xcodeproj -scheme P4CANCompanion \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/P4CANCompanionDerived CODE_SIGNING_ALLOWED=NO build
```

- Scheme：`P4CANCompanion`（含 `P4CANWidgetExtension`）
- 真机 / IPA：在 Signing & Capabilities 选择自己的 Team；Widget 与主 App 必须同 Team 签名
- Release 包沿用上游的 ad-hoc IPA 流程

## 用 mock 设备运行与截图

`build/mock/mock_p4can.py` 已补充 No-Reboot 端点（`/api/feifan/status`、`/api/feifan/config`、`/api/eap-nr/stats`）。

```bash
# 终端 A：启动 mock 设备
python3 build/mock/mock_p4can.py

# 终端 B：安装并启动模拟器；P4CAN_HOST 只在 DEBUG 下生效
xcrun simctl boot "iPhone 18 Pro" 2>/dev/null || true
xcrun simctl install booted /tmp/P4CANCompanionDerived/Build/Products/Debug-iphonesimulator/P4CANCompanion.app
SIMCTL_CHILD_P4CAN_HOST=127.0.0.1:8080 \
SIMCTL_CHILD_P4CAN_TAB=2 \
xcrun simctl launch --terminate-running-process booted com.p4can.companion
```

调试环境变量（`SIMCTL_CHILD_` 前缀）：

| 变量 | 作用 |
|---|---|
| `P4CAN_HOST=127.0.0.1:8080` | 连接 mock 设备 |
| `P4CAN_TAB=0..3` | 启动到 总览 / 控制 / 免重启 / 设置 |
| `P4CAN_SCROLL=bottom` | 稳定滚动到总览 / 免重启底部，供截图 |

**截图约定**：`docs/screenshots/01–04` 为正常字号；`05–06` 为向下滚动；`07` 为深色；`08–11` 为最大动态字体。iPhone 18 Pro 状态栏时间为 09:41（模拟器 override），数据来自 mock。重新截图前先 `xcrun simctl ui booted content_size large` / `appearance light` 恢复默认。

## 回归测试

无需模拟器即可验证 No-Reboot 字段的兼容解析（空响应、缺字段、旧/新固件可选字段、状态分支、缓存帧格式化、回放年龄）：

```bash
Tests/run_no_reboot_tests.sh
# → NoRebootTelemetrySmoke: all assertions passed
```

等价的手动命令（便于在没有可执行位的环境运行）：

```bash
swiftc P4CANCompanion/Core/P4JSON.swift \
  P4CANCompanion/Design/NoRebootTelemetry.swift \
  Tests/NoRebootTelemetrySmoke/L10nStub.swift \
  Tests/NoRebootTelemetrySmoke/main.swift \
  -o /tmp/p4can-nr-telemetry-test
/tmp/p4can-nr-telemetry-test
# → NoRebootTelemetrySmoke: all assertions passed
```

## 证据与边界

- 构建与截图均在本机 iPhone 18 Pro 模拟器（iOS 27.3）完成，**未连接实车 / 实固件**。
- mock 响应按 `feifan_eap_norestart.h` 的字段形状构造；v99 新增字段（`windowActive`、`armReason` 等）按可选字段解码。
- 与上游相同，功能能力由固件接口探测控制；测试时 mock 对大多数未实现 GET 返回 `{"ok":true}`，因此截图中的功能列表可能比真实 No-Reboot 固件更丰富，**以实机能力探测为准**。
- 设计评审中列出的剩余不一致（深层详情页仍沿用旧视觉语言等）是后续工作，不是隐藏的既成事实。

## 归属

- 应用基线：**[Kaiser-DMr/p4can-companion](https://github.com/Kaiser-DMr/p4can-companion) 3.91**，GPL-3.0；`LICENSE` 与 `NOTICE.md` 保留上游声明。
- 目标固件：**[baicyber/P4can-No-Reboot](https://github.com/baicyber/P4can-No-Reboot)**；README、发布说明与 `/api/feifan/*` 字段为接口适配依据。本仓库不包含固件二进制。
- 设计方法：**[dickwu/apple-design-skill](https://github.com/dickwu/apple-design-skill)**（MIT，仅方法，不含代码）。引用页面为本地副本（HIG snapshot）。
- 上游 README 见 [UPSTREAM_README.md](UPSTREAM_README.md)（原样保留，供追溯）。
