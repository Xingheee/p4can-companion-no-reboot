import SwiftUI

// MARK: - 科技样式共用

/// 冷色体系：冰蓝 → 紫 → 品红随车速推进。
enum TechTone {
    static let void = Color(red: 0.008, green: 0.014, blue: 0.032)
    static let ice = Color(red: 0.72, green: 0.94, blue: 1)
    static let cyan = Color(red: 0.05, green: 0.80, blue: 1)
    static let regen = Color(red: 0.20, green: 1, blue: 0.72)

    /// 0 冰蓝，0.5 紫，1 品红。
    static func heat(_ p: Double) -> Color {
        let stops: [(Double, Double, Double)] = [(0.05, 0.80, 1), (0.46, 0.38, 1), (1, 0.20, 0.58)]
        let x = min(max(p, 0), 1) * 2
        let i = min(Int(x), 1), f = x - Double(i)
        let a = stops[i], b = stops[i + 1]
        return Color(red: a.0 + (b.0 - a.0) * f, green: a.1 + (b.1 - a.1) * f, blue: a.2 + (b.2 - a.2) * f)
    }
}

/// 逐帧平滑：车速信号 4 Hz，画面 60 Hz，中间插值；相位对速度积分，变速时不跳动。
final class TechMotion {
    private(set) var time = 0.0
    private(set) var speed = 0.0
    private(set) var g = 0.0
    private(set) var launch = 0.0
    /// 行驶相位：带方向，倒挡为负。
    private(set) var travel = 0.0
    private var lastDate: Date?

    func step(to date: Date, ctx: ClusterSkinContext, reduceMotion: Bool) {
        let dt = min(max(date.timeIntervalSince(lastDate ?? date), 0), 0.1)
        lastDate = date
        speed += (ctx.speed - speed) * min(1, dt / 0.18)
        g += (ctx.accelG - g) * min(1, dt / 0.25)
        launch += (ctx.launch - launch) * min(1, dt / (ctx.launch > launch ? 0.12 : 0.9))
        guard !reduceMotion else { return }
        time += dt
        travel += (ctx.reading.gear.value == "R" ? -1 : 1) * speed / 100 * dt
    }
}

private extension GraphicsContext {
    /// 发光线：宽淡 + 细亮叠加，比 blur 滤镜省。
    func glow(_ path: Path, _ color: Color, width: CGFloat, alpha: Double = 1, spread: CGFloat = 7, cap: CGLineCap = .round) {
        stroke(path, with: .color(color.opacity(alpha * 0.10)), style: StrokeStyle(lineWidth: width + spread, lineCap: cap))
        stroke(path, with: .color(color.opacity(alpha * 0.25)), style: StrokeStyle(lineWidth: width + spread * 0.4, lineCap: cap))
        stroke(path, with: .color(color.opacity(alpha)), style: StrokeStyle(lineWidth: width, lineCap: cap))
    }
}

private func arc(_ c: CGPoint, _ r: CGFloat, _ from: Double, _ to: Double) -> Path {
    var p = Path()
    p.addArc(center: c, radius: r, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
    return p
}

private func polar(_ c: CGPoint, _ r: CGFloat, _ degrees: Double) -> CGPoint {
    CGPoint(x: c.x + cos(degrees * .pi / 180) * r, y: c.y + sin(degrees * .pi / 180) * r)
}

/// 全屏画布 + 前景：两层用同一套坐标（含安全区），前景才能对准画布里的圆心。
private struct TechStage<Foreground: View>: View {
    let ctx: ClusterSkinContext
    let draw: (inout GraphicsContext, CGSize, TechMotion) -> Void
    @ViewBuilder let foreground: (CGSize) -> Foreground
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion = TechMotion()

    var body: some View {
        GeometryReader { geo in
            ZStack {
                TimelineView(.animation(minimumInterval: ProcessInfo.processInfo.isLowPowerModeEnabled ? 1.0 / 30 : 1.0 / 60)) { tl in
                    Canvas(opaque: true, rendersAsynchronously: true) { g, size in
                        motion.step(to: tl.date, ctx: ctx, reduceMotion: reduceMotion)
                        g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(TechTone.void))
                        draw(&g, size, motion)
                    }
                }
                foreground(geo.size)
            }
        }
        .ignoresSafeArea()
    }
}

/// 大号车速：宽体细字，冰蓝渐变加辉光。
private struct TechSpeed: View {
    let ctx: ClusterSkinContext
    let size: CGFloat
    var tint: Color = TechTone.cyan

