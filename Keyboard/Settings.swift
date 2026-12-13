import Foundation
import CoreGraphics
import os          // build-19：診斷版 os_proc_available_memory

/// build-8：高度診斷（設定面板頂部顯示），方便對照“想要的高度”和“系統實際給的高度”
enum HeightDiag {
    static var wanted: CGFloat = 0
    static var actual: CGFloat = 0
    static var maxActual: CGFloat = 0
    static var fixes = 0
    /// build-11：系統 / 宿主程式把高度改成不是我們要的數的次數（微信表情包推薦條彈出等）
    static var forced = 0
    /// build-11：校正後高度回到要的數的次數
    static var restored = 0
    /// build-11：系統自己加在根視圖上的高度約束（UIView-Encapsulated-Layout-Height）現在的值，0 = 沒找到
    static var systemConstraint: CGFloat = 0
    /// build-12：根視圖 systemLayoutSizeFitting 量出來的高度（應當 = 要）
    static var fitting: CGFloat = 0
    /// build-12：內容容器實際高度、最高的子視圖（高度 + 類名）、根視圖上所有高度約束（我/系/自/他 值@優先級）
    static var contentActual: CGFloat = 0
    static var tallest: CGFloat = 0
    static var tallestName = "-"
    static var constraints = "-"
    /// build-12：鍵盤控制器提供的“現在量一次”，設定面板每秒調用刷新診斷行
    static var measure: (() -> Void)?
    /// build-13：高度已正常，設定面板只顯示一行：要 / 實
    static var short: String { "高度 要\(Int(wanted)) 實\(Int(actual))" }
    /// 兩行：第一行系統給的高度和校正情況，第二行我們自己視圖量出來的值
    static var text: String {
        "高度 要\(Int(wanted)) 實\(Int(actual)) 最大\(Int(maxActual)) 被改\(forced) 校正\(fixes) 恢復\(restored) 系\(Int(systemConstraint))\n"
        + "量\(Int(fitting)) 容\(Int(contentActual)) 子\(Int(tallest))(\(tallestName)) 約束 \(constraints)"
    }

    #if NQ_DIAG
    // build-23 診斷版：每次（重新）出現前後 1.5 秒內根視圖高度怎麼變（VOICE 發送時一幀上移 / 行距壓縮）。
    // 一次出現一行：將出現 高 → 事件+毫秒 高（≠要的高）…；只記高度有變化的排版，最近 4 次。
    private static var appearCur: [String] = []
    private static var appearPast: [String] = []
    private static var appearAt = Date.distantPast
    private static var appearLastH: CGFloat = -1
    static func appearBegin(_ h: CGFloat) {
        appearFlush()
        appearAt = Date(); appearLastH = h
        appearCur = ["將出現 \(Int(h))"]
    }
    static func appearMark(_ what: String, _ h: CGFloat, want: CGFloat) {
        let ms = Int(Date().timeIntervalSince(appearAt) * 1000)
        guard !appearCur.isEmpty, ms <= 1500, appearCur.count < 28 else { return }
        if what == "排版" && abs(h - appearLastH) < 0.5 { return }
        appearLastH = h
        appearCur.append("\(what)+\(ms) \(Int(h))" + (abs(h - want) > 1 ? "≠要\(Int(want))" : ""))
    }
    /// build-24：自由文字（將出現排好後的根視圖高 / 容器 y / 鍵頂，逐幀記錄 幀n 根高@根在窗口 y 鍵頂在窗口 y）
    static func appearNote(_ s: String) {
        let ms = Int(Date().timeIntervalSince(appearAt) * 1000)
        guard !appearCur.isEmpty, ms <= 1500, appearCur.count < 28 else { return }
        appearCur.append("\(s)+\(ms)")
    }
    /// build-24：進程級高度緩存（FirstFrame）現在記着什麼；build-25：只記算出來的高度（候選欄+按鍵），不記系統給的大小
    static var cacheLine: String {
        let c = FirstFrame.remembered
        if c.isEmpty { return "高度緩存：無（本進程還沒算過）" }
        return "高度緩存（算出值）：" + c.sorted { ($0.key.pad ? 1 : 0, $0.key.landscape ? 1 : 0) < ($1.key.pad ? 1 : 0, $1.key.landscape ? 1 : 0) }
            .map { "\($0.key.pad ? "iPad" : "iPhone")\($0.key.landscape ? "橫" : "豎") \(Int($0.value.bar))+\(Int($0.value.keys))=\(Int($0.value.total))" }
            .joined(separator: " · ") + (c.keys.contains { $0.pad } ? "（build-42：iPad 候選欄 85，候選內容貼底 50；豎 85+270=355）" : "")
    }
    private static func appearFlush() {
        guard !appearCur.isEmpty else { return }
        appearPast.insert(appearCur.joined(separator: " → "), at: 0)
        if appearPast.count > 4 { appearPast.removeLast(appearPast.count - 4) }
        appearCur = []
    }
    static var appearLines: [String] {
        (appearCur.isEmpty ? [] : [appearCur.joined(separator: " → ")]) + appearPast
    }
    /// build-40（iPad）：重新激活高度約束的記錄，不限出現後 1.5 秒（打字中系統頂欄換樣子也記），最近 16 條：
    /// 「時:分:秒 reassert 根375→要320」「… 結果 根320 正常」
    private static var reassertItems: [String] = []
    static func reassertLog(_ s: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        reassertItems.append(f.string(from: Date()) + " " + s)
        if reassertItems.count > 24 { reassertItems.removeFirst(reassertItems.count - 24) }   // build-42：16 → 24（build-43 去掉試驗 J，條數不變）
    }
    static var reassertLines: [String] { reassertItems.isEmpty ? ["（無）"] : reassertItems }
    #endif
}

