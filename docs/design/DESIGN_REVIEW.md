## Design review — P4CAN Companion · No-Reboot Edition

> 对象：本次重构后的总览 / 控制 / 免重启 / 设置，以及代码中可验证的共享组件。
> 证据：iPhone 18 Pro 与 iPad Pro 11-inch (M5)、iOS 27.3 模拟器截图（`docs/screenshots/01–14`）；mock 设备数据；源码。**未上实车，未验证真实固件的全部能力组合**。因此“真实设备表现”不在本评审结论内。
> 设计论点：一块安静的车载仪表板；签名是 **TLSSC 免重启的四步补发 rail**，将「启用 → 前提 → 缓存 0x331 → 补发」变成设备真实状态的可视化。

### Summary

**Good**。信息层级、平台惯例、动态字体与对比度均比上游基线更稳；`NRBootReplayRail` 让 No-Reboot 的机制成为一眼能懂、可验证的对象。离 Excellent 还差一次深层详情页的统一和首屏签名露出度的微调——见下面的 High 项。

### Critical

无 Critical 级发现。44pt 热区、Dynamic Type、颜色不能作为唯一信息载体、浅/深色、离线/空/错误态与写入确认均有实现与截图或代码证据。

### Improvements

#### [High] 深层功能设置页仍沿用旧的视觉语言与弱对比小字

- **What**：`Features/Features/FeatureDetailView.swift`、`Features/System/DiagnosticsView.swift` 等由上游继承的深层页面仍使用旧的 `P4ListStyle`、卡片/图标节奏和系统 `.secondary` 文字；浅色卡片上的 secondaryLabel 合成约 3.4:1，低于 11–15pt 文字的 4.5:1。用户从新控制页点入任意功能后，视觉连续性中断。
- **Why**：`accessibility.md › Vision` 要求文本至少 4.5:1 并指出系统色会随设置自适应，但不会修正把 secondaryLabel 当小号正文的用法；`layout.md › Visual hierarchy` 要求同一层级持续使用同一套排序与分组。
- **Fix**：下一轮为 `FeatureDetailView` / `DiagnosticsView` 等页面引入 `nrSecondaryText`、`NRSectionHeader` 与 `NRCard` 的三个层级；把旧的 2 列入口彻底移除；用同一 iPhone 18 Pro 截图脚本覆盖每个入口并复测对比度。本次不把它伪装成已完成。

#### [High] 首屏只露出 No-Reboot 签名卡的上沿

- **What**：正常字号 402pt 竖屏下，导航 + 连接行 + 车名 + 150pt 车图 + 读数条 + 状态胶囊占满首屏，`OverviewNoRebootCard` 在 874pt 屏幕中只露出上沿；用户需要滚动才能看到 rail，而这是本版唯一签名。
- **Why**：`layout.md › Visual hierarchy` 要求最重要的内容处于阅读顺序的前部；`designing-for-ios.md › Best practices` 要求限制首屏控件数量，让主要任务优先。
- **Fix**（未在本次实现）：把 rail 压成状态带里的一行 4 点版本（首屏可见，点开进入免重启页）；或将车图在 402pt 宽度降到 110pt、把区块间距 28pt 收到 20pt。两者都要保留普通用户一眼读到的 4 个实时值。

#### [Medium] 最大动态字体下，快捷控制行非常高

- **What**：`accessibility-extra-extra-extra-large` 下 NAG / 自动转向灯的标题约为 53pt，单行标题会折成两行，副标题封顶在 xxxLarge 但标题 + 开关仍占近半屏（见 `10-large-text-controls.png`）。可操作、不截断，但一次只能看到一个快捷项。
- **Why**：`typography.md › Supporting Dynamic Type` 要求布局随字号调整；`layout.md › Layout` 的视觉层级要优先主要任务，同时不阻止用户完成任务。
- **Fix**：最大字号下把“快捷控制”改为标准 `Toggle` 的紧凑两列/单列布局，或只在 `.accessibility` 大小折叠副标题；保留标题完整，不压小字号。
- **标签**：Medium。

#### [Low] 上电窗口状态在旧固件上不可判断时的措辞

