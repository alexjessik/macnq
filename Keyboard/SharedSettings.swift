import Foundation

/// build-19：鍵盤和主程式共用的設定（這個文件兩邊都編譯，只用 Foundation）。
///
/// ── 存儲 SharedPrefs ──
/// 每個設定項存成 [鍵: [值, 修改時間]]，放在兩處：
///   ① App Group 共享設定 UserDefaults(suiteName: "group.<主程式 Bundle ID>") 的 "nq.prefs"；
///   ② 本進程自己的 UserDefaults.standard 的 "nq.prefs"。
/// 讀：用到的幾處裏取修改時間新的那個；都沒有就讀 build-18 及以前直接存在 standard 裏的舊鍵（老用户的設定照常生效），
///     再沒有就是預設值。寫：用到的幾處都寫。
///
/// build-20：鍵盤裏只有 hasFullAccess（“允許完全訪問”打開）時才碰 App Group，否則只用 ②。
///   原因：蘋果規定沒有完全訪問的鍵盤不能用共享容器；念青五筆鍵盤 RequestsOpenAccess=false，所以鍵盤裏 App Group
///   本來就讀不到，去碰它只會讓 cfprefsd 報錯、甚至等待（TrollStore 安裝時 group 權限也未必真的存在）。
///   鍵盤冷啟動必須快（iOS 等不到鍵盤出現就換下一個鍵盤），所以鍵盤不再去試。
///   代價：主程式裏改的設定不會同步到鍵盤——設定請在鍵盤裏改（主程式設定頁底部寫明）。
///   沒有不需要完全訪問的共享辦法：共享容器、共享鑰匙串、剪貼板在沒有完全訪問時都不給鍵盤用。
/// 主程式（Bundle ID 不以 .keyboard 結尾）照舊讀寫 ① 和 ②。
final class SharedPrefs {
    static let shared = SharedPrefs()
    /// 能不能用 App Group。主程式 = true；鍵盤預設 false，鍵盤控制器在 viewDidLoad 裏按 hasFullAccess 設定
    /// （必須在第一次用 SharedPrefs.shared 之前設；之後改了也會在下一次 reload 時生效）。
    static var groupAllowed: Bool = !(Bundle.main.bundleIdentifier ?? "").hasSuffix(".keyboard")
    /// build-20 診斷：SharedPrefs 第一次創建的時刻和用時（Unix 秒 / 毫秒），鍵盤診斷版的啟動分段裏顯示
    private(set) static var initAt: Double = 0
    private(set) static var initMs: Double = 0
    private let storeKey = "nq.prefs"
    private let local = UserDefaults.standard
    private var group: UserDefaults? { Self.groupAllowed ? PunctKeyStore.groupDefaults : nil }
    private var cache: [String: Any] = [:]
    /// build-20：創建時的指紋（鍵盤第一次 reloadShared 用它作比較基準，不會因為“第一次”就多重設一次引擎）
    private(set) var initialFingerprint = ""

    private init() {
        let t0 = Date().timeIntervalSince1970
        reload()
        initialFingerprint = fingerprint
        Self.initAt = t0
        Self.initMs = (Date().timeIntervalSince1970 - t0) * 1000
    }

    /// 重新讀一遍（鍵盤每次彈出、主程式每次回到前台時調用）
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
        NqUnlock.reload()           // 內購解鎖標記（鍵盤：開了完全訪問才讀得到主程式寫的值）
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
        if k != NqPreset.modeKey && k != NqPreset.mineKey { NqPreset.edited(k) }    // 2026-12-07 預設：在「預設」下改了就算「我的」
    }

    /// 所有設定的“指紋”：鍵盤彈出時比較，變了才重新交給引擎 / 重排
    var fingerprint: String {
        cache.keys.sorted().map { "\($0)=\(cache[$0] ?? "")" }.joined(separator: ";") + ";nq.unlock=\(NqUnlock.isUnlocked)"
    }
}

/// 一個開關型設定項。opt = Core/nqcore.h 裏的 NQ_OPT_* 數值（主程式不編譯 C，所以這裏寫數字；
/// tools/test/lint_hittest.py 會核對兩邊一致），-1 = 不進 C 引擎、只在鍵盤界面裏用。
struct NqOption {
    let key: String
    let title: String
    let detail: String
    let opt: Int32
    let def: Bool