/// build-7：判斷正在運行的鍵盤是不是“裝新版之前就啟動的舊進程”。
/// iOS 裝了新版本後不一定立刻結束舊的鍵盤進程，於是還在用舊程式（以前只能重啟手機）。
/// 辦法：運行中的程式自己的 build 號 和 磁盤上（直接讀文件，不用緩存的 Bundle.main.infoDictionary）
/// 鍵盤擴展 Info.plist 裏的 CFBundleVersion 比較，不一樣就退出，iOS 下次會用新程式啟動鍵盤。
enum BuildCheck {
    /// GitHub Actions 編譯前把下面的佔位符換成第幾次編譯（和 CFBundleVersion 同一個數）。
    /// 本地用 Xcode 編譯時保持佔位符，這時用“進程啟動時讀到的版本號”代替。
    static let compiled = "__NQ_BUILD__"

    private static var plistURL: URL { Bundle.main.bundleURL.appendingPathComponent("Info.plist") }

    /// 直接讀磁盤上的 Info.plist
    static func diskBuild() -> String? {
        guard let d = try? Data(contentsOf: plistURL),
              let p = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil) as? [String: Any]
        else { return nil }
        return p["CFBundleVersion"] as? String
    }

    /// 進程啟動（第一次用到）時磁盤上的版本號
    static let atLaunch: String? = diskBuild()

    /// 這個進程跑的程式是哪個 build
    static var running: String? {
        compiled.hasPrefix("__") ? atLaunch : compiled
    }

    /// build-20：只有確實讀到磁盤上的 build 號、而且它是比正在運行的更大的數字時才算舊進程。
    /// build-19 及以前：讀不到 / 不一樣（含變小、不是數字）/ 文件不在了都會退出——誤判一次就是一次冷啟動，
    /// 冷啟動慢了 iOS 就換下一個鍵盤，所以寧可漏判（漏判只是舊進程多用一會兒）也不誤判。
    static func isStale() -> Bool {
        #if NQ_APPSTORE
        return false                                    // build-26：App Store 版從不判舊進程（見 exitIfStale）
        #else
        _ = atLaunch                                    // 確保啟動時的值已經記下
        guard let run = running.flatMap({ Int($0) }),
              let now = diskBuild().flatMap({ Int($0) }) else { return false }
        return now > run
        #endif
    }
}

/// build-18（第 7 點）：“被動清空”診斷。被動清空 = 不是用户自己的操作（按鍵、選候選、上屏、回車、切換）
/// 卻把正在打的編碼 / 候選 / 拼音 / 九宮格數字清掉。計數和最近幾次原因存在 UserDefaults（進程重啟也留着），
/// 關於頁顯示一行；診斷版（編譯條件 NQ_DIAG）另外每次彈提示、關於頁列出最近 6 條。
enum PassiveDiag {
    private static let d = UserDefaults.standard
    /// 被動清空次數（含“進程重啟時正在打字”）
    static var clears: Int { d.integer(forKey: "nq.diag.clears") }
    /// 本應清空、build-18 起保留下來的次數（宿主刷新導致的重新出現等）
    static var kept: Int { d.integer(forKey: "nq.diag.kept") }
    static var log: [String] { d.stringArray(forKey: "nq.diag.log") ?? [] }
    static var lastReason: String { log.first ?? "—" }