    var body: some View {
        VStack(spacing: size * 0.02) {
            Text(ctx.speedText)
                .font(.system(size: size, weight: .light).width(.expanded))
                .monospacedDigit()
                .kerning(-size * 0.04)
                .foregroundStyle(LinearGradient(colors: [.white, TechTone.ice], startPoint: .top, endPoint: .bottom))
                .shadow(color: tint.opacity(0.75), radius: size * 0.12)
                .lineLimit(1).minimumScaleFactor(0.5)
            HStack(spacing: 8) {
                Text("KM/H").font(.system(size: max(11, size * 0.11), weight: .semibold).width(.expanded)).kerning(3)
                    .foregroundStyle(TechTone.ice.opacity(0.6))
                SkinOriginBadge(origin: ctx.reading.speedKph.origin)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// 挡位：当前挡位亮起并带下划光条。
private struct TechGear: View {
    let gear: String?
    var size: CGFloat = 20

    var body: some View {
        HStack(spacing: size * 0.8) {
            ForEach(["P", "R", "N", "D"], id: \.self) { g in
                let on = g == gear
                let color = g == "R" ? Color.p4Warn : TechTone.cyan
                Text(g)
                    .font(.system(size: size, weight: on ? .bold : .regular).width(.expanded))
                    .foregroundStyle(on ? .white : .white.opacity(0.3))
                    .shadow(color: on ? color : .clear, radius: 8)
                    .overlay(alignment: .bottom) {
                        if on { Capsule().fill(color).frame(height: 2).shadow(color: color, radius: 4).offset(y: 5) }
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("挡位 ", "Gear ") + (gear ?? L10n.t("无数据", "no data")))
    }
}

/// 数据读数：小标题 + 宽体数值。
private struct TechStat: View {
    let title: String
    let value: String
    var unit = ""
    var size: CGFloat = 24
    var align: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: align, spacing: 3) {
            Text(title).font(.system(size: 11, weight: .semibold)).kerning(1.5).foregroundStyle(TechTone.cyan.opacity(0.75))
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(size: size, weight: .regular).width(.expanded)).monospacedDigit()
                    .foregroundStyle(value == "--" ? .white.opacity(0.35) : .white)
                if !unit.isEmpty { Text(unit).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.5)) }
            }
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// AP / NOA 状态：切角描边框，激活时填充发光。
private struct TechAssist: View {
    let title: String
    let on: Bool?

    var body: some View {
        let active = on == true
        Text(title)
            .font(.system(size: 12, weight: .bold).width(.expanded))
            .foregroundStyle(active ? TechTone.void : .white.opacity(0.4))
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background {
                let shape = CutCorner(cut: 6)
                if active { shape.fill(TechTone.cyan).shadow(color: TechTone.cyan.opacity(0.8), radius: 8) }
                else { shape.stroke(.white.opacity(0.2), lineWidth: 1) }
            }
            .accessibilityLabel(title + " " + (active ? L10n.t("已激活", "on") : L10n.t("未激活", "off")))
    }
}

private struct CutCorner: Shape {
    let cut: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addLines([CGPoint(x: r.minX + cut, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY - cut),
                    CGPoint(x: r.maxX - cut, y: r.maxY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY + cut)])
        p.closeSubpath()
        return p
    }
}

private func torqueText(_ ctx: ClusterSkinContext) -> String {
    ctx.reading.torqueNm.value.map { String(format: "%.1f", abs($0) < 0.05 ? 0 : $0) } ?? "--"
}

private func gText(_ g: Double) -> String { String(format: "%+.2f", abs(g) < 0.005 ? 0 : g) }

// MARK: - 全息座舱

/// 多层同心光环：外圈刻度随车速逐格点亮，内圈断续弧线反向旋转（转速随车速），
/// 指示头拖出扇形尾光；左侧弧为电量，右侧弧为加速度（上加速、下回收）。
struct HoloSkin: View {
    let ctx: ClusterSkinContext

    private func center(_ s: CGSize) -> CGPoint { CGPoint(x: s.width / 2, y: s.height * (ctx.landscape ? 0.54 : 0.40)) }
    private func radius(_ s: CGSize) -> CGFloat { ctx.landscape ? s.height * 0.43 : s.width * 0.43 }

    var body: some View {
        TechStage(ctx: ctx, draw: draw) { size in
            let c = center(size), r = radius(size)
            let side = (size.width - ctx.size.width) / 2 + ctx.inset
            ZStack {
                TechSpeed(ctx: ctx, size: r * 0.56, tint: TechTone.heat(ctx.speed / 200))
                    .frame(width: r * 1.24)
                    .position(x: c.x, y: c.y - r * 0.04)
                TechGear(gear: ctx.reading.gear.value, size: max(16, r * 0.11))
                    .position(x: c.x, y: c.y + r * 0.78)
                if ctx.landscape {
                    VStack(alignment: .leading, spacing: 16) {
                        TechStat(title: L10n.t("电量", "BATTERY"), value: SkinText.pct(ctx.reading.socPct), unit: "%", size: 30)
                        TechStat(title: L10n.t("续航", "RANGE"), value: SkinText.km(ctx.reading.rangeKm), unit: "km")
                        TechStat(title: L10n.t("车外", "OUTSIDE"), value: SkinText.temp(ctx.reading.outsideC), unit: "°C", size: 18)
                    }
                    .frame(width: size.width - side * 2, alignment: .leading)
                    .position(x: size.width / 2, y: c.y)
                    VStack(alignment: .trailing, spacing: 16) {
                        TechStat(title: L10n.t("加速度", "ACCEL"), value: gText(ctx.accelG), unit: "g", size: 30, align: .trailing)
                        TechStat(title: L10n.t("扭矩", "TORQUE"), value: torqueText(ctx), unit: "N·m", align: .trailing)
                        HStack(spacing: 8) { TechAssist(title: "AP", on: ctx.reading.apActive.value); TechAssist(title: "NOA", on: ctx.reading.noaActive.value) }
                    }
                    .frame(width: size.width - side * 2, alignment: .trailing)
                    .position(x: size.width / 2, y: c.y)
                } else {
                    VStack(spacing: 26) {
                        HStack(spacing: 10) { TechAssist(title: "AP", on: ctx.reading.apActive.value); TechAssist(title: "NOA", on: ctx.reading.noaActive.value) }
                        HStack(alignment: .top) {
                            TechStat(title: L10n.t("电量", "BATTERY"), value: SkinText.pct(ctx.reading.socPct), unit: "%", size: 28)
                            Spacer()
                            TechStat(title: L10n.t("续航", "RANGE"), value: SkinText.km(ctx.reading.rangeKm), unit: "km", size: 28, align: .center)
                            Spacer()
                            TechStat(title: L10n.t("加速度", "ACCEL"), value: gText(ctx.accelG), unit: "g", size: 28, align: .trailing)
                        }
                    }
                    .padding(.horizontal, ctx.inset + 8)
                    .position(x: size.width / 2, y: c.y + r * 1.75)
                }
            }
        }
    }

    private func draw(_ base: inout GraphicsContext, size: CGSize, m: TechMotion) {
        let c = center(size), r = radius(size)
        let p = min(m.speed / 240, 1)
        let hot = TechTone.heat(m.speed / 200)

        // 底光
        base.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
            Gradient(colors: [hot.opacity(0.20 + 0.15 * m.launch), Color(red: 0.02, green: 0.07, blue: 0.16).opacity(0.7), .clear]),
            center: c, startRadius: 0, endRadius: max(size.width, size.height) * 0.6))
        // 点阵
        var dots = Path()
        let step: CGFloat = 26
        for x in stride(from: (size.width / 2).truncatingRemainder(dividingBy: step), to: size.width, by: step) {
            for y in stride(from: c.y.truncatingRemainder(dividingBy: step), to: size.height, by: step) {
                if hypot(x - c.x, y - c.y) > r * 1.06 { dots.addRect(CGRect(x: x - 0.6, y: y - 0.6, width: 1.2, height: 1.2)) }
            }
        }
        base.fill(dots, with: .color(TechTone.ice.opacity(0.16)))

        var g = base
        g.blendMode = .plusLighter
        let start = 135.0, sweep = 270.0, head = start + sweep * p

        // 指示头后的扇形尾光
        let tail = min(80, sweep * p)
        for i in 0..<20 where tail > 1 {
            let a0 = head - tail * Double(i + 1) / 20, a1 = head - tail * Double(i) / 20
            var wedge = arc(c, r * 0.90, a0, a1)
            wedge.addArc(center: c, radius: r * 0.66, startAngle: .degrees(a1), endAngle: .degrees(a0), clockwise: true)
            wedge.closeSubpath()
            g.fill(wedge, with: .color(hot.opacity(0.42 * pow(1 - Double(i) / 20, 2))))
        }

        // 外圈刻度
        let ticks = 135
        for i in 0...ticks {
            let f = Double(i) / Double(ticks), a = start + sweep * f
            let major = i % 9 == 0, lit = f <= p && p > 0.002
            var tick = Path()
            tick.move(to: polar(c, r * (major ? 0.90 : 0.935), a))
            tick.addLine(to: polar(c, r, a))
            if lit {
                g.glow(tick, TechTone.heat(f * 1.2), width: major ? 2.6 : 1.8, alpha: 0.95, spread: 6, cap: .butt)
            } else {
                g.stroke(tick, with: .color(TechTone.ice.opacity(major ? 0.45 : 0.16)), lineWidth: major ? 1.6 : 1)
            }
        }
        for v in stride(from: 0, through: 240, by: 40) {
            base.draw(Text("\(v)").font(.system(size: max(9, r * 0.058), weight: .medium).width(.expanded))
                .foregroundColor(TechTone.ice.opacity(Double(v) <= m.speed ? 0.95 : 0.45)),
                      at: polar(c, r * 0.81, start + sweep * Double(v) / 240))
        }

        // 细环与反向旋转的断续弧
        g.stroke(arc(c, r * 1.035, start, start + sweep), with: .color(TechTone.cyan.opacity(0.35)), lineWidth: 0.8)
        g.stroke(arc(c, r * 0.66, 0, 360), with: .color(TechTone.cyan.opacity(0.22)), lineWidth: 0.8)
        let spinA = m.time * 14 + m.travel * 160, spinB = -(m.time * 9 + m.travel * 240)
        for k in 0..<3 {
            let a = spinA + Double(k) * 120
            g.glow(arc(c, r * 0.695, a, a + 46), TechTone.cyan, width: 1.6, alpha: 0.75)
        }
        for k in 0..<6 {
            let a = spinB + Double(k) * 60
            g.stroke(arc(c, r * 0.63, a, a + 22), with: .color(hot.opacity(0.7)), style: StrokeStyle(lineWidth: 3.5, lineCap: .butt))
        }
        g.stroke(arc(c, r * 0.725, 0, 360), with: .color(TechTone.ice.opacity(0.25)),
                 style: StrokeStyle(lineWidth: 3, dash: [1, 5], dashPhase: -spinA * 0.4))

        // 指示头
        var needle = Path()
        needle.move(to: polar(c, r * 0.66, head)); needle.addLine(to: polar(c, r * 1.05, head))
        g.glow(needle, .white, width: 2.2, spread: 12)
        let tip = polar(c, r * 1.05, head)
        g.fill(Path(ellipseIn: CGRect(x: tip.x - 16, y: tip.y - 16, width: 32, height: 32)), with: .radialGradient(
            Gradient(colors: [hot.opacity(0.9), .clear]), center: tip, startRadius: 0, endRadius: 16))

        guard ctx.landscape else { return }
        // 左弧：电量；右弧：加速度
        let soc = (ctx.reading.socPct.value ?? 0) / 100
        for i in 0..<28 {
            // i = 0 在最下方
            let a = 148 + 64 * (Double(i) + 0.5) / 28
            let active = (Double(i) + 0.5) / 28 <= soc
            let color = active ? (soc < 0.2 ? Color.p4Err : TechTone.cyan) : TechTone.ice
            g.stroke(arc(c, r * 1.17, a - 0.8, a + 0.8), with: .color(color.opacity(active ? 0.95 : 0.14)),
                     style: StrokeStyle(lineWidth: r * 0.05))
        }
        let accel = min(max(m.g, -1), 1)
        for i in -14..<14 {
            let mid = Double(i) + 0.5
            let a = -mid * 64 / 28
            let active = mid > 0 ? mid / 14 <= accel : -mid / 14 <= -accel
            let color = mid > 0 ? TechTone.heat(mid / 14) : TechTone.regen
            g.stroke(arc(c, r * 1.17, a - 0.8, a + 0.8), with: .color((active ? color : TechTone.ice).opacity(active ? 0.95 : 0.14)),
                     style: StrokeStyle(lineWidth: r * 0.05))
        }
        for s in [-1.0, 1.0] {
            g.stroke(arc(c, r * 1.225, s < 0 ? 148 : -32, s < 0 ? 212 : 32), with: .color(TechTone.cyan.opacity(0.4)), lineWidth: 0.8)
            // 引线：从侧弧伸向读数
            var lead = Path()
            lead.move(to: CGPoint(x: c.x + s * r * 1.235, y: c.y))
            lead.addLine(to: CGPoint(x: c.x + s * r * 1.32, y: c.y))
            g.glow(lead, TechTone.cyan, width: 1.2, alpha: 0.8)
        }
    }
}