    /// 全部開關，預設值和 Windows 版一致（擴展設定裏只預設勾“二三碼重碼直接上屏”等）
    static let all: [NqOption] = [
        NqOption(key: "assoc", title: "詞語聯想", detail: "上屏後接着給出可能的詞", opt: 0, def: true),
        NqOption(key: "phrase", title: "詞語輸入", detail: "候選裏包括詞語", opt: 1, def: true),
        NqOption(key: "stepHint", title: "逐鍵提示", detail: "每打一碼列出以它開頭的字詞", opt: 2, def: true),
        // build-19：改名「編碼提示」（和 Windows 同名）。存儲鍵仍是 codeHint，build-18 及以前存的值照常讀出
        NqOption(key: "codeHint", title: "編碼提示", detail: "候選後面顯示剩下的編碼", opt: 3, def: true),
        NqOption(key: "spaceDup", title: "二三碼重碼空格直接上屏", detail: "關閉後二、三碼有重碼時要點候選", opt: 4, def: true),
        NqOption(key: "enterEnglish", title: "回車鍵英文上屏", detail: "打着編碼時回車把字母原樣上屏（回車鍵顯示「英文」）；關閉時回車清空編碼（顯示「清空」）", opt: 5, def: true),   // build-52（用户 2026-11-11）：預設改開
        // build-14：去掉“聯想時回車直接上屏”開關——出聯想時回車一律照常發送 / 換行（引擎 NQ_OPT_ASSOCENTER 固定 1）
        NqOption(key: "noEmptyLock", title: "取消空碼鎖定鍵盤", detail: "打出空碼時自動清掉，不用按刪除", opt: 6, def: false),
        NqOption(key: "userFirst", title: "自造詞優先", detail: "自造詞排在詞庫詞前面（第一個候選不變）", opt: 8, def: false),
        // build-19：智能調頻 = Windows「重碼自動調頻」（同一份 C 代碼 engine.c eng_select），預設關，和 Windows 預設一致：
        // 五筆靠固定詞序盲打，自動調頻會讓同碼字的位置跟着用過的字變；想要的人自己打開。繁體輸出時不調（同 Windows）
        NqOption(key: "autoFreq", title: "智能調頻", detail: "點了第 2 個及以後的重碼，下次排到第一", opt: 15, def: false),
        // build-19：空格鍵上屏聯想詞（預設關）。開 = build-13 及以前：沒在打編碼、候選欄是聯想詞時空格上屏第一個聯想字詞
        // 2026-12-03（用户）：啟用空格上屏（預設關）。開 = 滿碼和標點不頂字上屏，可連打多個字的碼（同拼音長句），空格整句上屏；只 26 鍵倉頡類碼表
        NqOption(key: "spaceCommit", title: "啟用空格上屏", detail: "滿碼和標點不再頂字上屏；可連續打多個字的碼，自動切分成句，按空格整句上屏（26 鍵倉頡、速成）", opt: -1, def: false),
        // 2026-12-06（用户）：空格上屏的子開關（預設關；空格上屏開着才顯示、才起作用）。開 = 連打的碼整串按字頻重新切分（DP），不是貪心
        NqOption(key: "spaceSeg", title: "整句切分", detail: "連打時每打一碼都把整串重新切分，按常用字選最合理的斷法（如 hqikbmolddnidup → 我有一個夢想），編碼條即時顯示；超過五碼才切分，五碼以內照常鄰鍵矯正（倉頡五代、三代）", opt: -1, def: false),
        // 2026-12-04（用户）：萬能鍵 z 開關（預設開 = 原樣）。關 = 倉頡五代 / 三代改用 NqCj5Z.MB / NqCj3Z.MB：z 是普通碼元，可打 zx 開頭的三代符號碼（zxab ，）；zz 臨時注音照常
        NqOption(key: "zWild", title: "萬能鍵 z", detail: "z 可代替任一碼查字。關閉後 z 是普通碼，可用 zx 開頭的符號碼輸入標點（如 zxab 為「，」、zxcd 為「「」）；zz 臨時注音照常（倉頡五代、三代）", opt: -1, def: true),
        NqOption(key: "spaceAssoc", title: "空格鍵上屏聯想詞", detail: "沒打編碼、出聯想時，空格上屏第一個聯想字詞", opt: -1, def: false),
        // build-18：和 Windows 3.1.0 r16 同名、同預設值的三個猜詞開關
        NqOption(key: "guessEmpty", title: "空碼猜詞", detail: "滿碼（倉頡 5 碼、速成 2 碼）空碼時列出猜詞庫的詞（最多 10 個），空格上屏第一個", opt: 12, def: true),
        NqOption(key: "guessDup", title: "重碼補詞", detail: "滿碼有 2～5 個重碼時，緊接重碼補猜詞，連同重碼最多 9 個", opt: 13, def: true),
        // build-54（用户 2026-11-14）：中文狀態 26 鍵字母鍵顯示大寫（預設開 = 以前的樣子）；關了顯示小寫，和英文狀態未按 Shift 時一樣。只改鍵帽，不進 C 引擎
        NqOption(key: "zhUpper", title: "中文鍵盤字母大寫", detail: "打開後中文 26 鍵和九宮格顯示大寫字母", opt: -1, def: false),   // 1.0.1（用户 2026-11-18）：預設改關，用小寫；隻影響沒手動設過的人
        // 用户 2026-11-17：英文狀態參考系統鍵盤 / Word——段首、句首自動大寫，單獨的 i 改 I，dont → don’t 補撇號。按輸入框自己的設定，密碼框不動
        // 念青倉頡：中文 26 鍵顯示字根（日月金木…），鍵角可另顯示小英文字母（預設開）
        NqOption(key: "cjLatin", title: "字根鍵顯示英文字母", detail: "中文鍵盤的字根鍵右下角顯示對應的小寫英文字母", opt: -1, def: true),
        NqOption(key: "splitPunct", title: "「，」「空格」「。」分開三鍵", detail: "中文底行逗號、空格、句號各一鍵，空格居中；「符」收進「，」長按最左，第三排左邊改為上檔鍵（iPhone 無地球鍵機型；注音大千除外）", opt: -1, def: false),
        NqOption(key: "autoCap", title: "英文自動大寫", detail: "段首、句首首字母自動大寫，獨立的 i 自動轉換為 I", opt: -1, def: true),
        NqOption(key: "apostrophe", title: "英文縮寫補撇號", detail: "dont 自動改為 don’t，isnt 改為 isn’t；改完立即按刪除可撤回", opt: -1, def: true),
        // 2026-12-05（用户《倉頡邻键矫正方案_最终版》）：鄰鍵矯正，預設開。只在鍵盤界面裏用，不進 C 引擎
        NqOption(key: "adjFix", title: "鄰鍵矯正", detail: "按偏到左右或上下鄰鍵時，試換鄰鍵，列出標有「鄰」的字或詞：空碼（三至五碼）和五碼沒有單字時排在猜詞前；四、五碼候選不超過 5 個時接在正確候選和猜詞後面（倉頡五代、三代及導入詞庫，不含萬能鍵 z）", opt: -1, def: true),
        NqOption(key: "guessUniq", title: "無重碼猜詞", detail: "滿碼唯一時也補猜詞；補上了就不自動上屏", opt: 14, def: false),
        // 1.0.1：表情候選（交接說明 三 C，預設關，先給委託人試；2026-12-07 用户（同五筆）：改預設開）。只在鍵盤界面裏用，不進 C 引擎
        NqOption(key: "emojiCand", title: "候選欄顯示表情", detail: "候選詞正好是表情的名稱時（如 游泳、熊貓），在編碼條右側列出表情（每個詞最多 2 個），點按即輸入", opt: -1, def: true),
        // build-71（用户 2026-11-30）：剪貼板記錄，預設關；要完全取用（iOS 只讓開了完全取用的鍵盤讀剪貼板）。只存鍵盤自己的 UserDefaults，不進 App Group
        NqOption(key: "clipHistory", title: "剪貼板記錄", detail: "需開啟「允許完全取用」。記住最近複製的 20 條文字（只存在本機），在常用語面板的「剪貼板」頁點按上屏；關閉後清除記錄", opt: -1, def: false),
        NqOption(key: "numRow", title: "獨立數字行", detail: "字母鍵盤上方加一行 1～0，點按直接輸入數字（打着編碼時先上屏）；鍵盤會高出一行。九宮格、數字頁和注音（大千排）不加", opt: -1, def: false),
        // 2026-12-10（用户，同五筆）：粘貼時去除網址追蹤參數，預設開（URLClean.swift）
        NqOption(key: "cleanURL", title: "貼上時去除網址追蹤參數", detail: "用鍵盤裏的「貼上」、點剪貼板記錄上屏、記進剪貼板記錄時，去掉網址裏的 utm_*、fbclid、spm、share_source、vd_source 等追蹤參數（只在本機刪固定名單裏的參數，其餘不動）。系統的貼上不受影響", opt: -1, def: true),
    ]