    private static func stamp() -> String {
        let f = DateFormatter(); f.dateFormat = "MM-dd HH:mm:ss"; return f.string(from: Date())
    }
    private static func push(_ s: String) {
        #if !NQ_DIAG
        return              // build-19：正式版不記診斷（關於頁也不再顯示）；診斷版照舊
        #endif
        var l = log; l.insert("\(stamp()) \(s)", at: 0); if l.count > 30 { l.removeLast(l.count - 30) }
        d.set(l, forKey: "nq.diag.log")
    }
    static func cleared(_ reason: String) {
        #if !NQ_DIAG
        return
        #endif
        d.set(clears + 1, forKey: "nq.diag.clears"); push("清空：" + reason)
        #if NQ_DIAG
        CommitDiag.add("清空：" + reason)       // build-45：上屏流水裏也記保留 / 清空原因（KeepRule）
        #endif
    }
    static func keptState(_ reason: String) {
        #if !NQ_DIAG
        return
        #endif
        d.set(kept + 1, forKey: "nq.diag.kept"); push("保留：" + reason)
        #if NQ_DIAG
        CommitDiag.add("保留：" + reason)
        #endif
    }
    static func note(_ s: String) { push(s) }

    /// 每次按鍵記下時間和“是不是正在打字”。新進程啟動時看上一個進程最後一次按鍵：
    /// 正在打字、而且不到 30 秒就換了新進程 = 鍵盤進程被重啟（舊進程退出 / 被系統結束 / 崩潰），算一次被動清空。
    static func keyPressed(composing: Bool) {
        #if !NQ_DIAG
        return
        #endif
        d.set(Date().timeIntervalSince1970, forKey: "nq.diag.lastKeyAt")
        d.set(composing, forKey: "nq.diag.lastComposing")
        event(composing ? "按鍵（打字中）" : "按鍵")
    }
    /// build-20 診斷版：最近一次生命週期 / 按鍵事件（時間 + 名稱），進程重啟也留着。
    /// 新進程啟動時不論是否在打字都記一條“距上次事件 x 秒（上次：…）”——build-19 只在打字中才記，發送後正好記不到。
    static func event(_ what: String) {
        #if NQ_DIAG
        d.set(Date().timeIntervalSince1970, forKey: "nq.diag.lastEventAt")
        d.set(what, forKey: "nq.diag.lastEvent")
        #endif
    }
    static func processStarted() {
        #if NQ_DIAG
        let lastEv = d.double(forKey: "nq.diag.lastEventAt")
        if lastEv > 0 {
            note(String(format: "進程啟動：距上次事件 %.1f 秒（上次：%@）", Date().timeIntervalSince1970 - lastEv,
                        d.string(forKey: "nq.diag.lastEvent") ?? "?"))
        } else {
            note("進程啟動：沒有上次事件記錄")
        }
        event("進程啟動")
        #endif
        let last = d.double(forKey: "nq.diag.lastKeyAt")
        let was = d.bool(forKey: "nq.diag.lastComposing")
        let gap = Date().timeIntervalSince1970 - last
        let why = d.string(forKey: "nq.diag.exitReason")
        d.removeObject(forKey: "nq.diag.exitReason")
        var mem = ""
        #if NQ_DIAG
        // build-46：上一個進程最後一次按鍵時的內存（每鍵存），本進程第一次進來時記一條（同一進程後建的控制器不再記）
        if !memNoted {
            memNoted = true
            mem = LaunchDiag.lastProcessMemory()
            if !mem.isEmpty { note("進程啟動：" + mem); CommitDiag.add("進程啟動：" + mem) }
        }
        #endif
        if last > 0, was, gap < 30 {
            cleared(String(format: "鍵盤進程重啟（距上次按鍵 %.1f 秒%@）", gap, why.map { "，" + $0 } ?? "，原因不明：可能被系統結束") + (mem.isEmpty ? "" : " · " + mem))
        } else if let why { note("進程重啟：" + why) }
        d.set(false, forKey: "nq.diag.lastComposing")
    }
    #if NQ_DIAG
    private static var memNoted = false
    #endif
    /// 自己退出前記一下原因（舊進程檢測）
    static func willExit(_ why: String) { d.set(why, forKey: "nq.diag.exitReason") }

    static var line: String { "被動清空 \(clears) 次 · 保留 \(kept) 次 · 最近：\(lastReason)" }
}

/// 鍵盤設定。build-19 起存在 SharedPrefs（SharedSettings.swift：App Group 共享 + 鍵盤自己一份，取較新的；
/// build-18 及以前存在 UserDefaults.standard 的舊鍵照常讀出）。開關的定義、預設值、分組在 SharedSettings.swift，
/// 主程式的全屏設定頁用同一份。預設值和 Windows 版一致。
final class Settings {
    static let shared = Settings()
    typealias Option = NqOption

