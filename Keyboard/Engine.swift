import Foundation

/// 包一层 C 引擎（Core/nqcore.c），给键盘界面用。
/// 输入规则和 Windows 版是同一份 C 代码。
final class Engine {
    static let shared = Engine()
    private(set) var openError: Int32 = -1
    private var buf = [UInt16](repeating: 0, count: 512)

    var ready: Bool { nq_ready() != 0 }

    /// 打开码表。码表 Nqwb86.MB 放在键盘扩展的资源里；自造词、词序存在键盘自己的文件夹。
    /// build-35：按设置「码表：86 / 98」打开 Nqwb86.MB 或 Nqwb98.MB；自造词 / 词序按版本放在
    /// Application Support/Nqwb86 或 Nqwb98 文件夹（86 仍是原来的文件夹，老用户的自造词照常）。
    /// build-44：码表四选一（NqTable；build-49 加临时拼音）。86 / 98 五笔 = 只用内置码表（不再叠导入词库）；一号 / 二号词库 = 打开头里 host 指的
    /// 内置码表垫底、导入词库整套替换（同 build-29），自造词 / 词序 / 导入副本在 NqwbSlot1 / NqwbSlot2 文件夹。
    /// build-49：临时拼音（NqTable.pinyin）= 打开底层五笔 tableEdition（和选 86 / 98 完全一样），只多记 pinyinTable = true
    func open() {
        if ready { return }
        let fm = FileManager.default
        let base = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fm.temporaryDirectory
        baseDir = base
        if NqApp.pinyinOnly {
            // 2026-12-10 念青拼音：包里不带五笔码表（Nqwb86.MB 已去掉）；C 引擎只做标点 / 全角 / 繁体输出（nq_open_punct），
            // 拼音全在 Core/nqpy.c。用户词 pyuser.txt 放 NqPinyin 文件夹（第一版放在 Nqwb86 文件夹的，搬过来）
            let dir = base.appendingPathComponent("NqPinyin", isDirectory: true)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let old = base.appendingPathComponent("Nqwb86", isDirectory: true).appendingPathComponent("pyuser.txt")
            let new = dir.appendingPathComponent("pyuser.txt")
            if !fm.fileExists(atPath: new.path) && fm.fileExists(atPath: old.path) { try? fm.moveItem(at: old, to: new) }
            pyDir = dir
            // 2026-12-13（用户）加回一号 / 二号词库：选着、键盘文件夹里有副本时，C 引擎打开空底（SlotBase，无五笔数据）+ 导入的词库，
            // 走码表引擎（nqcore）；自造词、词序在 NqwbSlot1 / NqwbSlot2 文件夹（和拼音的 pyuser.txt 分开）。否则照旧 nq_open_punct + 拼音
            let avail = syncImports()
            let want = NqPrefs.selectedTable(available: avail)
            if NqTable.isSlot(want), let local = localImportURL(want), let mb = SlotBase.write(to: base) {
                let ud = base.appendingPathComponent(NqTable.dirName(want), isDirectory: true)
                try? fm.createDirectory(at: ud, withIntermediateDirectories: true)
                nq_set_import(local.path)
                openError = nq_open(mb.path, ud.path)
                if openError == 0 && nq_import_count() > 0 {
                    pinyinTable = false
                    table = want
                    userDir = ud
                    importDate = Self.modDate(local)
                    Settings.shared.applyToEngine()
                    return
                }
                nq_close()                                // 读不出词：退回拼音
            }
            nq_set_import("")
            pinyinTable = true
            table = 86
            userDir = dir
            importDate = nil
            openError = nq_open_punct()
            Settings.shared.applyToEngine()
            return
        }
        migrateOnce(base)
        let avail = syncImports()
        pinyinTable = NqApp.pinyinOnly || NqTable.isPinyin(NqPrefs.selectedTable(available: avail))
        let tbl = NqPrefs.engineTable(available: avail)
        var ed = NqPrefs.tableEdition
        var local: URL? = nil
        if NqTable.isSlot(tbl), let u = localImportURL(tbl) {
            local = u
            ed = ImportDict.header(of: u)?.host ?? 86
        }
        table = local == nil ? ed : tbl
        edition = ed
        guard let mb = Bundle.main.path(forResource: NqEdition.tableName(ed), ofType: "MB") else { openError = 200; return }
        let userDir = base.appendingPathComponent(NqTable.dirName(table), isDirectory: true)
        try? fm.createDirectory(at: userDir, withIntermediateDirectories: true)
        self.userDir = userDir
        importDate = local.flatMap { Self.modDate($0) }
        nq_set_import(local?.path ?? "")
        openError = nq_open(mb, userDir.path)
        Settings.shared.applyToEngine()
    }

