import Foundation

// 语言解析检查：系统语言列表 → 界面语言，以及三种语言下 L10n 的输出。
// L10n 依赖 UIKit，需编译为模拟器程序并在模拟器内运行（在仓库根目录）：
// xcrun --sdk iphonesimulator swiftc -target arm64-apple-ios17.0-simulator -parse-as-library P4CANCompanion/Core/{L10n,TraditionalChinese}.swift build/mock/LanguageCheck.swift -o .derived/language-check-sim
// xcrun simctl spawn booted "$PWD/.derived/language-check-sim"

@main
struct LanguageCheck {
    static func main() {
        var failures = 0
        func check(_ name: String, _ got: String, _ want: String) {
            print(got == want ? "  ✅ \(name)" : "  ❌ \(name)：\(got)（预期 \(want)）")
            if got != want { failures += 1 }
        }

        print("== 系统语言列表 → 界面语言 ==")
        let cases: [([String], AppLanguage)] = [
            (["zh-Hans-CN"], .zh),
            (["zh-Hant-TW"], .zhHant),
            (["zh-TW"], .zhHant),
            (["zh-HK"], .zhHant),
            (["zh-Hant-MO"], .zhHant),
            (["yue-Hant-HK"], .zhHant),
            (["zh-SG"], .zh),
            (["en-US"], .en),
            (["en-GB", "zh-Hans-CN"], .en),
            (["ja-JP", "zh-Hant-TW"], .zhHant),
            (["ja-JP", "ko-KR"], .en),
            ([], .en),
        ]
        for (identifiers, want) in cases {
            check(identifiers.joined(separator: ", "), AppLanguage.preferred(from: identifiers).rawValue, want.rawValue)
        }

        print("== 三种语言的文案 ==")
        L10n.selection = .zh
        check("简体", L10n.t("当前固件不支持", "Not supported"), "当前固件不支持")
        check("简体 chinese()", L10n.chinese("设备未找到"), "设备未找到")
        L10n.selection = .zhHant
        check("繁体", L10n.t("当前固件不支持", "Not supported"), "目前韌體不支援")
        check("繁体 chinese()", L10n.chinese("设备未找到"), "裝置未找到")
        check("繁体缓存", L10n.t("当前固件不支持", "Not supported"), "目前韌體不支援")
        check("繁体语言名", AppLanguage.zhHant.nativeName, "繁體中文")
        L10n.selection = .en
        check("英文", L10n.t("当前固件不支持", "Not supported"), "Not supported")
        check("英文 chinese()", L10n.chinese("设备未找到"), "设备未找到")
        check("英文日期", L10n.dateTime(Date(timeIntervalSince1970: 0), date: .abbreviated, time: .omitted).contains("1970") ? "ok" : "bad", "ok")
        L10n.selection = .system
        check("跟随系统", L10n.resolved.rawValue, AppLanguage.preferred(from: Locale.preferredLanguages).rawValue)

        print("")
        print(failures == 0 ? "ALL CHECKS PASSED" : "FAILED: \(failures) 项")
        exit(failures == 0 ? 0 : 1)
    }
}