- **What**：`NoRebootTelemetry.phase` 在字段 `windowActive` 缺失时会落到 `ready`；页面显示“已就绪 / 下次上电…”。这不会误导当前计数，但用户不能知道此刻是否正在补发。
- **Why**：`writing.md › Best practices` 要求文案说清楚“现在能知道什么、下一步是什么”；`feedback.md › Best practices` 指出反馈应贴近它所描述的对象。
- **Fix**：若固件没有 `windowActive`，把 chip 文案改成“已启用 / 由设备判断窗口”，并保留诊断计数，避免暗示已经观察到一个实时窗口。
- **标签**：Low。

### Craft notes

- **论点成立**：No-Reboot 的补发机制不是宣传语，而是产品最独有的真实流程。rail 来自 `eapNr` 的 `enabled / prereq / cacheValid / replayOk` 等字段；没有虚构的错误率或假图表。`NRNoRebootPresentation` 把状态文字与解释集中到一处，总览与免重启页不会各说各话。
- **克制**：新总览从旧的 14 个同权重区块收束为连接 → 车辆 → 仪表条 → 驾驶状态 → 免重启 → 快捷 → 能源 → CAN。次级入口移到控制/设置；没有新增品牌色，没有渐变英雄图，没有内容层 Liquid Glass；唯一的彩色块是电池条（并有数值）。
- **字体有等级但不喧闹**：圆角数字只用于“读数”，正文/标题用 SF Pro 默认设计；等宽数字只在计数与帧数据。`P4can-No-Reboot` 与车辆拓扑/固件这类元数据的缩放上限为 `.xxxLarge`，把最大 Dynamic Type 的空间留给标题、主数值与操作。
- **仍有模板风险的地方**：一张卡 + 4 个读数的形状本身并不独特；独特性依赖 rail 与“真实设备计数”的细节。若 rail 被埋到滚动下方，模板感会回来——这正是上面第二条 High 项的严重性来源。
- **删掉的东西**：app 外观开关、重复的引导按钮、隐藏或按状态增减的蓝牙标签、总览上的功能卡片网格。这些删减比新增装饰更能改善这个版本。

### What works

- **稳定标签栏**：四项 总览 / 控制 / 免重启 / 设置 始终可见；硬件入口（S3XY、TSL9）在设置中；不再根据 S3XY 开关隐藏整枚标签。这直接回应 `tab-bars.md › Best practices` 的 “Don't disable or hide tab bar buttons”。
- **状态 + 操作放在一起**：No-Reboot 卡片把开关、前提、计数和「查看诊断」放在同一个阅读块；开启前确认，写后读回；这符合 `feedback.md › Best practices` 的「状态反馈贴近对象」。
- **用原生组件替代手搓**：设置中的语言、刷新间隔使用 `Picker`，系统列表分组、导航抽屉搜索、confirmation dialog、Toggle 均保留系统行为；工具条只放一个连接引导图标和主操作，避免拥挤（`toolbars.md › Best practices`）。
- **空状态有下一步**：未连接时直接给地址表单、格式提示与连接按钮；不再先显示满屏 `—` 或模拟数据。文案遵循 `writing.md › Best practices` 的“说清楚发生了什么、如何修正”。
- **可访问性的硬支撑**：`NRReadout` 在辅助功能字号下让单位换行，`NRInstrumentStrip` 回退 2 列，`NRBootReplayRail` 回退纵向，`NRQuickToggle` 省略装饰图标；这些不是“等比例放大”，而是按内容重要性重排（`typography.md › Supporting Dynamic Type`）。
- **颜色不单独传达状态**：`NRGateReadout` 的勾选图标 + “已开启” + 解释；rail 每一步有 symbol、标题、数值；`NRCANBusTile` 有 “在线 / 未在线” 文本 + 状态词。符合 `accessibility.md › Vision` 的 “Convey information with more than color alone.”。
- **深色模式**：没有自定义颜色，截图 `07-dark-overview.png` 视觉层级与浅色一致；这也符合 `dark-mode.md › Best practices` 的 “Avoid offering an app-specific appearance setting.”（该设置已从主设置路径移除）。

### Platform notes