    /// build-35：当前打开的码表垫底的是哪套五笔（86 / 98；一号 / 二号词库 = 头里的 host）——拼音词库、关于页名字用它
    private(set) var edition = 86
    /// build-44：当前打开的码表（86 / 98 / 1 / 2）
    private(set) var table = 86
    /// build-49：设置里选的是「临时拼音」（引擎打开的仍是 table = 86 / 98 五笔；键盘中文 26 键直接进拼音状态）
    private(set) var pinyinTable = false
    /// 念青拼音：最近一次拼音查询的 词 → 音节（"zhong guo"），上屏时调频 / 造词用
    fileprivate(set) var lastPinyinPy: [String: String] = [:]
    /// build-49：设置里的码表（86 / 98 / 3 / 1 / 2）——和 NqPrefs.selectedTable 比较用
    var selected: Int { pinyinTable ? NqTable.pinyin : table }
    /// build-44：键盘这里能用的导入词库（键盘文件夹里有副本的一号 / 二号）
    private(set) var availableSlots = Set<Int>()
    /// build-35：九宫格权重表在这个串行队列上后台算；换码表前先等它做完（nq_close 会释放权重表和码表）
    static let prepQueue = DispatchQueue(label: "nq.t9prepare", qos: .utility)

    /// build-35：设置里的码表和打开的不一样就换（关掉再按新设置打开，拼音词库一起换）。正在输入编码时不换（下次再查）。
    /// 返回 true = 换了（调用方重排按键、刷新候选栏、九宫格重新准备）
    /// build-49：只是「临时拼音」和它底层的五笔之间切换（引擎码表不变）时不重开码表，只改 pinyinTable
    @discardableResult func switchEditionIfNeeded() -> Bool {
        if NqApp.pinyinOnly {
            // 念青拼音：拼音方案由 applyScheme 同步；2026-12-13 起只在 拼音 ↔ 一号 / 二号词库 之间换（重开 C 引擎）
            let want = NqPrefs.selectedTable(available: availableSlots)
            guard want != selected, !isComposing else { return false }
            reopen()
            return true
        }
        let want = NqPrefs.selectedTable(available: availableSlots)
        guard want != selected else { return false }
        guard !isComposing else { return false }
        if NqPrefs.engineTable(available: availableSlots) == table && !NqTable.isSlot(table) {
            pinyinTable = NqTable.isPinyin(want)
            return true
        }
        reopen()
        return true
    }

    /// 关掉再打开（码表 / 导入词库变了）；拼音词库按新的 host 换
    private func reopen() {
        Self.prepQueue.sync {}            // 等后台 nq_t9_prepare 做完
        _ = nq_escape()                   // 联想候选指向旧码表，先清掉
        nq_close()
        nq_py_close()
        open()
        openPinyin()
    }

    /// build-28：打开码表时用的导入词库的修改时间（nil = 没用导入词库）
    private var importDate: Date?
    private var userDir: URL?
    /// 2026-12-13 念青拼音：拼音用户词 pyuser.txt 的文件夹（NqPinyin）；选一号 / 二号词库时 userDir 是词库的文件夹，拼音的不变
    private var pyDir: URL?
    private var baseDir: URL?
    private var migrated = false

    private static func modDate(_ u: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date
    }

    /// build-44：老用户（build-28～43）的 86 / 98 导入词库迁移成一号 / 二号词库（本进程只做一次；文件已迁移就什么都不做）
    private func migrateOnce(_ base: URL) {
        guard !migrated else { return }
        migrated = true
        var legacy = ImportDict.migrateLocal(base: base)
        if SharedPrefs.groupAllowed { legacy.formUnion(ImportDict.migrateShared()) }
        NqPrefs.migrateSlotSelection(legacy: legacy)
    }

