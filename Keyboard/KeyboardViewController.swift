import UIKit

/// 鍵盤的根視圖。實現 UIInputViewAudioFeedback 才能放系統按鍵聲。
/// build-12：不再報 intrinsicContentSize（高度只由一個約束決定，見 KeyboardViewController 的“高度”一節）。
final class NqInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
    /// build-79 啟動記錄：根視圖掛上 / 離開窗口、換父視圖時告訴控制器（只記錄，不改任何東西）
    var onMove: ((String) -> Void)?
    override func didMoveToWindow() {
        super.didMoveToWindow()
        onMove?(window == nil ? "根視圖離開窗口 didMoveToWindow(nil)" : "根視圖進窗口 didMoveToWindow")
    }
    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        onMove?(superview == nil ? "根視圖離開父視圖" : "根視圖進父視圖 \(String(describing: type(of: superview!)))")
    }
}

/// build-22：安全讀取輸入框標識。
/// UITextDocumentProxy.documentIdentifier 在 Swift 裏聲明為非可選 UUID，但宿主收起鍵盤、輸入框已銷燬時
/// ObjC 實際返回 nil，Swift 的 UUID 橋接（_unconditionallyBridgeFromObjectiveC）遇到 nil 直接 SIGTRAP。
/// build-23：不再用 KVC（value(forKey:)）。改成 ObjC 運行時直接發消息：responds(to:) 確認有這個方法，
/// perform(_:) 拿到的是 Unmanaged<AnyObject>?——方法返回 nil 就是 Swift 的 nil，不經過非可選 UUID 的橋接，不會崩；
/// 返回的是 NSUUID 就轉成 UUID。全工程只許用它（tools/test/lint_hittest.py 守衛）。
extension UITextDocumentProxy {
    var safeDocumentID: UUID? {
        let sel = NSSelectorFromString("documentIdentifier")
        guard let o = (self as AnyObject) as? NSObject, o.responds(to: sel),
              let r = o.perform(sel)?.takeUnretainedValue() else { return nil }
        return (r as? NSUUID).map { $0 as UUID }
    }
    #if NQ_DIAG
    /// 診斷版：build-22 的 KVC 讀法，只用來和 safeDocumentID 對照（記錄裏“KVC 有 / nil”）
    var kvcDocumentID: UUID? {
        guard let o = (self as AnyObject) as? NSObject,
              o.responds(to: NSSelectorFromString("documentIdentifier")) else { return nil }
        return (o.value(forKey: "documentIdentifier") as? NSUUID).map { $0 as UUID }
    }
    #endif
}

/// 念青五筆鍵盤
final class KeyboardViewController: UIInputViewController {
    #if NQ_DIAG
    /// build-20 診斷版：放在第一個，屬性初始化一開始就記時間（控制器段的起點）
    /// build-21：按控制器實例記錄（每個實例一行，deinit 時沒出現過 = 建好但未出現就被釋放）
    private let diagInst = LaunchDiag.Instance()
    private var diagTraits: LaunchDiag.Traits {
        return LaunchDiag.Traits(keyboardType: pxKeyboardType()?.rawValue, returnKeyType: pxReturnKeyType()?.rawValue, secure: pxSecure())
    }
    #endif
    // build-20 冷啟動：控制器創建（viewDidLoad 之前）時不讀文件、不碰設定、不建視圖。
    // 下面這些都改成 lazy，第一次用到（viewDidLoad 裏）才建；Learn（讀 learn.json）在 viewDidLoad 末尾放到後台先載入。
    private let engine = Engine.shared
    private lazy var learn = Learn.shared
    /// 2026-12-06 啟動記錄（StartupLog，正式版也有）：本進程第幾個控制器
    private let logSeq: Int = {
        let n = StartupLog.nextSeq()
        if n == 1 {
            // build-79：進程裏最早能記的點 = 鍵盤二進制映像載入（Core/nqcore.c 的 constructor，dyld 載入時；擴展本身沒有 App Group 讀取早於這裏）
            let img = nq_image_load_time()
            if img > 0 { StartupLog.mark(String(format: "映像載入（靜態初始化）於進程啟動後 +%.0fms", (img - StartupLog.processStart) * 1000)) }
        }
        StartupLog.mark("控制器 init 實例#\(n)")
        StartupLog.startHeartbeat("實例#\(n)")          // build-79：從 init 起 15 秒，每 0.5 秒一條心跳
        return n
    }()
    /// build-79：控制器 init 的時刻（前 15 秒詳細記生命週期）
    private let initAt = CACurrentMediaTime()
    /// build-79 極簡鍵盤（診斷）：loadView 時按主程式開關定；開時只有純色根視圖 + 高度約束 + 「切換鍵盤」，其餘一概不做
    private var minimal = false
    /// build-79：textDocumentProxy 的屬性讀取是否已放開。init / loadView / viewDidLoad / viewWillAppear / 首次排版一律不讀
    /// （跨進程，可能卡住）；viewDidAppear、textWillChange / textDidChange、按下按鍵、將出現後 2.5 秒兜底 才放開；已消失後關回。
    private var proxyOpen = false
    private var pxReads = 0
    /// 放開之前用上一次讀到的值（整個進程一份）
    private static var pxLastKeyboardType: UIKeyboardType?
    private static var pxLastReturnKeyType: UIReturnKeyType?
    private static var pxLastAppearance: UIKeyboardAppearance?
    private static var pxLastGlobe = true
    private var lifeLogged = 0
    /// 2026-12-06 搜索框冷啟動卡死：「出現中」= 從 loadView / 將出現 到 已出現後 0.5 秒（以及將消失之後）。
    /// 這段時間宿主正在做鍵盤的呈現轉場（Reddit 搜索：推入搜索頁 + 鍵盤一起升起），系統給根視圖的高度是過渡值；
    /// 我們在這期間一律不摘裝高度約束（reassertHeight）、不排校正，只記錄。轉場結束（已出現 + 0.5 秒）才核對一次，
    /// 真不對再按原規則校正。見 settleAfterAppear / checkHeight / reassertHeight。
    private var presenting = true
    private var settleToken = 0
    private var suppressedThisAppear = 0
    private var logLastH: CGFloat = -1
    private var logLastW: CGFloat = -1
    // build-47：候選欄 / 按鍵區 / 九宮格 鍵盤消失後釋放（releaseUI），同一控制器再出現時按當前狀態重建（rebuildUIIfReleased）。
    // 平時由 buildUI 建；下面的訪問器只是保險（萬一界面已放掉時有代碼讀到，就臨時建一個不掛上去的，不會崩）。
    // 界面已放掉時會被調到的入口（textDidChange、外觀變化、排版等）都先看 uiReleased，不去碰它們。
    private var _bar: CandidateBar?
    private var _keys: KeyboardView?
    /// build-15：中文九宮格（設定裏選“九宮格”時代替 26 鍵的字母頁）
    private var _t9View: T9View?
    private var bar: CandidateBar {
        if let b = _bar { return b }
        let b = CandidateBar(); _bar = b; return b
    }
    private var keys: KeyboardView {
        if let k = _keys { return k }
        let k = KeyboardView(); _keys = k; return k
    }
    private var t9View: T9View {
        if let t = _t9View { return t }
        let t = T9View(); _t9View = t; return t
    }
    /// build-47：本控制器的界面已釋放（鍵盤不在螢幕上）
    private var uiReleased = false
    /// build-47：在“將出現 → 已消失”之間（這期間絕不釋放界面）
    private var showing = false
    /// 2026-12-07（同五笔 2026-12-06 搜索框卡死）：最近一次出現 / 消失回調（過時的“已消失”不放界面，見 UIRelease.disappearIsStale）
    private var appearPhase = UIRelease.Phase.none
    /// 每次“已消失”加一；延遲釋放時用來確認期間沒有新的出現 / 消失
    private var disappearToken = 0
    /// textDidChange 防重入（宿主在我們處理時又同步改文字）
    private var inTextDidChange = false
    /// build-47：最近一次“將出現”的序號（整個進程遞增），別的控制器出現時用來判斷誰是舊的
    private var appearSeq = 0
    private static var appearCounter = 0
    /// build-47：釋放時開着的面板（同一輸入框保留時重開）
    private var releasedPanel = UIRelease.Panel.none
    /// build-47：本進程裏的控制器（弱引用，不延長壽命）
    private static let controllers = NSHashTable<KeyboardViewController>.weakObjects()
    /// build-47：宿主回前台的通知觀察者裝上了沒有（釋放界面時摘下，重建時裝回）
    private var observing = false
    private var grid: CandGridView?
    private var settingsPanel: SettingsPanel?
    private var symPanel: GridPanel?
    private var emojiPanel: GridPanel?
    private var phrasePanel: PhrasePanel?
    private var editStrip: EditStrip?
    private var colorPanel: ColorPanel?
    private var heightConstraint: NSLayoutConstraint?
    /// build-80：恢復 build-25 的 sizer（第二條腿），並把 nq.keyboardHeight 改回 required。
    /// build-79 去掉 sizer + 改 999 後，根視圖上再沒有 required 的“要的高度”，系統的 UIView-Encapsulated-Layout-Height
    /// 每次都壓過我們，量出來的就是上一次的封裝高，越疊越高（和 build-7～11 用 999 時的老問題一樣；極簡鍵盤不動常數也漲，證明不是面板改 constant）。
    /// 看不見的佈局參考：高 = 要的高度（required）、貼根視圖底 / 左右（required）、頂貼根視圖（999）。
    private let sizer = UILayoutGuide()
    private var sizerHeight: NSLayoutConstraint?
    /// build-80：給根視圖裝兩條腿（nq.keyboardHeight required + sizer），loadView 和極簡鍵盤共用。只裝一次，之後只改常數。
    private func installHeight(on v: UIView, height: CGFloat) {
        let hc = v.heightAnchor.constraint(equalToConstant: height)
        hc.priority = .required
        hc.identifier = "nq.keyboardHeight"
        v.addLayoutGuide(sizer)
        sizer.identifier = "nq.sizer"
        let sh = sizer.heightAnchor.constraint(equalToConstant: height)
        sh.priority = .required
        sh.identifier = "nq.sizerHeight"
        let st = sizer.topAnchor.constraint(equalTo: v.topAnchor)
        st.priority = UILayoutPriority(UILayoutPriority.required.rawValue - 1)
        st.identifier = "nq.sizerTop"
        NSLayoutConstraint.activate([
            hc,
            sizer.leadingAnchor.constraint(equalTo: v.leadingAnchor),
            sizer.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            sizer.bottomAnchor.constraint(equalTo: v.bottomAnchor),
            sh, st,
        ])
        heightConstraint = hc
        sizerHeight = sh
    }
    /// build-80：兩條腿的常數一起改（變了才改），返回是否改了
    @discardableResult
    private func setHeightConstant(_ t: CGFloat) -> Bool {
        var changed = false
        if let c = heightConstraint, abs(c.constant - t) > 0.5 { c.constant = t; changed = true }
        if let c = sizerHeight, abs(c.constant - t) > 0.5 { c.constant = t; changed = true }
        return changed
    }
    /// build-12：所有內容都放在這個容器裏（按 frame 擺），高度 = 要的高度。
    /// 子視圖的大小隻由 layoutMetrics() 算出的常數決定，和根視圖現在多高無關，量高度時不會把系統給的高度“回灌”回去。
    /// build-24：容器不再用 Auto Layout（build-12～23 是 高=要 + 貼底 + 頂邊 999）。frame 在 loadView 就按最終大小定好，
    /// 之後只在 viewWillLayoutSubviews 用 FirstFrame.contentFrame 算（根視圖比要的矮時貼頂、比要的高時貼底），
    /// 根視圖被系統改大小時容器不跟着自動挪（autoresizing 只跟寬度），不會出現“候選欄伸出上沿、下面空一截”的一幀。
    private lazy var content = TouchDiagView()     // build-17：順便記下按鍵區觸摸落到誰（關於頁顯示）
    /// build-24：從 loadView 到 viewDidAppear（每次出現都是）期間排版不做動畫（宿主的出現動畫裏排版也一步到位）
    private var firstFrameGuard = true

    private enum Shift { case off, once, lock }
    /// 用户 2026-11-17：英文狀態自動大寫（同系統鍵盤）。shift 是我們自動開的 .once 時為 true；條件不再滿足就自動關回去
    private var autoCapped = false
    private var chinese = true            // build-20：viewDidLoad 裏才讀 Settings.shared.chinese（UserDefaults）
    private var page = 0 { didSet { if page != 3 { numBarSticky = false } } }                  // 0 字母  1 數字符號  2 更多符號  3 九宮格數字（build-8）  4 標點頁（build-28，左下「符」）
    /// build-28：標點頁顯示中文標點還是英文標點（進標點頁時 = 當前中英狀態，頁內「中英」鍵只切這個，不改鍵盤的中英狀態）
    private var symChinese = true
    private var shift = Shift.off
    private var lastShiftTap = Date.distantPast
    private var theme = Theme.classic

    // MARK: build-6 狀態
    /// 候選欄現在顯示的是什麼
    private enum Source { case engine, pinyin, assoc, freq, english, guess, t9 }
    private var source = Source.freq
    private var cands: [Cand] = []
    /// build-13：英文狀態的候選（單詞補全 / 網址 / 郵箱域名 / 域名後綴）
    private var enSugs: [EnSug] = []
    /// 臨時拼音：nil = 不在拼音狀態；"" = 剛按了 zz
    /// build-49：碼表選「臨時拼音」時，中文 26 鍵沒在打編碼時按字母直接進拼音狀態（pinyin = 那個字母），退格到空就回到 nil
    private var pinyin: String?
    private var pyCands: [(word: String, used: Int)] = []
    /// 連續聯想
    private var assocList: [Cand] = []
    private var assocLearned: Set<Int> = []      // 哪些聯想詞來自“連打記錄”（長按可以刪）
    private var lastUnit: String?                // 上一次上屏的字 / 詞（只算漢字）
    private var recentText = ""                  // 最近上屏的兩個漢字
    private var toolsOpen = false
    /// build-15：空碼猜詞（四碼空碼時）
    private var guessList: [String] = []
    /// 念青倉頡：滿碼 2～5 個重碼時接在重碼後面的猜詞（source = .engine，下標 ≥ engine.candCount）
    private var cjExtra: [String] = []
    /// 念青倉頡：滿碼唯一（引擎已自動上屏）而「無重碼猜詞」開着、有猜詞時，先不上屏：[那個字詞] + 猜詞，等空格 / 點選 / 下一鍵
    private var cjPending: [String]? = nil {
        didSet { if cjPending == nil { cjPendingAdj = 0; cjPendingRed = nil } }
    }
    private var cjPendingCode = ""
    /// 2026-12-05 鄰鍵矯正：cjPending 第 1～cjPendingAdj 個是「鄰」候選；cjPendingRed = 編碼欄紅色的第幾碼
    private var cjPendingAdj = 0
    private var cjPendingRed: Int?
    /// 2026-12-05 鄰鍵矯正：cjExtra 裏 cjExtraAdj 這一段是「鄰」候選（其餘是猜詞）。
    /// 2026-12-07：五碼沒有單字時「鄰」在前（0..<n）；有重碼的四、五碼「鄰」接在猜詞後面
    private var cjExtraAdj: Range<Int> = 0..<0
    /// 2026-12-05 鄰鍵矯正：這次候選裏編碼欄要標紅的第幾碼（用户按錯的那個字根；跟第一個鄰候選）；nil = 不標
    private var adjRed: Int?
    /// 2026-12-05 鄰鍵矯正：導入的一號 / 二號詞庫按碼查字詞（Core 的 nq_exact_* 用導入詞庫時為 0）
    private let cjImportExact = CjExactMap()
    /// 2026-12-03 啟用空格上屏（連打）：已切好、還沒上屏的字詞 / 標點；空格整句上屏
    private var cjRun = "" {
        didSet { if !segWriting { segRaw = ""; segText = ""; segCache.removeAll() } }   // 2026-12-06：整句切分以外改了整句 → 前面的字定下來，不再重切
    }
    /// 2026-12-06（用户）空格上屏的子開關「整句切分」（預設關）：cjRun 末尾 segText 是按 segRaw 這串字母切出來的，
    /// 每打一個字母就把 segRaw + 正在打的碼 + 這一碼整串重切（SpaceSeg，DP），末段交回引擎照常出候選；切不出就走原來的連打（含鄰鍵矯正）
    private var segRaw = ""
    private var segText = ""
    private var segWriting = false
    private var segCache: [String: (word: String, cost: Double)?] = [:]
    private var segOn: Bool { runOn && Settings.shared.isOn(option("spaceSeg")) && engine.maxCodes >= 5 }
    /// 這一鍵引擎出的字先收進 cjRun（emit / afterCommit 不上屏）
    private var runCap = false
    /// 2026-12-03 zz：臨時注音（大千鍵盤），候選附倉頡碼反查；拼音狀態結束就回倉頡
    private var zzZhuyin = false
    private var phon: Phonetic? { zzZhuyin ? Phonetic.zhuyin : engine.phon }
    /// 啟用空格上屏：中文 26 鍵、倉頡類碼表（不含注音 / 粵拼 / 臨時拼音 / 九宮格 / 編輯常用語）
    private var runOn: Bool {
        chinese && page == 0 && !useT9 && pinyin == nil && phraseEdit == nil && engine.phonetic == 0 && !engine.pinyinTable
            && Settings.shared.isOn(option("spaceCommit"))
    }
    /// 1.0.1 鄰鍵糾錯：guessList 前 adjCount 個是「鄰」詞（其餘是「猜」）；adjCodes 是它們換過鄰鍵後的編碼
    private var adjCount = 0
    private var adjCodes: [String] = []
    /// 1.0.1：26 鍵中文五筆最近打進編碼的字母和觸點（AdjTrail）；pendingTap = KeyboardView 剛報的那一下，handle(.char) 裏用掉
    private var adjTrail = AdjTrail()
    /// 1.0.1 表情候選：插了表情時，候選欄第 i 個 = emojiMap[i]：(原候選下標, 表情或 nil)；沒插表情 = nil（下標照舊）
    private var emojiMap: [(orig: Int, emoji: String?)]?
    /// 2026-11-28：當前候選裏表情名稱詞的表情（按候選先後），排到編碼條右側（BarExtras），不再插進候選
    private var barEmojis: [String] = []
    private var pendingTap: AdjTap?
    /// build-15：九宮格。t9Digits = 按下的鍵（倉頡類 '2'～'9'；注音 / 粵拼 '0'～'9' 加聲調記號 ①～⑥），t9Pinned = 倉頡類在左欄定下來的前幾位字母，
    /// t9Cands = 現在的候選（詞、用掉幾個鍵），t9Choices = 左欄（倉頡類 = 編碼；注音 / 粵拼 = 下一個音節）
    /// 2026-11-28 批次 A：注音 / 粵拼九宮格（phon 不是 nil 時）走 Phonetic.t9；t9PhPins = 左欄定下的音節（內部寫法），
    /// t9ChoiceKeys = 左欄各項的內部寫法，t9CandSyl = 各候選用掉幾個音節（部分上屏時去掉定下的音節）。原「拼音 / 五筆」切換（t9Py）已刪
    private var t9Digits = ""
    private var t9Pinned = ""
    private var t9PhPins: [String] = []
    private var t9ChoiceKeys: [String] = []
    private var t9CandSyl: [Int] = []
    private var t9Cands: [(word: String, used: Int)] = []
    private var t9Choices: [String] = []
    private var t9Shown = ""                     // 編碼條上顯示的字母
    private var useT9: Bool { chinese && page == 0 && Settings.shared.t9 }
    /// 九宮格沒打字時左欄的標點
    private static let t9Puncts = ["，", "。", "？", "！", "、", "：", "；", "…", "～", "“", "”", "（", "）", "《", "》", "·", "@", "/"]
    /// 打着編碼 / 拼音 / 九宮格數字
    private var composing: Bool { engine.isComposing || pinyin != nil || !t9Digits.isEmpty || !cjRun.isEmpty }

    /// build-18（第 6 點）：「青」標誌——開始打字後藏起來，按回車發送 / 換行後才回來（也防打字時誤碰 Q 鍵上方）
    private var qingHidden = false
    /// build-18（第 8 點）：上屏過“什麼 / 什麼 / 甚麼”以後，候選欄最右邊固定一個「？」，直到上屏 ？ 或按回車發送
    private var pinQuestion = false
    private var lastEmitTail = ""                // 最近上屏文字的最後一個字（“什”“麼”分兩次上屏也認得）
    /// build-18（第 7 點）：九宮格划動選定的字母（第幾位數字 → 字母）
    private var t9Swipe: [Int: Character] = [:]
    /// build-23：上次看到的輸入框（ID、光標前文字、時間）。編碼在 Engine.shared 裏整個進程一份，所以這個記錄也整個進程一份
    /// （換 App 時 iOS 常新建控制器，舊寫法每個控制器一份 lastDoc，新控制器 lastDoc == nil 就把上一個 App 的編碼留下了）。
    /// 保留 / 清空的規則在 KeepRule.swift（單元測試 tools/test/keeprule）。
    private static var lastField: FieldMark?
    /// build-46：本進程第一次出現時查過存的編碼沒有（只查一次；查之前不存，免得 viewDidLoad 裏的刷新把上一個進程存的刪掉）
    private static var codeRestoreChecked = false
    /// build-46：第一次出現那次 refresh 不存（恢復後存檔按用户要求刪掉，下一鍵再存）
    private var skipCodeSaveOnce = false
    /// build-23：我們自己知道的“光標前文字現在應該是”的幾種（上次看到的、自己上屏 / 刪字前後），textDidChange 時用來
    /// 判斷是不是宿主改了文字（發送後清空等）。nil 元素不存；空數組 = 不知道（不判斷）。
    private var acceptedBefore: [String] = []
    private var ownerID: Int { ObjectIdentifier(self).hashValue }

    /// 正在編輯的常用語（index nil = 新建）
    /// build-79：進 / 出編輯常用語時高度變（多一條編輯條），以前靠 viewWillLayoutSubviews 裏的 updateHeight 跟上，現在在這裏直接改常數
    private var phraseEdit: (index: Int?, text: String)? {
        didSet { if (oldValue == nil) != (phraseEdit == nil), isViewLoaded, !minimal { updateHeight() } }
    }

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    /// build-40（iPad 頂欄，診斷 build-37～39，2026-11-01）：iPadOS 的系統頂欄（撤回/重做/標記文字，或系統候選/圖標）
    /// 位置系統不告訴我們（安全區 0、窗口 = 根視圖、上層同高）。build-37～39 順着系統給的多餘高度“讓位”
    /// （375 → 讓 55 仍疊；430 → 讓 110 空兩行），都不對；只有 485 時我們重新激活高度約束、系統改回 320、鍵頂 50 顯示正確（build-42 起 iPad 候選欄 85：豎 355、鍵頂 85）。
    /// 所以 build-40 去掉讓位：iPad 根視圖只要不是要的高度（豎屏 320 / 橫屏緩存值），一律重新激活高度約束請系統改回，
    /// 打字中系統頂欄換樣子時也一樣（viewDidLayoutSubviews / 外觀變化 / 轉屏）。候選欄永遠在我們視圖頂上，不加頂部空白。
    /// 約束要的根視圖高度 = 鍵盤本身（不再加任何讓位）
    private func targetHeight() -> CGFloat { layoutMetrics().total }
    /// build-40 防死循環（只 iPad）：最近 5 秒最多重新激活 6 次；超過就等窗口滑過去（仍按 fixInterval 退避）
    private var padReassertTimes: [Date] = []
    private static let padReassertWindow: TimeInterval = 5
    private static let padReassertMax = 6
    private func padReassertAllowed() -> Bool {
        let now = Date()
        padReassertTimes.removeAll { now.timeIntervalSince($0) > Self.padReassertWindow }
        return padReassertTimes.count < Self.padReassertMax
    }

