import Foundation

// 繁體轉換檢查：掃描 App 與 Widget 源碼裡的全部中文字面量，轉成繁體後不應再出現大陸用語。
// 在倉庫根目錄執行：
// swiftc -parse-as-library P4CANCompanion/Core/TraditionalChinese.swift build/mock/TraditionalChineseCheck.swift -o .derived/hant-check && .derived/hant-check [輸出檔]

@main
struct TraditionalChineseCheck {
    static let banned = [
        "設置", "設備", "固件", "網絡", "軟件", "硬件", "數據", "信息", "默認", "支持", "文件", "實時",
        "屏幕", "當前", "保存", "刷新", "激活", "菜單", "剎車", "轉向燈", "報文", "幀", "總線",
        "字段", "日誌", "捕獲", "輪轂", "接口", "端口", "啓", "錄制", "松開", "快捷指令", "鎖屏", "擋位",
        "換擋", "高級", "重置", "智能", "導出", "緩存", "內存", "校驗", "閾值", "獲取", "泊車", "後台",
    ]

    static let expected: [(String, String)] = [
        ("设置", "設定"),
        ("当前固件不支持", "目前韌體不支援"),
        ("已开启锁屏 / 灵动岛实时状态", "已開啟鎖定畫面 / 靈動島即時狀態"),
        ("拉住远光拨杆后开始爆闪，松开即停", "拉住遠光撥桿後開始爆閃，鬆開即停"),
        ("连不上设备：检查「设置 → 设备地址」", "連不上裝置：檢查「設定 → 裝置位址」"),
        ("每次点击只发送一帧 0x339", "每次點按只發送一個訊框 0x339"),
        ("系统未允许实时活动", "系統未允許即時動態"),
        ("P 挡确认角度", "P 檔確認角度"),
        ("CAN 总线", "CAN 匯流排"),
        ("Nag Killer", "Nag Killer"),
    ]

    static func main() throws {
        var failures = 0
        for (input, want) in expected {
            let got = TraditionalChinese.convert(input)
            if got != want {
                print("❌ \(input) → \(got)（預期 \(want)）")
                failures += 1
            }
        }

        let pattern = try NSRegularExpression(pattern: #""((?:[^"\\\n]|\\.)*[一-鿿](?:[^"\\\n]|\\.)*)""#)
        var literals = Set<String>()
        for root in ["P4CANCompanion", "P4CANWidget"] {
            let enumerator = FileManager.default.enumerator(atPath: root)
            while let path = enumerator?.nextObject() as? String {
                guard path.hasSuffix(".swift"), !path.hasSuffix("TraditionalChinese.swift") else { continue }
                let text = try String(contentsOfFile: "\(root)/\(path)", encoding: .utf8)
                for line in text.split(separator: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                    let source = String(line)
                    let range = NSRange(source.startIndex..., in: source)
                    for match in pattern.matches(in: source, range: range) {
                        literals.insert(String(source[Range(match.range(at: 1), in: source)!]))
                    }
                }
            }
        }

        var converted: [String] = []
        for literal in literals.sorted() {
            let hant = TraditionalChinese.convert(literal)
            converted.append(hant)
            let hits = banned.filter { hant.contains($0) }
            if !hits.isEmpty {
                print("❌ 殘留 \(hits.joined(separator: "、"))：\(hant)")
                failures += 1
            }
        }
        if CommandLine.arguments.count > 1 {
            try converted.joined(separator: "\n").write(toFile: CommandLine.arguments[1], atomically: true, encoding: .utf8)
        }
        print(failures == 0 ? "ALL CHECKS PASSED（\(literals.count) 條文案）" : "FAILED: \(failures) 項")
        exit(failures == 0 ? 0 : 1)
    }
}
