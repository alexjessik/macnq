import Foundation

/// 學習數據：常用單字（無聯想時候選欄顯示）和“上一個 → 下一個”的連打記錄（聯想排最前）。
/// 存在鍵盤自己的資料夾（Application Support/Nqwb86/learn.json），不聯網。
final class Learn {
    static let shared = Learn()

    /// 還沒有記錄時先用這些字。build-25 及以前：五筆 86 的 25 個一級簡碼字“的一是了我不在人有這中上為國和要以發地產工經民同主”；
    /// build-26（用户 2026-10-23）：預設改為 你 是 我 這 好 不 那 說 沒 行 對 要 他 她 就 哦 嗯 + 舊預設裏沒出現的字按原順序補滿 25 個，
    /// 並可在設定「預設候選字」裏編輯（IdleChars.swift）。學習排序（上屏過的字排前面）不變。
    static var seed: [String] { IdleCharsStore.load() }

    private var chars: [String: Double] = [:]          // 單字 → 分數（次數，越舊越淡）
    private var pairs: [String: [String: Int]] = [:]   // 上一個 → (下一個 → 次數)
    private var py: [String: Double] = [:]             // 拼音裏選過的字 / 詞 → 分數（選得多的往前排）
    private var en: [String: Double] = [:]             // build-13：英文候選裏點過的詞（小寫）→ 次數
    private var dirty = 0
    private var ticks = 0
    private let url: URL

    private struct Store: Codable { var chars: [String: Double]; var pairs: [String: [String: Int]]; var py: [String: Double]?; var en: [String: Double]? }

    private init() {
        let fm = FileManager.default
        let dir = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fm.temporaryDirectory
        let d = dir.appendingPathComponent("NqCjLearn", isDirectory: true)   // 念青倉頡：與五筆不同名
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        url = d.appendingPathComponent("learn.json")
        if let data = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(Store.self, from: data) {
            chars = s.chars; py = s.py ?? [:]; en = s.en ?? [:]
            // build-54（用户 2026-11-13）：連打記錄一律存簡體；舊記錄裏繁體狀態記下的（這個 → 這樣）合併成簡體
            for (p, m) in s.pairs {
                let sp = Self.simplifiedText(p)
                for (n, c) in m { pairs[sp, default: [:]][Self.simplifiedText(n), default: 0] += c }
            }
        }
        Self.lock.lock(); Self._loaded = true; Self.lock.unlock()
    }

    /// build-22：保存改成後台。主線程只拷一份數據（字典是寫時複製，很快），JSON 編碼和寫文件在串行後台隊列裏做，
    /// 並用 performExpiringActivity 向系統要一點時間，鍵盤收起後進程被掛起前儘量寫完（.atomic：寫不完也不會寫壞舊文件）。
    /// sync: true 只用於馬上 exit(0) 的地方。
    private static let io = DispatchQueue(label: "nq.learn.save", qos: .utility)
    private static let lock = NSLock()
    private static var _loaded = false
    /// 學習數據已經讀進來了嗎（沒讀進來就不必為了保存去讀它，不阻塞主線程）
    static var loaded: Bool { lock.lock(); defer { lock.unlock() }; return _loaded }
    /// 2026-12-06：后台读学习数据，读完回主线程调 done（已读过就直接在主线程下一轮调）
    static func preload(_ done: @escaping () -> Void) {
        if loaded { DispatchQueue.main.async(execute: done); return }
        DispatchQueue.global(qos: .userInitiated).async {
            _ = shared
            DispatchQueue.main.async(execute: done)
        }
    }
    /// 2026-12-06：学习数据还没读完时的空闲常用字（= 没有学习记录时 topChars 的结果：默认候选字）
    static func seedTop(_ n: Int = IdleChars.count) -> [String] {
        var out: [String] = []
        for s in seed where out.count < n && !out.contains(s) { out.append(s) }
        return out
    }
    /// viewWillDisappear 用：只有已經載入、並且有改動時才保存（後台）
    /// 2026-12-10（用户）：無痕模式（只手動開，2026-12-11 起密碼框不再自動）：什麼都不學（常用字、連打、拼音選詞、英文詞、最近符號 / 表情）
    static var paused = false
    static func saveIfLoaded() { if loaded { shared.save() } }

