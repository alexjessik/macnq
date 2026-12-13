import Foundation

/// 学习数据：常用单字（无联想时候选栏显示）和“上一个 → 下一个”的连打记录（联想排最前）。
/// 存在键盘自己的文件夹（Application Support/Nqwb86/learn.json），不联网。
final class Learn {
    static let shared = Learn()

    /// 还没有记录时先用这些字。build-25 及以前：五笔 86 的 25 个一级简码字“的一是了我不在人有这中上为国和要以发地产工经民同主”；
    /// build-26（用户 2026-10-23）：默认改为 你 是 我 这 好 不 那 说 没 行 对 要 他 她 就 哦 嗯 + 旧默认里没出现的字按原顺序补满 25 个，
    /// 并可在设置「默认候选字」里编辑（IdleChars.swift）。学习排序（上屏过的字排前面）不变。
    static var seed: [String] { IdleCharsStore.load() }

    private var chars: [String: Double] = [:]          // 单字 → 分数（次数，越旧越淡）
    private var pairs: [String: [String: Int]] = [:]   // 上一个 → (下一个 → 次数)
    private var py: [String: Double] = [:]             // 拼音里选过的字 / 词 → 分数（选得多的往前排）
    private var en: [String: Double] = [:]             // build-13：英文候选里点过的词（小写）→ 次数
    private var dirty = 0
    private var ticks = 0
    private let url: URL

    private struct Store: Codable { var chars: [String: Double]; var pairs: [String: [String: Int]]; var py: [String: Double]?; var en: [String: Double]? }

    private init() {
        let fm = FileManager.default
        let dir = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fm.temporaryDirectory
        let d = dir.appendingPathComponent("Nqwb86", isDirectory: true)
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        url = d.appendingPathComponent("learn.json")
        if let data = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(Store.self, from: data) {
            chars = s.chars; py = s.py ?? [:]; en = s.en ?? [:]
            // build-54（用户 2026-11-13）：连打记录一律存简体；旧记录里繁体状态记下的（這個 → 這樣）合并成简体
            for (p, m) in s.pairs {
                let sp = Self.simplifiedText(p)
                for (n, c) in m { pairs[sp, default: [:]][Self.simplifiedText(n), default: 0] += c }
            }
        }
        Self.lock.lock(); Self._loaded = true; Self.lock.unlock()
    }

    /// build-22：保存改成后台。主线程只拷一份数据（字典是写时复制，很快），JSON 编码和写文件在串行后台队列里做，
    /// 并用 performExpiringActivity 向系统要一点时间，键盘收起后进程被挂起前尽量写完（.atomic：写不完也不会写坏旧文件）。
    /// sync: true 只用于马上 exit(0) 的地方。
    private static let io = DispatchQueue(label: "nq.learn.save", qos: .utility)
    private static let lock = NSLock()
    private static var _loaded = false
    /// 学习数据已经读进来了吗（没读进来就不必为了保存去读它，不阻塞主线程）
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
    /// viewWillDisappear 用：只有已经载入、并且有改动时才保存（后台）
    /// 2026-12-10（用户）：无痕模式（只手动开，2026-12-11 起密码框不再自动）：什么都不学（常用字、连打、拼音选词、英文词、最近符号 / 表情）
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

    /// 上屏了一个单字
    func usedChar(_ c0: String) {
        guard !Self.paused else { return }      // 2026-12-10 无痕模式
        let c = Self.simplified(c0)             // build-28：繁体状态上屏的“這”也记成“这”，简繁切换后不重复
        chars[c, default: 0] += 1
        ticks += 1
        if ticks >= 200 {                       // 旧的慢慢淡出，最近常用的排前面
            ticks = 0
            for (k, v) in chars { let n = v * 0.85; chars[k] = n < 0.3 ? nil : n }
        }
        if chars.count > 400 {
            for (k, _) in chars.sorted(by: { $0.value < $1.value }).prefix(chars.count - 300) { chars[k] = nil }
        }
        touched()
    }

    /// 无联想时显示的 25 个字：上屏过的字按分数在前，不够时按 seed（默认候选字）的顺序补足
    func topChars(_ n: Int = IdleChars.count) -> [String] {
        // build-28：旧版本可能记下了繁体字（這），先折成简体再去重；显示时再按简繁状态转换（调用方 toOutput）
        var out: [String] = []
        for (k, _) in chars.sorted(by: { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }) where out.count < n {
            let c = Self.simplified(k)
            if !out.contains(c) { out.append(c) }
        }
        for s in Self.seed where out.count < n && !out.contains(s) { out.append(s) }
        return out
    }

    /// build-28：单个繁体字 → 简体字（這 → 这），别的原样
    static func simplified(_ c: String) -> String {
        guard c.unicodeScalars.count == 1, let u = c.unicodeScalars.first,
              let r = Unicode.Scalar(nq_simplified_char(u.value)) else { return c }
        return String(Character(r))
    }

