import Foundation

/// build-19（第 4 条）：「，。」键（iPhone 中文 26 键底行，空格右边那个）的标点可以自定义：
///   点按 = 一个标点；上划 = 一个标点；长按 = 弹出一排（可选哪些、可排顺序），默认选中其中一个。
/// 默认值 = build-14～18 的样子：点 ，  上划 ？  长按 … ： @ / ！ ？ 、 ， 。（默认选中 。）。
///
/// 存储（主程序和键盘共用这个文件，主程序也编译它）：
///   - App Group 共享设置 UserDefaults(suiteName: "group.<主程序 Bundle ID>") 的 "punctKey"；
///   - 键盘另外在自己的 UserDefaults.standard 存一份。
///   读的时候两边比较保存时间 at，用新的那份。原因：没打开“完全访问”的键盘扩展按苹果规定对共享容器只能读、
///   不一定能写（写可能静默失败），所以键盘里改的设置先确保存在自己那份；主程序里改的写进 App Group，键盘读得到。
///   App Group 的标识在 sign/*.entitlements（com.apple.security.application-groups），CI 假签名时按实际 Bundle ID 替换。
///   读不到 App Group（没签这个权限 / 容器不存在）时 UserDefaults(suiteName:) 退回到本进程自己的文件，照样能用，只是不共享。
///   build-20：键盘没有完全访问时完全不碰 App Group（见 SharedSettings.swift 顶部说明），只用 UserDefaults.standard。
struct PunctKeyConfig: Equatable {
    var tap: String
    var up: String
    var long: [String]
    var longDefault: String

    static let defaults = PunctKeyConfig(tap: "，", up: "？",
                                         long: ["…", "：", "@", "/", "！", "？", "、", "，", "。"], longDefault: "。")

    /// 可以选的标点（设置界面里列出的全部；顺序 = 列表里没勾选的那些的显示顺序）
    /// 2026-12-07（用户同意参考图）：设置页按类挑。palette = 全部（去重，顺序同分类）
    static let categories: [(name: String, items: [String])] = [
        ("中文", ["，", "。", "？", "！", "、", "：", "；", "…", "——", "～", "·", "“", "”", "‘", "’", "（", "）", "《", "》", "【", "】", "￥"]),
        ("英文", [",", ".", "?", "!", ":", ";", "'", "\"", "(", ")", "-", "_", "~", "...", "`"]),
        ("符号", ["@", "/", "\\", "|", "#", "%", "&", "*", "^", "$", "€", "£", "¥", "§", "©", "®", "™", "°"]),
        ("数学", ["+", "−", "×", "÷", "=", "≠", "≈", "≤", "≥", "±", "√", "∞", "‰", "½", "<", ">"]),
        ("箭头", ["←", "→", "↑", "↓", "↔", "⇒", "★", "☆", "✓", "○", "●", "△", "◆"]),
    ]
    static let palette: [String] = {
        var seen = Set<String>(); var out: [String] = []
        for c in categories { for x in c.items where seen.insert(x).inserted { out.append(x) } }
        return out
    }()
    static let maxLong = 10
    /// 2026-12-07（用户）：英文「,.」键（全面屏 iPhone 英文 26 键底行）也可以改；默认 = build-69 的样子
    static let englishDefaults = PunctKeyConfig(tap: ",", up: "?",
                                                long: ["/", "@", ";", ":", "'", "\"", "!", "?", ",", "."], longDefault: ".")
    var isEnglishDefault: Bool { self == Self.englishDefaults }

    /// 规整：空的 / 重复的去掉，长按一排至少 1 个、最多 10 个，默认选中项必须在这一排里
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

    /// 键面上显示的字：默认（点 ， 长按默认 。）仍是「，。」；改了以后 = 点按的标点 + 长按默认的标点（两个不同时）
    var keyLabel: String {
        if tap == longDefault || tap.count > 1 || longDefault.count > 1 { return tap }
        return tap + longDefault
    }
}

enum PunctKeyStore {
    private static let key = "punctKey"