    func save(sync: Bool = false) {
        guard dirty > 0 else { return }
        dirty = 0
        let store = Store(chars: chars, pairs: pairs, py: py, en: en)
        let u = url
        let write: () -> Void = {
            if let data = try? JSONEncoder().encode(store) { try? data.write(to: u, options: .atomic) }
        }
        if sync { Self.io.sync(execute: write); return }
        Self.io.async {
            ProcessInfo.processInfo.performExpiringActivity(withReason: "nq.learn.save") { expired in
                if !expired { write() }
            }
        }
    }

    private func touched() {
        dirty += 1
        if dirty >= 20 { save() }
    }

    /// 上屏了一個單字
    func usedChar(_ c0: String) {
        guard !Self.paused else { return }      // 2026-12-10 無痕模式
        let c = Self.simplified(c0)             // build-28：繁體狀態上屏的“這”也記成“這”，簡繁切換後不重複
        chars[c, default: 0] += 1
        ticks += 1
        if ticks >= 200 {                       // 舊的慢慢淡出，最近常用的排前面
            ticks = 0
            for (k, v) in chars { let n = v * 0.85; chars[k] = n < 0.3 ? nil : n }
        }
        if chars.count > 400 {
            for (k, _) in chars.sorted(by: { $0.value < $1.value }).prefix(chars.count - 300) { chars[k] = nil }
        }
        touched()
    }

    /// 無聯想時顯示的 25 個字：上屏過的字按分數在前，不夠時按 seed（預設候選字）的順序補足
    func topChars(_ n: Int = IdleChars.count) -> [String] {
        // build-28：舊版本可能記下了繁體字（這），先折成簡體再去重；顯示時再按簡繁狀態轉換（調用方 toOutput）
        var out: [String] = []
        for (k, _) in chars.sorted(by: { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }) where out.count < n {
            let c = Self.simplified(k)
            if !out.contains(c) { out.append(c) }
        }
        for s in Self.seed where out.count < n && !out.contains(s) { out.append(s) }
        return out
    }

    /// build-28：單個繁體字 → 簡體字（這 → 這），別的原樣
    static func simplified(_ c: String) -> String {
        guard c.unicodeScalars.count == 1, let u = c.unicodeScalars.first,
              let r = Unicode.Scalar(nq_simplified_char(u.value)) else { return c }
        return String(Character(r))
    }