    /// 版本號，例如“版本 1.0”（build-52 r21d，用户 2026-11-12：不再顯示 build 號；以前“版本 1.0.12（build 12）”）。
    /// 名字 buildInfo 不改（Panels.swift 關於一行用它）；build 號仍由 GitHub 編譯時寫入 CFBundleVersion，只是不給用户看。
    static var buildInfo: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        return "版本 \(v)"
    }
    private var d: SharedPrefs { .shared }

    /// 設定裏的開關（定義見 SharedSettings.swift NqOption.all）
    let options: [Option] = NqOption.all

    func isOn(_ o: Option) -> Bool { o.isOn }
    func set(_ o: Option, _ on: Bool) {
        d.set(on, forKey: o.key)
        if o.opt >= 0 { nq_set_opt(o.opt, Self.engineValue(o, on) ? 1 : 0) }
    }

    /// build-19：空格鍵上屏聯想詞（預設關；不進 C 引擎）
    var spaceAssoc: Bool { options.first { $0.key == "spaceAssoc" }?.isOn ?? false }
    /// build-54：中文狀態字母鍵顯示大寫（預設開；不進 C 引擎）
    var zhUpper: Bool { options.first { $0.key == "zhUpper" }?.isOn ?? false }   // 1.0.1：預設關
    /// 念青倉頡：字根鍵角顯示小英文字母（預設開）
    var cjLatin: Bool { options.first { $0.key == "cjLatin" }?.isOn ?? true }
    var autoCap: Bool { options.first { $0.key == "autoCap" }?.isOn ?? true }          // 用户 2026-11-17
    var apostrophe: Bool { options.first { $0.key == "apostrophe" }?.isOn ?? true }    // 用户 2026-11-17

    /// 2026-12-10：無痕模式（Learn.paused）時智能調頻在引擎裏一律關（設定裏存的值不動）
    static func engineValue(_ o: Option, _ on: Bool) -> Bool { o.key == "autoFreq" && Learn.paused ? false : on }

    func applyToEngine() {
        for o in options where o.opt >= 0 { nq_set_opt(o.opt, Self.engineValue(o, isOn(o)) ? 1 : 0) }
        nq_set_opt(NQ_OPT_ASSOCENTER, 1)
        nq_set_opt(NQ_OPT_TRAD, 0)          // 念青倉頡：碼表本身是繁體，Core 的簡→繁不用；打繁出簡在 Swift 層（NqT2S）
    }

    /// build-19：鍵盤每次彈出時重新讀設定；變了返回 true。
    /// build-20：比較基準一開始就是 SharedPrefs 創建時的指紋（build-19 是 ""，每個進程第一次彈出一定算“變了”，
    /// 九宮格用户會在 viewDidLoad 之外再派一次後台 nq_t9_prepare）。lazy：Settings 創建時不碰 SharedPrefs。
    /// 鍵盤沒有完全訪問時只讀自己的設定，這裏基本不會變；打開了完全訪問時主程式裏改過的設定這時生效。
    private lazy var lastPrint: String = d.initialFingerprint
    @discardableResult func reloadShared() -> Bool {
        let old = lastPrint
        d.reload()
        IdleCharsStore.reload()         // build-26：預設候選字（打開了完全訪問時主程式裏改過的這時生效）
        PadBandStore.reload()           // build-44：iPad 上排快捷鍵（同上）
        let fp = d.fingerprint
        guard fp != old else { return false }
        lastPrint = fp
        if nq_ready() != 0 { applyToEngine() }
        return true
    }

    /// 界面風格：0 經典（跟隨系統深淺色）1 可愛粉色 2 海洋藍 3 自定義（build-8）；4 彩虹 5 極光幻彩（2026-12-13）
    var skin: Int {
        get { NqPrefs.skin }
        set { NqPrefs.skin = newValue }
    }

    /// 自定義配色選的顏色（色相、飽和度、亮度，0～1）
    var customColor: (h: CGFloat, s: CGFloat, b: CGFloat) {
        get {
            guard d.object(forKey: "customH") != nil else { return (0.53, 0.45, 0.90) }
            return (CGFloat(d.double(forKey: "customH")), CGFloat(d.double(forKey: "customS")), CGFloat(d.double(forKey: "customB")))
        }
        set {
            d.set(Double(newValue.h), forKey: "customH")
            d.set(Double(newValue.s), forKey: "customS")
            d.set(Double(newValue.b), forKey: "customB")
        }
    }

    /// 按鍵聲音（需要在 iPhone 設定 → 聲音與觸感 → 鍵盤反饋 裏打開“聲音”）
    var clicks: Bool {
        get { NqPrefs.clicks }
        set { NqPrefs.clicks = newValue }
    }

    /// 2026-12-10：震動反饋 0 關 / 1 輕 / 2 中 / 3 重
    var haptic: Int {
        get { NqPrefs.haptic }
        set { NqPrefs.haptic = newValue }
    }

    /// 2026-12-03 簡繁轉換（用戶定，三檔）：0 不轉換（預設，打簡出簡、打繁出繁）、1 轉為簡體（OpenCC 繁→簡，NqT2S.dat）、
    /// 2 轉為繁體（OpenCC 簡→繁，NqS2T.dat）。存儲鍵 cjConv；舊版的 cjSimp = true（打繁出簡）讀作 1。
    var conv: Int {
        get { NqPrefs.conv }
        set { NqPrefs.conv = newValue; nq_set_opt(NQ_OPT_TRAD, 0) }
    }
    /// 2026-12-03 中文 26 鍵鍵面：0 字根（預設）1 大寫字母 2 小寫字母
    var cjFace: Int {
        get { NqPrefs.cjFace }
        set { NqPrefs.cjFace = newValue }
    }
    /// 輸出不是簡體（不轉換或轉為繁體）：表情候選、圖標用
    var trad: Bool { conv != 1 }

    /// build-15：中文鍵盤佈局 false = 26 鍵（預設） true = 九宮格
    /// 2026-11-28：繁體版九宮格（倉頡類 / 注音 / 粵拼，批次 A / B）重新開放——之前這裏固定回 false（五筆時期「九宮格是五筆專用」），
    /// 設定也沒有這一行，九宮格實際打不開；現在讀寫 NqPrefs.t9，設定「鍵盤與外觀」›「中文鍵盤佈局」可選（同使用說明）
    var t9: Bool {
        get { NqPrefs.t9 }
        set { NqPrefs.t9 = newValue }
    }

    /// 上次用的是中文還是英文（只存鍵盤自己這裏）
    var chinese: Bool {
        get { UserDefaults.standard.object(forKey: "chinese") == nil ? true : UserDefaults.standard.bool(forKey: "chinese") }
        set { UserDefaults.standard.set(newValue, forKey: "chinese") }
    }
}

