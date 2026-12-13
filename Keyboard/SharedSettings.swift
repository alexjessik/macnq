import Foundation

/// build-19：键盘和主程序共用的设置（这个文件两边都编译，只用 Foundation）。
///
/// ── 存储 SharedPrefs ──
/// 每个设置项存成 [键: [值, 修改时间]]，放在两处：
///   ① App Group 共享设置 UserDefaults(suiteName: "group.<主程序 Bundle ID>") 的 "nq.prefs"；
///   ② 本进程自己的 UserDefaults.standard 的 "nq.prefs"。
/// 读：用到的几处里取修改时间新的那个；都没有就读 build-18 及以前直接存在 standard 里的旧键（老用户的设置照常生效），
///     再没有就是默认值。写：用到的几处都写。
///
/// build-20：键盘里只有 hasFullAccess（“允许完全访问”打开）时才碰 App Group，否则只用 ②。
///   原因：苹果规定没有完全访问的键盘不能用共享容器；念青五笔键盘 RequestsOpenAccess=false，所以键盘里 App Group
///   本来就读不到，去碰它只会让 cfprefsd 报错、甚至等待（TrollStore 安装时 group 权限也未必真的存在）。
///   键盘冷启动必须快（iOS 等不到键盘出现就换下一个键盘），所以键盘不再去试。
///   代价：主程序里改的设置不会同步到键盘——设置请在键盘里改（主程序设置页底部写明）。
///   没有不需要完全访问的共享办法：共享容器、共享钥匙串、剪贴板在没有完全访问时都不给键盘用。
/// 主程序（Bundle ID 不以 .keyboard 结尾）照旧读写 ① 和 ②。
final class SharedPrefs {
    static let shared = SharedPrefs()
    /// 能不能用 App Group。主程序 = true；键盘默认 false，键盘控制器在 viewDidLoad 里按 hasFullAccess 设置
    /// （必须在第一次用 SharedPrefs.shared 之前设；之后改了也会在下一次 reload 时生效）。
    static var groupAllowed: Bool = !(Bundle.main.bundleIdentifier ?? "").hasSuffix(".keyboard")
    /// build-20 诊断：SharedPrefs 第一次创建的时刻和用时（Unix 秒 / 毫秒），键盘诊断版的启动分段里显示
    private(set) static var initAt: Double = 0
    private(set) static var initMs: Double = 0
    private let storeKey = "nq.prefs"
    private let local = UserDefaults.standard
    private var group: UserDefaults? { Self.groupAllowed ? PunctKeyStore.groupDefaults : nil }
    private var cache: [String: Any] = [:]
    /// build-20：创建时的指纹（键盘第一次 reloadShared 用它作比较基准，不会因为“第一次”就多重设一次引擎）
    private(set) var initialFingerprint = ""

    private init() {
        let t0 = Date().timeIntervalSince1970
        reload()
        initialFingerprint = fingerprint
        Self.initAt = t0
        Self.initMs = (Date().timeIntervalSince1970 - t0) * 1000
    }

    /// 重新读一遍（键盘每次弹出、主程序每次回到前台时调用）
    func reload() {
        let g = group?.dictionary(forKey: storeKey) ?? [:]
        let l = local.dictionary(forKey: storeKey) ?? [:]
        var out: [String: Any] = [:]
        for k in Set(g.keys).union(l.keys) {
            let a = g[k] as? [Any], b = l[k] as? [Any]
            let ta = (a?.count == 2 ? a?[1] as? Double : nil) ?? -1
            let tb = (b?.count == 2 ? b?[1] as? Double : nil) ?? -1
            if let v = (ta >= tb ? a : b)?.first { out[k] = v }
        }
        cache = out
    }

    func object(forKey k: String) -> Any? { cache[k] ?? local.object(forKey: k) }
    func bool(forKey k: String) -> Bool { (object(forKey: k) as? Bool) ?? ((object(forKey: k) as? NSNumber)?.boolValue ?? false) }
    func integer(forKey k: String) -> Int { (object(forKey: k) as? Int) ?? ((object(forKey: k) as? NSNumber)?.intValue ?? 0) }
    func double(forKey k: String) -> Double { (object(forKey: k) as? Double) ?? ((object(forKey: k) as? NSNumber)?.doubleValue ?? 0) }

    func set(_ v: Any, forKey k: String) {
        cache[k] = v
        let e: [Any] = [v, Date().timeIntervalSince1970]
        for d in [group, local] {
            guard let d else { continue }
            var dict = d.dictionary(forKey: storeKey) ?? [:]
            dict[k] = e
            d.set(dict, forKey: storeKey)
        }
        if k != NqPreset.modeKey && k != NqPreset.mineKey { NqPreset.edited(k) }    // 2026-12-07 预设：在「默认」下改了就算「我的」
    }