    private func localImportURL(_ slot: Int) -> URL? {
        guard let base = baseDir else { return nil }
        let u = base.appendingPathComponent(NqTable.dirName(slot), isDirectory: true).appendingPathComponent(ImportDict.fileName(slot))
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    /// build-29（用户 2026-10-24）：导入词库在键盘自己的文件夹里留一份副本。
    /// 开着完全访问时按主程序共享容器里的文件同步（新导入 → 复制；主程序删了 → 删副本）；
    /// 关掉完全访问后键盘读不到共享容器，就继续用这份副本——更换或更新词库需要再打开完全访问。
    /// build-44：一号、二号两个都同步。返回键盘这里能用的（有副本的）词库。
    @discardableResult private func syncImports() -> Set<Int> {
        guard let base = baseDir else { availableSlots = []; return [] }
        let fm = FileManager.default
        for slot in ImportDict.slots {
            let dir = base.appendingPathComponent(NqTable.dirName(slot), isDirectory: true)
            let name = ImportDict.fileName(slot)
            let local = dir.appendingPathComponent(name)
            guard SharedPrefs.groupAllowed, let src = ImportDict.fileURL(slot) else { continue }
            if let sd = Self.modDate(src) {
                if abs((Self.modDate(local) ?? .distantPast).timeIntervalSince(sd)) > 0.5 || !fm.fileExists(atPath: local.path) {
                    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                    let tmp = dir.appendingPathComponent(name + ".tmp")
                    try? fm.removeItem(at: tmp)
                    if (try? fm.copyItem(at: src, to: tmp)) != nil {
                        try? fm.setAttributes([.modificationDate: sd], ofItemAtPath: tmp.path)
                        try? fm.removeItem(at: local)
                        try? fm.moveItem(at: tmp, to: local)
                    }
                }
            } else if ImportDict.containerURL != nil {
                try? fm.removeItem(at: local)            // 主程序里删除了导入的词库
            }
        }
        var avail = Set<Int>()
        for slot in ImportDict.slots where localImportURL(slot) != nil { avail.insert(slot) }
        availableSlots = avail
        return avail
    }
    /// build-28：导入的词条数（键盘设置里显示）
    var importCount: Int { Int(nq_import_count()) }
    /// build-44：当前码长（86 / 98 = 4；导入词库 = 自己的码长）、导入词库的造词方式（nqcore.h nq_import_mode）
    var maxCodes: Int { Int(nq_max_codes()) }
    var importMode: Int { Int(nq_import_mode()) }
    /// build-44：c 是不是码元（不含万能键）。导入的拼音词库里 z 是码元，这时 zz 不当临时拼音
    func isKey(_ c: Character) -> Bool {
        guard let u = c.unicodeScalars.first, c.unicodeScalars.count == 1, u.value < 0x80 else { return false }
        return nq_is_key(u.value) != 0
    }

    /// build-28：键盘每次出现时调用。主程序里重新导入 / 删除了词库，或完全访问开关变了，就重新打开码表。
    /// 正在输入编码时不动（下次再查）。返回 true = 重新打开了
    /// build-44：同步两个词库后，设置选的码表变了（比如选的词库被删了）或当前词库的副本变了，都重新打开。
    @discardableResult func reloadImportIfChanged() -> Bool {
        if NqApp.pinyinOnly {
            // 2026-12-13：一号 / 二号词库——主程序里导入 / 删除 / 换了选择（完全访问时同步过来）就重开
            guard ready, !isComposing else { return false }
            let avail = syncImports()
            let want = NqPrefs.selectedTable(available: avail)
            let now = NqTable.isSlot(want) ? localImportURL(want).flatMap { Self.modDate($0) } : nil
            if want == selected && now == importDate { return false }
            reopen()
            return true
        }
        guard ready, !isComposing else { return false }
        let avail = syncImports()
        let want = NqPrefs.engineTable(available: avail)
        let now = NqTable.isSlot(table) ? localImportURL(table).flatMap { Self.modDate($0) } : nil
        if want == table && now == importDate {
            // build-49：引擎码表没变，只是临时拼音开 / 关（主程序里改的）：不重开，只改标记
            let py = NqTable.isPinyin(NqPrefs.selectedTable(available: avail))
            if py == pinyinTable { return false }
            pinyinTable = py
            return true
        }
        reopen()
        return true
    }

    // MARK: keys — 返回 true 表示引擎吃掉了这个键
    @discardableResult func char(_ c: Character, chinesePunct: Bool) -> Bool {
        guard let u = c.unicodeScalars.first, c.unicodeScalars.count == 1, u.value < 0x80 else { return false }
        return nq_char(u.value, chinesePunct ? 1 : 0) != 0
    }
    @discardableResult func backspace() -> Bool { nq_backspace() != 0 }
    @discardableResult func enter() -> Bool { nq_enter() != 0 }
    @discardableResult func escape() -> Bool { nq_escape() != 0 }
    @discardableResult func commitRaw() -> Bool { nq_commit_raw() != 0 }
    @discardableResult func select(_ i: Int) -> Bool { nq_select(Int32(i)) != 0 }
    @discardableResult func moveUp(_ i: Int) -> Bool { nq_move_up(Int32(i)) != 0 }
    func toggleRecord() { _ = nq_toggle_record() }
    func passed(_ c: Character) {
        if let u = c.unicodeScalars.first, c.unicodeScalars.count == 1 { nq_passed(u.value) }
    }

    /// 取出要上屏的字（取完就清空）
    func takeResult() -> String {
        let n = Int(nq_result(&buf, Int32(buf.count)))
        return n > 0 ? String(utf16CodeUnits: buf, count: n) : ""
    }

    // MARK: state
    var code: String {
        let n = Int(nq_code(&buf, Int32(buf.count)))
        return String(utf16CodeUnits: buf, count: n)
    }
    var isComposing: Bool { nq_code(&buf, 1) > 0 }
    /// build-16：有等着上屏的字（不取走）
    var hasResult: Bool { nq_has_result() != 0 }
    var isLocked: Bool { nq_is_locked() != 0 }
    var isAssoc: Bool { nq_is_assoc() != 0 }
    var isRecording: Bool { nq_is_recording() != 0 }
    var candCount: Int { Int(nq_cand_count()) }

    func word(_ i: Int) -> String {
        let n = Int(nq_cand_word(Int32(i), &buf, Int32(buf.count)))
        return String(utf16CodeUnits: buf, count: n)
    }
    func hint(_ i: Int) -> String {
        let n = Int(nq_cand_hint(Int32(i), &buf, Int32(buf.count)))
        return String(utf16CodeUnits: buf, count: n)
    }
    func isUser(_ i: Int) -> Bool { nq_cand_is_user(Int32(i)) != 0 }
    func canMove(_ i: Int) -> Bool { nq_cand_can_move(Int32(i)) != 0 }
    /// build-18 重码补词 / 无重码猜词：第 i 个候选是补的猜词
    func isGuess(_ i: Int) -> Bool { nq_cand_is_guess(Int32(i)) != 0 }
    /// 第一个猜词的序号，0 = 没有（build-52：界面不再在它前面空一格，只留着给诊断 / 测试）
    var gapAt: Int { Int(nq_gap_at()) }
    /// 2026-12-07 邻键矫正：补的猜词（gapAt 起）里前几个是猜词库词，其后是拼字
    var guessDictCount: Int { Int(nq_guess_dict_count()) }
    /// build-34 联想靠后词表：第 i 个候选的整个词（联想时含前面的字，按码表里的简体）在表里
    func isDemoted(_ i: Int) -> Bool { nq_cand_demoted(Int32(i)) != 0 }
    /// build-34 联想靠后词表：这个整词在表里（简体，2 字以上）
    static func isDemotedWord(_ w: String) -> Bool {
        let u = Array(w.utf16)
        guard u.count >= 2, u.count <= 64 else { return false }
        return nq_word_demoted(u, Int32(u.count)) != 0
    }

    // MARK: 造词
    /// 造词结束后取新词：(编码, 词)
    func takeNewWord() -> (code: String, word: String, codeUnits: [UInt16], wordUnits: [UInt16])? {
        var c = [UInt16](repeating: 0, count: 40), w = [UInt16](repeating: 0, count: 80)   // build-44：码长最多 32
        var cl: Int32 = 0, wl: Int32 = 0
        guard nq_take_newword(&c, &cl, &w, &wl) != 0 else { return nil }
        let cu = Array(c[0..<Int(cl)]), wu = Array(w[0..<Int(wl)])
        return (String(utf16CodeUnits: cu, count: cu.count), String(utf16CodeUnits: wu, count: wu.count), cu, wu)
    }
    /// 1 = 加上了，0 = 已经有了，-1 = 出错
    func addUserWord(code: [UInt16], word: [UInt16]) -> Int {
        Int(nq_user_add(code, Int32(code.count), word, Int32(word.count)))
    }
    /// 按码表的造词规则算一个词的编码；算不出返回 nil
    func makeCode(for word: String) -> [UInt16]? {
        let w = Array(word.utf16)
        guard w.count >= 2, w.count <= 64 else { return nil }
        var out = [UInt16](repeating: 0, count: 40)          // build-44：码长最多 32（nq_make_code 写到码长 + 1）
        let n = Int(nq_make_code(w, Int32(w.count), &out))
        return n > 0 ? Array(out[0..<n]) : nil
    }
    @discardableResult func deleteUserCand(_ i: Int) -> Bool { nq_user_del_cand(Int32(i)) != 0 }
}

// MARK: - build-6：临时拼音、联想词库、反查编码
extension Engine {
    /// 打开拼音词库 Pinyin.nqpy（mmap，不占多少内存；build-7 起由 pinyin-data（MIT）+ 码表生成）
    /// 2026-12-10 念青拼音：改开 NqPinyin.nqpy（Core/nqpy.c：全拼 / 双拼 / 简拼 / 整句），用户词存键盘自己的文件夹 pyuser.txt
    func openPinyin() {
        if NqApp.pinyinOnly {
            if nqpy_ready() == 0, let p = Bundle.main.path(forResource: "NqPinyin", ofType: "nqpy") {
                _ = nqpy_open(p)
                if let d = pyDir ?? userDir { _ = nqpy_user_load(d.appendingPathComponent("pyuser.txt").path) }
            }
            applyScheme()
            return
        }
        // build-35：98 版用 Pinyin98.nqpy（从 98 码表同样生成）
        guard let p = Bundle.main.path(forResource: NqEdition.pinyinName(edition), ofType: "nqpy") else { return }
        _ = nq_py_open(p)
    }

