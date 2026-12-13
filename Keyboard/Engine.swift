import Foundation

/// 包一層 C 引擎（Core/nqcore.c），給鍵盤界面用。
/// 輸入規則和 Windows 版是同一份 C 代碼。
final class Engine {
    static let shared = Engine()
    private(set) var openError: Int32 = -1
    private var buf = [UInt16](repeating: 0, count: 512)

    var ready: Bool { nq_ready() != 0 }

    /// 打開碼表。碼表 Nqwb86.MB 放在鍵盤擴展的資源裏；自造詞、詞序存在鍵盤自己的資料夾。
    /// build-35：按設定「碼表：86 / 98」打開 Nqwb86.MB 或 Nqwb98.MB；自造詞 / 詞序按版本放在
    /// Application Support/Nqwb86 或 Nqwb98 資料夾（86 仍是原來的資料夾，老用户的自造詞照常）。
    /// build-44：碼表四選一（NqTable；build-49 加臨時拼音）。86 / 98 五筆 = 只用內置碼表（不再疊導入詞庫）；一號 / 二號詞庫 = 打開頭裏 host 指的
    /// 內置碼表墊底、導入詞庫整套替換（同 build-29），自造詞 / 詞序 / 導入副本在 NqwbSlot1 / NqwbSlot2 資料夾。
    /// build-49：臨時拼音（NqTable.pinyin）= 打開底層五筆 tableEdition（和選 86 / 98 完全一樣），只多記 pinyinTable = true
    func open() {
        if ready { return }
        let fm = FileManager.default
        let base = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fm.temporaryDirectory
        baseDir = base
        migrateOnce(base)
        let avail = syncImports()
        let sel = NqPrefs.selectedTable(available: avail)
        pinyinTable = NqTable.isPinyin(sel)
        phonetic = NqTable.isPhonetic(sel) ? sel : 0
        let tbl = NqPrefs.engineTable(available: avail)
        var ed = NqPrefs.tableEdition
        var local: URL? = nil
        if NqTable.isSlot(tbl), let u = localImportURL(tbl) {
            local = u
            ed = ImportDict.header(of: u)?.host ?? 86
        }
        table = local == nil ? ed : tbl
        edition = ed
        // 2026-12-04：萬能鍵 z 關閉 → 倉頡五代 / 三代打開 z 是碼元的那份（NqCj5Z / NqCj3Z）；找不到就退回原來的
        let wz = Self.wantsZKey(table: table, edition: ed)
        let zPath = wz ? Bundle.main.path(forResource: NqEdition.resourceName(ed, zKey: true), ofType: "MB") : nil
        zKey = zPath != nil
        guard let mb = zPath ?? Bundle.main.path(forResource: NqEdition.tableName(ed), ofType: "MB") else { openError = 200; return }
        let userDir = base.appendingPathComponent(NqTable.dirName(table), isDirectory: true)
        try? fm.createDirectory(at: userDir, withIntermediateDirectories: true)
        self.userDir = userDir
        importDate = local.flatMap { Self.modDate($0) }
        nq_set_import(local?.path ?? "")
        openError = nq_open(mb, userDir.path)
        Settings.shared.applyToEngine()
    }

    /// 2026-12-04：打開的是 z 為碼元的碼表（萬能鍵關閉；z 不是萬能鍵，zx 是符號碼）
    private(set) var zKey = false
    /// 設定要不要用 z 為碼元的碼表：萬能鍵關閉、內置倉頡五代 / 三代（導入詞庫、速成不用）
    private static func wantsZKey(table: Int, edition: Int) -> Bool {
        !NqPrefs.zWild && !NqTable.isSlot(table) && edition != NqEdition.quick
    }

