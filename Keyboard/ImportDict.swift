import Foundation

/// build-28（用户 2026-10-24）：导入自定义词库。
///
/// 流程：主程序「导入词库」选一个 TXT → 这里转换成引擎认的 UTF-16 “编码<TAB>词<CRLF>”（与自造词文件同格式），
/// 写到 App Group 共享容器；键盘只有在“允许完全访问”打开时才能读共享容器，
/// 读到了就复制一份到键盘自己的文件夹，在打开码表前交给引擎（nq_set_import）。
/// build-29：导入的词库整套替换内置码表（同码按文件顺序）；内置码表的词改作重码补词、空码猜词的来源（与导入词去重）。
/// 关掉完全访问后键盘继续用那份副本；更换或更新需再打开完全访问。整个过程不联网。
/// build-35：除 TXT 外还认 Windows 的 .MB 码表（念青 MB / 微软码表生成器的标准 MB），由 C（Core/nqmbimport.c，
/// = Windows MbToTxt 的还原代码）转成 TXT 再解析。
///
/// build-44（用户 2026-11-01 23:09–23:25）：导入的两个位置不再绑 86 / 98，叫「一号词库」「二号词库」
/// （共享容器 NqwbSlot1.import.txt / NqwbSlot2.import.txt；键盘文件夹 NqwbSlot1 / NqwbSlot2，自造词、词序各自分开）；
/// 键盘「码表」四选一：86五笔 / 98五笔 / 一号词库 / 二号词库（未导入的不出现）。
/// 每个词库按自己的码长（仿 Windows 码长设置）：文件第一行写头（Core/nqcore.c imp_header）——
///   [NQIMPORT]⇥v=2⇥host=86⇥max=N⇥mode=rule|concat|none[⇥rules=…]
///   max = 文件里最长的编码（最多 32 个字母；带 [Description] MaxCodes 的取两者大的）；满码才自动上屏。
///   rule = MB 或带 [Rule] 的微软标准 TXT，按它自己的取码规则造词；concat = 无规则的变长词库（拼音一类），造词 = 各字完整编码相连；
///   none = 无规则的定长词库，不自动造词。host = 打开时垫底的内置码表（导入时当前的 86 / 98 五笔；补词、拼音、九宫格用它）。
/// 老用户（build-28～43）的 Nqwb86.import.txt / Nqwb98.import.txt 迁移成一号 / 二号词库（头 v=1 = 照旧按 86 / 98 内置码表的
/// 码长和造词规则，与 build-43 完全相同），原文件改名 .migrated 留着；见 migrateShared / migrateLocal。
///
/// 这个文件主程序和键盘都编译（两边桥接头都含 nqmbimport.h）。
enum ImportDict {
    /// build-44：两个导入位置
    static let slots = [1, 2]
    static func fileName(_ slot: Int) -> String { NqTable.dirName(slot) + ".import.txt" }
    /// build-28～43 按 86 / 98 存的旧文件名（只用于迁移）
    static func legacyName(_ edition: Int) -> String { NqEdition.tableName(edition) + ".import.txt" }
    /// 旧版 86 → 一号，98 → 二号
    static func slotForLegacy(_ edition: Int) -> Int { edition == 98 ? 2 : 1 }
    /// 最多导入的条数（再多键盘内存吃紧）
    static let maxEntries = 200_000
    /// build-44：编码最长几个字母（引擎 MB_MAX_CODES = 32）
    static let maxCodeLen = 32

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: PunctKeyStore.groupID)
    }
    static func fileURL(_ slot: Int) -> URL? { containerURL?.appendingPathComponent(fileName(slot)) }

    /// 头里的信息（没有头 = 旧文件：host 86、mode legacy）
    struct Header {
        var host = 86
        var max = 4
        var mode = "legacy"       // legacy / rule / concat / none
    }

    /// 读文件第一行的头（UTF-16LE，BOM 之后）
    static func header(of u: URL) -> Header? {
        guard let fh = try? FileHandle(forReadingFrom: u) else { return nil }
        defer { try? fh.close() }
        let d = fh.readData(ofLength: 2048)
        return header(in: d)
    }
    static func header(in d: Data) -> Header? {
        guard d.count >= 2 else { return nil }
        var body = d
        if body.count >= 2 && body[body.startIndex] == 0xFF && body[body.startIndex + 1] == 0xFE { body = body.dropFirst(2) }
        let n = body.count - body.count % 2
        guard let s = String(data: body.prefix(n), encoding: .utf16LittleEndian) else { return nil }
        let first = s.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }).first ?? ""
        guard first.hasPrefix("[NQIMPORT]") else { return nil }
        var h = Header()
        var v2 = false
        for f in first.split(separator: "\t") {
            if f == "v=2" { v2 = true }
            else if f.hasPrefix("host=") { h.host = NqEdition.normalized(Int(f.dropFirst(5)) ?? 86) }   // build-51：可为 6（新世纪）
            else if f.hasPrefix("max="), let m = Int(f.dropFirst(4)) { h.max = m }
            else if f.hasPrefix("mode=") { h.mode = String(f.dropFirst(5)) }
        }
        if !v2 { h.mode = "legacy"; h.max = 4 }
        return h
    }

    /// 共享容器里已导入的词库：条数、修改时间、码长、造词方式。没有 = nil
    static func info(_ slot: Int) -> (count: Int, date: Date, header: Header)? {
        guard let u = fileURL(slot) else { return nil }
        return info(at: u)
    }
    static func info(at u: URL) -> (count: Int, date: Date, header: Header)? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: u.path),
              let d = a[.modificationDate] as? Date, let data = try? Data(contentsOf: u) else { return nil }
        var n = 0
        data.withUnsafeBytes { p in
            let w = p.bindMemory(to: UInt16.self)
            for c in w where c == 0x0A { n += 1 }
        }
        let h = header(in: data.prefix(2048))
        if h != nil { n -= 1 }                     // 头这一行不算
        return n > 0 ? (n, d, h ?? Header()) : nil
    }

    /// 共享容器里有没有这个词库（只看文件在不在，不读内容——设置页每次重算都会调用）
    static func exists(_ slot: Int) -> Bool {
        guard let u = fileURL(slot) else { return false }
        return FileManager.default.fileExists(atPath: u.path)
    }

    /// build-44：主程序启动时做一次——共享容器里的旧 86 / 98 导入词库迁移成一号 / 二号，设置里原来用着导入词库的改选对应的词库
    static func migrateApp() {
        NqPrefs.migrateSlotSelection(legacy: migrateShared())
    }

    static func remove(_ slot: Int) {
        if let u = fileURL(slot) { try? FileManager.default.removeItem(at: u) }
    }

    /// 给用户看的码长 / 造词说明
    static func describe(_ h: Header) -> String {
        switch h.mode {
        case "rule": return "码长 \(h.max)，按词库自带的取码规则造词"
        case "concat": return "码长 \(h.max)，造词取各字完整编码相连"
        case "none": return "码长 \(h.max)，不自动造词"
        default: return "码长 4，按\(NqEdition.label(h.host))规则造词"
        }
    }

    // MARK: - build-44 迁移（build-28～43 的 86 / 98 导入词库 → 一号 / 二号词库）

    /// 把旧文件内容加上 v=1 头写成新文件；成功后旧文件改名 .migrated（不删，留底）。返回 true = 迁移了
    private static func migrateFile(old: URL, new: URL, host: Int) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path),
              var body = try? Data(contentsOf: old) else { return false }
        if body.count >= 2 && body[body.startIndex] == 0xFF && body[body.startIndex + 1] == 0xFE { body = body.dropFirst(2) }
        guard let head = ("\u{FEFF}[NQIMPORT]\tv=1\thost=\(host)\r\n").data(using: .utf16LittleEndian) else { return false }
        var out = Data(head)
        out.append(body)
        do { try out.write(to: new, options: .atomic) } catch { return false }
        let bak = old.deletingLastPathComponent().appendingPathComponent(old.lastPathComponent + ".migrated")
        try? fm.removeItem(at: bak)
        if (try? fm.moveItem(at: old, to: bak)) == nil { try? fm.removeItem(at: old) }
        return true
    }

    /// 共享容器（主程序；键盘开着完全访问时也做）。返回迁移了的旧版本（86 / 98）
    @discardableResult static func migrateShared() -> Set<Int> {
        guard let dir = containerURL else { return [] }
        var done = Set<Int>()
        for ed in [86, 98] {      // build-51：旧版导入词库只有 86 / 98（新世纪没有旧文件）
            let old = dir.appendingPathComponent(legacyName(ed))
            if migrateFile(old: old, new: dir.appendingPathComponent(fileName(slotForLegacy(ed))), host: ed) { done.insert(ed) }
        }
        return done
    }

    /// 键盘自己的文件夹（base = Application Support）：旧副本 Nqwb86/Nqwb86.import.txt → NqwbSlot1/NqwbSlot1.import.txt，
    /// 同时把那个版本的自造词、词序复制一份过去（导入词库开着时造的词原来存在 86 / 98 的文件夹里；原文件不动）。
    @discardableResult static func migrateLocal(base: URL) -> Set<Int> {
        let fm = FileManager.default
        var done = Set<Int>()
        for ed in [86, 98] {      // build-51：旧版导入词库只有 86 / 98（新世纪没有旧文件）
            let oldDir = base.appendingPathComponent(NqEdition.tableName(ed), isDirectory: true)
            let old = oldDir.appendingPathComponent(legacyName(ed))
            guard fm.fileExists(atPath: old.path) else { continue }
            let slot = slotForLegacy(ed)
            let newDir = base.appendingPathComponent(NqTable.dirName(slot), isDirectory: true)
            try? fm.createDirectory(at: newDir, withIntermediateDirectories: true)
            for f in ["Nqwb86.usr.txt", "Nqwb86.ord.txt"] {     // 引擎在每个文件夹里都用这两个文件名
                let src = oldDir.appendingPathComponent(f), dst = newDir.appendingPathComponent(f)
                if fm.fileExists(atPath: src.path) && !fm.fileExists(atPath: dst.path) { try? fm.copyItem(at: src, to: dst) }
            }
            if migrateFile(old: old, new: newDir.appendingPathComponent(fileName(slot)), host: ed) { done.insert(ed) }
        }
        return done
    }

    /// build-35：Windows 的 .MB 码表（念青 MB / 微软标准 MB）→ 码表生成器源 TXT（[Text] 节“词编码”，parse 照常认）。
    /// 不是 MB 返回 nil；是 MB 但读不出来返回 ""（调用方提示“MB 文件已损坏”）。
    static func mbText(_ d: Data) -> String? {
        let ok: Bool = d.withUnsafeBytes { nq_mb_is($0.baseAddress, UInt32(clamping: $0.count)) != 0 }
        guard ok else { return nil }
        var out: UnsafeMutablePointer<UInt16>? = nil
        var n: UInt32 = 0, ent: UInt32 = 0
        let r: Int32 = d.withUnsafeBytes { nq_mb_to_txt($0.baseAddress, UInt32(clamping: $0.count), &out, &n, &ent) }
        guard r == 0, let p = out else { return "" }
        defer { nq_mb_free(p) }
        let units = UnsafeBufferPointer(start: p, count: Int(n))
        let body = units.first == 0xFEFF ? UnsafeBufferPointer(rebasing: units.dropFirst()) : units
        return String(decoding: body, as: UTF16.self)
    }

    struct Result {
        var entries: [(code: String, word: String)] = []
        var skipped = 0            // 认不出的行
        var duplicates = 0         // 重复的行
        var truncated = false      // 超过 maxEntries
        /// build-44：[Description] 的 MaxCodes（没有 = nil）、[Rule] 的规则（ca4=p11+p21+p31+n11 这样的行）
        var descMax: Int? = nil
        var rules: [String] = []
        /// build-44：编码最长几个字母
        var maxLen: Int { entries.reduce(0) { max($0, $1.code.count) } }

        /// build-44：码长 = 文件里最长的编码（带 MaxCodes 的取两者大的），1～32
        var codeLength: Int { min(ImportDict.maxCodeLen, max(1, max(maxLen, descMax ?? 0))) }
        /// build-44：造词方式。有规则 = rule；没有规则时看词组（2 字以上）的编码：
        /// 几乎都（95% 以上）等于码长 = 定长（五笔一类）→ none；否则 = 变长（拼音一类）→ concat。
        var mode: String {
            if !rules.isEmpty { return "rule" }
            let L = codeLength
            var multi = 0, full = 0
            for e in entries where e.word.count >= 2 {
                multi += 1
                if e.code.count == L { full += 1 }
            }
            if multi == 0 { return "none" }
            return full * 100 >= multi * 95 ? "none" : "concat"
        }
    }

    /// 读文本：带 BOM 的 UTF-8 / UTF-16LE / UTF-16BE，否则先试 UTF-8，再试 GB18030（GBK）
    static func decode(_ d: Data) -> String? {
        let b = [UInt8](d.prefix(3))
        if b.count >= 2 && b[0] == 0xFF && b[1] == 0xFE { return String(data: d.dropFirst(2), encoding: .utf16LittleEndian) }
        if b.count >= 2 && b[0] == 0xFE && b[1] == 0xFF { return String(data: d.dropFirst(2), encoding: .utf16BigEndian) }
        if b.count >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF { return String(data: d.dropFirst(3), encoding: .utf8) }
        if let s = String(data: d, encoding: .utf8) { return s }
        let gb = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        return String(data: d, encoding: String.Encoding(rawValue: gb))
    }

    /// build-44：编码 1～32 个小写字母（原 1～4）
    private static func isCode(_ s: Substring) -> Bool {
        !s.isEmpty && s.count <= maxCodeLen && s.unicodeScalars.allSatisfy { $0.value >= 0x61 && $0.value <= 0x7A }
    }
    private static func isWord(_ s: Substring) -> Bool {
        !s.isEmpty && s.count <= 32 && !s.unicodeScalars.contains { $0.value < 0x80 && !CharacterSet.alphanumerics.contains($0) }
            && s.unicodeScalars.contains { $0.value >= 0x2E80 }
    }
    /// build-44：微软码表生成器的造词规则行 ca4=p11+p21+p31+n11（c + e/a/b + 字数 = 若干 p/n + 第几字 + 第几码，用 + 连）
    static func isRule(_ s: String) -> Bool {
        let u = Array(s.unicodeScalars).map { $0.value }
        func digit(_ v: UInt32) -> Bool { v >= 0x30 && v <= 0x39 }
        let c: UInt32 = 0x63, e: UInt32 = 0x65, a: UInt32 = 0x61, b: UInt32 = 0x62, eq: UInt32 = 0x3D
        let p: UInt32 = 0x70, n: UInt32 = 0x6E, plus: UInt32 = 0x2B
        guard u.count >= 6, u[0] == c, u[1] == e || u[1] == a || u[1] == b else { return false }
        var i = 2, digits = 0
        while i < u.count, digit(u[i]) { i += 1; digits += 1 }
        guard digits >= 1, digits <= 2, i < u.count, u[i] == eq else { return false }
        i += 1
        var units = 0
        while i < u.count {
            guard u[i] == p || u[i] == n else { return false }
            i += 1
            guard i < u.count, digit(u[i]), u[i] != 0x30 else { return false }
            i += 1
            var cd = 0
            while i < u.count, digit(u[i]) { i += 1; cd += 1 }
            guard cd >= 1, cd <= 2 else { return false }
            units += 1
            if i < u.count { guard u[i] == plus else { return false }; i += 1; guard i < u.count else { return false } }
        }
        return units >= 1 && units <= maxCodeLen
    }

    /// 认这些写法（每行一条，# 或 ; 开头的行忽略；[Description] [Rule] [Text] 节按微软码表生成器的意思读）：
    ///   词<TAB或空格>编码　　编码<TAB或空格>词　　词编码（微软码表生成器格式，如“念青wyge”）
    ///   编码 词1 词2 …（一码多词，按先后排）
    static func parse(_ text: String) -> Result {
        var r = Result()
        var seen = Set<String>()
        var section = "[text]"                       // 没有节标题的文件：整篇都是词条
        func add(_ c: Substring, _ w: Substring) {
            let key = c + "\t" + w
            if seen.contains(String(key)) { r.duplicates += 1; return }
            if r.entries.count >= maxEntries { r.truncated = true; return }
            seen.insert(String(key)); r.entries.append((String(c), String(w)))
        }
        for raw in text.split(whereSeparator: { $0.isNewline }) {   // "\r\n" 在 Swift 里是一个 Character
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") || line.hasPrefix("//") { continue }
            if line.hasPrefix("[") && line.hasSuffix("]") { section = line.lowercased(); continue }
            if section == "[description]" {
                let kv = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if kv.count == 2, kv[0].lowercased() == "maxcodes", let m = Int(kv[1]), m >= 1 { r.descMax = min(m, maxCodeLen) }
                continue
            }
            if section == "[rule]" {
                let s = line.replacingOccurrences(of: " ", with: "").lowercased()
                if isRule(s) && r.rules.count < 16 { r.rules.append(s) }
                continue
            }
            if section != "[text]" { continue }
            let parts = line.split(whereSeparator: { $0 == "\t" || $0 == " " || $0 == "\u{3000}" })
            if parts.count >= 2 {
                if isCode(parts[0]) && parts.dropFirst().allSatisfy(isWord) {
                    for w in parts.dropFirst() { add(parts[0].lowercased()[...], w) }
                    continue
                }
                if parts.count == 2 && isWord(parts[0]) && isCode(parts[1]) { add(parts[1].lowercased()[...], parts[0]); continue }
                r.skipped += 1; continue
            }
            // 词编码（无分隔）：末尾 1～32 个小写字母是编码
            let s = Substring(line)
            var i = s.endIndex, n = 0
            while i > s.startIndex, n < maxCodeLen {
                let j = s.index(before: i)
                guard let u = s[j].unicodeScalars.first, s[j].unicodeScalars.count == 1, u.value >= 0x61, u.value <= 0x7A else { break }
                i = j; n += 1
            }
            if n > 0, isWord(s[..<i]) { add(s[i...], s[..<i]) } else { r.skipped += 1 }
        }
        return r
    }

    /// 写进共享容器（第一行 v=2 头）。host = 垫底的内置码表（86 / 98）。返回错误说明，nil = 成功
    static func save(_ r: Result, slot: Int, host: Int) -> String? {
        guard let u = fileURL(slot) else { return "无法访问共享容器（App Group）。" }
        let mode = r.mode
        var s = "\u{FEFF}[NQIMPORT]\tv=2\thost=\(NqEdition.normalized(host))\tmax=\(r.codeLength)\tmode=\(mode)"
        if mode == "rule" { s += "\trules=" + r.rules.joined(separator: ";") }
        s += "\r\n"
        s.reserveCapacity(r.entries.count * 12)
        for e in r.entries { s += e.code; s += "\t"; s += e.word; s += "\r\n" }
        guard let d = s.data(using: .utf16LittleEndian) else { return "转换失败。" }
        do { try d.write(to: u, options: .atomic) } catch { return "写入失败：\(error.localizedDescription)" }
        return nil
    }
}