// MARK: - 风洞

/// 用户自己的车停在风洞里：气流线沿车身轮廓绕过，流速跟随车速，越快越亮越热，车尾出现湍流；倒挡时气流反向。
struct WindTunnelSkin: View {
    let ctx: ClusterSkinContext

    /// 车身在画布中的位置：侧视图宽高比约 2.9，底边贴地。
    private func car(_ s: CGSize) -> CGRect {
        let w = ctx.landscape ? min(s.width * 0.46, s.height * 1.15) : s.width * 0.80
        let h = w / 2.9
        let ground = s.height * (ctx.landscape ? 0.83 : 0.62)
        return CGRect(x: s.width / 2 - w / 2, y: ground - h, width: w, height: h)
    }

    var body: some View {
        TechStage(ctx: ctx, draw: draw) { size in
            let car = car(size)
            let side = (size.width - ctx.size.width) / 2 + ctx.inset
            ZStack {
                VehicleHeroImage(appearance: ctx.vehicle, angle: .side)
                    .equatable()
                    .frame(width: car.width, height: car.height)
                    // 车图底部两端残留浅色地面，深色背景上会发白
                    .mask {
                        VStack(spacing: 0) {
                            Rectangle()
                            Rectangle().frame(height: car.height * 0.14).padding(.horizontal, car.width * 0.085)
                        }
                    }
                    .position(x: car.midX, y: car.midY + car.height * 0.06)
                TechSpeed(ctx: ctx, size: ctx.landscape ? size.height * 0.25 : size.width * 0.27, tint: TechTone.heat(ctx.speed / 200))
                    .position(x: size.width / 2, y: ctx.landscape ? size.height * 0.27 : size.height * 0.25)
                if ctx.landscape {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 14) {
                            TechGear(gear: ctx.reading.gear.value, size: 20).padding(.bottom, 8)
                            HStack(spacing: 8) { TechAssist(title: "AP", on: ctx.reading.apActive.value); TechAssist(title: "NOA", on: ctx.reading.noaActive.value) }
                        }
                        Spacer()
                        HStack(spacing: 26) {
                            TechStat(title: L10n.t("电量", "BATTERY"), value: SkinText.pct(ctx.reading.socPct), unit: "%", align: .trailing)
                            TechStat(title: L10n.t("续航", "RANGE"), value: SkinText.km(ctx.reading.rangeKm), unit: "km", align: .trailing)
                        }
                    }
                    .frame(width: size.width - side * 2)
                    .position(x: size.width / 2, y: size.height * 0.23)
                    TechStat(title: L10n.t("加速度", "ACCEL"), value: gText(ctx.accelG), unit: "g")
                        .frame(width: size.width - side * 2, alignment: .leading)
                        .position(x: size.width / 2, y: size.height * 0.90)
                    TechStat(title: L10n.t("扭矩", "TORQUE"), value: torqueText(ctx), unit: "N·m", align: .trailing)
                        .frame(width: size.width - side * 2, alignment: .trailing)
                        .position(x: size.width / 2, y: size.height * 0.90)
                } else {
                    VStack(spacing: 30) {
                        TechGear(gear: ctx.reading.gear.value, size: 24)
                        HStack(spacing: 10) { TechAssist(title: "AP", on: ctx.reading.apActive.value); TechAssist(title: "NOA", on: ctx.reading.noaActive.value) }
                        HStack(alignment: .top) {
                            TechStat(title: L10n.t("电量", "BATTERY"), value: SkinText.pct(ctx.reading.socPct), unit: "%", size: 28)
                            Spacer()
                            TechStat(title: L10n.t("续航", "RANGE"), value: SkinText.km(ctx.reading.rangeKm), unit: "km", size: 28, align: .center)
                            Spacer()
                            TechStat(title: L10n.t("加速度", "ACCEL"), value: gText(ctx.accelG), unit: "g", size: 28, align: .trailing)
                        }
                    }
                    .padding(.horizontal, ctx.inset + 8)
                    .position(x: size.width / 2, y: size.height * 0.80)
                }
            }
        }
    }

    /// 车身顶部轮廓高度（0…1，相对车高），x 为 -1（车头）…1（车尾）。
    private func profile(_ x: Double) -> Double {
        let cabin = 0.43 * exp(-pow((x - 0.10) / 0.46, 2) * 1.3)
        let body = 0.54 / (1 + exp((abs(x) - 0.98) * 14))
        return cabin + body
    }

    private func draw(_ base: inout GraphicsContext, size: CGSize, m: TechMotion) {
        let car = car(size)
        let ground = car.maxY
        let energy = min(m.speed / 160, 1)
        let hot = TechTone.heat(m.speed / 200)

        // 风洞壁：背光与竖向光带
        base.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
            Gradient(colors: [hot.opacity(0.26 + 0.14 * energy), Color(red: 0.02, green: 0.06, blue: 0.14).opacity(0.8), .clear]),
            center: CGPoint(x: car.midX, y: car.midY), startRadius: 0, endRadius: max(size.width, size.height) * 0.55))

        // 地面：反光与透视线
        base.fill(Path(CGRect(x: 0, y: ground - 2, width: size.width, height: size.height - ground + 2)), with: .linearGradient(
            Gradient(colors: [hot.opacity(0.30), TechTone.void]), startPoint: CGPoint(x: 0, y: ground), endPoint: CGPoint(x: 0, y: ground + car.height * 1.1)))
        var g = base
        g.blendMode = .plusLighter
        var floor = Path()
        let depth = size.height - ground
        for i in -14...14 {
            floor.move(to: CGPoint(x: size.width / 2 + CGFloat(i) * size.width * 0.06, y: ground))
            floor.addLine(to: CGPoint(x: size.width / 2 + CGFloat(i) * size.width * 0.14, y: ground + depth))
        }
        for k in 1...5 { let y = ground + depth * pow(CGFloat(k) / 5, 1.8); floor.move(to: CGPoint(x: 0, y: y)); floor.addLine(to: CGPoint(x: size.width, y: y)) }
        g.stroke(floor, with: .linearGradient(Gradient(colors: [hot.opacity(0.30), .clear]),
                                              startPoint: CGPoint(x: 0, y: ground), endPoint: CGPoint(x: 0, y: size.height)), lineWidth: 0.8)
        var horizon = Path()
        horizon.move(to: CGPoint(x: 0, y: ground)); horizon.addLine(to: CGPoint(x: size.width, y: ground))
        g.stroke(horizon, with: .linearGradient(Gradient(colors: [.clear, TechTone.ice.opacity(0.9), .clear]),
                                                startPoint: CGPoint(x: 0, y: ground), endPoint: CGPoint(x: size.width, y: ground)), lineWidth: 1.4)

        // 气流：每条线由亮度分级的短段组成，同级合并绘制。
        let lines = 24, samples = 90, levels = 8
        var bins = [Path](repeating: Path(), count: levels)
        let half = car.width / 2
        for i in 0..<lines {
            // 离地高度（车高倍数）：靠近车身处更密。
            let h0 = 0.06 + pow(Double(i) / Double(lines - 1), 1.5) * 2.1
            let phase = m.travel * (3.4 + 0.5 * sin(Double(i) * 2.1)) + m.time * 0.10 + Double(i) * 0.377
            var last: CGPoint?
            for s in 0...samples {
                let px = size.width * CGFloat(s) / CGFloat(samples)
                let x = Double((px - car.midX) / half)
                // 抬升：紧贴车身的线被推到轮廓之上，越高影响越小。
                let lifted = h0 + profile(x) * 1.06 * exp(-h0 * 0.95)
                // 尾流：车尾之后下沉并抖动，幅度随车速。
                let wake = x > 1 ? min(x - 1, 1.5) : 0
                let turbulence = wake * energy * 0.13 * exp(-h0 * 0.9) * sin(x * 9 - m.time * 11 - Double(i) * 1.7)
                let point = CGPoint(x: px, y: ground - CGFloat(lifted + turbulence) * car.height)
                if let last {
                    // 亮斑沿线流动。
                    let w = (x * 0.42 - phase).truncatingRemainder(dividingBy: 1)
                    let u = w < 0 ? w + 1 : w
                    let pulse = pow(u, 3.5)
                    let edge = min(1, min(Double(s), Double(samples - s)) / 14)
                    let fade = exp(-h0 * 0.85)
                    let a = (0.10 + (0.30 + 0.60 * energy) * pulse) * edge * (0.25 + 0.75 * fade)
                    let bin = min(levels - 1, Int(a * Double(levels) * 1.15))
                    bins[bin].move(to: last); bins[bin].addLine(to: point)
                }
                last = point
            }
        }
        for (i, path) in bins.enumerated() {
            let a = (Double(i) + 0.5) / Double(levels)
            let color = i >= levels - 2 ? TechTone.ice : hot
            if i >= 2 { g.stroke(path, with: .color(hot.opacity(a * 0.22)), lineWidth: 6) }
            g.stroke(path, with: .color(color.opacity(a)), lineWidth: 0.9 + 1.1 * a)
        }
    }
}