    /// 所有设置的“指纹”：键盘弹出时比较，变了才重新交给引擎 / 重排
    var fingerprint: String {
        cache.keys.sorted().map { "\($0)=\(cache[$0] ?? "")" }.joined(separator: ";")
    }
}

/// 一个开关型设置项。opt = Core/nqcore.h 里的 NQ_OPT_* 数值（主程序不编译 C，所以这里写数字；
/// tools/test/lint_hittest.py 会核对两边一致），-1 = 不进 C 引擎、只在键盘界面里用。
struct NqOption {
    let key: String
    let title: String
    let detail: String
    let opt: Int32
    let def: Bool

    /// 全部开关，默认值和 Windows 版一致（扩展设置里只默认勾“二三码重码直接上屏”等）
    /// 2026-12-10 念青拼音：只留和拼音键盘有关的开关。五笔专用的（词语输入、逐键提示、编码提示 / 五笔反查、二三码重码上屏、
    /// 回车英文上屏、取消空码锁定、自造词优先、智能调频、空码猜词、重码补词、无重码猜词、邻键矫正）已删除——键盘里问到时当“关”。
    /// opt 数字仍是 Core/nqcore.h 的 NQ_OPT_*（lint 核对）
    static let all: [NqOption] = [
        NqOption(key: "assoc", title: "词语联想", detail: "上屏后接着给出可能的词", opt: 0, def: true),
        // build-19：空格键上屏联想词（默认关）。开 = 没在打字、候选栏是联想词时空格上屏第一个联想字词
        NqOption(key: "spaceAssoc", title: "空格键上屏联想词", detail: "没在打字、出联想时，空格上屏第一个联想字词", opt: -1, def: false),
        NqOption(key: "zhUpper", title: "中文键盘字母大写", detail: "打开后中文 26 键和九宫格显示大写字母", opt: -1, def: false),
        NqOption(key: "autoCap", title: "英文自动大写", detail: "段首、句首首字母自动大写，独立的 i 自动转换为 I", opt: -1, def: true),
        NqOption(key: "apostrophe", title: "英文缩写补撇号", detail: "dont 自动改为 don’t，isnt 改为 isn’t；改完立即按删除可撤回", opt: -1, def: true),
        NqOption(key: "emojiCand", title: "候选栏显示表情", detail: "候选词正好是表情的名称时（如 游泳、熊猫），在编码行右边列出表情，点按上屏", opt: -1, def: true),
        // build-71：剪贴板记录，默认关；要完全访问（iOS 只让开了完全访问的键盘读剪贴板）。只存键盘自己的 UserDefaults
        NqOption(key: "clipHistory", title: "剪贴板记录", detail: "需打开“允许完全访问”。记住最近复制的 20 条文字（只存在本机），在常用语面板的“剪贴板”页点按上屏；关闭后清空记录", opt: -1, def: false),
        // 2026-12-10（用户）：独立数字行，默认关。字母页（中英文、iPhone / iPad）26 个字母键上面加一行 1～0，键盘长高一行；九宫格、数字页不加
        NqOption(key: "numRow", title: "独立数字行", detail: "26 键字母键盘上方加一行 1～0，点按直接输入数字（打着拼音时先上屏首选）；键盘会高出一行。中英文 26 键都加；中文布局选九宫格时整个键盘都不加（英文也不加，切换中英时高度不变），数字页不变", opt: -1, def: false),
        NqOption(key: "cleanURL", title: "粘贴时去除网址追踪参数", detail: "用键盘里的「粘贴」、点剪贴板记录上屏、记进剪贴板记录时，去掉网址里的 utm_*、fbclid、spm、share_source、vd_source 等追踪参数（只在本机删固定名单里的参数，其余不动）。系统的粘贴不受影响", opt: -1, def: true),
    ]

    var isOn: Bool {
        // build-30 曾取消「回车把编码字母上屏」；build-35（用户 2026-10-31）恢复为设置项，默认关（回车清空编码）。
        // 存储键改名 enterEnglish：build-29 及以前存的 enterRaw 不再读。
        // build-52（用户 2026-11-11）：enterEnglish 默认改开（回车把编码字母原样上屏）。只影响没手动设过的人
        // （存储里没有这个键 → 取 def）；手动打开 / 关闭过的值存着，照旧按存的值，不改
        let p = SharedPrefs.shared
        return p.object(forKey: key) == nil ? def : p.bool(forKey: key)
    }
}

