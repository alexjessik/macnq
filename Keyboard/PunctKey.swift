import Foundation

/// build-19（第 4 條）：「，。」鍵（iPhone 中文 26 鍵底行，空格右邊那個）的標點可以自定義：
///   點按 = 一個標點；上劃 = 一個標點；長按 = 彈出一排（可選哪些、可排順序），預設選中其中一個。
/// 預設值 = build-14～18 的樣子：點 ，  上劃 ？  長按 … ： @ / ！ ？ 、 ， 。（預設選中 。）。
///
/// 存儲（主程式和鍵盤共用這個文件，主程式也編譯它）：
///   - App Group 共享設定 UserDefaults(suiteName: "group.<主程式 Bundle ID>") 的 "punctKey"；
///   - 鍵盤另外在自己的 UserDefaults.standard 存一份。
///   讀的時候兩邊比較保存時間 at，用新的那份。原因：沒打開“完全訪問”的鍵盤擴展按蘋果規定對共享容器只能讀、
///   不一定能寫（寫可能靜默失敗），所以鍵盤裏改的設定先確保存在自己那份；主程式裏改的寫進 App Group，鍵盤讀得到。
///   App Group 的標識在 sign/*.entitlements（com.apple.security.application-groups），CI 假簽名時按實際 Bundle ID 替換。
///   讀不到 App Group（沒簽這個權限 / 容器不存在）時 UserDefaults(suiteName:) 退回到本進程自己的文件，照樣能用，只是不共享。
///   build-20：鍵盤沒有完全訪問時完全不碰 App Group（見 SharedSettings.swift 頂部說明），只用 UserDefaults.standard。
struct PunctKeyConfig: Equatable {
    var tap: String
    var up: String
    var long: [String]
    var longDefault: String

    static let defaults = PunctKeyConfig(tap: "，", up: "？",
                                         long: ["…", "：", "@", "/", "！", "？", "、", "，", "。"], longDefault: "。")

    /// 可以選的標點（設定界面裏列出的全部；順序 = 列表裏沒勾選的那些的顯示順序）
    /// 2026-12-07（用户同意參考圖，同五筆）：設定頁按類挑。palette = 全部（去重，順序同分類）
    static let categories: [(name: String, items: [String])] = [
        ("中文", ["，", "。", "？", "！", "、", "：", "；", "…", "——", "～", "·", "「", "」", "『", "』", "“", "”", "‘", "’", "（", "）", "《", "》", "【", "】", "￥"]),
        ("英文", [",", ".", "?", "!", ":", ";", "'", "\"", "(", ")", "-", "_", "~", "...", "`"]),
        ("符號", ["@", "/", "\\", "|", "#", "%", "&", "*", "^", "$", "€", "£", "¥", "§", "©", "®", "™", "°"]),
        ("數學", ["+", "−", "×", "÷", "=", "≠", "≈", "≤", "≥", "±", "√", "∞", "‰", "½", "<", ">"]),
        ("箭頭", ["←", "→", "↑", "↓", "↔", "⇒", "★", "☆", "✓", "○", "●", "△", "◆"]),
    ]
    static let palette: [String] = {
        var seen = Set<String>(); var out: [String] = []
        for c in categories { for x in c.items where seen.insert(x).inserted { out.append(x) } }
        return out
    }()
    static let maxLong = 10
    /// 2026-12-07（用户）：英文「,.」鍵（全面屏 iPhone 英文 26 鍵底行）也可以改；預設 = build-69 的樣子
    static let englishDefaults = PunctKeyConfig(tap: ",", up: "?",
                                                long: ["/", "@", ";", ":", "'", "\"", "!", "?", ",", "."], longDefault: ".")
    var isEnglishDefault: Bool { self == Self.englishDefaults }

    /// 規整：空的 / 重複的去掉，長按一排至少 1 個、最多 10 個，預設選中項必須在這一排裏
    func normalized(english: Bool = false) -> PunctKeyConfig {
        var c = self
        let d = english ? Self.englishDefaults : Self.defaults
        if c.tap.isEmpty { c.tap = d.tap }
        if c.up.isEmpty { c.up = d.up }
        var seen = Set<String>()
        c.long = c.long.filter { !$0.isEmpty && seen.insert($0).inserted }
        if c.long.count > Self.maxLong { c.long = Array(c.long.prefix(Self.maxLong)) }
        if c.long.isEmpty { c.long = d.long }
        if !c.long.contains(c.longDefault) { c.longDefault = c.long.last ?? d.longDefault }
        return c
    }