    var isOn: Bool {
        // build-30 曾取消「回車把編碼字母上屏」；build-35（用户 2026-10-31）恢復為設定項，預設關（回車清空編碼）。
        // 存儲鍵改名 enterEnglish：build-29 及以前存的 enterRaw 不再讀。
        // build-52（用户 2026-11-11）：enterEnglish 預設改開（回車把編碼字母原樣上屏）。隻影響沒手動設過的人
        // （存儲裏沒有這個鍵 → 取 def）；手動打開 / 關閉過的值存着，照舊按存的值，不改
        let p = SharedPrefs.shared
        return p.object(forKey: key) == nil ? def : p.bool(forKey: key)
    }
}

/// build-19：設定頁的分組（鍵盤裏的設定和主程式的全屏設定用同一套分組、標題、腳註）
enum NqSettingsLayout {
    enum Row: Equatable {
        case option(String)       // NqOption.key
        case layout               // 中文鍵盤佈局：26 鍵 / 九宮格
        case keyface              // 2026-12-03 中文鍵面：字根（預設）/ 大寫字母 / 小寫字母（NqPrefs.cjFace）
        case conv                 // 2026-12-03 簡繁轉換：不轉換 / 轉為簡體 / 轉為繁體（NqPrefs.conv）
        case skin                 // 界面風格
        case skinPack             // 1.0.1：皮膚（無 / 內置皮膚，SkinCatalog；存儲鍵 skinPack）
        case customColor          // 自定義顏色（只能在鍵盤裏挑）
        case clicks               // 按鍵聲音
        case incognito            // 2026-12-10：無痕模式（存儲鍵 incognito）
        case haptic               // 2026-12-10：震動反饋 關 / 輕 / 中 / 重（要完全訪問）
        case altStyle             // 2026-12-10：上檔顯示 不顯示 / 預設 / 同深 / 更深（存儲鍵 altStyle，預設 1）
        case atEmails             // 2026-12-10：@鍵短語（最多 5 個郵箱，存儲鍵 atEmails；在主程式裏編輯）
        case punctKey             // 自定義快捷標點鍵位
        case idleChars            // build-26：預設候選字（沒打字、沒聯想時候選欄的字）
        case about                // 版本、特徵詞、自造詞數（build-21：名稱校驗不再顯示）
        case help                 // 使用說明
        case padBand              // build-44：iPad 上排快捷鍵（只 iPad 顯示，PadBandStore）
        case edition              // build-35：碼表 86 / 98（同一個鍵盤，存儲鍵 tableEdition）；build-44：四選一（NqTable）；build-49：加臨時拼音
    }
    struct Section { let title: String; let footer: String?; let rows: [Row] }