    /// build-54：一串字逐字轉簡體（繁體狀態上屏的“這樣”記成“這樣”），非繁體字原樣
    static func simplifiedText(_ s: String) -> String {
        if NqCj.learnAsTyped { return s }   // 念青倉頡：碼表是繁體，連打記錄按上屏原樣存（不歸成簡體，否則繁體輸出時聯想出簡體）
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            if let r = Unicode.Scalar(nq_simplified_char(u.value)) { out.append(r) } else { out.append(u) }
        }
        return String(out)
    }

    func forgetChar(_ c: String) {
        let sc = Self.simplified(c)             // build-28：候選欄顯示的可能是繁體
        for k in chars.keys where k == c || Self.simplified(k) == sc { chars[k] = nil }
        touched(); save()
    }

    /// 拼音裏選了一個字 / 詞
    func usedPinyin(_ w: String) {
        guard !Self.paused else { return }      // 2026-12-10 無痕模式
        guard !w.isEmpty, w.count <= 8 else { return }
        py[w, default: 0] += 1
        if py.count > 1500 {
            for (k, _) in py.sorted(by: { $0.value < $1.value }).prefix(py.count - 1200) { py[k] = nil }
        }
        touched()
    }

    /// 拼音候選按用户習慣往前挪：只在“用掉的字母數相同、是否完全匹配相同”的一段裏調整，
    /// 選過的排前面（次數多的更前），沒選過的保持詞庫順序。單字也參考“常用字”的分數。
    func boostPinyin(_ c: [(word: String, used: Int, exact: Bool)]) -> [(word: String, used: Int)] {
        func score(_ w: String) -> Double { (py[w] ?? 0) * 2 + (w.count == 1 ? (chars[w] ?? 0) : 0) }
        var out: [(word: String, used: Int)] = []
        var i = 0
        while i < c.count {
            var j = i
            while j < c.count && c[j].used == c[i].used && c[j].exact == c[i].exact { j += 1 }
            let seg = c[i..<j].enumerated().map { (k: $0.offset, w: $0.element.word, u: $0.element.used, s: score($0.element.word)) }
            let sorted = seg.sorted { $0.s != $1.s ? $0.s > $1.s : $0.k < $1.k }
            out += sorted.map { (word: $0.w, used: $0.u) }
            i = j
        }
        return out
    }

    /// build-13：英文候選裏點了一個詞
    func usedEnglish(_ w: String) {
        guard !Self.paused else { return }      // 2026-12-10 無痕模式
        guard !w.isEmpty, w.count <= 30 else { return }
        en[w, default: 0] += 1
        if en.count > 1500 {
            for (k, _) in en.sorted(by: { $0.value < $1.value }).prefix(en.count - 1200) { en[k] = nil }
        }
        touched()
    }

    /// 以 prefix 開頭、點過的英文詞，次數多的在前
    func englishPicked(prefix: String) -> [String] {
        en.filter { $0.key.hasPrefix(prefix) }
          .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
          .prefix(8).map { $0.key }
    }

    /// 連着上屏了 prev 和 next
    func usedPair(_ prev: String, _ next: String) {
        guard !Self.paused else { return }      // 2026-12-10 無痕模式
        guard !prev.isEmpty, !next.isEmpty, prev.count <= 8, next.count <= 8 else { return }
        let prev = Self.simplifiedText(prev), next = Self.simplifiedText(next)   // build-54：存簡體，簡繁切換後照樣聯想
        pairs[prev, default: [:]][next, default: 0] += 1
        let total = pairs.values.reduce(0) { $0 + $1.count }
        if total > 3000 {                          // 太多了：去掉只出現過一次的最舊一批
            var removed = 0
            for (p, m) in pairs {
                for (n, c) in m where c <= 1 { pairs[p]?[n] = nil; removed += 1; if removed >= 500 { break } }
                if pairs[p]?.isEmpty == true { pairs[p] = nil }
                if removed >= 500 { break }
            }
        }
        touched()
    }

    /// prev 後面學到的詞，次數多的在前（build-54：返回簡體，顯示前由調用方按簡繁轉換）
    func next(after prev: String) -> [String] {
        guard let m = pairs[Self.simplifiedText(prev)] else { return [] }
        return m.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(12).map { $0.key }
    }

    func forgetPair(_ prev0: String, _ next0: String) {
        let prev = Self.simplifiedText(prev0), next = Self.simplifiedText(next0)   // build-54：候選欄顯示的可能是繁體
        pairs[prev]?[next] = nil
        if pairs[prev]?.isEmpty == true { pairs[prev] = nil }
        touched(); save()
    }

    /// 常用語
    /// 內購：自訂常用語是完整版功能——未解鎖（含退款撤銷）時只顯示預設的幾條；自訂過的仍存着，解鎖後恢復
    static let defaultPhrases = ["好的", "收到", "謝謝！", "稍等一下", "我在路上，馬上到。"]
    var phrases: [String] {
        get {
            guard NqUnlock.isUnlocked else { return Self.defaultPhrases }
            return (UserDefaults.standard.array(forKey: "phrases") as? [String]) ?? Self.defaultPhrases
        }
        set { UserDefaults.standard.set(newValue, forKey: "phrases") }
    }

    /// 最近用過的表情
    var recentEmoji: [String] {
        get { UserDefaults.standard.stringArray(forKey: "recentEmoji") ?? [] }
        set { UserDefaults.standard.set(Array(newValue.prefix(32)), forKey: "recentEmoji") }
    }
    /// 2026-12-07 符號面板改版：最近用過的符號（只存本鍵盤 UserDefaults.standard，最多 16 個）
    var recentSymbols: [String] {
        get { UserDefaults.standard.stringArray(forKey: "recentSymbols") ?? [] }
        set { UserDefaults.standard.set(Array(newValue.prefix(16)), forKey: "recentSymbols") }
    }
    func usedSymbol(_ e: String) {
        guard !Self.paused else { return }      // 2026-12-10 無痕模式
        var r = recentSymbols
        r.removeAll { $0 == e }
        r.insert(e, at: 0)
        recentSymbols = r
    }
    func usedEmoji(_ e: String) {
        guard !Self.paused else { return }      // 2026-12-10 無痕模式
        var r = recentEmoji
        r.removeAll { $0 == e }
        r.insert(e, at: 0)
        recentEmoji = r
    }
}