    /// build-35：當前打開的碼表墊底的是哪套五筆（86 / 98；一號 / 二號詞庫 = 頭裏的 host）——拼音詞庫、關於頁名字用它
    private(set) var edition = 86
    /// build-44：當前打開的碼表（86 / 98 / 1 / 2）
    private(set) var table = 86
    /// build-49：設定裏選的是「臨時拼音」（引擎打開的仍是 table = 86 / 98 五筆；鍵盤中文 26 鍵直接進拼音狀態）
    private(set) var pinyinTable = false
    /// build-49：設定裏的碼表（86 / 98 / 3 / 1 / 2）——和 NqPrefs.selectedTable 比較用
    var selected: Int { pinyinTable ? NqTable.pinyin : phonetic != 0 ? phonetic : table }
    /// 念青倉頡：設定裏選的是注音（4）/ 粵拼（5），0 = 不是（引擎仍打開 table 的倉頡碼表墊底）
    private(set) var phonetic = 0
    /// 注音 / 粵拼的查詞器（nil = 不是注音 / 粵拼）
    var phon: Phonetic? { phonetic == NqTable.zhuyin ? Phonetic.zhuyin : phonetic == NqTable.jyut ? Phonetic.jyut : nil }
    /// build-44：鍵盤這裏能用的導入詞庫（鍵盤資料夾裏有副本的一號 / 二號）
    private(set) var availableSlots = Set<Int>()
    /// build-35：九宮格權重表在這個串行隊列上後台算；換碼表前先等它做完（nq_close 會釋放權重表和碼表）
    static let prepQueue = DispatchQueue(label: "nq.t9prepare", qos: .utility)

    /// build-35：設定裏的碼表和打開的不一樣就換（關掉再按新設定打開，拼音詞庫一起換）。正在輸入編碼時不換（下次再查）。
    /// 返回 true = 換了（調用方重排按鍵、刷新候選欄、九宮格重新準備）
    /// build-49：只是「臨時拼音」和它底層的五筆之間切換（引擎碼表不變）時不重開碼表，只改 pinyinTable
    @discardableResult func switchEditionIfNeeded() -> Bool {
        let want = NqPrefs.selectedTable(available: availableSlots)
        let zChanged = ready && Self.wantsZKey(table: table, edition: edition) != zKey   // 2026-12-04：萬能鍵 z 開關變了也要重開碼表
        guard want != selected || zChanged else { return false }
        guard !isComposing else { return false }
        if !zChanged && NqPrefs.engineTable(available: availableSlots) == table && !NqTable.isSlot(table) {
            pinyinTable = NqTable.isPinyin(want)
            phonetic = NqTable.isPhonetic(want) ? want : 0
            return true
        }
        reopen()
        return true
    }

    /// 關掉再打開（碼表 / 導入詞庫變了）；拼音詞庫按新的 host 換
    private func reopen() {
        Self.prepQueue.sync {}            // 等後台 nq_t9_prepare 做完
        _ = nq_escape()                   // 聯想候選指向舊碼表，先清掉
        nq_close()
        nq_py_close()
        open()
        openPinyin()
    }

    /// build-28：打開碼表時用的導入詞庫的修改時間（nil = 沒用導入詞庫）
    private var importDate: Date?
    private var userDir: URL?
    private var baseDir: URL?
    private var migrated = false

    private static func modDate(_ u: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date
    }

    /// build-44：老用户（build-28～43）的 86 / 98 導入詞庫遷移成一號 / 二號詞庫（本進程只做一次；文件已遷移就什麼都不做）
    private func migrateOnce(_ base: URL) {
        guard !migrated else { return }
        migrated = true
        var legacy = ImportDict.migrateLocal(base: base)
        if SharedPrefs.groupAllowed { legacy.formUnion(ImportDict.migrateShared()) }
        NqPrefs.migrateSlotSelection(legacy: legacy)
    }

    /// 念青倉頡：鍵盤資料夾裏的導入詞庫副本（倉頡猜詞跳過這些詞，見 CjGuess）
    func importURLs() -> [URL] { availableSlots.sorted().compactMap { localImportURL($0) } }

    /// 2026-12-05 鄰鍵矯正：當前用的導入詞庫副本（沒用一號 / 二號詞庫 = nil）
    func currentImportURL() -> URL? { NqTable.isSlot(table) ? localImportURL(table) : nil }