- **iOS / iPadOS**：需要 iOS 17+；iOS 26/27 的系统导航栏、标签栏自动使用 Liquid Glass，内容层保持实色、不使用 `ultraThinMaterial` 伪造玻璃。iPad Pro 11-inch (M5) 竖屏截图（`14-ipad-overview.png`）确认：标签栏移到顶部、720pt 内容列居中、readout 条和快捷控制仍保持相同层级。**Mac Catalyst 仍未截图验证**；iPad 横屏与 Split View 也需下一轮补测。
- **iPhone 竖屏为主**：主界面只支持竖屏；全屏码表仍支持横屏（保留上游 `ClusterHostingController` 的方向覆盖）。最小热区 44pt 在 iPhone 上验证；无鼠标悬停依赖。
- **Bluetooth 与 TSL9**：S3XY 页面从设置以全屏 sheet 打开（它自身已有 `NavigationStack`，嵌套 push 会形成双层导航）；TSL9 仍是只读。蓝牙标签不再作为顶层导航，避免它与「免重启」的标签数量竞争。
- **iPhone Duo / 折叠屏**：本次没有 Duo 模拟器验证，也未针对折叠处/侧边栏做专门规则；使用系统 `TabBarController` 和 `NavigationStack` 以默认方式适配，不声称已验证。
- **网络与隐私**：设备 HTTP 走局域网，默认 `192.168.4.1`；连接密码只存系统钥匙串。截图来自本机 mock；应用没有引入第三方分析或云端服务。
- **无障碍测试**：已完成模拟器最大动态字体的视觉验证与模型级回归；VoiceOver 的实际朗读顺序、Switch Control、键盘全键盘访问尚未在本环境人工逐项走查，需作为下一次真机验收。

---

## addendum — v4.2.0 unified Wi-Fi / Bluetooth connection

范围：4 标签架构下的「设备连接」统一页、蓝牙备用链路、Wi-Fi 优先/蓝牙兜底决策与总览状态行；原版蓝牙车控台只作为二级兼容入口。评分：**Good**（统一样式部分；原版页面不属于本设计系统）。

- **What works**：删除了 v4.1.0 的第五个「蓝牙」标签，连接入口回到「设置 › 设备连接」；同页以系统 Inset Grouped List 呈现当前承载、Wi-Fi 地址、蓝牙备用段、访问控制。没有另起炉灶的 Hub 或双导航。
- **What works**：界面明确区分“链路已连接”和“当前承载”。总览只显示实际承载（Wi-Fi / Wi-Fi + 蓝牙备用 / 蓝牙），不暗示两条链路同时发请求。连接段底部的说明直接对应其下 `P4APIClient` 的真实行为：同时在线时优先 Wi-Fi，Wi-Fi 传输失败自动改走蓝牙，恢复后切回。
- **Craft note**：状态使用文字 + SF Symbol，按钮是系统原生列表行，扫描进度/空态/错误态都有下一步动作；扫描结果展示 RRSI/名称/标识，走 `@ObservedObject` 的真实状态，不伪造设备。Dynamic Type 下说明文字可多行。
- **Improvement [Medium]**：模拟器只有 unsupported BLE 状态。已连接 UI 是 DEBUG `P4CAN_BLE_UI_CONNECTED=1` 的状态模拟；Wi-Fi 优先/兜底由 DEBUG transport mock 验证，均不是射频验证。真机仍应检查配对、连接超时、扫描列表、断连重试的 VoiceOver 顺序。见 [VERIFICATION.md](../VERIFICATION.md)。
- **Improvement [Medium]**：`downloadData` / `uploadFirmware` 还没有原生 BLE 路径，UI 目前只在线上说明与原版二级入口中提供 BLE OTA；如果未来要在纯蓝牙下完整“无 Wi-Fi”，这两条应统一进策略层。
- **Craft note**：原版 v3.17.1 的二维码控制台仍是二级全屏入口，自带五标签与主题色；原生连接页已明确标注“原版蓝牙车控台 / 蓝牙专属功能”，不把它冒充本次设计的一部分。其签名页面远程更新仍未移植（卡片会显示界面已是最新）。
- **Platform notes**：`autoConnectIfNeeded` 只在曾成功连接过一台设备时自动扫描，首次使用由连接页显式触发扫描/权限；这样不会因为启动 App 误弹权限。iOS 无法取 MAC，UI 里的设备地址是 `CBPeripheral.identifier` UUID。