// MARK: - 粒子核心

/// 3D 粒子球包住车速：球面起伏，自转随车速加快；外侧两道粒子轨道环，加速时向外扩散并变热。
struct CoreSkin: View {
    let ctx: ClusterSkinContext

    private static let sphere: [SIMD3<Double>] = (0..<1300).map { i in
        let y = 1 - 2 * (Double(i) + 0.5) / 1300
        let r = (1 - y * y).squareRoot(), a = Double(i) * .pi * (3 - 5.0.squareRoot())
        return SIMD3(cos(a) * r, y, sin(a) * r)
    }
    /// 轨道粒子：角度、半径、厚度、亮度（固定伪随机）。
    private static let orbit: [SIMD4<Double>] = (0..<620).map { i in
        func noise(_ k: Double) -> Double { let v = sin(Double(i) * k) * 43758.5453; return v - v.rounded(.down) }
        return SIMD4(noise(12.9898) * 2 * .pi, i % 3 == 0 ? 1.80 + noise(4.1) * 0.08 : 1.34 + noise(7.7) * 0.26, (noise(3.3) - 0.5) * 0.05, 0.4 + 0.6 * noise(9.1))
    }

    private func center(_ s: CGSize) -> CGPoint { CGPoint(x: s.width / 2, y: s.height * (ctx.landscape ? 0.52 : 0.40)) }
    private func radius(_ s: CGSize) -> CGFloat { ctx.landscape ? s.height * 0.36 : s.width * 0.30 }