    private func localImportURL(_ slot: Int) -> URL? {
        guard let base = baseDir else { return nil }
        let u = base.appendingPathComponent(NqTable.dirName(slot), isDirectory: true).appendingPathComponent(ImportDict.fileName(slot))
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    /// build-29（用户 2026-10-24）：導入詞庫在鍵盤自己的資料夾裏留一份副本。
    /// 開着完全訪問時按主程式共享容器裏的文件同步（新導入 → 複製；主程式刪了 → 刪副本）；
    /// 關掉完全訪問後鍵盤讀不到共享容器，就繼續用這份副本——更換或更新詞庫需要再打開完全訪問。
    /// build-44：一號、二號兩個都同步。返回鍵盤這裏能用的（有副本的）詞庫。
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
                try? fm.removeItem(at: local)            // 主程式裏刪除了導入的詞庫
            }
        }
        var avail = Set<Int>()
        for slot in ImportDict.slots where localImportURL(slot) != nil { avail.insert(slot) }
        availableSlots = avail
        return avail
    }
    /// build-28：導入的詞條數（鍵盤設定裏顯示）
    var importCount: Int { Int(nq_import_count()) }
    /// build-44：當前碼長（86 / 98 = 4；導入詞庫 = 自己的碼長）、導入詞庫的造詞方式（nqcore.h nq_import_mode）
    var maxCodes: Int { Int(nq_max_codes()) }
    var importMode: Int { Int(nq_import_mode()) }
    /// build-44：c 是不是碼元（不含萬能鍵）。導入的拼音詞庫裏 z 是碼元，這時 zz 不當臨時拼音
    func isKey(_ c: Character) -> Bool {
        guard let u = c.unicodeScalars.first, c.unicodeScalars.count == 1, u.value < 0x80 else { return false }
        return nq_is_key(u.value) != 0
    }

    /// build-28：鍵盤每次出現時調用。主程式裏重新導入 / 刪除了詞庫，或完全訪問開關變了，就重新打開碼表。
    /// 正在輸入編碼時不動（下次再查）。返回 true = 重新打開了
    /// build-44：同步兩個詞庫後，設定選的碼表變了（比如選的詞庫被刪了）或當前詞庫的副本變了，都重新打開。
    @discardableResult func reloadImportIfChanged() -> Bool {
        guard ready, !isComposing else { return false }
        let avail = syncImports()
        let want = NqPrefs.engineTable(available: avail)
        let now = NqTable.isSlot(table) ? localImportURL(table).flatMap { Self.modDate($0) } : nil
        if want == table && now == importDate {
            // build-49：引擎碼表沒變，只是臨時拼音開 / 關（主程式裏改的）：不重開，只改標記
            let py = NqTable.isPinyin(NqPrefs.selectedTable(available: avail))
            if py == pinyinTable { return false }
            pinyinTable = py
            return true
        }
        reopen()
        return true
    }

    // MARK: keys — 返回 true 表示引擎吃掉了這個鍵
    @discardableResult func char(_ c: Character, chinesePunct: Bool) -> Bool {
        guard let u = c.unicodeScalars.first, c.unicodeScalars.count == 1, u.value < 0x80 else { return false }
        return nq_char(u.value, chinesePunct ? 1 : 0) != 0
    }
    @discardableResult func backspace() -> Bool { nq_backspace() != 0 }
    @discardableResult func enter() -> Bool { nq_enter() != 0 }
    @discardableResult func escape() -> Bool { nq_escape() != 0 }
    @discardableResult func commitRaw() -> Bool { nq_commit_raw() != 0 }
    @discardableResult func select(_ i: Int) -> Bool { nq_select(raw(i)) != 0 }
    @discardableResult func moveUp(_ i: Int) -> Bool { defer { visKey = "" }; return nq_move_up(raw(i)) != 0 }
    func toggleRecord() { _ = nq_toggle_record() }
    func passed(_ c: Character) {
        if let u = c.unicodeScalars.first, c.unicodeScalars.count == 1 { nq_passed(u.value) }
    }

    /// 取出要上屏的字（取完就清空）
    func takeResult() -> String {
        let n = Int(nq_result(&buf, Int32(buf.count)))
        return n > 0 ? toOutput(String(utf16CodeUnits: buf, count: n)) : ""     // 念青倉頡：打繁出簡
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
    var candCount: Int { visible()?.count ?? Int(nq_cand_count()) }

    // MARK: 2026-11-28 簡出專用字（用戶：𫽋 = 攞 的簡體，倉頡 qwlg 重碼）
    /// 只在打繁出簡時出現的候選；須與 data/cangjie/簡出專用.txt 的字一致（tools/test/cangjie/run.sh 檢查）。
    /// 繁體輸出時從引擎候選裏隱藏：下面 candCount / word / hint / isUser / canMove / isGuess / isDemoted / select / moveUp /
    /// deleteUserCand 的下標都按顯示的算（visible() 把顯示下標換成引擎下標）。做法參照五笔版 𫰡 / 嬅。
    static let simpOnly: Set<String> = ["𫽋"]
    private var visKey = ""
    private var visMap: [Int]? = nil
    /// 顯示下標 → 引擎下標；nil = 不用換（簡體輸出，或當前候選裏沒有要隱藏的字）。按 碼 / 候選數 / 聯想 / 碼表 緩存
    private func visible() -> [Int]? {
        // 2026-12-03：簡繁轉換三檔。不轉換：全出（簡化字、簡出專用字照出）；轉簡 / 轉繁：轉換後相同的候選只留第一個（如 曖 暧 → 暧），
        // 轉繁時簡出專用字（𫽋）不出
        let cv = Settings.shared.conv
        guard cv != 0 else { return nil }
        let n = Int(nq_cand_count())
        let key = code + "\u{1}\(n)\u{1}\(isAssoc)\u{1}\(table)\u{1}\(cv)"
        if key == visKey { return visMap }
        var m: [Int] = [], hid = false
        var seen = Set<String>()
        for i in 0..<n {
            let l = Int(nq_cand_word(Int32(i), &buf, Int32(buf.count)))
            let w = String(utf16CodeUnits: buf, count: l)
            if cv == 2, l <= 2, Self.simpOnly.contains(w) { hid = true; continue }
            if !seen.insert(toOutput(w)).inserted { hid = true; continue }
            m.append(i)
        }
        visKey = key
        visMap = hid ? m : nil
        return visMap
    }
    /// 顯示下標 → 引擎下標（超出範圍的給一個引擎也沒有的下標）
    private func raw(_ i: Int) -> Int32 {
        guard let m = visible() else { return Int32(i) }
        return Int32(i >= 0 && i < m.count ? m[i] : Int(nq_cand_count()) + max(i, 0))
    }

    func word(_ i: Int) -> String {
        let r = raw(i)
        let n = Int(nq_cand_word(r, &buf, Int32(buf.count)))
        return toOutput(String(utf16CodeUnits: buf, count: n))                  // 念青倉頡：打繁出簡
    }
    func hint(_ i: Int) -> String {
        let r = raw(i)
        let n = Int(nq_cand_hint(r, &buf, Int32(buf.count)))
        return String(utf16CodeUnits: buf, count: n)
    }
    func isUser(_ i: Int) -> Bool { nq_cand_is_user(raw(i)) != 0 }
    /// 2026-11-28：簡出專用字不許前移（免得排到首位後，繁體輸出時空格經 Core 直接上屏它）
    func canMove(_ i: Int) -> Bool { nq_cand_can_move(raw(i)) != 0 && !Self.simpOnly.contains(word(i)) }
    /// build-18 重碼補詞 / 無重碼猜詞：第 i 個候選是補的猜詞
    func isGuess(_ i: Int) -> Bool { nq_cand_is_guess(raw(i)) != 0 }
    /// 第一個猜詞的序號，0 = 沒有（build-52：界面不再在它前面空一格，只留着給診斷 / 測試）
    var gapAt: Int { Int(nq_gap_at()) }
    /// 2026-12-07 鄰鍵矯正：補的猜詞（gapAt 起）裏前幾個是猜詞庫詞，其後是拼字
    var guessDictCount: Int { Int(nq_guess_dict_count()) }
    /// build-34 聯想靠後詞表：第 i 個候選的整個詞（聯想時含前面的字，按碼表裏的簡體）在表裏
    func isDemoted(_ i: Int) -> Bool { nq_cand_demoted(raw(i)) != 0 }
    /// build-34 聯想靠後詞表：這個整詞在表裏（簡體，2 字以上）
    static func isDemotedWord(_ w: String) -> Bool {
        let u = Array(w.utf16)
        guard u.count >= 2, u.count <= 64 else { return false }
        return nq_word_demoted(u, Int32(u.count)) != 0
    }

    // MARK: 造詞
    /// 造詞結束後取新詞：(編碼, 詞)
    func takeNewWord() -> (code: String, word: String, codeUnits: [UInt16], wordUnits: [UInt16])? {
        var c = [UInt16](repeating: 0, count: 40), w = [UInt16](repeating: 0, count: 80)   // build-44：碼長最多 32
        var cl: Int32 = 0, wl: Int32 = 0
        guard nq_take_newword(&c, &cl, &w, &wl) != 0 else { return nil }
        let cu = Array(c[0..<Int(cl)]), wu = Array(w[0..<Int(wl)])
        return (String(utf16CodeUnits: cu, count: cu.count), String(utf16CodeUnits: wu, count: wu.count), cu, wu)
    }
    /// 1 = 加上了，0 = 已經有了，-1 = 出錯
    func addUserWord(code: [UInt16], word: [UInt16]) -> Int {
        Int(nq_user_add(code, Int32(code.count), word, Int32(word.count)))
    }
    /// 按碼表的造詞規則算一個詞的編碼；算不出返回 nil
    func makeCode(for word: String) -> [UInt16]? {
        let w = Array(word.utf16)
        guard w.count >= 2, w.count <= 64 else { return nil }
        var out = [UInt16](repeating: 0, count: 40)          // build-44：碼長最多 32（nq_make_code 寫到碼長 + 1）
        let n = Int(nq_make_code(w, Int32(w.count), &out))
        return n > 0 ? Array(out[0..<n]) : nil
    }
    @discardableResult func deleteUserCand(_ i: Int) -> Bool { defer { visKey = "" }; return nq_user_del_cand(raw(i)) != 0 }
}