    /// "group." + 主程序 Bundle ID（键盘扩展的 ID 是 主程序 + ".keyboard"）
    static var groupID: String {
        var id = Bundle.main.bundleIdentifier ?? "com.nianqing.nqwb86"
        if id.hasSuffix(".keyboard") { id = String(id.dropLast(".keyboard".count)) }
        return "group." + id
    }
    /// build-20：App Group 的 UserDefaults 只建一个（build-19 是计算属性，每次 rebuildKeys 都新建一个）。
    /// static let 是用到时才建；键盘里只有 SharedPrefs.groupAllowed（= 打开了完全访问）时才会用到。
    static let groupDefaults: UserDefaults? = UserDefaults(suiteName: groupID)
    /// 能用时返回 App Group 的设置，键盘没有完全访问时返回 nil（只用键盘自己的 UserDefaults.standard）
    static var shared: UserDefaults? { SharedPrefs.groupAllowed ? groupDefaults : nil }
    /// App Group 容器是否真的可用（系统给了这个进程共享容器）
    static var groupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) != nil
    }

    /// 2026-12-07：英文「,.」键另存一份（存储键 punctKeyEn）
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

/// build-44（用户 2026-11-01 21:31–21:35）：iPad 上面一行左边的「上排快捷键」可以自定义（只 iPad；键盘设置 + 主程序同名页，仿快捷标点）。
/// 每一格是一个字符串：标点、常用汉字、英文字词（原样上屏，如 @ .com），或功能键（表情、Tab，以 \u{1} 开头）。
/// 默认 = 表情 ？ ！ ： “” 、 ……（build-43 的 表情 ？！：“” + 用户 21:32 要的 、 和 ……）。
/// 宽度放不下时从末尾去掉（默认时先去 ……、、，再 “” ： ！ ？ 表情，同 build-43），再去 设置 短语 简繁；◀ ▶ 两边的空格和 收起 位置不变。
/// 英文状态：标点自动换成英文半角（？→? ！→! ：→: “”→"" ……→... 等），、 不显示（位置留着，按钮不挪），汉字、英文字词照常。
/// 存储同 IdleCharsStore（这个文件主程序也编译，只用 Foundation）。
enum PadBand {
    static let emoji = "\u{1}emoji"
    static let tab = "\u{1}tab"
    static let defaults: [String] = [emoji, "？", "！", "：", "“”", "、", "……"]
    /// 最多几格（再多 iPad 也放不下）
    static let maxItems = 12
    /// 一格文字最长几个字符
    static let maxText = 12
    static let functions: [String] = [emoji, tab]
    /// 设置里可以选的（顺序 = 没选的那些的显示顺序）
    static let punctPalette: [String] = ["？", "！", "：", "“”", "、", "……", "，", "。", "；", "（）", "《》", "‘’", "——", "～", "·", "…"]
    static let charPalette: [String] = ["的", "了", "是", "我", "你", "好", "吗", "呢", "吧", "啊", "嗯", "哦"]
    static let textPalette: [String] = ["@", ".com", ".cn", "www.", "https://", "#", "/", "-", "_", "&", "%", "*"]
    static var palette: [String] { functions + punctPalette + charPalette + textPalette }

    static func isFunction(_ s: String) -> Bool { s.hasPrefix("\u{1}") }
    /// 设置里显示的名字
    static func title(_ s: String) -> String {
        switch s {
        case emoji: return "表情"
        case tab: return "Tab"
        default: return s
        }
    }
    /// 中文标点 → 英文状态的半角；值为 "" = 英文状态不显示（、：英文键盘本身有 /）
    static let english: [String: String] = [
        "？": "?", "！": "!", "：": ":", "“”": "\"\"", "、": "", "……": "...", "…": "...", "，": ",", "。": ".",
        "；": ";", "（）": "()", "《》": "<>", "‘’": "''", "——": "--", "～": "~",
    ]
    /// 成对的（插进去以后光标放中间）
    static let pairs: Set<String> = ["“”", "\"\"", "（）", "()", "《》", "<>", "‘’", "''"]

    /// 这一格在当前状态下的文字：功能键 = nil；英文状态按 english 换（"" = 不显示 → nil）
    static func text(_ s: String, english en: Bool) -> String? {
        if isFunction(s) { return nil }
        if en, let e = english[s] { return e.isEmpty ? nil : e }
        return s
    }

    /// 规整：去掉空的、太长的、重复的，最多 maxItems 格；功能键只认表情、Tab。全空了用默认（至少要有一格）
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

    /// 候选栏每次刷新都会读：读过一次就缓存，save / reload 时更新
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

    /// 重新从存储读（键盘每次出现、主程序回到前台时）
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