    var body: some View {
        TechStage(ctx: ctx, draw: draw) { size in
            let c = center(size), r = radius(size)
            let side = (size.width - ctx.size.width) / 2 + ctx.inset
            ZStack {
                TechSpeed(ctx: ctx, size: r * (ctx.landscape ? 0.62 : 0.70), tint: TechTone.heat(ctx.speed / 200))
                    .frame(width: r * 1.7)
                    .position(x: c.x, y: c.y - r * 0.10)
                if ctx.landscape {
                    VStack {
                        HStack(alignment: .top) {
                            TechGear(gear: ctx.reading.gear.value, size: 20)
                            Spacer()
                            HStack(spacing: 8) { TechAssist(title: "AP", on: ctx.reading.apActive.value); TechAssist(title: "NOA", on: ctx.reading.noaActive.value) }
                        }
                        Spacer()
                        HStack(alignment: .bottom) {
                            HStack(spacing: 28) {
                                TechStat(title: L10n.t("电量", "BATTERY"), value: SkinText.pct(ctx.reading.socPct), unit: "%", size: 28)
                                TechStat(title: L10n.t("续航", "RANGE"), value: SkinText.km(ctx.reading.rangeKm), unit: "km", size: 28)
                            }
                            Spacer()
                            HStack(spacing: 28) {
                                TechStat(title: L10n.t("峰值", "PEAK"), value: String(format: "%.2f", ctx.peakG), unit: "g", size: 28, align: .trailing)
                                TechStat(title: L10n.t("加速度", "ACCEL"), value: gText(ctx.accelG), unit: "g", size: 28, align: .trailing)
                            }
                        }
                    }
                    .frame(width: size.width - side * 2, height: size.height * 0.74)
                    .position(x: size.width / 2, y: size.height * 0.545)
                } else {
                    VStack(spacing: 30) {
                        TechGear(gear: ctx.reading.gear.value, size: 24)
                        HStack(spacing: 10) { TechAssist(title: "AP", on: ctx.reading.apActive.value); TechAssist(title: "NOA", on: ctx.reading.noaActive.value) }
                        HStack(alignment: .top) {
                            TechStat(title: L10n.t("电量", "BATTERY"), value: SkinText.pct(ctx.reading.socPct), unit: "%", size: 28)
                            Spacer()
                            TechStat(title: L10n.t("续航", "RANGE"), value: SkinText.km(ctx.reading.rangeKm), unit: "km", size: 28, align: .center)
                            Spacer()
                            TechStat(title: L10n.t("加速度", "ACCEL"), value: gText(ctx.accelG), unit: "g", size: 28, align: .trailing)
                        }
                    }
                    .padding(.horizontal, ctx.inset + 8)
                    .position(x: size.width / 2, y: size.height * 0.79)
                }
            }
        }
    }