    /// 设置里的拼音方案（0 全拼，1～8 双拼）交给引擎；方案变了返回 true
    @discardableResult func applyScheme() -> Bool {
        let fz = UInt32(NqPrefs.fuzzy)                 // 2026-12-10 模糊音（主程序「词库」里开关）
        if nqpy_fuzzy() != fz { nqpy_set_fuzzy(fz) }
        let sp = Int32(NqPrefs.shuangpin)
        guard nqpy_scheme() != sp else { return false }
        nqpy_set_scheme(sp)
        return true
    }

    private static func str(_ b: [UInt16], _ n: Int) -> String { n > 0 ? String(utf16CodeUnits: b, count: n) : "" }

    /// 拼音候选：(词, 用掉的按键数, 是否用完全部按键)。词是简体（显示前再按繁体设置转换）
    /// 2026-12-10 念青拼音：全拼 / 双拼都由 Core/nqpy.c 认（双拼 used 就是按键数），第一个可能是整句
    func pinyinCands(_ letters: String) -> [(word: String, used: Int, exact: Bool)] {
        if NqApp.pinyinOnly {
            let a = Array(letters.utf8.prefix(60)).map { CChar(bitPattern: $0) }
            guard !a.isEmpty else { return [] }
            let n = Int(a.withUnsafeBufferPointer { nqpy_query($0.baseAddress, Int32($0.count)) })
            var b = [UInt16](repeating: 0, count: 130)
            var pb = [CChar](repeating: 0, count: 512)
            var out: [(word: String, used: Int, exact: Bool)] = []
            lastPinyinPy = [:]
            for i in 0..<n {
                let l = Int(nqpy_cand(Int32(i), &b, 130)); let w = Self.str(b, l)
                let pl = Int(nqpy_cand_py(Int32(i), &pb, 512))
                let py = String(decoding: pb[0..<max(0, pl)].map { UInt8(bitPattern: $0) }, as: UTF8.self)
                if lastPinyinPy[w] == nil { lastPinyinPy[w] = py }
                out.append((word: w, used: Int(nqpy_cand_used(Int32(i))), exact: nqpy_cand_flags(Int32(i)) & 4 != 0))
            }
            return out
        }
        return pinyinSearch(letters)
    }

