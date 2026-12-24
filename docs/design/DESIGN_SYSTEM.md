# 设计系统与改造记录

> 方法：按 [apple-design-skill](https://github.com/dickwu/apple-design-skill) 的 **Design improvement mode** 执行：先立足产品，再定 token，预先批判，按「可访问性 → 平台惯例 → 视觉 → 打磨」实施，最后复核。
> 依据：本机 `apple-design-skill` 仓库（commit `1a49b22`）的 `SKILL.md` 与 `references/hig/*`；引用格式为「文件 › 标题」。本文件是设计与代码一致的实现记录，不是 Apple 官方文档。

## 1. 立足产品

| 问题 | 回答 |
|---|---|
| 产品 | P4CAN Companion 的 iOS 控制台，适配 **P4can-No-Reboot** 固件 |
| 用户 | 在车内、一只手拿手机、光线多变的车主；需要在几分钟内确认车辆状态或暂停一个注入 |
| 上下文 | 车内支架 / 热点环境；频繁连接与断开；有时驻车，有时只是查看；需要诚实说明「不确定 / 未连接 / 固件不支持」 |
| 这一版最该被记住的事 | **TLSSC 免重启是一个可验证的过程，不是一枚藏在设置里的开关**——用 `NRBootReplayRail` 把「启用 → 前提 → 缓存 0x331 → 补发」画出来 |
| 每个顶层页面的一件事 | 总览：现在发生了什么；控制：我要改哪一项；免重启：它是否真的在工作；设置：连接、升级与维护 |

**设计论点（thesis）**：一块安静的车载仪表板——实时数字大、次要解释退后，颜色只表达状态，唯一的「戏剧性」留给免重启补发过程。不是「把每个功能装进圆角卡片」，而是让结构本身说明系统如何工作。

**视觉世界来自产品本身**：CAN 帧、8 字节 `0x331`、上电窗口、总线让位、`stockRx / replayOk / replayFail` 计数。用电气/仪表的秩序，而不是通用的渐变卡片或大数字英雄区。

## 2. Token

### 2.1 颜色 — 一律语义色

代码定义在 `P4CANCompanion/UI/Theme.swift`（上游共享语义）与 `Design/CompanionDesign.swift`（新页面的对比度安全文字色）。不新增自定义品牌色；使用系统蓝作为交互色。系统色随浅色/深色、增强对比度与「降低透明度」自动变化（`color.md › Best practices`）。

| 角色 | 浅色 | 深色 | 测量 / 对比度 |
|---|---|---|---|
| 画布 `p4Background` | `systemGroupedBackground` ≈ `#F2F2F7` | `#000000` | 背景，不承载正文 |
| 卡片表面 `p4Card` | `secondarySystemGroupedBackground` ≈ `#FFFFFF` | `#1C1C1E` | 与画布分层，带 0.5pt 描边（深色）或极轻阴影（浅色） |
| 主文字 | 系统 `label` | 系统 `label` | 黑/白：**21.0:1** 于卡片白；白于 `#1C1C1E` **17.0:1**；黑于分组底 **18.8:1** |
| 次要文字 `nrSecondaryText` | `Color.primary.opacity(0.72)` → 合成 `#474747` on white | → 合成 `#BFBFC0` on card | **9.29:1** 浅 / **9.26:1** 深（§4.3 下方计算） |
| 三级文字 `nrTertiaryText` | `Color.primary.opacity(0.58)` → `#6B6B6B` | → `#A0A0A0` | **5.33:1** / **6.51:1**，满足 11pt 的 4.5:1 |
| 强调 / 选中 | `systemBlue` ≈ `#0088FF` | ≈ `#0091FF` | 仅用于控件、图标、选中态、粗体/大字按钮；白字于蓝 **3.52:1**，满足粗体/大字的 3:1 门槛；不把蓝色用作小号正文 |
| 正常 / 在线 | `systemGreen` | 系统自适应 | 只作点、勾、开关等非文字信号；状态总有文字与符号并存 |
| 注意 / 等待 | `systemOrange` | 系统自适应 | 只作图标/点；旁边有状态文字 |
| 错误 / 停止 | `systemRed` | 系统自适应 | 仅用于破坏性确认与故障图标；正文用主文字色 |
| 中性 | 系统灰 | 系统灰 | 关闭 / 未知；有文本「未知 / 已关闭」 |

**规则**：一个颜色一个含义；颜色永远和文字 / SF Symbol 同时出现（`accessibility.md › Vision`、`color.md › Best practices`）。所有新页面用 `nrSecondaryText`（0.72）代替系统 `secondaryLabel` 的小字默认值，因为它在浅色卡片上合成约 **3.4:1**，低于小号文字的 4.5:1 门槛。`nrTertiaryText` 的下限也经计算（见 §4.3）。

> 设计技能要求「避免硬编码系统颜色值」：这里代码只使用语义 `Color.primary` / `UIColor.system*`；上表 hex 是 Apple HIG `color.md › Specifications` 的参考值，用于对比度计算，不是应用内写死的颜色。新的 0.72 / 0.58 是对系统 `label` 的语义不透明度调整，不是新色相。

### 2.2 字体与层级

全部系统字体、全部 text style、全部 Dynamic Type；不嵌入字体，不手写点数。数字使用等宽数字和圆角设计字体作为「仪表读数」的声音；界面与解释维持 SF Pro 的默认设计。参考 `typography.md › Supporting Dynamic Type`：字体大小和布局必须随系统设置变化。

| 层级 | SwiftUI style | 用途 | 备注 |
|---|---|---|---|
| 页面标题 | `.largeTitle` + `.inlineLarge`（由 `p4RootPage`） | 顶层标签 | 系统导航标题；不复制一份大标题 |
| 车辆名 | `.system(.largeTitle, design: .rounded).weight(.bold)` | 总览主标题 | `lineLimit(2)`、`minimumScaleFactor(0.78)` |
| 区块标题 | `.title3.weight(.semibold)` | `NRSectionHeader` | VoiceOver heading trait |
| 主读数 | `.system(.title2, design: .rounded).weight(.bold)` + `.monospacedDigit()` | 挡位 / 车速 / 扭矩 / 电量 | 单位在常规字号并排；辅助功能字号换到下一行 |
| 正文 / 控件 | `.body` | 行标题、开关标签 | 最小 17pt 默认 |
| 解释 | `.subheadline` / `.footnote` | 描述、后果说明 | 明确可读；不用浅细字重 |
| 元数据 | `.caption` / `.caption2`，最小 11pt | 来源、时间、单位 | 车辆元数据与品牌小标在上限 `.xxxLarge` 停止放大（`typography.md › Supporting Dynamic Type` 允许依据信息重要性调整） |

### 2.3 间距、形状、层级

| Token | 值 | 使用 |
|---|---:|---|
| `NRLayout.pagePadding` | 20 pt | 自定义滚动页左右（Dynamic Type 网格仍由系统内边距兜底） |
| `NRLayout.sectionSpacing` | 28 pt | 顶层区块间 |
| `NRLayout.stackSpacing` | 14 pt | 卡内堆叠 |
| `NRLayout.cardPadding` | 18 pt | `NRCard` |
| `NRLayout.cardRadius` | 24 pt | `NRCard` |
| `NRLayout.maxContentWidth` | 720 pt | iPad / Mac Catalyst 的阅读列；不按设备类型猜宽，按容器宽度（`layout.md › Adaptability`） |
| 控件热区 | ≥ 44×44 pt | `NRQuickToggle`、按钮、`frame(minHeight: 44)`（`accessibility.md › Mobility`） |
| 图标瓦片 | 38 pt 方、10 pt 连续圆角 | 复用上游 `SettingsIcon`；新页面没有第二个图标语言 |

**卡片用法**：内容层是 `secondarySystemGroupedBackground` 的实色卡，不是 Liquid Glass。`materials.md › Liquid Glass` 指出 Liquid Glass 是功能层，不应放进内容层；系统导航栏、标签栏在 iOS 26+ 自动获得原生材质，我们不包一层假玻璃。卡内不再嵌套第二层卡（读数网格、计数网格共用一张卡）。

### 2.4 布局线框

**compact width（iPhone，393–402 pt，竖屏）**

```
┌ 导航：总览                                  [连接/引导] ┐
│ ● 在线 · host                         同步 09:41        │
│ Model Y (Juniper)                                       │
│ BODY + CHASSIS + PARTY · 固件 v3.29.3                   │
│                [车辆图 150pt]                           │
│ ┌──────────┬──────────┬──────────┬──────────┐           │
│ │ 挡位  D  │ 车速  92 │ 扭矩 1.35│ 电量 68% │           │
│ └──────────┴──────────┴──────────┴──────────┘           │
│ [AP 激活] [NOA 激活] [CAN 3/3]                          │
│ ┌ P4can-No-Reboot · TLSSC 免重启     [已就绪] ┐         │
│ │ 解释 + 启用 ─ 前提 ─ 0x331 ─ 补发         │         │
│ │ 车端 0x331 / 补发成功 / 让位              │         │
│ │ [查看免重启与诊断 →]                       │         │
│ └───────────────────────────────────────────┘         │
│ 快捷控制  [NAG 抑制] [自动转向灯]                       │
│ 能源      [电池 68% + 范围 + 健康度]                    │
│ CAN 总线  [CAN1] [CAN2] [CAN3]                          │
└─────────────────────────────────────────────────────────┘
     [总览] [控制] [免重启] [设置]  ← 原生浮动 tab bar
```

**regular width（iPad / Mac Catalyst 窗口，内容列最大 720 pt）**

```
┌ 导航 ─────────────────────────────────────────────┐
│        内容列（居中，最大 720pt）                   │
│  车辆头图 / 仪表条 / 快捷控制按可用宽度自适应       │
│  `LazyVGrid(.adaptive(minimum:))`: 150/126pt        │
│  所有功能保持同一层级；三路 CAN 与读数不隐藏        │
└─────────────────────────────────────────────────────┘
```

- 尺寸判断用 **容器宽度 / `ViewThatFits` / `dynamicTypeSize`**，不用设备型号或方向（`layout.md › Adaptability`）。
- 辅助功能字号下：读数条从 4 列退到 2 列单位换行；`NRBootReplayRail` 从横向 4 步退到纵向列表；总览连接行隐藏 host 与时钟（设置页保留完整），车辆元数据在 `.xxxLarge` 封顶；车辆图从 150pt 降到 96pt。
- `layout.md › Guides and safe areas`：所有可滚动内容位于系统安全区内，底部由 tab bar 的滚动边缘效果覆盖；不手动画底部条。

### 2.5 动效与触觉

- **不加新的装饰性动效**；系统开关、导航转场、下拉刷新、`LiveDot` 的呼吸点（上游已尊重 `accessibilityReduceMotion`）继续使用。
- 状态变化以文本、图标和布局即时反馈；不做数字滚动、不做自动轮播（`loading.md` 的「立即可见 + 少打断」）。
- 触觉只在写操作确认后（`Haptics.success/error/impact`），危险开关请求时用 warning。
- 无无障碍设置依赖色彩或动画单一载体。

## 3. 组件与页面结构

| 组件 | 作用 / 设计意图 |
|---|---|
| `NRCard` | 内容层唯一基础卡；使用上游已调好的 `CardSurface`（浅色轻阴影、深色描边） |
| `NRSectionHeader` | 标题 + 可选数量/解释；VoiceOver heading |
| `NRInstrumentStrip` | 4 个实时读数，一条卡内的细分隔线；空间不足回退 2 列 |
| `NRReadout` | 标题 / 主数值 / 单位 / 解释；单位在辅助功能字号下换行，不截断 |
| `NRInlineBanner` | 离线、Setup、前提缺失等就地反馈；不是 alert（`feedback.md › Best practices`） |
| `NRQuickToggle` | 真实 `Toggle`，44pt 行；图标是装饰，辅助功能字号可省；副标题封顶 `.xxxLarge` 防膨胀 |
| `NRBootReplayRail` | 签名视觉：4 节点横线 / 纵向辅助功能版本；每个节点状态来自 `NoRebootTelemetry`；VoiceOver 一段完整描述 |
| `NRNoRebootPresentation` | 状态文字、SF Symbol、tone、解释的唯一来源，总览与免重启页共用，避免两个页面口径不一致 |
| `NoRebootTelemetry` | 纯模型；新增固件可选字段均可选；缺字段不编造；无 SwiftUI 依赖（可用 macOS 单独测试） |
| `NoRebootHeaderCard` | 开关与状态摘要；开启前 confirmationDialog，写后重新读取 |
| `SafetyGatesView` | 封禁 / TLSSC 恢复前提；每个开启都先警告确认，关闭立即写入 |
| `ControlCenterView` | 搜索首先出现在导航栏抽屉，快捷控制置顶，模块按 Section 分组；`Dynamic Type` 时搜索固定显示（`lists-and-tables.md › Best practices`，`toolbars.md › Best practices`） |
| `SettingsHomeView` | 原生 grouped List + Picker；无 app 外观开关（`dark-mode.md › Best practices`），按任务分组而不是内部字段分组 |
| `ConnectionSettingsView` / `ConnectionAddressForm` | 首次使用与连接错误的就地表单；说明地址格式，保留「连接引导」sheet |

## 4. 实施顺序与复核

### 4.1 先批判计划

初始冲动是「做个更漂亮的卡片仪表盘」：多彩图标、更多渐变、更大的数字。那会适用于任何车辆或 IoT 仪表板。批判后改为：

1. **删掉**与状态无关的装饰：不加大面积渐变、不引入第二品牌色、不做背景动画。
2. **唯一签名**：把 No-Reboot 的补发链路画出来；其他区域保持安静，主色只用于交互。
3. **信息优先级**：状态 → 车辆 → 实时读数 → No-Reboot → 快捷控制 → 能源 → CAN；旧总览是连接卡 + 4 个指标卡 + 仪表入口 + 电池 + TPMS + 快捷条 + CAN + 趋势 + 车辆 + 蓝牙 + OTA + 设备 + 实时活动，一屏全是同权重卡片。新总览把次级入口移走，保留一条可读完的路径。
4. **平台惯例**：标签栏固定 4 项；旧实现会按 S3XY 开关隐藏/显示「蓝牙」标签（`tab-bars.md › Best practices`: “Don't disable or hide tab bar buttons”），现在硬件入口在设置中，标签始终可见。
5. **删掉 app 外观开关**：外观跟随系统（`dark-mode.md › Best practices`: “Avoid offering an app-specific appearance setting.”）。旧 `AppAppearance` 能力留在代码里但不再作为设置暴露，避免用户需要维护两套主题。

### 4.2 可访问性（先行）

| 检查 | 结果 / 实现 |
|---|---|
| 44pt 热区 | 所有自定义按钮行 `frame(minHeight: 44)`；系统行/Toggle 保持系统尺寸；列表行高度随内容增长 |
| Dynamic Type | 所有新视图使用系统 text style；最大号截图 `08–11` 验证：单位换行、2 列读数、纵向 rail、标题不截断；搜索框在辅助功能字号固定显示（旧实现曾出现空白搜索条） |
| VoiceOver | `NRBootReplayRail` 合并成一句「上电补发流程。启用：…，前提：…」；`NRInstrumentStrip` 保留 `NRReadout` 合并标签；图标装饰隐藏；每个 Toggle 有 title/hint；`NRSectionHeader` 有 heading trait |
| 不以颜色单独传达 | StatusChip 是「圆点/符号 + 文字」；rail 每步有节点图标 + 文字 + 数值；错误/等待显示词；CAN tile 同时有 Online 文字、状态词和 RX/TX；颜色只是加强 |
| 对比度 | 主文字 17–21:1；`nrSecondaryText` 9.29:1 / 9.26:1；`nrTertiaryText` 5.33:1 / 6.51:1；系统强调蓝在白底 3.52:1，仅用于粗体/大字/控件符号，不用于小号正文；修复了旧页面里 `secondaryLabel` 小字约 3.3:1 的风险 |
| 动态效果 | 无新增自动动画；`LiveDot` 复用已有 Reduce Motion 分支；`NRBootReplayRail` 为静态信息 |
| 深色模式 | 语义色 + 系统自动升降层级；截图 `07` 验证；没有自定义颜色硬编码 |
| 状态/加载 | 离线显示上次读数 +「离线」说明；未连接时给出地址表单；不支持固件显示原因；写入后真实回读，不用假成功 |
| 键盘/指针（桌面） | 页面只使用系统 Button / Toggle / NavigationLink，tab 栏在 Mac Catalyst 使用系统 `tabSidebar` 模式；没有自定义手势依赖 |

### 4.3 对比度计算（实际值）

按 WCAG 相对亮度计算，使用 HIG `color.md › Specifications` 的参考系统值；对 `Color.primary.opacity(a)` 先与表面合成再比较。表面取卡片白 `#FFFFFF` 与深色卡 `#1C1C1E`（比分组底更严格/代表性）。关键结果：

| 前景 → 背景 | 合成 RGB | 对比度 |
|---|---:|---:|
| primary 1.0 黑 → white | (0,0,0) | **21.00:1** |
| nrSecondaryText 0.72 黑 → white | (71,71,71) | **9.29:1** |
| nrTertiaryText 0.58 黑 → white | (107,107,107) | **5.33:1** |
| primary 1.0 白 → black | (255,255,255) | **21.00:1** |
| nrSecondaryText 0.72 白 → black | (184,184,184) | **10.59:1** |
| nrSecondaryText 0.72 白 → `#1C1C1E` card | (191,191,192) | **9.26:1** |
| nrTertiaryText 0.58 白 → `#1C1C1E` card | (160,160,160) | **6.51:1** |
| systemBlue light `#0088FF` → white | — | **3.52:1**（仅控制符号/粗体按钮文字，门槛 3:1） |
| systemBlue dark `#0091FF` → black | — | **6.49:1** |

计算脚本思路：对每个 sRGB 通道先线性化（`c/255 ≤ 0.04045` 用 `c/12.92`，否则 `((c+0.055)/1.055)^2.4`），再按 `0.2126 / 0.7152 / 0.0722` 加权得 `L`；`ratio = (Lmax+0.05)/(Lmin+0.05)`。数值取两位小数。

### 4.4 再次批判（砍掉什么）

- 砍掉「外观」设置（系统设置已经存在；`dark-mode.md`）。
- 砍掉总览上 2×2 功能卡片入口，控制页拥有它；总览只保留 NAG / 自动转向灯 / No-Reboot 三类即时动作。
- 砍掉 `NRQuickToggle` 在辅助功能字号下的装饰图标；文字与开关足以完成动作。
- 砍掉重复的「连接引导」第二入口（空状态原有两个一模一样的按钮）。
- 没砍的：No-Reboot 四步 rail（它承担产品解释任务，删掉只剩普通开关页）。

### 4.5 复核清单

- [x] compact 宽 393–402pt 正常字号截图；读数条 4 列，无截断。
- [x] 最大 Dynamic Type：连接行、车辆元数据、读数单位、No-Reboot 抬头/rail、搜索框可用；2 列。
- [x] 浅色 / 深色；无 app 外观开关。
- [x] `tab bar` 恒显 4 项；各页可达（设置中含 S3XY、TSL9、日志、Service Mode、抓包）。
- [x] 状态不依赖颜色；VoiceOver 标签/合并；44pt 热区。
- [x] 没有内容层玻璃；让系统导航/标签栏使用 iOS 26 Liquid Glass。
- [x] 写入后回读；确认与取消；离线/不支持/加载空状态有下一步。
- [x] 领域模型不编造字段；可选固件字段缺失时不崩、不误判。
- [x] iPad Pro 11-inch (M5) 竖屏 regular-width 截图（`14-ipad-overview.png`）：顶部标签栏、720pt 居中内容列、读数条与快捷控制层级保持。Mac Catalyst 仍未在此环境验证。
- [ ] 旧深层设置页没有逐页重做（见 [设计评审](DESIGN_REVIEW.md) 的剩余 High 项）。

## 5. 参考文件（实际读过）

- `SKILL.md`（Apple Design Skill：改善模式、五镜）
- `references/hig/designing-for-ios.md` › Best practices
- `references/hig/layout.md` › Visual hierarchy, Adaptability, Guides and safe areas
- `references/hig/accessibility.md` › Vision, Mobility
- `references/hig/typography.md` › Using system fonts, Supporting Dynamic Type
- `references/hig/color.md` › Best practices, System colors, Specifications
- `references/hig/tab-bars.md` › Best practices, Phone (iOS)
- `references/hig/toolbars.md` › Best practices
- `references/hig/lists-and-tables.md` › Best practices
- `references/hig/buttons.md` › Best practices
- `references/hig/loading.md` › Best practices, Showing progress
- `references/hig/feedback.md` › Best practices
- `references/hig/writing.md` › Best practices
- `references/hig/dark-mode.md` › Best practices
- `references/hig/materials.md` › Liquid Glass, Standard materials

## 6. v4.2.0 蓝牙与 Wi-Fi 统一连接

- 顶层标签回到 **4 个**：总览 / 控制 / 免重启 / 设置。蓝牙不是导航目的地，不再占用标签栏。
- **唯一入口是「设置 › 设备连接」**（总览的连接按钮与新加的网络工具栏图标也通向这里）。同屏顺序：链路状态（当前实际承载）→ Wi-Fi 地址 → 蓝牙备用链路 → 访问控制 → 重新连接/引导 → 原版蓝牙车控台（二级兼容入口）。
- 蓝牙段采用系统 Inset Grouped List：状态标题 + 说明文字 + SF Symbol，不用色块/渐变；按钮是原生 List 行（连接/扫描/取消/断开），44pt 最小触达；状态、扫描候选、错误都带文字，不依赖颜色单一载体。
- 文案明确“蓝牙与 Wi-Fi 可以同时连接；两者都在线时优先 Wi-Fi；Wi-Fi 不可用时自动改走蓝牙，恢复后自动切回”。总览状态行只写当前实际承载（`在线 · Wi-Fi · host`、`在线 · Wi-Fi + 蓝牙备用`、`在线 · 蓝牙`），不显示虚假的 “双通道同时传输”。
- 连接页的载入/扫描进度使用系统 `ProgressView`；空/错误态保留下一步动作（取消、扫描、连接、连接引导）。
- 原版 v3.17.1 车控台仍是二级全屏兼容入口（虚拟 S3XY 按键、蓝牙 OTA、仪表台布局等）；其视觉属于原作者，不冒充这套 design system。它从连接页打开，不是标签、不是第二套连接入口。
- 模拟器没有 BLE 硬件时的“本机不支持蓝牙”是 `CBCentralManager` 的真实反馈。已连接状态的 UI 由 DEBUG `P4CAN_BLE_UI_CONNECTED=1` 模拟后做设计复核；网页桥的五标签预览是独立验证。真机蓝牙待验收。