    private func draw(_ base: inout GraphicsContext, size: CGSize, m: TechMotion) {
        let c = center(size), r = radius(size)
        let energy = min(m.speed / 160, 1)
        let hot = TechTone.heat(m.speed / 200), next = TechTone.heat(m.speed / 200 + 0.35)
        base.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
            Gradient(colors: [hot.opacity(0.34 + 0.2 * m.launch), next.opacity(0.10), .clear]),
            center: c, startRadius: 0, endRadius: r * 2.4))

        var g = base
        g.blendMode = .plusLighter
        let levels = 7
        var near = [Path](repeating: Path(), count: levels), far = near, ring = near
        let spin = m.time * 0.18 + m.travel * 1.3
        let tilt = -0.34 - 0.04 * sin(m.time * 0.5)

        func project(_ p: SIMD3<Double>) -> (CGPoint, Double) {
            // 绕 x 轴倾斜后透视
            let y = p.y * cos(tilt) - p.z * sin(tilt), z = p.y * sin(tilt) + p.z * cos(tilt)
            let f = 6 / (6 - z)
            return (CGPoint(x: c.x + p.x * r * f, y: c.y + y * r * f), z)
        }

        // 球面：起伏幅度随车速与加速度
        let wave = 0.010 + 0.016 * energy + 0.05 * m.launch
        for q in Self.sphere {
            let x = q.x * cos(spin) + q.z * sin(spin), z = -q.x * sin(spin) + q.z * cos(spin)
            let k = 1 + wave * sin(q.y * 10 + m.time * 2.2 + q.x * 6 + q.z * 5)
            let (pt, depth) = project(SIMD3(x * k, q.y * k, z * k))
            // 正面中间的点让位给车速数字
            let rim = min(1, hypot(pt.x - c.x, (pt.y - c.y) * 1.5) / r)
            let light = (depth + 1.1) / 2.2
            let a = depth > 0 ? light * pow(rim, 2.4) : light * 0.9 * (0.25 + 0.75 * rim)
            let d = 1.2 + 2.0 * light
            let bin = min(levels - 1, max(0, Int(a * Double(levels))))
            let rect = CGRect(x: pt.x - d / 2, y: pt.y - d / 2, width: d, height: d)
            if q.y + 0.35 * sin(m.time * 0.7) < 0 { near[bin].addEllipse(in: rect) } else { far[bin].addEllipse(in: rect) }
        }

        // 轨道环：拖尾长度随车速
        let orbitSpin = m.time * 0.12 + m.travel * 2.2
        let trail = 0.012 + 0.16 * energy
        for o in Self.orbit {
            let radius = o.y * (1 + 0.10 * m.launch)
            let a = o.x + orbitSpin * (1.9 / o.y)
            let (p0, depth) = project(SIMD3(cos(a) * radius, o.z, sin(a) * radius))
            let (p1, _) = project(SIMD3(cos(a - trail) * radius, o.z, sin(a - trail) * radius))
            // 球体后面的部分被遮暗
            let hidden = depth < 0 && hypot(p0.x - c.x, p0.y - c.y) < r
            let light = (depth / radius + 1.25) / 2.25 * o.w * (hidden ? 0.25 : 1)
            let bin = min(levels - 1, max(0, Int(light * Double(levels))))
            ring[bin].move(to: p1); ring[bin].addLine(to: p0)
        }
        for i in 0..<levels {
            let a = (Double(i) + 0.6) / Double(levels)
            g.fill(far[i], with: .color(next.opacity(a)))
            g.fill(near[i], with: .color(hot.opacity(a)))
            if i >= 3 { g.stroke(ring[i], with: .color(hot.opacity(a * 0.22)), style: StrokeStyle(lineWidth: 5, lineCap: .round)) }
            g.stroke(ring[i], with: .color((i >= levels - 2 ? TechTone.ice : hot).opacity(a)), style: StrokeStyle(lineWidth: 0.9 + a, lineCap: .round))
        }

        // 中心压暗，保证数字可读
        base.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r * 0.75, width: r * 2, height: r * 1.5)), with: .radialGradient(
            Gradient(colors: [TechTone.void.opacity(0.80), TechTone.void.opacity(0.45), .clear]), center: c, startRadius: 0, endRadius: r * 0.85))
    }
}