    static let sections: [Section] = [
        Section(title: "輸入", footer: "各碼表的自造詞、詞序分開保存。點 ⓘ 看說明。",
                rows: [.edition, .conv, .incognito] + ["spaceCommit", "spaceSeg", "zWild", "phrase", "clipHistory", "cleanURL", "stepHint", "codeHint", "spaceDup", "enterEnglish", "noEmptyLock", "userFirst", "autoFreq", "spaceAssoc"].map { .option($0) }),
        Section(title: "猜詞與聯想", footer: "猜的詞不會自動存成自造詞。",
                rows: ["assoc", "guessEmpty", "guessDup", "guessUniq", "adjFix", "emojiCand"].map { .option($0) } + [.idleChars]),   // 1.0.1：emojiCand（現在的設定頁沒有「候選」組，放在這一組）
        Section(title: "鍵盤與外觀", footer: "按鍵聲音需在系統「聲音與觸覺 › 鍵盤回饋」裏開啟。震動反饋需要開啟「允許完全取用」。",
                rows: [.layout, .keyface, .option("cjLatin"), .option("splitPunct"), .option("numRow"), .altStyle, .option("autoCap"), .option("apostrophe"), .skin, .skinPack, .customColor, .clicks, .haptic]),
        Section(title: "標點", footer: nil,
                rows: [.punctKey, .padBand]),
        Section(title: "關於", footer: nil, rows: [.about, .help]),
    ]

    /// build-44：按設備取分組——「上排快捷鍵」只在 iPad 上出現
    static func sections(pad: Bool) -> [Section] {
        sections.map { Section(title: $0.title, footer: $0.footer, rows: $0.rows.filter { pad || $0 != .padBand }) }
    }

    /// 2026-12-07（用户，同五筆：鍵盤裏的設定也按底欄分組）：底部四個標籤，同主程式 輸入 / 外觀 / 詞庫 / 關於
    struct Tab { let title: String; let icon: String; let sections: [Section] }
    static func tabs(pad: Bool) -> [Tab] {
        let all = sections(pad: pad)
        func sec(_ t: String) -> Section? { all.first { $0.title == t } }
        var input: [Section] = []
        if let s = sec("輸入") { input.append(Section(title: s.title, footer: "點 ⓘ 看說明。", rows: s.rows.filter { $0 != .edition })) }
        if let s = sec("猜詞與聯想") { input.append(s) }
        if let s = sec("標點") { input.append(s) }
        return [
            Tab(title: "輸入", icon: "keyboard", sections: input),
            Tab(title: "外觀", icon: "paintpalette", sections: sec("鍵盤與外觀").map { [$0] } ?? []),
            Tab(title: "詞庫", icon: "books.vertical", sections: [Section(title: "碼表", footer: "各碼表的自造詞、詞序分開保存。", rows: [.edition])]),
            Tab(title: "關於", icon: "info.circle", sections: sec("關於").map { [$0] } ?? []),
        ]
    }

    /// 界面風格名字，下標 = 存值（0 經典 1 可愛粉色 2 海洋藍 3 自定義 4 彩虹 5 極光幻彩）；列表顯示順序見 ColorThemes.styleOrder
    /// （經典 可愛粉色 海洋藍 彩虹 極光幻彩 自定義）。2026-12-13：彩色主題接在後面，老用戶存的 0～3 意思不變
    static let skinNames = ["經典", "可愛粉色", "海洋藍", "自定義", "彩虹", "極光幻彩"]
    /// 按顯示順序的名字 / 存值（主程序、鍵盤設定共用）
    static var skinChoices: [(value: Int, name: String)] { ColorThemes.styleOrder.map { ($0, skinNames[$0]) } }

    // build-35（用户 2026-10-31）：設定頁配色——仿 iPhone 自帶設定，每組一個顏色（組標題用這個顏色），
    // 每行前面一個同色圓角小方塊 + 白色 SF Symbol。鍵盤（UIKit）和主程式（SwiftUI）共用這裏的數據，只用 Foundation。
    /// 組的顏色（0～1 的 RGB）：輸入 藍、猜詞與聯想 橙、鍵盤與外觀 紫、標點 綠、關於 灰
    static func tint(_ section: String) -> (r: Double, g: Double, b: Double) {
        switch section {
        case "輸入": return (0.00, 0.48, 1.00)        // systemBlue
        case "猜詞與聯想": return (1.00, 0.58, 0.00)   // systemOrange
        case "鍵盤與外觀": return (0.69, 0.32, 0.87)   // systemPurple
        case "標點": return (0.20, 0.78, 0.35)        // systemGreen
        case "碼表": return (0.19, 0.69, 0.78)        // systemTeal（2026-12-07 詞庫標籤）
        default: return (0.56, 0.56, 0.58)            // systemGray
        }
    }
    /// 每行的圖標（SF Symbols，iOS 15 起都有）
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
            case "spaceCommit": return "space"
            case "spaceSeg": return "scissors"
            case "zWild": return "asterisk"
            case "assoc": return "link"
            case "guessEmpty": return "questionmark.circle"
            case "guessDup": return "plus.circle"
            case "guessUniq": return "sparkles"
            case "adjFix": return "hand.point.up.left"
            case "splitPunct": return "rectangle.split.3x1"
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
        case .conv: return "character.bubble"
        case .keyface: return "keyboard"
        case .skin: return "paintbrush"
        case .skinPack: return "photo"
        case .customColor: return "paintpalette"
        case .clicks: return "speaker.wave.2"
        case .incognito: return "eye.slash"
        case .haptic: return "iphone.radiowaves.left.and.right"
        case .atEmails: return "at"
        case .altStyle: return "textformat.superscript"
        case .punctKey: return "textformat"
        case .padBand: return "ellipsis.rectangle"
        case .idleChars: return "character"
        case .edition: return "tablecells"      // 2026-12-07：原 "number"（#）在圓角方塊裏偏下
        case .about: return "info.circle"
        case .help: return "book"
        }
    }
}