    #if NQ_DIAG
    // build-20 診斷版：記控制器 init 結束的時間（系統用哪個 init 都記）
    override init(nibName nibNameOrNil: String?, bundle nibBundleOrNil: Bundle?) {
        super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
        diagInst.initEnded()
    }
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        diagInst.initEnded()
    }
    #endif
    deinit {
        #if NQ_DIAG
        diagInst.deinitCalled()
        #endif
        StartupLog.mark("控制器釋放 實例#\(logSeq)")
        // build-74（用户 2026-11-30 同意）：iOS 重用鍵盤進程時每次新建控制器，舊控制器釋放了，但系統還拿着它的根視圖——
        // 模擬器 heap 實測每重開一次多一套 NqInputView + 候選欄 + 皮膚圖（6 次從 30.6M 漲到 44.3M）。
        // 控制器釋放時把根視圖裏的東西拆掉，只剩一個空殼給系統拿着。根視圖那時已不歸任何控制器顯示，拆了不影響新鍵盤。
        guard let v = viewIfLoaded else { return }
        let strip = { for s in v.subviews { s.removeFromSuperview() }; v.layer.contents = nil }
        if Thread.isMainThread { strip() } else { DispatchQueue.main.async(execute: strip) }
    }

    // MARK: life cycle
    override func loadView() {
        #if NQ_DIAG
        diagInst.loadView()
        #endif
        // build-79：完全訪問 / 極簡開關在這裏就定（讀的耗時記下來）；StartupLog 也在這裏就能寫 App Group，不必等 viewDidLoad
        let t0 = CACurrentMediaTime()
        let full = hasFullAccess
        let t1 = CACurrentMediaTime()
        StartupLog.groupAllowed = full
        minimal = full && StartupLog.minimalEnabled
        let t2 = CACurrentMediaTime()
        StartupLog.mark(String(format: "loadView 實例#%d 完全訪問%@（%.1fms）極簡%@（讀開關 %.1fms）", logSeq, full ? "是" : "否", (t1 - t0) * 1000,
                               minimal ? "是" : "否", (t2 - t1) * 1000))
        SharedPrefs.groupAllowed = full          // 2026-12-07：下面讀鍵盤高度設定前先定（viewDidLoad 裏再設一次，值相同）
        KeyboardGeometry.keyScale = { NqPrefs.keyScale(landscape: $0) }     // 2026-12-07 鍵盤高度（設定裏調）
        // 2026-12-10 獨立數字行：第一幀就按最終高度（多一行）；2026-12-13（用户）：選了注音（大千排）不加
        KeyboardGeometry.numberRow = KeyboardGeometry.wantsNumberRow(setting: NqPrefs.numRow, zhuyinPad: NqPrefs.tableSlot == NqTable.zhuyin)
        // 2026-12-12（用户）：iPhone 竖屏按键区高度 = 原生键盘的（只按屏幕尺寸和系统版本算的常数，不读 view.bounds，见 NativeGeometry.swift）
        KeyboardGeometry.phonePortraitKeys = { rows in
            let sc = UIScreen.main.bounds
            guard NativeGeometry.applies(isPad: UIDevice.current.userInterfaceIdiom == .pad, screenWidth: sc.width, screenHeight: sc.height) else { return nil }
            return NativeGeometry.metrics(screenWidth: sc.width, screenHeight: sc.height,
                                          osMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion).areaHeight(rows: rows)
        }
        if minimal { loadMinimalView(); return }
        // build-24：新控制器第一幀就是最終高度、最終佈局（VOICE 每發送一次宿主就新建一個控制器，見 FirstFrame.swift）。
        // 根視圖一建好就是最終大小，高度約束也在這裏就建好（不等 viewDidLoad），
        // 內容容器按同一個高度擺好；viewDidLoad 末尾按這個大小把候選欄 / 按鍵排好（layoutIfNeeded），不先按 .zero / 預設高度排。
        // build-25：大小 = 螢幕寬 × 算出來的高度（KeyboardGeometry.make），不用任何系統給過的 bounds。
        let scr = UIScreen.main.bounds
        let land = FirstFrame.isLandscape(screenWidth: scr.width, screenHeight: scr.height)
        let geo = KeyboardGeometry.make(pad: isPad, landscape: land, phraseEdit: false, settingsExtra: 0)
        let size = FirstFrame.initialSize(pad: isPad, landscape: land, screenWidth: scr.width, wanted: geo)
        let v = NqInputView(frame: CGRect(x: 0, y: 0, width: size.width, height: size.height), inputViewStyle: .keyboard)
        // build-7：不再用 allowsSelfSizing。自適應高度會讓系統按當前排版反覆量高度，
        // 而按鍵區以前按 view.bounds 拉伸，量出來多一點就再長一點，越用越高。
        // 現在高度由 nq.keyboardHeight（required）+ sizer 決定（內容放在固定高度的容器裏；build-24 起在 loadView 裏就建）。
        v.allowsSelfSizing = false
        // 根視圖的位置和大小由系統用 autoresizing 擺（translatesAutoresizingMaskIntoConstraints 保持 true，
        // 不能改成 false，否則系統給的寬度約束會丟）。
        v.translatesAutoresizingMaskIntoConstraints = true
        // build-80 高度：恢復 build-12～78 的 required + build-25 的 sizer（見 installHeight）。build-79 的 999 + 去 sizer
        //    讓系統 UIView-Encapsulated-Layout-Height 永遠壓過我們，量出來是上一次的封裝高，越疊越高（真機極簡鍵盤 268@999 / 封裝 316 仍在漲）。
        //    首次掛窗口時和系統約束衝突會在控制台打印一次，不影響（build-12～78 一直如此）。只裝一次、只改常數、不摘裝（build-79 的做法保留）。
        installHeight(on: v, height: size.height)     // build-80：required + sizer（見 installHeight）
        v.onMove = { [weak self] what in self?.life(what, force: true); if what.hasPrefix("根視圖進窗口") { self?.watchNoAppear() } }
        HeightDiag.wanted = size.height
        // 內容容器：frame 直接按最終大小，只跟寬度自動伸縮（高度 / 位置由 viewWillLayoutSubviews 用常數算）
        let c = content
        c.translatesAutoresizingMaskIntoConstraints = true
        c.autoresizingMask = [.flexibleWidth]
        c.backgroundColor = .clear
        let cf = FirstFrame.contentFrame(rootHeight: size.height, wanted: size.height)
        c.frame = CGRect(x: 0, y: cf.y, width: size.width, height: cf.height)
        v.addSubview(c)
        view = v
        inputView = v
        #if NQ_DIAG
        diagInst.geom("緩存", "\(Int(size.width))×\(Int(size.height))" + (FirstFrame.lastHit ? "命中" : "未命中"))
        #endif
        StartupLog.mark("loadView 完 根 \(Int(size.width))×\(Int(size.height))")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if minimal { StartupLog.mark("viewDidLoad 實例#\(logSeq)（極簡：不載入碼表 / 詞庫 / 拼音 / 表情 / 皮膚 / 學習數據）"); return }
        #if NQ_DIAG
        diagInst.loadBegan()    // build-19 診斷版：啟動耗時 / 內存；build-21 按實例
        defer { diagInst.loadEnded(diagTraits, fullAccess: hasFullAccess) }
        #endif
        // build-20：第一次用 SharedPrefs 之前定下能不能碰 App Group——只有打開了“完全訪問”才能（見 SharedSettings.swift）。
        // build-28：RequestsOpenAccess=true（完全訪問可選）：不開時鍵盤只用自己的 UserDefaults.standard 和內置碼表；
        // 打開後讀主程式的設定（App Group）和導入的詞庫。
        SharedPrefs.groupAllowed = hasFullAccess
        StartupLog.groupAllowed = hasFullAccess
        StartupLog.mark("viewDidLoad 開始 實例#\(logSeq) 完全訪問\(hasFullAccess ? "是" : "否")")
        #if DEBUG && targetEnvironment(simulator)
        // 1.0.1 截圖（tools/shots/shot.py，模擬器 Debug 專用，正式包不含）：/tmp/nqshot.json 裏的設定先寫進本鍵盤的設定
        if let d = FileManager.default.contents(atPath: "/tmp/nqshot.json"),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            for (k, v) in o { SharedPrefs.shared.set(v, forKey: k) }
            // build-59 截圖：按住一個字母鍵（顯示按下態和放大氣泡）
            if let p = o["shotPress"] as? String, !p.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?._keys?.debugPress(p) }
            }
            // build-60 截圖：中 / 英狀態（存在本鍵盤自己的 UserDefaults），和依次點幾個鍵（看打字 / 聯想時候選欄最右的 ✕ / ⌄）
            UserDefaults.standard.set((o["shotChinese"] as? Bool) ?? true, forKey: "chinese")
            // build-74 診斷（用户 2026-11-30：打開設定、往上拉長高那一下明顯遲滯）：模擬器裏自動打開設定、模擬往上拉，記每步耗時和系統給的高度
            if (o["shotGrow"] as? Bool) == true {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.debugGrowRun() }
            }
            debugShotSymbols(o)      // 2026-12-07（同五筆 shot_symbols.py）
            // 繁體輸入法 App Store 截圖（2026-11-28）：九宮格（設定 t9 = true）時點 T9View 的鍵（"0"～"9" 數字鍵、" " 空格）
            let t9Shot = (o["t9"] as? Bool) ?? false
            let typed = (o["shotType"] as? String) ?? ""
            for (i, ch) in typed.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4 + 0.3 * Double(i)) { [weak self] in
                    if t9Shot { self?._t9View?.debugTap(String(ch)) } else { self?._keys?.debugTap(String(ch)) }
                }
            }
            let after = 4 + 0.3 * Double(typed.count) + 0.5
            // shotToneMenu = n：點完鍵後彈出九宮格聲調長按選單（同長按 0.4 秒的樣子），n ≥ 0 時高亮第 n 個（0 起）
            if let n = o["shotToneMenu"] as? Int {
                DispatchQueue.main.asyncAfter(deadline: .now() + after) { [weak self] in self?._t9View?.debugToneMenu(highlight: n >= 0 ? n : nil) }
            }
            // shotTools = true：打開候選欄工具列（同點左上角「繁」標誌）
            if (o["shotTools"] as? Bool) == true {
                DispatchQueue.main.asyncAfter(deadline: .now() + after) { [weak self] in self?.tool("tools") }
            }
            // 把鍵盤視圖在屏幕上的位置寫到 /tmp/nqshot_kb.json（tools/shots/compose.py 按它裁鍵盤卡片）
            DispatchQueue.main.asyncAfter(deadline: .now() + after + 0.5) { [weak self] in self?.debugWriteFrame() }
        }
        #endif
        chinese = Settings.shared.chinese
        _ = BuildCheck.atLaunch          // 記下進程啟動時磁盤上的 build 號
        PassiveDiag.processStarted()     // build-18：上一個進程是不是在打字時沒了（診斷版：不論是否打字都記距上次事件多久）
        engine.open()
        engine.openPinyin()
        KeyCap.fontScale = isPad ? 1.2 : 1
        // build-12/24 高度：根視圖的 required 高度約束和內容容器都已在 loadView 裏按最終大小建好（見 loadView）。
        // 這裏只按現在的狀態（橫豎屏可能和 loadView 時不同）核對一次常數。
        updateHeight()
        HeightDiag.measure = { [weak self] in self?.measureDiag() }
        Self.controllers.add(self)                    // build-47：弱引用登記（別的控制器出現時檢查它放沒放界面）
        if Settings.shared.t9 { engine.t9Prepare() }
        // build-47：候選欄 / 按鍵區 / 九宮格 / 通知觀察者 / 回調都在 buildUI 裏建（重建時同一套）
        buildUI()
        // build-20：學習數據（learn.json）放到後台先讀。2026-12-07（同五笔）：挪到第一次 refresh 之前；沒讀完時空閒候選欄先顯示默認候選字，讀完再刷新一次（只在仍空閒時）
        Learn.preload { [weak self] in self?.learnDidLoad() }
        refresh()                                     // build-46 及以前 viewDidLoad 末尾 applyTheme() 裏刷新一次候選欄，照舊
        if !engine.ready {
            Toast.show("碼表沒有讀出來（錯誤 \(engine.openError)），請檢查 \(NqEdition.tableName(engine.edition)).MB 是否加進了鍵盤擴展", in: content, theme: theme)
        }
        // build-24：按 loadView 定好的最終大小，現在就把候選欄、按鍵排好（同步、無動畫），不留給第一幀之後
        StartupLog.mark("viewDidLoad 完 實例#\(logSeq)")
        layoutNow()
    }

    #if DEBUG && targetEnvironment(simulator)
    /// 截圖專用（模擬器 Debug，正式包不含）：鍵盤視圖大小、在窗口 / 屏幕上的位置（點），寫 /tmp/nqshot_kb.json
    private func debugWriteFrame() {
        guard let w = view.window else { return }
        let inWin = view.convert(view.bounds, to: nil)
        let inScreen = w.convert(inWin, to: w.screen.coordinateSpace)
        func r(_ x: CGRect) -> [Double] { [Double(x.minX), Double(x.minY), Double(x.width), Double(x.height)] }
        let o: [String: Any] = ["view": r(view.bounds), "window": r(w.frame), "inWindow": r(inWin), "inScreen": r(inScreen),
                                "screen": r(w.screen.bounds), "scale": Double(w.screen.scale)]
        if let d = try? JSONSerialization.data(withJSONObject: o) { try? d.write(to: URL(fileURLWithPath: "/tmp/nqshot_kb.json")) }
    }
    #endif

    /// 2026-12-10：震動反饋
    private let haptics = KeyHaptics()
    private var lastFuzzy = false
    private func configureHaptics() { haptics.configure(level: Settings.shared.haptic, allowed: hasFullAccess) }
    /// 2026-12-10（用户 21:36）無痕模式：設定開着（NqPrefs.incognito，跨啟動保留）時什麼都不學。
    /// 2026-12-11（用户 21:44）：撤掉密碼 / 驗證碼框自動無痕——無痕只由用户在工具欄或設定裏手動開（同念青拼音、念青五筆）
    private var incognitoSetting = false
    private var noTrace: Bool { incognitoSetting }
    /// 讀設定並套用：Learn / 剪貼板暫停，C 引擎的智能調頻臨時關（關掉無痕時按設定恢復），空格鍵換字
    private func applyNoTrace(reloadSetting: Bool = false) {
        if reloadSetting { incognitoSetting = NqPrefs.incognito }
        let on = noTrace
        let changed = Learn.paused != on
        Learn.paused = on
        ClipStore.paused = on
        nq_set_opt(NQ_OPT_AUTOFREQ, (!on && Settings.shared.isOn(option("autoFreq"))) ? 1 : 0)
        if changed && !uiReleased && isViewLoaded { rebuildKeys(); bar.setIncognito(on) }
    }
    /// 將出現：按設定重讀（在 rebuildKeysIfNeeded 前調；空格鍵字樣隨 keysSignature 裏的 noTrace 變）
    private func applyNoTraceOnAppear() {
        incognitoSetting = NqPrefs.incognito
        Learn.paused = noTrace
        ClipStore.paused = noTrace
        if noTrace { nq_set_opt(NQ_OPT_AUTOFREQ, 0) }
        if !uiReleased && isViewLoaded { bar.setIncognito(noTrace) }
    }

    // MARK: build-47 界面的建立 / 釋放 / 重建
    /// 建候選欄、按鍵區、九宮格（每次都是新實例），接上回調（一律 [weak self]），掛進內容容器，裝通知觀察者，
    /// 按現在的狀態排鍵、上色。viewDidLoad 和重建（rebuildUIIfReleased）共用這一個函數，兩條路建出來的界面完全一樣。
    /// 不碰共享狀態（碼表、編碼、學習數據、設定）；不排版（調用方最後 layoutNow）。
    private func buildUI() {
        let b = CandidateBar(), k = KeyboardView(), t = T9View()
        _bar = b; _keys = k; _t9View = t
        uiReleased = false
        applyKeyWidthCap()
        k.downSwipe = isPad      // build-31
        addObservers()

        b.onSelect = { [weak self] i in self?.openProxy("點候選"); self?.selectCand(i) }
        b.onLong = { [weak self] i in self?.candMenu(i) }
        b.onExpand = { [weak self] in self?.showGrid() }
        b.onClose = { [weak self] in self?.closeToIdle() }   // build-60：候選欄最右 ✕
        b.onExtra = { [weak self] s in self?.commitBarExtra(s) }   // 2026-11-28：編碼條右側日期 / 時間 / 表情
        b.onTool = { [weak self] t in self?.tool(t) }
        b.onAtLong = { [weak self] g, r in self?.atLong(g, anchor: r) }     // 2026-12-10 @鍵短語
        b.onZhAtLong = { [weak self] g, r in self?.zhAtLong(g, anchor: r) }   // 2026-12-13 中文候选栏 @
        // build-42：上面一行的 ◀ ▶（按下挪一格、按住連挪）。第一下：正在打編碼就先上屏（同「？」鍵的規則：有候選上第一個，空碼清掉）
        b.onCursor = { [weak self] n, first in
            guard let self else { return }
            if first {
                self.click()
                if self.composing { self.finishComposition() }
            }
            self.moveCursor(n)
        }
        k.onKey = { [weak self] k in self?.handle(k) }
        k.onCharTap = { [weak self] t in self?.pendingTap = t }          // 1.0.1 鄰鍵糾錯
        k.onKeyDown = { [weak self] _ in self?.openProxy("按鍵"); self?.click(); self?.haptics.keyDown() }
        k.onCursor = { [weak self] n in self?.moveCursor(n) }
        k.onReturnLong = { [weak self] in self?.newlineOnly() }
        k.globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)   // UIControl 的 target 是弱引用
        t.onKey = { [weak self] k in self?.handle(k) }
        t.onKeyDown = { [weak self] _ in self?.openProxy("按鍵"); self?.click(); self?.haptics.keyDown() }
        t.onChoice = { [weak self] i in self?.t9Choice(i) }
        t.onReturnLong = { [weak self] in self?.newlineOnly() }
        t.globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)

        let root = content
        root.addSubview(b)
        root.addSubview(k)
        root.addSubview(t)
        // build-18：「青」標誌下沿（候選欄底部 6pt）那一列的觸摸交給第一排鍵，Q 鍵優先
        // build-47：只讀 _bar / _keys / _t9View（界面已釋放時不去建新的）
        content.redirect = { [weak self] p in
            guard let self, !self.uiReleased, self.settingsPanel == nil, self.grid == nil,
                  let bar = self._bar, let keys = self._keys, let t9 = self._t9View else { return nil }
            let z = bar.qingDeadZone
            guard !z.isNull else { return nil }
            let dz = bar.convert(z, to: self.content)
            guard dz.contains(p) else { return nil }
            let kb: UIView = self.useT9 ? t9 : keys
            guard !kb.isHidden, kb.isUserInteractionEnabled else { return nil }
            return kb
        }
        content.shouldRecord = { [weak self] p in
            guard let self, !self.uiReleased, let keys = self._keys else { return false }
            return self.settingsPanel == nil && keys.frame.contains(p)
        }
        lastKeysSignature = ""          // 新按鍵區：一定整排建一次
        rebuildKeys()
        applyTheme(refreshing: false)
        #if NQ_DIAG
        diagInst.uiBuilt()
        #endif
    }

    /// 宿主回前台時查是不是裝了新版本的舊進程（build-7）。build-47：釋放界面時摘下、重建時裝回，不重複裝
    private func addObservers() {
        guard !observing else { return }
        observing = true
        NotificationCenter.default.addObserver(self, selector: #selector(hostWillEnterForeground),
                                               name: .NSExtensionHostWillEnterForeground, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(hostWillEnterForeground),
                                               name: UIApplication.willEnterForegroundNotification, object: nil)
    }
    private func removeObservers() {
        guard observing else { return }
        observing = false
        NotificationCenter.default.removeObserver(self, name: .NSExtensionHostWillEnterForeground, object: nil)
        NotificationCenter.default.removeObserver(self, name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    /// build-47：鍵盤不在螢幕上時釋放本控制器自己的界面和顯示緩存。
    /// 拿掉：候選欄 / 按鍵區 / 九宮格（連同子視圖、按鍵定時器）、各面板、編輯條、候選展開、長按菜單、提示條，
    /// 顯示用的候選數組（cands / enSugs / pyCands / t9Cands / t9Choices / guessList，refresh 時按狀態重算），通知觀察者，診斷逐幀探針。
    /// 不碰：Engine.shared（編碼）、Learn、Settings、SharedPrefs、碼表 / 拼音數據、Self.lastField、CodeKeeper；
    /// 也不改輸入狀態（中英、頁、Shift、九宮格數字和定好的字母、拼音、聯想、常用語編輯、主題）。根視圖、高度約束、內容容器保留。
    /// disappeared = 剛收到“已消失”：這時不在螢幕上是確定的（視圖萬一還掛在隱藏的窗口上也照放；再出現一定先走 viewWillAppear 重建）；
    /// 其餘（內存警告、別的控制器出現）只放不在窗口上的。
    private func releaseUI(_ why: String, disappeared: Bool = false) {
        let inWindow = isViewLoaded && view.window != nil
        guard UIRelease.shouldRelease(loaded: isViewLoaded, released: uiReleased, inWindow: disappeared ? false : inWindow, showing: showing) else { return }
        #if NQ_DIAG
        let memBefore = LaunchDiag.footprintMB()
        let note = why + (inWindow ? "，視圖仍在窗口上" : "")
        #endif
        releasedPanel = UIRelease.openPanel(settings: settingsPanel != nil, color: colorPanel != nil, symbols: symPanel != nil,
                                            emoji: emojiPanel != nil, phrases: phrasePanel != nil)
        _keys?.resetTouches()           // 停按鍵區的連刪 / 長按 / 空格滑動定時器
        _t9View?.resetTouches()
        for p in [settingsPanel as UIView?, symPanel, emojiPanel, phrasePanel, colorPanel, editStrip, grid] { p?.removeFromSuperview() }
        settingsPanel = nil; symPanel = nil; emojiPanel = nil; phrasePanel = nil; colorPanel = nil; editStrip = nil; grid = nil
        content.redirect = nil
        content.shouldRecord = nil
        for v in content.subviews { v.removeFromSuperview() }          // 候選欄 / 按鍵區 / 九宮格 / 長按菜單 / 提示條（候選欄離開窗口時自己停 ◀ ▶ 定時器）
        for v in view.subviews where v is PaddedLabel { v.removeFromSuperview() }   // 掛在根視圖上的提示條（Toast）
        _bar = nil; _keys = nil; _t9View = nil
        skinBg = nil; photoFrost = nil; skinTopBand = nil; SkinStore.shared.release()       // 1.0.1 皮膚：圖跟着界面一起放掉，重建時 applyTheme 再讀
        cands = []; enSugs = []; pyCands = []; t9Cands = []; t9Choices = []; guessList = []
        removeObservers()
        uiReleased = true
        StartupLog.mark("釋放界面 實例#\(logSeq)（\(why)）")
        #if NQ_DIAG
        probeLink?.invalidate(); probeLink = nil
        diagInst.uiReleased(note, memBefore: memBefore)
        #endif
    }

    /// build-47：將出現時（viewWillAppear，同步、在 KeepRule 判斷之前）：界面已釋放就按現在的狀態完整重建。
    /// 之後 viewWillAppear 照舊定保留 / 清空、刷新候選欄、layoutNow，第一幀就是最終高度和佈局。
    private func rebuildUIIfReleased(_ why: String) {
        guard uiReleased, isViewLoaded else { return }
        #if NQ_DIAG
        let memBefore = LaunchDiag.footprintMB()
        let t0 = CACurrentMediaTime()
        #endif
        buildUI()
        StartupLog.mark("重建界面 實例#\(logSeq)（\(why)）")
        #if NQ_DIAG
        diagInst.uiRebuilt(why, memBefore: memBefore, ms: (CACurrentMediaTime() - t0) * 1000)
        #endif
    }

    /// build-47：重建後、同一輸入框保留時把釋放前開着的面板重新打開（不保留時面板本來就會關掉）
    private func reopenReleasedPanel(keep: Bool) {
        let p = UIRelease.reopen(releasedPanel, keep: keep, phraseEditing: phraseEdit != nil)
        releasedPanel = .none
        switch p {
        case .settings: showSettings()
        case .color: showColorPanel()
        case .symbols: showSymbols()
        case .emoji: showEmoji()
        case .phrases: showPhrases()
        case .none: break
        }
    }

    /// build-24：同步排一次版，不做任何動畫（UIView 動畫和 CALayer 隱式動畫都關掉）。
    /// 宿主的出現動畫塊裏調到我們的排版時，按鍵也是一步到位，不會從舊位置“滑”過去。
    private func layoutNow() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        UIView.performWithoutAnimation {
            view.setNeedsLayout()
            view.layoutIfNeeded()
        }
        CATransaction.commit()
    }

    // MARK: build-79 極簡鍵盤（診斷）
    /// 純色根視圖 + 同樣的 installHeight（required + sizer）+ 「切換鍵盤」按鈕。不建候選欄 / 按鍵，不讀碼表、設定、皮膚、學習數據、剪貼板，不碰 textDocumentProxy。
    private func loadMinimalView() {
        let scr = UIScreen.main.bounds
        let land = FirstFrame.isLandscape(screenWidth: scr.width, screenHeight: scr.height)
        let geo = KeyboardGeometry.make(pad: isPad, landscape: land, phraseEdit: false, settingsExtra: 0)
        let size = FirstFrame.initialSize(pad: isPad, landscape: land, screenWidth: scr.width, wanted: geo)
        let v = NqInputView(frame: CGRect(x: 0, y: 0, width: size.width, height: size.height), inputViewStyle: .keyboard)
        // build-84：高度對照（主程式「鍵盤啟動記錄」頁選）：0 = required 268 + sizer（預設，同正式鍵盤）；1 = 不加任何高度約束（系統定高）；
        // 2 = allowsSelfSizing + 內容撐高（子視圖上下貼邊、自身高 268）
        let hmode = StartupLog.minimalHeightMode
        v.allowsSelfSizing = hmode == 2
        v.translatesAutoresizingMaskIntoConstraints = true
        v.backgroundColor = UIColor(red: 0.82, green: 0.84, blue: 0.87, alpha: 1)
        if hmode == 0 {
            installHeight(on: v, height: size.height)     // build-80：required + sizer（見 installHeight）
        } else if hmode == 3 {
            let hc = v.heightAnchor.constraint(equalToConstant: size.height)
            hc.priority = UILayoutPriority(999)
            hc.isActive = true
        } else if hmode == 2 {
            let filler = UIView()
            filler.translatesAutoresizingMaskIntoConstraints = false
            filler.isUserInteractionEnabled = false
            v.addSubview(filler)
            NSLayoutConstraint.activate([
                filler.topAnchor.constraint(equalTo: v.topAnchor),
                filler.bottomAnchor.constraint(equalTo: v.bottomAnchor),
                filler.leadingAnchor.constraint(equalTo: v.leadingAnchor),
                filler.widthAnchor.constraint(equalToConstant: 1),
                filler.heightAnchor.constraint(equalToConstant: size.height),
            ])
        }
        StartupLog.mark("極簡高度方式 \(["required 約束", "無約束", "自適應 + 內容撐高", "268@999"][min(max(hmode, 0), 3)])")
        v.onMove = { [weak self] what in self?.life(what, force: true); if what.hasPrefix("根視圖進窗口") { self?.watchNoAppear() } }
        let label = UILabel()
        label.text = "念青輸入法 · 極簡鍵盤（診斷）"
        label.textColor = .darkGray
        label.font = .systemFont(ofSize: 15)
        label.textAlignment = .center
        label.frame = CGRect(x: 0, y: size.height / 2 - 70, width: size.width, height: 24)
        label.autoresizingMask = [.flexibleWidth, .flexibleTopMargin, .flexibleBottomMargin]
        let b = UIButton(type: .system)
        b.setTitle("切換鍵盤", for: .normal)
        b.setTitleColor(.black, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 20, weight: .semibold)
        b.backgroundColor = .white
        b.layer.cornerRadius = 8
        b.frame = CGRect(x: size.width / 2 - 100, y: size.height / 2 - 30, width: 200, height: 56)
        b.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
        b.addTarget(self, action: #selector(minimalNextKeyboard), for: .touchUpInside)
        v.addSubview(label)
        v.addSubview(b)
        view = v
        inputView = v
        StartupLog.mark("loadView 完（極簡）根 \(Int(size.width))×\(Int(size.height))")
    }
    /// 極簡：已出現 0.5 秒後記一條「已穩定」（看系統最後給的高度）
    private func minimalSettle() {
        let token = settleToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, token == self.settleToken else { return }
            self.presenting = false
            self.life("已穩定（極簡）", force: true)
            StartupLog.mark("窗口 0.5s 實例#\(self.logSeq) \(self.winDiag())")
        }
        // build-81（Reddit 搜索框冷啟動鍵盤不彈）：自認已出現，但用户看不到——記 2 秒、5 秒時窗口是否隱藏 / 在螢幕哪裏
        for d in [2.0, 5.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in
                guard let self, token == self.settleToken else { return }
                StartupLog.mark(String(format: "窗口 %.0fs 實例#%d ", d, self.logSeq) + self.winDiag())
            }
        }
    }
    @objc private func minimalNextKeyboard() {
        StartupLog.mark("極簡：點切換鍵盤 實例#\(logSeq)")
        advanceToNextInputMode()
    }

    // MARK: build-79 生命週期記錄（不記任何輸入內容）
    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        life("didMove(toParent:) " + (parent.map { String(describing: type(of: $0)) } ?? "nil"), force: true)
    }
    /// build-83：Reddit 搜索框裏控制器 init、loadView、進窗口、排版都有，卻一直收不到 viewWillAppear（鍵盤不出來）。
    /// 進窗口後 1 / 3 / 6 秒還沒「將出現」就記一條窗口狀態（只記，不做任何改動）
    private var gotWillAppear = false
    /// build-85：父控制器、是否本進程最新實例、轉場協調器、presenting / presented
    private func hostDiag() -> String {
        let latest = StartupLog.latestSeq() == logSeq
        let par = parent.map { String(describing: type(of: $0)) } ?? "無"
        let tc = transitionCoordinator.map { "有(\($0.isAnimated ? "動畫" : "無動畫")\($0.isInteractive ? "交互" : ""))" } ?? "無"
        return "父 \(par) \(latest ? "最新實例" : "⚠️已有更新實例#\(StartupLog.latestSeq())") 轉場\(tc) 呈現中\(isBeingPresented ? "是" : "否")"
    }
    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        life("viewIsAppearing", force: true)
    }
    private func watchNoAppear() {
        for d in [1.0, 3.0, 6.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in
                guard let self, !self.gotWillAppear else { return }
                StartupLog.mark(String(format: "⚠️進窗口 %.0f 秒仍未收到將出現 實例#%d ", d, self.logSeq) + self.geo() + " " + self.hostDiag() + " " + self.winDiag())
            }
        }
    }
    /// build-81：根視圖所在窗口的狀態（只讀 UIKit 視圖屬性，不碰輸入框）：
    /// 窗口類名 / 隱藏 / 透明度 / 是否 key / 窗口層級、窗口在螢幕上的 frame、根視圖換算到螢幕座標的 frame、場景狀態、
    /// 根視圖及往上 4 層父視圖的類名和隱藏 / 透明度
    private func winDiag() -> String {
        guard let v = viewIfLoaded else { return "視圖未載入" }
        guard let w = v.window else { return "窗口無" }
        func r(_ f: CGRect) -> String { "(\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))×\(Int(f.height)))" }
        let scr = w.screen.bounds
        let inScreen = v.convert(v.bounds, to: w.screen.coordinateSpace)
        let onScreen = inScreen.intersects(scr) ? (scr.contains(inScreen) ? "全在屏內" : "部分在屏內") : "⚠️完全在屏外"
        var chain: [String] = []
        var cur: UIView? = v
        for _ in 0..<7 {
            guard let c = cur else { break }
            // build-86：每層加 frame（換算到螢幕）和非單位 transform，看 926 佔位視圖是否在屏外 / 透明 / 被縮放
            let sf = c.convert(c.bounds, to: w.screen.coordinateSpace)
            let tf = c.transform.isIdentity ? "" : String(format: " t[%.2f,%.2f,%.0f,%.0f]", c.transform.a, c.transform.d, c.transform.tx, c.transform.ty)
            chain.append("\(String(describing: type(of: c)))\(c.isHidden ? "隱" : "")\(c.alpha < 0.99 ? String(format: "a%.2f", c.alpha) : "")\(r(sf))\(tf)")
            cur = c.superview
        }
        let scene: String
        switch w.windowScene?.activationState {
        case .foregroundActive?: scene = "前台活躍"
        case .foregroundInactive?: scene = "前台非活躍"
        case .background?: scene = "後台"
        case .unattached?: scene = "未連接"
        default: scene = "無場景"
        }
        return "窗口 \(String(describing: type(of: w)))\(w.isHidden ? " ⚠️隱藏" : "") a\(String(format: "%.2f", w.alpha)) key\(w.isKeyWindow ? "是" : "否") 層\(Int(w.windowLevel.rawValue)) 窗\(r(w.frame)) 屏\(r(scr)) 根在屏\(r(inScreen)) \(onScreen) 場景\(scene) 鏈 \(chain.joined(separator: "<"))"
    }
    /// 根視圖大小、我們的高度約束（常數 / 是否生效 / 優先級）、根視圖上生效的高度約束條數、系統 Encapsulated 約束值、在不在窗口
    private func geo() -> String {
        guard let v = viewIfLoaded else { return "視圖未載入" }
        let hs = rootHeightConstraints()
        let enc = hs.first { ($0.identifier ?? "").contains("Encapsulated") }
        let mine = heightConstraint.map { "\(Int($0.constant))/\($0.isActive ? "生效" : "未生效")/\(Int($0.priority.rawValue))" } ?? "無"
        return "根 \(Int(v.bounds.width))×\(Int(v.bounds.height)) 約束 \(mine) 高約束\(hs.count)條 系\(enc.map { "\(Int($0.constant))@\(Int($0.priority.rawValue))" } ?? "無") 窗口\(v.window == nil ? "無" : "有")"
    }
    /// 控制器 init 後 15 秒內、或出現 / 收起轉場中，詳細記一條（每個控制器最多 300 條）；force = 不看時間（仍受 300 條上限）
    private func life(_ what: String, force: Bool = false) {
        let early = CACurrentMediaTime() - initAt < 15 || presenting
        guard (force || early), lifeLogged < 300 else { return }
        lifeLogged += 1
        StartupLog.mark("\(what) 實例#\(logSeq) \(geo())")
    }

    // MARK: build-79 textDocumentProxy 讀取（跨進程）：放開前不讀，讀了記耗時（每個控制器前 30 次全記，之後只記 >50ms 的；不記內容）
    private func pxTimed<T>(_ name: String, _ read: () -> T) -> T {
        let t0 = CACurrentMediaTime()
        let v = read()
        let ms = (CACurrentMediaTime() - t0) * 1000
        pxReads += 1
        if pxReads <= 30 || ms > 50 {
            StartupLog.mark(String(format: "proxy 讀 %@ %.1fms 實例#%d 第%d次", name, ms, logSeq, pxReads) + (ms > 50 ? " ⚠️慢" : ""))
        }
        return v
    }
    private func pxBefore() -> String? { proxyOpen ? pxTimed("光標前文字", { textDocumentProxy.documentContextBeforeInput }) : nil }
    private func pxAfter() -> String? { proxyOpen ? pxTimed("光標後文字", { textDocumentProxy.documentContextAfterInput }) : nil }
    private func pxKeyboardType() -> UIKeyboardType? {
        guard proxyOpen else { return Self.pxLastKeyboardType }
        let v = pxTimed("鍵盤類型", { textDocumentProxy.keyboardType })
        Self.pxLastKeyboardType = v
        return v
    }
    private func pxReturnKeyType() -> UIReturnKeyType? {
        guard proxyOpen else { return Self.pxLastReturnKeyType }
        let v = pxTimed("回車類型", { textDocumentProxy.returnKeyType })
        Self.pxLastReturnKeyType = v
        return v
    }
    private func pxAppearance() -> UIKeyboardAppearance? {
        guard proxyOpen else { return Self.pxLastAppearance }
        let v = pxTimed("深淺外觀", { textDocumentProxy.keyboardAppearance })
        Self.pxLastAppearance = v
        return v
    }
    private func pxSecure() -> Bool? { proxyOpen ? pxTimed("密碼框", { textDocumentProxy.isSecureTextEntry }) : nil }
    private func pxAutocap() -> UITextAutocapitalizationType? { proxyOpen ? pxTimed("自動大寫", { textDocumentProxy.autocapitalizationType }) : nil }
    private func pxAutocorr() -> UITextAutocorrectionType? { proxyOpen ? pxTimed("自動糾正", { textDocumentProxy.autocorrectionType }) : nil }
    private func pxSmartQuotes() -> UITextSmartQuotesType? { proxyOpen ? pxTimed("智能引號", { textDocumentProxy.smartQuotesType }) : nil }
    private func pxDocID() -> UUID? { proxyOpen ? pxTimed("輸入框標識", { textDocumentProxy.safeDocumentID }) : nil }
    /// 地球鍵要不要顯示（needsInputModeSwitchKey）：放開前用上一次的值（預設顯示）
    private func pxNeedsGlobe() -> Bool {
        guard proxyOpen else { return Self.pxLastGlobe }
        let v = pxTimed("地球鍵", { needsInputModeSwitchKey })
        Self.pxLastGlobe = v
        return v
    }
    /// 放開 proxy 讀取（只記第一次）
    private func openProxy(_ why: String) {
        guard !proxyOpen else { return }
        proxyOpen = true
        StartupLog.mark("放開 proxy 讀取 實例#\(logSeq)（\(why)）")
    }


    /// 2026-12-07（同五笔）：學習數據後台讀完：候選欄還在空閒（中文常用字）時刷新一次，換成學過的常用字
    private func learnDidLoad() {
        guard isViewLoaded, !uiReleased, chinese, !composing, assocList.isEmpty, source == .freq, phraseEdit == nil else { return }
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        gotWillAppear = true
        if minimal { presenting = true; settleToken += 1; StartupLog.watchMainThread("將出現"); life("將出現 viewWillAppear（極簡）", force: true); return }
        life("將出現 viewWillAppear", force: true)
        #if NQ_DIAG
        diagInst.willAppear(diagTraits)
        PassiveDiag.event("將出現 類型\(pxKeyboardType()?.rawValue ?? -1)")
        CommitDiag.add("將出現 游標前「\(CommitDiag.tail(pxBefore()))」")     // build-45
        #endif
        exitIfStale()
        #if NQ_DIAG
        HeightDiag.appearBegin(view.bounds.height)
        #endif
        // 2026-12-06 搜索框冷啟動：進入「出現中」，轉場結束（已出現 + 0.5 秒）前不校正高度；啟動記錄 + 主線程卡頓探測
        presenting = true
        settleToken += 1
        suppressedThisAppear = 0
        logLastH = -1
        StartupLog.watchMainThread("將出現")
        armPresentingFallback()
        StartupLog.mark("將出現 實例#\(logSeq) 根 \(Int(view.bounds.width))×\(Int(view.bounds.height)) 窗口\(view.window == nil ? "無" : "有") 界面\(uiReleased ? "已放" : "在") 類型\(pxKeyboardType()?.rawValue ?? -1)")
        // build-23：先定高度（只改常數、不重新激活約束），再定狀態、重排鍵，最後一次排好版，第一幀就是最終樣子。
        // build-24：出現過程中排版不做動畫（到 viewDidAppear 為止）
        firstFrameGuard = true
        updateHeight()
        // build-47：從這裏到“已消失”不釋放界面；界面已釋放（上次消失時放掉的）就在這裏同步重建，下面照舊按當前狀態定保留 / 清空、刷新、排版
        showing = true
        appearPhase = .willAppear          // 2026-12-07（同五笔）
        Self.appearCounter += 1
        appearSeq = Self.appearCounter
        rebuildUIIfReleased("將出現")
        // build-79：輸入框狀態（KeepRule 保留 / 清空、光標前文字、輸入框標識、恢復編碼、重開面板）挪到 viewDidAppear 的 applyFieldOnAppear：
        // 這裏不讀 textDocumentProxy（跨進程，可能卡住）。將出現到已出現之間顯示的是上次的狀態，已出現時再按規則定。
        keys.resetTouches()
        t9View.resetTouches()
        // build-19：主程式裏改過的設定（App Group）這時讀進來；變了才重新交給引擎（不清編碼）
        // build-28：完全訪問可能剛在系統設定裏打開 / 關閉；打開時讀主程式裏改的設定、預設候選字和導入詞庫
        SharedPrefs.groupAllowed = hasFullAccess
        let importReloaded = engine.reloadImportIfChanged()
        let settingsChanged = Settings.shared.reloadShared()
        if syncNumberRow() { updateHeight() }   // 2026-12-10 獨立數字行：主程式裏改了 → 高度跟着改（下面重排鍵、重貼皮膚背景）
        configureHaptics()              // 2026-12-10：震動反饋（主程式裏改了也跟上；級別沒變不重建）
        applyNoTraceOnAppear()          // 2026-12-10：無痕模式（設定可能在主程式裏改了；引擎選項剛按設定重設過，這裏再按無痕關調頻）
        // build-35：主程式裏改了「碼表：86 / 98」（開着完全訪問時同步過來）→ 換碼表（不在打編碼時才換）
        let editionChanged = settingsChanged && engine.switchEditionIfNeeded()
        if editionChanged && syncNumberRow() { updateHeight() }   // 2026-12-13：主程式裏換成 / 換走注音 → 數字行跟着去 / 加（大千排不加）
        CjGuess.of(engine.edition).setImports(engine.importURLs(), decode: ImportDict.decode)   // 念青倉頡：導入詞不當猜詞（文件沒變不重讀）
        if (settingsChanged || importReloaded || editionChanged) && Settings.shared.t9 { engine.t9Prepare() }
        rebuildKeysIfNeeded(force: settingsChanged || importReloaded)   // 地球鍵要不要顯示，這時才準；和上次一樣就不重排（build-23）；build-44：導入詞庫變了（空格上的名字可能變）也重排
        applyTheme(refreshing: false)                 // build-23：applyTheme 不再自己 refresh，這裏只 refresh 一次（build-79：深淺用上次讀到的外觀）
        refresh()
        // build-23：這時就按最終高度排好版（容器高度 = 約束常數，按鍵 frame 只用常數算），不留到第一幀之後
        // build-24：同步、無動畫（layoutNow）；全部在這裏一次做完，不放進 DispatchQueue（lint 守衛）
        layoutNow()
        StartupLog.mark("將出現 完 實例#\(logSeq) 要\(Int(targetHeight()))")
        #if NQ_DIAG
        diagInst.geom("將出現", "根\(Int(view.bounds.height)) 鍵頂\(Int(keysTopInRoot()))")
        HeightDiag.appearNote("將出現·排好 根\(Int(view.bounds.height)) 容y\(Int(content.frame.minY)) 鍵頂\(Int(keysTopInRoot()))")
        startFrameProbe()
        #endif
    }

    /// build-79：已出現（proxy 放開）後定輸入框狀態——原來在 viewWillAppear 裏同步讀 textDocumentProxy 的部分全在這裏。
    private func applyFieldOnAppear() {
        let darkBefore = skinDark
        let globeBefore = Self.pxLastGlobe
        // build-18（第 7 點）：宿主刷新輸入框（重新加載輸入視圖、彈窗疊入又退出等）時同一個輸入框會再走一遍出現，
        // 這時不該清掉剛打的編碼。build-23：規則改嚴（KeepRule.onAppear，單元測試 tools/test/keeprule）：
        //   讀到的輸入框 ID 非空且和上次相同 + 光標前文字相同 + 離開 ≤30 秒 → 保留；
        //   ID 讀不到 → 只有離開 ≤1.5 秒且光標前文字相同才保留；其餘（換 App / 換輸入框 / 發送後文字變了）一律清空。
        //   上次記錄整個進程一份（Self.lastField），新控制器也拿得到上一個 App 的記錄。
        let before = pxBefore() ?? ""
        let doc = pxDocID()     // build-23：ObjC 運行時安全調用（見文件開頭 safeDocumentID）
        let busy = composing || !assocList.isEmpty || phraseEdit != nil || pinQuestion
        let verdict = KeepRule.onAppear(last: Self.lastField, doc: doc, before: before, owner: ownerID, now: Date())
        let keep = verdict.isKeep       // 沒在打字時：保留 = 不關面板（宿主刷新時打開着的表情 / 符號面板不被關掉）
        #if NQ_DIAG
        let idNote = "ID " + (doc == nil ? "nil" : "有") + " · KVC " + (proxy.kvcDocumentID == nil ? "nil" : "有")
            + " · 上次 ID " + (Self.lastField == nil ? "無記錄" : (Self.lastField?.doc == nil ? "nil" : "有"))
        if busy {
            if keep { PassiveDiag.keptState("出現：" + verdict.reason + " · " + idNote + " · " + diagState()) }
            else { PassiveDiag.cleared("出現：" + verdict.reason + " · " + idNote + " · " + diagState()) }
            Toast.show((keep ? "診斷：保留編碼（" : "診斷：清空編碼（") + verdict.reason + "）", in: content, theme: theme)
        } else {
            PassiveDiag.note("出現（沒在打字）：" + verdict.reason + " · " + idNote)
        }
        #endif
        if !keep { resetComposition(closePanels: true) }
        Self.lastField = FieldMark(doc: doc, before: before, at: Date(), owner: ownerID, left: false)
        acceptedBefore = [before]
        // build-46：本進程第一次出現：上一個鍵盤進程打字中被結束時存下的編碼，夠新、碼表 / 中英 / 光標前文字對得上就恢復（同步、只讀一個字典）
        if !Self.codeRestoreChecked {
            Self.codeRestoreChecked = true
            restoreCodeIfFresh(before: before)
            skipCodeSaveOnce = true
        }
        // 地球鍵 / 回車字（returnKeyType）/ 深淺外觀 現在才準：變了才重排、重新上色
        _ = pxNeedsGlobe()
        rebuildKeysIfNeeded(force: Self.pxLastGlobe != globeBefore)
        let dark = pxAppearance() == .dark || traitCollection.userInterfaceStyle == .dark
        if dark != darkBefore { applyTheme(refreshing: false) }
        refresh()
        skipCodeSaveOnce = false
        reopenReleasedPanel(keep: keep)               // build-47：重建前開着的面板，同一輸入框保留時重開（不保留 = 本來就關）
        layoutNow()
    }

    #if NQ_DIAG
    /// build-24 診斷：按鍵區頂邊在根視圖裏的 y（= 容器 y + 按鍵區 y）。正常 = 候選欄高（iPhone 46）
    private func keysTopInRoot() -> CGFloat { content.frame.minY + keys.frame.minY }
    /// build-24 診斷：出現前後逐幀記 10 幀（CADisplayLink）：根視圖高、根視圖在窗口裏的 y、按鍵區頂邊在窗口裏的 y、
    /// 容器是否正在動畫（presentation 層和模型層不同）。第一幀上移 = 鍵頂比之後幾幀小。
    private var probeLink: CADisplayLink?
    private var probeN = 0
    private func startFrameProbe() {
        probeLink?.invalidate()
        probeN = 0
        let l = CADisplayLink(target: FrameProbeTarget(self), selector: #selector(FrameProbeTarget.tick(_:)))
        l.add(to: .main, forMode: .common)
        probeLink = l
    }
    fileprivate func probeTick() {
        guard !uiReleased else { probeLink?.invalidate(); probeLink = nil; return }   // build-47
        probeN += 1
        let rootY = view.convert(CGPoint.zero, to: nil).y
        let keysY = keys.convert(CGPoint.zero, to: nil).y
        let model = content.layer.frame.minY
        let pres = content.layer.presentation()?.frame.minY ?? model
        let anim = abs(pres - model) > 0.5 ? " 動畫中\(Int(pres))→\(Int(model))" : ""
        let s = "幀\(probeN) 根\(Int(view.bounds.height))@\(Int(rootY)) 鍵頂\(Int(keysY))" + anim
        HeightDiag.appearNote(s)
        if probeN == 1 { diagInst.geom("首幀", "根\(Int(view.bounds.height)) 鍵頂\(Int(keysTopInRoot()))" + anim) }
        if probeN == 10, let w = view.window {   // build-39：穩定後再看一次安全區和窗口位置
            let wf = w.convert(w.bounds, to: w.screen.coordinateSpace)
            HeightDiag.appearNote("穩定 安全區\(Int(view.safeAreaInsets.top)) 窗\(Int(w.bounds.height)) 窗屏\(Int(wf.minY))…\(Int(wf.maxY))")
        }
        if probeN >= 10 || view.window == nil { probeLink?.invalidate(); probeLink = nil }
    }
    #endif

    /// build-23：清空正在打的一切（編碼、候選、聯想、九宮格、拼音、「？」），closePanels = 連面板一起關（換了輸入框時）
    private func resetComposition(closePanels close: Bool) {
        engine.escape()
        pinyin = nil
        t9Reset()
        clearAssoc()
        toolsOpen = false
        qingHidden = false
        pinQuestion = false
        lastEmitTail = ""
        if close {
            phraseEdit = nil
            closePanels()
            // build-17：重新出現時保證只有一套乾淨的視圖：長按候選的菜單等殘留的蓋層去掉
            for v in content.subviews where v is ActionMenu || v is CandGridView { v.removeFromSuperview() }
        } else {
            closeGrid()
        }
    }

    /// 診斷用：現在打着什麼
    private func diagState() -> String {
        if let py = pinyin { return "拼音 " + py }
        if !t9Digits.isEmpty { return "九宮格 " + t9Digits }
        if engine.isComposing { return "編碼 " + engine.code }
        if phraseEdit != nil { return "編常用語" }
        return "聯想 \(assocList.count) 個"
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if minimal {
            life("已出現 viewDidAppear（極簡）", force: true)
            StartupLog.mark("窗口 已出現 實例#\(logSeq) \(winDiag())")
            minimalSettle()
            return
        }
        openProxy("已出現")            // build-79：從這裏起才讀 textDocumentProxy
        life("已出現 viewDidAppear", force: true)
        StartupLog.mark("窗口 已出現 實例#\(logSeq) \(winDiag())")     // build-81
        #if NQ_DIAG
        diagInst.didAppear(diagTraits)
        PassiveDiag.event("出現 類型\(pxKeyboardType()?.rawValue ?? -1)")
        CommitDiag.add("出現 游標前「\(CommitDiag.tail(pxBefore()))」")       // build-45
        #endif
        failStreak = 0
        fixesThisAppear = 0
        // 2026-12-07（同五笔 2026-12-06 搜索框卡死）：已出現 = 一定在顯示。萬一界面在出現過程中被放掉了（過時的“已消失”、宿主合併了收起 / 彈出），
        // 這裏同步重建、刷新、排好，螢幕上不會留一個空鍵盤
        appearPhase = .didAppear
        showing = true
        if uiReleased {
            rebuildUIIfReleased("出現時界面不在")
            refresh()
            layoutNow()
        }
        applyFieldOnAppear()           // build-79：原 viewWillAppear 裏讀輸入框的部分
        // build-73：剪貼板記錄挪到出現之後讀。2026-12-06：讀剪貼板文字放到後台串行隊列（UIPasteboard 讀別的 App 延遲提供的內容會
        // 同步等那個 App 交數據，百度等搜索頁一打開自己也在讀剪貼板，主線程等在這裏鍵盤就卡死）。打開常用語面板時照舊同步讀一次
        ClipStore.captureInBackground(enabled: clipEnabledSetting, fullAccess: hasFullAccess)
        // 蘋果的說明：鍵盤第一次畫出來以後改高度才一定生效。build-23：只在這個控制器第一次出現、而且高度確實不對時
        // 才摘下再裝回約束；以後每次重新出現（VOICE 發送時收起再彈出等）都不再重新激活約束——
        // build-12～22 每次出現都 deactivate/activate 一次，讓宿主重新量一次鍵盤高度，VOICE 裏看得到一幀整體上移。
        let want = targetHeight()
        let wrong = view.bounds.height > 0 && abs(view.bounds.height - want) > 1
        StartupLog.mark("已出現 實例#\(logSeq) 根 \(Int(view.bounds.width))×\(Int(view.bounds.height)) 要\(Int(want))" + (wrong ? " 高度不對（等轉場結束再核對）" : ""))
        // 2026-12-06 搜索框冷啟動卡死：已出現時宿主的鍵盤呈現轉場（Reddit 推入搜索頁）可能還沒走完，這時系統給的高度是過渡值。
        // 以前這裏高度不對就立刻摘裝約束（第一次出現）/ 走校正，宿主每次都要重新量鍵盤、重排轉場，量到的又是過渡值，
        // 我們再校正……最多 24 次、退避到 8 秒，鍵盤就一直升不上來。改為：轉場結束（0.5 秒後，期間無新的出現 / 消失）再核對一次，
        // 規則同原來（第一次出現 = 摘裝一次；iPad = 馬上摘裝；其餘走限流校正）。見 settleAfterAppear。
        settleAfterAppear(firstTime: !appearedOnce)
        appearedOnce = true
        firstFrameGuard = false
        updateTopCorners()             // build-74 頂圓角（build-75 起不再補色；同五筆）
        recordGeometry()
        releaseStalePeers("別的控制器出現")     // build-47：本進程裏不在窗口上的舊控制器（系統沒給它“已消失”的也算）放掉界面；同步、只拿掉視圖
        // build-46：將出現時光標前文字還沒同步過來、恢復編碼沒定的，現在再讀一次文字定（恢復了就刷新候選；存檔早已刪掉）
        if let p = pendingRestore {
            pendingRestore = nil
            #if NQ_DIAG
            pendingRestoreWasUsed = true
            #endif
            if tryRestore(p, before: pxBefore() ?? "", final: true) { skipCodeSaveOnce = true; refresh(); skipCodeSaveOnce = false }
        }
        #if NQ_DIAG
        HeightDiag.appearMark("出現", view.bounds.height, want: want)
        // build-38：系統欄在根視圖裏面（疊在上面）還是外面——記窗口高、根視圖頂邊在螢幕上的 y、螢幕高
        if let w = view.window {
            let sy = view.convert(CGPoint.zero, to: w.screen.coordinateSpace).y
            HeightDiag.appearNote("窗\(Int(w.bounds.height)) 根屏y\(Int(sy)) 屏\(Int(w.screen.bounds.height))")
            // build-39：系統欄會不會經安全區告訴我們；窗口在螢幕上的位置；根視圖往上幾層的高度
            let wf = w.convert(w.bounds, to: w.screen.coordinateSpace)
            var chain: [String] = []
            var sv = view.superview
            while let v = sv, chain.count < 4 { chain.append("\(Int(v.bounds.height))@\(Int(v.frame.minY))"); sv = v.superview }
            HeightDiag.appearNote("安全區根\(Int(view.safeAreaInsets.top))/\(Int(view.safeAreaInsets.bottom)) 窗\(Int(w.safeAreaInsets.top))/\(Int(w.safeAreaInsets.bottom)) 窗屏\(Int(wf.minY))…\(Int(wf.maxY)) 上層\(chain.joined(separator: ","))")
        }
        diagInst.geom("出現", "根\(Int(view.bounds.height)) 鍵頂\(Int(keysTopInRoot()))")
        #endif
    }

    /// 2026-12-06 兜底：萬一宿主一直不給“已出現”（視圖卻已在窗口上），將出現後 2.5 秒也結束「出現中」，恢復原來的高度校正
    private func armPresentingFallback() {
        let token = settleToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, self.isViewLoaded, token == self.settleToken, self.presenting, self.showing, self.view.window != nil else { return }
            self.presenting = false
            self.openProxy("將出現 2.5 秒兜底")
            StartupLog.mark("⚠️將出現 2.5 秒仍未收到已出現 實例#\(self.logSeq) 根 \(Int(self.view.bounds.width))×\(Int(self.view.bounds.height)) 要\(Int(self.targetHeight()))")
            self.checkHeight()
        }
    }

    /// 2026-12-06：出現後 0.5 秒（期間沒有新的將出現 / 將消失）結束「出現中」，按原規則核對一次高度
    private func settleAfterAppear(firstTime: Bool) {
        let token = settleToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.isViewLoaded, token == self.settleToken, self.showing else { return }
            self.presenting = false
            let h = self.view.bounds.height, want = self.targetHeight()
            let wrong = self.view.window != nil && h > 0 && abs(h - want) > 1
            StartupLog.mark("已穩定 實例#\(self.logSeq) 根 \(Int(self.view.bounds.width))×\(Int(h)) 要\(Int(want))"
                            + (self.suppressedThisAppear > 0 ? " 出現中壓下校正 \(self.suppressedThisAppear) 次" : "") + (wrong ? " → 核對校正" : ""))
            StartupLog.mark("窗口 0.5s 實例#\(self.logSeq) \(self.winDiag())")     // build-81
            guard wrong else { return }
            if firstTime { self.reassertHeight(counted: false) }
            else if self.isPad { self.reassertHeight() }   // build-40：iPad 不對就馬上重新激活（同 485 那條路），不讓位
            else { self.checkHeight() }                    // 不對就走限流的校正（scheduleFix）
        }
    }

    /// build-24 記緩存；build-25：只記我們算出來的幾何（layoutMetrics），絕不記 view.bounds / frame（lint 守衛）。
    /// 編輯常用語 / 設定面板拉高時 FirstFrame.remember 自己不記。
    private func recordGeometry() {
        guard isViewLoaded else { return }
        FirstFrame.remember(layoutMetrics(), pad: isPad, landscape: isLandscape)
    }
    /// build-23：這個控制器出現過沒有（第一次出現才允許在 viewDidAppear 裏重新激活高度約束）
    private var appearedOnce = false

    /// build-47：內存警告：不在螢幕上的（自己和別的控制器）放掉界面；在螢幕上的不動
    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        #if NQ_DIAG
        LaunchDiag.memoryWarning()
        #endif
        StartupLog.mark("⚠️內存警告 實例#\(logSeq) \(geo())")
        if minimal { return }
        releaseUI("內存警告")
        releaseStalePeers("內存警告")
    }

    /// build-47：鍵盤已消失 → 放掉本控制器自己的界面（正式版、診斷版都做）。再出現時 viewWillAppear 同步重建
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        #if NQ_DIAG
        PassiveDiag.event("已消失")
        CommitDiag.add("已消失")        // build-45
        #endif
        StartupLog.mark("已消失 實例#\(logSeq)")
        if minimal { return }
        // 2026-12-06 搜索框卡死：最近一次是“將出現”= 這次“已消失”過時了（回調交錯），不當它消失，不放界面
        if UIRelease.disappearIsStale(last: appearPhase) {
            #if NQ_DIAG
            PassiveDiag.note("已消失：過時（之後已有將出現），不放界面")
            #endif
            return
        }
        appearPhase = .didDisappear
        showing = false
        proxyOpen = false                  // build-79：下次將出現前不讀 proxy
        disappearToken += 1
        if !(isViewLoaded && view.window != nil) {
            releaseUI("已消失", disappeared: true)
            return
        }
        // 視圖還掛在窗口上：0.3 秒後再看，期間沒新回調、已離開窗口或窗口已隱藏才放（還在可見窗口上就不放）
        let token = disappearToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.isViewLoaded else { return }
            let w = self.view.window
            guard UIRelease.releaseAfterDisappear(same: token == self.disappearToken && self.appearPhase == .didDisappear,
                                                  showing: self.showing, inWindow: w != nil, windowHidden: w?.isHidden ?? true) else { return }
            self.releaseUI("已消失", disappeared: true)
        }
    }

    /// build-47：本進程裏別的控制器：不在窗口上、界面還在的放掉（規則見 UIRelease.othersToRelease，單元測試 tools/test/uirelease）
    private func releaseStalePeers(_ why: String) {
        let all = Self.controllers.allObjects
        let me = peer()
        let ids = Set(UIRelease.othersToRelease(me: me, peers: all.map { $0.peer() }))
        guard !ids.isEmpty else { return }
        for c in all where ids.contains(c.ownerID) {
            c.showing = false           // 比我早開始出現、又不在窗口上：系統沒給它“已消失”，當它已消失
            c.releaseUI(why)
        }
    }
    private func peer() -> UIRelease.Peer {
        UIRelease.Peer(id: ownerID, loaded: isViewLoaded, released: uiReleased,
                       inWindow: isViewLoaded && view.window != nil, showing: showing, appearSeq: appearSeq)
    }

    override func textWillChange(_ textInput: UITextInput?) {
        super.textWillChange(textInput)
        life("textWillChange")          // build-79：只記時間和幾何，不記內容
        if minimal { return }
        openProxy("textWillChange")
        #if NQ_DIAG
        PassiveDiag.event("textWillChange 類型\(pxKeyboardType()?.rawValue ?? -1)")
        CommitDiag.add("textWillChange 游標前「\(CommitDiag.tail(pxBefore()))」")   // build-45
        #endif
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if minimal { presenting = true; settleToken += 1; StartupLog.mark("將消失 實例#\(logSeq)（極簡）"); return }
        #if NQ_DIAG
        PassiveDiag.event("將消失")
        diagInst.willDisappear(diagTraits)
        CommitDiag.add("將消失 游標前「\(CommitDiag.tail(pxBefore()))」" + (composing ? " 碼「\(engine.code)」" : ""))   // build-45
        CommitDiag.save()               // build-45：將消失時存一次（build-46 起每條都已即時存，這裏保留）
        #endif
        // build-22：宿主收起鍵盤（VOICE 發送等）時這裏要快、而且不能崩：
        //  ① 學習數據只在已經讀進來時保存，編碼 / 寫文件放到後台（Learn.save），不在主線程同步寫；
        //  ② documentIdentifier 用 safeDocumentID 讀——輸入框已被宿主銷燬時 ObjC 返回 nil，
        //     直接讀 proxy.documentIdentifier（Swift 聲明為非可選 UUID）會在橋接時 SIGTRAP 崩潰，
        //     iOS 隨即換成下一個鍵盤：這就是 build-18～21“VOICE 發送後被切換輸入法”的真正原因（真機崩潰日誌 2026-10-21 00:30）。
        appearPhase = .willDisappear       // 2026-12-06
        presenting = true                  // 2026-12-06：收起轉場中也不校正高度
        settleToken += 1
        StartupLog.mark("將消失 實例#\(logSeq)")
        Learn.saveIfLoaded()
        // build-18：記下輸入框狀態，重新出現時判斷要不要清空（見 viewWillAppear / KeepRule）。build-23：整個進程一份
        let hideDoc = pxDocID()
        Self.lastField = FieldMark(doc: hideDoc, before: pxBefore() ?? "", at: Date(), owner: ownerID, left: true)
        #if NQ_DIAG
        PassiveDiag.note("將消失：ID " + (hideDoc == nil ? "nil" : "有") + " · KVC " + (proxy.kvcDocumentID == nil ? "nil" : "有")
                         + (composing ? " · 打字中 " + diagState() : ""))
        #endif
        #if NQ_DIAG
        PassiveDiag.event("將消失·完成")     // 上一個進程最後事件停在“將消失”而不是“將消失·完成” = 崩在 viewWillDisappear 裏
        #endif
    }

    // MARK: 高度（build-7 重寫）
    /// 鍵盤各部分的高度：只看 設備 / 橫豎屏 / 是否在編輯常用語，和現在的 view 有多高無關。
    /// build-24：算法挪到 FirstFrame.swift 的 KeyboardGeometry（loadView 時也用同一套算，單元測試 tools/test/firstframe）
    private typealias Metrics = KeyboardGeometry

    private var isLandscape: Bool {
        let s = view.window?.windowScene?.screen.bounds ?? UIScreen.main.bounds
        return FirstFrame.isLandscape(screenWidth: s.width, screenHeight: s.height)
    }

    private func layoutMetrics() -> Metrics {
        KeyboardGeometry.make(pad: isPad, landscape: isLandscape, phraseEdit: phraseEdit != nil,
                              settingsExtra: settingsPanel != nil ? settingsExtra : 0)
    }

    // MARK: build-19 設定面板跟手長高
    /// 設定面板打開時額外加的高度（0 = 原高度）。只在設定面板裏往上拉 / 往下拉時改，關設定時回 0。
    /// 加在按鍵區上面（Metrics.extra），按鍵區、候選欄的位置和大小都不變，設定面板蓋住整個容器。
    private var settingsExtra: CGFloat = 0
    /// 最多加多少：iPhone 豎屏讓鍵盤總高到螢幕高的 55%（6.1 寸 844pt → 約 464pt，SE 667pt → 約 367pt），
    /// 至少留出螢幕上方 45% 給宿主（輸入框、導航欄）；橫屏到 62%；iPad 到 50%。不會小於 0。
    private func settingsMaxExtra() -> CGFloat {
        let screen = view.window?.windowScene?.screen.bounds ?? UIScreen.main.bounds
        let h = screen.height                       // 螢幕 bounds 跟着橫豎屏轉（iOS 8 起），豎屏是長邊、橫屏是短邊
        let frac: CGFloat = isPad ? 0.5 : (isLandscape ? 0.62 : 0.55)
        let base = KeyboardGeometry.make(pad: isPad, landscape: isLandscape, phraseEdit: phraseEdit != nil, settingsExtra: 0)
        return max(0, floor(h * frac - base.total))
    }
    /// 設定面板拉了 delta：改高度，返回實際改了多少（到頂 / 到原高度就是 0）。2pt 以內的變化攢着不改，減少宿主重排。
    private func growSettings(by delta: CGFloat) -> CGFloat {
        let target = min(settingsMaxExtra(), max(0, settingsExtra + delta))
        let applied = target - settingsExtra
        if abs(applied) < 2 && target > 0 && target < settingsMaxExtra() { return 0 }
        guard abs(applied) >= 0.5 else { return 0 }
        settingsExtra = target
        lastGrowAt = Date()
        scheduleGrowRecheck()
        updateHeight()
        view.setNeedsLayout()
        view.superview?.layoutIfNeeded()
        view.layoutIfNeeded()
        return applied
    }
    /// build-74（用户 2026-11-30：設定往上拉的一瞬間遲滯）：模擬器實測系統給的高度總比約束晚一步（根視圖 = 上一步要的數），
    /// checkHeight 把這當成「被改高度」去摘裝約束，一次拉動多校正 6～8 次、多一輪宿主重排，還會用掉每次出現 24 次的校正額度。
    /// 拉動中（最後一步後 0.4 秒內）不校正；停手 0.5 秒後再核對一次，真不對再按原規則校正。
    private var lastGrowAt = Date.distantPast
    private var growRecheckPending = false
    private var growing: Bool { Date().timeIntervalSince(lastGrowAt) < 0.4 }     // 2026-12-07（同五笔）：關設定那一步也算
    private func scheduleGrowRecheck() {
        guard !growRecheckPending else { return }
        growRecheckPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            self.growRecheckPending = false
            if self.growing { self.scheduleGrowRecheck() } else { self.checkHeight() }
        }
    }
    /// 2026-12-07（同五笔 2026-12-06）：設定面板的高度一次定好——打開時 = 上限（settingsMaxExtra），關掉時 = 0。只改一次約束常數。
    /// 單段 0.2 秒 ease-out 動畫（關時同樣一次縮回）；動畫期間不校正（growing 0.4 秒），之後 scheduleGrowRecheck 再核對一次。
    /// 不再跟手長高（onGrow 不接）：列表 scrollViewDidScroll 把偏移變化當拉動，長高後偏移又變、再長，會一路閃著長到上限。
    /// 出現過程中（firstFrameGuard）、不在窗口上、減弱動態效果時一步定好、不做動畫。
    private static let settingsAnimDuration: TimeInterval = 0.2
    private func setSettingsHeightOnce(_ extra: CGFloat, animated: Bool = true) {
        let e = max(0, extra)
        guard abs(e - settingsExtra) >= 0.5 else { return }
        settingsExtra = e
        lastGrowAt = Date()
        scheduleGrowRecheck()
        let animate = animated && !firstFrameGuard && view.window != nil && !UIAccessibility.isReduceMotionEnabled
        view.superview?.layoutIfNeeded()
        updateHeight()
        if animate {
            UIView.animate(withDuration: Self.settingsAnimDuration, delay: 0,
                           options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]) {
                self.view.superview?.layoutIfNeeded()
                self.view.layoutIfNeeded()
            }
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            UIView.performWithoutAnimation {
                view.setNeedsLayout()
                view.superview?.layoutIfNeeded()
                view.layoutIfNeeded()
            }
            CATransaction.commit()
        }
    }
    /// 關設定時回到原高度：0.2 秒 ease-out 一次縮回（出現過程中 animated = false，一步回去）
    private func resetSettingsHeight(animated: Bool) {
        guard settingsExtra > 0 else { return }
        setSettingsHeightOnce(0, animated: animated)
    }

    /// 改高度只改約束的 constant（根視圖唯一的高度約束），從不新建、從不摘下 / 裝回。變了才要求重新排約束。
    /// build-79：調用處只有 viewDidLoad / 將出現 / updateViewConstraints / 轉屏 / 設定面板；排版回調（viewWill/DidLayoutSubviews）裏不調。
    private func updateHeight() {
        let t = targetHeight()
        guard t.isFinite, t > 50 else { return }     // build-31：NaN / 0 高度不往約束裏寫
        HeightDiag.wanted = t
        guard let c = heightConstraint else { return }
        if !c.isActive {
            // 我們從不摘它；真出現未生效只記一條（不裝回，看日誌判斷是誰動的）
            if !heightInactiveLogged { heightInactiveLogged = true; StartupLog.mark("⚠️高度約束未生效 實例#\(logSeq) \(geo())") }
        }
        if setHeightConstant(t) {
            view.setNeedsUpdateConstraints(); view.setNeedsLayout()
        }
    }
    private var heightInactiveLogged = false

    /// build-12：系統每次要重新排約束時（包括切回宿主程式後約束被系統作廢的情況）都重新聲明一遍高度
    override func updateViewConstraints() {
        if !minimal { updateHeight() }     // 只改常數（變了才改）
        super.updateViewConstraints()
        life("更新約束 updateViewConstraints")
    }

    // MARK: 高度校正（build-12 簡化）
    // 高度本來就由 required 約束決定；這裏只是保險：量佈局時發現根視圖不是要的高度，按時間限流地
    // 把根視圖的高度約束摘下再裝回（讓系統重新解一次約束），不再做 build-11 的 要+1 → 要 來回拉鋸。
    private var heightOK = true
    private var lastSeenHeight: CGFloat = 0
    private var lastFix = Date.distantPast
    private var fixPending = false
    private var fixInFlight = false
    private var failStreak = 0
    private let maxFailStreak = 12
    /// build-30（iOS 26 / 27 防卡死）：每次出現最多摘裝約束這麼多次。failStreak 會被橫豎屏 / 尺寸類變化清零，
    /// 如果系統在 iPad 上反覆發尺寸類變化（KeyboardKit 報告 iOS 27 iPad 有「佈局→狀態更新→重繪→再佈局」死循環），
    /// 只靠 failStreak 可能一直校正下去；這個總數不隨這些事件清零，只在 viewDidAppear 清零。
    private var fixesThisAppear = 0
    private let maxFixesPerAppear = 24
    private var lastMeasure = Date.distantPast

    /// 兩次校正之間至少隔多久：前 3 次 0.25 秒，之後 0.5、1、2、4、8 秒（封頂 8 秒）
    private func fixInterval() -> TimeInterval {
        let n = max(0, failStreak - 3)
        return min(8, 0.25 * pow(2, Double(n)))
    }

    /// 根視圖上所有管高度的約束（我們的 + 系統的 + autoresizing 生成的）
    private func rootHeightConstraints() -> [NSLayoutConstraint] {
        let all = view.constraints + (view.superview?.constraints ?? [])
        return all.filter { c in
            c.isActive && (c.firstItem as? UIView) === view && c.firstAttribute == .height && c.secondItem == nil
        }
    }

    /// 診斷：根視圖的“合適高度”、最高的子視圖、根視圖上的高度約束。不在排版過程中調用（異步）。
    private func measureDiag() {
        guard isViewLoaded else { return }
        lastMeasure = Date()
        let w = view.bounds.width > 0 ? view.bounds.width : UIScreen.main.bounds.width
        HeightDiag.fitting = view.systemLayoutSizeFitting(
            CGSize(width: w, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        var best: (CGFloat, String) = (0, "-")
        for v in view.subviews + content.subviews where v !== content {
            if v.frame.height > best.0 { best = (v.frame.height, String(describing: type(of: v))) }
        }
        HeightDiag.contentActual = content.bounds.height
        HeightDiag.tallest = best.0
        HeightDiag.tallestName = best.1
        let parts = rootHeightConstraints().map { c -> String in
            let id = c.identifier ?? ""
            let tag = c === heightConstraint ? "我"
                : id.contains("Encapsulated") ? "系"
                : String(describing: type(of: c)).contains("Autoresizing") ? "自" : "他"
            return "\(tag)\(Int(c.constant))@\(Int(c.priority.rawValue))"
        }
        HeightDiag.constraints = parts.isEmpty ? "無" : parts.joined(separator: " ")
        HeightDiag.systemConstraint = systemHeightConstraint()?.constant ?? 0
    }

    /// 系統自己加的高度約束（只用來在設定面板裏顯示）
    private func systemHeightConstraint() -> NSLayoutConstraint? {
        rootHeightConstraints().first { ($0.identifier ?? "").contains("Encapsulated-Layout-Height") }
    }

    /// 每次量佈局（以及轉屏、外觀變化）都來這裏看看高度對不對
    /// build-79：fix = false（排版回調裏調）只記錄、不排校正
    private func checkHeight(fix: Bool = true) {
        guard isViewLoaded, view.window != nil else { return }
        let h = view.bounds.height, want = targetHeight()
        guard h > 0 else { return }
        #if NQ_DIAG
        // build-40：重新激活後 2 秒內，根視圖高度每變一次記一條結果
        if isPad && Date().timeIntervalSince(lastFix) < 2 && abs(h - lastSeenHeight) > 0.5 {
            HeightDiag.reassertLog("結果 根\(Int(h))" + (abs(h - want) <= 1 ? " 正常" : "≠要\(Int(want))"))
        }
        #endif
        HeightDiag.actual = h
        HeightDiag.maxActual = max(HeightDiag.maxActual, h)
        #if NQ_DIAG
        // 2026-12-06：systemLayoutSizeFitting 量根視圖只給診斷看，正式版不在宿主呈現鍵盤時額外解一遍根視圖約束
        if Date().timeIntervalSince(lastMeasure) > 0.5 {
            lastMeasure = Date()
            DispatchQueue.main.async { [weak self] in self?.measureDiag() }
        }
        #endif
        if abs(h - want) <= 1 {
            if !heightOK && fixInFlight { HeightDiag.restored += 1 }
            heightOK = true
            fixInFlight = false
            failStreak = 0
            lastSeenHeight = h
            recordGeometry()           // build-24：確認過的大小進緩存
            return
        }
        if abs(h - lastSeenHeight) > 1 && Date().timeIntervalSince(lastFix) > 1 {
            HeightDiag.forced += 1
            failStreak = 0
            NSLog("NqwbKeyboard height forced: want %.1f got %.1f (was %.1f)", want, h, lastSeenHeight)
        }
        heightOK = false
        lastSeenHeight = h
        guard fix else { return }      // build-79：viewDidLayoutSubviews 裏不改根高度、不排校正
        // 2026-12-06 搜索框冷啟動卡死：出現 / 收起轉場中（presenting）系統給的是過渡高度，不校正，轉場結束 settleAfterAppear 再核對
        if presenting {
            suppressedThisAppear += 1
            return
        }
        if growing { return }          // build-74：設定面板拉動中，系統晚一步跟上是正常的，不校正（停手後 scheduleGrowRecheck 再查）
        // build-40：iPad 不封頂（系統頂欄打字中會反覆換樣子），靠 padReassertAllowed 的 5 秒 6 次 + fixInterval 退避防循環
        guard isPad || failStreak < maxFailStreak else { return }
        scheduleFix()
    }

    private func scheduleFix() {
        guard !fixPending else { return }
        fixPending = true
        let wait = max(0.05, fixInterval() - Date().timeIntervalSince(lastFix))
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            self.fixPending = false
            guard !self.presenting else { return }   // 2026-12-06：轉場中不校正
            guard !self.growing else { return }      // build-74：拉動中不校正，停手後 scheduleGrowRecheck 再查
            guard self.view.window != nil,
                  abs(self.view.bounds.height - self.targetHeight()) > 1 else { return }
            if self.isPad && !self.padReassertAllowed() {   // build-40：5 秒內次數滿了 → 1 秒後再看
                self.lastFix = Date()
                self.failStreak = min(self.failStreak + 1, 20)
                self.scheduleFix()
                return
            }
            self.reassertHeight()
        }
    }

    /// build-79：不再摘下再裝回約束（build-12～78 的做法）。只把常數再對一次，要求系統重新排約束和佈局；不碰 superview、不改優先級。
    /// 仍限流（每次出現 24 次 / iPad 5 秒 6 次），轉場中不做。
    private func reassertHeight(counted: Bool = true) {
        guard let hc = heightConstraint else { return }
        guard !presenting else { return }        // 2026-12-06：宿主呈現 / 收起鍵盤的轉場中絕不摘裝約束
        // build-30：每次出現最多 24 次（iPhone 不變）。build-40：iPad 改由 padReassertAllowed（5 秒 6 次）限流
        if isPad {
            guard padReassertAllowed() else { return }
            padReassertTimes.append(Date())
        } else {
            guard fixesThisAppear < maxFixesPerAppear else { return }
        }
        fixesThisAppear += 1
        if counted { HeightDiag.fixes += 1; failStreak += 1; fixInFlight = true }
        #if NQ_DIAG
        HeightDiag.appearMark("重新啟用約束", view.bounds.height, want: layoutMetrics().total)
        if isPad { HeightDiag.reassertLog("reassert 根\(Int(view.bounds.height))→要\(Int(targetHeight()))") }
        #endif
        lastFix = Date()
        let t = targetHeight()
        guard t.isFinite, t > 50 else { return }     // build-31
        StartupLog.mark("校正高度（只重排，不摘裝）實例#\(logSeq) 根\(Int(view.bounds.height))→要\(Int(t)) 本次出現第\(fixesThisAppear)次 \(geo())")
        HeightDiag.wanted = t
        _ = hc
        setHeightConstant(t)
        view.setNeedsUpdateConstraints()
        view.setNeedsLayout()
    }

    // MARK: build-51～74 顶部空白条补色——build-75 删除
    // 实测（模拟器 iOS 27.2，shot_red.py 纯红对照）：iOS 27 候选栏上方约 17pt 浅色带是系统宿主键盘容器底板，在扩展窗口之外，
    // 我们的补色条从没出现在带里；改为只做视觉弱化（经典底色 = 系统底板色；皮肤顶部分隔条），不检测、不补色。
    /// build-74（用户 2026-11-30）：iOS 27 iPhone 竖屏系统键盘顶部两角是圆角（模拟器截图量得约 75～80px@3x ≈ 26pt，连续曲线），
    /// 我们是直角。系统圆角底板画在宿主进程里，往上各层 cornerRadius 都是 0、读不到，只能用量得的值。
    /// 只圆「底色」：根视图底色、候选栏底色和皮肤底图、键盘皮肤底图；按键、气泡、面板不裁，不会切掉东西。
    private var topCornerRadius: CGFloat {
        guard #available(iOS 27.0, *), !isPad, !isLandscape else { return 0 }
        guard !isSkinned else { return 12 }      // build-76（用户 2026-12-01 选 C）：皮肤 / 配色用 12pt 小圆角 + 顶部渐变（skinTopBand）
        return 26
    }
    /// build-75：经典（无皮肤）以外都算「皮肤」：皮肤包（竹熊、木棉…）或配色（粉色、海洋、自定义）
    private var isSkinned: Bool {
        Settings.shared.skin != 0 || !SkinCatalog.normalized(NqPrefs.skinPack).isEmpty
    }
    /// build-75（用户 2026-12-01）：iOS 27 系统在候选栏上方偶尔多留约 17pt 系统底板色的带（扩展窗口之外，我们画不到也测不到）。
    /// 有皮肤时在键盘最顶上画几 pt 低纹理纯色条，颜色向系统底板靠拢，让皮肤和上面的系统区域之间像一条有意的分隔；
    /// 冷启动没有那条带时也一样显示（不检测、不随带出现而变化）。只 iOS 27+ iPhone 竖屏；不收触摸；在候选栏之上、按键区之下。
    private var skinTopBand: UIView?
    private static let skinTopBandHeight: CGFloat = 10   // build-76：5pt 纯色 → 10pt 渐变（系统底板色 → 透明，露出皮肤）
    private func applySkinTopBand(dark: Bool, look: SkinLook?) {
        var on = false
        if #available(iOS 27.0, *), !isPad, isSkinned { on = true }      // 横屏在 viewDidLayoutSubviews 里藏起来
        guard on, let b = _bar else { skinTopBand?.removeFromSuperview(); skinTopBand = nil; return }
        let plate = Theme.hostPlate(dark: dark)
        let v = skinTopBand ?? UIView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        let g = (v.layer.sublayers?.first as? CAGradientLayer) ?? { let l = CAGradientLayer(); v.layer.addSublayer(l); return l }()
        g.colors = [plate.cgColor, plate.withAlphaComponent(0.55).cgColor, plate.withAlphaComponent(0).cgColor]
        g.locations = [0, 0.35, 1]
        v.layer.cornerRadius = topCornerRadius; v.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        v.layer.cornerCurve = .continuous; v.layer.masksToBounds = true
        v.frame = CGRect(x: 0, y: 0, width: content.bounds.width, height: Self.skinTopBandHeight)
        v.autoresizingMask = [.flexibleWidth, .flexibleBottomMargin]
        if b.superview === content { content.insertSubview(v, aboveSubview: b) } else { content.insertSubview(v, at: 0) }
        skinTopBand = v
        layoutSkinTopBand()
    }
    private func layoutSkinTopBand() {
        guard let v = skinTopBand else { return }
        v.isHidden = isLandscape
        let w = content.bounds.width
        if v.frame.width != w { v.frame = CGRect(x: 0, y: 0, width: w, height: Self.skinTopBandHeight) }
        if v.layer.cornerRadius != topCornerRadius { v.layer.cornerRadius = topCornerRadius }
        if let g = v.layer.sublayers?.first as? CAGradientLayer, g.frame != v.bounds {
            CATransaction.begin(); CATransaction.setDisableActions(true); g.frame = v.bounds; CATransaction.commit()
        }
    }
    private func applyTopCorners() {
        let r: CGFloat = topCornerRadius
        let top: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        func round(_ l: CALayer, clip: Bool) {
            guard l.cornerRadius != r || (r > 0 && l.maskedCorners != top) else { return }
            l.cornerRadius = r; l.maskedCorners = top; l.cornerCurve = .continuous
            if clip { l.masksToBounds = r > 0 }
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        round(view.layer, clip: false)                   // 隻影響底色，不裁子視圖
        if let b = _bar, abs(b.convert(CGPoint.zero, to: view).y) <= 1 {
            round(b.layer, clip: false)
            b.setTopCorners(r)
        } else { _bar?.setTopCorners(0); if let l = _bar?.layer { l.cornerRadius = 0 } }
        if let k = skinBg { round(k.layer, clip: true) }  // 皮膚底圖是單獨的 UIImageView，裁它只裁圖
        if let f = photoFrost { round(f.layer, clip: true) }  // 2026-12-07（用户：Duo 截圖頂角發深）：磨砂層沒跟着圓，直角露在底圖圓角外
        CATransaction.commit()
    }

    #if DEBUG && targetEnvironment(simulator)
    /// 2026-12-07 符號面板改版截圖（shot_symbols.py）：預填最近用過，4 秒後打開符號面板、切到第幾類
    private func debugShotSymbols(_ o: [String: Any]) {
        if let r = o["shotRecentSymbols"] as? [String] { UserDefaults.standard.set(r, forKey: "recentSymbols") }
        guard let tab = o["shotSymTab"] as? Int, tab >= 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self else { return }
            self.showSymbols()
            self.symPanel?.select(tab: tab)
        }
    }
    private var growLog: [String] = []
    private var growLink: CADisplayLink?
    private var growLastFrame: CFTimeInterval = 0
    private var growHitches: [Int] = []
    @objc private func growTick(_ l: CADisplayLink) {
        if growLastFrame > 0 { growHitches.append(Int((l.timestamp - growLastFrame) * 1000)) }
        growLastFrame = l.timestamp
    }
    private func growWrite() {
        try? growLog.joined(separator: "\n").write(toFile: "/tmp/nqgrow.txt", atomically: true, encoding: .utf8)
    }
    /// build-74：打開設置（計時），等 1 秒，再每 1/30 秒往上拉 6pt 共 80 步（480pt，超過上限），然後往下拉回
    private func debugGrowRun() {
        let base = KeyboardGeometry.make(pad: isPad, landscape: isLandscape, phraseEdit: false, settingsExtra: 0).total
        let scr = view.window?.windowScene?.screen.bounds.height ?? 0
        growLog.append("屏高 \(scr) 原高 \(base) 上限加 \(settingsMaxExtra()) 根 \(view.bounds.height) 修正 \(HeightDiag.fixes) 被改 \(HeightDiag.forced)")
        var t0 = CACurrentMediaTime()
        showSettings()
        view.layoutIfNeeded()
        growLog.append(String(format: "打开设置 主线程 %.1fms", (CACurrentMediaTime() - t0) * 1000))
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.growLog.append(String(format: "打开设置 到下一轮 %.1fms", (CACurrentMediaTime() - t0) * 1000))
        }
        let link = CADisplayLink(target: self, selector: #selector(growTick(_:))); link.add(to: .main, forMode: .common); growLink = link
        func step(_ i: Int, _ d: CGFloat, _ n: Int, then: @escaping () -> Void) {
            guard i < n else { then(); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 30) { [weak self] in
                guard let self, self.settingsPanel != nil else { return }
                t0 = CACurrentMediaTime()
                let a = self.growSettings(by: d)
                let ms = (CACurrentMediaTime() - t0) * 1000
                self.growLog.append(String(format: "%@%02d 拉%.0f 实改%.1f 耗时%.1fms 加高%.0f 要%.0f 根%.0f 修正%d 被改%d", d > 0 ? "上" : "下", i, d, a, ms,
                                           self.settingsExtra, self.targetHeight(), self.view.bounds.height, HeightDiag.fixes, HeightDiag.forced))
                step(i + 1, d, n, then: then)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.growHitches.removeAll()
            step(0, 6, 80) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                    guard let self else { return }
                    let h = self.growHitches
                    self.growLog.append("上拉后 2 秒：根 \(self.view.bounds.height) 要 \(self.targetHeight()) 修正 \(HeightDiag.fixes) 被改 \(HeightDiag.forced)；帧间隔 ms 最大 \(h.max() ?? 0) 超 34ms 的 \(h.filter { $0 > 34 }.count)/\(h.count)")
                    self.growHitches.removeAll()
                    self.growWrite()
                    step(0, -6, 80) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                            guard let self else { return }
                            let h = self.growHitches
                            self.growLog.append("下拉后 2 秒：根 \(self.view.bounds.height) 要 \(self.targetHeight()) 修正 \(HeightDiag.fixes) 被改 \(HeightDiag.forced)；帧间隔 ms 最大 \(h.max() ?? 0) 超 34ms 的 \(h.filter { $0 > 34 }.count)/\(h.count)")
                            self.growLink?.invalidate(); self.growLink = nil
                            self.growWrite()
                        }
                    }
                }
            }
        }
    }

    /// build-74 截圖診斷（模擬器 Debug 專用）：把根視圖往上每層容器的類名、在窗口裏的位置、圓角、遮罩、底色寫到 /tmp/nqshot_tree.txt，
    /// 看系統鍵盤底板（圓角、頂邊）到底在哪一層、什麼位置
    private func dumpAncestors() {
        guard let w = view.window else { return }
        var lines = ["window \(type(of: w)) \(w.frame) screen \(w.screen.bounds) scale \(w.screen.scale)"]
        func desc(_ v: UIView, _ tag: String) -> String {
            let r = v.convert(v.bounds, to: w)
            let l = v.layer
            return "\(tag) \(type(of: v)) win\(r.integral) r\(l.cornerRadius) mc\(l.maskedCorners.rawValue) clip\(v.clipsToBounds) mask\(l.mask.map { "\(type(of: $0)) \($0.frame)" } ?? "-") bg\(v.backgroundColor.map { "\($0)" } ?? "-") hidden\(v.isHidden) a\(v.alpha) filters\(l.filters?.count ?? 0)"
        }
        var v: UIView? = view; var n = 0
        while let c = v, n < 12 {
            lines.append(desc(c, "L\(n)"))
            if n > 0 { for s in c.subviews { lines.append("    " + desc(s, "sub")) } }
            v = c.superview; n += 1
        }
        let t = lines.joined(separator: "\n") + "\n\n"
        if let h = FileHandle(forWritingAtPath: "/tmp/nqshot_tree.txt") { h.seekToEndOfFile(); h.write(t.data(using: .utf8)!); h.closeFile() }
        else { FileManager.default.createFile(atPath: "/tmp/nqshot_tree.txt", contents: t.data(using: .utf8)) }
    }
    private var dumped = 0
    #endif
    private func updateTopCorners() {
        guard isViewLoaded else { return }
        guard !isPad else { return }
        applyTopCorners()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        life("已排版 viewDidLayoutSubviews")
        if minimal { return }
        updateTopCorners()             // build-74 頂圓角
        layoutSkinTopBand()            // build-75/76：皮膚頂部漸變只 iPhone 豎屏（同五筆）
        if photoFrost != nil { updatePhotoFrost() }      // 2026-12-07 整圖皮膚：磨砂跟着按鍵位置走
        // 2026-12-06 啟動記錄：出現 / 收起轉場中根視圖大小每變一次記一條（系統給的過渡高度）；build-79 起 15 秒內每次都記（life）
        if presenting, abs(view.bounds.height - logLastH) > 0.5 || abs(view.bounds.width - logLastW) > 0.5 {
            logLastH = view.bounds.height; logLastW = view.bounds.width
            StartupLog.mark("排版 實例#\(logSeq) 根 \(Int(logLastW))×\(Int(logLastH)) 要\(Int(targetHeight())) 窗口\(view.window == nil ? "無" : "有")")
        }
        #if NQ_DIAG
        HeightDiag.appearMark("排版", view.bounds.height, want: layoutMetrics().total)
        #endif
        checkHeight(fix: false)        // build-79：只記錄（校正只在 已出現+0.5 秒 / 設定停手 / 轉屏 / 尺寸類變化 時排）
        checkTouchOwner()
    }

    /// build-17 自檢：按鍵區中間幾點的觸摸必須落到現在顯示的那套鍵（26 鍵或九宮格），不能落到藏着的那套。
    /// 落錯了：記到 NqDiag.check（關於頁顯示），並把藏着的那套關掉交互。DEBUG 下直接斷言。
    private func checkTouchOwner() {
        guard !uiReleased else { return }            // build-47
        NqDiag.frames = "26鍵 \(keys.frameSummary) 九宮格 \(t9View.frameSummary) 區 \(Int(keys.frame.width))×\(Int(keys.frame.height))"
        guard keys.frame.height > 0, settingsPanel == nil, symPanel == nil, emojiPanel == nil,
              phrasePanel == nil, colorPanel == nil, grid == nil else { return }
        let shown: UIView = useT9 ? t9View : keys
        let hidden: UIView = useT9 ? keys : t9View
        let f = keys.frame
        for p in [CGPoint(x: f.midX, y: f.minY + f.height * 0.2), CGPoint(x: f.maxX - 8, y: f.minY + f.height * 0.6),
                  CGPoint(x: f.minX + 8, y: f.maxY - 8)] {
            guard let v = content.hitTest(p, with: nil) else { continue }
            if v === hidden || v.isDescendant(of: hidden) {
                NqDiag.check = "自檢：觸摸被藏着的\(useT9 ? "26鍵" : "九宮格")擋住，已修正"
                hidden.isUserInteractionEnabled = false
                assertionFailure("hidden layout receives touches")
                return
            }
            if !(v === shown || v.isDescendant(of: shown)) {
                NqDiag.check = "自檢：觸摸落到 \(String(describing: type(of: v)))"
                return
            }
        }
        NqDiag.check = "自檢正常"
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        life("將轉場 viewWillTransition 到 \(Int(size.width))×\(Int(size.height))", force: true)
        if minimal { return }
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            guard let self else { return }
            // build-19；2026-12-07（同五笔）：設定開着時轉屏 = 新方向的上限
            if self.settingsPanel != nil { self.settingsExtra = self.settingsMaxExtra() } else { self.settingsExtra = 0 }
            self.failStreak = 0
            self.updateHeight()
            self.view.setNeedsLayout()
            self.checkHeight()
        }
    }

    /// build-40：iPad 鍵寬上限 80 只用於豎屏。橫屏（如 iPad mini 6 寬 1133）不封頂時鍵寬約 97，封到 80 後整排居中，
    /// 左右各空出約一個鍵寬；橫屏改為不封頂、鋪滿全寬。iPhone 不封頂（不變），iPad 豎屏仍 80（不變）。
    private func applyKeyWidthCap() {
        guard let keys = _keys else { return }       // build-47：界面已釋放時不建
        let cap: CGFloat = (isPad && !isLandscape) ? 80 : .greatestFiniteMagnitude
        if keys.maxUnitWidth != cap { keys.maxUnitWidth = cap; keys.setNeedsLayout() }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        life("將排版 viewWillLayoutSubviews")
        if minimal { return }
        // build-79：這裏不再 updateHeight()（排版回調裏不改根高度；常數由 updateViewConstraints / 將出現 / 轉屏 / 設定面板改）
        // build-47 兜底：界面已釋放、卻沒走“將出現”就在窗口上排版（正常不會走到）→ 這次排版前按當前狀態同步重建。
        // 只對最近一次出現的控制器做（舊控制器的視圖萬一還掛在隱藏的窗口上排版，不去重建它，免得界面又積起來）
        if uiReleased && view.window != nil && appearSeq == Self.appearCounter && appearSeq > 0 {
            rebuildUIIfReleased("排版時界面不在（未走將出現）")
            refresh()
        }
        applyKeyWidthCap()     // build-40：橫豎屏切換時跟着改
        let m = layoutMetrics()
        let w = view.bounds.width
        // build-12：容器的高度永遠是 m.total（約束決定），所以這裏所有 frame 都只用常數算，
        // 不讀 view.bounds.height —— 子視圖的大小不會隨系統給的高度變化，也就不可能把高度“養”大。
        // 從下往上排：按鍵區貼容器底邊，容器貼根視圖底邊。
        let H = m.total
        let place = {
            // build-24：容器 frame 用常數算（根視圖比要的矮時貼頂、比要的高時貼底，見 FirstFrame.contentFrame）
            let cf = FirstFrame.contentFrame(rootHeight: self.view.bounds.height, wanted: H)
            self.content.frame = CGRect(x: 0, y: cf.y, width: w, height: cf.height)
            guard !self.uiReleased else { return }       // build-47：界面已釋放：只擺容器
            self.editStrip?.frame = CGRect(x: 0, y: m.stripY, width: w, height: m.strip)
            self.bar.frame = CGRect(x: 0, y: m.barY, width: w, height: m.bar)
            self.bar.topInset = m.barInset      // build-42：iPad 候選欄 85；build-43：上面一行 41（編碼 + 按鈕），候選行 44 貼底
            let kf = CGRect(x: 0, y: m.keysY, width: w, height: m.keys)
            // build-29（用户 2026-10-24）：123 頁頂上不留候選欄的空條，按鍵往上佔滿（總高不變）
            // 2026-12-10：有計算結果候選時不讓（否則「23*4=」的結果看不到），結果沒了再讓
            let cover = self.page == 3 && !self.useT9 && !self.calcCand && !self.numBarSticky
            self.bar.isHidden = cover
            // build-42：iPad 候選欄頂上空的 35 不給按鍵（按鍵只往上佔到候選內容區頂，避開系統快捷欄錯壓的那段）
            self.keys.frame = cover ? CGRect(x: 0, y: m.barY + m.barInset, width: w, height: m.barContent + m.keys) : kf
            self.t9View.frame = kf
            // 面板都蓋在按鍵區上（同一塊地方），不額外佔高度，超出部分裁掉
            for p in [self.grid as UIView?, self.symPanel, self.emojiPanel, self.phrasePanel, self.colorPanel] {
                p?.frame = kf
                p?.clipsToBounds = true
            }
            self.symPanel?.frame = self.symPanelFrame       // build-29：符號面板連候選欄那一條也占上（總高不變）
            // build-19：設定面板蓋住整個容器（含跟手長高的部分）
            self.settingsPanel?.frame = CGRect(x: 0, y: 0, width: w, height: H)
            self.settingsPanel?.clipsToBounds = true
        }
        // build-24：出現過程中（loadView → viewDidAppear）排版一步到位，不跟着宿主的動畫走、不要隱式動畫
        if firstFrameGuard {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            UIView.performWithoutAnimation(place)
            CATransaction.commit()
        } else {
            place()
        }
    }

    // MARK: 裝了新版本後舊進程還在跑（build-7）
    @objc private func hostWillEnterForeground() { exitIfStale() }

    /// 正在運行的程式的 build 號和磁盤上 Info.plist 裏的不一樣 = 這是舊進程：退出，iOS 會用新程式重新啟動鍵盤
    ///
    /// build-26：App Store 版（編譯條件 NQ_APPSTORE）整段不編進去，絕不調用 exit()。
    ///   原因：蘋果技術說明 QA1561 要求程式不要自己 exit()（審核時看起來就是崩潰）；而且 App Store / TestFlight 更新時系統會結束這個 App 的
    ///   舊擴展進程，不存在“裝了新版還跑舊進程”（那是 TrollStore 覆蓋安裝才有的）。沒有和“進程重啟”等價的安全做法
    ///   （已載入的代碼換不掉），所以 App Store 版不需要也不做任何替代。TrollStore 版行為不變。
    private func exitIfStale() {
        #if !NQ_APPSTORE
        guard BuildCheck.isStale() else { return }
        learn.save(sync: true)          // build-22：馬上 exit(0)，這裏必須同步寫完
        PassiveDiag.willExit("裝了新版本，舊進程自己退出")
        exit(0)
        #endif
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        life("textDidChange")           // build-79：只記時間和幾何，不記內容
        if minimal { return }
        openProxy("textDidChange")
        // 2026-12-06：防重入（宿主在我們刷新時同步改文字 / 清空搜索框，會在這裏面再進來一次）
        guard !inTextDidChange else { return }
        inTextDidChange = true
        defer { inTextDidChange = false }
        #if NQ_DIAG
        PassiveDiag.event("textDidChange 類型\(pxKeyboardType()?.rawValue ?? -1)")
        CommitDiag.add("textDidChange 游標前「\(CommitDiag.tail(pxBefore()))」" + (composing ? " 碼「\(engine.code)」" : ""))   // build-45
        #endif
        // build-23：宿主改了光標前文字（按了宿主的發送、宿主清空輸入框、點了別處）而我們還留着編碼 / 候選 / 聯想
        // → 清掉（不關面板）。自己上屏 / 刪字造成的變化不算（acceptedBefore 裏有上屏前後的文字）。
        let now = pxBefore() ?? ""
        let busy = composing || !assocList.isEmpty || pinQuestion
        if busy && phraseEdit == nil && KeepRule.hostChanged(accepted: acceptedBefore, now: now) {
            #if NQ_DIAG
            PassiveDiag.cleared("宿主改了游標前文字（發送 / 清空 / 點了別處）· 之前「\(acceptedBefore.last?.suffix(6) ?? "")」現在「\(now.suffix(6))」· " + diagState())
            #endif
            resetComposition(closePanels: false)
            refresh()
        }
        acceptedBefore = [now]
        if let b = pxBefore() { calcTail.set(b) }        // 2026-12-10：讀得到就按宿主的實際文字重設
        if Self.lastField?.owner == ownerID { Self.lastField?.before = now; Self.lastField?.at = Date() }
        if engine.isComposing { saveCodeSnapshot() }     // build-46：宿主同步了光標前文字，存檔裏的文字跟着更新
        updateReturnKey()
        // build-13：英文狀態光標被挪了（點了別處）也要重新算單詞補全
        if !chinese && !composing && phraseEdit == nil { refresh() }
        let dark = pxAppearance() == .dark || traitCollection.userInterfaceStyle == .dark
        if Settings.shared.skin == 0 && (theme.background == Theme.classicDark.background) != dark { applyTheme() }
        else if let v = theme.variantDark, v != dark { applyTheme() }      // 2026-12-13 彩虹 / 極光幻彩也跟隨系統深淺色
        else if !SkinCatalog.normalized(NqPrefs.skinPack).isEmpty && skinDark != dark { applyTheme() }      // 1.0.1 皮膚分深淺兩版
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        life("外觀變化 traitCollectionDidChange")
        if minimal { return }
        // build-23：重新出現時系統也會調這裏（掛到窗口上），外觀（深 / 淺色）沒變就不重新上色、不重排
        if previous?.userInterfaceStyle != traitCollection.userInterfaceStyle { applyTheme() }
        #if NQ_DIAG
        HeightDiag.appearMark("外觀變化", view.bounds.height, want: layoutMetrics().total)
        #endif
        if previous?.verticalSizeClass != traitCollection.verticalSizeClass
            || previous?.horizontalSizeClass != traitCollection.horizontalSizeClass {
            failStreak = 0
            DispatchQueue.main.async { [weak self] in self?.checkHeight() }
        } else if isPad {
            // build-40：iPad 外觀變化（系統頂欄換樣子時常伴隨）也查一次高度，不對就重新激活
            DispatchQueue.main.async { [weak self] in self?.checkHeight() }
        }
    }

    // MARK: theme / layout
    /// build-68（用户 2026-11-30，同五筆 585751d）：符號面板跟皮膚走——功能鍵（返回/123/刪除/分類）用皮膚功能鍵色，符號格用字母鍵色，底色用皮膚純色底；無皮膚 = 原主題
    private var symTheme: Theme {
        let dark = pxAppearance() == .dark || traitCollection.userInterfaceStyle == .dark
        guard let look = SkinStore.shared.look(dark: dark, scale: traitCollection.displayScale > 0 ? traitCollection.displayScale : 3) else { return theme }
        var t = look.keyTheme(theme)
        if let c = look.keyboardColor { t.background = c }
        return t
    }
    private func applyTheme(refreshing: Bool = true) {
        let dark = pxAppearance() == .dark || traitCollection.userInterfaceStyle == .dark
        theme = Theme.current(dark: dark)
        skinDark = dark
        inputView?.backgroundColor = theme.background
        guard !uiReleased else { return }            // build-47：界面已释放：只记下主题，重建时（buildUI）再上色
        // 1.0.1 皮膚（SkinStore）：look == nil（預設「無」）時和原來完全一樣，不多建視圖
        let look = SkinStore.shared.look(dark: dark, scale: traitCollection.displayScale > 0 ? traitCollection.displayScale : 3)
        // 2026-12-13 彩色主題（彩虹 / 極光幻彩）+ 皮膚：皮膚優先、不疊加——以經典爲底再套皮膚（同主程序預覽）
        if look != nil, ColorThemes.isColorStyle(Settings.shared.skin) {
            theme = dark ? .classicDark : .classic
            inputView?.backgroundColor = theme.background
        }
        // 2026-12-07 整圖皮膚：候選欄底色換成和字母鍵同色、更透一些的磨砂條，露出整張圖；字色跟深淺模式
        if look?.photo != nil {
            let a = CGFloat(PhotoSkin.keyAlpha) * 0.55
            theme.bar = dark ? UIColor(white: 0.16, alpha: a) : UIColor(white: 1, alpha: a)
            theme.candText = dark ? .white : .black
            theme.hint = dark ? UIColor(white: 1, alpha: 0.7) : UIColor(white: 0, alpha: 0.6)
        }
        photoActive = look?.photo != nil
        bar.apply(theme: theme)
        let keyTheme = look?.keyTheme(theme) ?? theme
        keys.theme = keyTheme
        t9View.theme = keyTheme
        t9View.skin = T9View.Skin(letter: look?.letterTile, fn: look?.funcTile, pressed: look?.pressedKey,
                                  space: look?.spaceKey, ret: look?.returnKey, spaceFill: look?.spaceFill,
                                  spaceArt: look?.spaceArt ?? 0...1, flowers: look?.t9Flowers ?? [:])
        KeyCap.hideNameOnArt = look?.spaceHideName ?? false     // build-60 二改：先於下面幾項（它們變了會重排按鍵）
        keys.skinSpace = look?.spaceKey
        keys.skinReturn = look?.returnKey
        keys.skinLetter = look?.letterTile
        keys.skinFunc = look?.funcTile
        keys.skinPressed = look?.pressedKey
        keys.skinSpaceFill = look?.spaceFill
        keys.skinSpaceArt = look?.spaceArt ?? 0...1
        keys.skinLetterKeys = look?.letterKeys ?? [:]      // build-59：每鍵圖（木棉）；九宮格不用
        bar.setSkin(background: look?.candBarBg)
        applySkinBackground(look?.photo?.background ?? look?.keyboardBg, color: look?.keyboardColor, aspectFill: look?.photo != nil)
        applyPhotoFrost(look?.photo?.frost)
        applySkinTopBand(dark: dark, look: look)
        updateTopCorners()  // build-75：有無皮膚會改頂圓角，重算一次
        symPanel?.apply(theme: symTheme)
        emojiPanel?.apply(theme: theme)
        phrasePanel?.reload(theme: theme)
        colorPanel?.apply(theme: theme)
        if refreshing { refresh() }
    }

    /// 1.0.1 皮膚：鍵盤整體背景圖墊在 content 最底層（不收觸摸）；nil = 移除
    private var skinBg: UIImageView?
    private var skinDark = false        // 皮膚用的是哪一版（深 / 淺），外觀變了才重貼
    /// build-60：沒有背景圖但有 keyboardColor（木棉）= 純色底，不讀圖
    private func applySkinBackground(_ img: UIImage?, color: UIColor? = nil, aspectFill: Bool = false) {
        guard img != nil || color != nil else { skinBg?.removeFromSuperview(); skinBg = nil; return }
        let v = skinBg ?? UIImageView()
        v.image = img
        v.backgroundColor = img == nil ? color : nil
        // 2026-12-07 整圖皮膚：等比鋪滿、居中裁切。2026-12-10 獨立數字行開着（鍵盤高出一行）：普通皮膚的背景圖也改等比鋪滿、居中裁切，不再拉伸變形
        v.contentMode = (aspectFill || KeyboardGeometry.numberRow) ? .scaleAspectFill : .scaleToFill
        v.clipsToBounds = true
        v.isUserInteractionEnabled = false
        v.frame = content.bounds
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if v.superview !== content { content.insertSubview(v, at: 0) }
        skinBg = v
    }

    // MARK: 2026-12-07 整圖皮膚：磨砂
    /// 現在用的是整圖皮膚（回車鍵一直用強調色）
    private var photoActive = false
    /// 模糊版整圖，鋪在背景圖上面、按鍵下面，用按鍵（和候選欄）的形狀裁出來 = 鍵面磨砂；鍵面半透明色再蓋在上面。
    /// 和背景圖同大小、同樣等比鋪滿，所以模糊的內容正好對上鍵下面那塊圖。nil = 沒有整圖皮膚或模糊為 0
    private var photoFrost: UIImageView?
    private func applyPhotoFrost(_ img: UIImage?) {
        guard let img, let bg = skinBg else { photoFrost?.removeFromSuperview(); photoFrost = nil; keys.onLayout = nil; t9View.onLayout = nil; return }
        let v = photoFrost ?? UIImageView()
        v.image = img
        v.contentMode = .scaleAspectFill
        v.clipsToBounds = true
        v.isUserInteractionEnabled = false
        v.frame = bg.frame
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if v.superview !== content { content.insertSubview(v, aboveSubview: bg) }
        if v.layer.mask == nil { v.layer.mask = CAShapeLayer() }
        photoFrost = v
        keys.onLayout = { [weak self] in self?.updatePhotoFrost() }
        t9View.onLayout = { [weak self] in self?.updatePhotoFrost() }
        updatePhotoFrost()
    }
    /// 重畫磨砂的形狀：看得見的那一套按鍵（26 鍵或九宮格）的每個鍵 + 候選欄
    private func updatePhotoFrost() {
        guard let v = photoFrost, let m = v.layer.mask as? CAShapeLayer, !uiReleased else { return }
        if let bg = skinBg, v.frame != bg.frame { v.frame = bg.frame }
        let path = UIBezierPath()
        func add(_ r: CGRect, _ radius: CGFloat) {
            guard r.width > 1, r.height > 1 else { return }
            path.append(UIBezierPath(roundedRect: r, cornerRadius: radius))
        }
        if let b = _bar, !b.isHidden, b.superview != nil { add(b.convert(b.bounds, to: v), 0) }
        let t9On = useT9 && t9View.superview != nil && !t9View.isHidden && (keys.superview == nil || keys.isHidden ||
                    (content.subviews.firstIndex(of: t9View) ?? 0) > (content.subviews.firstIndex(of: keys) ?? 0))
        let rects = t9On ? t9View.frostRects(in: v) : keys.frostRects(in: v)
        rects.forEach { add($0.rect, $0.radius) }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        m.frame = v.bounds
        m.path = path.cgPath
        CATransaction.commit()
    }

    /// 2026-12-10：無痕模式時空格鍵上帶「無痕」（看得見的提示）
    private func spaceLabel() -> String {
        let base = spaceLabelBase()
        guard noTrace else { return base }
        return base == "空格" ? "無痕" : "無痕 · " + base
    }
    private func spaceLabelBase() -> String {
        if page == 3 { return "空格" }
        // build-35：98 碼表時空格上顯示「念青五筆98」
        // build-44：一號 / 二號詞庫時顯示「一號詞庫」「二號詞庫」
        let name = NqTable.isSlot(engine.table) ? NqTable.label(engine.table) : NqEdition.name(engine.edition)
        guard chinese else { return "空格" }
        if engine.phonetic != 0 { return NqTable.label(engine.phonetic) }     // 念青倉頡：注音 / 粵拼（26 鍵、九宮格都是）
        let py = pinyin != nil
        // build-49：碼表選臨時拼音：26 鍵一直顯示「臨時拼音」（打字時不變，不多重排）；九宮格顯示倉頡名
        if engine.pinyinTable && (py || !useT9) { return NqTable.label(NqTable.pinyin) }
        return py ? "拼音" : name
    }

    /// build-28：標點頁長按用的 中文標點 → 對應的英文標點
    static let punctPairs: [String: String] = [
        "，": ",", "。": ".", "？": "?", "！": "!", "：": ":", "；": ";", "（": "(", "）": ")",
        "「": "\"", "」": "\"", "『": "'", "』": "'", "“": "\"", "”": "\"", "‘": "'", "’": "'", "、": "\\", "～": "~", "—": "_", "－": "-",
        "／": "/", "＠": "@", "…": "...", "《": "<", "》": ">", "【": "[", "】": "]", "·": "`",
    ]
    /// 英文標點 → 中文標點（一對多的取常用的那個：" → “，' → ‘）
    static let punctPairsBack: [String: String] = [
        ",": "，", ".": "。", "?": "？", "!": "！", ":": "：", ";": "；", "(": "（", ")": "）",
        "\"": "「", "'": "『", "\\": "、", "~": "～", "_": "—", "-": "－", "/": "／", "@": "＠",
        "<": "《", ">": "》", "[": "【", "]": "】", "`": "·",
    ]

    private func rebuildKeys() {
        guard !uiReleased else { return }            // build-47：界面已釋放：重建時 buildUI 會整排建
        var rows: [[Key]]
        let globe = pxNeedsGlobe()
        func ch(_ s: String) -> Key { Key(kind: .char(s), label: s) }
        let back = Key(kind: .backspace, label: "", width: 1.4)
        let ret = Key(kind: .ret, label: returnLabel(), width: 2)
        let globeKey = Key(kind: .globe, label: "", width: 1.1)
        keys.padStagger = false
        keys.padBottom = false
        keys.numSides = false
        keys.nativeLetters = false       // 2026-12-12：只有字母页（下面）走原生几何
        switch page {
        case 3 where !isPad:
            // build-48（用户 2026-11-05 草案三改）：iPhone 數字頁。五列等寬（各 2 個字母鍵寬），數字三列居中：
            //   左列獨立五鍵 + - * / 返回（每鍵約 4/5 行高，和右邊四行同頂同底）；
            //   中間 123 / 456 / 789 / 空格 0 .（半角）；右列 退格 / % / 符 / 回車。
            //   有地球鍵時，地球鍵與「返回」左右各佔一半。具體位置由 KeyboardView.layoutNumSides 排；
            //   rows 只是給它的鍵（第 4 行 = 左列第五鍵 返回（+ 地球））。
            // 數字頁是英文數字狀態，長按全用英文 / 半角：. → , : ; ? !；- → _；+ → ±；* → ×；/ → ÷；% → ‰ @。
            // iPad 不變（見下面 case 3）。
            func d(_ s: String) -> Key { Key(kind: .char(s), label: s, width: 2) }
            func sk(_ s: String, _ alts: [String]) -> Key {
                var k = Key(kind: .char(s), label: s, width: 2); k.alts = [s] + alts; return k
            }
            let left = [sk("+", ["±"]), sk("-", ["_"]), sk("*", ["×"]), sk("/", ["÷"])]
            var r4: [Key] = [Key(kind: .page(0), label: "返回", width: 2)]
            if globe { r4.append(Key(kind: .globe, label: "", width: 2)) }
            let r0: [Key] = [left[0]] + ["1", "2", "3"].map(d) + [Key(kind: .backspace, label: "", width: 2)]
            let r1: [Key] = [left[1]] + ["4", "5", "6"].map(d) + [sk("%", ["‰", "@"])]
            let r2: [Key] = [left[2]] + ["7", "8", "9"].map(d) + [Key(kind: .symPanel, label: "符", width: 2)]
            let r3: [Key] = [left[3], Key(kind: .space, label: spaceLabel(), width: 2), d("0"), sk(".", [",", ":", ";", "?", "!"]),
                             Key(kind: .ret, label: returnLabel(), width: 2)]
            rows = [r0, r1, r2, r3, r4]
            keys.numSides = true
        case 3:
            // build-48：以下為 iPad 數字頁（build-29 起的排法，不變）
            // 九宮格數字：左邊兩列常用數字符號，中間 3×3 + 0，右邊 刪除 / 符號 / 空格 / 回車
            func d(_ s: String) -> Key { Key(kind: .char(s), label: s, width: 2) }
            func p(_ s: String, _ alts: [String] = []) -> Key {
                var k = Key(kind: .char(s), label: s, width: 1); k.alts = alts; return k
            }
            var comma = Key(kind: .char(","), label: ",", width: 2); comma.alts = ["，", "、", "；", ";"]   // build-12：去掉和鍵本身相同的 ,
            var dot = Key(kind: .char("."), label: ".", width: 2); dot.alts = ["。", "…", ":", "："]   // build-12：去掉和鍵本身相同的 .
            // build-29（用户 2026-10-24）：右列 退格 / 符 / 空格 / 回車，去掉擠在一起的「#+=」（符 › 更多 裏都有）；
            // 左下「返回」拆成「中」「英」：直接回字母鍵盤並定好中英狀態
            var row4: [Key] = globe ? [Key(kind: .langSet(true), label: "中", width: 0.7), Key(kind: .langSet(false), label: "英", width: 0.7),
                                       Key(kind: .globe, label: "", width: 0.6)]
                                    : [Key(kind: .langSet(true), label: "中", width: 1), Key(kind: .langSet(false), label: "英", width: 1)]
            row4 += [comma, d("0"), dot, Key(kind: .ret, label: returnLabel(), width: 2)]
            rows = [[p("+", ["+", "±"]), p("-", ["-", "—", "_"])] + ["1", "2", "3"].map(d) + [Key(kind: .backspace, label: "", width: 2)],
                    [p("@"), p("%", ["%", "‰"])] + ["4", "5", "6"].map(d)
                        + [Key(kind: .symPanel, label: "符", width: 2)],
                    [p("*", ["*", "×"]), p("/", ["/", "÷"])] + ["7", "8", "9"].map(d)
                        + [Key(kind: .space, label: spaceLabel(), width: 2)],
                    row4]
        case 4:
            // build-28（用户 2026-10-24，參考百度五筆）：「符」先進這一頁——第一排數字，下面兩排常用標點；
            // 標點鍵長按出同一個標點的中文 / 英文兩種寫法（預設選中鍵上的那個）；「更多」進完整符號面板（分類豎排）。
            // 底行：返回 / 表情 / 123 / 中英（build-29：直接回中文字母鍵盤）/ 空格 / 發送；退格在第三排右邊。
            let zh = symChinese
            func sp(_ s: String) -> Key {
                var k = Key(kind: .char(s), label: s)
                let pair = Self.punctPairs[s] ?? Self.punctPairsBack[s]
                if let o = pair, o != s {
                    let zhForm = Self.punctPairs[s] != nil ? s : o, enForm = Self.punctPairs[s] != nil ? o : s
                    k.alts = [zhForm, enForm]
                    k.altDefault = k.alts.firstIndex(of: s) ?? 0
                }
                return k
            }
            let r2 = zh ? "- / ： ； （ ） — @ 「 」" : "- / : ; ( ) _ @ \" '"
            let r3 = zh ? "… ～ 、 ？ ！ ， 。" : "… ~ \\ ? ! , ."
            let r3keys = r3.split(separator: " ").map(String.init)
            let side: CGFloat = 1.4
            let midW = (10 - side * 2) / CGFloat(r3keys.count)
            let digits: [Key] = "1234567890".map { ch(String($0)) }
            let row2: [Key] = r2.split(separator: " ").map { sp(String($0)) }
            var row3: [Key] = [Key(kind: .moreSymbols, label: "更多", width: side)]
            for t in r3keys { var k = sp(t); k.width = midW; row3.append(k) }
            row3.append(back)
            rows = [digits, row2, row3]
            let fn: CGFloat = 1.2
            // build-30（用户 2026-10-24）：去掉左下「返回」——和「中英」鍵重複（中英鍵直接回字母鍵盤），空出的寬度給空格
            var bottom = [Key(kind: .emojiPanel, label: "😊", width: fn),
                          Key(kind: .page(3), label: "123", width: fn)]
            if globe { bottom.append(globeKey) }
            bottom.append(Key(kind: .lang, label: zh ? "中" : "英", width: fn))
            let used = bottom.reduce(0) { $0 + $1.width } + ret.width
            bottom.append(Key(kind: .space, label: spaceLabel(), width: 10 - used))
            bottom.append(ret)
            rows.append(bottom)
        case 1, 2:
            // build-18：「#+=」頁按 iOS 系統鍵盤的第二頁符號重做（用户 2026-10-20）。
            // 原來九宮格數字的「#+=」進的是一個又帶一排數字的 10 列符號頁（第 1 頁），第三排左鍵又叫「#+=」、
            // 再進第 2 頁，第 2 頁同一個鍵卻叫「123」回第 1 頁；底行還有「123」回九宮格數字——三套數字 / 符號頁互跳、
            // 數字重複、同一個位置的鍵名字和去向都不一致。現在只留一頁：
            //   第一排 [ ] { } # % ^ * + =，第二排 _ \ | ~ < > € £ ¥ •，第三排「123」（回九宮格數字）. , ? ! ' ⌫；
            //   中文狀態用全角：【 】 ｛ ｝ # % ^ * + = / _ — \ | ～ 《 》 ￥ & · / … ， 、 ？ ！ ‘（照系統中文鍵盤）。
            // 鍵的樣式、高度和字母頁相同（同一個 KeyboardView）。第 1 頁不再使用（.page(1) 也到這一頁）。
            let zh = chinese
            let r1 = zh ? "【 】 ｛ ｝ # % ^ * + =" : "[ ] { } # % ^ * + ="
            let r2 = zh ? "_ — \\ | ～ 《 》 ￥ & ·" : "_ \\ | ~ < > € £ ¥ •"
            let r3 = zh ? "… ， 、 ？ ！ 『" : ". , ? ! '"
            let r3keys = r3.split(separator: " ").map(String.init)
            let side: CGFloat = 1.4
            let midW = (10 - side * 2) / CGFloat(r3keys.count)
            rows = [r1.split(separator: " ").map { ch(String($0)) },
                    r2.split(separator: " ").map { ch(String($0)) },
                    [Key(kind: .page(3), label: "123", width: side)]
                        + r3keys.map { Key(kind: .char($0), label: $0, width: midW) } + [back]]
            var bottom = [Key(kind: .page(0), label: "返回", width: 1.3),
                          Key(kind: .symPanel, label: "符", width: 1.2),
                          Key(kind: .emojiPanel, label: "😊", width: 1.2)]       // build-13：副佈局直接到表情
            if globe { bottom.append(globeKey) }
            let used = bottom.reduce(0) { $0 + $1.width } + ret.width
            bottom.append(Key(kind: .space, label: spaceLabel(), width: 10 - used))
            bottom.append(ret)
            rows.append(bottom)
        default:
            let up = shift != .off
            let zh = chinese
            let face = Settings.shared.cjFace
            let zhUp = zh && (face == 0 ? Settings.shared.zhUpper : face == 1)   // 2026-12-03：鍵面選大寫 / 小寫字母時按選的顯示     // build-54：中文時字母顯示大寫（開關，預設開）
            func L(_ s: String, _ alts: String) -> [Key] {
                let a = alts.split(separator: " ").map(String.init)
                return s.split(separator: " ").enumerated().map { i, c in
                    let t = up ? c.uppercased() : String(c)
                    var k = Key(kind: .char(t), label: (up || zhUp) ? c.uppercased() : String(c))
                    // 念青倉頡：中文、未按 Shift 時鍵帽顯示字根，右下角可選顯示小寫字母
                    if zh && !up, face == 0, engine.phonetic != NqTable.jyut, let r = NqCj.radicals[String(c)] {   // 粵拼：鍵帽照常顯示字母
                        k.label = r
                        if Settings.shared.cjLatin { k.sub = String(c) }
                    }
                    k.alt = i < a.count ? a[i] : nil
                    k.alts = Self.longPressChoices(letter: String(c), alt: k.alt, chinese: zh, upper: up)
                    return k
                }
            }
            // build-31（用户 2026-10-29）：iPad 中文字母頁改成斜排——Q 左頂格，A 退半格，Z 再退半格（M 落在 J、K 之間）；
            // 「、」放第一排最右，「。」放第二排最右，「，」放 M 右邊一格（點按 / 上劃 / 長按同 iPhone 的快捷標點鍵），退格佔後兩格；
            // 底行 中英 /（地球）/ 123 | 空格（居中）| 符 / 回車。具體位置由 KeyboardView.layoutPadStagger 排。
            // build-35（用户 2026-10-31）：取消斜排和「、」「。」鍵，見下面 padZh；底行由 KeyboardView.layoutPadBottom 排（中英文一樣）。
            let padZh = isPad && zh
            func punctKey() -> Key {
                // build-14/15/18/19：「，。」鍵：點按 / 上劃 / 長按一排 / 預設選中 都來自設定「自定義快捷標點鍵位」（PunctKey.swift）
                let pk = PunctKeyStore.load()
                var cp = Key(kind: .punct(Self.punctKind(pk.tap)), label: pk.keyLabel)
                cp.alt = pk.up
                cp.alts = pk.long
                cp.altDefault = pk.longDefaultIndex
                return cp
            }
            let row1 = L("q w e r t y u i o p", "1 2 3 4 5 6 7 8 9 0")
            let row2 = L("a s d f g h j k l", zh ? "！ @ # ￥ % & * （ ）" : "! @ # $ % & * ( )")
            // build-69（用户 2026-11-30）：沒有地球鍵的 iPhone（全螢幕）第三排左邊改放「符」（中英文一樣，切換不挪位置），
            // 中文去掉上檔（大寫靠長按字母）；英文上檔挪到底行空格右邊，頂替「/」（「/」併進「.」的長按）。
            // 底行 123 / 中英 各 1.25 → 空格左沿對齊 X 左沿；中文空格到 N 右沿（正中，同系統鍵盤），英文到 B 右沿。
            // 繁體：注音大千四排另排（不用 row3），底行保留「符」（見下 zhuyinPad）
            // 2026-12-06（用户）：「，」「空格」「。」分開三鍵時，「符」收進「，」長按（最左），第三排左邊換回上檔鍵（像 Gboard）
            let splitPunct = zh && !isPad && !globe && Settings.shared.isOn(option("splitPunct")) && engine.phonetic != NqTable.zhuyin && !zzZhuyin
            let symRow = !isPad && !globe && !splitPunct
            var row3: [Key] = [symRow ? Key(kind: .symPanel, label: "符", width: 1.2) : Key(kind: .shift, label: "", width: 1.2)]
                + L("z x c v b n m", zh ? "- ： ； 「 」 、 ？" : "- : ; \" ' / ?")
            if padZh {
                // build-35（用户 2026-10-31）：iPad 中文字母頁改成和英文一樣的疏朗排法（不再斜排），去掉第一、二排右邊的「、」「。」；
                // M 右邊是「，」快捷標點鍵，點按 / 上劃 / 長按一排和 iPhone 完全一樣（長按裏有 。、 等）。
                row3.append(punctKey())
            }
            if padZh {
                // build-35：多了「，」鍵，退格讓出寬度（1.4 → 0.8），第三排總寬和第一排一樣，字母鍵大小和英文狀態相同
                var b = back; b.width = 0.8
                row3.append(b)
            } else {
                row3.append(back)
            }
            // build-14：shift 和底行 123 一樣寬（1.2），在 KeyboardView 裏貼最左排，和 Z 之間留空隙（參考百度）
            rows = [row1, row2, row3]
            // 念青倉頡：注音 = 標準大千四排（含數字排），鍵值是大千鍵位的 ASCII（Phonetic.swift），鍵帽是注音符號 / 聲調；沒有 Shift
            let zhuyinPad = zh && (engine.phonetic == NqTable.zhuyin || zzZhuyin)
            if zhuyinPad {
                func Z(_ ks: String) -> [Key] {
                    ks.map { c in Key(kind: .char(String(c)), label: Phonetic.zySymbol[c].map { String($0) } ?? (Phonetic.zyToneMark[c] ?? String(c))) }
                }
                var zb = back; zb.width = 1
                rows = [Z("1234567890-"), Z("qwertyuiop"), Z("asdfghjkl;"), Z("zxcvbnm,./") + [zb]]
            }
            let W: CGFloat = zhuyinPad ? 11 : 10
            // 2026-12-10（用户）：獨立數字行——26 個字母鍵上面一行 1～0（iPhone / iPad、中英文；九宮格、數字頁、注音大千排不加）。
            // 鍵盤高度在 KeyboardGeometry 裏多算一行（行高不變）；點按直接上屏數字（打着編碼時先上屏，同數字頁），見 handle
            // 2026-12-13（用户）：注音大千排不加（大千第一排就是 1～0 位置的注音鍵；numberRow 也已按 wantsNumberRow 關掉，這裏再擋一次）
            if KeyboardGeometry.numberRow && !zhuyinPad {
                rows.insert("1234567890".map { c -> Key in
                    var k = Key(kind: .char(String(c)), label: String(c)); k.numRow = true; return k
                }, at: 0)
            }
            keys.padStagger = false      // build-35：不再斜排（layoutPadStagger 保留不用）
            keys.padBottom = isPad
            keys.nativeLetters = !isPad  // 2026-12-12（用户）：iPhone 竖屏字母区按原生几何（NativeGeometry.swift；横屏 / Duo 内屏在 KeyboardView 里判断后不走）
            // build-14：符 / 123 / 中（英）一樣寬 = 原來的 123（1.2）；空格左邊的逗號鍵去掉，空出的寬度給空格
            // build-28（用户 2026-10-24）：中、英文狀態底行左邊順序一樣：符 / 123 /（地球）/ 中英，切換時不挪位置；
            // 中英鍵畫成「中英」兩個字，現在的那個用強調色（KeyboardView.langText）
            let fn: CGFloat = 1.2
            let symRight = !isPad && globe
            var retB = ret
            var bottom: [Key]
            if isPad {
                // 用户 2026-10-29 23:00：iPad 習慣左下是 中英 / 地球 / 123
                // build-35（用户 2026-10-31）：英文狀態也一樣，切換時 中英 鍵不再跑到第四個位置
                bottom = [Key(kind: .lang, label: chinese ? "中" : "英", width: fn)]
                if globe { bottom.append(globeKey) }
                bottom.append(Key(kind: .page(3), label: "123", width: fn))
            } else if symRight {
                // build-55（用户 2026-11-17）：有地球鍵的 iPhone（iPhone Duo、帶 Home 鍵的 SE 等）參考 iPad，「符」挪到空格右邊，
                // 左 123 / 地球 / 中英 = 右 符 /（，。或 .）/ 回車 = 3.5 鍵寬，空格居中（3.0 鍵寬）
                bottom = [Key(kind: .page(3), label: "123", width: fn), globeKey,
                          Key(kind: .lang, label: chinese ? "中" : "英", width: fn)]
            } else {
                // build-69：「符」已挪到第三排左邊（symRow），這裏只剩 123 / 中英；注音大千（無第三排「符」）照舊
                if zhuyinPad {
                    bottom = [Key(kind: .symPanel, label: "符", width: fn), Key(kind: .page(3), label: "123", width: fn),
                              Key(kind: .lang, label: chinese ? "中" : "英", width: fn)]
                } else {
                    bottom = [Key(kind: .page(3), label: "123", width: 1.25),
                              Key(kind: .lang, label: chinese ? "中" : "英", width: 1.25)]
                }
            }
            if chinese {
                if padZh {
                    // build-31：空格寬度、兩邊鍵寬由 layoutPadStagger 按“空格居中”重新分配，這裏的寬度只是佔位
                    // build-36：佔位寬度湊滿 10，否則底行比字母行寬，maxUnits 變大，整個鍵盤兩邊空出約一個鍵位
                    let used = bottom.reduce(0) { $0 + $1.width } + 1 + ret.width
                    bottom.append(Key(kind: .space, label: spaceLabel(), width: max(1, W - used)))
                    bottom.append(Key(kind: .symPanel, label: "符", width: 1))
                } else if symRight {
                    retB.width = 1.5
                    bottom.append(Key(kind: .space, label: spaceLabel(), width: W - 3.5 - 3.5))
                    bottom.append(Key(kind: .symPanel, label: "符", width: 1))
                    bottom.append(punctKey())
                } else {
                    if zhuyinPad {
                        // 注音大千（11 格寬）沒有第三排「符」，底行照舊：符 / 123 / 中英 | 空格 | ，。 回車
                        let used = bottom.reduce(0) { $0 + $1.width } + 1 + ret.width
                        bottom.append(Key(kind: .space, label: spaceLabel(), width: W - used))
                    } else {
                        // build-69：2.5 | 空格 5（X 左沿～N 右沿，居中）| ，。1 + 回車 1.5
                        retB.width = 1.5
                        if splitPunct {
                            // 2026-12-06（用户：像 Gboard 倉頡，空格盡量居中）：123 1.2 + 中英 1.0 +「，」0.9 = 3.1 | 空格 3.8 |「。」0.9 + 回車 2.2 = 3.1
                            // 「，」長按沿用「自定義快捷標點鍵位」，長按最左加「符」（打開符號頁）；「。」上劃 ？、長按 ！？…。
                            let pk = PunctKeyStore.load()
                            bottom[0].width = 1.2; bottom[1].width = 1.0
                            var comma = Key(kind: .punct(","), label: "，", width: 0.9)
                            // 用户 2026-12-06：鍵頂畫小笑臉（像 Gboard），表示長按裏有「符」；頂上讓給笑臉，這個鍵不設上劃
                            comma.badge = "face.smiling"; comma.alts = [Self.symPanelAlt] + pk.long; comma.altDefault = pk.longDefaultIndex + 1
                            var period = Key(kind: .punct("."), label: "。", width: 0.9)
                            period.alt = "？"; period.alts = ["！", "？", "…", "。"]; period.altDefault = 3
                            retB.width = 2.2
                            bottom.append(comma)
                            bottom.append(Key(kind: .space, label: spaceLabel(), width: 3.8))
                            bottom.append(period)
                        } else {
                            bottom.append(Key(kind: .space, label: spaceLabel(), width: 5))
                            bottom.append(punctKey())
                        }
                    }
                    if zhuyinPad { bottom.append(punctKey()) }
                }
            } else {
                // build-13：英文狀態底行：123 (地球) 英 @ 空格 / . 回車
                // build-28：@ 移到候選欄右上角（原簡 / 繁的位置），這裏改放「符」，和中文狀態對齊
                // build-58（用户 2026-11-22）：「.」長按 = 英文常用標點一排（仿中文「，。」鍵長按，往左滑選別的）；
                // 點按已經是 .，長按預設選最右邊的 ,；不常用的標點放「/」長按（不放網址後綴）
                let dotCommon = ["@", ";", ":", "'", "\"", "!", "?", ".", ","]
                var slash = Key(kind: .char("/"), label: "/")
                slash.alts = ["/", "\\", "|", "…", "#", "&", "-", "_", "="]
                var dot = Key(kind: .char("."), label: "."); dot.alts = dotCommon; dot.altDefault = dotCommon.count - 1
                if isPad {
                    // build-35（用户 2026-10-31）：iPad 英文底行 = 中英 / 地球 / 123 | 空格 | 符 . / 回車（寬度由 layoutPadBottom 分）
                    // build-36：佔位寬度湊滿 10（同上，英文狀態原來兩邊空出約一個退格鍵寬）
                    let used = bottom.reduce(0) { $0 + $1.width } + 3 + ret.width
                    bottom.append(Key(kind: .space, label: spaceLabel(), width: max(1, W - used)))
                    bottom.append(Key(kind: .symPanel, label: "符", width: 1))
                    bottom.append(dot)
                    bottom.append(slash)
                } else if symRight {
                    // build-55：右邊只放 符 / . / 回車（3.5），「/」並進「.」的長按第一個
                    retB.width = 1.7
                    var d = dot; d.width = 0.9; d.alts = ["/"] + dot.alts; d.altDefault = d.alts.count - 1   // 沒有「/」鍵：/ 放最左
                    bottom.append(Key(kind: .space, label: spaceLabel(), width: W - 3.5 - 3.5))
                    bottom.append(Key(kind: .symPanel, label: "符", width: 0.9))
                    bottom.append(d)
                } else {
                    // build-69：2.5 | 空格 4（X 左沿～B 右沿）| 上檔 1 + . 1 + 回車 1.5；「/」併進「.」長按最左
                    retB.width = 1.5
                    // build-69（用户 2026-11-30 20:02）：仿中文「，。」鍵：鍵面 ,. 上角 ?；點按 , 上劃 ? 長按一排（/ 最左，預設 .）
                    // 2026-12-07（用户，同五筆）：這個鍵也可以在「自定義快捷標點鍵位 › 英文」裏改（PunctKeyStore english）；
                    // 沒改時鍵面是按系統字形排的「,.」（CommaDotKey.swift），改了就顯示 點按 + 長按預設 的字
                    let ek = PunctKeyStore.load(english: true)
                    var d = Key(kind: .char(ek.tap), label: ek.isEnglishDefault ? ",." : ek.keyLabel)
                    d.alt = ek.up
                    d.alts = ek.long; d.altDefault = ek.longDefaultIndex
                    bottom.append(Key(kind: .space, label: spaceLabel(), width: 4))
                    bottom.append(Key(kind: .shift, label: "", width: 1))
                    bottom.append(d)
                    _ = slash
                }
            }
            bottom.append(retB)
            rows.append(bottom)
        }
        rows = decorateAtPhrases(rows)       // 2026-12-10 @鍵短語
        KeyCap.altStyle = NqPrefs.altStyle   // 2026-12-10 上檔顯示（KeyCap.setKey 裏用）
        keys.popupChinese = page == 4 ? symChinese : chinese   // 2026-12-12 长按「全 / 半」角标：符号页按 symChinese，其余按 chinese
        keys.setRows(rows)
        // build-15：中文字母頁 + 九宮格設定 = 顯示九宮格，26 鍵藏起來
        let t9 = useT9
        keys.isHidden = t9
        t9View.isHidden = !t9
        // build-17：雙保險——藏起來的那個不收觸摸，顯示的那個排在另一個上面（同一塊區域）
        keys.isUserInteractionEnabled = !t9
        t9View.isUserInteractionEnabled = t9
        // 只調這兩個之間的前後，不動蓋在上面的面板
        if t9 { content.insertSubview(t9View, aboveSubview: keys) } else { content.insertSubview(keys, aboveSubview: t9View) }
        if !t9 && !t9Digits.isEmpty { t9Reset() }
        NqDiag.mode = (t9 ? "九宮格" : "26鍵") + (chinese ? "中" : "英") + " 第\(page)頁"
        updateShiftLook()
        updateReturnKey()
        lastKeysSignature = keysSignature()
    }

    /// 2026-12-10 @鍵短語：按設定給單獨的 @ 鍵加長按短語（規則見 AtPhrase.decorate；2026-12-11 原有長按選項的 @ 鍵 = 郵箱在前 + 原選項接後；「.」「%」、字母鍵等長按一排不動；沒設 = 原樣）
    private func decorateAtPhrases(_ rows: [[Key]]) -> [[Key]] {
        let ph = NqPrefs.atEmails
        return rows.map { row in row.map { k in
            var ch: String? = nil
            if case .char(let c) = k.kind { ch = c }
            guard let d = AtPhrase.decorate(char: ch, alts: k.alts, altDefault: k.altDefault,
                                            isLetter: KeyboardView.letterChar(k) != nil, phrases: ph) else { return k }
            var n = k
            n.alts = d.alts; n.altDefault = d.altDefault; n.longText = d.longText; n.altWide = d.wide
            n.atKey = true
            return n
        } }
    }
    /// 2026-12-10 @鍵短語：上屏一條短語——打着編碼時先上屏（同其他長按符號），文字原樣（不做英文自動大寫等），
    /// 不記常用 / 最近用過 / 詞頻（無痕時同樣只上屏）
    private var verbatimEmit = false
    private func outputPhrase(_ s: String) {
        finishComposition()
        verbatimEmit = true
        insertPlain(s)
        verbatimEmit = false
        refresh()
    }
    private let atTracker = AltPopupTracker()
    /// 2026-12-13（用户）：中文候选栏 @ 长按——已设的邮箱（1 个也弹）+ 全角＠、半角@（AtPhrase.barChoices），跟手选、松手上屏
    private func zhAtLong(_ g: UILongPressGestureRecognizer, anchor: CGRect) {
        switch g.state {
        case .began:
            click()
            atTracker.begin(choices: AtPhrase.barChoices(NqPrefs.atEmails), anchor: bar.convert(anchor, to: content), in: content, theme: theme, below: true)
        case .changed: atTracker.move(toX: g.location(in: content).x)
        case .ended: if let s = atTracker.end() { outputRaw(s) }
        default: atTracker.cancel()
        }
    }
    /// 2026-12-13：原样上屏、不记录——不进联想、用户词、调频、连打记录（不调 engine.passed / afterCommit / learn）
    private func outputRaw(_ s: String) {
        if pinyin != nil || engine.isComposing || !t9Digits.isEmpty { finishComposition() }
        clearAssoc()
        verbatimEmit = true
        emit(s)
        verbatimEmit = false
        lastUnit = nil; recentText = ""
        refresh()
    }
    private func atLong(_ g: UILongPressGestureRecognizer, anchor: CGRect) {
        switch g.state {
        case .began:
            // 2026-12-13（用户 12:23）：英文候选栏右二（简 / 繁位）的 @ 长按 = 同中文候选栏 @（邮箱 + ＠ @，没设只有 ＠ @，1 个也弹），原样上屏不记录
            click()
            atTracker.begin(choices: AtPhrase.barChoices(NqPrefs.atEmails), anchor: bar.convert(anchor, to: content), in: content, theme: theme, below: true)
        case .changed: atTracker.move(toX: g.location(in: content).x)
        case .ended: if let s = atTracker.end() { outputRaw(s) }
        default: atTracker.cancel()
        }
    }


    /// 2026-12-10 獨立數字行：按設定更新 KeyboardGeometry.numberRow，變了返回 true（調用處再 updateHeight / 重排）。
    /// 只在鍵盤將出現、關設定面板時調——設定面板開着時高度不跟着跳
    @discardableResult private func syncNumberRow() -> Bool {
        // 2026-12-13（用户）：注音大千排（選了注音 / zz 臨時注音）不加數字行，保持 4 行
        let v = KeyboardGeometry.wantsNumberRow(setting: NqPrefs.numRow, zhuyinPad: engine.phonetic == NqTable.zhuyin || zzZhuyin)
        guard v != KeyboardGeometry.numberRow else { return false }
        KeyboardGeometry.numberRow = v
        return true
    }

    /// 2026-12-13 zz 臨時注音進出（打字中）：數字行變了就即時改高度、重貼皮膚背景（同關設定面板那一步）
    private func syncNumberRowNow() {
        guard syncNumberRow() else { return }
        updateHeight()
        applyTheme(refreshing: false)
        view.setNeedsLayout()
    }

    /// build-23：按鍵佈局取決於這些；重新出現時一樣就不重排（只更新回車 / 空格的字），少一次整排按鍵重建
    private var lastKeysSignature = ""
    private func keysSignature() -> String {
        "\(page)|\(chinese)|\(symChinese)|\(shift)|\(pxNeedsGlobe())|\(Settings.shared.t9)|\(isPad)|\(Settings.shared.zhUpper)|\(Settings.shared.cjLatin)|\(Settings.shared.cjFace)|\(engine.phonetic)|\(zzZhuyin)|\(Settings.shared.isOn(option("splitPunct")))|\(noTrace)|\(KeyboardGeometry.numberRow)|\(NqPrefs.altStyle)|\(NqPrefs.atEmails.joined(separator: "\u{1}"))"     // 2026-12-10：無痕（空格鍵字樣）
    }
    private func rebuildKeysIfNeeded(force: Bool) {
        if force || keysSignature() != lastKeysSignature { rebuildKeys() } else { updateReturnKey() }
    }

    /// build-19：「，。」鍵點按的標點 → Key.punct 的參數。， 和 。 仍走引擎（打着編碼時先上屏首選，和 build-18 一樣），
    /// 其它標點原樣輸出（先上屏正在打的編碼）
    /// 2026-12-06：「，」長按菜單裏代表「打開符號頁」的那一格（KeyboardView.commitPopup 認這個字）
    static let symPanelAlt = "符"

    private static func punctKind(_ tap: String) -> String {
        switch tap { case "，": return ","; case "。": return "."; default: return "\u{1}" + tap }
    }

    /// 長按字母鍵彈出的選擇：鍵上的小字、數字、小寫 / 大寫字母、相關標點
    private static func longPressChoices(letter: String, alt: String?, chinese: Bool, upper: Bool) -> [String] {
        let digits: [String: String] = ["q": "1", "w": "2", "e": "3", "r": "4", "t": "5",
                                        "y": "6", "u": "7", "i": "8", "o": "9", "p": "0"]
        let extra: [String: [String]] = [
            "！": ["!"], "@": [], "#": [], "￥": ["$", "¥"], "%": [], "&": [], "*": [], "（": ["("], "）": [")"],
            "-": ["——", "_"], "：": [":"], "；": [";"], "「": ["『", "“", "\""], "」": ["』", "”"], "『": ["‘", "'"], "“": ["‘", "\""], "”": ["’"], "、": ["《", "/", "\\"],
            "？": ["》", "！", "?", "…"],   // build-31（用户 2026-10-29）：N 長按有《，M 長按有》（iPhone、iPad 都是）
            "!": ["！"], "$": ["¥", "￥"], "(": ["（"], ")": ["）"], ":": ["："], ";": ["；"],
            "\"": ["“", "”"], "'": ["‘", "’"], "/": ["、", "\\"], "?": ["？", "!"],
        ]
        var out: [String] = []
        func add(_ s: String?) { if let s, !s.isEmpty, !out.contains(s) { out.append(s) } }
        add(alt)
        add(digits[letter])
        // 1.0.1（交接說明 三 D）：26 鍵長按 x / X 加 𝕏（U+1D54F，數學雙線體大寫 X），iPhone、iPad 同一處。
        // build-58（用户 2026-11-22）：中文、英文都加，緊跟在大寫 X 後面
        let dsX = letter.lowercased() == "x"
        if upper { add(letter.uppercased()); if dsX { add("\u{1D54F}") }; add(letter) }
        else { add(letter); add(letter.uppercased()); if dsX { add("\u{1D54F}") } }
        if let a = alt { extra[a]?.forEach { add($0) } }
        return out
    }

    private func returnLabel() -> String {
        if phraseEdit != nil && !engine.isComposing && pinyin == nil { return "保存" }
        if pinyin != nil { return engine.phonetic == NqTable.zhuyin || zzZhuyin ? "原樣" : "英文" }
        if !t9Digits.isEmpty {
            if let ph = phon { return ph.mode == .zhuyin ? "原樣" : "英文" }      // 注音 / 粵拼九宮格：回車原樣上屏
            return Settings.shared.isOn(option("enterEnglish")) ? "英文" : "清空"
        }
        if chinese && engine.isComposing { return Settings.shared.isOn(option("enterEnglish")) ? "英文" : "清空" }
        // build-14：出聯想詞時回車鍵不再變成「取消聯想」，保持 發送 / 換行 等本來的樣子，按下直接生效
        switch pxReturnKeyType() ?? .default {
        case .send: return "發送"
        case .search, .google, .yahoo: return "搜索"
        case .go: return "前往"
        case .done: return "完成"
        case .next: return "下一項"
        case .join: return "加入"
        case .route: return "路線"
        case .continue: return "繼續"
        case .emergencyCall: return "緊急"
        default: return "換行"
        }
    }

    private func option(_ key: String) -> Settings.Option {
        Settings.shared.options.first { $0.key == key }!
    }

    private func updateReturnKey() {
        guard !uiReleased else { return }            // build-47
        let label = returnLabel()
        let accent: Bool = {
            if phraseEdit != nil || photoActive { return true }      // 2026-12-07 整圖皮膚：回車鍵一直用圖裏取的強調色
            if composing { return false }
            switch pxReturnKeyType() ?? .default {
            case .send, .search, .go, .done, .google, .yahoo, .join, .route, .continue: return true
            default: return false
            }
        }()
        let sp = spaceLabel()
        keys.update { cap in
            if case .ret = cap.key.kind {
                var k = cap.key; k.label = label
                cap.setKey(k)
                cap.accentReturn = accent
            } else if case .space = cap.key.kind, cap.key.label != sp {
                var k = cap.key; k.label = sp
                cap.setKey(k)
            }
        }
        if useT9 {
            let mode: T9View.Mode = engine.phonetic == NqTable.zhuyin ? .zhuyin : engine.phonetic == NqTable.jyut ? .jyut : .cangjie
            t9View.configure(mode: mode, spaceLabel: sp, returnLabel: label, accentReturn: accent,
                             langLabel: "中", globe: pxNeedsGlobe())
        }
    }

    private func updateShiftLook() {
        guard !uiReleased else { return }            // build-47
        // build-8：三種狀態三個樣子：關 = 空心 ⇧，單次大寫 = 實心 ⇧，大寫鎖定 = ⇪（帶底槓，鍵也高亮）
        let st = shift == .off ? 0 : (shift == .once ? 1 : 2)
        keys.update { cap in
            if case .shift = cap.key.kind { cap.shiftState = st }
        }
    }

    // MARK: output
    private var proxy: UITextDocumentProxy { textDocumentProxy }

    private func click() {
        if Settings.shared.clicks { UIDevice.current.playInputClick() }
    }

    /// 文字出去：正在編常用語時進編輯框，否則進程式
    /// build-50（用户 2026-11-08 20:51）：英文聯想詞上屏時自帶一個空格；緊接着按標點（. , ? ! ; : 等，含全角）時
    /// 先吃掉這個空格，同系統鍵盤（docker␣ + . → docker.）。只認“上屏聯想詞後光標前文字沒變過”這一種情況：
    /// 記下上屏後光標前的文字，下一次上屏時還相同、末尾是空格、要上屏的是標點才刪；其它任何上屏 / 刪字都把記錄清掉。
    private var sugSpaceContext: String? = nil
    private static let spaceEatingPunct: Set<Character> = [".", ",", "?", "!", ";", ":", ")", "]", "}",            // 半角 ' " 可能是開引號，不吃
        "。", "，", "？", "！", "；", "：", "、", "）", "」", "』", "”", "’", "…"]
    private static let spaceAfterPunct: Set<Character> = [".", ",", "?", "!", ";", ":"]

    private func emit(_ text: String) {
        guard !text.isEmpty else { return }
        if runCap { cjRun += text; return }          // 2026-12-03 空格上屏：先收着
        var s = text
        var swapped = false
        if let ctx = sugSpaceContext {
            sugSpaceContext = nil
            if phraseEdit == nil, let c = s.first, Self.spaceEatingPunct.contains(c),
               let cur = pxBefore(), cur == ctx, cur.hasSuffix(" ") {
                deleteBack()
                // 用户 20:53：半角 . , ? ! ; : 同系統鍵盤，空格挪到標點後面（docker␣ + ; → docker;␣），接着打單詞不用再按空格
                // 2026-12-07（用户）：标点只吃掉前面的空格，后面不再补空格——之后连打，除非自己按空格（原 build-50 空格挪到标点后面）
            }
        }
        if var e = phraseEdit {
            e.text += s
            phraseEdit = e
            pendingCalc = Calc.endsWithEquals(s) ? Calc.result(before: e.text) : nil
        } else {
            if !chinese && !verbatimEmit { s = englishFix(s) }      // 2026-12-10 @鍵短語：原樣上屏
            let preRead = pxBefore()
            let pre = preRead ?? ""
            let tailBefore = calcTail.text
            proxy.insertText(s)
            // 2026-12-10 候選欄計算器（用户：一鍵一鍵打「23*4=」不出結果）：任何上屏路徑（鍵、長按、符號面板、標點、引擎上屏）
            // 只要上屏的文字以 = / ＝ 結尾都在這裏算；結果先放 pendingCalc，等這一鍵的 afterCommit / clearAssoc 之後（insertPlain / refresh）再放進候選欄。
            // 有的宿主 insertText 後光標前文字還沒更新、或讀不到：用上屏前文字 + 這次上屏，再不行用鍵盤自己記的末尾（calcTail）
            if Calc.endsWithEquals(s) {
                pendingCalc = Calc.resultAfterCommit(cur: pxBefore(), pre: preRead, emitted: s, tail: tailBefore + s)
            } else { pendingCalc = nil }
            #if NQ_DIAG
            // build-45 診斷版：上屏流水——insertText 前 / 剛 insertText 後 / 下一輪主循環 的光標前文字（正式版沒有這段）
            CommitDiag.add("上屏「\(s)」 鍵前碼「\(CommitDiag.codeBeforeKey)」 現碼「\(engine.isComposing ? engine.code : "")」 前「\(CommitDiag.tail(pre))」→後「\(CommitDiag.tail(pxBefore()))」")
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                CommitDiag.add("　+1輪 游標前「\(CommitDiag.tail(self.pxBefore()))」")
            }
            #endif
            noteOwnEdit(pre: pre) { $0 + s }
            // 挪過來的空格同樣可被下一個標點吃掉（docker. + . → docker..␣）
            if swapped { sugSpaceContext = pxBefore() }
        }
        trackQuestion(s)
    }

    /// build-23：自己上屏 / 刪字以後，記下“光標前文字現在應該是”的幾種，textDidChange 時這些都不算“宿主改了文字”。
    /// 代理一般當場就更新上下文（cur != pre）：只收 cur。萬一還沒更新（cur == pre）：把之前收的每一種都按這次的改動
    /// 推一步，連同改動前後一起收（最多 8 種），等下一次 textDidChange 讀到真實文字後再收成一種。
    /// 不在代理已更新時收“改動前”的文字——否則空輸入框上屏一個字後按宿主的發送，發送後的空文字會被當成“改動前”，聯想就留下了。
    private func noteOwnEdit(pre: String, apply: (String) -> String) {
        let cur = pxBefore() ?? ""
        // 2026-12-10：計算器兜底用的“自己上屏過的末尾”跟着改動走；代理當場更新了就照讀到的重設
        if cur != pre && !cur.isEmpty { calcTail.set(cur) } else { calcTail.set(apply(calcTail.text)) }
        var l: [String]
        if cur != pre { l = [cur] }
        else { l = acceptedBefore + acceptedBefore.map(apply) + [pre, apply(pre)] }
        var seen = Set<String>(); l = l.filter { seen.insert($0).inserted }
        acceptedBefore = Array(l.suffix(8))
        if Self.lastField?.owner == ownerID { Self.lastField?.before = cur; Self.lastField?.at = Date() }
    }

    /// build-18（第 8 點）：上屏文字裏出現“什麼”（繁體 什麼 / 甚麼）→ 固定「？」；上屏了 ？（任何方式）→ 去掉。
    /// 只看中文狀態；按順序算：同一次上屏裏“什麼”在最後一個 ？ 後面才算。
    private func trackQuestion(_ s: String) {
        let text = lastEmitTail + s
        lastEmitTail = s.last.map { String($0) } ?? lastEmitTail
        func lastRange(_ k: String) -> String.Index? { text.range(of: k, options: .backwards)?.upperBound }
        let q = [lastRange("？"), lastRange("?")].compactMap { $0 }.max()
        let w = ["什麼", "什麼", "甚麼", "甚麼"].compactMap { lastRange($0) }.max()
        if let w, chinese, q == nil || w > q! { pinQuestion = true }
        else if q != nil { pinQuestion = false }
    }

    // MARK: 英文自動處理（用户 2026-11-17：參考系統英文鍵盤）
    /// 按輸入框的 autocapitalizationType 決定下一個字母要不要大寫：
    /// none 不大寫；allCharacters 一直大寫；words 詞首；sentences（預設）段首、換行後、. ! ? 加空格之後。
    /// 密碼框、設定裏關掉「英文自動大寫」時不處理。
    private func wantsAutoCap() -> Bool {
        guard Settings.shared.autoCap, !(pxSecure() ?? false) else { return false }
        let type = pxAutocap() ?? .sentences
        let before = pxBefore() ?? ""
        switch type {
        case .none: return false
        case .allCharacters: return true
        case .words:
            guard let c = before.last else { return true }
            return c.isWhitespace
        default:
            guard let last = before.last else { return true }
            if last.isNewline { return true }
            guard last.isWhitespace else { return false }
            let t = before.trimmingCharacters(in: .whitespaces)
            guard let e = t.last else { return true }
            if e.isNewline { return true }
            // 句末標點後面可以跟右引號 / 右括號（He said "Hi." She…）
            let core = Substring(t)
            var k = core.endIndex
            while k > core.startIndex {
                let ch = core[core.index(before: k)]
                if "\"'’”)]".contains(ch) { k = core.index(before: k) } else { break }
            }
            guard k > core.startIndex else { return false }
            return ".!?。！？".contains(core[core.index(before: k)])
        }
    }

    /// 英文字母鍵盤：自動開 / 關一次性 Shift。用户手動鎖定（.lock）或手動按過 Shift 時不動
    private func updateAutoShift() {
        if shift == .off { autoCapped = false }
        guard !chinese, page == 0, !useT9, phraseEdit == nil else {
            if autoCapped && shift == .once { shift = .off; autoCapped = false; rebuildKeys() }
            return
        }
        guard shift != .lock else { autoCapped = false; return }
        let want = wantsAutoCap()
        if want && shift == .off {
            shift = .once; autoCapped = true; rebuildKeys()
        } else if !want && autoCapped && shift == .once {
            shift = .off; autoCapped = false; rebuildKeys()
        }
    }

    /// 英文上屏前（用户 2026-11-17：參考系統鍵盤 / Word）：按空格或標點時
    /// ① 單獨的 i 改成 I；② 縮寫補撇號：dont → don’t、isnt → isn’t、……（只收不會和普通單詞混淆的）。
    /// 輸入框關了自動更正、密碼 / 網址 / 郵箱 / 搜索框、或設定裏關了「英文自動大寫」時不改
    private static let contractions: [String: String] = [
        "dont": "don’t", "doesnt": "doesn’t", "didnt": "didn’t", "isnt": "isn’t", "arent": "aren’t",
        "wasnt": "wasn’t", "werent": "weren’t", "cant": "can’t", "couldnt": "couldn’t", "wouldnt": "wouldn’t",
        "shouldnt": "shouldn’t", "wont": "won’t", "havent": "haven’t", "hasnt": "hasn’t", "hadnt": "hadn’t",
        "mustnt": "mustn’t", "neednt": "needn’t", "aint": "ain’t", "ive": "I’ve",
        "youre": "you’re", "youve": "you’ve", "youll": "you’ll", "youd": "you’d", "theyre": "they’re",
        "theyve": "they’ve", "theyll": "they’ll", "theyd": "they’d", "weve": "we’ve", "thats": "that’s",
        "theres": "there’s", "whats": "what’s", "wheres": "where’s", "hows": "how’s", "whos": "who’s",
        "shes": "she’s", "itll": "it’ll", "thatll": "that’ll", "couldve": "could’ve", "wouldve": "would’ve",
        "shouldve": "should’ve", "mightve": "might’ve", "yall": "y’all",
    ]

    private func englishFix(_ text: String) -> String {
        var s = text
        let st = Settings.shared
        guard st.autoCap || st.apostrophe, !(pxSecure() ?? false), pxAutocorr() != .no,
              let first = s.first, !first.isLetter, !first.isNumber else { return s }
        let kt = pxKeyboardType() ?? .default
        if kt == .URL || kt == .emailAddress || kt == .webSearch || kt == .twitter || kt == .numbersAndPunctuation { return s }
        let before = pxBefore() ?? ""
        // 光標前的整個單詞（前面是空白 / 標點 / 開頭）
        var word = ""
        for ch in before.reversed() { if ch.isLetter && ch.isASCII { word.insert(ch, at: word.startIndex) } else { break } }
        guard !word.isEmpty else { return s }
        let prev = before.dropLast(word.count).last
        if let p = prev, p.isNumber || "_-/.@’'".contains(p) { return s }
        if let g = fixUndone, g == word { fixUndone = nil; return s }   // 剛按刪除撤回過的詞，不再改
        fixUndone = nil
        var fixed: String? = nil
        if word == "i" { if st.autoCap { fixed = "I" } }        // 按 ' 時也改：i'm → I'm
        else if st.apostrophe, first != "'", first != "’", var c = Self.contractions[word.lowercased()] {
            let apo = pxSmartQuotes() == .no ? "'" : "’"
            if apo != "’" { c = c.replacingOccurrences(of: "’", with: apo) }
            if word == word.uppercased() && word.count > 1 { c = c.uppercased() }
            else if word.first!.isUppercase, let f = c.first { c = f.uppercased() + c.dropFirst() }
            fixed = c
        }
        guard let f = fixed, f != word else { return s }
        for _ in 0..<word.count { proxy.deleteBackward() }
        s = f + s
        lastEnFix = (f + text, word)
        return s
    }

    /// 用户 2026-11-17：自動改完（im → I’m）緊接着按刪除 = 撤回，恢復原詞，同 Word / 系統鍵盤
    private var lastEnFix: (done: String, orig: String)? = nil
    private var fixUndone: String? = nil

    private func undoEnglishFix() -> Bool {
        guard let f = lastEnFix else { return false }
        lastEnFix = nil
        let pre = pxBefore() ?? ""
        guard pre.hasSuffix(f.done) else { return false }
        for _ in 0..<f.done.count { proxy.deleteBackward() }
        proxy.insertText(f.orig)
        fixUndone = f.orig
        noteOwnEdit(pre: pre) { String($0.dropLast(f.done.count)) + f.orig }
        return true
    }

    private func deleteBack() {
        sugSpaceContext = nil            // build-50
        pendingCalc = nil
        if var e = phraseEdit {
            if !e.text.isEmpty { e.text.removeLast() }
            phraseEdit = e
        } else {
            if undoEnglishFix() { return }
            lastEnFix = nil
            let pre = pxBefore() ?? ""
            proxy.deleteBackward()
            noteOwnEdit(pre: pre) { String($0.dropLast()) }
        }
    }

    private static func isHan(_ s: String) -> Bool {
        !s.isEmpty && s.unicodeScalars.allSatisfy { u in
            (0x3400...0x4DBF).contains(u.value) || (0x4E00...0x9FFF).contains(u.value)
                || (0xF900...0xFAFF).contains(u.value) || (0x20000...0x3134F).contains(u.value)
        }
    }

    /// build-60（用户 2026-11-22）：候選欄最右 ✕：編碼 / 拼音 / 九宮格 / 聯想全清掉（不上屏），英文補全收起到下一次打字，
    /// 回到沒打字的樣子（常用字 + 常用語 / 簡繁 / 收起鍵盤）
    private var enDismissedAt: String?
    private func closeToIdle() {
        if !enSugs.isEmpty { enDismissedAt = phraseEdit?.text ?? (pxBefore() ?? "") }
        resetComposition(closePanels: false)
        refresh()
    }

    /// build-60：英文補全被 ✕ 收起後，文字沒動過就不再出（打了下一個字母 / 刪了字才重新出）
    private func enDismissed(_ before: String) -> Bool {
        if let d = enDismissedAt, d == before { return true }
        enDismissedAt = nil
        return false
    }

    private func clearAssoc() {
        assocList = []; assocLearned = []; calcCand = false
        lastUnit = nil; recentText = ""
    }

    /// 上屏之後：學習（常用字、連打記錄），然後出聯想
    /// engineAssoc：五筆碼表自己的聯想詞（引擎剛上屏時給的）
    private func afterCommit(_ s: String, engineAssoc: [Cand] = []) {
        if runCap { return }
        assocList = []; assocLearned = []; calcCand = false
        guard Self.isHan(s), s.count <= 16 else { lastUnit = nil; recentText = ""; return }
        if s.count == 1 { learn.usedChar(s) }
        if let p = lastUnit { learn.usedPair(p, s) }
        lastUnit = s
        recentText = String((recentText + s).suffix(2))
        guard Settings.shared.isOn(option("assoc")), !engine.isRecording else { return }

        var seen = Set<String>()
        var list: [Cand] = []
        // build-34（= Windows r19 聯想靠後詞表，用户 2026-10-30）：表裏的詞（國葬 在劫難逃 ……）不管來自連打記錄、
        // 拼音詞庫還是碼表聯想，都先放一邊，最後接在列表末尾（順序不變）。iOS 沒有「聯想按碼表原順序」設定，總是這樣排。
        var tail: [(c: Cand, learned: Bool)] = []
        func add(_ c: Cand, learned: Bool = false) {
            guard !c.word.isEmpty else { return }
            if c.demote {
                if seen.insert(c.word).inserted { tail.append((c, learned)) }
                return
            }
            guard list.count < 60, seen.insert(c.word).inserted else { return }
            if learned { assocLearned.insert(list.count) }
            list.append(c)
        }
        // build-15：句末語氣詞（吧 嗎 呢 啊……，繁體 嗎 麼 等）後面先給 ？ ！
        // 中文狀態的標點都是全角（iOS 版沒有“中文用英文標點”的狀態），所以給全角的 ？！
        if let last = s.last, Self.particles.contains(last) {
            add(Cand(word: "？")); add(Cand(word: "！"))
        }
        // build-54（用户 2026-11-13）：連打記錄存簡體，按當前簡繁轉換後再顯示
        let ss = Learn.simplifiedText(s)
        for n in learn.next(after: s) { add(Cand(word: engine.toOutput(n), demote: Engine.isDemotedWord(ss + n)), learned: true) }
        for c in engineAssoc where c.user { add(c) }
        do {                                  // 詞庫（碼表裏的 2～4 字詞，按常用程度排）是簡體的；build-54：繁體狀態按簡體查、轉繁顯示
            let rt = Learn.simplifiedText(recentText)
            var heads = [rt]
            if rt.count == 2 { heads.append(String(rt.suffix(1))) }
            for h in heads {
                for w in engine.pinyinAssoc(h) where w.count > h.count {
                    add(Cand(word: engine.toOutput(String(w.dropFirst(h.count))), demote: Engine.isDemotedWord(w)))
                }
            }
        }
        for c in engineAssoc where !c.user { add(c) }
        if engine.phonetic != 0 {             // 念青倉頡：注音 / 粵拼不經 Core 上屏，詞庫聯想查共用詞庫 NqWordAssoc.dat
            var heads = [recentText]
            if recentText.count >= 2 { heads.append(String(recentText.suffix(1))) }
            for h in heads where !h.isEmpty {
                for w in CjGuess.words.prefixWords(h, cap: 30) { add(Cand(word: engine.toOutput(String(w.dropFirst(h.count))))) }
            }
        }
        do {                                  // 念青倉頡：碼表聯想之後接猜詞庫裏以剛上屏文字開頭的詞（去重）
            var heads = [recentText]
            if recentText.count >= 2 { heads.append(String(recentText.suffix(1))) }
            for h in heads where !h.isEmpty {
                for w in CjGuess.of(engine.edition).prefixWords(h, cap: 30) { add(Cand(word: engine.toOutput(String(w.dropFirst(h.count))))) }
            }
        }
        for t in tail where list.count < 60 {     // build-34：聯想靠後詞表的詞接在最後
            if t.learned { assocLearned.insert(list.count) }
            list.append(t.c)
        }
        assocList = list
    }

    /// build-15：句末語氣詞
    private static let particles: Set<Character> = ["吧", "嗎", "嘛", "呢", "啊", "呀", "麼", "哦", "啦", "哈", "唄", "咯", "喔", "噢",
                                                    "哇", "嘞", "吶", "咧", "嗎", "麼", "唄", "囉", "吶", "囉"]

    /// 引擎有結果就上屏，造詞完成就加詞，然後刷新候選欄
    private func flushOutput() {
        let s = engine.takeResult()
        var ea: [Cand] = []
        if engine.isAssoc {
            ea = (0..<engine.candCount).map { Cand(word: engine.word($0), user: engine.isUser($0), demote: engine.isDemoted($0)) }
            engine.escape()               // 聯想交給鍵盤這一層（連續聯想）
        }
        if !s.isEmpty {
            emit(s)
            afterCommit(s, engineAssoc: ea)
        }
        if let nw = engine.takeNewWord() {
            // 2026-12-10：無痕模式不造詞
            if noTrace { Toast.show("無痕模式：不造詞", in: view, theme: theme); refresh(); return }
            let r = engine.addUserWord(code: nw.codeUnits, word: nw.wordUnits)
            Toast.show(r == 1 ? "已造詞：\(nw.word) = \(nw.code)" : (r == 0 ? "\(nw.word) 已經有了" : "造詞失敗"),
                       in: view, theme: theme)
        }
        refresh()
    }

    /// 念青倉頡：滿碼（倉頡 5 / 速成 2）、不含萬能鍵 z、26 鍵中文時的猜詞（NqCjGuess.dat）
    private func cjGuessWords(_ code: String, cap: Int) -> [String] {
        guard chinese, !useT9, code.count == NqEdition.fullLength(engine.edition), engine.maxCodes == code.count,
              code.allSatisfy({ $0 >= "a" && $0 <= "y" }) else { return [] }
        return CjGuess.of(engine.edition).words(code, cap: cap)
    }

    /// 念青倉頡：先不上屏的「唯一字詞 + 猜詞」——上屏第一個
    private func commitCjPending() {
        guard let p = cjPending else { return }
        cjPending = nil
        guard let f = p.first else { return }
        let w = engine.toOutput(f)
        emit(w)
        engine.record(f)
        afterCommit(w)
    }

    /// 現在該顯示什麼候選
    private func computeCands() {
        guessList = []; adjCount = 0; adjCodes = []; adjRed = nil; cjExtraAdj = 0..<0
        if useT9 && !t9Digits.isEmpty {
            computeT9()
            return
        }
        cjExtra = []
        // 念青倉頡：滿碼猜詞（Swift 層，Core 的猜詞只管四碼）
        if let p = cjPending, !p.isEmpty {
            guessList = p
            source = .guess
            adjRed = cjPendingRed
            cands = p.enumerated().map { i, w in Cand(word: engine.toOutput(w), guess: i > 0, adjacent: i > 0 && i <= cjPendingAdj) }
            return
        }
        if engine.isComposing && pinyin == nil {
            let code = engine.code, n = engine.candCount
            if n == 0 && engine.isLocked {
                // 2026-12-05 鄰鍵矯正：空碼（三、四碼空碼鎖定；五碼沒有字詞）→ 鄰字、鄰詞在前，猜詞在後（凑滿十個）
                let adj = cjAdjacent(code)
                let g = Settings.shared.isOn(option("guessEmpty")) ? cjGuessWords(code, cap: 10) : []
                if !adj.isEmpty || !g.isEmpty {
                    let a = Set(adj.map { $0.word })
                    guessList = Array((adj.map { $0.word } + g.filter { !a.contains($0) }).prefix(10))
                    adjCount = adj.count
                    adjCodes = adj.map { $0.code }
                    adjRed = adj.first?.pos
                    source = .guess
                    cands = guessList.enumerated().map { i, w in Cand(word: engine.toOutput(w), guess: true, adjacent: i < adjCount) }
                    return
                }
            } else if n >= 1 {
                // 2026-12-05 鄰鍵矯正：五碼（滿碼）有字詞但沒有單字（只有詞）→ 正詞後面接鄰字、鄰詞，再接猜詞
                let have = Set((0..<n).map { engine.word($0) })
                var adj: [AdjacentKey.CjAdj] = []
                let noSingle = code.count == engine.maxCodes && !AdjacentKey.hasSingleChar((0..<n).map { engine.word($0) })
                if noSingle {
                    adj = cjAdjacent(code, exclude: have)
                }
                var g: [String] = []
                if n >= 2 && n <= 5 && Settings.shared.isOn(option("guessDup")) {
                    let a = Set(adj.map { $0.word })
                    g = Array(cjGuessWords(code, cap: 10).filter { !have.contains(engine.toOutput($0)) && !a.contains($0) }.prefix(max(0, 9 - n - adj.count)))
                }
                if noSingle {
                    cjExtra = adj.map { $0.word } + g
                    cjExtraAdj = 0..<adj.count
                } else {
                    // 2026-12-07（用户定，同五筆）：有重碼的四碼、五碼，正確候選 + 猜詞不超過 5 個時，
                    // 「鄰」接在 正確候選 → 猜詞 之後（倉頡沒有拼字），補到一頁 10 個為止，不擠掉正確候選
                    adj = cjDupAdjacent(code, have: have, count: n + g.count)
                    let gs = Set(g)
                    adj = Array(adj.filter { !gs.contains($0.word) }.prefix(max(0, 10 - n - g.count)))
                    cjExtra = g + adj.map { $0.word }
                    cjExtraAdj = g.count..<(g.count + adj.count)
                }
                adjCodes = adj.map { $0.code }
                adjRed = adj.first?.pos
            }
        }
        if engine.isComposing && engine.isLocked {
            // build-15：空碼猜詞（四碼空碼才有）
            guessList = engine.guesses()
            // 1.0.1 鄰鍵糾錯：四碼空碼、26 鍵、內置 86 / 98 / 新世紀碼表時，觸點在鍵邊緣的字母換成那一側的鄰鍵，
            // 換出來是碼表真實詞條的（最多 2 個）排在「猜」前面，帶「鄰」；不自動上屏（空格 / 點選 / 標點同猜詞）
            let adj = adjacentWords(excluding: Set(guessList))
            if !adj.isEmpty {
                let a = Set(adj.map { $0.word })
                guessList = adj.map { $0.word } + guessList.filter { !a.contains($0) }
                adjCount = adj.count
                adjCodes = adj.map { $0.code }
            }
            if !guessList.isEmpty {
                source = .guess
                cands = guessList.enumerated().map { i, w in Cand(word: engine.toOutput(w), guess: true, adjacent: i < adjCount) }
                return
            }
        }
        if let py = pinyin {
            source = .pinyin
            pyCands = []
            var seen = Set<String>()
            for c in learn.boostPinyin(phonCands(py)) where seen.insert(c.word).inserted { pyCands.append(c) }
            let hint = Settings.shared.isOn(option("codeHint"))
            // 2026-12-03 zz 臨時注音：候選一律附倉頡碼反查（字根）
            cands = pyCands.map { Cand(word: engine.toOutput($0.word), hint: zzZhuyin ? NqCj.radicalString(engine.wubiCode($0.word)) : (hint ? engine.wubiCode($0.word) : "")) }
        } else if engine.isComposing || (engine.candCount > 0 && !engine.isAssoc) {
            source = .engine
            // build-18：重碼補詞 / 無重碼猜詞的猜詞帶“猜”。build-52（用户 2026-11-11，= Windows r21）：
            // 猜詞緊接重碼排，不再在第一個猜詞前空一格（build-18～51 有 22pt / iPad 27pt 的空位）
            cands = (0..<engine.candCount).map { i in
                Cand(word: engine.word(i), hint: engine.hint(i), user: engine.isUser(i), guess: engine.isGuess(i))
            }
            cands += cjExtra.enumerated().map { i, w in Cand(word: engine.toOutput(w), guess: true, adjacent: cjExtraAdj.contains(i)) }    // 念青倉頡：重碼補猜詞（2026-12-05：cjExtraAdj 這一段是「鄰」）
        } else if !assocList.isEmpty {
            source = .assoc
            cands = assocList
        } else if !chinese {
            // build-13：英文狀態：有半個詞 / 網址 / @ / . 時出補全，否則空閒（右邊出常用功能圖標，不顯示中文常用字）
            let before = phraseEdit?.text ?? (pxBefore() ?? "")
            enSugs = enDismissed(before) ? [] : EnglishSuggest.suggest(before: before) { [learn] p in learn.englishPicked(prefix: p) }
            // build-54（用户 2026-11-14）：聯想詞 + “.” 挪過來的空格還在、文字沒動過時，出域名後綴
            if enSugs.isEmpty, enDismissedAt == nil, phraseEdit == nil, let ctx = sugSpaceContext, ctx == before {
                enSugs = EnglishSuggest.suffixAfterMovedSpace(before: before)
            }
            // 2026-12-07（用戶，同五笔）：沒打字時出默認英文候選（句首 I The…，句中 the a and…）
            if enSugs.isEmpty, phraseEdit == nil, !enDismissed(before) {
                enSugs = EnglishSuggest.idle(before: before)
            }
            if enSugs.isEmpty {
                source = .freq
                cands = []
            } else {
                source = .english
                cands = enSugs.map { Cand(word: $0.show) }
            }
        } else {
            // build-15：中文狀態（例如 123 數字頁）打了 xxx@ 以後，也出常用郵箱域名
            let before = phraseEdit?.text ?? (pxBefore() ?? "")
            let mail = enDismissed(before) ? [] : EnglishSuggest.mailOnly(before: before)
            if !mail.isEmpty {
                enSugs = mail
                source = .english
                cands = mail.map { Cand(word: $0.show) }
                return
            }
            source = .freq
            // build-28：轉成繁體後可能撞字（如 這/這 都在），按顯示的字再去重一次
            var shown = Set<String>()
            let top = Learn.loaded ? learn.topChars() : Learn.seedTop()     // 2026-12-07（同五笔）：沒讀完不在主線程等
            cands = top.map { engine.toOutput($0) }.filter { shown.insert($0).inserted }.map { Cand(word: $0) }
        }
    }

    // MARK: 九宮格（build-15）
    private func t9Reset() {
        t9Digits = ""; t9Pinned = ""; t9Cands = []; t9Choices = []; t9Shown = ""; t9Swipe = [:]
        t9PhPins = []; t9ChoiceKeys = []; t9CandSyl = []
    }

    /// build-18：交給 C 的“定好的字母”：先是左欄定好的前幾位（小寫），後面每一位是划動選的字母（大寫）或 '?'（照常模糊）
    private func t9PinnedArg() -> String {
        var a = Array(t9Pinned)
        let n = min(t9Digits.count, max(a.count, (t9Swipe.keys.max() ?? -1) + 1))
        while a.count < n { a.append(t9Swipe[a.count].map { Character($0.uppercased()) } ?? "?") }
        return String(a)
    }

    /// 按現在的數字和定好的字母算候選和左欄
    private func computeT9() {
        source = .t9
        let hint = Settings.shared.isOn(option("codeHint"))
        if let ph = phon {
            // 注音 / 粵拼九宮格：划動選定的字母（粵拼）代替那一位的數字
            let seq = String(t9Digits.enumerated().map { i, c in t9Swipe[i] ?? c })
            let r = ph.t9(seq, pins: t9PhPins)
            let syl = Dictionary(r.cands.map { ($0.word, $0.syl) }, uniquingKeysWith: { a, _ in a })
            let boosted = learn.boostPinyin(r.cands.map { (word: $0.word, used: $0.used, exact: $0.exact) })
            t9Cands = boosted
            t9CandSyl = boosted.map { syl[$0.word] ?? 0 }
            cands = boosted.map { Cand(word: engine.toOutput($0.word)) }
            t9Choices = r.choices
            t9ChoiceKeys = r.choiceKeys
            t9Shown = r.shown
        } else {
            let r = engine.t9Wubi(digits: t9Digits, pinned: t9PinnedArg())
            t9Cands = r.cands.map { (word: $0.word, used: t9Digits.count) }
            cands = r.cands.map { Cand(word: engine.toOutput($0.word), hint: hint ? $0.code : "", user: $0.user) }
            t9Choices = r.codes
            t9Shown = r.codes.first ?? t9Digits
        }
    }

    /// 九宮格：點了第 i 個候選
    /// 1.0.1 表情候選（設定「候選欄顯示表情」，預設關；Keyboard/EmojiKeywords.swift）：倉頡 / 注音 / 粵拼 / 九宮格的候選詞
    /// 正好是表情關鍵詞時出表情（每詞最多 2 個）。2026-11-28（用户）：表情不再插在候選詞後面，改為收進 barEmojis、
    /// 依次排在編碼條右側（CandidateBar.setExtras），點了上屏該表情；候選本身不變（emojiMap 一直 nil，下標不換）
    private func insertEmojiCands() {
        emojiMap = nil
        barEmojis = []
        guard chinese, source == .engine || source == .pinyin || source == .t9 || source == .guess, !cands.isEmpty,
              Settings.shared.isOn(option("emojiCand")), phraseEdit == nil else { return }
        let trad = Settings.shared.trad
        let words: [(shown: String, simplified: String?)] = cands.indices.map { i in
            switch source {
            case .pinyin: return (cands[i].word, i < pyCands.count ? pyCands[i].word : nil)
            case .t9: return (cands[i].word, i < t9Cands.count ? t9Cands[i].word : nil)
            default: return (cands[i].word, nil)
            }
        }
        // 2026-12-06（用户：打「公交車」沒有表情，別的鍵盤有）：碼表是繁體，CLDR 繁體關鍵詞只有「公車」「巴士」，
        // 簡體關鍵詞才有「公交车」→ 沒給簡體的候選一律按 OpenCC 繁→簡補一個簡體；簡體詞另由 toTrad 補繁體，兩份關鍵詞都查
        if EmojiKeywords.toTrad == nil { EmojiKeywords.toTrad = { NqT2S.s2t.convert($0) } }
        let withSimp: [(shown: String, simplified: String?)] = words.map { w in (shown: w.shown, simplified: Optional(w.simplified ?? NqT2S.shared.convert(w.shown))) }
        barEmojis = EmojiKeywords.arrange(words: withSimp, traditional: trad).compactMap { $0.emoji }
    }

    /// 2026-11-28：編碼條右側的日期 / 時間 / 表情（BarExtras.items）。打編碼時（倉頡 / 速成 / 注音 / 粵拼 / 九宮格 / 猜詞）才有
    private func barExtraItems() -> [String] {
        guard chinese, phraseEdit == nil, !cands.isEmpty else { return [] }
        switch source {
        case .engine, .pinyin, .t9, .guess:
            return BarExtras.items(words: cands.map { $0.word }, emojis: barEmojis, now: Date())
        default:
            return []
        }
    }

    /// 2026-11-28：點了編碼條右側的日期 / 時間 / 表情：按鈕上的文字代替正在打的編碼上屏（同 commitEmojiCand：不記詞頻、不出聯想）
    private func commitBarExtra(_ s: String) {
        click()
        toolsOpen = false
        cjPending = nil                // 念青倉頡：同 selectCand 的 .guess
        commitEmojiCand(s)
    }

    /// 點了表情候選：表情代替正在打的編碼 / 拼音 / 九宮格數字上屏；不記詞頻、不進學習、不出聯想
    private func commitEmojiCand(_ e: String) {
        if pinyin != nil { pinyin = nil }
        if !t9Digits.isEmpty { t9Reset() }
        if engine.isComposing { engine.escape() }
        assocList = []; assocLearned = []; calcCand = false
        emit(e)
        closeGrid()
        refresh()
    }

    private func commitT9(_ i: Int) {
        guard i >= 0, i < t9Cands.count else { return }
        let c = t9Cands[i]
        let out = engine.toOutput(c.word)
        emit(out)
        engine.record(c.word)
        if phon != nil {
            learn.usedPinyin(c.word)
            let n = i < t9CandSyl.count ? t9CandSyl[i] : t9PhPins.count
            t9PhPins.removeFirst(min(n, t9PhPins.count))
        }
        let used = min(c.used, t9Digits.count)
        t9Digits = String(t9Digits.dropFirst(used))
        t9Swipe = Dictionary(uniqueKeysWithValues: t9Swipe.compactMap { e -> (Int, Character)? in
            e.key >= used ? (e.key - used, e.value) : nil
        })
        t9Pinned = used >= t9Pinned.count ? "" : String(t9Pinned.dropFirst(used))
        if t9Digits.isEmpty { t9Reset() }
        afterCommit(out)
    }

    /// 九宮格：點了左欄第 i 項（沒打字時是標點；五筆 = 定下整個編碼；拼音 = 定下一個音節）
    private func t9Choice(_ i: Int) {
        click()
        if t9Digits.isEmpty {
            guard i < Self.t9Puncts.count else { return }
            finishComposition()
            insertPlain(Self.t9Puncts[i])
            refresh()
            return
        }
        guard i < t9Choices.count else { return }
        let c = t9Choices[i]
        if phon != nil {
            if i < t9ChoiceKeys.count { t9PhPins.append(t9ChoiceKeys[i]) }       // 注音 / 粵拼：定下一個音節
        } else {
            t9Pinned = c
        }
        refresh()
    }

    /// 九宮格的數字鍵 2～9
    private func t9Digit(_ d: Int, letter: Character? = nil) {
        assocList = []; assocLearned = []; calcCand = false
        if phon != nil {                 // 注音 / 粵拼：不頂字，最多 24 鍵
            if t9Digits.count < 24 {
                if let l = letter { t9Swipe[t9Digits.count] = l }
                t9Digits += String(d)
            }
        } else {
            // 批次 B：倉頡五代 / 三代按滿 5 鍵、速成按滿 2 鍵後，再按一鍵先上屏第一個候選（頂字）；原來固定 4 鍵
            if NqCj.t9TopsUp(count: t9Digits.count, maxCodes: engine.maxCodes) {
                if !t9Cands.isEmpty { commitT9(0) } else { t9Reset() }
                t9Reset()
                assocList = []; assocLearned = []; calcCand = false
            }
            if let l = letter { t9Swipe[t9Digits.count] = l }   // build-18：划動選定的字母只管這一位
            t9Digits += String(d)
        }
        refresh()
    }

    /// 注音 / 粵拼九宮格的聲調鍵：給前一個音節加聲調，再按換下一個（注音 ˉ ˊ ˇ ˋ ˙、粵拼 1～6），轉完一圈取消。沒打字時不理
    private func t9Tone() {
        guard let ph = phon, let last = t9Digits.last else { return }
        assocList = []; assocLearned = []; calcCand = false
        if let t = Phonetic.t9Tone(last) {
            t9Digits.removeLast()
            if t < ph.t9ToneCount { t9Digits.append(Phonetic.t9ToneMarks[t]) }
        } else if t9Digits.count < 24 {
            t9Digits.append(Phonetic.t9ToneMarks[0])
        }
        refresh()
    }

    /// 批次 B：長按聲調鍵、在彈出的選單直接點選聲調（注音 ˉ ˊ ˇ ˋ ˙、粵拼 1～6）：前一個音節有聲調就換掉，沒有就加上
    private func t9ToneSet(_ n: Int) {
        guard let ph = phon, !t9Digits.isEmpty else { return }
        assocList = []; assocLearned = []; calcCand = false
        t9Digits = Phonetic.t9SetTone(t9Digits, tone: n, count: ph.t9ToneCount)
        refresh()
    }

    /// build-60：英文正在打一個詞（光標前是字母，沒按空格 / 標點）
    private func enMidWord() -> Bool {
        let before = phraseEdit?.text ?? (pxBefore() ?? "")
        guard let c = before.last else { return false }
        return c.isASCII && c.isLetter
    }

    private func refresh() {
        if zzZhuyin && pinyin == nil { zzZhuyin = false; syncNumberRowNow(); rebuildKeys() }     // 2026-12-03：zz 臨時注音結束，回倉頡鍵盤（2026-12-13：數字行按設定加回）
        // build-47：界面已釋放（鍵盤不在螢幕上，例如宿主隱藏時改了文字）：不算候選、不碰視圖，只按現在的編碼更新存檔；重建後 viewWillAppear 會 refresh
        guard !uiReleased else { saveCodeSnapshot(); return }
        let pendingApplied = applyPendingCalc()      // 2026-12-10：引擎上屏（flushOutput → afterCommit 清了聯想）等路徑的「=」結果
        updateLiveCalc(keep: pendingApplied)         // 2026-12-10（用户 21:31）：不打 = 也出結果
        if let p = symPanel { let f = symPanelFrame; if p.frame != f { p.frame = f } }
        computeCands()
        insertEmojiCands()
        bar.setExtras(barExtraItems())  // 2026-11-28：日期 / 時間 / 表情排在編碼條右側
        var code = ""
        if let py = pinyin { code = phon.map { $0.display(py) } ?? ("拼 " + py) }
        else if source == .t9 { code = t9Shown + (cands.isEmpty ? "  空碼" : "") }
        else if source == .engine || source == .guess { code = engine.isLocked ? engine.code + "  空碼" : engine.code }
        if cjPending != nil && cjPendingRed != nil && code.isEmpty { code = cjPendingCode }   // 2026-12-05 鄰鍵矯正：唯一詞先不上屏時也顯示編碼（標紅）
        bar.codeRed = adjRed
        if !cjRun.isEmpty { code = cjRun + (code.isEmpty ? "" : " " + code) }     // 2026-12-03 空格上屏：整句在前
        if useT9 {
            if t9Digits.isEmpty { t9View.setChoices(Self.t9Puncts, punct: true) }
            else { t9View.setChoices(t9Choices, punct: false) }
        }
        if composing { qingHidden = true }              // build-18：一開始打字就藏「青」
        bar.show(cands: cands, code: code, highlightFirst: source == .engine || source == .pinyin || source == .t9 || source == .guess,   // build-52：空碼猜詞第一個 = 空格上屏的那個
                 idle: source == .freq, recording: engine.isRecording, toolsOpen: toolsOpen,
                 showQing: !qingHidden, pinQuestion: chinese && pinQuestion, english: !chinese,
                 atKey: page != 4 && symPanel == nil,   // build-29：標點頁、符號面板本身有 @
                 enTyping: source == .english && enMidWord())   // build-60：只有英文連續打字母時最右才可能是 ⌄
        // 2026-12-10（用户 21:33 / 21:34）：這一鍵的結果來自鄰鍵矯正 / 猜詞（第一個候選是「鄰」或「猜」）時，這一鍵震兩下（變成這種狀態時一次）
        let first = cands.first
        let fuzzy = (source == .guess || source == .engine) && composing && (first?.guess == true || first?.adjacent == true)
        if fuzzy && !lastFuzzy { haptics.fuzzyResult() }
        lastFuzzy = fuzzy
        bar.setClipVisible(clipEnabled)          // build-71
        if let g = grid {
            if cands.count > 1 && source != .freq { g.reload(cands: cands, highlightFirst: source != .assoc && source != .english, theme: theme) }   // build-52：空碼猜詞也高亮第一個
            else { closeGrid() }
        }
        if let e = phraseEdit {
            if editStrip == nil, let root = Optional(content) {
                let s = EditStrip()
                s.save.addAction(UIAction { [weak self] _ in self?.savePhrase() }, for: .touchUpInside)
                s.cancel.addAction(UIAction { [weak self] _ in self?.endPhraseEdit(reopen: true) }, for: .touchUpInside)
                s.paste.addAction(UIAction { [weak self] _ in self?.pasteIntoPhrase() }, for: .touchUpInside)
                root.addSubview(s)
                editStrip = s
                updateHeight()
                view.setNeedsLayout()
            }
            editStrip?.apply(theme: theme, text: e.text, prefix: atEdit != nil ? "@鍵短語：" : "常用語：")
        } else if editStrip != nil {
            editStrip?.removeFromSuperview(); editStrip = nil
            updateHeight()
            view.setNeedsLayout()
        }
        updateReturnKey()
        updateAutoShift()
        saveCodeSnapshot()              // build-46：每次按鍵 / 上屏 / 清空後都會走到這裏
    }

    // MARK: build-46 鍵盤進程被結束後恢復編碼
    /// 存現在的編碼（空、編常用語、九宮格、造詞中 = 刪掉存檔）。只寫鍵盤自己的 UserDefaults.standard 一個字典，不同步 App Group、不 synchronize。
    private func saveCodeSnapshot() {
        guard Self.codeRestoreChecked, !skipCodeSaveOnce else { return }
        guard engine.isComposing, phraseEdit == nil, pinyin == nil, !useT9, !engine.isRecording else { CodeKeeper.save(nil); return }
        let tails = acceptedBefore.isEmpty ? [pxBefore() ?? ""] : acceptedBefore
        CodeKeeper.save(CodeSnapshot(code: engine.code, at: Date(), tails: tails, table: engine.selected, chinese: chinese,
                                     pid: ProcessInfo.processInfo.processIdentifier))
    }

    /// 新進程第一次出現時調用（viewWillAppear，同步）：存的編碼非空、距存時 ≤ 10 秒、碼表與中英相同、光標前文字末尾一致 → 按原編碼重打一遍；
    /// 不論恢復與否都刪掉存檔。重打後編碼對不上（或冒出要上屏的字）就清掉、放棄。
    /// 將出現時宿主有時還沒把光標前文字同步過來（讀到空）：只差文字這一條時先記在 pendingRestore，到 viewDidAppear 再讀一次文字定。
    private func restoreCodeIfFresh(before: String) {
        guard let snap = CodeKeeper.load() else { return }
        CodeKeeper.clear()
        tryRestore(snap, before: before, final: !before.isEmpty)
    }
    /// build-46：等 viewDidAppear 再定的存檔（只在將出現時讀到的光標前文字為空、其餘條件都對時）
    private var pendingRestore: CodeSnapshot?
    /// 返回 true = 恢復了
    @discardableResult private func tryRestore(_ snap: CodeSnapshot, before: String, final: Bool) -> Bool {
        let busy = composing || phraseEdit != nil || !assocList.isEmpty
        let pid = ProcessInfo.processInfo.processIdentifier
        let v = CodeKeeper.decide(snap, table: engine.selected, chinese: chinese, t9: useT9, before: before, pid: pid, busy: busy, now: Date())
        if v != .restore && !final && CodeKeeper.decide(snap, table: engine.selected, chinese: chinese, t9: useT9, before: snap.tails.first ?? "",
                                                         pid: pid, busy: busy, now: Date()) == .restore {
            pendingRestore = snap         // 只差光標前文字（現在讀到空）：出現後再看
            return false
        }
        #if NQ_DIAG
        let age = String(format: "%.1f", Date().timeIntervalSince(snap.at))
        let when = final && pendingRestoreWasUsed ? "（出現時再查）" : ""
        #endif
        guard v == .restore, engine.ready else {
            #if NQ_DIAG
            let why = engine.ready ? v.reason : "碼表沒讀出來"
            CommitDiag.add("放棄恢復編碼「\(snap.code)」：\(why)（距存時 \(age) 秒）\(when)")
            PassiveDiag.note("放棄恢復編碼「\(snap.code)」：\(why)\(when)")
            #endif
            return false
        }
        for ch in snap.code { _ = engine.char(ch, chinesePunct: true) }
        if engine.code != snap.code || engine.hasResult {
            _ = engine.takeResult()
            engine.escape()
            #if NQ_DIAG
            CommitDiag.add("放棄恢復編碼「\(snap.code)」：重打後編碼不一致（距存時 \(age) 秒）\(when)")
            PassiveDiag.note("放棄恢復編碼「\(snap.code)」：重打後編碼不一致")
            #endif
            return false
        }
        assocList = []; assocLearned = []; calcCand = false
        #if NQ_DIAG
        CommitDiag.add("恢復編碼「\(snap.code)」（上一進程存的，距存時 \(age) 秒）\(when)")
        PassiveDiag.note("恢復編碼「\(snap.code)」（距存時 \(age) 秒）\(when)")
        #endif
        return true
    }
    #if NQ_DIAG
    private var pendingRestoreWasUsed = false
    #endif

    /// 打着編碼 / 拼音時去按別的鍵：先把第一個候選上屏
    private func finishComposition() {
        if !t9Digits.isEmpty {
            var guardN = 0
            while !t9Digits.isEmpty, guardN < 20 {
                guardN += 1
                computeT9()
                if !t9Cands.isEmpty { commitT9(0) } else { t9Reset() }
            }
            t9Reset()
        }
        commitCjPending()                 // 念青倉頡
        if pinyin != nil {
            var guardN = 0
            while let py = pinyin, !py.isEmpty, guardN < 20 {
                guardN += 1
                let c = learn.boostPinyin(phonCands(py))
                if let f = c.first { commitPinyin(f.word, used: f.used) }
                else { emit(pyRaw(py)); pinyin = nil }
            }
            pinyin = nil
        }
        if engine.isComposing {
            if engine.candCount > 0 && !engine.isLocked { engine.select(0) }
            else if engine.isLocked && source == .guess && !guessList.isEmpty {
                // build-52b（用户 2026-11-11，= Windows r21b）：空碼猜詞時按標點等別的鍵，先上屏第一個猜詞（和 selectCand 的 .guess 一樣），
                // 不再清掉編碼；沒有猜詞（純空碼）時照舊清掉
                let g = guessList[0], w = engine.toOutput(g)
                engine.escape()
                emit(w)
                engine.record(g)
                afterCommit(w)
            } else { engine.escape() }
            flushOutput()
        }
        engine.escape()
        assocList = []; assocLearned = []; calcCand = false
        if !runCap { commitRun() }        // 2026-12-03 空格上屏：按別的鍵時整句上屏
    }

    /// 1.0.1 鄰鍵糾錯（Keyboard/AdjacentKey.swift 的規則）：只 26 鍵、不在九宮格 / 拼音、碼表是內置 86 / 98 / 新世紀
    private func adjacentWords(excluding: Set<String>) -> [(word: String, code: String)] {
        guard chinese, !useT9, pinyin == nil, page == 0, NqEdition.all.contains(engine.selected),
              Settings.shared.isOn(option("adjFix")),
              let code = engine.locked4() else { return [] }
        return AdjacentKey.pick(code: code, taps: adjTrail.taps, exclude: excluding) { [engine] c in engine.exactWords(c) }
    }

    /// 2026-12-05 鄰鍵矯正（用户《倉頡邻键矫正方案_最终版》，規則在 AdjacentKey.cjPick）：只 26 鍵中文、倉頡五代 / 三代 / 導入詞庫
    /// （速成、注音、粵拼、九宮格不做）；三至五碼、不含 z。何時叫（五碼沒有單字；三、四碼空碼鎖定）由調用方判斷，這裏只再查碼長。
    private func cjAdjacent(_ code: String, exclude: Set<String> = []) -> [AdjacentKey.CjAdj] {
        guard chinese, !useT9, pinyin == nil, page == 0, engine.phonetic == 0, !engine.pinyinTable,
              Settings.shared.isOn(option("adjFix")) else { return [] }
        if !NqTable.isSlot(engine.table) && engine.edition == NqEdition.quick { return [] }
        let full = engine.maxCodes
        guard code.count >= AdjacentKey.cjMinLen, code.count <= min(full, 8) else { return [] }
        if code.count < full && !engine.isLocked { return [] }
        let rank = CjCharRank.shared
        return AdjacentKey.cjPick(code: code, taps: adjTrail.taps, exclude: exclude, lookup: { self.cjExactWords($0) }) { rank.rank($0) }
    }

    /// 2026-12-07 鄰鍵矯正擴到有重碼的碼（用户定，同五筆三、四碼；倉頡從四碼起，一至三碼不做）：
    /// 四碼、五碼（滿碼）有候選、正確候選 + 猜詞（count）不超過 5 個時才試。四碼（短碼）只試觸點那一側的鄰鍵；
    /// 四碼本身沒有字詞、只有往下的逐碼提示時等於四碼空碼，鄰鍵全試（同五筆 hrf 那次修正）；五碼全試。
    /// 只有一個候選：「啟用空格上屏」開着（滿碼不頂字上屏）才出；關着 = 只在有重碼時出（唯一字照常自動上屏 / 空格上屏）。
    /// 空碼（鎖定）和五碼沒有單字仍走 cjAdjacent 原來的時機；九宮格、拼音、速成、注音、粵拼不做；「鄰鍵矯正」關了不做。
    private func cjDupAdjacent(_ code: String, have: Set<String>, count: Int) -> [AdjacentKey.CjAdj] {
        guard chinese, !useT9, pinyin == nil, page == 0, engine.phonetic == 0, !engine.pinyinTable,
              Settings.shared.isOn(option("adjFix")), engine.isComposing, !engine.isAssoc, !engine.isLocked else { return [] }
        if !NqTable.isSlot(engine.table) && engine.edition == NqEdition.quick { return [] }
        let full = engine.maxCodes
        let c = code.lowercased()
        guard c.count >= AdjacentKey.cjDupMinLen, c.count <= min(full, 8), c.allSatisfy({ AdjacentKey.isLetter($0) }), !c.contains("z") else { return [] }
        guard count <= 5 else { return [] }
        if engine.candCount == 1 && !runOn { return [] }
        let sideOnly = c.count < full && !cjExactWords(c).isEmpty
        let rank = CjCharRank.shared
        return AdjacentKey.cjPick(code: c, taps: adjTrail.taps, exclude: have, sideOnly: sideOnly, lookup: { self.cjExactWords($0) }) { rank.rank($0) }
    }

    /// 2026-12-05 鄰鍵矯正：碼表裏編碼正好是 code 的字詞（內置碼表 = Core nq_exact_*；一號 / 二號詞庫 = 導入副本）
    private func cjExactWords(_ code: String) -> [String] {
        if NqTable.isSlot(engine.table) {
            cjImportExact.load(engine.currentImportURL(), decode: ImportDict.decode)
            return cjImportExact.words(code)
        }
        return engine.exactWords(code)
    }

    /// 念青倉頡：拼音狀態的候選——注音 / 粵拼查 Phonetic，否則臨時拼音
    private func phonCands(_ py: String) -> [(word: String, used: Int, exact: Bool)] {
        if let ph = phon { return ph.cands(py) }
        return engine.pinyinCands(py)
    }
    /// 拼音狀態原樣上屏的文字（注音 = 注音符號）
    private func pyRaw(_ py: String) -> String { phon?.raw(py) ?? py }

    private func commitPinyin(_ word: String, used: Int) {
        let out = engine.toOutput(word)
        emit(out)
        engine.record(word)
        learn.usedPinyin(word)
        if var py = pinyin {
            py.removeFirst(min(used, py.count))
            pinyin = py.isEmpty ? nil : py
        }
        afterCommit(out)
    }

    /// 空格上屏：整句上屏
    private func commitRun() {
        guard !cjRun.isEmpty else { return }
        let r = cjRun
        cjRun = ""
        runCap = false
        emit(r)
        afterCommit(r)
    }

    /// 空格上屏（連打）時的字母：這一碼讓編碼變空碼（或被清掉）而之前有候選 → 前面的碼取首選收進 cjRun，這一碼開始下一個字
    /// 2026-12-06（用户：空格上屏時 矯 第五碼按偏直接換字，沒出紅碼和「鄰」）：這一碼讓編碼變空碼、但換鄰鍵有字詞 →
    /// 先不切分，停在空碼列出「鄰」字詞（空格 / 點選取用）；接着再打字母才照舊切分（前面的碼取首選，按偏那一碼開始下一個字）
    private var runHold: (prev: String, code: String)?

    /// 2026-12-06（用户：幾個開關不應彼此屏蔽）：連打自動定下的字也記進 segRaw / segText，
    /// 這樣五碼以內照常走連打（含鄰鍵矯正），超過五碼時整句切分能把前面這些字母一起重切
    private func runKeep(_ r: String, _ code: String) {
        guard segOn, cjRun.hasSuffix(segText), code.allSatisfy({ $0 >= "a" && $0 <= "y" }) else { cjRun += r; return }
        segWriting = true
        cjRun += r
        segWriting = false
        segText += r
        segRaw += code
    }

    private func runChar(_ c: Character) -> Bool {
        if let h = runHold {
            runHold = nil
            if engine.isLocked && engine.code == h.code, let held = h.code.last {
                engine.escape()
                for p in h.prev { _ = engine.char(p, chinesePunct: true) }
                if engine.isComposing && engine.candCount > 0 {
                    engine.select(0)
                    let r = engine.takeResult()
                    if engine.isAssoc { engine.escape() }
                    runKeep(r, h.prev)
                }
                engine.escape()
                _ = engine.char(held, chinesePunct: true)
                adjTrail.keepLast(2)                          // 按鍵記錄只留新編碼的兩碼（held + 這一碼）
            }
        }
        let prev = engine.isComposing && !engine.isLocked && engine.candCount > 0 ? engine.code : ""
        guard engine.char(c, chinesePunct: true) else { return false }
        if !prev.isEmpty && !engine.hasResult && (engine.isLocked || !engine.isComposing) {
            if engine.isLocked && engine.code == prev + String(c) && !cjAdjacent(engine.code).isEmpty {
                runHold = (prev, engine.code)
                return true
            }
            adjTrail.keepLast(1)
            engine.escape()
            for p in prev { _ = engine.char(p, chinesePunct: true) }
            if engine.isComposing && engine.candCount > 0 {
                engine.select(0)
                let r = engine.takeResult()
                if engine.isAssoc { engine.escape() }
                runKeep(r, prev)
            }
            engine.escape()
            return engine.char(c, chinesePunct: true)
        }
        return true
    }

    /// 2026-12-06 整句切分：處理了返回 true / false（引擎結果），nil = 不歸整句切分管（照舊 runChar）
    private func segChar(_ c: Character) -> Bool? {
        guard segOn, cjPending == nil, c >= "a", c <= "y" else { return nil }
        // 2026-12-06（用户：開了切分，打到第五碼成空碼時應出矫正；只有繼續打才不再矫正）：
        // 停住列「鄰」時再打字母 → 連同那五碼整串照常重切
        let hold = runHold
        let live: String
        if let h = hold {
            guard engine.isLocked && engine.code == h.code else { return nil }
            live = h.code
        } else {
            guard !engine.isLocked else { return nil }
            live = engine.isComposing ? engine.code : ""
        }
        guard live.allSatisfy({ $0 >= "a" && $0 <= "y" }), cjRun.hasSuffix(segText) else { return nil }
        let raw = segRaw + live + String(c)
        // 2026-12-06（用户）：超過五碼才啟動切分；五碼以內與只開空格上屏完全一樣（第五碼空碼照常停住列「鄰」）
        guard raw.count > engine.maxCodes, raw.count <= SpaceSeg.maxRaw else { return nil }
        let rank = CjCharRank.shared
        let lookup: (String) -> (word: String, cost: Double)? = { code in
            if let v = self.segCache[code] { return v }
            let v = SpaceSeg.best(self.cjExactWords(code)) { rank.rank($0) }
            self.segCache[code] = v
            return v
        }
        for p in SpaceSeg.plans(raw, lookup: lookup).prefix(5) {
            engine.escape()
            var ok = true
            for ch in p.tail where !engine.char(ch, chinesePunct: true) { ok = false; break }
            guard ok, engine.isComposing, !engine.isLocked, !engine.hasResult, engine.candCount > 0 else { continue }
            let text = p.head.map { engine.toOutput($0.word) }.joined()
            segWriting = true
            cjRun = String(cjRun.dropLast(segText.count)) + text
            segWriting = false
            segText = text
            segRaw = p.head.map { $0.code }.joined()
            adjTrail.keepLast(p.tail.count)
            runHold = nil
            return true
        }
        // 切不出（末段打不出字）：引擎回到原來的碼，交給原來的連打邏輯（空碼有鄰字時照樣停住列「鄰」）
        engine.escape()
        for ch in live { _ = engine.char(ch, chinesePunct: true) }
        runHold = hold
        return nil
    }

    private func insertPlain(_ s: String) {
        emit(s)
        if let c = s.first, s.count == 1 { engine.passed(c) }
        clearAssoc()
        // 2026-12-07 候選欄計算器：「23*4=」照常上屏，結果只作候選（點了補上 92）。2026-12-10 起在 emit 裏算（所有上屏路徑）
        _ = applyPendingCalc()
    }
    /// 2026-12-07：候選欄現在這個聯想是計算結果（點了只上屏，不記常用、不接聯想）
    private var calcCand = false {
        didSet {
            // 2026-12-10：數字頁（候選欄讓給按鍵）/ 符號面板（蓋住候選欄）出結果時讓出候選欄，結果沒了再蓋回去
            if calcCand && page == 3 { numBarSticky = true }
            if calcCand != oldValue && !uiReleased && isViewLoaded && (page == 3 || symPanel != nil) { view.setNeedsLayout() }
        }
    }
    /// 2026-12-10：emit 裏算出的結果，等這一鍵清完聯想後放進候選欄
    private var pendingCalc: String? = nil
    /// 2026-12-10：鍵盤自己上屏過的文字末尾（光標前文字讀不到時給計算器兜底）
    private var calcTail = CalcTail()
    @discardableResult private func applyPendingCalc() -> Bool {
        guard let r = pendingCalc else { return false }
        pendingCalc = nil
        assocList = [Cand(word: r)]; assocLearned = []
        calcCand = true
        return true
    }
    /// 2026-12-10（用户 21:31）：沒在打編碼 / 拼音 / 九宮格時，光標前（鍵盤記的 calcTail，編常用語時是編輯框）末尾是算得出的
    /// 算式（有運算符）就出結果候選，每改一個數字 / 運算符跟着變，算不出就收掉。空格 / 回車照舊，不上屏結果。
    /// keep = 這一輪剛放進 = 的結果（emit 裏用上屏前後文字算的），算式讀不出也不收
    private func updateLiveCalc(keep: Bool) {
        let idle = !engine.isComposing && pinyin == nil && t9Digits.isEmpty
        guard idle, assocList.isEmpty || calcCand else {
            if calcCand && !idle { assocList = []; assocLearned = []; calcCand = false }
            return
        }
        if let r = Calc.live(before: phraseEdit?.text ?? calcTail.text) {
            assocList = [Cand(word: r)]; assocLearned = []
            calcCand = true
        } else if calcCand && !keep {
            assocList = []; assocLearned = []; calcCand = false
        }
    }
    /// 2026-12-10：數字頁出過結果候選後，到離開數字頁為止都露着候選欄（不隨算式算得出 / 算不出來回跳，免得按鍵位置一直變）
    private var numBarSticky = false

    // MARK: keys
    private func handle(_ k: Key) {
        pendingCalc = nil
        NqDiag.handled(k)
        PassiveDiag.keyPressed(composing: composing)
        #if NQ_DIAG
        CommitDiag.codeBeforeKey = engine.isComposing ? engine.code : ""     // build-45：上屏流水
        CommitDiag.add("鍵 \(NqDiag.key) 碼「\(CommitDiag.codeBeforeKey)」")
        LaunchDiag.keyMemory()          // build-46：每鍵存當前內存 / 峯值 / 餘量，進程被結束後新進程能看到
        #endif
        if toolsOpen { toolsOpen = false }
        defer { runCap = false }
        if cjPending != nil {
            // 念青倉頡：唯一字詞 + 猜詞待選時：退格 = 回到少一碼的編碼；空格走 .guess（上屏第一個）；別的鍵先上屏第一個
            switch k.kind {
            case .backspace:
                cjPending = nil
                adjTrail.removeLast()                         // 2026-12-05：退一碼，按鍵記錄也退一個（鄰鍵矯正對齊用）
                engine.escape()
                for c in cjPendingCode.dropLast() { _ = engine.char(c, chinesePunct: true) }
                refresh(); return
            case .space: break
            default: commitCjPending()
            }
        }
        if useT9 && !t9Digits.isEmpty {
            // 九宮格打着數字時：空格 / 退格 / 回車 / 重輸 先歸九宮格
            switch k.kind {
            case .space:
                if !t9Cands.isEmpty { commitT9(0) } else { t9Reset() }
                refresh(); return
            case .backspace:
                t9Digits.removeLast()
                t9Swipe[t9Digits.count] = nil
                if t9Pinned.count > t9Digits.count { t9Pinned = String(t9Pinned.prefix(t9Digits.count)) }
                // 注音 / 粵拼：定下的音節比剩下的字母鍵還長 → 從後面去掉
                let keysLeft = t9Digits.filter { Phonetic.t9Tone($0) == nil }.count
                while !t9PhPins.isEmpty, t9PhPins.reduce(0, { $0 + $1.count }) > keysLeft { t9PhPins.removeLast() }
                if t9Digits.isEmpty { t9Reset() }
                refresh(); return
            case .ret:
                // 注音 / 粵拼：原樣上屏（注音符號 / 粵拼字母）；倉頡類“回車把編碼字母上屏”開着：字母原樣上屏；否則清空
                if let ph = phon { emit(ph.t9Plain(t9Shown)) }
                else if Settings.shared.isOn(option("enterEnglish")) { emit(t9Shown) }
                t9Reset(); clearAssoc()
                refresh(); return
            case .t9clear:
                t9Reset(); refresh(); return
            default: break
            }
        }
        switch k.kind {
        case .t9(let d):
            t9Digit(d)
        case .t9swipe(let d, let l):
            t9Digit(d, letter: l.first)
        case .t9clear:
            clearAssoc(); refresh()
        case .t9tone:
            t9Tone()
        case .t9toneSet(let n):
            t9ToneSet(n)
        case .char(let s) where k.numRow:
            // 2026-12-10 獨立數字行：同數字頁的數字——先上屏正在打的（倉頡編碼 / 注音 / 粵拼 / 九宮格），再輸入數字；不選候選、不進編碼
            finishComposition()
            insertPlain(s)
            refresh()
        case .char(let s):
            if page != 0 {
                finishComposition()
                insertPlain(s)
                refresh()
            } else if chinese && shift == .off, let c = s.first {
                // 念青倉頡：注音（大千鍵）/ 粵拼（字母）——走臨時拼音的狀態（pinyin = 輸入），查 Phonetic
                if let ph = phon, ph.mode == .zhuyin ? Phonetic.isZhuyinKey(c) : (c.isLetter && c.isASCII) {
                    if pinyin == nil {
                        if ph.mode == .zhuyin && Phonetic.isZhuyinTone(c) { return }      // 沒打注音先按聲調：不理
                        pinyin = ""
                        assocList = []; assocLearned = []; calcCand = false
                    }
                    pinyin! += s.lowercased(); assocList = []
                    refresh()
                    return
                }
                if pinyin != nil {
                    if c.isLetter && c.isASCII { pinyin! += s.lowercased(); assocList = [] }
                    refresh()
                    return
                }
                // build-49：碼表選了臨時拼音：沒在打編碼時按字母直接進拼音（不用 zz；z 也是普通拼音字母）
                if engine.pinyinTable && !engine.isComposing && c.isLetter && c.isASCII {
                    pinyin = s.lowercased()
                    assocList = []; assocLearned = []; calcCand = false
                    refresh()
                    return
                }
                // build-44：導入的詞庫把 z 當碼元（拼音詞庫）時 zz 是編碼，不進臨時拼音；86 / 98 的 z 是萬能鍵，照舊
                if NqCj.zzPinyin && c == "z" && engine.code == "z" && !engine.isKey("z") {          // zz：臨時拼音（念青倉頡：關閉，z 是萬能鍵，zz = 兩個萬能碼）
                    engine.escape()
                    pinyin = ""
                    assocList = []
                    refresh()
                    return
                }
                // 2026-12-03（用户）：zz = 臨時注音（大千鍵盤），候選附倉頡碼；注音打完 / 退空就回倉頡
                // 2026-12-04：萬能鍵 z 關閉（engine.zKey）時 z 是碼元，但碼表裏沒有 zz 開頭的碼（只有 zx 符號碼），zz 照樣進臨時注音
                if c == "z" && engine.code == "z" && engine.phonetic == 0 && !engine.pinyinTable && (!engine.isKey("z") || engine.zKey) {
                    engine.escape()
                    if runOn { runCap = true; commitRun() }
                    pinyin = ""
                    zzZhuyin = true
                    syncNumberRowNow()    // 2026-12-13（用户）：大千排不加數字行，鍵盤回到 4 行高
                    assocList = []; assocLearned = []; calcCand = false
                    rebuildKeys()
                    refresh()
                    return
                }
                runCap = runOn
                assocList = []; assocLearned = []; calcCand = false
                let wasIdle = !engine.isComposing
                // 1.0.1 鄰鍵糾錯：記下這個字母按在鍵的哪一側（不是這一下的觸點 = 記成按在中間，四碼對齊時自然不會換它）
                let lc: Character = s.lowercased().first ?? c
                let tap = pendingTap.flatMap { $0.letter == lc ? $0 : nil }
                    ?? AdjTap(letter: lc, left: nil, right: nil, side: 0, depth: 1)
                pendingTap = nil
                adjTrail.add(tap, newCode: wasIdle)
                let cjPre = engine.isComposing ? engine.code : ""
                if runCap ? (segChar(lc) ?? runChar(c)) : engine.char(c, chinesePunct: true) {
                    // 念青倉頡：滿碼唯一自動上屏時，「無重碼猜詞」開着且有猜詞 → 先不上屏，列出 [這個字詞] + 猜詞（最多 9 個）
                    let cjCode = cjPre + String(lc)
                    if !runCap && engine.hasResult && !engine.isComposing && !engine.isRecording {
                        // 2026-12-05 鄰鍵矯正：五碼唯一而那個是詞（沒有單字）→ 有鄰字 / 鄰詞就先不上屏：[那個詞] + 鄰 + 猜詞
                        var adj: [AdjacentKey.CjAdj] = []
                        if cjCode.count == engine.maxCodes && cjCode.count >= AdjacentKey.cjMinLen && !cjCode.contains("z") {
                            let ex = cjExactWords(cjCode)
                            if !ex.isEmpty && !AdjacentKey.hasSingleChar(ex) { adj = cjAdjacent(cjCode, exclude: Set(ex)) }
                        }
                        let g = Settings.shared.isOn(option("guessUniq")) ? cjGuessWords(cjCode, cap: 10) : []
                        if !adj.isEmpty || !g.isEmpty {
                            let r = engine.takeResult()
                            if engine.isAssoc { engine.escape() }
                            let a = adj.filter { engine.toOutput($0.word) != r }
                            let aw = Set(a.map { $0.word })
                            cjPending = [r] + a.map { $0.word } + Array(g.filter { engine.toOutput($0) != r && !aw.contains($0) }.prefix(max(0, 8 - a.count)))
                            cjPendingAdj = a.count
                            cjPendingRed = a.first?.pos
                            cjPendingCode = cjCode
                            refresh()
                            return
                        }
                    }
                    // build-16 保險：沒在打編碼時按第一個字母，引擎說吃掉了，卻既沒有編碼也沒有要上屏的字
                    // （不該發生；“取消空碼鎖定”只會在第二碼以後清編碼），就把字母原樣打出去——26 鍵無論如何都要有反應
                    if wasIdle && !engine.isComposing && !engine.hasResult && engine.candCount == 0 { insertPlain(s); refresh() }
                    else { flushOutput() }
                } else { insertPlain(s); refresh() }
            } else {
                if chinese { finishComposition() }
                insertPlain(s)
                if shift == .once { shift = .off; rebuildKeys() }
                refresh()
            }
        case .punct(let ascii) where ascii != "," && ascii != ".":
            // build-15：iPad 的「、」鍵等：先上屏正在打的，再輸入這個標點
            runCap = runOn && (engine.isComposing || !cjRun.isEmpty)      // 2026-12-03 空格上屏：標點也收進整句
            // build-19：自定義快捷標點鍵位點按設成 ， 。 以外的標點也走這裏（前綴 \u{1} = 原樣輸出，半角 , . 也不轉全角）
            finishComposition()
            insertPlain(ascii.hasPrefix("\u{1}") ? String(ascii.dropFirst()) : ascii)
            refresh()
        case .punct(let ascii):
            // build-52b：空碼猜詞時「，。」鍵先上屏第一個猜詞（finishComposition），再出標點（引擎此時沒有編碼，照常轉成全角）
            runCap = runOn && (engine.isComposing || !cjRun.isEmpty)      // 2026-12-03 空格上屏：標點不頂字上屏，收進整句
            if pinyin != nil || !t9Digits.isEmpty || (source == .guess && !guessList.isEmpty && engine.isLocked) || cjPending != nil { finishComposition() }
            assocList = []
            if let c = ascii.first, engine.char(c, chinesePunct: true) { flushOutput() }
            else { insertPlain(ascii == "," ? "，" : (ascii == "." ? "。" : k.label)); refresh() }   // build-14：「，。」鍵點一下只出 ，
        case .space where runOn && !cjRun.isEmpty:
            // 2026-12-03 空格上屏：正在打的碼取首選，連同前面切好的整句上屏
            runCap = true
            if engine.isComposing || cjPending != nil { finishComposition() }
            runCap = false
            commitRun()
            refresh()
        case .space:
            // 念青倉頡：注音最後一個音節沒打聲調時，空格 = 一聲（加一聲後整串有詞才算；否則照常上屏首選）
            if let py = pinyin, let ph = phon, ph.mode == .zhuyin, let l = py.last, !Phonetic.isZhuyinTone(l),
               ph.cands(py + " ", cap: 1).first?.exact == true {
                pinyin = py + " "
                refresh()
            } else if let py = pinyin {
                if let f = pyCands.first { commitPinyin(f.word, used: f.used) }
                else { emit(pyRaw(py)); pinyin = nil }
                refresh()
            } else if chinese && source == .assoc && !engine.isComposing && Settings.shared.spaceAssoc && !cands.isEmpty && !calcCand {   // 2026-12-10：計算結果不被空格上屏
                // build-19（第 5 條）：設定「空格鍵上屏聯想詞」打開時 = build-13 的行為：空格上屏第一個聯想字詞
                selectCand(0)
            } else if chinese && source == .guess && !guessList.isEmpty {
                // build-52（用户 2026-11-11，= Windows r21）：空碼猜詞時空格上屏第一個猜詞（build-15～51 空格清掉編碼）；
                // 只有一個猜詞時也不自動上屏，等空格 / 點選。沒有猜詞時 source 不是 .guess，空格照舊清掉空碼
                selectCand(0)
            } else if chinese && source == .assoc && !engine.isComposing {
                // build-14：出聯想詞時空格 = 普通空格（聯想詞只能點候選欄選）；打編碼時空格上屏首選不變
                clearAssoc()
                insertPlain(" ")
                refresh()
            } else if chinese && engine.char(" ", chinesePunct: true) { flushOutput() }
            else { insertPlain(" "); refresh() }
        case .backspace:
            if var py = pinyin {
                if py.isEmpty { pinyin = nil } else { py.removeLast(); pinyin = py }
                // build-49：臨時拼音碼表裏退格到空就退出拼音狀態（仍在臨時拼音碼表，下一個字母再進）；zz 進的照舊要多按一次
                if (engine.pinyinTable || engine.phonetic != 0 || zzZhuyin) && pinyin == "" { pinyin = nil }   // 注音 / 粵拼同臨時拼音
                refresh()
            } else if !engine.isComposing && !cjRun.isEmpty {
                cjRun.removeLast()                            // 2026-12-03 空格上屏：退掉整句最後一個字
                refresh()
            } else if engine.isComposing {
                adjTrail.removeLast()                         // 1.0.1 鄰鍵糾錯：退一碼，記錄也退一個
                if engine.backspace() { flushOutput() } else { deleteBack(); refresh() }
            } else {
                clearAssoc()
                deleteBack()
                refresh()
            }
        case .ret:
            commitRun()                                        // 2026-12-03 空格上屏：先上屏切好的整句
            if let py = pinyin {
                emit(pyRaw(py))                                // 回車：字母原樣上屏（注音 = 注音符號）
                pinyin = nil
                clearAssoc()
                refresh()
            } else if engine.isComposing {
                if engine.enter() { flushOutput() } else { insertPlain("\n"); refresh() }
            } else if source == .assoc && chinese {
                clearAssoc()                                   // build-14：聯想欄直接關掉，回車照常發送 / 換行
                finishReturn()
            } else {
                finishReturn()
            }
        case .langSet(let zh):
            // build-29：123 頁左下「中」「英」——回字母鍵盤，中英狀態直接定成按的那個
            finishComposition()
            clearAssoc()
            chinese = zh
            Settings.shared.chinese = chinese
            page = 0; shift = .off
            rebuildKeys()
            refresh()
            view.setNeedsLayout()
        case .lang where page == 4:
            // build-29（用户 2026-10-24）：標點頁的「中英」不切標點，直接回到中文字母鍵盤（原始狀態）
            clearAssoc()
            if !chinese { chinese.toggle() }
            Settings.shared.chinese = chinese
            page = 0; shift = .off
            rebuildKeys()
            refresh()
        case .lang:
            if let py = pinyin { emit(pyRaw(py)); pinyin = nil }
            if !t9Digits.isEmpty { if let ph = phon { emit(ph.t9Plain(t9Shown)) }; t9Reset() }
            if engine.isComposing { engine.commitRaw(); flushOutput() } else { engine.escape() }
            clearAssoc()
            chinese.toggle()
            Settings.shared.chinese = chinese
            shift = .off
            rebuildKeys()
            refresh()
            layoutNow()      // build-36：切中英後馬上無動畫排好，避免新鍵先在舊位置/零大小畫一幀（偶爾“一跳”）
        case .shift:
            autoCapped = false
            let now = Date()
            if shift == .off {
                shift = now.timeIntervalSince(lastShiftTap) < 0.35 ? .lock : .once
            } else if shift == .once && now.timeIntervalSince(lastShiftTap) < 0.35 {
                shift = .lock
            } else {
                shift = .off
            }
            lastShiftTap = now
            rebuildKeys()
        case .symbol(let s) where k.atKey:
            outputRaw(s)                     // 2026-12-13（用户 12:23）：符号页 @ 键长按选出来的（邮箱 / ＠ / @）原样上屏、不记录
        case .symbol(let s) where s.count > 1 && NqPrefs.atEmails.contains(s):
            outputPhrase(s)                  // 2026-12-10 @鍵短語：長按選出來的短語
        case .symbol(let s):
            // 念青倉頡：粵拼打着字母時上滑 1～6 = 聲調
            if let py = pinyin, engine.phonetic == NqTable.jyut, let d = Int(s), s.count == 1, (1...6).contains(d), py.last?.isLetter == true {
                pinyin = py + s
                refresh()
                return
            }
            // 拼音狀態上滑數字：選第幾個候選
            if pinyin != nil, let d = Int(s), s.count == 1 {
                let i = d == 0 ? 9 : d - 1
                if i < pyCands.count { selectCand(i) }
                return
            }
            finishComposition()
            insertPlain(s)
            if shift == .once { shift = .off; rebuildKeys() }
            refresh()
        case .page(let p):
            if !t9Digits.isEmpty { finishComposition() }
            page = p == 1 ? 2 : p                // build-18：第 1 頁已併入「#+=」頁
            shift = .off
            rebuildKeys()
            refresh()                            // build-29：英文 @ 跟着頁面顯示 / 隱藏
            view.setNeedsLayout()                // build-29：123 頁按鍵占上候選欄那一條
        case .symPanel:
            showPunctPage()
        case .moreSymbols:
            showSymbols()
        case .emojiPanel:
            showEmoji()
        case .globe:
            break
        }
    }

    /// 回車鍵的本來作用：編常用語時 = 保存，否則換行 / 發送
    private func finishReturn() {
        if phraseEdit != nil { savePhrase(); return }
        insertPlain("\n")
        // build-18：回車發送 / 換行完成：「青」回來；“什麼”後面固定的「？」也去掉（消息已經發出去了）
        qingHidden = false
        pinQuestion = false
        lastEmitTail = ""
        refresh()
    }

    /// build-13：長按回車 / 發送鍵 = 只換行，不發送。
    /// 正在打編碼 / 拼音時先把第一個候選上屏（和點別的鍵一樣）。編常用語時換行進常用語正文。
    /// 回車鍵是“發送 / 搜索 / 完成”等時插入 \r：微信等程式靠“插入了 \n”來判斷按了發送，\r 在文本框裏同樣顯示為換行
    /// （搜狗等輸入法的做法）；普通“換行”鍵插入 \n。
    private func newlineOnly() {
        click()
        if engine.isComposing || pinyin != nil { finishComposition() }
        clearAssoc()
        if phraseEdit != nil {
            emit("\n")
        } else {
            let t = pxReturnKeyType() ?? .default
            emit(t == .default ? "\n" : "\r")
        }
        refresh()
    }

    /// 移動光標（正數往右），一次挪 n 個字
    private func moveCursor(_ n: Int) {
        guard n != 0, phraseEdit == nil else { return }
        clearAssoc()
        var off = 0
        if n < 0 {
            let before = Array(pxBefore() ?? "")
            for i in 0..<(-n) { off -= i < before.count ? before[before.count - 1 - i].utf16.count : 1 }
        } else {
            let after = Array(pxAfter() ?? "")
            for i in 0..<n { off += i < after.count ? after[i].utf16.count : 1 }
        }
        proxy.adjustTextPosition(byCharacterOffset: off)
        acceptedBefore = []; calcTail.reset()       // build-23：自己挪了光標，下一次 textDidChange 讀到的就是新位置，不算宿主改了文字
        refresh()
    }

    // MARK: candidates
    private func selectCand(_ shown: Int) {
        click()
        let capPrev = runCap
        runCap = runOn && !cjRun.isEmpty          // 2026-12-03 空格上屏：整句沒上屏時點的候選也收進整句
        defer { runCap = capPrev }
        toolsOpen = false
        guard shown >= 0, shown < cands.count else { return }
        // 1.0.1 表情候選：顯示下標 → 原候選下標；點的是表情就直接上屏表情
        var i = shown
        if let m = emojiMap, shown < m.count {
            if let e = m[shown].emoji { commitEmojiCand(e); return }
            i = m[shown].orig
        }
        switch source {
        case .engine:
            if i >= engine.candCount, i - engine.candCount < cjExtra.count {
                // 念青倉頡：重碼後面補的猜詞——直接上屏（同 .guess，不存自造詞）
                let g = cjExtra[i - engine.candCount], w = engine.toOutput(g)
                engine.escape()
                emit(w)
                engine.record(g)
                afterCommit(w)
                closeGrid()
                refresh()
                return
            }
            if i < engine.candCount, case let w = engine.word(i), Engine.simpOnly.contains(w) {
                // 2026-11-28：簡出專用字（𫽋）不經 Core 上屏——免得「智能調頻」把它排到首位，繁體輸出時空格 / 頂字經 Core 出了它
                engine.escape()
                emit(w)
                engine.record(w)
                afterCommit(w)
                closeGrid()
                refresh()
                return
            }
            engine.select(i)
            closeGrid()
            flushOutput()
            return
        case .pinyin:
            commitPinyin(pyCands[i].word, used: pyCands[i].used)
        case .guess:
            // build-15：猜的詞直接上屏（和拼音、聯想上屏一樣，不自動存成自造詞）
            guard i < guessList.count else { return }
            cjPending = nil                // 念青倉頡
            let w = engine.toOutput(guessList[i])
            engine.escape()
            emit(w)
            engine.record(guessList[i])
            afterCommit(w)
        case .t9:
            commitT9(i)
        case .english:
            guard i < enSugs.count else { return }
            let sug = enSugs[i]
            for _ in 0..<sug.deleteCount { deleteBack() }
            emit(sug.insert)
            // build-50：自帶空格的聯想詞上屏後，記下光標前文字；緊接着按標點時吃掉這個空格（見 emit）
            if phraseEdit == nil, sug.insert.hasSuffix(" ") { sugSpaceContext = pxBefore() }
            if let w = sug.learnWord { learn.usedEnglish(w) }
        case .assoc where calcCand:
            // 2026-12-10（用户 21:31）：光標前已經是 = / ＝ 就只補結果，否則補「=結果」
            emit(Calc.insertion(result: cands[i].word, before: phraseEdit?.text ?? calcTail.text))
            clearAssoc()
        case .assoc, .freq:
            let w = cands[i].word
            emit(w)
            engine.record(w)
            afterCommit(w)
        }
        closeGrid()
        refresh()
    }

    private func candMenu(_ shown: Int) {
        let root = content
        guard shown >= 0, shown < cands.count else { return }
        let word = cands[shown].word
        // 1.0.1 表情候選：長按表情不出菜單；其餘換回原候選下標（引擎 / 拼音 / 九宮格按原下標）
        var i = shown
        if let m = emojiMap, shown < m.count {
            if m[shown].emoji != nil { return }
            i = m[shown].orig
        }
        var acts: [(String, () -> Void)] = []
        switch source {
        case .engine:
            if i >= engine.candCount, i - engine.candCount < cjExtra.count {
                // 2026-12-07 念青倉頡：重碼後面補的「鄰」/ 猜詞（不在 Core 的候選裏，不能挪、不能刪）
                let k = i - engine.candCount
                if cjExtraAdj.contains(k), k - cjExtraAdj.lowerBound < adjCodes.count {
                    Toast.show("這是鄰鍵矯正的候選（按到了旁邊的鍵？編碼 \(adjCodes[k - cjExtraAdj.lowerBound])）", in: root, theme: theme)
                } else {
                    Toast.show("這是猜詞庫的詞，覺得常用可以用「造詞」加進自造詞", in: root, theme: theme)
                }
                return
            }
            if engine.isGuess(i) {
                Toast.show("這是猜詞庫的詞，覺得常用可以用「造詞」加進自造詞", in: root, theme: theme)
                return
            }
            if engine.canMove(i) {
                acts.append(("往前挪一位", { [weak self] in
                    guard let self else { return }
                    self.engine.moveUp(i); self.refresh()
                }))
            }
            if engine.isUser(i) {
                acts.append(("刪除這個自造詞", { [weak self] in
                    guard let self else { return }
                    self.engine.deleteUserCand(i); self.refresh()
                    Toast.show("已刪除：\(word)", in: self.view, theme: self.theme)
                }))
            }
            if acts.isEmpty {
                Toast.show("只有同碼的重碼字詞能往前挪，自造詞能刪除", in: root, theme: theme)
                return
            }
        case .assoc:
            guard assocLearned.contains(i), let prev = lastUnit else {
                Toast.show("這個聯想詞來自詞庫，不能調整", in: root, theme: theme); return
            }
            acts.append(("刪除這條聯想記錄", { [weak self] in
                guard let self else { return }
                self.learn.forgetPair(prev, word)
                self.afterCommitRefreshAssoc()
            }))
        case .freq:
            acts.append(("從常用字裏去掉", { [weak self] in
                self?.learn.forgetChar(word); self?.refresh()
            }))
        case .pinyin, .t9:
            Toast.show(source == .t9 ? "九宮格候選不能調整，要調重碼順序請用 26 鍵" : "拼音候選不能調整", in: root, theme: theme)
            return
        case .guess:
            if cjPending == nil, i < adjCount, i < adjCodes.count {
                Toast.show("這是鄰鍵矯正的候選（按到了旁邊的鍵？編碼 \(adjCodes[i])）", in: root, theme: theme)
                return
            }
            if cjPending != nil, i > 0, i <= cjPendingAdj {
                Toast.show("這是鄰鍵矯正的候選（按到了旁邊的鍵？）", in: root, theme: theme)
                return
            }
            Toast.show("這是猜詞庫的詞，覺得常用可以用「造詞」加進自造詞", in: root, theme: theme)
            return
        case .english:
            return
        }
        let m = ActionMenu(title: word, actions: acts, theme: theme)
        m.frame = root.bounds
        m.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        root.addSubview(m)
    }

    /// 刪掉一條連打記錄後重新算聯想（不再記一次學習）
    private func afterCommitRefreshAssoc() {
        rebuildAssocOnly()
        refresh()
    }

    private func rebuildAssocOnly() {
        guard let s = lastUnit, Settings.shared.isOn(option("assoc")) else { return }
        var seen = Set<String>(); var list: [Cand] = []; assocLearned = []
        var tail: [(c: Cand, learned: Bool)] = []          // build-34：聯想靠後詞表的詞最後接上（同 afterCommit）
        let ss = Learn.simplifiedText(s)      // build-54：連打記錄存簡體，按當前簡繁顯示
        for n0 in learn.next(after: s) {
            let n = engine.toOutput(n0)
            guard seen.insert(n).inserted else { continue }
            if Engine.isDemotedWord(ss + n0) { tail.append((Cand(word: n, demote: true), true)); continue }
            assocLearned.insert(list.count); list.append(Cand(word: n))
        }
        do {                                  // build-54：繁體狀態也給詞庫聯想（按簡體查、轉繁顯示）
            let rt = Learn.simplifiedText(recentText)
            var heads = [rt]
            if rt.count == 2 { heads.append(String(rt.suffix(1))) }
            for h in heads {
                for w in engine.pinyinAssoc(h) where w.count > h.count {
                    let r = engine.toOutput(String(w.dropFirst(h.count)))
                    if Engine.isDemotedWord(w) { if seen.insert(r).inserted { tail.append((Cand(word: r, demote: true), false)) }; continue }
                    if list.count < 60, seen.insert(r).inserted { list.append(Cand(word: r)) }
                }
            }
        }
        for t in tail where list.count < 60 {
            if t.learned { assocLearned.insert(list.count) }
            list.append(t.c)
        }
        assocList = list
    }

    private func showGrid() {
        let root = content
        let g = grid ?? CandGridView()
        g.onSelect = { [weak self] i in self?.selectCand(i) }
        g.onLong = { [weak self] i in self?.candMenu(i) }
        g.onClose = { [weak self] in self?.closeGrid() }
        g.reload(cands: cands, highlightFirst: source == .engine || source == .pinyin || source == .t9, theme: theme)
        g.frame = keys.frame
        if g.superview == nil { root.addSubview(g) }
        grid = g
    }
    private func closeGrid() { grid?.removeFromSuperview(); grid = nil }

    // MARK: tools
    private func tool(_ t: String) {
        if t == "cursorEnd" { refresh(); return }    // build-42：鬆開 ◀ / ▶，上面一行按當前狀態重排（不響按鍵聲）
        click()
        if t.hasPrefix("band"), let i = Int(t.dropFirst(4)) { bandShortcut(i); return }   // build-44：iPad 上排快捷鍵
        switch t {
        case "qmark", "excl", "colon":
            // build-43（iPad 上面一行）：？！： 和打標點鍵一樣——打着編碼先上屏（有候選上第一個，空碼清掉），再輸入全角標點
            toolsOpen = false
            finishComposition()
            insertPlain(t == "qmark" ? "？" : (t == "excl" ? "！" : "："))
            refresh()
        case "quotes":
            // build-43：“” 一對，光標放在兩個引號中間（編輯常用語時只追加，不挪光標）
            toolsOpen = false
            finishComposition()
            insertPlain("「」")             // 念青倉頡：繁體引號
            if phraseEdit == nil {
                proxy.adjustTextPosition(byCharacterOffset: -1)
                acceptedBefore = []; calcTail.reset()       // 同 moveCursor：自己挪了光標，下一次 textDidChange 不算宿主改了文字
            }
            refresh()
        case "tools":
            toolsOpen = true
            refresh()
        case "back":
            toolsOpen = false
            refresh()
        case "record":
            // 內購：自造詞屬完整版功能（正在造詞時仍可結束）；鍵盤裏不放購買界面，只提示到主程式解鎖
            guard NqUnlock.isUnlocked || engine.isRecording else {
                Toast.show("自造詞屬完整版功能，請在「念青輸入法」應用中解鎖", in: view, theme: theme); return
            }
            finishComposition()
            engine.toggleRecord()
            flushOutput()
            if engine.isRecording { Toast.show("開始造詞：接着打字，打完點左上角「結束造詞」", in: view, theme: theme) }
        case "trad", "trad2":
            // 2026-12-03 簡繁轉換三檔：工具欄按鈕 不轉換 → 轉為簡體 → 轉為繁體 → 不轉換；候選欄右側簡 / 繁圖標（只在轉換時出）在簡、繁之間切換
            Settings.shared.conv = t == "trad2" ? (Settings.shared.conv == 1 ? 2 : 1) : (Settings.shared.conv + 1) % 3
            if !assocList.isEmpty {
                // 聯想詞跟着轉；改回不轉換時原字形已丟，清掉聯想
                if Settings.shared.conv == 0 { clearAssoc() } else { assocList = assocList.map { var c = $0; c.word = engine.toOutput(c.word); return c } }
            }
            refresh()
            Toast.show(["不轉換", "轉為簡體", "轉為繁體"][Settings.shared.conv], in: view, theme: theme)
        case "phrases":
            showPhrases()
        case "incognito":
            // 2026-12-10：工具欄「無痕」開關（存設定，跨啟動保留）
            NqPrefs.incognito.toggle()
            applyNoTrace(reloadSetting: true)
            refresh()
            Toast.show(NqPrefs.incognito ? "無痕模式：打字不留痕跡" : "已關無痕模式", in: view, theme: theme)
        case "clip":
            showPhrases(tab: 1)
        case "emoji":
            showEmoji()
        case "settings":
            showSettings()
        case "hide":
            dismissKeyboard()
        case "at":
            // build-28：英文狀態候選欄右上角的 @（同按鍵盤上的 @ 鍵：郵箱域名補全照常出）
            handle(Key(kind: .char("@"), label: "@"))
        case "zhat":
            // 2026-12-13（用户）：中文候选栏的 @——单点输入半角 @，原样上屏、不记录
            outputRaw("@")
        case "pinq":
            // build-18：固定的「？」：和打 ？ 一樣——打着編碼時先上屏第一個候選，再輸入全角 ？（隨後「？」消失）
            finishComposition()
            insertPlain("？")
            refresh()
        default: break
        }
    }

    /// build-44（用户 2026-11-01）：iPad 上排快捷鍵第 i 格（PadBandStore）。功能鍵：表情 = 內置表情面板、Tab = 輸入製表符；
    /// 文字：和 build-43 的 ？！：“” 一樣——打着編碼先上屏（有候選上第一個，空碼清掉），再原樣輸入；英文狀態標點換半角
    /// （PadBand.text），、 在英文狀態不顯示也不響應；成對的（“” "" （） 《》 ‘’）插一對、光標放中間（編輯常用語時只追加）。
    private func bandShortcut(_ i: Int) {
        let items = PadBandStore.load()
        guard i >= 0, i < items.count else { return }
        let it = items[i]
        if it == PadBand.emoji { showEmoji(); return }
        toolsOpen = false
        if it == PadBand.tab {
            finishComposition()
            insertPlain("\t")
            refresh()
            return
        }
        guard let text = PadBand.text(it, english: !chinese) else { return }
        finishComposition()
        insertPlain(text)
        if PadBand.pairs.contains(text) && phraseEdit == nil {
            proxy.adjustTextPosition(byCharacterOffset: -1)
            acceptedBefore = []; calcTail.reset()       // 同 moveCursor：自己挪了光標，下一次 textDidChange 不算宿主改了文字
        }
        refresh()
    }

    private func showSettings() {
        let root = content
        let p = SettingsPanel()
        p.build(theme: theme)
        p.onClose = { [weak self] in self?.closePanels() }
        p.onSkin = { [weak self] in
            guard let self else { return }
            self.applyTheme()
            self.settingsPanel?.build(theme: self.theme)
        }
        p.onSkinPack = { [weak self] in          // 1.0.1 皮膚
            guard let self else { return }
            self.applyTheme()
            self.settingsPanel?.build(theme: self.theme)
        }
        p.onCustomColor = { [weak self] in self?.showColorPanel() }
        // build-35：設定裏換了碼表 86 / 98 → 先結束正在打的編碼，再換碼表，重排按鍵（空格上的名字）、刷新候選欄
        p.onEdition = { [weak self] in
            guard let self else { return }
            self.resetComposition(closePanels: false)
            if self.engine.switchEditionIfNeeded() {
                self.t9Reset()
                if Settings.shared.t9 { self.engine.t9Prepare() }
                self.rebuildKeys()
                self.refresh()
            }
            self.settingsPanel?.build(theme: self.theme)
        }
        p.onIncognito = { [weak self] in self?.applyNoTrace(reloadSetting: true) }
        p.onEditAt = { [weak self] i in self?.beginAtEdit(i) }      // 2026-12-13 @键短语：键盘里新增 / 修改
        p.onHaptic = { [weak self] in self?.configureHaptics() }
        p.onLayout = { [weak self] in
            guard let self else { return }
            self.t9Reset()
            if Settings.shared.t9 { self.engine.t9Prepare() }
            self.rebuildKeys()
            self.refresh()
        }
        // build-19：快捷標點鍵位改了 → 重排鍵（「，。」鍵的點按 / 上劃 / 長按一排馬上生效）
        p.onPunctKey = { [weak self] in self?.rebuildKeys() }
        // build-26：預設候選字改了 → 空閒候選欄馬上換（設定關上後看得到）
        p.onIdleChars = { [weak self] in self?.refresh() }
        p.onPadBand = { [weak self] in self?.refresh() }      // build-44：上排快捷鍵改了，候選欄重建那一組
        // 2026-12-07（同五笔）：不再跟手長高（build-19 的 onGrow 不接），打開時一次定到上限
        p.onGrow = nil
        p.frame = root.bounds
        root.addSubview(p)
        settingsPanel = p
        setSettingsHeightOnce(settingsMaxExtra())
        p.frame = CGRect(x: 0, y: 0, width: content.bounds.width, height: layoutMetrics().total)
    }

    /// build-28：左下「符」→ 標點頁（第 4 頁）。中英文標點跟着現在的中英狀態
    private func showPunctPage() {
        if !t9Digits.isEmpty { finishComposition() }
        symChinese = chinese
        click()
        closePanels()
        page = 4; shift = .off
        rebuildKeys()
        refresh()                         // build-29：標點頁右上角不放 @
    }

    /// 完整符號面板（build-28 起從標點頁的「更多」進，分類豎排在左邊；預設分類 = 標點頁現在的中 / 英文）
    private func showSymbols() {
        let root = content
        closePanels()
        let p = GridPanel.symbols()
        // 2026-12-07 改版：頂上一排最近用過；成對括號點 = 一對、光標放中間，長按 = 左半邊
        p.recentFor = { [weak self] in self?.learn.recentSymbols ?? [] }
        let pick: (String, Bool) -> Void = { [weak self] s, pair in
            guard let self else { return }
            self.click()
            self.finishComposition()
            self.insertPlain(s)
            if pair && self.phraseEdit == nil {
                self.proxy.adjustTextPosition(byCharacterOffset: -1)
                self.acceptedBefore = []; self.calcTail.reset()       // 同 moveCursor：自己挪了光標，下一次 textDidChange 不算宿主改了文字
            }
            self.learn.usedSymbol(s)
            self.refresh()
        }
        p.onPick = { s in pick(s, GridPanel.isPair(s)) }
        p.onPickSingle = { s in pick(s, false) }
        p.atChoices = { AtPhrase.barChoices(NqPrefs.atEmails) }           // 2026-12-13（用户 12:23）：符号面板 @ / ＠ 长按 = 同候选栏 @
        p.onPickText = { [weak self] s in self?.click(); self?.outputRaw(s) }      // 原样上屏、不记录
        p.onBack = { [weak self] in self?.gotoPage(4) }                      // build-28：返回標點頁
        p.onNumbers = { [weak self] in self?.gotoPage(3) }
        p.onSwitch = { [weak self] in self?.click(); self?.showEmoji() }      // build-13：符號 → 表情
        p.onDelete = { [weak self] in self?.click(); self?.handle(Key(kind: .backspace, label: "")) }
        p.apply(theme: symTheme)
        p.select(tab: page == 4 && !symChinese ? 1 : 0)
        p.frame = symPanelFrame
        p.clipsToBounds = true
        root.addSubview(p)
        symPanel = p
        refresh()
    }

    /// build-29（用户 2026-10-24）：「更多」符號面板不留候選欄：從候選欄頂到按鍵區底，蓋在兩者上面。
    /// 只用已經排好的 bar / keys 的 frame（常數算出來的），不改容器高度，鍵盤總高不變。
    private var symPanelFrame: CGRect {
        // build-42：候選欄頂上空的那段（iPad 35）不蓋，從候選內容區頂開始
        // 2026-12-10：有計算結果候選（剛在面板裏點了 ＝）時露出候選欄，面板只蓋按鍵區
        let top = bar.isHidden || calcCand ? keys.frame.minY : min(bar.frame.minY + bar.topInset, keys.frame.minY)
        return CGRect(x: keys.frame.minX, y: top, width: keys.frame.width, height: keys.frame.maxY - top)
    }

    /// build-8：各個副佈局之間直接互跳
    private func gotoPage(_ p: Int) {
        click()
        closePanels()
        if page != p { page = p; shift = .off; rebuildKeys() }
        refresh()                         // build-29：離開標點頁 / 符號面板，英文 @ 回到右上角
    }
    private func backToLetters() { gotoPage(0) }

    private func showEmoji() {
        let root = content
        closePanels()
        let p = GridPanel.emoji()
        p.onPick = { [weak self] s in
            guard let self else { return }
            self.click()
            self.finishComposition()
            self.emit(s)
            self.clearAssoc()
            self.learn.usedEmoji(s)
            self.refresh()
        }
        p.onBack = { [weak self] in self?.backToLetters() }
        p.onNumbers = { [weak self] in self?.gotoPage(3) }
        p.onSwitch = { [weak self] in self?.showPunctPage() }                // build-28：表情 → 標點頁
        p.onDelete = { [weak self] in self?.click(); self?.handle(Key(kind: .backspace, label: "")) }
        p.apply(theme: theme)
        p.select(tab: learn.recentEmoji.isEmpty ? 1 : 0)
        p.frame = keys.frame
        root.addSubview(p)
        emojiPanel = p
        refresh()                            // build-29：從符號面板過來時恢復候選欄右上角
    }

    /// build-71：剪貼板記錄開關（設置）；clipEnabled = 開關開着且有完全訪問（沒開完全訪問時入口都藏起來）
    private var clipEnabledSetting: Bool { Settings.shared.isOn(option("clipHistory")) }
    private var clipEnabled: Bool { clipEnabledSetting && hasFullAccess }

    private func showPhrases(tab: Int = 0) {
        let root = content
        closePanels()
        ClipStore.capture(enabled: clipEnabledSetting, fullAccess: hasFullAccess)
        let p = PhrasePanel()
        p.showClipTab = clipEnabled
        p.tab = clipEnabled ? tab : 0
        p.onClipLong = { [weak self] i in self?.clipMenu(i) }
        p.onClearClips = { [weak self] in
            guard let self else { return }
            ClipStore.clearUnpinned()
            self.phrasePanel?.reload(theme: self.theme)
        }
        p.onPick = { [weak self] s in
            guard let self else { return }
            self.click()
            self.finishComposition()
            // 2026-12-10：點剪貼板記錄上屏時去掉網址追蹤參數（常用語是自己寫的，不動）
            self.emit(self.phrasePanel?.tab == 1 ? ClipStore.cleanIfOn(s) : s)
            self.clearAssoc()
            self.closePanels()
        }
        p.onBack = { [weak self] in self?.closePanels() }
        p.onEdit = { [weak self] i in self?.beginPhraseEdit(i) }
        p.onSaveBefore = { [weak self] in
            guard let self, NqUnlock.isUnlocked else { return }     // 內購：自訂常用語
            let before = self.pxBefore() ?? ""
            let line = before.split(separator: "\n", omittingEmptySubsequences: false).last.map(String.init) ?? ""
            let t = String(line.trimmingCharacters(in: .whitespaces).suffix(100))
            if t.isEmpty { Toast.show("游標前面沒有文字", in: self.view, theme: self.theme); return }
            var l = self.learn.phrases
            l.removeAll { $0 == t }
            l.insert(t, at: 0)
            self.learn.phrases = l
            self.phrasePanel?.reload(theme: self.theme)
            Toast.show("已加入常用語", in: self.view, theme: self.theme)
        }
        p.onLong = { [weak self] i in self?.phraseMenu(i) }
        p.reload(theme: theme)
        p.frame = keys.frame
        root.addSubview(p)
        phrasePanel = p
    }

    /// build-71：剪貼板頁長按：置頂 / 取消置頂、存為常用語、刪除
    private func clipMenu(_ i: Int) {
        let root = content
        let l = ClipStore.items
        guard i < l.count else { return }
        let it = l[i]
        let m = ActionMenu(title: String(it.text.prefix(12)), actions: [
            (it.pinned ? "取消置頂" : "置頂", { [weak self] in
                guard let self else { return }
                ClipStore.togglePin(i)
                self.phrasePanel?.reload(theme: self.theme)
            }),
            ("存為常用語", { [weak self] in
                guard let self else { return }
                // 內購：存成常用語屬「自訂常用語」（完整版）
                guard NqUnlock.isUnlocked else { Toast.show("自訂常用語屬完整版功能，請在「念青輸入法」應用中解鎖", in: self.view, theme: self.theme); return }
                let t = it.text.trimmingCharacters(in: .whitespacesAndNewlines)
                var p = self.learn.phrases
                p.removeAll { $0 == t }
                p.insert(t, at: 0)
                self.learn.phrases = p
                Toast.show("已加入常用語", in: self.view, theme: self.theme)
            }),
            ("刪除", { [weak self] in
                guard let self else { return }
                ClipStore.remove(i)
                self.phrasePanel?.reload(theme: self.theme)
            }),
        ], theme: theme)
        m.frame = root.bounds
        m.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        root.addSubview(m)
    }

    /// build-71（用户 2026-11-30）：編常用語時「粘貼」——把系統剪貼板的文字接到正在編的文字後面（要完全取用）
    private func pasteIntoPhrase() {
        guard var e = phraseEdit else { return }
        guard hasFullAccess else {
            Toast.show("貼上要在系統設定裏開啟「允許完全取用」", in: view, theme: theme); return
        }
        guard let s = UIPasteboard.general.string, !s.isEmpty else {
            Toast.show("剪貼板裏沒有文字", in: view, theme: theme); return
        }
        click()
        finishComposition()
        e = phraseEdit ?? e
        e.text = String((e.text + ClipStore.cleanIfOn(s)).prefix(1000))     // 2026-12-10：去網址追蹤參數
        phraseEdit = e
        refresh()
    }

    private func phraseMenu(_ i: Int) {
        let root = content
        // 內購：自訂常用語（編輯、排序、刪除）是完整版功能；鍵盤裏不放購買界面，只提示到主程式解鎖
        guard NqUnlock.isUnlocked else { Toast.show("自訂常用語屬完整版功能，請在「念青輸入法」應用中解鎖", in: view, theme: theme); return }
        guard i < learn.phrases.count else { return }
        let text = learn.phrases[i]
        let m = ActionMenu(title: String(text.prefix(12)), actions: [
            ("編輯", { [weak self] in self?.beginPhraseEdit(i) }),
            ("移到最前", { [weak self] in
                guard let self else { return }
                var l = self.learn.phrases
                guard i < l.count else { return }
                let s = l.remove(at: i); l.insert(s, at: 0)
                self.learn.phrases = l
                self.phrasePanel?.reload(theme: self.theme)
            }),
            ("刪除", { [weak self] in
                guard let self else { return }
                var l = self.learn.phrases
                guard i < l.count else { return }
                l.remove(at: i)
                self.learn.phrases = l
                self.phrasePanel?.reload(theme: self.theme)
            }),
        ], theme: theme)
        m.frame = root.bounds
        m.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        root.addSubview(m)
    }

    private func beginPhraseEdit(_ i: Int?) {
        guard NqUnlock.isUnlocked else { return }       // 內購：自訂常用語（新建按鈕未解鎖時已隱藏）
        finishComposition()
        let l = learn.phrases
        phraseEdit = (index: i, text: (i != nil && i! < l.count) ? l[i!] : "")
        closePanels()
        Toast.show(hasFullAccess ? "用鍵盤打字或點「貼上」，打好點「保存」" : "用鍵盤打字，打好點「保存」", in: view, theme: theme)
    }

    private func savePhrase() {
        guard let e = phraseEdit else { return }
        finishComposition()
        if atEdit != nil { finishAtEdit(save: true); return }          // 2026-12-13 @键短语
        let t = (phraseEdit?.text ?? e.text).trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty {
            var l = learn.phrases
            if let i = e.index, i < l.count { l[i] = t } else { l.insert(t, at: 0) }
            learn.phrases = l
        }
        endPhraseEdit(reopen: true)
    }

    private func endPhraseEdit(reopen: Bool) {
        finishComposition()
        if atEdit != nil { finishAtEdit(save: false); return }         // 2026-12-13 @键短语：取消也回到 @键短语 页
        phraseEdit = nil
        clearAssoc()
        refresh()
        if reopen { showPhrases() }
    }

    // MARK: 2026-12-13（用户）@键短语在键盘里编辑
    /// 正在编辑的 @键短语：index nil = 新增；wasChinese = 开始前是不是中文（编辑时换成英文键盘，结束后换回）
    private var atEdit: (index: Int?, wasChinese: Bool)?
    /// 设置 ›「@键短语」页点了「新增」或某一条：收起设置，换英文 26 键，用常用语那条编辑条打字（键盘扩展里系统键盘弹不出来）
    private func beginAtEdit(_ i: Int?) {
        finishComposition()
        let l = NqPrefs.atEmails
        guard i != nil || l.count < AtPhrase.maxCount else { return }
        closePanels()
        atEdit = (index: i, wasChinese: chinese)
        chinese = false
        page = 0; shift = .off
        phraseEdit = (index: nil, text: (i != nil && i! < l.count) ? l[i!] : "")
        rebuildKeys()
        refresh()
        Toast.show("用英文鍵盤打出短語（如電郵），打好點「保存」", in: view, theme: theme)
    }
    /// 保存（save）或取消：写回 NqPrefs.atEmails（AtPhrase.normalize：去空白、去重、最多 5 个），换回原来的中英，回到 @键短语 页
    private func finishAtEdit(save: Bool) {
        guard let a = atEdit else { return }
        let t = (phraseEdit?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if save && !t.isEmpty {
            var l = NqPrefs.atEmails
            if let i = a.index, i < l.count { l[i] = t } else if l.count < AtPhrase.maxCount { l.append(t) }
            NqPrefs.atEmails = l
        }
        atEdit = nil
        phraseEdit = nil
        chinese = a.wasChinese
        page = 0; shift = .off
        clearAssoc()
        rebuildKeys()
        refresh()
        showSettings()
        settingsPanel?.openAtPhrases()
    }

        /// 自定義顏色（build-8）：蓋在按鍵區上，候選欄和麪板本身就是實時預覽
    private func showColorPanel() {
        let root = content
        closePanels()
        Settings.shared.skin = 3
        applyTheme()
        let p = ColorPanel()
        p.onChange = { [weak self] in
            guard let self else { return }
            self.applyTheme()
            self.colorPanel?.apply(theme: self.theme)
        }
        p.onDone = { [weak self] in self?.closePanels() }
        p.apply(theme: theme)
        p.frame = keys.frame
        root.addSubview(p)
        colorPanel = p
    }

    private func closePanels() {
        colorPanel?.removeFromSuperview(); colorPanel = nil
        if settingsPanel != nil {
            // build-19：先在面板還在時動畫縮回原高度，再拿掉面板（高度變化不動編碼）
            // build-24：出現過程中（firstFrameGuard）不做動畫，一步回到原高度
            resetSettingsHeight(animated: !firstFrameGuard)
            settingsPanel?.removeFromSuperview(); settingsPanel = nil
            let numRowChanged = syncNumberRow()  // 2026-12-10 獨立數字行：設定面板開着時不改高度，關面板這一步一起改
            updateHeight()
            rebuildKeysIfNeeded(force: false)    // build-54：「中文鍵盤字母大寫」改了 → 關設定時重排鍵帽
            if numRowChanged { applyTheme(refreshing: false); view.setNeedsLayout() }   // 皮膚背景圖 拉伸 ↔ 等比裁切
        }
        symPanel?.removeFromSuperview(); symPanel = nil
        emojiPanel?.removeFromSuperview(); emojiPanel = nil
        phrasePanel?.removeFromSuperview(); phrasePanel = nil
        closeGrid()
        refresh()
    }
}