#if NQ_DIAG

/// build-19 診斷版：記錄鍵盤進程的啟動耗時和內存。只在診斷版（編譯條件 NQ_DIAG）裏編譯，正式版沒有這段。
/// build-21：改為按“控制器實例”記錄。build-20 的進程行只記第一個控制器的 init / loadView / 將出現，
///   “→載入”卻記最後一次 viewDidLoad，於是“系統新建控制器 → 沒出現就丟掉 → 用户 4～13 秒後切回來又建一個”
///   被讀成了“啟動 7 秒”（誤讀）。現在每個 KeyboardViewController 實例單獨一行：
///   建於進程+X ms，之後 init / loadView / viewDidLoad / 將出現 / 出現 / 將消失 都從這個實例創建時算（毫秒），
///   帶 keyboardType / returnKeyType / secureTextEntry（nil 寫 nil）；deinit 時沒出現過 → 標「建好但未出現就被釋放」。
///   進程被系統直接結束時 deinit 不會跑，那一行就停在“未出現（未見釋放）”。
///   每進程另有一行：構造（Core constructor）/ 設定（SharedPrefs）/ 本進程實例數 / 內存。都存 UserDefaults，關於頁顯示。
enum LaunchDiag {
    private static let d = UserDefaults.standard
    static var processStart: Double = {
        var kp = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &kp, &size, nil, 0) == 0 else { return Date().timeIntervalSince1970 }
        let t = kp.kp_proc.p_un.__p_starttime
        return Double(t.tv_sec) + Double(t.tv_usec) / 1e6
    }()
    static var peakMB: Double = 0
    static var warnings = 0
    static var appears = 0
    static var instances = 0
    static var fullAccess: Bool?
    /// build-47：存活控制器（init +1、deinit −1）/ 帶界面的 / 最多同時 / 釋放·重建次數（純計數在 KeepRule.swift InstanceTally）
    static var tally = InstanceTally()
    static var tallyText: String {
        "存活控制器 \(tally.alive) 個（帶界面 \(tally.withUI)，最多同時 \(tally.peak)）· 釋放界面 \(tally.releases) 次 · 重建 \(tally.rebuilds) 次"
    }
    /// build-47：界面釋放記錄（最近 16 條，新的在上；存 nq.diag.uiRelease，同時進上屏流水）
    private static let uiKey = "nq.diag.uiRelease"
    static func uiLog(_ s: String) {
        var l = d.stringArray(forKey: uiKey) ?? []
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"
        l.insert(f.string(from: Date()) + " " + s, at: 0)
        if l.count > 16 { l.removeLast(l.count - 16) }
        d.set(l, forKey: uiKey)
        CommitDiag.add(s)
    }
    static var uiLines: [String] { (d.stringArray(forKey: uiKey) ?? []).isEmpty ? ["（無）"] : (d.stringArray(forKey: uiKey) ?? []) }
    private static var token: String { "\(getpid())-\(Int(processStart))" }

    static func now() -> Double { Date().timeIntervalSince1970 }
    private static func ms(_ t: Double) -> String { t > 0 ? String(format: "%.0f", (t - processStart) * 1000) : "—" }
    static func stamp(_ t: Double) -> String {
        let f = DateFormatter(); f.dateFormat = "MM-dd HH:mm:ss"; return f.string(from: Date(timeIntervalSince1970: t))
    }

    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }
    static func availableMB() -> Double {
        Double(os_proc_available_memory()) / 1_048_576
    }
    @discardableResult static func sample() -> Double {
        let m = footprintMB(); if m > peakMB { peakMB = m }; return m
    }
    /// build-46：每次按鍵存一次當前內存 / 本進程峯值 / 離上限還剩（進程被系統結束時 deinit、將消失都不會跑，只能每鍵存）
    private static let memKey = "nq.diag.lastMem"
    static func keyMemory() {
        let m = sample()
        d.set([m, peakMB, availableMB(), Double(getpid()), Double(tally.alive), Double(tally.withUI)], forKey: memKey)   // build-47：加存活 / 帶界面控制器數
    }
    /// 新進程啟動時：上一個進程最後存的內存（存的是本進程自己的就不算）→「上一進程最後內存 x MB / 峯值 y MB / 離上限還剩 z MB」
    static func lastProcessMemory() -> String {
        guard let a = d.array(forKey: memKey) as? [Double], a.count >= 4, Int32(a[3]) != getpid() else { return "" }
        let alive = a.count >= 6 ? String(format: " / 存活控制器 %.0f 個（帶界面 %.0f）", a[4], a[5]) : ""     // build-47
        return String(format: "上一進程最後內存 %.1f MB / 峯值 %.1f MB / 離上限還剩 %.0f MB", a[0], a[1], a[2]) + alive
    }

    /// 輸入框屬性（textDocumentProxy 的可選屬性讀不到時為 nil）
    struct Traits {
        var keyboardType: Int?; var returnKeyType: Int?; var secure: Bool?
        var text: String {
            "類型\(keyboardType.map(String.init) ?? "nil") 回車\(returnKeyType.map(String.init) ?? "nil") 密碼\(secure.map { $0 ? "是" : "否" } ?? "nil")"
        }
    }

    /// 一個 KeyboardViewController 實例的記錄。控制器第一個存儲屬性就是它（比 init 函數體更早）。
    final class Instance {
        let seq: Int
        let created: Double
        private var initEnd = 0.0, loadViewAt = 0.0, loadBegin = 0.0, loadEnd = 0.0
        private var willAppearAt = 0.0, didAppearAt = 0.0, willDisappearAt = 0.0
        private var willAppearN = 0, didAppearN = 0, willDisappearN = 0
        private var traits = Traits()
        private var released = false
        /// build-47：現在帶不帶界面（viewDidLoad / 重建 = 帶；釋放界面 = 不帶）
        private var hasUI = false
        /// build-24：幾何記錄（緩存 = loadView 用的大小及是否命中緩存；將出現 / 首幀 / 出現 = 根視圖高 + 按鍵區頂邊在根視圖裏的 y）
        private var geo: [(String, String)] = []
        func geom(_ name: String, _ value: String) {
            if let i = geo.firstIndex(where: { $0.0 == name }) { geo[i].1 = value } else { geo.append((name, value)) }
            write()
        }
        private var key: String { "\(LaunchDiag.token)#\(seq)" }

        init() {
            _ = LaunchDiag.processStart
            LaunchDiag.tally.controllerCreated()     // build-47
            LaunchDiag.instances += 1
            seq = LaunchDiag.instances
            created = LaunchDiag.now()
        }
        private func rel(_ t: Double) -> String { t > 0 ? String(format: "%.0f", (t - created) * 1000) : "—" }
        func initEnded() { if initEnd == 0 { initEnd = LaunchDiag.now() } }
        func loadView() { if loadViewAt == 0 { loadViewAt = LaunchDiag.now() } }
        func loadBegan() { if loadBegin == 0 { loadBegin = LaunchDiag.now() }; LaunchDiag.sample() }
        func loadEnded(_ t: Traits, fullAccess fa: Bool) {
            if loadEnd == 0 { loadEnd = LaunchDiag.now() }
            traits = t; LaunchDiag.fullAccess = fa; LaunchDiag.sample()
            write(); LaunchDiag.writeProcessLine()
        }
        func willAppear(_ t: Traits) {
            willAppearN += 1; if willAppearAt == 0 { willAppearAt = LaunchDiag.now() }
            traits = t; write()
        }
        func didAppear(_ t: Traits) {
            didAppearN += 1; if didAppearAt == 0 { didAppearAt = LaunchDiag.now() }
            traits = t; LaunchDiag.appeared(seq: seq, t); write(); LaunchDiag.writeProcessLine()
        }
        func willDisappear(_ t: Traits) {
            willDisappearN += 1; willDisappearAt = LaunchDiag.now()
            traits = t; write()
        }
        func deinitCalled() {
            released = true
            LaunchDiag.tally.controllerFreed(hadUI: hasUI)      // build-47
            LaunchDiag.uiLog("控制器釋放 實例#\(seq)\(hasUI ? "（帶着界面）" : "") · " + LaunchDiag.tallyText + String(format: " · 內存 %.1fMB", LaunchDiag.sample()))
            write(); LaunchDiag.writeProcessLine()
        }
        // build-47：界面建 / 放 / 重建
        func uiBuilt() {
            guard !hasUI else { return }
            hasUI = true; LaunchDiag.tally.uiBuilt()
        }
        func uiReleased(_ why: String, memBefore: Double) {
            if hasUI { hasUI = false; LaunchDiag.tally.uiReleased() }
            let after = LaunchDiag.sample()
            let s = seq
            LaunchDiag.uiLog(String(format: "釋放界面 實例#%ld（%@）：內存 %.1f → %.1fMB · ", s, why, memBefore, after) + LaunchDiag.tallyText)
            // 釋放後 1 秒再量一次（視圖的圖層 / 後備存儲可能稍後才還），只記診斷，不碰界面
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                let later = LaunchDiag.sample()
                LaunchDiag.uiLog(String(format: "釋放界面 實例#%ld 1 秒後：內存 %.1fMB（比釋放前 %+.1fMB）", s, later, later - memBefore))
            }
            write(); LaunchDiag.writeProcessLine()
        }
        func uiRebuilt(_ why: String, memBefore: Double, ms: Double) {
            if !hasUI { hasUI = true; LaunchDiag.tally.uiRebuilt() }
            LaunchDiag.uiLog(String(format: "重建界面 實例#%ld（%@）：內存 %.1f → %.1fMB · 用 %.1f ms · ", seq, why, memBefore, LaunchDiag.sample(), ms) + LaunchDiag.tallyText)
            write(); LaunchDiag.writeProcessLine()
        }

        private func write() {
            let state: String
            if didAppearN > 0 { state = released ? "已出現，已釋放" : "已出現" }
            else { state = released ? "⚠️建好但未出現就被釋放" : "未出現（未見釋放）" }
            let line = "\(LaunchDiag.stamp(created)) 實例#\(seq) 建於進程+\(LaunchDiag.ms(created))ms：\(state)"
                + " · init→+\(rel(initEnd)) · loadView+\(rel(loadViewAt)) · 載入+\(rel(loadBegin))→+\(rel(loadEnd))"
                + " · 將出現+\(rel(willAppearAt))(×\(willAppearN)) · 出現+\(rel(didAppearAt))(×\(didAppearN))"
                + " · 將消失+\(rel(willDisappearAt))(×\(willDisappearN)) · " + traits.text
                + (geo.isEmpty ? "" : " · 高：" + geo.map { "\($0.0) \($0.1)" }.joined(separator: "，"))
            var l = LaunchDiag.d.stringArray(forKey: "nq.diag.inst") ?? []
            let tag = key + "\t"
            if let i = l.firstIndex(where: { $0.hasPrefix(tag) }) { l[i] = tag + line } else { l.insert(tag + line, at: 0) }
            if l.count > 8 { l.removeLast(l.count - 8) }
            LaunchDiag.d.set(l, forKey: "nq.diag.inst")
        }
    }

    /// 每次出現都記輸入框屬性（單獨 8 條）
    fileprivate static func appeared(seq: Int, _ t: Traits) {
        appears += 1
        var a = d.stringArray(forKey: "nq.diag.appear") ?? []
        a.insert("\(stamp(now())) 出現 實例#\(seq) \(t.text) 本進程第\(appears)次", at: 0); if a.count > 8 { a.removeLast(a.count - 8) }
        d.set(a, forKey: "nq.diag.appear")
    }
    /// 每進程一行（同一進程再寫時替換自己那行）
    fileprivate static func writeProcessLine() {
        let ctor = nq_image_load_time()
        let sp = SharedPrefs.initAt > 0 ? "+\(ms(SharedPrefs.initAt))（用\(String(format: "%.0f", SharedPrefs.initMs))）" : "未用"
        let line = "\(stamp(processStart)) 進程啟動 · 構造+\(ms(ctor)) · 設定\(sp) · 控制器實例 \(instances) 個 · 出現 \(appears) 次"
            + " · 完全訪問 \(fullAccess.map { $0 ? "是" : "否" } ?? "?")" + " · " + tallyText
            + String(format: " · 內存 %.1fMB 峯 %.1fMB 餘 %.0fMB", footprintMB(), peakMB, availableMB())
        var l = d.stringArray(forKey: "nq.diag.launch") ?? []
        if d.string(forKey: "nq.diag.launchToken") == token, !l.isEmpty { l[0] = line } else { l.insert(line, at: 0) }
        if l.count > 8 { l.removeLast(l.count - 8) }
        d.set(l, forKey: "nq.diag.launch")
        d.set(token, forKey: "nq.diag.launchToken")
    }
    static func memoryWarning() { warnings += 1; sample(); PassiveDiag.note(String(format: "內存警告（%.1fMB）", peakMB)) }
    static var lines: [String] { d.stringArray(forKey: "nq.diag.launch") ?? [] }
    static var appearLines: [String] { d.stringArray(forKey: "nq.diag.appear") ?? [] }
    /// 最近 8 個控制器實例（去掉內部用的鍵）
    static var instanceLines: [String] {
        (d.stringArray(forKey: "nq.diag.inst") ?? []).map { s in s.firstIndex(of: "\t").map { String(s[s.index(after: $0)...]) } ?? s }
    }
    static var line: String {
        String(format: "本進程：控制器實例 %ld 個 · 出現 %ld 次 · 內存 %.1fMB（峯 %.1fMB，離上限還剩 %.0fMB）· 內存警告 %ld",
               instances, appears, sample(), peakMB, availableMB(), warnings) + " · " + tallyText     // build-47
    }
}
#endif

