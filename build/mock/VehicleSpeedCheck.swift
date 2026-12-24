// 固件车速换算：倒车（uint16 回绕）、停车抖动、正常与无效值。
// 构建（在仓库根目录）：
// sed -n '/^enum VehicleSpeed/,/^}/p' P4CANCompanion/Features/Cluster/ClusterData.swift > .derived/VehicleSpeed.swift && swiftc -parse-as-library .derived/VehicleSpeed.swift build/mock/VehicleSpeedCheck.swift -o .derived/speed-check && .derived/speed-check
import Foundation

@main
struct VehicleSpeedCheck {
    /// 与固件 web_api.h 相同：raw × 8 − 4000，再存进 uint16。
    static func reported(raw: Int) -> Double { Double(UInt16(truncatingIfNeeded: raw * 8 - 4000)) / 100 }

    static func main() {
        var failures = 0
        for raw in 0..<4095 {
            let expected = abs(Double(raw) * 0.08 - 40)
            guard let got = VehicleSpeed.magnitude(reported: reported(raw: raw)), abs(got - expected) < 0.001 else {
                print("❌ raw=\(raw) 固件报 \(reported(raw: raw))，期望 \(expected)"); failures += 1; continue
            }
        }
        for bad in [300.0, 400, 600, 700] where VehicleSpeed.magnitude(reported: bad) != nil {
            print("❌ \(bad) 应当无效"); failures += 1
        }
        print("倒车 10 km/h：固件报 \(reported(raw: 375))，换算后 \(VehicleSpeed.magnitude(reported: reported(raw: 375)) ?? -1)")
        print(failures == 0 ? "ALL PASSED" : "FAILED \(failures)")
        exit(failures == 0 ? 0 : 1)
    }
}