/// build-35：86 / 98 兩套碼表（一個鍵盤，設定「碼表：86 / 98」，預設 86）
/// build-51（用户 2026-11-10）：加新世紀五筆，值 6（Nqwb06.MB / Pinyin06.nqpy / 資料夾 Nqwb06）。
/// 舊版本讀到 6 當 86（tableEdition 的 getter 只認 86 / 98），降級安全。
enum NqEdition {
    // 念青倉頡（2026-11-26）：沿用五筆的「碼表」切換機制，86 = 倉頡（NqCj5.MB），98 = 速成（NqQuick.MB）；
    // 存儲鍵 tableEdition 不變（新 App Group，與五筆不共用）。五筆 98 / 新世紀不再提供；wb06 只為舊代碼留着，不在 all 裏。
    static let cj = 86
    static let cj3 = 83        // 倉頡三代（2026-11-26，NqCj3.MB；舊版本讀到 83 當 86，降級安全）
    static let quick = 98
    static let wb06 = 6
    static let all = [86, 83, 98]
    /// 顯示名
    static func name(_ e: Int) -> String { e == 98 ? "速成" : e == 83 ? "倉頡三代" : "倉頡五代" }     // 空格鍵上的名字（2026-11-26 改名：不用「念青」；2026-11-28 五代顯示「倉頡五代」，與三代對稱、同商店截圖）
    /// 碼表資源名、自造詞資料夾名（與五筆不同名）
    static func tableName(_ e: Int) -> String { e == 98 ? "NqQuick" : e == 83 ? "NqCj3" : "NqCj5" }
    /// 2026-12-04：碼表資源名（zKey = 萬能鍵關閉：倉頡五代 / 三代用 NqCj5Z / NqCj3Z；速成沒有 z 版）。自造詞資料夾仍用 tableName
    static func resourceName(_ e: Int, zKey: Bool) -> String { zKey && e != 98 ? tableName(e) + "Z" : tableName(e) }
    /// 拼音庫：倉頡版不帶（資源不存在 → 不開拼音）
    static func pinyinName(_ e: Int) -> String { e == 98 ? "NqQuickPinyin" : e == 83 ? "NqCj3Pinyin" : "NqCjPinyin" }
    /// 合法值（86 / 83 / 98），別的一律當 86（預設倉頡五代）
    static func normalized(_ e: Int) -> Int { e == 98 || e == 83 ? e : 86 }
    static func label(_ e: Int) -> String { e == 98 ? "速成" : e == 83 ? "倉頡三代" : "倉頡五代" }
    /// 猜詞數據資源名（同一詞庫，各按自己的碼）
    static func guessName(_ e: Int) -> String { e == 83 ? "NqCj3Guess" : "NqCjGuess" }
    /// 滿碼碼長：倉頡 5、速成 2
    static func fullLength(_ e: Int) -> Int { e == 98 ? 2 : 5 }
}

/// build-44（用户 2026-11-01 23:18）：鍵盤「碼表」四選一——86五筆 / 98五筆 / 一號詞庫 / 二號詞庫（未導入的不出現）。
/// 值：86、98 = 內置五筆（存儲鍵 tableEdition，同 build-35）；1、2 = 導入的一號 / 二號詞庫（存儲鍵 tableSlot，0 = 不用）。
/// 各自的自造詞、詞序存在自己的資料夾（Nqwb86、Nqwb98、NqwbSlot1、NqwbSlot2）。
/// build-49（用户 2026-11-07）：加「臨時拼音」——86五筆 / 98五筆 / 臨時拼音 / 一號詞庫 / 二號詞庫（一號、二號未導入的不出現）。
/// 值 3 = 臨時拼音（存儲鍵 tableSlot = 3；舊版本讀到 3 當 0，回落到 86 / 98 五筆，安全）。底層五筆仍是 tableEdition（86 / 98）：
/// 引擎照常打開那套五筆（自造詞 / 詞序資料夾也是它的），鍵盤中文 26 鍵直接進拼音狀態，候選顯示這套五筆的編碼。
enum NqTable {
    static let pinyin = 3
    /// 念青倉頡（2026-11-26）：注音（大千）4、粵拼 5——存在 tableSlot（同臨時拼音：引擎仍打開 tableEdition 的倉頡碼表墊底，
    /// 管聯想 / 自造詞 / 打繁出簡；鍵盤 Swift 層 Phonetic.swift 查 NqZhuyin.dat / NqJyut.dat）。舊版本讀到 4 / 5 當 0，回落到倉頡，安全。
    static let zhuyin = 4
    static let jyut = 5
    static let all = [86, 83, 98, 6, 3, 1, 2, 4, 5]
    static func isSlot(_ t: Int) -> Bool { t == 1 || t == 2 }
    static func isPinyin(_ t: Int) -> Bool { t == pinyin }
    static func isPhonetic(_ t: Int) -> Bool { t == zhuyin || t == jyut }
    /// build-49：設定裏列出的碼表（順序 86 / 98 / 臨時拼音 / 一號 / 二號；一號、二號只在 available 裏有時出現）
    static func shown(available: Set<Int>) -> [Int] {
        let available = NqUnlock.slots(available)       // 內購：未解鎖時不列導入的一號 / 二號詞庫
        return [86, 83, 98, 4, 5] + [1, 2].filter { available.contains($0) }  // 念青倉頡：倉頡五代 / 倉頡三代 / 速成 / 注音 / 粵拼 / 一號 / 二號（不帶臨時拼音、新世紀）
    }
    /// build-51（用户 2026-11-11 00:00）：一號、二號都導入（六段）而一行擺不下（字號要小於 0.6 倍）時，不列新世紀；
    /// 正選着新世紀時照列（不然看不到當前選的是哪個）。fits = 這組碼表的短名在這一行裏擺得下
    static func shown(available: Set<Int>, selected: Int, fits: ([Int]) -> Bool) -> [Int] {
        let all = shown(available: available)
        guard all.count >= 6, selected != NqEdition.wb06, !fits(all) else { return all }
        return all.filter { $0 != NqEdition.wb06 }
    }
    /// build-49（用户 2026-11-07 18:45）：一號 / 二號詞庫可改名（NqPrefs.slotName，主程式導入詞庫頁改）；沒設 = 這個預設名
    static func defaultLabel(_ t: Int) -> String {
        switch t {
        case 1: return "一號詞庫"
        case 2: return "二號詞庫"
        case 3: return "臨時拼音"
        case 4: return "注音"
        case 5: return "粵拼"
        default: return NqEdition.label(t)
        }
    }
    static func label(_ t: Int) -> String {
        if isSlot(t), let n = NqPrefs.slotName(t) { return n }
        return defaultLabel(t)
    }
    /// 設定裏分段控件上的短名。build-49：詞庫名 = 自定義名（放不下時分段控件自己縮小字號再截斷）
    static func short(_ t: Int) -> String {
        switch t {
        case 1, 2: return label(t)
        case 3: return "臨時拼音"
        case 4: return "注音"
        case 5: return "粵拼"
        case 98: return "速成"
        case 83: return "倉頡三代"
        default: return "倉頡五代"
        }
    }
    /// 鍵盤資料夾名（自造詞 / 詞序 / 導入副本）；導入文件名 = 這個 + ".import.txt"
    /// build-49：臨時拼音 = 底層五筆（tableEdition）的資料夾
    static func dirName(_ t: Int) -> String {
        switch t {
        case 1: return "NqCjSlot1"
        case 2: return "NqCjSlot2"
        case 3, 4, 5: return NqEdition.tableName(NqPrefs.tableEdition)
        default: return NqEdition.tableName(t)
        }
    }
}