#if NQ_DIAG
/// build-45 診斷版：上屏流水（用户 2026-11-03：iPhone 微信搜索框偶發“一跳”——打 lq 空格，“羅”沒顯示，再打 lq 空格出現“羅羅”，
/// 第一個像被扣住，下次一起出現）。每次按鍵 / 上屏 / 宿主文字事件 / 出現消失 / 保留·清空原因記一條，最近 40 條，關於頁顯示（新的在上）。
/// 上屏一條 = 上屏文字、當時編碼、insertText 前與剛 insertText 後的光標前文字（最後約 6 個字）；下一輪主循環再讀一次（+1輪）。
/// 判斷：insertText 後光標前文字已有“羅” = 我們已交給宿主，宿主沒畫出來（顯示滯後）；沒有 = 宿主沒收下。
/// build-45 只在將消失時存一次 UserDefaults；build-46 起每加一條就存（每次按鍵、上屏後都存），進程被系統結束時最後幾條也留得下。正式版沒有這段。
enum CommitDiag {
    private static let key = "nq.diag.commitFlow"
    private static var items: [String] = UserDefaults.standard.stringArray(forKey: key) ?? []
    private static let fmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"; return f }()
    /// 按鍵前的編碼（上屏時編碼多半已清空，記按這個鍵之前是什麼編碼）
    static var codeBeforeKey = ""
    /// 光標前文字的最後約 6 個字，換行寫成 ⏎，nil 寫 nil
    static func tail(_ s: String?) -> String {
        guard let s else { return "nil" }
        return String(s.suffix(6)).replacingOccurrences(of: "\n", with: "⏎")
    }
    static func add(_ s: String) {
        items.insert(fmt.string(from: Date()) + " " + s, at: 0)
        if items.count > 40 { items.removeLast(items.count - 40) }
        save()                          // build-46：每條都存（鍵盤自己的 UserDefaults.standard，不 synchronize）
    }
    static func save() { UserDefaults.standard.set(items, forKey: key) }
    static var lines: [String] { items.isEmpty ? ["（無）"] : items }
}
#endif
