// 系统给实时活动加 placeholder / privacy 打码时（扩展带数据保护权限、App 被加锁等），锁屏卡片仍要显示真实内容。
// 构建（在仓库根目录）：
// xcrun --sdk iphonesimulator swiftc -target arm64-apple-ios17.0-simulator -parse-as-library P4CANWidget/CanActivityAttributes.swift P4CANWidget/CanActivityWidget.swift build/mock/RedactionProbe.swift -o .derived/redaction-probe
// 运行：xcrun simctl spawn booted "$PWD/.derived/redaction-probe"
import SwiftUI
import UIKit

@main
struct RedactionProbe {
    @MainActor
    static func main() {
        let state = CanActivityAttributes.ContentState(
            buses: [
                CanBusActivityState(name: "CAN 1 · BODY", online: true, detail: "RUNNING", shortName: "BODY", rxPerSecond: 1200),
                CanBusActivityState(name: "CAN 2 · CHASSIS", online: true, detail: "RUNNING", shortName: "CHASSIS", rxPerSecond: 960),
                CanBusActivityState(name: "CAN 3 · PARTY", online: false, detail: "OFF", shortName: "PARTY", rxPerSecond: nil),
            ],
            nagEnabled: true, blinkEnabled: false, tlsscEnabled: true,
            gear: "D", vehicleModel: "Model Y (Juniper)", updatedAt: Date(timeIntervalSince1970: 1_797_000_000),
            vehicleArtwork: nil, apActive: true, noaActive: false, torque: 1.3,
            batterySoc: 62, rangeKm: 312, language: "zh", vehicleVariant: nil)
        let card = LockScreenView(state: state, deviceName: "192.168.4.1", isStale: false)

        let normal = pixels(card)
        // 对照组：普通文字被打码后像素必须变化，否则说明这里的打码没有生效，测试无意义。
        let plain = Text("P4CAN 312 km")
        guard pixels(plain) != pixels(plain.redacted(reason: .placeholder)) else {
            print("❌ 对照组没有被打码，测试环境无效")
            exit(2)
        }
        var failures = 0
        for (label, reason) in [("placeholder", RedactionReasons.placeholder), ("privacy", .privacy)] {
            let ok = pixels(card.redacted(reason: reason)) == normal
            if !ok { failures += 1 }
            print("\(ok ? "✅" : "❌") 锁屏卡片在 \(label) 打码下内容\(ok ? "不变" : "被遮成灰块")")
        }
        print(failures == 0 ? "ALL VISIBLE" : "\(failures) REDACTED")
        exit(failures == 0 ? 0 : 1)
    }

    @MainActor
    private static func pixels(_ view: some View) -> Data {
        let renderer = ImageRenderer(content: view.frame(width: 370).background(.black).environment(\.colorScheme, .dark))
        renderer.scale = 2
        guard let image = renderer.cgImage, let data = image.dataProvider?.data as Data? else {
            fatalError("ImageRenderer 没有输出图像")
        }
        return data
    }
}