// MARK: - build-6：臨時拼音、聯想詞庫、反查編碼
extension Engine {
    /// 打開拼音詞庫 Pinyin.nqpy（mmap，不佔多少內存；build-7 起由 pinyin-data（MIT）+ 碼表生成）
    func openPinyin() {
        // build-35：98 版用 Pinyin98.nqpy（從 98 碼表同樣生成）
        guard let p = Bundle.main.path(forResource: NqEdition.pinyinName(edition), ofType: "nqpy") else { return }
        _ = nq_py_open(p)
    }

    private static func str(_ b: [UInt16], _ n: Int) -> String { n > 0 ? String(utf16CodeUnits: b, count: n) : "" }

    /// 拼音候選：(詞, 用掉的字母數, 拼音是否和輸入完全一樣)。詞是簡體（顯示前再按繁體設定轉換）
    func pinyinCands(_ letters: String) -> [(word: String, used: Int, exact: Bool)] {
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

    /// 詞庫（碼表裏的 2～4 字詞）裏以 head 開頭、更長的詞（整詞，按常用程度）
    func pinyinAssoc(_ head: String) -> [String] {
        let h = Array(head.utf16)
        guard !h.isEmpty else { return [] }
        let n = Int(nq_py_assoc(h, Int32(h.count)))
        var b = [UInt16](repeating: 0, count: 80)
        var out: [String] = []
        for i in 0..<n {
            let l = Int(nq_py_assoc_word(Int32(i), &b, 80))
            out.append(Self.str(b, l))
        }
        return out
    }

    /// 五筆編碼：單字取最短的碼，詞取碼表裏的碼，沒有就按造詞規則算
    func wubiCode(_ word: String) -> String {
        let w = Array(word.utf16)
        guard !w.isEmpty, w.count <= 64 else { return "" }
        var b = [UInt16](repeating: 0, count: 40)            // build-44：碼長最多 32
        let l = Int(nq_word_code(w, Int32(w.count), &b, 40))
        return Self.str(b, l)
    }

    /// 繁體輸出開着時轉繁體
    /// 念青倉頡：碼表本身是繁體；打繁出簡（Settings.trad == false）時按 OpenCC 繁→簡轉（NqT2S，Swift 層，Core 的 s2t 不用）
    func toOutput(_ s: String) -> String {
        guard !s.isEmpty else { return s }
        switch Settings.shared.conv {
        case 1: return NqT2S.shared.convert(s)
        case 2: return NqT2S.s2t.convert(s)
        default: return s
        }
    }

    /// 造詞中：把鍵盤自己上屏的字也記進新詞
    func record(_ s: String) {
        let u = Array(s.utf16)
        if !u.isEmpty { nq_record_text(u, Int32(u.count)) }
    }
}

// MARK: - build-15：空碼猜詞、九宮格（五筆 / 拼音）
extension Engine {
    /// 四碼空碼時猜的二字詞（前兩碼一個字 + 後兩碼一個字），沒有 = 空
    func guesses() -> [String] {
        let n = Int(nq_guess_count())
        var b = [UInt16](repeating: 0, count: 8)
        // build-50：先取長度、再讀 b。寫成 str(b, nq_guess_word(…, &b, …)) 時 b 在調用前就被複制，讀到的是上一個詞（首個是空），長詞只顯示前幾個字
        return (0..<n).map { i in let k = Int(nq_guess_word(Int32(i), &b, 8)); return Self.str(b, k) }
    }