/// build-19：设置页的分组（键盘里的设置和主程序的全屏设置用同一套分组、标题、脚注）
enum NqSettingsLayout {
    enum Row: Equatable {
        case option(String)       // NqOption.key
        case layout               // 中文键盘布局：26 键 / 九宫格
        case skin                 // 界面风格
        case skinPack             // 1.0.1：皮肤（无 / 内置皮肤，SkinCatalog；存储键 skinPack）
        case customColor          // 自定义颜色（只能在键盘里挑）
        case clicks               // 按键声音
        case haptic               // 2026-12-10：震动反馈 关 / 轻 / 中 / 重（要完全访问）
        case incognito            // 2026-12-10：无痕模式（存储键 incognito）
        case altStyle             // 2026-12-10：上档显示 不显示 / 默认 / 同深 / 更深（存储键 altStyle，默认 1）
        case atEmails             // 2026-12-10：@键短语（最多 5 个邮箱，存储键 atEmails；在主程序里编辑）
        case punctKey             // 自定义快捷标点键位
        case idleChars            // build-26：默认候选字（没打字、没联想时候选栏的字）
        case about                // 版本、特征词、自造词数（build-21：名称校验不再显示）
        case help                 // 使用说明
        case padBand              // build-44：iPad 上排快捷键（只 iPad 显示，PadBandStore）
        case fuzzy                // 2026-12-13（用户）：模糊音（键盘设置「词库」里方案下面一行，点进二级页逐组开关；存储键 fuzzy）
        case edition              // build-35：码表 86 / 98（同一个键盘，存储键 tableEdition）；build-44：四选一（NqTable）；build-49：加临时拼音
    }
    struct Section { let title: String; let footer: String?; let rows: [Row] }

    static let sections: [Section] = [
        Section(title: "输入", footer: "自造词和调频只存在本机。点 ⓘ 看说明。",
                rows: [.edition, .incognito] + ["clipHistory", "cleanURL", "spaceAssoc"].map { .option($0) } + [.atEmails]),
        Section(title: "联想", footer: nil,
                rows: ["assoc", "emojiCand"].map { .option($0) } + [.idleChars]),
        Section(title: "键盘与外观", footer: "按键声音需在系统“声音与触感 › 键盘反馈”里打开。震动反馈需要打开“完全访问”。",
                rows: [.layout, .option("zhUpper"), .option("numRow"), .altStyle, .option("autoCap"), .option("apostrophe"), .skin, .skinPack, .customColor, .clicks, .haptic]),
        Section(title: "标点", footer: nil,
                rows: [.punctKey, .padBand]),
        Section(title: "关于", footer: nil, rows: [.about, .help]),
    ]

    /// build-44：按设备取分组——「上排快捷键」只在 iPad 上出现
    static func sections(pad: Bool) -> [Section] {
        sections.map { Section(title: $0.title, footer: $0.footer, rows: $0.rows.filter { pad || $0 != .padBand }) }
    }

    /// 2026-12-07（用户：键盘里的设置也按底栏分组）：底部四个标签，同主程序 输入 / 外观 / 词库 / 关于
    struct Tab { let title: String; let icon: String; let sections: [Section] }
    static func tabs(pad: Bool) -> [Tab] {
        let all = sections(pad: pad)
        func sec(_ t: String) -> Section? { all.first { $0.title == t } }
        var input: [Section] = []
        if let s = sec("输入") { input.append(Section(title: s.title, footer: "点 ⓘ 看说明。", rows: s.rows.filter { $0 != .edition })) }
        if let s = sec("联想") { input.append(s) }
        if let s = sec("标点") { input.append(s) }
        return [
            Tab(title: "输入", icon: "keyboard", sections: input),
            Tab(title: "外观", icon: "paintpalette", sections: sec("键盘与外观").map { [$0] } ?? []),
            Tab(title: "词库", icon: "books.vertical", sections: [Section(title: "拼音方案", footer: "点选立即生效。选微软、搜狗、紫光双拼时，26 键 L 右边多一个分号键；九宫格：拼音时用全拼，选一号 / 二号词库时按词库编码。", rows: [.edition, .fuzzy])]),
            Tab(title: "关于", icon: "info.circle", sections: sec("关于").map { [$0] } ?? []),
        ]
    }

    /// 界面风格名字，下标 = 存值（0 经典 1 可爱粉色 2 海洋蓝 3 自定义 4 彩虹 5 极光幻彩）；列表显示顺序见 ColorThemes.styleOrder
    /// （经典 可爱粉色 海洋蓝 彩虹 极光幻彩 自定义）。2026-12-13：彩色主题接在后面，老用户存的 0～3 意思不变
    static let skinNames = ["经典", "可爱粉色", "海洋蓝", "自定义", "彩虹", "极光幻彩"]
    /// 按显示顺序的名字 / 存值（主程序、键盘设置共用）
    static var skinChoices: [(value: Int, name: String)] { ColorThemes.styleOrder.map { ($0, skinNames[$0]) } }