/// 鍵盤和主程式都要讀寫的其它設定（不是開關的）
enum NqPrefs {
    static var p: SharedPrefs { .shared }
    /// build-35：碼表 86 / 98（存儲鍵 tableEdition，預設 86；別的值一律當 86）
    static var tableEdition: Int {
        get { NqEdition.normalized(p.integer(forKey: "tableEdition")) }          // build-51：86 / 98 / 6
        set { p.set(NqEdition.normalized(newValue), forKey: "tableEdition") }
    }
    /// build-44：選了一號 / 二號詞庫（存儲鍵 tableSlot：0 = 沒選，用 tableEdition 的 86 / 98 五筆）
    /// build-49：3 = 臨時拼音（底層五筆仍是 tableEdition）。別的值一律當 0
    static var tableSlot: Int {
        get { let v = p.integer(forKey: "tableSlot"); return v == 1 || v == 2 || NqTable.isPhonetic(v) ? v : 0 }   // 念青倉頡：無臨時拼音（3）；4 注音、5 粵拼
        set { p.set(newValue == 1 || newValue == 2 || newValue == 3 || NqTable.isPhonetic(newValue) ? newValue : 0, forKey: "tableSlot") }
    }
    /// build-49（用户 2026-11-07 18:45）：一號 / 二號詞庫的自定義名稱（存儲鍵 slotName1 / slotName2，主程式導入詞庫頁改；
    /// 鍵盤裏同其它設定：開着完全訪問時讀到主程式改的，沒開時用預設名）。去首尾空白、去換行；空 = 預設名。
    /// 長度（用户 18:54 最終定）：不限字數，擺得下就行——只留防誤輸入的寬鬆上限 16 個字符（Character）；
    /// 各顯示處放不下時自動縮小字號（空格鍵 adjustsFontSizeToFitWidth、分段控件 FitSegmentedControl，最小 0.6 / 0.5 倍）再截斷，不改按鍵佈局
    static let slotNameMax = 16
    static func normalizedSlotName(_ s: String) -> String {
        let one = s.components(separatedBy: .newlines).joined()
        return String(one.trimmingCharacters(in: .whitespacesAndNewlines).prefix(slotNameMax))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// 自定義名稱；沒設、空、或和預設名一樣 = nil
    static func slotName(_ slot: Int) -> String? {
        guard NqTable.isSlot(slot), let s = p.object(forKey: "slotName\(slot)") as? String else { return nil }
        let n = normalizedSlotName(s)
        return n.isEmpty || n == NqTable.defaultLabel(slot) ? nil : n
    }
    /// 改名（空 = 恢復預設名；刪除詞庫時主程式傳 "" 清掉）
    static func setSlotName(_ slot: Int, _ name: String) {
        guard NqTable.isSlot(slot) else { return }
        let n = normalizedSlotName(name)
        p.set(n == NqTable.defaultLabel(slot) ? "" : n, forKey: "slotName\(slot)")
    }
    /// build-44：設定裏選的碼表（86 / 98 / 1 / 2）；選的詞庫沒導入（available 裏沒有）就退回 86 / 98 五筆
    /// build-49：選了臨時拼音 = 3（不看 available）
    static func selectedTable(available: Set<Int>) -> Int {
        let available = NqUnlock.slots(available)       // 內購：未解鎖（含退款撤銷）時選着的導入詞庫退回內置碼表
        let s = tableSlot
        if s == NqTable.pinyin || NqTable.isPhonetic(s) { return s }
        return s != 0 && available.contains(s) ? s : tableEdition
    }
    /// build-49：引擎要打開的碼表（86 / 98 / 1 / 2）：臨時拼音 = 底層五筆 tableEdition，其餘同 selectedTable
    static func engineTable(available: Set<Int>) -> Int {
        let t = selectedTable(available: available)
        return NqTable.isPinyin(t) || NqTable.isPhonetic(t) ? tableEdition : t
    }
    /// build-44：設定四選一：86 / 98 → tableEdition 並清掉 tableSlot；1 / 2 → tableSlot（tableEdition 不動，仍是墊底的五筆）
    /// build-49：3（臨時拼音）→ tableSlot = 3（tableEdition 不動，決定用哪套五筆編碼和拼音數據）
    static func selectTable(_ t: Int) {
        if NqTable.isSlot(t) || NqTable.isPinyin(t) || NqTable.isPhonetic(t) { tableSlot = t } else { tableEdition = t; tableSlot = 0 }
    }
    /// build-44：老用户遷移——第一次（tableSlot 還沒存過）時，原來用的那套 86 / 98 帶着導入詞庫（legacy 裏有），
    /// 就改選對應的一號 / 二號詞庫，打字和 build-43 一樣；否則記 0。只做一次（存過就不再改）。
    static func migrateSlotSelection(legacy: Set<Int>) {
        guard p.object(forKey: "tableSlot") == nil else { return }
        let ed = tableEdition
        tableSlot = legacy.contains(ed) ? ImportDict.slotForLegacy(ed) : 0
    }
    /// 界面風格：0 經典（跟隨系統深淺色）1 可愛粉色 2 海洋藍 3 自定義 4 彩虹 5 極光幻彩（2026-12-13，4 / 5 也跟隨系統深淺色）
    static var skin: Int { get { p.integer(forKey: "skin") } set { p.set(newValue, forKey: "skin") } }
    /// 1.0.1 皮膚：""（預設）= 無，其餘 = SkinCatalog.builtIn 的 id（不認識的值當無，見 SkinCatalog.normalized）
    /// 內購：非預設皮膚是付費項，未解鎖（含退款撤銷）時讀出來一律是 ""（無）；存的值不動，重新解鎖後恢復。
    static var skinPack: String {
        get { NqUnlock.isUnlocked ? ((p.object(forKey: "skinPack") as? String) ?? "") : "" }
        set { p.set(newValue, forKey: "skinPack") }
    }
    /// 中文鍵盤佈局 false = 26 鍵（預設） true = 九宮格
    static var t9: Bool { get { p.bool(forKey: "t9") } set { p.set(newValue, forKey: "t9") } }
    /// 2026-12-03 簡繁轉換三檔：0 不轉換（預設）1 轉為簡體 2 轉為繁體。存儲鍵 cjConv；舊版 cjSimp = true（打繁出簡）讀作 1
    static var conv: Int {
        get {
            if let v = p.object(forKey: "cjConv") as? Int { return min(max(v, 0), 2) }
            return p.bool(forKey: "cjSimp") ? 1 : 0
        }
        set { p.set(min(max(newValue, 0), 2), forKey: "cjConv") }
    }
    /// 2026-12-04 萬能鍵 z（預設開）。關閉時倉頡五代 / 三代打開 NqCj5Z / NqCj3Z（z 是碼元，有 zx 符號碼）
    static var zWild: Bool { NqOption.all.first { $0.key == "zWild" }?.isOn ?? true }
    /// 2026-12-03 中文 26 鍵鍵面：0 字根（預設）1 大寫字母 2 小寫字母。存儲鍵 cjFace
    static var cjFace: Int {
        get { min(max(p.integer(forKey: "cjFace"), 0), 2) }
        set { p.set(min(max(newValue, 0), 2), forKey: "cjFace") }
    }
    /// 2026-12-07（同五筆）：鍵盤高度（按鍵區倍數 0.9～1.15，預設 1），豎屏 keyScaleP、橫屏 keyScaleL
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
    /// 按鍵聲音（預設開）
    static var clicks: Bool {
        get { p.object(forKey: "clicks") == nil ? true : p.bool(forKey: "clicks") }
        set { p.set(newValue, forKey: "clicks") }
    }
    /// 2026-12-10（用户）：無痕模式（預設關，只手動開）：不調頻、不造詞、不學聯想 / 常用字、不記剪貼板；空格鍵上顯示「無痕」
    static let incognitoDetail = "打字不留痕跡：不調整詞序、不造詞、不記聯想和常用字、不記剪貼板。也可以在鍵盤工具欄（點「青」）裏開關；只在你手動打開時生效，密碼 / 驗證碼輸入框不會自動開啟"
    static var incognito: Bool {
        get { p.bool(forKey: "incognito") }
        set { p.set(newValue, forKey: "incognito") }
    }
    /// 2026-12-10（用户）：震動反饋 0 關（預設）/ 1 輕 / 2 中 / 3 重；只在完全訪問時有效
    static let hapticNames = ["關", "輕", "中", "重"]
    /// 2026-12-10（用户）：@鍵短語，最多 5 個（有先後），存在 App Group（主程式裏編輯；鍵盤要完全訪問才讀得到）。見 AtPhrase.swift
    static var atEmails: [String] {
        get { AtPhrase.normalize((p.object(forKey: "atEmails") as? [String]) ?? []) }
        set { p.set(AtPhrase.normalize(newValue), forKey: "atEmails") }
    }
    /// 2026-12-10（用户）：上檔顯示（字母鍵角上的小字）0 不顯示 / 1 預設（原來：按鍵文字色 60%、10pt）/ 2 同深 / 3 更深；沒存過 = 1
    static let altStyleNames = ["不顯示", "預設", "同深", "更深"]
    static var altStyle: Int {
        get { p.object(forKey: "altStyle") == nil ? 1 : min(3, max(0, p.integer(forKey: "altStyle"))) }
        set { p.set(min(3, max(0, newValue)), forKey: "altStyle") }
    }
    /// 2026-12-10（用户）：獨立數字行（NqOption numRow，預設關）
    static var numRow: Bool { NqOption.all.first { $0.key == "numRow" }?.isOn ?? false }
    static var haptic: Int {
        get { min(3, max(0, p.integer(forKey: "haptic"))) }
        set { p.set(min(3, max(0, newValue)), forKey: "haptic") }
    }
}

/// 內購「完整版」（一次性非消耗型，商品 ID = 主程式 Bundle ID + ".fullunlock"）的解鎖標記。
/// 付費項：自訂碼表 / 詞庫導入（一號、二號詞庫）、非預設皮膚、詞庫備份匯出、自訂常用語、自造詞；基本打字、預設皮膚免費。
/// - 主程式（App/Purchase.swift，StoreKit 2）在 Transaction.currentEntitlements / Transaction.updates 變化時調用 set(_:)，
///   寫進 App Group UserDefaults 鍵 nq.fullUnlock（退款 / 撤銷時寫 false）。
/// - 鍵盤擴展不含任何 StoreKit 代碼：只讀這個標記。開了“允許完全訪問”時讀 App Group 並在本進程 UserDefaults
///   留一份（nq.fullUnlock.kb）；沒開時用最後一次讀到的那份（從未讀到 = 未解鎖）。SharedPrefs.reload()（鍵盤每次彈出）時重讀。
/// - 只有 App Store 版（編譯條件 NQ_APPSTORE）收費；TrollStore / 開發版沒有 StoreKit，一律當已解鎖。
/// 本文件主程式和鍵盤都編譯，只用 Foundation。
enum NqUnlock {
    static let groupKey = "nq.fullUnlock"
    static let localKey = "nq.fullUnlock.kb"
    private static var cached: Bool?