    /// 1.0.1 鄰鍵糾錯：四碼空碼時的那四碼（和空碼猜詞同一判斷，不看「空碼猜詞」開關）；不是四碼空碼 = nil
    func locked4() -> String? {
        var b = [UInt16](repeating: 0, count: 4)
        let n = Int(nq_locked4(&b))
        return n == 4 ? Self.str(b, 4) : nil
    }

    /// 1.0.1 鄰鍵糾錯：內置碼表裏編碼正好是 code 的詞（碼表順序，不含自造詞；一號 / 二號詞庫時為空）。只讀，不改正在打的編碼
    func exactWords(_ code: String) -> [String] {
        let c = Array(code.utf16)
        guard !c.isEmpty, c.count <= 8 else { return [] }
        let n = Int(nq_exact_count(c, Int32(c.count)))
        var b = [UInt16](repeating: 0, count: 64)
        // 同 build-50：先取長度、再讀 b
        return (0..<n).map { i in let k = Int(nq_exact_word(Int32(i), &b, 64)); return Self.str(b, k) }
    }

    private static func cstr(_ s: String) -> [CChar] { Array(s.utf8).map { CChar(bitPattern: $0) } + [0] }

    /// 五筆九宮格：digits（'2'～'9'，最多 4 位），前 pinned.count 位用定好的字母
    /// 返回 (候選, 可能的字母編碼)。候選：詞、完整編碼、編碼是否和按鍵一樣長、是否自造詞
    func t9Wubi(digits: String, pinned: String) -> (cands: [(word: String, code: String, exact: Bool, user: Bool)], codes: [String]) {
        let d = Self.cstr(digits), p = Self.cstr(pinned)
        let n = Int(nq_t9w_search(d, Int32(digits.utf8.count), p, Int32(pinned.utf8.count)))
        var b = [UInt16](repeating: 0, count: 80), cb = [UInt16](repeating: 0, count: 8)
        var out: [(word: String, code: String, exact: Bool, user: Bool)] = []
        for i in 0..<n {
            let wn = Int(nq_t9w_cand(Int32(i), &b, 80)); let w = Self.str(b, wn)   // build-50：同上，先填 b 再讀
            let cn = Int(nq_t9w_cand_code(Int32(i), &cb, 8)); let c = Self.str(cb, cn)
            let f = nq_t9w_cand_flags(Int32(i))
            if Settings.shared.conv == 2 && Self.simpOnly.contains(w) { continue }   // 2026-11-28：簡出專用字轉繁時不出（2026-12-03 改三檔）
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

    /// 九宮格拼音：(詞, 用掉幾位, 是否完全一樣長, 拼音字母)。詞是簡體
    func t9Pinyin(digits: String, pinned: String) -> [(word: String, used: Int, exact: Bool, py: String)] {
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

    /// 從 digits 開頭能拼成的音節（先長後短），給左邊的選拼音條用
    func t9Syllables(_ digits: String) -> [String] {
        guard !digits.isEmpty else { return [] }
        let d = Self.cstr(digits)
        let n = Int(nq_t9p_syllables(d, Int32(digits.utf8.count)))
        var b = [CChar](repeating: 0, count: 8)
        return (0..<n).map { i in
            let l = Int(nq_t9p_syllable(Int32(i), &b, 8))
            return String(decoding: b[0..<l].map { UInt8(bitPattern: $0) }, as: UTF8.self)
        }
    }

    /// 後台先算好九宮格排序用的權重表（只做一次）
    func t9Prepare() {
        Self.prepQueue.async { nq_t9_prepare() }      // build-35：串行隊列（換碼表前 sync 等它）
    }
}