    // build-35（用户 2026-10-31）：设置页配色——仿 iPhone 自带设置，每组一个颜色（组标题用这个颜色），
    // 每行前面一个同色圆角小方块 + 白色 SF Symbol。键盘（UIKit）和主程序（SwiftUI）共用这里的数据，只用 Foundation。
    /// 组的颜色（0～1 的 RGB）：输入 蓝、猜词与联想 橙、键盘与外观 紫、标点 绿、关于 灰
    static func tint(_ section: String) -> (r: Double, g: Double, b: Double) {
        switch section {
        case "输入": return (0.00, 0.48, 1.00)        // systemBlue
        case "联想": return (1.00, 0.58, 0.00)        // systemOrange
        case "键盘与外观": return (0.69, 0.32, 0.87)   // systemPurple
        case "标点": return (0.20, 0.78, 0.35)        // systemGreen
        case "拼音方案": return (0.19, 0.69, 0.78)    // systemTeal（2026-12-07 词库标签）
        default: return (0.56, 0.56, 0.58)            // systemGray
        }
    }
    /// 每行的图标（SF Symbols，iOS 15 起都有）
    static func icon(_ row: Row) -> String {
        switch row {
        case .option(let k):
            switch k {
            case "phrase": return "text.bubble"
            case "stepHint": return "list.bullet"
            case "codeHint": return "character.cursor.ibeam"
            case "spaceDup": return "space"
            case "enterEnglish": return "return"
            case "noEmptyLock": return "lock.open"
            case "userFirst": return "person.crop.circle"
            case "autoFreq": return "arrow.up.arrow.down"
            case "spaceAssoc": return "text.append"
            case "assoc": return "link"
            case "guessEmpty": return "questionmark.circle"
            case "guessDup": return "plus.circle"
            case "guessUniq": return "sparkles"
            case "adjFix": return "hand.point.up.left"
            case "emojiCand": return "face.smiling"
            case "clipHistory": return "doc.on.clipboard"
            case "cleanURL": return "link.badge.plus"
            case "zhUpper": return "textformat.size"
            case "numRow": return "textformat.123"
            case "autoCap": return "textformat"
            case "apostrophe": return "character.cursor.ibeam"
            default: return "switch.2"
            }
        case .layout: return "keyboard"
        case .skin: return "paintbrush"
        case .skinPack: return "photo"
        case .customColor: return "paintpalette"
        case .clicks: return "speaker.wave.2"
        case .haptic: return "iphone.radiowaves.left.and.right"
        case .incognito: return "eye.slash"
        case .atEmails: return "at"
        case .altStyle: return "textformat.superscript"
        case .punctKey: return "textformat"
        case .padBand: return "ellipsis.rectangle"
        case .idleChars: return "character"
        case .fuzzy: return "waveform"
        case .edition: return "tablecells"      // 2026-12-07：原 "number"（#）在圆角方块里偏下
        case .about: return "info.circle"
        case .help: return "book"
        }
    }
}

/// build-35：86 / 98 两套码表（一个键盘，设置「码表：86 / 98」，默认 86）
/// build-51（用户 2026-11-10）：加新世纪五笔，值 6（Nqwb06.MB / Pinyin06.nqpy / 文件夹 Nqwb06）。
/// 旧版本读到 6 当 86（tableEdition 的 getter 只认 86 / 98），降级安全。
enum NqEdition {
    static let wb06 = 6
    static let all = [86, 98, 6]
    /// 显示名。2026-12-10 念青拼音：一律「念青拼音」（五笔的 念青五笔 / 念青五笔98 / 念青五笔新世纪 已删）
    static func name(_ e: Int) -> String { NqApp.name }
    // build-51：版本特征词（鸿蒙 iaap / 星链 jtql）不再显示，feature() 已删（上架版不加特征词，用户 2026-11-10）
    /// 码表 / 拼音库资源名、自造词文件夹名
    static func tableName(_ e: Int) -> String { e == 98 ? "Nqwb98" : e == 6 ? "Nqwb06" : "Nqwb86" }
    static func pinyinName(_ e: Int) -> String { e == 98 ? "Pinyin98" : e == 6 ? "Pinyin06" : "Pinyin" }
    /// 合法值（86 / 98 / 6），别的一律当 86
    static func normalized(_ e: Int) -> Int { e == 98 || e == 6 ? e : 86 }
    /// 2026-12-10 念青拼音：没有五笔码表可选，底层编号（86 / 98 / 6）一律显示当前拼音方案
    static func label(_ e: Int) -> String { NqPrefs.pinyinLabel }
}