    static var isUnlocked: Bool {
        #if !NQ_APPSTORE
        return true
        #else
        if let c = cached { return c }
        reload()
        return cached ?? false
        #endif
    }

    /// 重讀：能讀 App Group（主程式 / 鍵盤開了完全訪問）且主程式寫過，就以它為準並留一份在本進程
    static func reload() {
        let local = UserDefaults.standard
        var v = local.bool(forKey: localKey)
        if SharedPrefs.groupAllowed, let g = PunctKeyStore.groupDefaults, let o = g.object(forKey: groupKey) as? Bool {
            v = o
            if local.object(forKey: localKey) as? Bool != o { local.set(o, forKey: localKey) }
        }
        cached = v
    }

    /// 只由主程式調用（StoreKit 校驗過的 entitlement）
    static func set(_ on: Bool) {
        PunctKeyStore.groupDefaults?.set(on, forKey: groupKey)
        UserDefaults.standard.set(on, forKey: localKey)
        cached = on
    }

    /// 未解鎖時導入的一號 / 二號詞庫一律當不可用
    static func slots(_ available: Set<Int>) -> Set<Int> { isUnlocked ? available : [] }
}

/// 2026-12-07（用户定，同五筆）：預設「預設 | 我的」。切到「預設」時先把現在的設定存成「我的」，再全部恢復預設；
/// 切回「我的」時恢復存下的那份。在「預設」下改了任何一項，就算回到「我的」（改過的這份成為新的「我的」）。
/// 只管開關和外觀（佈局、中文鍵面、風格、皮膚、按鍵聲音、整圖皮膚兩個滑塊、鍵盤高度）；碼表、簡繁轉換、導入詞庫、自造詞、快捷標點、預設候選字不動。
enum NqPreset {
    static let modeKey = "presetMode"          // "default" / 其餘 = 我的
    static let mineKey = "presetMine"
    /// 預設管的鍵和預設值
    static var defaults: [String: Any] {
        var d: [String: Any] = [:]
        for o in NqOption.all { d[o.key] = o.def }
        d["t9"] = false; d["cjFace"] = 0; d["skin"] = 0; d["skinPack"] = ""; d["clicks"] = true; d["haptic"] = 0; d["altStyle"] = 1
        d["photoKeyAlpha"] = 0.5; d["photoBlur"] = 0.6; d["keyScaleP"] = 1.0; d["keyScaleL"] = 1.0
        return d
    }
    static var isDefault: Bool { (NqPrefs.p.object(forKey: modeKey) as? String) == "default" }

    /// 現在的值（沒存過的取預設）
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
    /// 在「預設」下改了某一項：算回「我的」（不恢復舊的那份，改過的就是新的「我的」）
    static func edited(_ key: String) {
        guard isDefault, defaults[key] != nil else { return }
        NqPrefs.p.set("mine", forKey: modeKey)
    }
}
