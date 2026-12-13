import Foundation

/// build-28（用户 2026-10-24）：導入自定義詞庫。
///
/// 流程：主程式「導入詞庫」選一個 TXT → 這裏轉換成引擎認的 UTF-16 “編碼<TAB>詞<CRLF>”（與自造詞文件同格式），
/// 寫到 App Group 共享容器；鍵盤只有在“允許完全訪問”打開時才能讀共享容器，
/// 讀到了就複製一份到鍵盤自己的資料夾，在打開碼表前交給引擎（nq_set_import）。
/// build-29：導入的詞庫整套替換內置碼表（同碼按文件順序）；內置碼表的詞改作重碼補詞、空碼猜詞的來源（與導入詞去重）。
/// 關掉完全訪問後鍵盤繼續用那份副本；更換或更新需再打開完全訪問。整個過程不聯網。
/// build-35：除 TXT 外還認 Windows 的 .MB 碼表（念青 MB / 微軟碼表生成器的標準 MB），由 C（Core/nqmbimport.c，
/// = Windows MbToTxt 的還原代碼）轉成 TXT 再解析。
///
/// build-44（用户 2026-11-01 23:09–23:25）：導入的兩個位置不再綁 86 / 98，叫「一號詞庫」「二號詞庫」
/// （共享容器 NqwbSlot1.import.txt / NqwbSlot2.import.txt；鍵盤資料夾 NqwbSlot1 / NqwbSlot2，自造詞、詞序各自分開）；
/// 鍵盤「碼表」四選一：86五筆 / 98五筆 / 一號詞庫 / 二號詞庫（未導入的不出現）。
/// 每個詞庫按自己的碼長（仿 Windows 碼長設定）：文件第一行寫頭（Core/nqcore.c imp_header）——
///   [NQIMPORT]⇥v=2⇥host=86⇥max=N⇥mode=rule|concat|none[⇥rules=…]
///   max = 文件裏最長的編碼（最多 32 個字母；帶 [Description] MaxCodes 的取兩者大的）；滿碼才自動上屏。
///   rule = MB 或帶 [Rule] 的微軟標準 TXT，按它自己的取碼規則造詞；concat = 無規則的變長詞庫（拼音一類），造詞 = 各字完整編碼相連；
///   none = 無規則的定長詞庫，不自動造詞。host = 打開時墊底的內置碼表（導入時當前的 86 / 98 五筆；補詞、拼音、九宮格用它）。
/// 老用户（build-28～43）的 Nqwb86.import.txt / Nqwb98.import.txt 遷移成一號 / 二號詞庫（頭 v=1 = 照舊按 86 / 98 內置碼表的
/// 碼長和造詞規則，與 build-43 完全相同），原文件改名 .migrated 留着；見 migrateShared / migrateLocal。
///
/// 這個文件主程式和鍵盤都編譯（兩邊橋接頭都含 nqmbimport.h）。
enum ImportDict {
    /// build-44：兩個導入位置
    static let slots = [1, 2]
    static func fileName(_ slot: Int) -> String { NqTable.dirName(slot) + ".import.txt" }
    /// build-28～43 按 86 / 98 存的舊文件名（只用於遷移）
    static func legacyName(_ edition: Int) -> String { NqEdition.tableName(edition) + ".import.txt" }
    /// 舊版 86 → 一號，98 → 二號
    static func slotForLegacy(_ edition: Int) -> Int { edition == 98 ? 2 : 1 }
    /// 最多導入的條數（再多鍵盤內存吃緊）
    static let maxEntries = 200_000
    /// build-44：編碼最長几個字母（引擎 MB_MAX_CODES = 32）
    static let maxCodeLen = 32

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: PunctKeyStore.groupID)
    }
    static func fileURL(_ slot: Int) -> URL? { containerURL?.appendingPathComponent(fileName(slot)) }

    /// 頭裏的資訊（沒有頭 = 舊文件：host 86、mode legacy）
    struct Header {
        var host = 86
        var max = 4
        var mode = "legacy"       // legacy / rule / concat / none
    }

    /// 讀文件第一行的頭（UTF-16LE，BOM 之後）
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
            else if f.hasPrefix("host=") { h.host = NqEdition.normalized(Int(f.dropFirst(5)) ?? 86) }   // build-51：可為 6（新世紀）
            else if f.hasPrefix("max="), let m = Int(f.dropFirst(4)) { h.max = m }
            else if f.hasPrefix("mode=") { h.mode = String(f.dropFirst(5)) }
        }
        if !v2 { h.mode = "legacy"; h.max = 4 }
        return h
    }

    /// 共享容器裏已導入的詞庫：條數、修改時間、碼長、造詞方式。沒有 = nil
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
        if h != nil { n -= 1 }                     // 頭這一行不算
        return n > 0 ? (n, d, h ?? Header()) : nil
    }

    /// 共享容器裏有沒有這個詞庫（只看文件在不在，不讀內容——設定頁每次重算都會調用）
    static func exists(_ slot: Int) -> Bool {
        guard let u = fileURL(slot) else { return false }
        return FileManager.default.fileExists(atPath: u.path)
    }

    /// 內購「完整版」：詞庫備份匯出。共享容器裏的導入詞庫 → UTF-8 TXT（微軟碼表生成器格式：[Description] MaxCodes、
    /// rule 模式另寫 [Rule]、[Text] 每行“編碼⇥詞”），用「導入詞庫」導入這個文件即按原碼長、原規則還原。沒有 / 讀不出 = nil
    static func backupText(_ slot: Int) -> String? {
        guard let u = fileURL(slot), let raw = try? Data(contentsOf: u) else { return nil }
        var d = raw
        if d.count >= 2 && d[d.startIndex] == 0xFF && d[d.startIndex + 1] == 0xFE { d = d.dropFirst(2) }
        guard var s = String(data: Data(d.prefix(d.count - d.count % 2)), encoding: .utf16LittleEndian) else { return nil }
        if s.hasPrefix("\u{FEFF}") { s.removeFirst() }
        var lines = s.split(whereSeparator: { $0.isNewline })
        var max = 4, rules: [Substring] = []
        if let first = lines.first, first.hasPrefix("[NQIMPORT]") {
            let h = header(in: raw.prefix(2048)) ?? Header()
            max = h.max
            if h.mode == "rule", let f = first.split(separator: "\t").first(where: { $0.hasPrefix("rules=") }) {
                rules = f.dropFirst(6).split(separator: ";")
            }
            lines.removeFirst()
        }
        guard !lines.isEmpty else { return nil }
        var out = "# 念青輸入法 詞庫備份：\(NqTable.label(slot))，\(lines.count) 條\r\n"
        out += "# 在「念青輸入法」應用 ›「導入詞庫」中導入本檔案即可還原\r\n"
        out += "[Description]\r\nMaxCodes=\(max)\r\n"
        if !rules.isEmpty { out += "[Rule]\r\n" + rules.joined(separator: "\r\n") + "\r\n" }
        out += "[Text]\r\n"
        out.reserveCapacity(out.count + lines.count * 12)
        for l in lines { out += l; out += "\r\n" }
        return out
    }

    /// build-44：主程式啟動時做一次——共享容器裏的舊 86 / 98 導入詞庫遷移成一號 / 二號，設定裏原來用着導入詞庫的改選對應的詞庫
    static func migrateApp() {
        NqPrefs.migrateSlotSelection(legacy: migrateShared())
    }

    static func remove(_ slot: Int) {
        if let u = fileURL(slot) { try? FileManager.default.removeItem(at: u) }
    }

    /// 給用户看的碼長 / 造詞說明
    static func describe(_ h: Header) -> String {
        switch h.mode {
        case "rule": return "碼長 \(h.max)，按詞庫自帶的取碼規則造詞"
        case "concat": return "碼長 \(h.max)，造詞取各字完整編碼相連"
        case "none": return "碼長 \(h.max)，不自動造詞"
        default: return "碼長 4，按\(NqEdition.label(h.host))規則造詞"
        }
    }

    // MARK: - build-44 遷移（build-28～43 的 86 / 98 導入詞庫 → 一號 / 二號詞庫）

    /// 把舊文件內容加上 v=1 頭寫成新文件；成功後舊文件改名 .migrated（不刪，留底）。返回 true = 遷移了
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

    /// 共享容器（主程式；鍵盤開着完全訪問時也做）。返回遷移了的舊版本（86 / 98）
    @discardableResult static func migrateShared() -> Set<Int> {
        guard let dir = containerURL else { return [] }
        var done = Set<Int>()
        for ed in [86, 98] {      // build-51：舊版導入詞庫只有 86 / 98（新世紀沒有舊文件）
            let old = dir.appendingPathComponent(legacyName(ed))
            if migrateFile(old: old, new: dir.appendingPathComponent(fileName(slotForLegacy(ed))), host: ed) { done.insert(ed) }
        }
        return done
    }

    /// 鍵盤自己的資料夾（base = Application Support）：舊副本 Nqwb86/Nqwb86.import.txt → NqwbSlot1/NqwbSlot1.import.txt，
    /// 同時把那個版本的自造詞、詞序複製一份過去（導入詞庫開着時造的詞原來存在 86 / 98 的資料夾裏；原文件不動）。
    @discardableResult static func migrateLocal(base: URL) -> Set<Int> {
        let fm = FileManager.default
        var done = Set<Int>()
        for ed in [86, 98] {      // build-51：舊版導入詞庫只有 86 / 98（新世紀沒有舊文件）
            let oldDir = base.appendingPathComponent(NqEdition.tableName(ed), isDirectory: true)
            let old = oldDir.appendingPathComponent(legacyName(ed))
            guard fm.fileExists(atPath: old.path) else { continue }
            let slot = slotForLegacy(ed)
            let newDir = base.appendingPathComponent(NqTable.dirName(slot), isDirectory: true)
            try? fm.createDirectory(at: newDir, withIntermediateDirectories: true)
            for f in ["Nqwb86.usr.txt", "Nqwb86.ord.txt"] {     // 引擎在每個資料夾裏都用這兩個文件名
                let src = oldDir.appendingPathComponent(f), dst = newDir.appendingPathComponent(f)
                if fm.fileExists(atPath: src.path) && !fm.fileExists(atPath: dst.path) { try? fm.copyItem(at: src, to: dst) }
            }
            if migrateFile(old: old, new: newDir.appendingPathComponent(fileName(slot)), host: ed) { done.insert(ed) }
        }
        return done
    }

    /// build-35：Windows 的 .MB 碼表（念青 MB / 微軟標準 MB）→ 碼表生成器源 TXT（[Text] 節“詞編碼”，parse 照常認）。
    /// 不是 MB 返回 nil；是 MB 但讀不出來返回 ""（調用方提示“MB 文件已損壞”）。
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
        var skipped = 0            // 認不出的行
        var duplicates = 0         // 重複的行
        var truncated = false      // 超過 maxEntries
        /// build-44：[Description] 的 MaxCodes（沒有 = nil）、[Rule] 的規則（ca4=p11+p21+p31+n11 這樣的行）
        var descMax: Int? = nil
        var rules: [String] = []
        /// build-44：編碼最長几個字母
        var maxLen: Int { entries.reduce(0) { max($0, $1.code.count) } }

        /// build-44：碼長 = 文件裏最長的編碼（帶 MaxCodes 的取兩者大的），1～32
        var codeLength: Int { min(ImportDict.maxCodeLen, max(1, max(maxLen, descMax ?? 0))) }
        /// build-44：造詞方式。有規則 = rule；沒有規則時看詞組（2 字以上）的編碼：
        /// 幾乎都（95% 以上）等於碼長 = 定長（五筆一類）→ none；否則 = 變長（拼音一類）→ concat。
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

    /// 讀文本：帶 BOM 的 UTF-8 / UTF-16LE / UTF-16BE，否則先試 UTF-8，再試 GB18030（GBK）
    static func decode(_ d: Data) -> String? {
        let b = [UInt8](d.prefix(3))
        if b.count >= 2 && b[0] == 0xFF && b[1] == 0xFE { return String(data: d.dropFirst(2), encoding: .utf16LittleEndian) }
        if b.count >= 2 && b[0] == 0xFE && b[1] == 0xFF { return String(data: d.dropFirst(2), encoding: .utf16BigEndian) }
        if b.count >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF { return String(data: d.dropFirst(3), encoding: .utf8) }
        if let s = String(data: d, encoding: .utf8) { return s }
        let gb = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        return String(data: d, encoding: String.Encoding(rawValue: gb))
    }

    /// build-44：編碼 1～32 個小寫字母（原 1～4）
    private static func isCode(_ s: Substring) -> Bool {
        !s.isEmpty && s.count <= maxCodeLen && s.unicodeScalars.allSatisfy { $0.value >= 0x61 && $0.value <= 0x7A }
    }
    private static func isWord(_ s: Substring) -> Bool {
        !s.isEmpty && s.count <= 32 && !s.unicodeScalars.contains { $0.value < 0x80 && !CharacterSet.alphanumerics.contains($0) }
            && s.unicodeScalars.contains { $0.value >= 0x2E80 }
    }
    /// build-44：微軟碼表生成器的造詞規則行 ca4=p11+p21+p31+n11（c + e/a/b + 字數 = 若干 p/n + 第幾字 + 第幾碼，用 + 連）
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

    /// 認這些寫法（每行一條，# 或 ; 開頭的行忽略；[Description] [Rule] [Text] 節按微軟碼表生成器的意思讀）：
    ///   詞<TAB或空格>編碼　　編碼<TAB或空格>詞　　詞編碼（微軟碼表生成器格式，如“念青wyge”）
    ///   編碼 詞1 詞2 …（一碼多詞，按先後排）
    static func parse(_ text: String) -> Result {
        var r = Result()
        var seen = Set<String>()
        var section = "[text]"                       // 沒有節標題的文件：整篇都是詞條
        func add(_ c: Substring, _ w: Substring) {
            let key = c + "\t" + w
            if seen.contains(String(key)) { r.duplicates += 1; return }
            if r.entries.count >= maxEntries { r.truncated = true; return }
            seen.insert(String(key)); r.entries.append((String(c), String(w)))
        }
        for raw in text.split(whereSeparator: { $0.isNewline }) {   // "\r\n" 在 Swift 裏是一個 Character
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
            // 詞編碼（無分隔）：末尾 1～32 個小寫字母是編碼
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

    /// 寫進共享容器（第一行 v=2 頭）。host = 墊底的內置碼表（86 / 98）。返回錯誤說明，nil = 成功
    static func save(_ r: Result, slot: Int, host: Int) -> String? {
        guard let u = fileURL(slot) else { return "無法訪問共享容器（App Group）。" }
        let mode = r.mode
        var s = "\u{FEFF}[NQIMPORT]\tv=2\thost=\(NqEdition.normalized(host))\tmax=\(r.codeLength)\tmode=\(mode)"
        if mode == "rule" { s += "\trules=" + r.rules.joined(separator: ";") }
        s += "\r\n"
        s.reserveCapacity(r.entries.count * 12)
        for e in r.entries { s += e.code; s += "\t"; s += e.word; s += "\r\n" }
        guard let d = s.data(using: .utf16LittleEndian) else { return "轉換失敗。" }
        do { try d.write(to: u, options: .atomic) } catch { return "寫入失敗：\(error.localizedDescription)" }
        return nil
    }
}