/// build-44（用户 2026-11-01 23:18）：键盘「码表」四选一——86五笔 / 98五笔 / 一号词库 / 二号词库（未导入的不出现）。
/// 值：86、98 = 内置五笔（存储键 tableEdition，同 build-35）；1、2 = 导入的一号 / 二号词库（存储键 tableSlot，0 = 不用）。
/// 各自的自造词、词序存在自己的文件夹（Nqwb86、Nqwb98、NqwbSlot1、NqwbSlot2）。
/// build-49（用户 2026-11-07）：加「临时拼音」——86五笔 / 98五笔 / 临时拼音 / 一号词库 / 二号词库（一号、二号未导入的不出现）。
/// 值 3 = 临时拼音（存储键 tableSlot = 3；旧版本读到 3 当 0，回落到 86 / 98 五笔，安全）。底层五笔仍是 tableEdition（86 / 98）：
/// 引擎照常打开那套五笔（自造词 / 词序文件夹也是它的），键盘中文 26 键直接进拼音状态，候选显示这套五笔的编码。
/// 2026-12-10 念青拼音（独立 App，分支 nqpy）：和念青五笔同一套代码，这里打开 = 只有拼音（全拼 / 双拼），
/// 不出五笔候选、不做五笔反查；九宫格 2026-12-10 起用 Core/nqpy.c（全拼；2026-12-13 选一号 / 二号词库时走码表九宫格 nq_t9w_*）
enum NqApp {
    static let pinyinOnly = true
    static let name = "念青拼音"
}

enum NqTable {
    static let pinyin = 3
    static let all = [86, 98, 6, 3, 1, 2]
    static func isSlot(_ t: Int) -> Bool { t == 1 || t == 2 }
    static func isPinyin(_ t: Int) -> Bool { t == pinyin }
    /// build-49：设置里列出的码表（顺序 86 / 98 / 临时拼音 / 一号 / 二号；一号、二号只在 available 里有时出现）
    static func shown(available: Set<Int>) -> [Int] {
        [86, 98, 6, pinyin] + [1, 2].filter { available.contains($0) }      // build-51：加新世纪（6），最多六段
    }
    /// build-51（用户 2026-11-11 00:00）：一号、二号都导入（六段）而一行摆不下（字号要小于 0.6 倍）时，不列新世纪；
    /// 正选着新世纪时照列（不然看不到当前选的是哪个）。fits = 这组码表的短名在这一行里摆得下
    static func shown(available: Set<Int>, selected: Int, fits: ([Int]) -> Bool) -> [Int] {
        let all = shown(available: available)
        guard all.count >= 6, selected != NqEdition.wb06, !fits(all) else { return all }
        return all.filter { $0 != NqEdition.wb06 }
    }
    /// build-49（用户 2026-11-07 18:45）：一号 / 二号词库可改名（NqPrefs.slotName，主程序导入词库页改）；没设 = 这个默认名
    static func defaultLabel(_ t: Int) -> String {
        switch t {
        case 1: return "一号词库"
        case 2: return "二号词库"
        case 3: return NqPrefs.pinyinLabel        // 2026-12-10（用户）：全拼 / 双拼-小鹤 …
        default: return NqEdition.label(t)
        }
    }
    static func label(_ t: Int) -> String {
        if isSlot(t), let n = NqPrefs.slotName(t) { return n }
        return defaultLabel(t)
    }
    /// 设置里分段控件上的短名。build-49：词库名 = 自定义名（放不下时分段控件自己缩小字号再截断）
    static func short(_ t: Int) -> String {
        switch t {
        case 1, 2: return label(t)
        case 3: return NqPrefs.pinyinLabel
        default: return NqPrefs.pinyinLabel      // 2026-12-10 念青拼音：没有五笔码表
        }
    }
    /// 键盘文件夹名（自造词 / 词序 / 导入副本）；导入文件名 = 这个 + ".import.txt"
    /// build-49：临时拼音 = 底层五笔（tableEdition）的文件夹
    static func dirName(_ t: Int) -> String {
        switch t {
        case 1: return "NqwbSlot1"
        case 2: return "NqwbSlot2"
        case 3: return NqEdition.tableName(NqPrefs.tableEdition)
        default: return NqEdition.tableName(t)
        }
    }
}