    /// 2026-12-10：现在的双拼方案把 ing 放在分号键上（微软 / 搜狗 / 紫光）——26 键第二行 L 右边加「;」键
    static var schemeUsesSemicolon: Bool { NqApp.pinyinOnly && Engine.shared.pinyinTable && nqpy_scheme_semicolon(Int32(NqPrefs.shuangpin)) != 0 }   // 2026-12-13：选一号 / 二号词库时没有分号键

    /// 2026-12-10 念青拼音 九宫格（全拼；一号 / 二号词库时不走这里，走 t9Wubi）：digits 含 '2'～'9' 和分隔符 '，pinned 同 t9PinnedArg。
    /// used = 用掉的字符数（含分隔符）；py = 音节（空格隔开，学习用）
    private func t9PinyinNq(digits: String, pinned: String) -> [(word: String, used: Int, exact: Bool, py: String)] {
        let d = Self.cstr(digits), p = Self.cstr(pinned)
        let n = Int(nqpy_t9_query(d, Int32(digits.utf8.count), p, Int32(pinned.utf8.count)))
        var b = [UInt16](repeating: 0, count: 130)
        var pb = [CChar](repeating: 0, count: 512)
        var out: [(word: String, used: Int, exact: Bool, py: String)] = []
        lastPinyinPy = [:]
        for i in 0..<n {
            let l = Int(nqpy_cand(Int32(i), &b, 130)); let w = Self.str(b, l)
            let pl = Int(nqpy_cand_py(Int32(i), &pb, 512))
            let py = String(decoding: pb[0..<max(0, pl)].map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if lastPinyinPy[w] == nil { lastPinyinPy[w] = py }
            out.append((word: w, used: Int(nqpy_cand_used(Int32(i))), exact: nqpy_cand_flags(Int32(i)) & 4 != 0, py: py))
        }
        return out
    }

    /// 编码行显示：按切分加 ' 的拼音（双拼显示成全拼）；最近一次 pinyinCands 之后调用
    func pinyinPreedit() -> String {
        var b = [CChar](repeating: 0, count: 256)
        let l = Int(nqpy_preedit(&b, 256))
        return String(decoding: b[0..<max(0, l)].map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// 上屏了拼音候选：调频（py 为空就用最近一次查询里这个词的音节）。只存本机
    func learnPinyin(_ word: String, py: String? = nil) {
        guard NqApp.pinyinOnly, !Learn.paused, let p = py ?? lastPinyinPy[word], !p.isEmpty else { return }   // 2026-12-11：无痕不记用户词
        let w = Array(word.utf16)
        guard !w.isEmpty, w.count <= 24 else { return }
        _ = p.withCString { nqpy_user_learn($0, w, Int32(w.count)) }
    }
    /// 2026-12-10 调频（用户定的规则）：单个选择交给引擎的调频表——按当前这次查询里的位置记（选第一个不记；
    /// 不是第一个 = 待定，再选一次 = 升到第一；升过后选原来的默认 = 恢复）。必须在显示这些候选的那次查询之后、下一次查询之前调用
    @discardableResult func pickPinyin(_ word: String) -> Int {
        guard NqApp.pinyinOnly, !Learn.paused else { return -1 }   // 2026-12-11：无痕不调频
        let w = Array(word.utf16)
        guard !w.isEmpty else { return -1 }
        return Int(nqpy_pick_word(w, Int32(w.count)))
    }
    /// 删掉一个用户词 / 调频记录
    func forgetPinyin(_ word: String) {
        let w = Array(word.utf16)
        guard !w.isEmpty else { return }
        _ = nqpy_user_forget(w, Int32(w.count))
    }
    func savePinyinUser() { if NqApp.pinyinOnly { _ = nqpy_user_save() } }

    // MARK: 2026-12-11 手动加词（键盘工具栏「加词」）。无痕模式下也能加（用户自己加的），所以不看无痕开关；加 / 删完马上存盘
    /// 词的默认读音（词库里有整个词 = 最常用那条；否则逐段取）；有字没读音 = nil
    func manualWordPy(_ word: String) -> [String]? {
        let w = Array(word.utf16)
        guard NqApp.pinyinOnly, !w.isEmpty, w.count <= ManualWord.maxWordUTF16WithReading else { return nil }
        var b = [CChar](repeating: 0, count: 256)
        let n = Int(nqpy_word_py(w, Int32(w.count), &b, 256))
        guard n > 0 else { return nil }
        let py = String(decoding: b.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return ManualWord.syllables(py)
    }
    /// 一个字的全部读音（常用的在前）
    func manualCharPys(_ ch: Character) -> [String] {
        let w = Array(String(ch).utf16)
        guard NqApp.pinyinOnly, !w.isEmpty, w.count <= 2 else { return [] }
        var b = [CChar](repeating: 0, count: 256)
        guard nqpy_char_pys(w, Int32(w.count), &b, 256) > 0 else { return [] }
        return ManualWord.syllables(String(decoding: b.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self))
    }
    /// 加一条：返回下标（>= 0）；-1 读音不对，-2 词不对，-3 编码不对，-4 满了
    func manualAdd(word: String, syl: [String], code: String) -> Int {
        guard NqApp.pinyinOnly else { return -2 }
        let w = Array(word.utf16)
        let r = syl.joined(separator: " ").withCString { p in code.withCString { c in Int(nqpy_manual_add(w, Int32(w.count), p, c)) } }
        if r >= 0 { _ = nqpy_user_save() }
        return r
    }
    /// 手动加的词：(词, 读音, 编码)
    func manualList() -> [(word: String, py: String, code: String)] {
        guard NqApp.pinyinOnly else { return [] }
        var w = [UInt16](repeating: 0, count: 40)
        var p = [CChar](repeating: 0, count: 128)
        var c = [CChar](repeating: 0, count: 40)
        func s8(_ a: [CChar]) -> String { String(decoding: a.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self) }
        return (0..<Int(nqpy_manual_count())).map { i in
            let l = Int(nqpy_manual_get(Int32(i), &w, 40, &p, 128, &c, 40))
            return (word: Self.str(w, l), py: s8(p), code: s8(c))
        }
    }
    func manualDelete(_ i: Int) {
        guard NqApp.pinyinOnly, nqpy_manual_del(Int32(i)) == 0 else { return }
        _ = nqpy_user_save()
    }

    private func pinyinSearch(_ letters: String) -> [(word: String, used: Int, exact: Bool)] {
        let a = Array(letters.utf8.prefix(60)).map { CChar(bitPattern: $0) }
        guard !a.isEmpty else { return [] }
        let n = Int(a.withUnsafeBufferPointer { nq_py_search($0.baseAddress, Int32($0.count)) })
        var b = [UInt16](repeating: 0, count: 80)
        var out: [(word: String, used: Int, exact: Bool)] = []
        for i in 0..<n {
            let l = Int(nq_py_cand(Int32(i), &b, 80))
            out.append((word: Self.str(b, l), used: Int(nq_py_consumed(Int32(i))), exact: nq_py_exact(Int32(i)) != 0))
        }
        return out
    }

    /// 词库（码表里的 2～4 字词）里以 head 开头、更长的词（整词，按常用程度）
    func pinyinAssoc(_ head: String) -> [String] {
        let h = Array(head.utf16)
        guard !h.isEmpty else { return [] }
        if NqApp.pinyinOnly {                         // 念青拼音：联想用 NqPinyin.nqpy 的词
            let n = Int(nqpy_assoc(h, Int32(h.count)))
            var b = [UInt16](repeating: 0, count: 80)
            return (0..<n).map { i in let l = Int(nqpy_assoc_word(Int32(i), &b, 80)); return Self.str(b, l) }
        }
        let n = Int(nq_py_assoc(h, Int32(h.count)))
        var b = [UInt16](repeating: 0, count: 80)
        var out: [String] = []
        for i in 0..<n {
            let l = Int(nq_py_assoc_word(Int32(i), &b, 80))
            out.append(Self.str(b, l))
        }
        return out
    }

    /// 五笔编码：单字取最短的码，词取码表里的码，没有就按造词规则算
    func wubiCode(_ word: String) -> String {
        let w = Array(word.utf16)
        guard !w.isEmpty, w.count <= 64 else { return "" }
        var b = [UInt16](repeating: 0, count: 40)            // build-44：码长最多 32
        let l = Int(nq_word_code(w, Int32(w.count), &b, 40))
        return Self.str(b, l)
    }

    /// 繁体输出开着时转繁体
    func toOutput(_ s: String) -> String {
        guard Settings.shared.trad else { return s }
        var u = Array(s.utf16)
        guard !u.isEmpty else { return s }
        // build-27：扩展区简化字转繁体后可能变短，按返回的长度取
        let n = max(0, min(u.count, Int(nq_to_output(&u, Int32(u.count)))))
        return String(utf16CodeUnits: u, count: n)
    }

    /// 2026-12-06 表情候选：一律简→繁（不看繁体输出开关；Core s2t_convert）
    static func toTrad(_ s: String) -> String {
        var u = Array(s.utf16)
        guard !u.isEmpty else { return s }
        let n = max(0, min(u.count, Int(nq_s2t_text(&u, Int32(u.count)))))
        return String(utf16CodeUnits: u, count: n)
    }

    /// 造词中：把键盘自己上屏的字也记进新词
    func record(_ s: String) {
        let u = Array(s.utf16)
        if !u.isEmpty { nq_record_text(u, Int32(u.count)) }
    }
}

// MARK: - build-15：空码猜词、九宫格（五笔 / 拼音）
extension Engine {
    /// 四码空码时猜的二字词（前两码一个字 + 后两码一个字），没有 = 空
    func guesses() -> [String] {
        let n = Int(nq_guess_count())
        var b = [UInt16](repeating: 0, count: 8)
        // build-50：先取长度、再读 b。写成 str(b, nq_guess_word(…, &b, …)) 时 b 在调用前就被复制，读到的是上一个词（首个是空），长词只显示前几个字
        return (0..<n).map { i in let k = Int(nq_guess_word(Int32(i), &b, 8)); return Self.str(b, k) }
    }

    /// 1.0.1 邻键纠错：四码空码时的那四码（和空码猜词同一判断，不看「空码猜词」开关）；不是四码空码 = nil
    func locked4() -> String? {
        var b = [UInt16](repeating: 0, count: 4)
        let n = Int(nq_locked4(&b))
        return n == 4 ? Self.str(b, 4) : nil
    }

    /// 1.0.1 邻键纠错：内置码表里编码正好是 code 的词（码表顺序，不含自造词；一号 / 二号词库时为空）。只读，不改正在打的编码
    func exactWords(_ code: String) -> [String] {
        let c = Array(code.utf16)
        guard !c.isEmpty, c.count <= 8 else { return [] }
        let n = Int(nq_exact_count(c, Int32(c.count)))
        var b = [UInt16](repeating: 0, count: 64)
        // 同 build-50：先取长度、再读 b
        return (0..<n).map { i in let k = Int(nq_exact_word(Int32(i), &b, 64)); return Self.str(b, k) }
    }

    private static func cstr(_ s: String) -> [CChar] { Array(s.utf8).map { CChar(bitPattern: $0) } + [0] }

    /// 五笔九宫格：digits（'2'～'9'，最多 4 位），前 pinned.count 位用定好的字母
    /// 返回 (候选, 可能的字母编码)。候选：词、完整编码、编码是否和按键一样长、是否自造词
    func t9Wubi(digits: String, pinned: String) -> (cands: [(word: String, code: String, exact: Bool, user: Bool)], codes: [String]) {
        let d = Self.cstr(digits), p = Self.cstr(pinned)
        let n = Int(nq_t9w_search(d, Int32(digits.utf8.count), p, Int32(pinned.utf8.count)))
        var b = [UInt16](repeating: 0, count: 80), cb = [UInt16](repeating: 0, count: 8)
        var out: [(word: String, code: String, exact: Bool, user: Bool)] = []
        for i in 0..<n {
            let wn = Int(nq_t9w_cand(Int32(i), &b, 80)); let w = Self.str(b, wn)   // build-50：同上，先填 b 再读
            let cn = Int(nq_t9w_cand_code(Int32(i), &cb, 8)); let c = Self.str(cb, cn)
            let f = nq_t9w_cand_flags(Int32(i))
            out.append((word: w, code: c, exact: f & 1 != 0, user: f & 2 != 0))
        }
        var codes: [String] = []
        var cc = [CChar](repeating: 0, count: 8)
        for i in 0..<Int(nq_t9w_code_count()) {
            let l = Int(nq_t9w_code(Int32(i), &cc, 8))
            codes.append(String(decoding: cc[0..<l].map { UInt8(bitPattern: $0) }, as: UTF8.self))
        }
        return (out, codes)
    }

    /// 九宫格拼音：(词, 用掉几位, 是否完全一样长, 拼音字母)。词是简体
    func t9Pinyin(digits: String, pinned: String) -> [(word: String, used: Int, exact: Bool, py: String)] {
        if NqApp.pinyinOnly { return t9PinyinNq(digits: digits, pinned: pinned) }
        let d = Self.cstr(digits), p = Self.cstr(pinned)
        let n = Int(nq_t9p_search(d, Int32(digits.utf8.count), p, Int32(pinned.utf8.count)))
        var b = [UInt16](repeating: 0, count: 80)
        var pb = [CChar](repeating: 0, count: 64)
        var out: [(word: String, used: Int, exact: Bool, py: String)] = []
        for i in 0..<n {
            let wn = Int(nq_t9p_cand(Int32(i), &b, 80)); let w = Self.str(b, wn)   // build-50：同上
            let l = Int(nq_t9p_cand_py(Int32(i), &pb, 64))
            out.append((word: w, used: Int(nq_t9p_consumed(Int32(i))), exact: nq_t9p_exact(Int32(i)) != 0,
                        py: String(decoding: pb[0..<l].map { UInt8(bitPattern: $0) }, as: UTF8.self)))
        }
        return out
    }

    /// 从 digits 开头能拼成的音节（先长后短），给左边的选拼音条用
    func t9Syllables(_ digits: String) -> [String] {
        guard !digits.isEmpty else { return [] }
        let d = Self.cstr(digits)
        if NqApp.pinyinOnly {
            let n = Int(nqpy_t9_syllables(d, Int32(digits.utf8.count)))
            var b = [CChar](repeating: 0, count: 8)
            return (0..<n).map { i in
                let l = Int(nqpy_t9_syllable(Int32(i), &b, 8))
                return String(decoding: b[0..<max(0, l)].map { UInt8(bitPattern: $0) }, as: UTF8.self)
            }
        }
        let n = Int(nq_t9p_syllables(d, Int32(digits.utf8.count)))
        var b = [CChar](repeating: 0, count: 8)
        return (0..<n).map { i in
            let l = Int(nq_t9p_syllable(Int32(i), &b, 8))
            return String(decoding: b[0..<l].map { UInt8(bitPattern: $0) }, as: UTF8.self)
        }
    }

    /// 后台先算好九宫格排序用的权重表（只做一次）
    func t9Prepare() {
        if NqApp.pinyinOnly && pinyinTable { return }   // 念青拼音：九宫格索引在第一次查询时建（Core/nqpy.c，主线程）；一号 / 二号词库照五笔算权重表
        Self.prepQueue.async { nq_t9_prepare() }      // build-35：串行队列（换码表前 sync 等它）
    }
}