    /// build-54：一串字逐字转简体（繁体状态上屏的“這樣”记成“这样”），非繁体字原样
    static func simplifiedText(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            if let r = Unicode.Scalar(nq_simplified_char(u.value)) { out.append(r) } else { out.append(u) }
        }
        return String(out)
    }

    func forgetChar(_ c: String) {
        let sc = Self.simplified(c)             // build-28：候选栏显示的可能是繁体
        for k in chars.keys where k == c || Self.simplified(k) == sc { chars[k] = nil }
        touched(); save()
    }

    /// 拼音里选了一个字 / 词
    func usedPinyin(_ w: String) {
        guard !Self.paused else { return }      // 2026-12-10 无痕模式
        guard !w.isEmpty, w.count <= 8 else { return }
        py[w, default: 0] += 1
        if py.count > 1500 {
            for (k, _) in py.sorted(by: { $0.value < $1.value }).prefix(py.count - 1200) { py[k] = nil }
        }
        touched()
    }

    /// 拼音候选按用户习惯往前挪：只在“用掉的字母数相同、是否完全匹配相同”的一段里调整，
    /// 选过的排前面（次数多的更前），没选过的保持词库顺序。单字也参考“常用字”的分数。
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

    /// build-13：英文候选里点了一个词
    func usedEnglish(_ w: String) {
        guard !Self.paused else { return }      // 2026-12-10 无痕模式
        guard !w.isEmpty, w.count <= 30 else { return }
        en[w, default: 0] += 1
        if en.count > 1500 {
            for (k, _) in en.sorted(by: { $0.value < $1.value }).prefix(en.count - 1200) { en[k] = nil }
        }
        touched()
    }

    /// 以 prefix 开头、点过的英文词，次数多的在前
    func englishPicked(prefix: String) -> [String] {
        en.filter { $0.key.hasPrefix(prefix) }
          .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
          .prefix(8).map { $0.key }
    }

    /// 连着上屏了 prev 和 next
    func usedPair(_ prev: String, _ next: String) {
        guard !Self.paused else { return }      // 2026-12-10 无痕模式
        guard !prev.isEmpty, !next.isEmpty, prev.count <= 8, next.count <= 8 else { return }
        let prev = Self.simplifiedText(prev), next = Self.simplifiedText(next)   // build-54：存简体，简繁切换后照样联想
        pairs[prev, default: [:]][next, default: 0] += 1
        let total = pairs.values.reduce(0) { $0 + $1.count }
        if total > 3000 {                          // 太多了：去掉只出现过一次的最旧一批
            var removed = 0
            for (p, m) in pairs {
                for (n, c) in m where c <= 1 { pairs[p]?[n] = nil; removed += 1; if removed >= 500 { break } }
                if pairs[p]?.isEmpty == true { pairs[p] = nil }
                if removed >= 500 { break }
            }
        }
        touched()
    }

    /// prev 后面学到的词，次数多的在前（build-54：返回简体，显示前由调用方按简繁转换）
    func next(after prev: String) -> [String] {
        guard let m = pairs[Self.simplifiedText(prev)] else { return [] }
        return m.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(12).map { $0.key }
    }

    func forgetPair(_ prev0: String, _ next0: String) {
        let prev = Self.simplifiedText(prev0), next = Self.simplifiedText(next0)   // build-54：候选栏显示的可能是繁体
        pairs[prev]?[next] = nil
        if pairs[prev]?.isEmpty == true { pairs[prev] = nil }
        touched(); save()
    }

    /// 常用语
    var phrases: [String] {
        get { (UserDefaults.standard.array(forKey: "phrases") as? [String])
              ?? ["好的", "收到", "谢谢！", "稍等一下", "我在路上，马上到。"] }
        set { UserDefaults.standard.set(newValue, forKey: "phrases") }
    }

    /// 最近用过的表情
    var recentEmoji: [String] {
        get { UserDefaults.standard.stringArray(forKey: "recentEmoji") ?? [] }
        set { UserDefaults.standard.set(Array(newValue.prefix(32)), forKey: "recentEmoji") }
    }
    /// 2026-12-07 符号面板改版：最近用过的符号（只存本键盘 UserDefaults.standard，最多 16 个）
    var recentSymbols: [String] {
        get { UserDefaults.standard.stringArray(forKey: "recentSymbols") ?? [] }
        set { UserDefaults.standard.set(Array(newValue.prefix(16)), forKey: "recentSymbols") }
    }
    func usedSymbol(_ e: String) {
        guard !Self.paused else { return }      // 2026-12-10 无痕模式
        var r = recentSymbols
        r.removeAll { $0 == e }
        r.insert(e, at: 0)
        recentSymbols = r
    }
    func usedEmoji(_ e: String) {
        guard !Self.paused else { return }      // 2026-12-10 无痕模式
        var r = recentEmoji
        r.removeAll { $0 == e }
        r.insert(e, at: 0)
        recentEmoji = r
    }
}