/// 键盘和主程序都要读写的其它设置（不是开关的）
enum NqPrefs {
    static var p: SharedPrefs { .shared }
    /// build-35：码表 86 / 98（存储键 tableEdition，默认 86；别的值一律当 86）
    static var tableEdition: Int {
        get { NqEdition.normalized(p.integer(forKey: "tableEdition")) }          // build-51：86 / 98 / 6
        set { p.set(NqEdition.normalized(newValue), forKey: "tableEdition") }
    }
    /// build-44：选了一号 / 二号词库（存储键 tableSlot：0 = 没选，用 tableEdition 的 86 / 98 五笔）
    /// build-49：3 = 临时拼音（底层五笔仍是 tableEdition）。别的值一律当 0
    static var tableSlot: Int {
        get { let v = p.integer(forKey: "tableSlot"); return v == 1 || v == 2 || v == 3 ? v : 0 }
        set { p.set(newValue == 1 || newValue == 2 || newValue == 3 ? newValue : 0, forKey: "tableSlot") }
    }
    /// build-49（用户 2026-11-07 18:45）：一号 / 二号词库的自定义名称（存储键 slotName1 / slotName2，主程序导入词库页改；
    /// 键盘里同其它设置：开着完全访问时读到主程序改的，没开时用默认名）。去首尾空白、去换行；空 = 默认名。
    /// 长度（用户 18:54 最终定）：不限字数，摆得下就行——只留防误输入的宽松上限 16 个字符（Character）；
    /// 各显示处放不下时自动缩小字号（空格键 adjustsFontSizeToFitWidth、分段控件 FitSegmentedControl，最小 0.6 / 0.5 倍）再截断，不改按键布局
    static let slotNameMax = 16
    static func normalizedSlotName(_ s: String) -> String {
        let one = s.components(separatedBy: .newlines).joined()
        return String(one.trimmingCharacters(in: .whitespacesAndNewlines).prefix(slotNameMax))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// 自定义名称；没设、空、或和默认名一样 = nil
    static func slotName(_ slot: Int) -> String? {
        guard NqTable.isSlot(slot), let s = p.object(forKey: "slotName\(slot)") as? String else { return nil }
        let n = normalizedSlotName(s)
        return n.isEmpty || n == NqTable.defaultLabel(slot) ? nil : n
    }
    /// 改名（空 = 恢复默认名；删除词库时主程序传 "" 清掉）
    static func setSlotName(_ slot: Int, _ name: String) {
        guard NqTable.isSlot(slot) else { return }
        let n = normalizedSlotName(name)
        p.set(n == NqTable.defaultLabel(slot) ? "" : n, forKey: "slotName\(slot)")
    }
    /// build-44：设置里选的码表（86 / 98 / 1 / 2）；选的词库没导入（available 里没有）就退回 86 / 98 五笔
    /// build-49：选了临时拼音 = 3（不看 available）
    static func selectedTable(available: Set<Int>) -> Int {
        if NqApp.pinyinOnly {
            // 念青拼音：拼音（全拼 / 双拼）；2026-12-13 起可选导入的一号 / 二号词库（选了但没导入 = 拼音）
            let s = tableSlot
            return NqTable.isSlot(s) && available.contains(s) ? s : NqTable.pinyin
        }
        let s = tableSlot
        if s == NqTable.pinyin { return s }
        return s != 0 && available.contains(s) ? s : tableEdition
    }
    /// build-49：引擎要打开的码表（86 / 98 / 1 / 2）：临时拼音 = 底层五笔 tableEdition，其余同 selectedTable
    static func engineTable(available: Set<Int>) -> Int {
        if NqApp.pinyinOnly {                               // 念青拼音：拼音时 C 引擎只处理标点等（nq_open_punct，记作 86）；一号 / 二号词库 = 它自己
            let t = selectedTable(available: available)
            return NqTable.isSlot(t) ? t : 86
        }
        let t = selectedTable(available: available)
        return NqTable.isPinyin(t) ? tableEdition : t
    }
    /// build-44：设置四选一：86 / 98 → tableEdition 并清掉 tableSlot；1 / 2 → tableSlot（tableEdition 不动，仍是垫底的五笔）
    /// build-49：3（临时拼音）→ tableSlot = 3（tableEdition 不动，决定用哪套五笔编码和拼音数据）
    static func selectTable(_ t: Int) {
        if NqTable.isSlot(t) || NqTable.isPinyin(t) { tableSlot = t } else { tableEdition = t; tableSlot = 0 }
    }
    /// build-44：老用户迁移——第一次（tableSlot 还没存过）时，原来用的那套 86 / 98 带着导入词库（legacy 里有），
    /// 就改选对应的一号 / 二号词库，打字和 build-43 一样；否则记 0。只做一次（存过就不再改）。
    static func migrateSlotSelection(legacy: Set<Int>) {
        guard p.object(forKey: "tableSlot") == nil else { return }
        let ed = tableEdition
        tableSlot = legacy.contains(ed) ? ImportDict.slotForLegacy(ed) : 0
    }
    /// 界面风格：0 经典（跟随系统深浅色）1 可爱粉色 2 海洋蓝 3 自定义 4 彩虹 5 极光幻彩（2026-12-13，4 / 5 也跟随系统深浅色）
    static var skin: Int { get { p.integer(forKey: "skin") } set { p.set(newValue, forKey: "skin") } }
    /// 1.0.1 皮肤：""（默认）= 无，其余 = SkinCatalog.builtIn 的 id（不认识的值当无，见 SkinCatalog.normalized）
    static var skinPack: String { get { (p.object(forKey: "skinPack") as? String) ?? "" } set { p.set(newValue, forKey: "skinPack") } }
    /// 中文键盘布局 false = 26 键（默认） true = 九宫格
    static var t9: Bool { get { p.bool(forKey: "t9") } set { p.set(newValue, forKey: "t9") } }
    /// 2026-12-10（用户）：拼音方案 0 = 全拼，1～8 = 双拼（ShuangpinData.names：小鹤 自然码 微软 搜狗 智能ABC 拼音加加 紫光 国标）
    static var shuangpin: Int {
        get { min(ShuangpinData.names.count - 1, max(0, p.integer(forKey: "shuangpin"))) }
        set { p.set(newValue, forKey: "shuangpin") }
    }
    /// 2026-12-10 模糊音（位掩码，默认 0 = 全关）：顺序同 Core/nqpy.h nqpy_set_fuzzy
    static let fuzzyPairs = ["z = zh", "c = ch", "s = sh", "n = l", "f = h", "r = l", "an = ang", "en = eng", "in = ing", "ian = iang", "uan = uang"]
    static var fuzzy: Int {
        get { p.integer(forKey: "fuzzy") & 0x7FF }
        set { p.set(newValue & 0x7FF, forKey: "fuzzy") }
    }
    /// 2026-12-13：模糊音开了几组（键盘设置「模糊音」右边显示）
    static var fuzzyCount: Int { fuzzy.nonzeroBitCount }
    /// 2026-12-13：模糊音二级页的说明（键盘、主程序同一句）
    static let fuzzyNote = "打开的两种读音互相通用（如 z = zh 时 zongguo 也出“中国”），原音的字词排在前面。全拼、双拼、简拼和九宫格都适用。"
    /// 2026-12-13（用户）键盘 / 主程序的方案点选：0～8 = 全拼 / 双拼（同时取消一号 / 二号词库），101 / 102 = 一号 / 二号词库
    static let slotChoiceBase = 100
    static func pickScheme(_ v: Int) {
        if NqTable.isSlot(v - slotChoiceBase) { tableSlot = v - slotChoiceBase; return }
        shuangpin = v
        tableSlot = 0
    }
    /// 现在选的（available = 能用的词库；选了但没导入的词库当没选）
    static func schemeChoice(available: Set<Int>) -> Int {
        let t = selectedTable(available: available)
        return NqTable.isSlot(t) ? slotChoiceBase + t : shuangpin
    }
    /// 拼音方案的名字：全拼 / 双拼-小鹤 …
    static var pinyinLabel: String { shuangpin == 0 ? "全拼" : "双拼-" + ShuangpinData.names[shuangpin] }
    /// 2026-12-07：键盘高度（按键区倍数 0.9～1.15，默认 1），竖屏 keyScaleP、横屏 keyScaleL
    static let keyScaleRange: ClosedRange<Double> = 0.9...1.15
    static func keyScale(landscape: Bool) -> Double {
        let k = landscape ? "keyScaleL" : "keyScaleP"
        guard p.object(forKey: k) != nil else { return 1 }
        let v = p.double(forKey: k)
        return min(keyScaleRange.upperBound, max(keyScaleRange.lowerBound, v))
    }
    static func setKeyScale(_ v: Double, landscape: Bool) {
        p.set(min(keyScaleRange.upperBound, max(keyScaleRange.lowerBound, (v * 100).rounded() / 100)), forKey: landscape ? "keyScaleL" : "keyScaleP")
    }
    /// 按键声音（默认开）
    static var clicks: Bool {
        get { p.object(forKey: "clicks") == nil ? true : p.bool(forKey: "clicks") }
        set { p.set(newValue, forKey: "clicks") }
    }
    /// 2026-12-10（用户）：震动反馈 0 关（默认）/ 1 轻 / 2 中 / 3 重；只在完全访问时有效
    static let hapticNames = ["关", "轻", "中", "重"]
    /// 2026-12-10（用户）：无痕模式（默认关）：不调频、不造词、不学联想 / 常用字、不记剪贴板；空格键上显示「无痕」
    static let incognitoDetail = "打字不留痕迹：不调整候选顺序（调频）、不记用户词（分段选的词 / 整句）、不记联想和常用字、不记剪贴板。也可以在键盘工具栏（点「青」）里开关；只在你手动打开时生效。键盘里「加词」手动加词照常可用"
    static var incognito: Bool {
        get { p.bool(forKey: "incognito") }
        set { p.set(newValue, forKey: "incognito") }
    }
    /// 2026-12-10（用户）：@键短语，最多 5 个（有先后），存在 App Group（主程序里编辑；键盘要完全访问才读得到）。见 AtPhrase.swift
    static var atEmails: [String] {
        get { AtPhrase.normalize((p.object(forKey: "atEmails") as? [String]) ?? []) }
        set { p.set(AtPhrase.normalize(newValue), forKey: "atEmails") }
    }
    /// 2026-12-10（用户）：上档显示（字母键角上的小字）0 不显示 / 1 默认（原来：按键文字色 60%、10pt）/ 2 同深 / 3 更深；没存过 = 1
    static let altStyleNames = ["不显示", "默认", "同深", "更深"]
    static var altStyle: Int {
        get { p.object(forKey: "altStyle") == nil ? 1 : min(3, max(0, p.integer(forKey: "altStyle"))) }
        set { p.set(min(3, max(0, newValue)), forKey: "altStyle") }
    }
    /// 2026-12-10（用户）：独立数字行（NqOption numRow，默认关）
    static var numRow: Bool { NqOption.all.first { $0.key == "numRow" }?.isOn ?? false }
    /// 念青拼音（用户 2026-12-11）：独立数字行只在 26 键——中文布局选了九宫格时不加（中英文都不加，键盘高度不随中英切换跳）
    static var numRowActive: Bool { numRow && !t9 }
    static var haptic: Int {
        get { min(3, max(0, p.integer(forKey: "haptic"))) }
        set { p.set(min(3, max(0, newValue)), forKey: "haptic") }
    }
}

/// 2026-12-07（用户定）：预设「默认 | 我的」。切到「默认」时先把现在的设置存成「我的」，再全部恢复默认；
/// 切回「我的」时恢复存下的那份。在「默认」下改了任何一项，就算回到「我的」（改过的这份成为新的「我的」）。
/// 只管开关和外观（布局、风格、皮肤、按键声音、整图皮肤两个滑块、键盘高度）；码表、导入词库、自造词、快捷标点、默认候选字不动。
enum NqPreset {
    static let modeKey = "presetMode"          // "default" / 其余 = 我的
    static let mineKey = "presetMine"
    /// 预设管的键和默认值
    static var defaults: [String: Any] {
        var d: [String: Any] = [:]
        for o in NqOption.all { d[o.key] = o.def }
        d["t9"] = false; d["skin"] = 0; d["skinPack"] = ""; d["clicks"] = true; d["haptic"] = 0; d["altStyle"] = 1
        d["photoKeyAlpha"] = 0.5; d["photoBlur"] = 0.6; d["keyScaleP"] = 1.0; d["keyScaleL"] = 1.0
        return d
    }
    static var isDefault: Bool { (NqPrefs.p.object(forKey: modeKey) as? String) == "default" }

    /// 现在的值（没存过的取默认）
    static func snapshot() -> [String: Any] {
        var out: [String: Any] = [:]
        for (k, v) in defaults { out[k] = NqPrefs.p.object(forKey: k) ?? v }
        return out
    }
    static func useDefault() {
        guard !isDefault else { return }
        NqPrefs.p.set(snapshot(), forKey: mineKey)
        for (k, v) in defaults { NqPrefs.p.set(v, forKey: k) }
        NqPrefs.p.set("default", forKey: modeKey)
    }
    static func useMine() {
        guard isDefault else { return }
        if let m = NqPrefs.p.object(forKey: mineKey) as? [String: Any] {
            for (k, v) in m where defaults[k] != nil { NqPrefs.p.set(v, forKey: k) }
        }
        NqPrefs.p.set("mine", forKey: modeKey)
    }
    /// 在「默认」下改了某一项：算回「我的」（不恢复旧的那份，改过的就是新的「我的」）
    static func edited(_ key: String) {
        guard isDefault, defaults[key] != nil else { return }
        NqPrefs.p.set("mine", forKey: modeKey)
    }
}