    var longDefaultIndex: Int { long.firstIndex(of: longDefault) ?? max(0, long.count - 1) }

    /// 鍵面上顯示的字：預設（點 ， 長按預設 。）仍是「，。」；改了以後 = 點按的標點 + 長按預設的標點（兩個不同時）
    var keyLabel: String {
        if tap == longDefault || tap.count > 1 || longDefault.count > 1 { return tap }
        return tap + longDefault
    }
}

enum PunctKeyStore {
    private static let key = "punctKey"

    /// "group." + 主程式 Bundle ID（鍵盤擴展的 ID 是 主程式 + ".keyboard"）
    static var groupID: String {
        var id = Bundle.main.bundleIdentifier ?? "com.nianqing.nqcangjie"
        if id.hasSuffix(".keyboard") { id = String(id.dropLast(".keyboard".count)) }
        return "group." + id
    }
    /// build-20：App Group 的 UserDefaults 只建一個（build-19 是計算屬性，每次 rebuildKeys 都新建一個）。
    /// static let 是用到時才建；鍵盤裏只有 SharedPrefs.groupAllowed（= 打開了完全訪問）時才會用到。
    static let groupDefaults: UserDefaults? = UserDefaults(suiteName: groupID)
    /// 能用時返回 App Group 的設定，鍵盤沒有完全訪問時返回 nil（只用鍵盤自己的 UserDefaults.standard）
    static var shared: UserDefaults? { SharedPrefs.groupAllowed ? groupDefaults : nil }
    /// App Group 容器是否真的可用（系統給了這個進程共享容器）
    static var groupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) != nil
    }

    /// 2026-12-07：英文「,.」鍵另存一份（存儲鍵 punctKeyEn）
    private static func storeKey(_ english: Bool) -> String { english ? key + "En" : key }

    private static func decode(_ d: UserDefaults?, english: Bool) -> (PunctKeyConfig, Double)? {
        guard let dict = d?.dictionary(forKey: storeKey(english)),
              let tap = dict["tap"] as? String, let up = dict["up"] as? String,
              let long = dict["long"] as? [String], let def = dict["def"] as? String else { return nil }
        return (PunctKeyConfig(tap: tap, up: up, long: long, longDefault: def).normalized(english: english), dict["at"] as? Double ?? 0)
    }

    static func load(english: Bool = false) -> PunctKeyConfig {
        let a = decode(shared, english: english), b = decode(UserDefaults.standard, english: english)
        switch (a, b) {
        case let (x?, y?): return x.1 >= y.1 ? x.0 : y.0
        case let (x?, nil): return x.0
        case let (nil, y?): return y.0
        default: return english ? .englishDefaults : .defaults
        }
    }

    static func save(_ c: PunctKeyConfig, english: Bool = false) {
        let n = c.normalized(english: english)
        let dict: [String: Any] = ["tap": n.tap, "up": n.up, "long": n.long, "def": n.longDefault,
                                   "at": Date().timeIntervalSince1970]
        shared?.set(dict, forKey: storeKey(english))
        UserDefaults.standard.set(dict, forKey: storeKey(english))
    }

    static func reset(english: Bool = false) { save(english ? .englishDefaults : .defaults, english: english) }
}