/// 2026-12-10（用户）：震動反饋 關 / 輕 / 中 / 重。每個鍵按下時一下（同系統鍵盤），UIImpactFeedbackGenerator 級別變了才新建、
/// 只在那時 prepare 一次，按鍵時不分配任何東西。沒有完全訪問時（系統不給擴展震動）什麼都不做。
/// 鄰鍵矯正 / 猜詞：這一鍵震兩下（按下時的一下 + 結果出來時補一下，兩下相隔約 70 ms；按得久的話第二下在結果出來時馬上補）。
final class KeyHaptics {
    private var gen: UIImpactFeedbackGenerator?
    private var level = -1
    private var downAt: CFTimeInterval = 0
    private var pending = false
    static let gap: CFTimeInterval = 0.07

    func configure(level l: Int, allowed: Bool) {
        let want = allowed ? min(3, max(0, l)) : 0
        guard want != level else { return }
        level = want
        switch want {
        case 1: gen = UIImpactFeedbackGenerator(style: .light)
        case 2: gen = UIImpactFeedbackGenerator(style: .medium)
        case 3: gen = UIImpactFeedbackGenerator(style: .heavy)
        default: gen = nil
        }
        gen?.prepare()
    }

    func keyDown() {
        guard let g = gen else { return }
        downAt = CACurrentMediaTime()
        g.impactOccurred()
    }

    /// 這一鍵的結果來自鄰鍵矯正 / 猜詞：補第二下，湊成兩下
    func fuzzyResult() {
        guard let g = gen, !pending else { return }
        let wait = Self.gap - (CACurrentMediaTime() - downAt)
        if wait <= 0.005 { g.impactOccurred(); return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            self.pending = false
            self.gen?.impactOccurred()
        }
    }
}

#if NQ_DIAG
/// build-24 診斷：CADisplayLink 的目標（弱引用控制器，控制器釋放後自己停）
private final class FrameProbeTarget: NSObject {
    weak var owner: KeyboardViewController?
    init(_ o: KeyboardViewController) { owner = o }
    @objc func tick(_ link: CADisplayLink) {
        if let o = owner { o.probeTick() } else { link.invalidate() }
    }
}
#endif