/// build-44（用户 2026-11-01 21:31–21:35）：iPad 上面一行左邊的「上排快捷鍵」可以自定義（只 iPad；鍵盤設定 + 主程式同名頁，仿快捷標點）。
/// 每一格是一個字符串：標點、常用漢字、英文字詞（原樣上屏，如 @ .com），或功能鍵（表情、Tab，以 \u{1} 開頭）。
/// 預設 = 表情 ？ ！ ： “” 、 ……（build-43 的 表情 ？！：“” + 用户 21:32 要的 、 和 ……）。
/// 寬度放不下時從末尾去掉（預設時先去 ……、、，再 “” ： ！ ？ 表情，同 build-43），再去 設定 短語 簡繁；◀ ▶ 兩邊的空格和 收起 位置不變。
/// 英文狀態：標點自動換成英文半角（？→? ！→! ：→: “”→"" ……→... 等），、 不顯示（位置留着，按鈕不挪），漢字、英文字詞照常。
/// 存儲同 IdleCharsStore（這個文件主程式也編譯，只用 Foundation）。
enum PadBand {
    static let emoji = "\u{1}emoji"
    static let tab = "\u{1}tab"
    static let defaults: [String] = [emoji, "？", "！", "：", "「」", "、", "……"]   // 念青倉頡：引號用「」
    /// 最多幾格（再多 iPad 也放不下）
    static let maxItems = 12
    /// 一格文字最長几個字符
    static let maxText = 12
    static let functions: [String] = [emoji, tab]
    /// 設定裏可以選的（順序 = 沒選的那些的顯示順序）
    static let punctPalette: [String] = ["？", "！", "：", "「」", "、", "……", "，", "。", "；", "（）", "《》", "『』", "“”", "‘’", "——", "～", "·", "…"]
    static let charPalette: [String] = ["的", "了", "是", "我", "你", "好", "嗎", "呢", "吧", "啊", "嗯", "哦"]
    static let textPalette: [String] = ["@", ".com", ".cn", "www.", "https://", "#", "/", "-", "_", "&", "%", "*"]
    static var palette: [String] { functions + punctPalette + charPalette + textPalette }

    static func isFunction(_ s: String) -> Bool { s.hasPrefix("\u{1}") }
    /// 設定裏顯示的名字
    static func title(_ s: String) -> String {
        switch s {
        case emoji: return "表情"
        case tab: return "Tab"
        default: return s
        }
    }
    /// 中文標點 → 英文狀態的半角；值為 "" = 英文狀態不顯示（、：英文鍵盤本身有 /）
    static let english: [String: String] = [
        "？": "?", "！": "!", "：": ":", "「」": "\"\"", "『』": "''", "“”": "\"\"", "、": "", "……": "...", "…": "...", "，": ",", "。": ".",
        "；": ";", "（）": "()", "《》": "<>", "‘’": "''", "——": "--", "～": "~",
    ]
    /// 成對的（插進去以後光標放中間）
    static let pairs: Set<String> = ["「」", "『』", "“”", "\"\"", "（）", "()", "《》", "<>", "‘’", "''"]

    /// 這一格在當前狀態下的文字：功能鍵 = nil；英文狀態按 english 換（"" = 不顯示 → nil）
    static func text(_ s: String, english en: Bool) -> String? {
        if isFunction(s) { return nil }
        if en, let e = english[s] { return e.isEmpty ? nil : e }
        return s
    }

    /// 規整：去掉空的、太長的、重複的，最多 maxItems 格；功能鍵只認表情、Tab。全空了用預設（至少要有一格）
    static func normalized(_ a: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for s in a {
            if isFunction(s) { if functions.contains(s), seen.insert(s).inserted { out.append(s) }; continue }
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty, t.count <= maxText, !t.contains("\n"), seen.insert(t).inserted else { continue }
            out.append(t)
        }
        if out.count > maxItems { out = Array(out.prefix(maxItems)) }
        return out.isEmpty ? defaults : out
    }
}

enum PadBandStore {
    private static let key = "padBand"
    private static var cached: [String]?

    private static func decode(_ d: UserDefaults?) -> ([String], Double)? {
        guard let dict = d?.dictionary(forKey: key), let a = dict["items"] as? [String] else { return nil }
        return (PadBand.normalized(a), dict["at"] as? Double ?? 0)
    }

    /// 候選欄每次刷新都會讀：讀過一次就緩存，save / reload 時更新
    static func load() -> [String] {
        if let c = cached { return c }
        let a = decode(PunctKeyStore.shared), b = decode(UserDefaults.standard)
        let v: [String]
        switch (a, b) {
        case let (x?, y?): v = x.1 >= y.1 ? x.0 : y.0
        case let (x?, nil): v = x.0
        case let (nil, y?): v = y.0
        default: v = PadBand.defaults
        }
        cached = v
        return v
    }

    /// 重新從存儲讀（鍵盤每次出現、主程式回到前台時）
    static func reload() { cached = nil }

    static func save(_ a: [String]) {
        let n = PadBand.normalized(a)
        let dict: [String: Any] = ["items": n, "at": Date().timeIntervalSince1970]
        PunctKeyStore.shared?.set(dict, forKey: key)
        UserDefaults.standard.set(dict, forKey: key)
        cached = n
    }

    static func reset() { save(PadBand.defaults) }
}
