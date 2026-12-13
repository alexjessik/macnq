import UIKit

/// 键盘的根视图。实现 UIInputViewAudioFeedback 才能放系统按键声。
/// build-12：不再报 intrinsicContentSize（高度只由一个约束决定，见 KeyboardViewController 的“高度”一节）。
final class NqInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
    /// build-79 启动记录：根视图挂上 / 离开窗口、换父视图时告诉控制器（只记录，不改任何东西）
    var onMove: ((String) -> Void)?
    override func didMoveToWindow() {
        super.didMoveToWindow()
        onMove?(window == nil ? "根视图离开窗口 didMoveToWindow(nil)" : "根视图进窗口 didMoveToWindow")
    }
    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        onMove?(superview == nil ? "根视图离开父视图" : "根视图进父视图 \(String(describing: type(of: superview!)))")
    }
}

/// build-22：安全读取输入框标识。
/// UITextDocumentProxy.documentIdentifier 在 Swift 里声明为非可选 UUID，但宿主收起键盘、输入框已销毁时
/// ObjC 实际返回 nil，Swift 的 UUID 桥接（_unconditionallyBridgeFromObjectiveC）遇到 nil 直接 SIGTRAP。
/// build-23：不再用 KVC（value(forKey:)）。改成 ObjC 运行时直接发消息：responds(to:) 确认有这个方法，
/// perform(_:) 拿到的是 Unmanaged<AnyObject>?——方法返回 nil 就是 Swift 的 nil，不经过非可选 UUID 的桥接，不会崩；
/// 返回的是 NSUUID 就转成 UUID。全工程只许用它（tools/test/lint_hittest.py 守卫）。
extension UITextDocumentProxy {
    var safeDocumentID: UUID? {
        let sel = NSSelectorFromString("documentIdentifier")
        guard let o = (self as AnyObject) as? NSObject, o.responds(to: sel),
              let r = o.perform(sel)?.takeUnretainedValue() else { return nil }
        return (r as? NSUUID).map { $0 as UUID }
    }
    #if NQ_DIAG
    /// 诊断版：build-22 的 KVC 读法，只用来和 safeDocumentID 对照（记录里“KVC 有 / nil”）
    var kvcDocumentID: UUID? {
        guard let o = (self as AnyObject) as? NSObject,
              o.responds(to: NSSelectorFromString("documentIdentifier")) else { return nil }
        return (o.value(forKey: "documentIdentifier") as? NSUUID).map { $0 as UUID }
    }
    #endif
}

/// 念青五笔键盘
final class KeyboardViewController: UIInputViewController {
    #if NQ_DIAG
    /// build-20 诊断版：放在第一个，属性初始化一开始就记时间（控制器段的起点）
    /// build-21：按控制器实例记录（每个实例一行，deinit 时没出现过 = 建好但未出现就被释放）
    private let diagInst = LaunchDiag.Instance()
    private var diagTraits: LaunchDiag.Traits {
        return LaunchDiag.Traits(keyboardType: pxKeyboardType()?.rawValue, returnKeyType: pxReturnKeyType()?.rawValue, secure: pxSecure())
    }
    #endif
    // build-20 冷启动：控制器创建（viewDidLoad 之前）时不读文件、不碰设置、不建视图。
    // 下面这些都改成 lazy，第一次用到（viewDidLoad 里）才建；Learn（读 learn.json）在 viewDidLoad 末尾放到后台先载入。
    private let engine = Engine.shared
    private lazy var learn = Learn.shared
    /// 2026-12-06 启动记录（StartupLog，正式版也有）：本进程第几个控制器
    private let logSeq: Int = {
        let n = StartupLog.nextSeq()
        if n == 1 {
            // build-79：进程里最早能记的点 = 键盘二进制映像载入（Core/nqcore.c 的 constructor，dyld 载入时；扩展本身没有 App Group 读取早于这里）
            let img = nq_image_load_time()
            if img > 0 { StartupLog.mark(String(format: "映像载入（静态初始化）于进程启动后 +%.0fms", (img - StartupLog.processStart) * 1000)) }
        }
        StartupLog.mark("控制器 init 实例#\(n)")
        StartupLog.startHeartbeat("实例#\(n)")          // build-79：从 init 起 15 秒，每 0.5 秒一条心跳
        return n
    }()
    /// build-79：控制器 init 的时刻（前 15 秒详细记生命周期）
    private let initAt = CACurrentMediaTime()
    /// build-79 极简键盘（诊断）：loadView 时按主程序开关定；开时只有纯色根视图 + 高度约束 + 「切换键盘」，其余一概不做
    private var minimal = false
    /// build-79：textDocumentProxy 的属性读取是否已放开。init / loadView / viewDidLoad / viewWillAppear / 首次排版一律不读
    /// （跨进程，可能卡住）；viewDidAppear、textWillChange / textDidChange、按下按键、将出现后 2.5 秒兜底 才放开；已消失后关回。
    private var proxyOpen = false
    private var pxReads = 0
    /// 放开之前用上一次读到的值（整个进程一份）
    private static var pxLastKeyboardType: UIKeyboardType?
    private static var pxLastReturnKeyType: UIReturnKeyType?
    private static var pxLastAppearance: UIKeyboardAppearance?
    private static var pxLastGlobe = true
    private var lifeLogged = 0
    /// 2026-12-06 搜索框冷启动卡死：「出现中」= 从 loadView / 将出现 到 已出现后 0.5 秒（以及将消失之后）。
    /// 这段时间宿主正在做键盘的呈现转场（Reddit 搜索：推入搜索页 + 键盘一起升起），系统给根视图的高度是过渡值；
    /// 我们在这期间一律不摘装高度约束（reassertHeight）、不排校正，只记录。转场结束（已出现 + 0.5 秒）才核对一次，
    /// 真不对再按原规则校正。见 settleAfterAppear / checkHeight / reassertHeight。
    private var presenting = true
    private var settleToken = 0
    private var suppressedThisAppear = 0
    private var logLastH: CGFloat = -1
    private var logLastW: CGFloat = -1
    // build-47：候选栏 / 按键区 / 九宫格 键盘消失后释放（releaseUI），同一控制器再出现时按当前状态重建（rebuildUIIfReleased）。
    // 平时由 buildUI 建；下面的访问器只是保险（万一界面已放掉时有代码读到，就临时建一个不挂上去的，不会崩）。
    // 界面已放掉时会被调到的入口（textDidChange、外观变化、排版等）都先看 uiReleased，不去碰它们。
    private var _bar: CandidateBar?
    private var _keys: KeyboardView?
    /// build-15：中文九宫格（设置里选“九宫格”时代替 26 键的字母页）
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
    /// build-47：本控制器的界面已释放（键盘不在屏幕上）
    private var uiReleased = false
    /// build-47：在“将出现 → 已消失”之间（这期间绝不释放界面）
    private var showing = false
    /// build-47：最近一次“将出现”的序号（整个进程递增），别的控制器出现时用来判断谁是旧的
    private var appearSeq = 0
    private static var appearCounter = 0
    /// build-47：释放时开着的面板（同一输入框保留时重开）
    private var releasedPanel = UIRelease.Panel.none
    /// 2026-12-06 搜索框卡死：最近一次出现 / 消失回调（过时的“已消失”不放界面，见 UIRelease.disappearIsStale）
    private var appearPhase = UIRelease.Phase.none
    /// 2026-12-06：每次“已消失”加一；延迟释放时用来确认期间没有新的出现 / 消失
    private var disappearToken = 0
    /// 2026-12-06：textDidChange 防重入（宿主在我们处理时又同步改文字）
    private var inTextDidChange = false
    /// build-47：本进程里的控制器（弱引用，不延长寿命）
    private static let controllers = NSHashTable<KeyboardViewController>.weakObjects()
    /// build-47：宿主回前台的通知观察者装上了没有（释放界面时摘下，重建时装回）
    private var observing = false
    private var grid: CandGridView?
    private var settingsPanel: SettingsPanel?
    private var symPanel: GridPanel?
    private var emojiPanel: GridPanel?
    private var phrasePanel: PhrasePanel?
    private var addWordPanel: AddWordPanel?      // 2026-12-11 键盘里「加词」
    private var editStrip: EditStrip?
    private var colorPanel: ColorPanel?
    private var heightConstraint: NSLayoutConstraint?
    /// build-80：恢复 build-25 的 sizer（第二条腿），并把 nq.keyboardHeight 改回 required。
    /// build-79 去掉 sizer + 改 999 后，根视图上再没有 required 的“要的高度”，系统的 UIView-Encapsulated-Layout-Height
    /// 每次都压过我们，量出来的就是上一次的封装高，越叠越高（和 build-7～11 用 999 时的老问题一样；极简键盘不动常数也涨，证明不是面板改 constant）。
    /// 看不见的布局参考：高 = 要的高度（required）、贴根视图底 / 左右（required）、顶贴根视图（999）。
    private let sizer = UILayoutGuide()
    private var sizerHeight: NSLayoutConstraint?
    /// build-80：给根视图装两条腿（nq.keyboardHeight required + sizer），loadView 和极简键盘共用。只装一次，之后只改常数。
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
    /// build-80：两条腿的常数一起改（变了才改），返回是否改了
    @discardableResult
    private func setHeightConstant(_ t: CGFloat) -> Bool {
        var changed = false
        if let c = heightConstraint, abs(c.constant - t) > 0.5 { c.constant = t; changed = true }
        if let c = sizerHeight, abs(c.constant - t) > 0.5 { c.constant = t; changed = true }
        return changed
    }
    /// build-12：所有内容都放在这个容器里（按 frame 摆），高度 = 要的高度。
    /// 子视图的大小只由 layoutMetrics() 算出的常数决定，和根视图现在多高无关，量高度时不会把系统给的高度“回灌”回去。
    /// build-24：容器不再用 Auto Layout（build-12～23 是 高=要 + 贴底 + 顶边 999）。frame 在 loadView 就按最终大小定好，
    /// 之后只在 viewWillLayoutSubviews 用 FirstFrame.contentFrame 算（根视图比要的矮时贴顶、比要的高时贴底），
    /// 根视图被系统改大小时容器不跟着自动挪（autoresizing 只跟宽度），不会出现“候选栏伸出上沿、下面空一截”的一帧。
    private lazy var content = TouchDiagView()     // build-17：顺便记下按键区触摸落到谁（关于页显示）
    /// build-24：从 loadView 到 viewDidAppear（每次出现都是）期间排版不做动画（宿主的出现动画里排版也一步到位）
    private var firstFrameGuard = true

    private enum Shift { case off, once, lock }
    /// 用户 2026-11-17：英文状态自动大写（同系统键盘）。shift 是我们自动开的 .once 时为 true；条件不再满足就自动关回去
    private var autoCapped = false
    private var chinese = true            // build-20：viewDidLoad 里才读 Settings.shared.chinese（UserDefaults）
    private var page = 0 { didSet { if page != 3 { numBarSticky = false } } }                  // 0 字母  1 数字符号  2 更多符号  3 九宫格数字（build-8）  4 标点页（build-28，左下「符」）
    /// build-28：标点页显示中文标点还是英文标点（进标点页时 = 当前中英状态，页内「中英」键只切这个，不改键盘的中英状态）
    private var symChinese = true
    private var shift = Shift.off
    private var lastShiftTap = Date.distantPast
    private var theme = Theme.classic

    // MARK: build-6 状态
    /// 候选栏现在显示的是什么
    private enum Source { case engine, pinyin, assoc, freq, english, guess, t9 }
    private var source = Source.freq
    private var cands: [Cand] = []
    /// build-13：英文状态的候选（单词补全 / 网址 / 邮箱域名 / 域名后缀）
    private var enSugs: [EnSug] = []
    /// 临时拼音：nil = 不在拼音状态；"" = 刚按了 zz
    /// build-49：码表选「临时拼音」时，中文 26 键没在打编码时按字母直接进拼音状态（pinyin = 那个字母），退格到空就回到 nil
    private var pinyin: String?
    /// build-49：九宫格的 t9Py 按这个跟随码表：切到临时拼音 → 九宫格默认拼音；切回别的码表 → 默认五笔（只在变化时改，平时左上键照常切换）
    private var t9PyFollowsTable: Bool?
    private var pyCands: [(word: String, used: Int)] = []
    /// 连续联想
    private var assocList: [Cand] = []
    private var assocLearned: Set<Int> = []      // 哪些联想词来自“连打记录”（长按可以删）
    private var lastUnit: String?                // 上一次上屏的字 / 词（只算汉字）
    private var recentText = ""                  // 最近上屏的两个汉字
    private var toolsOpen = false
    /// build-15：空码猜词（四码空码时）
    private var guessList: [String] = []
    /// 1.0.1 邻键纠错：guessList 前 adjCount 个是「邻」词（其余是「猜」）；adjCodes 是它们换过邻键后的编码
    private var adjCount = 0
    private var adjCodes: [String] = []
    /// 2026-12-06 邻键矫正：编码栏要标红的第几码（第一个「邻」词换掉的那一码，0 起）；nil = 不标
    private var adjRed: Int?
    /// 2026-12-07 邻键矫正（有重码的三、四码）：source = .engine 时候选栏第 i 个 = engMap[i]：≥ 0 是引擎候选下标，< 0 是 engAdj[-1 - 值]；
    /// 没插「邻」= nil（下标照旧）
    private var engMap: [Int]?
    private var engAdj: [(word: String, code: String)] = []
    /// 1.0.1：26 键中文五笔最近打进编码的字母和触点（AdjTrail）；pendingTap = KeyboardView 刚报的那一下，handle(.char) 里用掉
    private var adjTrail = AdjTrail()
    /// 1.0.1 表情候选：插了表情时，候选栏第 i 个 = emojiMap[i]：(原候选下标, 表情或 nil)；没插表情 = nil（下标照旧）
    private var emojiMap: [(orig: Int, emoji: String?)]?
    private var pendingTap: AdjTap?
    /// build-15：九宫格。t9Digits = 按下的数字键（'2'～'9'），t9Pinned = 在左栏定下来的前几位字母，
    /// t9Py = 九宫格拼音（左上键切换），t9Cands = 现在的候选（词、用掉几位数字），t9Choices = 左栏（编码 / 音节）
    private var t9Digits = ""
    private var t9Pinned = ""
    private var t9PyWubi = false                 // 九宫格拼音（五笔版左上键切换 / 跟临时拼音）
    /// 2026-12-13（用户）念青拼音：九宫格跟方案走——全拼 / 双拼 = 拼音（Core/nqpy.c）；一号 / 二号词库 = 码表九宫格
    ///（照五笔九宫格 nq_t9w_*：数字键展开成码表编码、左栏 = 编码、编码栏 = 第一个编码），自造词 / 词序用词库自己的文件夹
    private var t9Py: Bool { NqApp.pinyinOnly ? !t9Table : t9PyWubi }
    /// 念青拼音选着一号 / 二号词库（C 码表引擎开着）：九宫格走码表
    private var t9Table: Bool { SlotT9.usesTable(pinyinOnly: NqApp.pinyinOnly, pinyinTable: engine.pinyinTable) }
    /// 念青拼音的拼音九宫格（nqpy：分词键、音节左栏、整句、调频）
    private var t9Nq: Bool { NqApp.pinyinOnly && !t9Table }
    private var t9Cands: [(word: String, used: Int)] = []
    private var t9Choices: [String] = []
    private var t9Shown = ""                     // 编码条上显示的字母
    private var useT9: Bool { chinese && page == 0 && Settings.shared.t9 }   // 2026-12-10 念青拼音也有九宫格（全拼 Core/nqpy.c；一号 / 二号词库走码表，见 t9Table）
    /// 九宫格没打字时左栏的标点
    private static let t9Puncts = ["，", "。", "？", "！", "、", "：", "；", "…", "～", "“", "”", "（", "）", "《", "》", "·", "@", "/"]
    /// 打着编码 / 拼音 / 九宫格数字
    private var composing: Bool { engine.isComposing || pinyin != nil || !t9Digits.isEmpty }

    /// build-18（第 6 点）：「青」标志——开始打字后藏起来，按回车发送 / 换行后才回来（也防打字时误碰 Q 键上方）
    private var qingHidden = false
    /// build-18（第 8 点）：上屏过“什么 / 什麼 / 甚麼”以后，候选栏最右边固定一个「？」，直到上屏 ？ 或按回车发送
    private var pinQuestion = false
    private var lastEmitTail = ""                // 最近上屏文字的最后一个字（“什”“么”分两次上屏也认得）
    /// build-18（第 7 点）：九宫格划动选定的字母（第几位数字 → 字母）
    private var t9Swipe: [Int: Character] = [:]
    /// build-23：上次看到的输入框（ID、光标前文字、时间）。编码在 Engine.shared 里整个进程一份，所以这个记录也整个进程一份
    /// （换 App 时 iOS 常新建控制器，旧写法每个控制器一份 lastDoc，新控制器 lastDoc == nil 就把上一个 App 的编码留下了）。
    /// 保留 / 清空的规则在 KeepRule.swift（单元测试 tools/test/keeprule）。
    private static var lastField: FieldMark?
    /// build-46：本进程第一次出现时查过存的编码没有（只查一次；查之前不存，免得 viewDidLoad 里的刷新把上一个进程存的删掉）
    private static var codeRestoreChecked = false
    /// build-46：第一次出现那次 refresh 不存（恢复后存档按用户要求删掉，下一键再存）
    private var skipCodeSaveOnce = false
    /// build-23：我们自己知道的“光标前文字现在应该是”的几种（上次看到的、自己上屏 / 删字前后），textDidChange 时用来
    /// 判断是不是宿主改了文字（发送后清空等）。nil 元素不存；空数组 = 不知道（不判断）。
    private var acceptedBefore: [String] = []
    private var ownerID: Int { ObjectIdentifier(self).hashValue }

    /// 正在编辑的常用语（index nil = 新建）
    /// build-79：进 / 出编辑常用语时高度变（多一条编辑条），以前靠 viewWillLayoutSubviews 里的 updateHeight 跟上，现在在这里直接改常数
    private var phraseEdit: (index: Int?, text: String)? {
        didSet {
            if phraseEdit == nil { wordEditStep = nil }
            if (oldValue == nil) != (phraseEdit == nil), isViewLoaded, !minimal { updateHeight() }
        }
    }
    /// 2026-12-11（用户定）键盘里「加词」：用常用语那条编辑条打字 / 粘贴。word = 正在打要加的词，code = 正在打自定编码（字母原样进来，不进拼音）
    private enum WordEditStep { case word, code }
    private var wordEditStep: WordEditStep?
    /// 加词的草稿（面板关了再开还在；保存后清掉）
    private var wordDraft = AddWordPanel.Model()

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    /// build-40（iPad 顶栏，诊断 build-37～39，2026-11-01）：iPadOS 的系统顶栏（撤回/重做/标记文字，或系统候选/图标）
    /// 位置系统不告诉我们（安全区 0、窗口 = 根视图、上层同高）。build-37～39 顺着系统给的多余高度“让位”
    /// （375 → 让 55 仍叠；430 → 让 110 空两行），都不对；只有 485 时我们重新激活高度约束、系统改回 320、键顶 50 显示正确（build-42 起 iPad 候选栏 85：竖 355、键顶 85）。
    /// 所以 build-40 去掉让位：iPad 根视图只要不是要的高度（竖屏 320 / 横屏缓存值），一律重新激活高度约束请系统改回，
    /// 打字中系统顶栏换样子时也一样（viewDidLayoutSubviews / 外观变化 / 转屏）。候选栏永远在我们视图顶上，不加顶部空白。
    /// 约束要的根视图高度 = 键盘本身（不再加任何让位）
    private func targetHeight() -> CGFloat {
        #if DEBUG && targetEnvironment(simulator)
        return layoutMetrics().total + debugNudge      // build-75 实验（正式包没有这一项）
        #else
        return layoutMetrics().total
        #endif
    }
    #if DEBUG && targetEnvironment(simulator)
    private var debugNudge: CGFloat = 0
    #endif
    /// build-40 防死循环（只 iPad）：最近 5 秒最多重新激活 6 次；超过就等窗口滑过去（仍按 fixInterval 退避）
    private var padReassertTimes: [Date] = []
    private static let padReassertWindow: TimeInterval = 5
    private static let padReassertMax = 6
    private func padReassertAllowed() -> Bool {
        let now = Date()
        padReassertTimes.removeAll { now.timeIntervalSince($0) > Self.padReassertWindow }
        return padReassertTimes.count < Self.padReassertMax
    }

    #if NQ_DIAG
    // build-20 诊断版：记控制器 init 结束的时间（系统用哪个 init 都记）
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
        StartupLog.mark("控制器释放 实例#\(logSeq)")
        // build-74（用户 2026-11-30 同意）：iOS 重用键盘进程时每次新建控制器，旧控制器释放了，但系统还拿着它的根视图——
        // 模拟器 heap 实测每重开一次多一套 NqInputView + 候选栏 + 皮肤图（6 次从 30.6M 涨到 44.3M）。
        // 控制器释放时把根视图里的东西拆掉，只剩一个空壳给系统拿着。根视图那时已不归任何控制器显示，拆了不影响新键盘。
        guard let v = viewIfLoaded else { return }
        let strip = { for s in v.subviews { s.removeFromSuperview() }; v.layer.contents = nil }
        if Thread.isMainThread { strip() } else { DispatchQueue.main.async(execute: strip) }
    }

    // MARK: life cycle
    override func loadView() {
        #if NQ_DIAG
        diagInst.loadView()
        #endif
        // build-79：完全访问 / 极简开关在这里就定（读的耗时记下来）；StartupLog 也在这里就能写 App Group，不必等 viewDidLoad
        let t0 = CACurrentMediaTime()
        let full = hasFullAccess
        let t1 = CACurrentMediaTime()
        StartupLog.groupAllowed = full
        minimal = full && StartupLog.minimalEnabled
        let t2 = CACurrentMediaTime()
        StartupLog.mark(String(format: "loadView 实例#%d 完全访问%@（%.1fms）极简%@（读开关 %.1fms）", logSeq, full ? "是" : "否", (t1 - t0) * 1000,
                               minimal ? "是" : "否", (t2 - t1) * 1000))
        SharedPrefs.groupAllowed = full          // 2026-12-07：下面读键盘高度设置前先定（viewDidLoad 里再设一次，值相同）
        KeyboardGeometry.keyScale = { NqPrefs.keyScale(landscape: $0) }     // 2026-12-07 键盘高度（设置里调）
        // 2026-12-12（用户）：iPhone 竖屏按键区高度 = 原生键盘的（只按屏幕尺寸和系统版本算的常数，不读 view.bounds，见 NativeGeometry.swift）
        KeyboardGeometry.phonePortraitKeys = { rows in
            let sc = UIScreen.main.bounds
            guard NativeGeometry.applies(isPad: UIDevice.current.userInterfaceIdiom == .pad, screenWidth: sc.width, screenHeight: sc.height) else { return nil }
            return NativeGeometry.metrics(screenWidth: sc.width, screenHeight: sc.height,
                                          osMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion).areaHeight(rows: rows)
        }
        KeyboardGeometry.numberRow = NqPrefs.numRowActive                    // 2026-12-10 独立数字行：第一帧就按最终高度（多一行）；念青拼音只在 26 键
        if minimal { loadMinimalView(); return }
        // build-24：新控制器第一帧就是最终高度、最终布局（VOICE 每发送一次宿主就新建一个控制器，见 FirstFrame.swift）。
        // 根视图一建好就是最终大小，高度约束也在这里就建好（不等 viewDidLoad），
        // 内容容器按同一个高度摆好；viewDidLoad 末尾按这个大小把候选栏 / 按键排好（layoutIfNeeded），不先按 .zero / 默认高度排。
        // build-25：大小 = 屏幕宽 × 算出来的高度（KeyboardGeometry.make），不用任何系统给过的 bounds。
        let scr = UIScreen.main.bounds
        let land = FirstFrame.isLandscape(screenWidth: scr.width, screenHeight: scr.height)
        let geo = KeyboardGeometry.make(pad: isPad, landscape: land, phraseEdit: false, settingsExtra: 0)
        let size = FirstFrame.initialSize(pad: isPad, landscape: land, screenWidth: scr.width, wanted: geo)
        let v = NqInputView(frame: CGRect(x: 0, y: 0, width: size.width, height: size.height), inputViewStyle: .keyboard)
        // build-7：不再用 allowsSelfSizing。自适应高度会让系统按当前排版反复量高度，
        // 而按键区以前按 view.bounds 拉伸，量出来多一点就再长一点，越用越高。
        // 现在高度由 nq.keyboardHeight（required）+ sizer 决定（内容放在固定高度的容器里；build-24 起在 loadView 里就建）。
        v.allowsSelfSizing = false
        // 根视图的位置和大小由系统用 autoresizing 摆（translatesAutoresizingMaskIntoConstraints 保持 true，
        // 不能改成 false，否则系统给的宽度约束会丢）。
        v.translatesAutoresizingMaskIntoConstraints = true
        // build-80 高度：恢复 build-12～78 的 required + build-25 的 sizer（见 installHeight）。build-79 的 999 + 去 sizer
        //    让系统 UIView-Encapsulated-Layout-Height 永远压过我们，量出来是上一次的封装高，越叠越高（真机极简键盘 268@999 / 封装 316 仍在涨）。
        //    首次挂窗口时和系统约束冲突会在控制台打印一次，不影响（build-12～78 一直如此）。只装一次、只改常数、不摘装（build-79 的做法保留）。
        installHeight(on: v, height: size.height)     // build-80：required + sizer（见 installHeight）
        v.onMove = { [weak self] what in self?.life(what, force: true); if what.hasPrefix("根视图进窗口") { self?.watchNoAppear() } }
        HeightDiag.wanted = size.height
        // 内容容器：frame 直接按最终大小，只跟宽度自动伸缩（高度 / 位置由 viewWillLayoutSubviews 用常数算）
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
        diagInst.geom("缓存", "\(Int(size.width))×\(Int(size.height))" + (FirstFrame.lastHit ? "命中" : "未命中"))
        #endif
        StartupLog.mark("loadView 完 根 \(Int(size.width))×\(Int(size.height))")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if minimal { StartupLog.mark("viewDidLoad 实例#\(logSeq)（极简：不载入词库 / 拼音 / 表情 / 皮肤 / 学习数据）"); return }
        #if NQ_DIAG
        diagInst.loadBegan()    // build-19 诊断版：启动耗时 / 内存；build-21 按实例
        defer { diagInst.loadEnded(diagTraits, fullAccess: hasFullAccess) }
        #endif
        // build-20：第一次用 SharedPrefs 之前定下能不能碰 App Group——只有打开了“完全访问”才能（见 SharedSettings.swift）。
        // build-28：RequestsOpenAccess=true（完全访问可选）：不开时键盘只用自己的 UserDefaults.standard 和内置码表；
        // 打开后读主程序的设置（App Group）和导入的词库。
        SharedPrefs.groupAllowed = hasFullAccess
        StartupLog.groupAllowed = hasFullAccess
        StartupLog.mark("viewDidLoad 开始 实例#\(logSeq) 完全访问\(hasFullAccess ? "是" : "否")")
        #if DEBUG && targetEnvironment(simulator)
        // 1.0.1 截图（tools/shots/shot.py，模拟器 Debug 专用，正式包不含）：/tmp/nqshot.json 里的设置先写进本键盘的设置
        if let d = FileManager.default.contents(atPath: "/tmp/nqshot.json"),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            for (k, v) in o { SharedPrefs.shared.set(v, forKey: k) }
            // build-59 截图：按住一个字母键（显示按下态和放大气泡）
            if let p = o["shotPress"] as? String, !p.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?._keys?.debugPress(p) }
            }
            // build-60 截图：中 / 英状态（存在本键盘自己的 UserDefaults），和依次点几个键（看打字 / 联想时候选栏最右的 ✕ / ⌄）
            UserDefaults.standard.set((o["shotChinese"] as? Bool) ?? true, forKey: "chinese")
            // build-74 诊断（用户 2026-11-30：打开设置、往上拉长高那一下明显迟滞）：模拟器里自动打开设置、模拟往上拉，记每步耗时和系统给的高度
            debugShotSwitch(o)       // build-75（shot_switch.py）
            if (o["shotGrow"] as? Bool) == true {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.debugGrowRun() }
            }
            debugShotSymbols(o)      // 2026-12-07（shot_symbols.py）
            if let t = o["shotType"] as? String, !t.isEmpty {
                for (i, ch) in t.enumerated() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4 + 0.3 * Double(i)) { [weak self] in self?._keys?.debugTap(String(ch)) }
                }
            }
        }
        #endif
        chinese = Settings.shared.chinese
        _ = BuildCheck.atLaunch          // 记下进程启动时磁盘上的 build 号
        PassiveDiag.processStarted()     // build-18：上一个进程是不是在打字时没了（诊断版：不论是否打字都记距上次事件多久）
        engine.open()
        engine.openPinyin()
        syncPinyinTable()                // build-49：码表选了临时拼音 → 九宫格默认拼音
        KeyCap.fontScale = isPad ? 1.2 : 1
        // build-12/24 高度：根视图的 required 高度约束和内容容器都已在 loadView 里按最终大小建好（见 loadView）。
        // 这里只按现在的状态（横竖屏可能和 loadView 时不同）核对一次常数。
        updateHeight()
        HeightDiag.measure = { [weak self] in self?.measureDiag() }
        Self.controllers.add(self)                    // build-47：弱引用登记（别的控制器出现时检查它放没放界面）
        if Settings.shared.t9 { engine.t9Prepare() }
        // build-47：候选栏 / 按键区 / 九宫格 / 通知观察者 / 回调都在 buildUI 里建（重建时同一套）
        // build-20：学习数据（learn.json）放到后台先读；主线程第一次用到时若还没读完会等它读完（Learn.shared 只建一次）。
        // 2026-12-06：挪到第一次 refresh 之前（以前在之后，refresh 的空闲常用字先在主线程同步把 learn.json 读完了，后台这次形同虚设）；
        // 没读完时空闲候选栏先显示默认候选字，读完再刷新一次（只在仍空闲时）
        Learn.preload { [weak self] in self?.learnDidLoad() }
        buildUI()
        refresh()                                     // build-46 及以前 viewDidLoad 末尾 applyTheme() 里刷新一次候选栏，照旧
        if !engine.ready {
            Toast.show("键盘没有准备好（错误 \(engine.openError)），请收起键盘后重新打开", in: content, theme: theme)
        }
        // build-24：按 loadView 定好的最终大小，现在就把候选栏、按键排好（同步、无动画），不留给第一帧之后
        StartupLog.mark("viewDidLoad 完 实例#\(logSeq)")
        layoutNow()
    }

    // MARK: build-79 极简键盘（诊断）
    /// 纯色根视图 + 同样的 installHeight（required + sizer）+ 「切换键盘」按钮。不建候选栏 / 按键，不读码表、设置、皮肤、学习数据、剪贴板，不碰 textDocumentProxy。
    private func loadMinimalView() {
        let scr = UIScreen.main.bounds
        let land = FirstFrame.isLandscape(screenWidth: scr.width, screenHeight: scr.height)
        let geo = KeyboardGeometry.make(pad: isPad, landscape: land, phraseEdit: false, settingsExtra: 0)
        let size = FirstFrame.initialSize(pad: isPad, landscape: land, screenWidth: scr.width, wanted: geo)
        let v = NqInputView(frame: CGRect(x: 0, y: 0, width: size.width, height: size.height), inputViewStyle: .keyboard)
        // build-84：高度对照（主程序「键盘启动记录」页选）：0 = required 268 + sizer（默认，同正式键盘）；1 = 不加任何高度约束（系统定高）；
        // 2 = allowsSelfSizing + 内容撑高（子视图上下贴边、自身高 268）
        let hmode = StartupLog.minimalHeightMode
        v.allowsSelfSizing = hmode == 2
        v.translatesAutoresizingMaskIntoConstraints = true
        v.backgroundColor = UIColor(red: 0.82, green: 0.84, blue: 0.87, alpha: 1)
        if hmode == 0 {
            installHeight(on: v, height: size.height)     // build-80：required + sizer（见 installHeight）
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
        StartupLog.mark("极简高度方式 \(["required 约束", "无约束", "自适应 + 内容撑高", "268@999"][min(max(hmode, 0), 3)])")
        v.onMove = { [weak self] what in self?.life(what, force: true); if what.hasPrefix("根视图进窗口") { self?.watchNoAppear() } }
        let label = UILabel()
        label.text = "\(NqApp.name) · 极简键盘（诊断）"
        label.textColor = .darkGray
        label.font = .systemFont(ofSize: 15)
        label.textAlignment = .center
        label.frame = CGRect(x: 0, y: size.height / 2 - 70, width: size.width, height: 24)
        label.autoresizingMask = [.flexibleWidth, .flexibleTopMargin, .flexibleBottomMargin]
        let b = UIButton(type: .system)
        b.setTitle("切换键盘", for: .normal)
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
        StartupLog.mark("loadView 完（极简）根 \(Int(size.width))×\(Int(size.height))")
    }
    /// 极简：已出现 0.5 秒后记一条「已稳定」（看系统最后给的高度）
    private func minimalSettle() {
        let token = settleToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, token == self.settleToken else { return }
            self.presenting = false
            self.life("已稳定（极简）", force: true)
            StartupLog.mark("窗口 0.5s 实例#\(self.logSeq) \(self.winDiag())")
        }
        // build-81（Reddit 搜索框冷启动键盘不弹）：自认已出现，但用户看不到——记 2 秒、5 秒时窗口是否隐藏 / 在屏幕哪里
        for d in [2.0, 5.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in
                guard let self, token == self.settleToken else { return }
                StartupLog.mark(String(format: "窗口 %.0fs 实例#%d ", d, self.logSeq) + self.winDiag())
            }
        }
    }
    @objc private func minimalNextKeyboard() {
        StartupLog.mark("极简：点切换键盘 实例#\(logSeq)")
        advanceToNextInputMode()
    }

    // MARK: build-79 生命周期记录（不记任何输入内容）
    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        life("didMove(toParent:) " + (parent.map { String(describing: type(of: $0)) } ?? "nil"), force: true)
    }
    /// build-83：Reddit 搜索框里控制器 init、loadView、进窗口、排版都有，却一直收不到 viewWillAppear（键盘不出来）。
    /// 进窗口后 1 / 3 / 6 秒还没「将出现」就记一条窗口状态（只记，不做任何改动）
    private var gotWillAppear = false
    /// build-85：父控制器、是否本进程最新实例、转场协调器、presenting / presented
    private func hostDiag() -> String {
        let latest = StartupLog.latestSeq() == logSeq
        let par = parent.map { String(describing: type(of: $0)) } ?? "无"
        let tc = transitionCoordinator.map { "有(\($0.isAnimated ? "动画" : "无动画")\($0.isInteractive ? "交互" : ""))" } ?? "无"
        return "父 \(par) \(latest ? "最新实例" : "⚠️已有更新实例#\(StartupLog.latestSeq())") 转场\(tc) 呈现中\(isBeingPresented ? "是" : "否")"
    }
    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        life("viewIsAppearing", force: true)
    }
    private func watchNoAppear() {
        for d in [1.0, 3.0, 6.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in
                guard let self, !self.gotWillAppear else { return }
                StartupLog.mark(String(format: "⚠️进窗口 %.0f 秒仍未收到将出现 实例#%d ", d, self.logSeq) + self.geo() + " " + self.hostDiag() + " " + self.winDiag())
            }
        }
    }
    /// build-81：根视图所在窗口的状态（只读 UIKit 视图属性，不碰输入框）：
    /// 窗口类名 / 隐藏 / 透明度 / 是否 key / 窗口层级、窗口在屏幕上的 frame、根视图换算到屏幕坐标的 frame、场景状态、
    /// 根视图及往上 4 层父视图的类名和隐藏 / 透明度
    private func winDiag() -> String {
        guard let v = viewIfLoaded else { return "视图未载入" }
        guard let w = v.window else { return "窗口无" }
        func r(_ f: CGRect) -> String { "(\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))×\(Int(f.height)))" }
        let scr = w.screen.bounds
        let inScreen = v.convert(v.bounds, to: w.screen.coordinateSpace)
        let onScreen = inScreen.intersects(scr) ? (scr.contains(inScreen) ? "全在屏内" : "部分在屏内") : "⚠️完全在屏外"
        var chain: [String] = []
        var cur: UIView? = v
        for _ in 0..<7 {
            guard let c = cur else { break }
            // build-86：每层加 frame（换算到屏幕）和非单位 transform，看 926 占位视图是否在屏外 / 透明 / 被缩放
            let sf = c.convert(c.bounds, to: w.screen.coordinateSpace)
            let tf = c.transform.isIdentity ? "" : String(format: " t[%.2f,%.2f,%.0f,%.0f]", c.transform.a, c.transform.d, c.transform.tx, c.transform.ty)
            chain.append("\(String(describing: type(of: c)))\(c.isHidden ? "隐" : "")\(c.alpha < 0.99 ? String(format: "a%.2f", c.alpha) : "")\(r(sf))\(tf)")
            cur = c.superview
        }
        let scene: String
        switch w.windowScene?.activationState {
        case .foregroundActive?: scene = "前台活跃"
        case .foregroundInactive?: scene = "前台非活跃"
        case .background?: scene = "后台"
        case .unattached?: scene = "未连接"
        default: scene = "无场景"
        }
        return "窗口 \(String(describing: type(of: w)))\(w.isHidden ? " ⚠️隐藏" : "") a\(String(format: "%.2f", w.alpha)) key\(w.isKeyWindow ? "是" : "否") 层\(Int(w.windowLevel.rawValue)) 窗\(r(w.frame)) 屏\(r(scr)) 根在屏\(r(inScreen)) \(onScreen) 场景\(scene) 链 \(chain.joined(separator: "<"))"
    }
    /// 根视图大小、我们的高度约束（常数 / 是否生效 / 优先级）、根视图上生效的高度约束条数、系统 Encapsulated 约束值、在不在窗口
    private func geo() -> String {
        guard let v = viewIfLoaded else { return "视图未载入" }
        let hs = rootHeightConstraints()
        let enc = hs.first { ($0.identifier ?? "").contains("Encapsulated") }
        let mine = heightConstraint.map { "\(Int($0.constant))/\($0.isActive ? "生效" : "未生效")/\(Int($0.priority.rawValue))" } ?? "无"
        return "根 \(Int(v.bounds.width))×\(Int(v.bounds.height)) 约束 \(mine) 高约束\(hs.count)条 系\(enc.map { "\(Int($0.constant))@\(Int($0.priority.rawValue))" } ?? "无") 窗口\(v.window == nil ? "无" : "有")"
    }
    /// 控制器 init 后 15 秒内、或出现 / 收起转场中，详细记一条（每个控制器最多 300 条）；force = 不看时间（仍受 300 条上限）
    private func life(_ what: String, force: Bool = false) {
        let early = CACurrentMediaTime() - initAt < 15 || presenting
        guard (force || early), lifeLogged < 300 else { return }
        lifeLogged += 1
        StartupLog.mark("\(what) 实例#\(logSeq) \(geo())")
    }

    // MARK: build-79 textDocumentProxy 读取（跨进程）：放开前不读，读了记耗时（每个控制器前 30 次全记，之后只记 >50ms 的；不记内容）
    private func pxTimed<T>(_ name: String, _ read: () -> T) -> T {
        let t0 = CACurrentMediaTime()
        let v = read()
        let ms = (CACurrentMediaTime() - t0) * 1000
        pxReads += 1
        if pxReads <= 30 || ms > 50 {
            StartupLog.mark(String(format: "proxy 读 %@ %.1fms 实例#%d 第%d次", name, ms, logSeq, pxReads) + (ms > 50 ? " ⚠️慢" : ""))
        }
        return v
    }
    private func pxBefore() -> String? { proxyOpen ? pxTimed("光标前文字", { textDocumentProxy.documentContextBeforeInput }) : nil }
    private func pxAfter() -> String? { proxyOpen ? pxTimed("光标后文字", { textDocumentProxy.documentContextAfterInput }) : nil }
    private func pxKeyboardType() -> UIKeyboardType? {
        guard proxyOpen else { return Self.pxLastKeyboardType }
        let v = pxTimed("键盘类型", { textDocumentProxy.keyboardType })
        Self.pxLastKeyboardType = v
        return v
    }
    private func pxReturnKeyType() -> UIReturnKeyType? {
        guard proxyOpen else { return Self.pxLastReturnKeyType }
        let v = pxTimed("回车类型", { textDocumentProxy.returnKeyType })
        Self.pxLastReturnKeyType = v
        return v
    }
    private func pxAppearance() -> UIKeyboardAppearance? {
        guard proxyOpen else { return Self.pxLastAppearance }
        let v = pxTimed("深浅外观", { textDocumentProxy.keyboardAppearance })
        Self.pxLastAppearance = v
        return v
    }
    private func pxSecure() -> Bool? { proxyOpen ? pxTimed("密码框", { textDocumentProxy.isSecureTextEntry }) : nil }
    private func pxAutocap() -> UITextAutocapitalizationType? { proxyOpen ? pxTimed("自动大写", { textDocumentProxy.autocapitalizationType }) : nil }
    private func pxAutocorr() -> UITextAutocorrectionType? { proxyOpen ? pxTimed("自动纠正", { textDocumentProxy.autocorrectionType }) : nil }
    private func pxSmartQuotes() -> UITextSmartQuotesType? { proxyOpen ? pxTimed("智能引号", { textDocumentProxy.smartQuotesType }) : nil }
    private func pxDocID() -> UUID? { proxyOpen ? pxTimed("输入框标识", { textDocumentProxy.safeDocumentID }) : nil }
    /// 地球键要不要显示（needsInputModeSwitchKey）：放开前用上一次的值（默认显示）
    private func pxNeedsGlobe() -> Bool {
        guard proxyOpen else { return Self.pxLastGlobe }
        let v = pxTimed("地球键", { needsInputModeSwitchKey })
        Self.pxLastGlobe = v
        return v
    }
    /// 放开 proxy 读取（只记第一次）
    private func openProxy(_ why: String) {
        guard !proxyOpen else { return }
        proxyOpen = true
        StartupLog.mark("放开 proxy 读取 实例#\(logSeq)（\(why)）")
    }

    /// 2026-12-06：学习数据后台读完：候选栏还在空闲（中文常用字）时刷新一次，换成学过的常用字
    private func learnDidLoad() {
        guard isViewLoaded, !uiReleased, chinese, !composing, assocList.isEmpty, source == .freq, phraseEdit == nil else { return }
        refresh()
    }

    // MARK: build-47 界面的建立 / 释放 / 重建
    /// 建候选栏、按键区、九宫格（每次都是新实例），接上回调（一律 [weak self]），挂进内容容器，装通知观察者，
    /// 按现在的状态排键、上色。viewDidLoad 和重建（rebuildUIIfReleased）共用这一个函数，两条路建出来的界面完全一样。
    /// 不碰共享状态（码表、编码、学习数据、设置）；不排版（调用方最后 layoutNow）。
    private func buildUI() {
        let b = CandidateBar(), k = KeyboardView(), t = T9View()
        _bar = b; _keys = k; _t9View = t
        uiReleased = false
        applyKeyWidthCap()
        k.downSwipe = isPad      // build-31
        addObservers()

        b.onSelect = { [weak self] i in self?.openProxy("点候选"); self?.selectCand(i) }
        b.onLong = { [weak self] i in self?.candMenu(i) }
        b.onExpand = { [weak self] in self?.showGrid() }
        b.onClose = { [weak self] in self?.closeToIdle() }   // build-60：候选栏最右 ✕
        b.onTool = { [weak self] t in self?.tool(t) }
        b.onAtLong = { [weak self] g, r in self?.atLong(g, anchor: r) }     // 2026-12-10 @键短语
        b.onZhAtLong = { [weak self] g, r in self?.zhAtLong(g, anchor: r) }   // 2026-12-13 中文候选栏 @
        b.onExtra = { [weak self] t in self?.click(); self?.commitEmojiCand(t) }   // build-65：日期 / 时间 / 表情 上屏（同表情候选：替换正在打的编码）
        // build-42：上面一行的 ◀ ▶（按下挪一格、按住连挪）。第一下：正在打编码就先上屏（同「？」键的规则：有候选上第一个，空码清掉）
        b.onCursor = { [weak self] n, first in
            guard let self else { return }
            if first {
                self.click()
                if self.composing { self.finishComposition() }
            }
            self.moveCursor(n)
        }
        k.onKey = { [weak self] k in self?.handle(k) }
        k.onCharTap = { [weak self] t in self?.pendingTap = t }          // 1.0.1 邻键纠错
        k.onKeyDown = { [weak self] _ in self?.openProxy("按键"); self?.click(); self?.haptics.keyDown() }
        k.onCursor = { [weak self] n in self?.moveCursor(n) }
        k.onReturnLong = { [weak self] in self?.newlineOnly() }
        k.globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)   // UIControl 的 target 是弱引用
        t.onKey = { [weak self] k in self?.handle(k) }
        t.onKeyDown = { [weak self] _ in self?.openProxy("按键"); self?.click(); self?.haptics.keyDown() }
        t.onChoice = { [weak self] i in self?.t9Choice(i) }
        t.onReturnLong = { [weak self] in self?.newlineOnly() }
        t.globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)

        let root = content
        root.addSubview(b)
        root.addSubview(k)
        root.addSubview(t)
        // build-18：「青」标志下沿（候选栏底部 6pt）那一列的触摸交给第一排键，Q 键优先
        // build-47：只读 _bar / _keys / _t9View（界面已释放时不去建新的）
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
        lastKeysSignature = ""          // 新按键区：一定整排建一次
        rebuildKeys()
        applyTheme(refreshing: false)
        #if NQ_DIAG
        diagInst.uiBuilt()
        #endif
    }

    /// 宿主回前台时查是不是装了新版本的旧进程（build-7）。build-47：释放界面时摘下、重建时装回，不重复装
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

    /// build-47：键盘不在屏幕上时释放本控制器自己的界面和显示缓存。
    /// 拿掉：候选栏 / 按键区 / 九宫格（连同子视图、按键定时器）、各面板、编辑条、候选展开、长按菜单、提示条，
    /// 显示用的候选数组（cands / enSugs / pyCands / t9Cands / t9Choices / guessList，refresh 时按状态重算），通知观察者，诊断逐帧探针。
    /// 不碰：Engine.shared（编码）、Learn、Settings、SharedPrefs、码表 / 拼音数据、Self.lastField、CodeKeeper；
    /// 也不改输入状态（中英、页、Shift、九宫格数字和定好的字母、拼音、联想、常用语编辑、主题）。根视图、高度约束、内容容器保留。
    /// disappeared = 刚收到“已消失”：这时不在屏幕上是确定的（视图万一还挂在隐藏的窗口上也照放；再出现一定先走 viewWillAppear 重建）；
    /// 其余（内存警告、别的控制器出现）只放不在窗口上的。
    private func releaseUI(_ why: String, disappeared: Bool = false) {
        let inWindow = isViewLoaded && view.window != nil
        guard UIRelease.shouldRelease(loaded: isViewLoaded, released: uiReleased, inWindow: disappeared ? false : inWindow, showing: showing) else { return }
        #if NQ_DIAG
        let memBefore = LaunchDiag.footprintMB()
        let note = why + (inWindow ? "，视图仍在窗口上" : "")
        #endif
        releasedPanel = UIRelease.openPanel(settings: settingsPanel != nil, color: colorPanel != nil, symbols: symPanel != nil,
                                            emoji: emojiPanel != nil, phrases: phrasePanel != nil)
        _keys?.resetTouches()           // 停按键区的连删 / 长按 / 空格滑动定时器
        _t9View?.resetTouches()
        for p in [settingsPanel as UIView?, symPanel, emojiPanel, phrasePanel, colorPanel, editStrip, grid, addWordPanel] { p?.removeFromSuperview() }
        settingsPanel = nil; symPanel = nil; emojiPanel = nil; phrasePanel = nil; colorPanel = nil; editStrip = nil; grid = nil; addWordPanel = nil
        content.redirect = nil
        content.shouldRecord = nil
        for v in content.subviews { v.removeFromSuperview() }          // 候选栏 / 按键区 / 九宫格 / 长按菜单 / 提示条（候选栏离开窗口时自己停 ◀ ▶ 定时器）
        for v in view.subviews where v is PaddedLabel { v.removeFromSuperview() }   // 挂在根视图上的提示条（Toast）
        _bar = nil; _keys = nil; _t9View = nil
        skinBg = nil; photoFrost = nil; skinTopBand = nil; SkinStore.shared.release()       // 1.0.1 皮肤：图跟着界面一起放掉，重建时 applyTheme 再读
        cands = []; enSugs = []; pyCands = []; t9Cands = []; t9Choices = []; guessList = []
        removeObservers()
        uiReleased = true
        StartupLog.mark("释放界面 实例#\(logSeq)（\(why)）")
        #if NQ_DIAG
        probeLink?.invalidate(); probeLink = nil
        diagInst.uiReleased(note, memBefore: memBefore)
        #endif
    }

    /// build-47：将出现时（viewWillAppear，同步、在 KeepRule 判断之前）：界面已释放就按现在的状态完整重建。
    /// 之后 viewWillAppear 照旧定保留 / 清空、刷新候选栏、layoutNow，第一帧就是最终高度和布局。
    private func rebuildUIIfReleased(_ why: String) {
        guard uiReleased, isViewLoaded else { return }
        #if NQ_DIAG
        let memBefore = LaunchDiag.footprintMB()
        let t0 = CACurrentMediaTime()
        #endif
        buildUI()
        StartupLog.mark("重建界面 实例#\(logSeq)（\(why)）")
        #if NQ_DIAG
        diagInst.uiRebuilt(why, memBefore: memBefore, ms: (CACurrentMediaTime() - t0) * 1000)
        #endif
    }

    /// build-47：重建后、同一输入框保留时把释放前开着的面板重新打开（不保留时面板本来就会关掉）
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

    /// build-24：同步排一次版，不做任何动画（UIView 动画和 CALayer 隐式动画都关掉）。
    /// 宿主的出现动画块里调到我们的排版时，按键也是一步到位，不会从旧位置“滑”过去。
    private func layoutNow() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        UIView.performWithoutAnimation {
            view.setNeedsLayout()
            view.layoutIfNeeded()
        }
        CATransaction.commit()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        gotWillAppear = true
        if minimal { presenting = true; settleToken += 1; StartupLog.watchMainThread("将出现"); life("将出现 viewWillAppear（极简）", force: true); return }
        life("将出现 viewWillAppear", force: true)
        #if NQ_DIAG
        diagInst.willAppear(diagTraits)
        PassiveDiag.event("将出现 类型\(pxKeyboardType()?.rawValue ?? -1)")
        CommitDiag.add("将出现 光标前「\(CommitDiag.tail(pxBefore()))」")     // build-45
        #endif
        exitIfStale()
        #if NQ_DIAG
        HeightDiag.appearBegin(view.bounds.height)
        #endif
        // 2026-12-06 搜索框冷启动：进入「出现中」，转场结束（已出现 + 0.5 秒）前不校正高度；启动记录 + 主线程卡顿探测
        presenting = true
        settleToken += 1
        suppressedThisAppear = 0
        logLastH = -1
        StartupLog.watchMainThread("将出现")
        armPresentingFallback()
        StartupLog.mark("将出现 实例#\(logSeq) 根 \(Int(view.bounds.width))×\(Int(view.bounds.height)) 窗口\(view.window == nil ? "无" : "有") 界面\(uiReleased ? "已放" : "在") 类型\(pxKeyboardType()?.rawValue ?? -1)")
        // build-23：先定高度（只改常数、不重新激活约束），再定状态、重排键，最后一次排好版，第一帧就是最终样子。
        // build-24：出现过程中排版不做动画（到 viewDidAppear 为止）
        firstFrameGuard = true
        updateHeight()
        // build-47：从这里到“已消失”不释放界面；界面已释放（上次消失时放掉的）就在这里同步重建，下面照旧按当前状态定保留 / 清空、刷新、排版
        showing = true
        appearPhase = .willAppear          // 2026-12-06
        Self.appearCounter += 1
        appearSeq = Self.appearCounter
        rebuildUIIfReleased("将出现")
        // build-79：输入框状态（KeepRule 保留 / 清空、光标前文字、输入框标识、恢复编码、重开面板）挪到 viewDidAppear 的 applyFieldOnAppear：
        // 这里不读 textDocumentProxy（跨进程，可能卡住）。将出现到已出现之间显示的是上次的状态，已出现时再按规则定。
        keys.resetTouches()
        t9View.resetTouches()
        // build-19：主程序里改过的设置（App Group）这时读进来；变了才重新交给引擎（不清编码）
        // build-28：完全访问可能刚在系统设置里打开 / 关闭；打开时读主程序里改的设置、默认候选字和导入词库
        SharedPrefs.groupAllowed = hasFullAccess
        let importReloaded = engine.reloadImportIfChanged()
        let settingsChanged = Settings.shared.reloadShared()
        if syncNumberRow() { updateHeight() }   // 2026-12-10 独立数字行：主程序里改了 → 高度跟着改（下面重排键、重贴皮肤背景）
        configureHaptics()              // 2026-12-10：震动反馈（主程序里改了也跟上；级别没变不重建）
        applyNoTraceOnAppear()          // 2026-12-10：无痕模式（设置可能在主程序里改了）
        // build-35：主程序里改了「码表：86 / 98」（开着完全访问时同步过来）→ 换码表（不在打编码时才换）
        let editionChanged = settingsChanged && engine.switchEditionIfNeeded()
        syncPinyinTable()                // build-49
        if (settingsChanged || importReloaded || editionChanged) && Settings.shared.t9 { engine.t9Prepare() }
        rebuildKeysIfNeeded(force: settingsChanged || importReloaded)   // 地球键要不要显示，这时才准；和上次一样就不重排（build-23）；build-44：导入词库变了（空格上的名字可能变）也重排
        applyTheme(refreshing: false)                 // build-23：applyTheme 不再自己 refresh，这里只 refresh 一次（build-79：深浅用上次读到的外观）
        refresh()
        // build-23：这时就按最终高度排好版（容器高度 = 约束常数，按键 frame 只用常数算），不留到第一帧之后
        // build-24：同步、无动画（layoutNow）；全部在这里一次做完，不放进 DispatchQueue（lint 守卫）
        layoutNow()
        StartupLog.mark("将出现 完 实例#\(logSeq) 要\(Int(targetHeight()))")
        geomRecord("将出现", force: true)          // build-75 位置记录（只模拟器 Debug；正式包是空函数）
        #if NQ_DIAG
        diagInst.geom("将出现", "根\(Int(view.bounds.height)) 键顶\(Int(keysTopInRoot()))")
        HeightDiag.appearNote("将出现·排好 根\(Int(view.bounds.height)) 容y\(Int(content.frame.minY)) 键顶\(Int(keysTopInRoot()))")
        startFrameProbe()
        #endif
    }

    /// build-79：已出现（proxy 放开）后定输入框状态——原来在 viewWillAppear 里同步读 textDocumentProxy 的部分全在这里。
    private func applyFieldOnAppear() {
        let darkBefore = skinDark
        let globeBefore = Self.pxLastGlobe
        // build-18（第 7 点）：宿主刷新输入框（重新加载输入视图、弹窗叠入又退出等）时同一个输入框会再走一遍出现，
        // 这时不该清掉刚打的编码。build-23：规则改严（KeepRule.onAppear，单元测试 tools/test/keeprule）：
        //   读到的输入框 ID 非空且和上次相同 + 光标前文字相同 + 离开 ≤30 秒 → 保留；
        //   ID 读不到 → 只有离开 ≤1.5 秒且光标前文字相同才保留；其余（换 App / 换输入框 / 发送后文字变了）一律清空。
        //   上次记录整个进程一份（Self.lastField），新控制器也拿得到上一个 App 的记录。
        let before = pxBefore() ?? ""
        let doc = pxDocID()     // build-23：ObjC 运行时安全调用（见文件开头 safeDocumentID）
        let busy = composing || !assocList.isEmpty || phraseEdit != nil || pinQuestion
        let verdict = KeepRule.onAppear(last: Self.lastField, doc: doc, before: before, owner: ownerID, now: Date())
        let keep = verdict.isKeep       // 没在打字时：保留 = 不关面板（宿主刷新时打开着的表情 / 符号面板不被关掉）
        #if NQ_DIAG
        let idNote = "ID " + (doc == nil ? "nil" : "有") + " · KVC " + (proxy.kvcDocumentID == nil ? "nil" : "有")
            + " · 上次 ID " + (Self.lastField == nil ? "无记录" : (Self.lastField?.doc == nil ? "nil" : "有"))
        if busy {
            if keep { PassiveDiag.keptState("出现：" + verdict.reason + " · " + idNote + " · " + diagState()) }
            else { PassiveDiag.cleared("出现：" + verdict.reason + " · " + idNote + " · " + diagState()) }
            Toast.show((keep ? "诊断：保留编码（" : "诊断：清空编码（") + verdict.reason + "）", in: content, theme: theme)
        } else {
            PassiveDiag.note("出现（没在打字）：" + verdict.reason + " · " + idNote)
        }
        #endif
        if !keep { resetComposition(closePanels: true) }
        Self.lastField = FieldMark(doc: doc, before: before, at: Date(), owner: ownerID, left: false)
        acceptedBefore = [before]
        // build-46：本进程第一次出现：上一个键盘进程打字中被结束时存下的编码，够新、码表 / 中英 / 光标前文字对得上就恢复（同步、只读一个字典）
        if !Self.codeRestoreChecked {
            Self.codeRestoreChecked = true
            restoreCodeIfFresh(before: before)
            skipCodeSaveOnce = true
        }
        // 地球键 / 回车字（returnKeyType）/ 深浅外观 现在才准：变了才重排、重新上色
        _ = pxNeedsGlobe()
        rebuildKeysIfNeeded(force: Self.pxLastGlobe != globeBefore)
        let dark = pxAppearance() == .dark || traitCollection.userInterfaceStyle == .dark
        if dark != darkBefore { applyTheme(refreshing: false) }
        refresh()
        skipCodeSaveOnce = false
        reopenReleasedPanel(keep: keep)               // build-47：重建前开着的面板，同一输入框保留时重开（不保留 = 本来就关）
        layoutNow()
    }

    #if NQ_DIAG
    /// build-24 诊断：按键区顶边在根视图里的 y（= 容器 y + 按键区 y）。正常 = 候选栏高（iPhone 46）
    private func keysTopInRoot() -> CGFloat { content.frame.minY + keys.frame.minY }
    /// build-24 诊断：出现前后逐帧记 10 帧（CADisplayLink）：根视图高、根视图在窗口里的 y、按键区顶边在窗口里的 y、
    /// 容器是否正在动画（presentation 层和模型层不同）。第一帧上移 = 键顶比之后几帧小。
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
        let anim = abs(pres - model) > 0.5 ? " 动画中\(Int(pres))→\(Int(model))" : ""
        let s = "帧\(probeN) 根\(Int(view.bounds.height))@\(Int(rootY)) 键顶\(Int(keysY))" + anim
        HeightDiag.appearNote(s)
        if probeN == 1 { diagInst.geom("首帧", "根\(Int(view.bounds.height)) 键顶\(Int(keysTopInRoot()))" + anim) }
        if probeN == 10, let w = view.window {   // build-39：稳定后再看一次安全区和窗口位置
            let wf = w.convert(w.bounds, to: w.screen.coordinateSpace)
            HeightDiag.appearNote("稳定 安全区\(Int(view.safeAreaInsets.top)) 窗\(Int(w.bounds.height)) 窗屏\(Int(wf.minY))…\(Int(wf.maxY))")
        }
        if probeN >= 10 || view.window == nil { probeLink?.invalidate(); probeLink = nil }
    }
    #endif

    /// build-23：清空正在打的一切（编码、候选、联想、九宫格、拼音、「？」），closePanels = 连面板一起关（换了输入框时）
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
            // build-17：重新出现时保证只有一套干净的视图：长按候选的菜单等残留的盖层去掉
            for v in content.subviews where v is ActionMenu || v is CandGridView { v.removeFromSuperview() }
        } else {
            closeGrid()
        }
    }

    /// 诊断用：现在打着什么
    private func diagState() -> String {
        if let py = pinyin { return "拼音 " + py }
        if !t9Digits.isEmpty { return "九宫格 " + t9Digits }
        if engine.isComposing { return "编码 " + engine.code }
        if phraseEdit != nil { return "编常用语" }
        return "联想 \(assocList.count) 个"
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if minimal {
            life("已出现 viewDidAppear（极简）", force: true)
            StartupLog.mark("窗口 已出现 实例#\(logSeq) \(winDiag())")
            minimalSettle()
            return
        }
        openProxy("已出现")            // build-79：从这里起才读 textDocumentProxy
        #if DEBUG && targetEnvironment(simulator)
        scheduleShotScene()             // 2026-12-11 商店截图演示（只模拟器 Debug）
        #endif
        life("已出现 viewDidAppear", force: true)
        StartupLog.mark("窗口 已出现 实例#\(logSeq) \(winDiag())")     // build-81
        #if NQ_DIAG
        diagInst.didAppear(diagTraits)
        PassiveDiag.event("出现 类型\(pxKeyboardType()?.rawValue ?? -1)")
        CommitDiag.add("出现 光标前「\(CommitDiag.tail(pxBefore()))」")       // build-45
        #endif
        failStreak = 0
        fixesThisAppear = 0
        // 2026-12-06 搜索框卡死：已出现 = 一定在显示。万一界面在出现过程中被放掉了（过时的“已消失”、宿主合并了收起 / 弹出），
        // 这里同步重建、刷新、排好，屏幕上不会留一个空键盘
        appearPhase = .didAppear
        showing = true
        if uiReleased {
            rebuildUIIfReleased("出现时界面不在")
            refresh()
            layoutNow()
        }
        applyFieldOnAppear()           // build-79：原 viewWillAppear 里读输入框的部分
        // build-73：剪贴板记录挪到出现之后读。2026-12-06：读剪贴板文字放到后台串行队列（UIPasteboard 读别的 App 延迟提供的内容会
        // 同步等那个 App 交数据，百度等搜索页一打开自己也在读剪贴板，主线程等在这里键盘就卡死）。打开常用语面板时照旧同步读一次
        ClipStore.captureInBackground(enabled: clipEnabledSetting, fullAccess: hasFullAccess)
        // 苹果的说明：键盘第一次画出来以后改高度才一定生效。build-23：只在这个控制器第一次出现、而且高度确实不对时
        // 才摘下再装回约束；以后每次重新出现（VOICE 发送时收起再弹出等）都不再重新激活约束——
        // build-12～22 每次出现都 deactivate/activate 一次，让宿主重新量一次键盘高度，VOICE 里看得到一帧整体上移。
        let want = targetHeight()
        let wrong = view.bounds.height > 0 && abs(view.bounds.height - want) > 1
        StartupLog.mark("已出现 实例#\(logSeq) 根 \(Int(view.bounds.width))×\(Int(view.bounds.height)) 要\(Int(want))" + (wrong ? " 高度不对（等转场结束再核对）" : ""))
        // 2026-12-06 搜索框冷启动卡死：已出现时宿主的键盘呈现转场（Reddit 推入搜索页）可能还没走完，这时系统给的高度是过渡值。
        // 以前这里高度不对就立刻摘装约束（第一次出现）/ 走校正，宿主每次都要重新量键盘、重排转场，量到的又是过渡值，
        // 我们再校正……最多 24 次、退避到 8 秒，键盘就一直升不上来。改为：转场结束（0.5 秒后，期间无新的出现 / 消失）再核对一次，
        // 规则同原来（第一次出现 = 摘装一次；iPad = 马上摘装；其余走限流校正）。见 settleAfterAppear。
        settleAfterAppear(firstTime: !appearedOnce)
        appearedOnce = true
        firstFrameGuard = false
        updateTopCorners()             // build-74 顶圆角（build-75 起不再补色）
        geomRecordLater()              // build-75 位置记录（只模拟器 Debug）
        geomRecord("已出现", force: true)          // build-75
        #if DEBUG && targetEnvironment(simulator)
        debugNudgeIfAsked()                        // build-75 实验（shot_nudge.py）
        #endif
        recordGeometry()
        releaseStalePeers("别的控制器出现")     // build-47：本进程里不在窗口上的旧控制器（系统没给它“已消失”的也算）放掉界面；同步、只拿掉视图
        // build-46：将出现时光标前文字还没同步过来、恢复编码没定的，现在再读一次文字定（恢复了就刷新候选；存档早已删掉）
        if let p = pendingRestore {
            pendingRestore = nil
            #if NQ_DIAG
            pendingRestoreWasUsed = true
            #endif
            if tryRestore(p, before: pxBefore() ?? "", final: true) { skipCodeSaveOnce = true; refresh(); skipCodeSaveOnce = false }
        }
        #if NQ_DIAG
        HeightDiag.appearMark("出现", view.bounds.height, want: want)
        // build-38：系统栏在根视图里面（叠在上面）还是外面——记窗口高、根视图顶边在屏幕上的 y、屏幕高
        if let w = view.window {
            let sy = view.convert(CGPoint.zero, to: w.screen.coordinateSpace).y
            HeightDiag.appearNote("窗\(Int(w.bounds.height)) 根屏y\(Int(sy)) 屏\(Int(w.screen.bounds.height))")
            // build-39：系统栏会不会经安全区告诉我们；窗口在屏幕上的位置；根视图往上几层的高度
            let wf = w.convert(w.bounds, to: w.screen.coordinateSpace)
            var chain: [String] = []
            var sv = view.superview
            while let v = sv, chain.count < 4 { chain.append("\(Int(v.bounds.height))@\(Int(v.frame.minY))"); sv = v.superview }
            HeightDiag.appearNote("安全区根\(Int(view.safeAreaInsets.top))/\(Int(view.safeAreaInsets.bottom)) 窗\(Int(w.safeAreaInsets.top))/\(Int(w.safeAreaInsets.bottom)) 窗屏\(Int(wf.minY))…\(Int(wf.maxY)) 上层\(chain.joined(separator: ","))")
        }
        diagInst.geom("出现", "根\(Int(view.bounds.height)) 键顶\(Int(keysTopInRoot()))")
        #endif
    }

    /// 2026-12-06 兜底：万一宿主一直不给“已出现”（视图却已在窗口上），将出现后 2.5 秒也结束「出现中」，恢复原来的高度校正
    private func armPresentingFallback() {
        let token = settleToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, self.isViewLoaded, token == self.settleToken, self.presenting, self.showing, self.view.window != nil else { return }
            self.presenting = false
            self.openProxy("将出现 2.5 秒兜底")
            StartupLog.mark("⚠️将出现 2.5 秒仍未收到已出现 实例#\(self.logSeq) 根 \(Int(self.view.bounds.width))×\(Int(self.view.bounds.height)) 要\(Int(self.targetHeight()))")
            self.checkHeight()
        }
    }

    /// 2026-12-06：出现后 0.5 秒（期间没有新的将出现 / 将消失）结束「出现中」，按原规则核对一次高度
    private func settleAfterAppear(firstTime: Bool) {
        let token = settleToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.isViewLoaded, token == self.settleToken, self.showing else { return }
            self.presenting = false
            let h = self.view.bounds.height, want = self.targetHeight()
            let wrong = self.view.window != nil && h > 0 && abs(h - want) > 1
            StartupLog.mark("已稳定 实例#\(self.logSeq) 根 \(Int(self.view.bounds.width))×\(Int(h)) 要\(Int(want))"
                            + (self.suppressedThisAppear > 0 ? " 出现中压下校正 \(self.suppressedThisAppear) 次" : "") + (wrong ? " → 核对校正" : ""))
            StartupLog.mark("窗口 0.5s 实例#\(self.logSeq) \(self.winDiag())")     // build-81
            guard wrong else { return }
            if firstTime { self.reassertHeight(counted: false) }
            else if self.isPad { self.reassertHeight() }   // build-40：iPad 不对就马上重新激活（同 485 那条路），不让位
            else { self.checkHeight() }                    // 不对就走限流的校正（scheduleFix）
        }
    }

    /// build-24 记缓存；build-25：只记我们算出来的几何（layoutMetrics），绝不记 view.bounds / frame（lint 守卫）。
    /// 编辑常用语 / 设置面板拉高时 FirstFrame.remember 自己不记。
    private func recordGeometry() {
        guard isViewLoaded else { return }
        FirstFrame.remember(layoutMetrics(), pad: isPad, landscape: isLandscape)
    }
    /// build-23：这个控制器出现过没有（第一次出现才允许在 viewDidAppear 里重新激活高度约束）
    private var appearedOnce = false

    /// build-47：内存警告：不在屏幕上的（自己和别的控制器）放掉界面；在屏幕上的不动
    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        #if NQ_DIAG
        LaunchDiag.memoryWarning()
        #endif
        StartupLog.mark("⚠️内存警告 实例#\(logSeq) \(geo())")
        if minimal { return }
        releaseUI("内存警告")
        releaseStalePeers("内存警告")
    }

    /// build-47：键盘已消失 → 放掉本控制器自己的界面（正式版、诊断版都做）。再出现时 viewWillAppear 同步重建
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        #if NQ_DIAG
        PassiveDiag.event("已消失")
        CommitDiag.add("已消失")        // build-45
        #endif
        StartupLog.mark("已消失 实例#\(logSeq)")
        if minimal { return }
        // 2026-12-06 搜索框卡死：最近一次是“将出现”= 这次“已消失”过时了（回调交错），不当它消失，不放界面
        if UIRelease.disappearIsStale(last: appearPhase) {
            #if NQ_DIAG
            PassiveDiag.note("已消失：过时（之后已有将出现），不放界面")
            #endif
            return
        }
        appearPhase = .didDisappear
        showing = false
        proxyOpen = false                  // build-79：下次将出现前不读 proxy
        disappearToken += 1
        if !(isViewLoaded && view.window != nil) {
            releaseUI("已消失", disappeared: true)
            return
        }
        // 视图还挂在窗口上：0.3 秒后再看，期间没新回调、已离开窗口或窗口已隐藏才放（还在可见窗口上就不放）
        let token = disappearToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.isViewLoaded else { return }
            let w = self.view.window
            guard UIRelease.releaseAfterDisappear(same: token == self.disappearToken && self.appearPhase == .didDisappear,
                                                  showing: self.showing, inWindow: w != nil, windowHidden: w?.isHidden ?? true) else { return }
            self.releaseUI("已消失", disappeared: true)
        }
    }

    /// build-47：本进程里别的控制器：不在窗口上、界面还在的放掉（规则见 UIRelease.othersToRelease，单元测试 tools/test/uirelease）
    private func releaseStalePeers(_ why: String) {
        let all = Self.controllers.allObjects
        let me = peer()
        let ids = Set(UIRelease.othersToRelease(me: me, peers: all.map { $0.peer() }))
        guard !ids.isEmpty else { return }
        for c in all where ids.contains(c.ownerID) {
            c.showing = false           // 比我早开始出现、又不在窗口上：系统没给它“已消失”，当它已消失
            c.releaseUI(why)
        }
    }
    private func peer() -> UIRelease.Peer {
        UIRelease.Peer(id: ownerID, loaded: isViewLoaded, released: uiReleased,
                       inWindow: isViewLoaded && view.window != nil, showing: showing, appearSeq: appearSeq)
    }

    override func textWillChange(_ textInput: UITextInput?) {
        super.textWillChange(textInput)
        life("textWillChange")          // build-79：只记时间和几何，不记内容
        if minimal { return }
        openProxy("textWillChange")
        #if NQ_DIAG
        PassiveDiag.event("textWillChange 类型\(pxKeyboardType()?.rawValue ?? -1)")
        CommitDiag.add("textWillChange 光标前「\(CommitDiag.tail(pxBefore()))」")   // build-45
        #endif
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if minimal { presenting = true; settleToken += 1; StartupLog.mark("将消失 实例#\(logSeq)（极简）"); return }
        #if NQ_DIAG
        PassiveDiag.event("将消失")
        diagInst.willDisappear(diagTraits)
        CommitDiag.add("将消失 光标前「\(CommitDiag.tail(pxBefore()))」" + (composing ? " 码「\(engine.code)」" : ""))   // build-45
        CommitDiag.save()               // build-45：将消失时存一次（build-46 起每条都已即时存，这里保留）
        #endif
        // build-22：宿主收起键盘（VOICE 发送等）时这里要快、而且不能崩：
        //  ① 学习数据只在已经读进来时保存，编码 / 写文件放到后台（Learn.save），不在主线程同步写；
        //  ② documentIdentifier 用 safeDocumentID 读——输入框已被宿主销毁时 ObjC 返回 nil，
        //     直接读 proxy.documentIdentifier（Swift 声明为非可选 UUID）会在桥接时 SIGTRAP 崩溃，
        //     iOS 随即换成下一个键盘：这就是 build-18～21“VOICE 发送后被切换输入法”的真正原因（真机崩溃日志 2026-10-21 00:30）。
        appearPhase = .willDisappear       // 2026-12-06
        presenting = true                  // 2026-12-06：收起转场中也不校正高度
        settleToken += 1
        StartupLog.mark("将消失 实例#\(logSeq)")
        Learn.saveIfLoaded()
        engine.savePinyinUser()                // 念青拼音：用户词 / 调频存盘（本机）
        geomRecord("将消失", force: true)        // build-75 诊断
        // build-18：记下输入框状态，重新出现时判断要不要清空（见 viewWillAppear / KeepRule）。build-23：整个进程一份
        let hideDoc = pxDocID()
        Self.lastField = FieldMark(doc: hideDoc, before: pxBefore() ?? "", at: Date(), owner: ownerID, left: true)
        #if NQ_DIAG
        PassiveDiag.note("将消失：ID " + (hideDoc == nil ? "nil" : "有") + " · KVC " + (proxy.kvcDocumentID == nil ? "nil" : "有")
                         + (composing ? " · 打字中 " + diagState() : ""))
        #endif
        #if NQ_DIAG
        PassiveDiag.event("将消失·完成")     // 上一个进程最后事件停在“将消失”而不是“将消失·完成” = 崩在 viewWillDisappear 里
        #endif
    }

    // MARK: 高度（build-7 重写）
    /// 键盘各部分的高度：只看 设备 / 横竖屏 / 是否在编辑常用语，和现在的 view 有多高无关。
    /// build-24：算法挪到 FirstFrame.swift 的 KeyboardGeometry（loadView 时也用同一套算，单元测试 tools/test/firstframe）
    private typealias Metrics = KeyboardGeometry

    private var isLandscape: Bool {
        let s = view.window?.windowScene?.screen.bounds ?? UIScreen.main.bounds
        return FirstFrame.isLandscape(screenWidth: s.width, screenHeight: s.height)
    }

    private func layoutMetrics() -> Metrics {
        KeyboardGeometry.make(pad: isPad, landscape: isLandscape, phraseEdit: phraseEdit != nil,
                              settingsExtra: settingsPanel != nil ? settingsExtra : 0)
    }

    // MARK: build-19 设置面板跟手长高
    /// 设置面板打开时额外加的高度（0 = 原高度）。只在设置面板里往上拉 / 往下拉时改，关设置时回 0。
    /// 加在按键区上面（Metrics.extra），按键区、候选栏的位置和大小都不变，设置面板盖住整个容器。
    private var settingsExtra: CGFloat = 0
    /// 最多加多少：iPhone 竖屏让键盘总高到屏幕高的 55%（6.1 寸 844pt → 约 464pt，SE 667pt → 约 367pt），
    /// 至少留出屏幕上方 45% 给宿主（输入框、导航栏）；横屏到 62%；iPad 到 50%。不会小于 0。
    private func settingsMaxExtra() -> CGFloat {
        let screen = view.window?.windowScene?.screen.bounds ?? UIScreen.main.bounds
        let h = screen.height                       // 屏幕 bounds 跟着横竖屏转（iOS 8 起），竖屏是长边、横屏是短边
        let frac: CGFloat = isPad ? 0.5 : (isLandscape ? 0.62 : 0.55)
        let base = KeyboardGeometry.make(pad: isPad, landscape: isLandscape, phraseEdit: phraseEdit != nil, settingsExtra: 0)
        return max(0, floor(h * frac - base.total))
    }
    /// 设置面板拉了 delta：改高度，返回实际改了多少（到顶 / 到原高度就是 0）。2pt 以内的变化攒着不改，减少宿主重排。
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
    /// build-74（用户 2026-11-30：设置往上拉的一瞬间迟滞）：模拟器实测系统给的高度总比约束晚一步（根视图 = 上一步要的数），
    /// checkHeight 把这当成「被改高度」去摘装约束，一次拉动多校正 6～8 次、多一轮宿主重排，还会用掉每次出现 24 次的校正额度。
    /// 拉动中（最后一步后 0.4 秒内）不校正；停手 0.5 秒后再核对一次，真不对再按原规则校正。
    private var lastGrowAt = Date.distantPast
    private var growRecheckPending = false
    private var growing: Bool { Date().timeIntervalSince(lastGrowAt) < 0.4 }     // 2026-12-06：关设置那一步也算（不只面板开着时）
    private func scheduleGrowRecheck() {
        guard !growRecheckPending else { return }
        growRecheckPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            self.growRecheckPending = false
            if self.growing { self.scheduleGrowRecheck() } else { self.checkHeight() }
        }
    }
    /// 2026-12-06（用户：点设置后键盘顶部直接一次拉到最高，不要逐步长高、不要动画式闪动）：
    /// 设置面板的高度一次定好——打开时 = 上限（settingsMaxExtra），关掉时 = 0。只改一次约束常数。
    /// 2026-12-06 晚（用户）：改成一次性、单段 0.2 秒 ease-out 动画到目标高度（关时同样 0.2 秒一次缩回）：
    /// 只在 UIView.animate 里改一次约束常数 + layoutIfNeeded，系统把这一次变化插值成一段动画；
    /// 动画期间不校正高度（growing 0.4 秒覆盖 0.2 秒动画，之后 scheduleGrowRecheck 再核对一次），onGrow 仍不接，
    /// 不会回到「偏移变 → 长高 → 偏移又变」的逐步长高循环。出现过程中（firstFrameGuard）或不在窗口上时一步定好、不做动画。
    private static let settingsAnimDuration: TimeInterval = 0.2
    private func setSettingsHeightOnce(_ extra: CGFloat, animated: Bool = true) {
        let e = max(0, extra)
        guard abs(e - settingsExtra) >= 0.5 else { return }
        settingsExtra = e
        lastGrowAt = Date()
        scheduleGrowRecheck()
        let animate = animated && !firstFrameGuard && view.window != nil && !UIAccessibility.isReduceMotionEnabled
        // 先把之前排的版排掉（不动画），动画只包含这一次约束常数的变化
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
    /// 关设置时回到原高度：0.2 秒 ease-out 一次缩回（出现过程中 animated = false，一步回去）
    private func resetSettingsHeight(animated: Bool) {
        guard settingsExtra > 0 else { return }
        setSettingsHeightOnce(0, animated: animated)
    }

    /// 改高度只改约束的 constant（根视图唯一的高度约束），从不新建、从不摘下 / 装回。变了才要求重新排约束。
    /// build-79：调用处只有 viewDidLoad / 将出现 / updateViewConstraints / 转屏 / 设置面板；排版回调（viewWill/DidLayoutSubviews）里不调。
    private func updateHeight() {
        let t = targetHeight()
        guard t.isFinite, t > 50 else { return }     // build-31：NaN / 0 高度不往约束里写
        HeightDiag.wanted = t
        guard let c = heightConstraint else { return }
        if !c.isActive {
            // 我们从不摘它；真出现未生效只记一条（不装回，看日志判断是谁动的）
            if !heightInactiveLogged { heightInactiveLogged = true; StartupLog.mark("⚠️高度约束未生效 实例#\(logSeq) \(geo())") }
        }
        if setHeightConstant(t) {
            view.setNeedsUpdateConstraints(); view.setNeedsLayout()
        }
    }
    private var heightInactiveLogged = false

    /// build-12：系统每次要重新排约束时（包括切回宿主程序后约束被系统作废的情况）都重新声明一遍高度
    override func updateViewConstraints() {
        if !minimal { updateHeight() }     // 只改常数（变了才改）
        super.updateViewConstraints()
        life("更新约束 updateViewConstraints")
    }

    // MARK: 高度校正（build-12 简化）
    // 高度本来就由 required 约束决定；这里只是保险：量布局时发现根视图不是要的高度，按时间限流地
    // 把根视图的高度约束摘下再装回（让系统重新解一次约束），不再做 build-11 的 要+1 → 要 来回拉锯。
    private var heightOK = true
    private var lastSeenHeight: CGFloat = 0
    private var lastFix = Date.distantPast
    private var fixPending = false
    private var fixInFlight = false
    private var failStreak = 0
    private let maxFailStreak = 12
    /// build-30（iOS 26 / 27 防卡死）：每次出现最多摘装约束这么多次。failStreak 会被横竖屏 / 尺寸类变化清零，
    /// 如果系统在 iPad 上反复发尺寸类变化（KeyboardKit 报告 iOS 27 iPad 有「布局→状态更新→重绘→再布局」死循环），
    /// 只靠 failStreak 可能一直校正下去；这个总数不随这些事件清零，只在 viewDidAppear 清零。
    private var fixesThisAppear = 0
    private let maxFixesPerAppear = 24
    private var lastMeasure = Date.distantPast

    /// 两次校正之间至少隔多久：前 3 次 0.25 秒，之后 0.5、1、2、4、8 秒（封顶 8 秒）
    private func fixInterval() -> TimeInterval {
        let n = max(0, failStreak - 3)
        return min(8, 0.25 * pow(2, Double(n)))
    }

    /// 根视图上所有管高度的约束（我们的 + 系统的 + autoresizing 生成的）
    private func rootHeightConstraints() -> [NSLayoutConstraint] {
        let all = view.constraints + (view.superview?.constraints ?? [])
        return all.filter { c in
            c.isActive && (c.firstItem as? UIView) === view && c.firstAttribute == .height && c.secondItem == nil
        }
    }

    /// 诊断：根视图的“合适高度”、最高的子视图、根视图上的高度约束。不在排版过程中调用（异步）。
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
        HeightDiag.constraints = parts.isEmpty ? "无" : parts.joined(separator: " ")
        HeightDiag.systemConstraint = systemHeightConstraint()?.constant ?? 0
    }

    /// 系统自己加的高度约束（只用来在设置面板里显示）
    private func systemHeightConstraint() -> NSLayoutConstraint? {
        rootHeightConstraints().first { ($0.identifier ?? "").contains("Encapsulated-Layout-Height") }
    }

    /// 每次量布局（以及转屏、外观变化）都来这里看看高度对不对
    /// build-79：fix = false（排版回调里调）只记录、不排校正
    private func checkHeight(fix: Bool = true) {
        guard isViewLoaded, view.window != nil else { return }
        let h = view.bounds.height, want = targetHeight()
        guard h > 0 else { return }
        #if NQ_DIAG
        // build-40：重新激活后 2 秒内，根视图高度每变一次记一条结果
        if isPad && Date().timeIntervalSince(lastFix) < 2 && abs(h - lastSeenHeight) > 0.5 {
            HeightDiag.reassertLog("结果 根\(Int(h))" + (abs(h - want) <= 1 ? " 正常" : "≠要\(Int(want))"))
        }
        #endif
        HeightDiag.actual = h
        HeightDiag.maxActual = max(HeightDiag.maxActual, h)
        #if NQ_DIAG
        // 2026-12-06：systemLayoutSizeFitting 量根视图只给诊断看，正式版不在宿主呈现键盘时额外解一遍根视图约束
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
            recordGeometry()           // build-24：确认过的大小进缓存
            return
        }
        if abs(h - lastSeenHeight) > 1 && Date().timeIntervalSince(lastFix) > 1 {
            HeightDiag.forced += 1
            failStreak = 0
            NSLog("NqwbKeyboard height forced: want %.1f got %.1f (was %.1f)", want, h, lastSeenHeight)
        }
        heightOK = false
        lastSeenHeight = h
        guard fix else { return }      // build-79：viewDidLayoutSubviews 里不改根高度、不排校正
        // 2026-12-06 搜索框冷启动卡死：出现 / 收起转场中（presenting）系统给的是过渡高度，不校正，转场结束 settleAfterAppear 再核对
        if presenting {
            suppressedThisAppear += 1
            return
        }
        if growing { return }          // build-74：设置面板拉动中，系统晚一步跟上是正常的，不校正（停手后 scheduleGrowRecheck 再查）
        // build-40：iPad 不封顶（系统顶栏打字中会反复换样子），靠 padReassertAllowed 的 5 秒 6 次 + fixInterval 退避防循环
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
            guard !self.presenting else { return }   // 2026-12-06：转场中不校正
            guard !self.growing else { return }      // build-74：拉动中不校正，停手后 scheduleGrowRecheck 再查
            guard self.view.window != nil,
                  abs(self.view.bounds.height - self.targetHeight()) > 1 else { return }
            if self.isPad && !self.padReassertAllowed() {   // build-40：5 秒内次数满了 → 1 秒后再看
                self.lastFix = Date()
                self.failStreak = min(self.failStreak + 1, 20)
                self.scheduleFix()
                return
            }
            self.reassertHeight()
        }
    }

    /// build-79：不再摘下再装回约束（build-12～78 的做法）。只把常数再对一次，要求系统重新排约束和布局；不碰 superview、不改优先级。
    /// 仍限流（每次出现 24 次 / iPad 5 秒 6 次），转场中不做。
    private func reassertHeight(counted: Bool = true) {
        guard let hc = heightConstraint else { return }
        guard !presenting else { return }        // 2026-12-06：宿主呈现 / 收起键盘的转场中绝不摘装约束
        // build-30：每次出现最多 24 次（iPhone 不变）。build-40：iPad 改由 padReassertAllowed（5 秒 6 次）限流
        if isPad {
            guard padReassertAllowed() else { return }
            padReassertTimes.append(Date())
        } else {
            guard fixesThisAppear < maxFixesPerAppear else { return }
        }
        fixesThisAppear += 1
        if counted { HeightDiag.fixes += 1; failStreak += 1; fixInFlight = true }
        #if NQ_DIAG
        HeightDiag.appearMark("重新激活约束", view.bounds.height, want: layoutMetrics().total)
        if isPad { HeightDiag.reassertLog("reassert 根\(Int(view.bounds.height))→要\(Int(targetHeight()))") }
        #endif
        lastFix = Date()
        let t = targetHeight()
        guard t.isFinite, t > 50 else { return }     // build-31
        StartupLog.mark("校正高度（只重排，不摘装）实例#\(logSeq) 根\(Int(view.bounds.height))→要\(Int(t)) 本次出现第\(fixesThisAppear)次 \(geo())")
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
        round(view.layer, clip: false)                   // 只影响底色，不裁子视图
        if let b = _bar, abs(b.convert(CGPoint.zero, to: view).y) <= 1 {
            round(b.layer, clip: false)
            b.setTopCorners(r)
        } else { _bar?.setTopCorners(0); if let l = _bar?.layer { l.cornerRadius = 0 } }
        if let k = skinBg { round(k.layer, clip: true) }  // 皮肤底图是单独的 UIImageView，裁它只裁图
        if let f = photoFrost { round(f.layer, clip: true) }  // 2026-12-07（用户：Duo 截图顶角发深）：磨砂层没跟着圆，直角露在底图圆角外
        CATransaction.commit()
    }

    #if DEBUG && targetEnvironment(simulator)
    /// build-75 实验（只模拟器 Debug，/tmp/nqshot.json 的 shotNudge）：出现后把高度约束临时 +1pt、0.15 秒后改回，
    /// 看宿主那边多出来的约 17pt 浅色带会不会因为键盘尺寸变了一次而消失
    private func debugNudgeIfAsked() {
        guard let d = FileManager.default.contents(atPath: "/tmp/nqshot.json"),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], (o["shotNudge"] as? Bool) == true else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.view.window != nil else { return }
            self.debugNudge = 1
            self.updateHeight()
            self.geomRecord("微调+1", force: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self else { return }
                self.debugNudge = 0
                self.updateHeight()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.geomRecord("微调还原", force: true) }
            }
        }
    }
    #if DEBUG && targetEnvironment(simulator)
    /// 2026-12-07 符号面板改版截图（shot_symbols.py）：预填最近用过，4 秒后打开符号面板、切到第几类
    private func debugShotSymbols(_ o: [String: Any]) {
        if let r = o["shotRecentSymbols"] as? [String] { UserDefaults.standard.set(r, forKey: "recentSymbols") }
        guard let tab = o["shotSymTab"] as? Int, tab >= 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self else { return }
            self.showSymbols()
            self.symPanel?.select(tab: tab)
        }
    }
    #endif
    /// build-75 截图（shot_switch.py）：到时切到下一个输入法（系统 English），同按地球键；每个用例只切一次（/tmp/nqshot_switched 标记）
    private func debugShotSwitch(_ o: [String: Any]) {
        guard let at = o["shotSwitchAt"] as? Double, at > 0, !FileManager.default.fileExists(atPath: "/tmp/nqshot_switched") else { return }
        FileManager.default.createFile(atPath: "/tmp/nqshot_switched", contents: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + at) { [weak self] in
            self?.geomRecord("切走前", force: true)
            self?.advanceToNextInputMode()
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
    /// build-74：打开设置（计时），等 1 秒，再每 1/30 秒往上拉 6pt 共 80 步（480pt，超过上限），然后往下拉回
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

    /// build-74 截图诊断（模拟器 Debug 专用）：把根视图往上每层容器的类名、在窗口里的位置、圆角、遮罩、底色写到 /tmp/nqshot_tree.txt，
    /// 看系统键盘底板（圆角、顶边）到底在哪一层、什么位置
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
    /// build-75：出现 2 秒后再记一次位置（只模拟器 Debug；正式包空函数）
    private func geomRecordLater() {
        #if DEBUG && targetEnvironment(simulator)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.geomRecord("出现+2s") }
        #endif
    }
    private func updateTopCorners() {
        guard isViewLoaded else { return }
        #if DEBUG && targetEnvironment(simulator)
        if dumped < 3, view.window != nil { dumped += 1; dumpAncestors() }
        #endif
        guard !isPad else { return }
        applyTopCorners()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        life("已排版 viewDidLayoutSubviews")
        if minimal { return }
        updateTopCorners()             // build-74 顶圆角
        layoutSkinTopBand()            // build-75/76：皮肤顶部渐变只 iPhone 竖屏
        if photoFrost != nil { updatePhotoFrost() }      // 2026-12-07 整图皮肤：磨砂跟着按键位置走
        geomRecord("排版")              // build-75 位置记录（只模拟器 Debug；和上一条一样不记）
        // 2026-12-06 启动记录：出现 / 收起转场中根视图大小每变一次记一条（系统给的过渡高度）；build-79 起 15 秒内每次都记（life）
        if presenting, abs(view.bounds.height - logLastH) > 0.5 || abs(view.bounds.width - logLastW) > 0.5 {
            logLastH = view.bounds.height; logLastW = view.bounds.width
            StartupLog.mark("排版 实例#\(logSeq) 根 \(Int(logLastW))×\(Int(logLastH)) 要\(Int(targetHeight())) 窗口\(view.window == nil ? "无" : "有")")
        }
        #if NQ_DIAG
        HeightDiag.appearMark("排版", view.bounds.height, want: layoutMetrics().total)
        #endif
        checkHeight(fix: false)        // build-79：只记录（校正只在 已出现+0.5 秒 / 设置停手 / 转屏 / 尺寸类变化 时排）
        checkTouchOwner()
    }

    /// build-17 自检：按键区中间几点的触摸必须落到现在显示的那套键（26 键或九宫格），不能落到藏着的那套。
    /// 落错了：记到 NqDiag.check（关于页显示），并把藏着的那套关掉交互。DEBUG 下直接断言。
    private func checkTouchOwner() {
        guard !uiReleased else { return }            // build-47
        NqDiag.frames = "26键 \(keys.frameSummary) 九宫格 \(t9View.frameSummary) 区 \(Int(keys.frame.width))×\(Int(keys.frame.height))"
        guard keys.frame.height > 0, settingsPanel == nil, symPanel == nil, emojiPanel == nil,
              phrasePanel == nil, colorPanel == nil, grid == nil else { return }
        let shown: UIView = useT9 ? t9View : keys
        let hidden: UIView = useT9 ? keys : t9View
        let f = keys.frame
        for p in [CGPoint(x: f.midX, y: f.minY + f.height * 0.2), CGPoint(x: f.maxX - 8, y: f.minY + f.height * 0.6),
                  CGPoint(x: f.minX + 8, y: f.maxY - 8)] {
            guard let v = content.hitTest(p, with: nil) else { continue }
            if v === hidden || v.isDescendant(of: hidden) {
                NqDiag.check = "自检：触摸被藏着的\(useT9 ? "26键" : "九宫格")挡住，已修正"
                hidden.isUserInteractionEnabled = false
                assertionFailure("hidden layout receives touches")
                return
            }
            if !(v === shown || v.isDescendant(of: shown)) {
                NqDiag.check = "自检：触摸落到 \(String(describing: type(of: v)))"
                return
            }
        }
        NqDiag.check = "自检正常"
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        life("将转场 viewWillTransition 到 \(Int(size.width))×\(Int(size.height))", force: true)
        if minimal { return }
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            guard let self else { return }
            // build-19；2026-12-06：设置开着时转屏 = 新方向的上限（一次定好）
            if self.settingsPanel != nil { self.settingsExtra = self.settingsMaxExtra() } else { self.settingsExtra = 0 }
            self.failStreak = 0
            self.updateHeight()
            self.view.setNeedsLayout()
            self.checkHeight()
        }
    }

    /// build-40：iPad 键宽上限 80 只用于竖屏。横屏（如 iPad mini 6 宽 1133）不封顶时键宽约 97，封到 80 后整排居中，
    /// 左右各空出约一个键宽；横屏改为不封顶、铺满全宽。iPhone 不封顶（不变），iPad 竖屏仍 80（不变）。
    private func applyKeyWidthCap() {
        guard let keys = _keys else { return }       // build-47：界面已释放时不建
        let cap: CGFloat = (isPad && !isLandscape) ? 80 : .greatestFiniteMagnitude
        if keys.maxUnitWidth != cap { keys.maxUnitWidth = cap; keys.setNeedsLayout() }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        life("将排版 viewWillLayoutSubviews")
        if minimal { return }
        // build-79：这里不再 updateHeight()（排版回调里不改根高度；常数由 updateViewConstraints / 将出现 / 转屏 / 设置面板改）
        // build-47 兜底：界面已释放、却没走“将出现”就在窗口上排版（正常不会走到）→ 这次排版前按当前状态同步重建。
        // 只对最近一次出现的控制器做（旧控制器的视图万一还挂在隐藏的窗口上排版，不去重建它，免得界面又积起来）
        if uiReleased && view.window != nil && appearSeq == Self.appearCounter && appearSeq > 0 {
            rebuildUIIfReleased("排版时界面不在（未走将出现）")
            refresh()
        }
        applyKeyWidthCap()     // build-40：横竖屏切换时跟着改
        let m = layoutMetrics()
        let w = view.bounds.width
        // build-12：容器的高度永远是 m.total（约束决定），所以这里所有 frame 都只用常数算，
        // 不读 view.bounds.height —— 子视图的大小不会随系统给的高度变化，也就不可能把高度“养”大。
        // 从下往上排：按键区贴容器底边，容器贴根视图底边。
        let H = m.total
        let place = {
            // build-24：容器 frame 用常数算（根视图比要的矮时贴顶、比要的高时贴底，见 FirstFrame.contentFrame）
            let cf = FirstFrame.contentFrame(rootHeight: self.view.bounds.height, wanted: H)
            self.content.frame = CGRect(x: 0, y: cf.y, width: w, height: cf.height)
            guard !self.uiReleased else { return }       // build-47：界面已释放：只摆容器
            self.editStrip?.frame = CGRect(x: 0, y: m.stripY, width: w, height: m.strip)
            self.bar.frame = CGRect(x: 0, y: m.barY, width: w, height: m.bar)
            self.bar.topInset = m.barInset      // build-42：iPad 候选栏 85；build-43：上面一行 41（编码 + 按钮），候选行 44 贴底
            let kf = CGRect(x: 0, y: m.keysY, width: w, height: m.keys)
            // build-29（用户 2026-10-24）：123 页顶上不留候选栏的空条，按键往上占满（总高不变）
            // 2026-12-10：有计算结果候选时不让（否则「23*4=」的结果看不到），结果没了再让
            let cover = self.page == 3 && !self.useT9 && !self.calcCand && !self.numBarSticky
            self.bar.isHidden = cover
            // build-42：iPad 候选栏顶上空的 35 不给按键（按键只往上占到候选内容区顶，避开系统快捷栏错压的那段）
            self.keys.frame = cover ? CGRect(x: 0, y: m.barY + m.barInset, width: w, height: m.barContent + m.keys) : kf
            self.t9View.frame = kf
            // 面板都盖在按键区上（同一块地方），不额外占高度，超出部分裁掉
            for p in [self.grid as UIView?, self.symPanel, self.emojiPanel, self.phrasePanel, self.colorPanel] {
                p?.frame = kf
                p?.clipsToBounds = true
            }
            self.symPanel?.frame = self.symPanelFrame       // build-29：符号面板连候选栏那一条也占上（总高不变）
            // build-19：设置面板盖住整个容器（含跟手长高的部分）
            self.settingsPanel?.frame = CGRect(x: 0, y: 0, width: w, height: H)
            self.settingsPanel?.clipsToBounds = true
        }
        // build-24：出现过程中（loadView → viewDidAppear）排版一步到位，不跟着宿主的动画走、不要隐式动画
        if firstFrameGuard {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            UIView.performWithoutAnimation(place)
            CATransaction.commit()
        } else {
            place()
        }
    }

    // MARK: 装了新版本后旧进程还在跑（build-7）
    @objc private func hostWillEnterForeground() { exitIfStale() }

    /// 正在运行的程序的 build 号和磁盘上 Info.plist 里的不一样 = 这是旧进程：退出，iOS 会用新程序重新启动键盘
    ///
    /// build-26：App Store 版（编译条件 NQ_APPSTORE）整段不编进去，绝不调用 exit()。
    ///   原因：苹果技术说明 QA1561 要求程序不要自己 exit()（审核时看起来就是崩溃）；而且 App Store / TestFlight 更新时系统会结束这个 App 的
    ///   旧扩展进程，不存在“装了新版还跑旧进程”（那是 TrollStore 覆盖安装才有的）。没有和“进程重启”等价的安全做法
    ///   （已载入的代码换不掉），所以 App Store 版不需要也不做任何替代。TrollStore 版行为不变。
    private func exitIfStale() {
        #if !NQ_APPSTORE
        guard BuildCheck.isStale() else { return }
        learn.save(sync: true)          // build-22：马上 exit(0)，这里必须同步写完
        PassiveDiag.willExit("装了新版本，旧进程自己退出")
        exit(0)
        #endif
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        life("textDidChange")           // build-79：只记时间和几何，不记内容
        if minimal { return }
        openProxy("textDidChange")
        // 2026-12-06：防重入（宿主在我们刷新时同步改文字 / 清空搜索框，会在这里面再进来一次）
        guard !inTextDidChange else { return }
        inTextDidChange = true
        defer { inTextDidChange = false }
        #if NQ_DIAG
        PassiveDiag.event("textDidChange 类型\(pxKeyboardType()?.rawValue ?? -1)")
        CommitDiag.add("textDidChange 光标前「\(CommitDiag.tail(pxBefore()))」" + (composing ? " 码「\(engine.code)」" : ""))   // build-45
        #endif
        // build-23：宿主改了光标前文字（按了宿主的发送、宿主清空输入框、点了别处）而我们还留着编码 / 候选 / 联想
        // → 清掉（不关面板）。自己上屏 / 删字造成的变化不算（acceptedBefore 里有上屏前后的文字）。
        let now = pxBefore() ?? ""
        let busy = composing || !assocList.isEmpty || pinQuestion
        if busy && phraseEdit == nil && KeepRule.hostChanged(accepted: acceptedBefore, now: now) {
            #if NQ_DIAG
            PassiveDiag.cleared("宿主改了光标前文字（发送 / 清空 / 点了别处）· 之前「\(acceptedBefore.last?.suffix(6) ?? "")」现在「\(now.suffix(6))」· " + diagState())
            #endif
            resetComposition(closePanels: false)
            refresh()
        }
        acceptedBefore = [now]
        if let b = pxBefore() { calcTail.set(b) }        // 2026-12-10：读得到就按宿主的实际文字重设
        if Self.lastField?.owner == ownerID { Self.lastField?.before = now; Self.lastField?.at = Date() }
        if engine.isComposing { saveCodeSnapshot() }     // build-46：宿主同步了光标前文字，存档里的文字跟着更新
        updateReturnKey()
        // build-13：英文状态光标被挪了（点了别处）也要重新算单词补全
        if !chinese && !composing && phraseEdit == nil { refresh() }
        let dark = pxAppearance() == .dark || traitCollection.userInterfaceStyle == .dark
        if Settings.shared.skin == 0 && (theme.background == Theme.classicDark.background) != dark { applyTheme() }
        else if let v = theme.variantDark, v != dark { applyTheme() }      // 2026-12-13 彩虹 / 极光幻彩也跟随系统深浅色
        else if !SkinCatalog.normalized(NqPrefs.skinPack).isEmpty && skinDark != dark { applyTheme() }      // 1.0.1 皮肤分深浅两版
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        life("外观变化 traitCollectionDidChange")
        if minimal { return }
        // build-23：重新出现时系统也会调这里（挂到窗口上），外观（深 / 浅色）没变就不重新上色、不重排
        if previous?.userInterfaceStyle != traitCollection.userInterfaceStyle { applyTheme() }
        #if NQ_DIAG
        HeightDiag.appearMark("外观变化", view.bounds.height, want: layoutMetrics().total)
        #endif
        if previous?.verticalSizeClass != traitCollection.verticalSizeClass
            || previous?.horizontalSizeClass != traitCollection.horizontalSizeClass {
            failStreak = 0
            DispatchQueue.main.async { [weak self] in self?.checkHeight() }
        } else if isPad {
            // build-40：iPad 外观变化（系统顶栏换样子时常伴随）也查一次高度，不对就重新激活
            DispatchQueue.main.async { [weak self] in self?.checkHeight() }
        }
    }

    // MARK: theme / layout
    static func noEdgeBlur(_ v: UIView) {
        if #available(iOS 26.0, *), let sv = v as? UIScrollView {
            sv.topEdgeEffect.isHidden = true; sv.bottomEdgeEffect.isHidden = true
            sv.leftEdgeEffect.isHidden = true; sv.rightEdgeEffect.isHidden = true
        }
        v.subviews.forEach { noEdgeBlur($0) }
    }
    /// build-68（用户 2026-11-30）：符号面板跟皮肤走——功能键（返回/123/删除/分类）用皮肤功能键色，符号格用字母键色，底色用皮肤纯色底；无皮肤 = 原主题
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
        // 1.0.1 皮肤（SkinStore）：look == nil（默认「无」）时和原来完全一样，不多建视图
        let look = SkinStore.shared.look(dark: dark, scale: traitCollection.displayScale > 0 ? traitCollection.displayScale : 3)
        // 2026-12-13 彩色主题（彩虹 / 极光幻彩）+ 皮肤：皮肤优先、不叠加——以经典为底再套皮肤（同主程序预览）
        if look != nil, ColorThemes.isColorStyle(Settings.shared.skin) {
            theme = dark ? .classicDark : .classic
            inputView?.backgroundColor = theme.background
        }
        // 2026-12-07 整图皮肤：候选栏底色换成和字母键同色、更透一些的磨砂条，露出整张图；字色跟深浅模式
        if look?.photo != nil {
            let a = CGFloat(PhotoSkin.keyAlpha) * 0.55
            theme.bar = dark ? UIColor(white: 0.16, alpha: a) : UIColor(white: 1, alpha: a)
            theme.candText = dark ? .white : .black
            theme.hint = dark ? UIColor(white: 1, alpha: 0.7) : UIColor(white: 0, alpha: 0.6)
        }
        photoActive = look?.photo != nil
        bar.apply(theme: theme)
        Self.noEdgeBlur(view)       // build-65：iOS 26+ 滚动视图自带边缘模糊会盖住候选字（测试者 iOS 27.3 深色看不清），一律关掉
        let keyTheme = look?.keyTheme(theme) ?? theme
        keys.theme = keyTheme
        t9View.theme = keyTheme
        t9View.skin = T9View.Skin(letter: look?.letterTile, fn: look?.funcTile, pressed: look?.pressedKey,
                                  space: look?.spaceKey, ret: look?.returnKey, spaceFill: look?.spaceFill,
                                  spaceArt: look?.spaceArt ?? 0...1, flowers: look?.t9Flowers ?? [:])
        KeyCap.hideNameOnArt = look?.spaceHideName ?? false     // build-60 二改：先于下面几项（它们变了会重排按键）
        keys.skinSpace = look?.spaceKey
        keys.skinReturn = look?.returnKey
        keys.skinLetter = look?.letterTile
        keys.skinFunc = look?.funcTile
        keys.skinPressed = look?.pressedKey
        keys.skinSpaceFill = look?.spaceFill
        keys.skinSpaceArt = look?.spaceArt ?? 0...1
        keys.skinLetterKeys = look?.letterKeys ?? [:]      // build-59：每键图（木棉）；九宫格不用
        bar.setSkin(background: look?.candBarBg)
        applySkinBackground(look?.photo?.background ?? look?.keyboardBg, color: look?.keyboardColor, aspectFill: look?.photo != nil)
        applyPhotoFrost(look?.photo?.frost)
        applySkinTopBand(dark: dark, look: look)
        updateTopCorners()  // build-75：有无皮肤会改顶圆角，重算一次
        symPanel?.apply(theme: symTheme)
        emojiPanel?.apply(theme: theme)
        phrasePanel?.reload(theme: theme)
        colorPanel?.apply(theme: theme)
        if refreshing { refresh() }
    }

    /// 1.0.1 皮肤：键盘整体背景图垫在 content 最底层（不收触摸）；nil = 移除
    private var skinBg: UIImageView?
    private var skinDark = false        // 皮肤用的是哪一版（深 / 浅），外观变了才重贴
    /// build-60：没有背景图但有 keyboardColor（木棉）= 纯色底，不读图
    private func applySkinBackground(_ img: UIImage?, color: UIColor? = nil, aspectFill: Bool = false) {
        guard img != nil || color != nil else { skinBg?.removeFromSuperview(); skinBg = nil; return }
        let v = skinBg ?? UIImageView()
        v.image = img
        v.backgroundColor = img == nil ? color : nil
        // 2026-12-07 整图皮肤：等比铺满、居中裁切。2026-12-10 独立数字行开着（键盘高出一行）：普通皮肤的背景图也改等比铺满、居中裁切，不再拉伸变形
        v.contentMode = (aspectFill || KeyboardGeometry.numberRow) ? .scaleAspectFill : .scaleToFill
        v.clipsToBounds = true
        v.isUserInteractionEnabled = false
        v.frame = content.bounds
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if v.superview !== content { content.insertSubview(v, at: 0) }
        skinBg = v
    }

    // MARK: 2026-12-07 整图皮肤：磨砂
    /// 现在用的是整图皮肤（回车键一直用强调色）
    private var photoActive = false
    /// 模糊版整图，铺在背景图上面、按键下面，用按键（和候选栏）的形状裁出来 = 键面磨砂；键面半透明色再盖在上面。
    /// 和背景图同大小、同样等比铺满，所以模糊的内容正好对上键下面那块图。nil = 没有整图皮肤或模糊为 0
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
    /// 重画磨砂的形状：看得见的那一套按键（26 键或九宫格）的每个键 + 候选栏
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

    /// 2026-12-10：无痕模式时空格键上带「无痕」（看得见的提示）
    private func spaceLabel() -> String {
        let base = spaceLabelBase()
        guard noTrace else { return base }
        return base == "空格" ? "无痕" : "无痕 · " + base
    }
    private func spaceLabelBase() -> String {
        if page == 3 { return "空格" }
        // build-35：98 码表时空格上显示「念青五笔98」
        // build-44：一号 / 二号词库时显示「一号词库」「二号词库」
        let name = NqTable.isSlot(engine.table) ? NqTable.label(engine.table) : NqEdition.name(engine.edition)
        guard chinese else { return "空格" }
        let py = pinyin != nil || (useT9 && t9Py)
        // build-49：码表选临时拼音：26 键一直显示「临时拼音」（打字时不变，不多重排）；九宫格拼音也显示「临时拼音」，切到九宫格五笔显示五笔名
        if engine.pinyinTable && (py || !useT9) { return NqTable.label(NqTable.pinyin) }
        if t9Nq && useT9 { return "全拼" }          // 2026-12-13：九宫格拼音（选一号 / 二号词库时走码表，显示词库名）
        return py ? "拼音" : name
    }

    /// build-49：码表「临时拼音」开 / 关变了 → 九宫格默认模式跟着变（临时拼音 = 九宫格拼音），拼音状态不跨码表保留
    private func syncPinyinTable() {
        if NqApp.pinyinOnly { return }      // 念青拼音：九宫格跟方案（t9Py 由 engine.pinyinTable 算，不用跟）
        let on = engine.pinyinTable
        guard t9PyFollowsTable != on else { return }
        let first = t9PyFollowsTable == nil
        t9PyFollowsTable = on
        if first && !on { return }       // 第一次、没选临时拼音：t9Py 保持原样（= build-48）
        if t9PyWubi != on { t9Reset(); t9PyWubi = on }
    }

    /// build-28：标点页长按用的 中文标点 → 对应的英文标点
    static let punctPairs: [String: String] = [
        "，": ",", "。": ".", "？": "?", "！": "!", "：": ":", "；": ";", "（": "(", "）": ")",
        "“": "\"", "”": "\"", "‘": "'", "’": "'", "、": "\\", "～": "~", "—": "_", "－": "-",
        "／": "/", "＠": "@", "…": "...", "《": "<", "》": ">", "【": "[", "】": "]", "·": "`",
    ]
    /// 英文标点 → 中文标点（一对多的取常用的那个：" → “，' → ‘）
    static let punctPairsBack: [String: String] = [
        ",": "，", ".": "。", "?": "？", "!": "！", ":": "：", ";": "；", "(": "（", ")": "）",
        "\"": "“", "'": "‘", "\\": "、", "~": "～", "_": "—", "-": "－", "/": "／", "@": "＠",
        "<": "《", ">": "》", "[": "【", "]": "】", "`": "·",
    ]

    private func rebuildKeys() {
        guard !uiReleased else { return }            // build-47：界面已释放：重建时 buildUI 会整排建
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
            // build-48（用户 2026-11-05 草案三改）：iPhone 数字页。五列等宽（各 2 个字母键宽），数字三列居中：
            //   左列独立五键 + - * / 返回（每键约 4/5 行高，和右边四行同顶同底）；
            //   中间 123 / 456 / 789 / 空格 0 .（半角）；右列 退格 / % / 符 / 回车。
            //   有地球键时，地球键与「返回」左右各占一半。具体位置由 KeyboardView.layoutNumSides 排；
            //   rows 只是给它的键（第 4 行 = 左列第五键 返回（+ 地球））。
            // 数字页是英文数字状态，长按全用英文 / 半角：. → , : ; ? !；- → _；+ → ±；* → ×；/ → ÷；% → ‰ @。
            // iPad 不变（见下面 case 3）。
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
            // build-48：以下为 iPad 数字页（build-29 起的排法，不变）
            // 九宫格数字：左边两列常用数字符号，中间 3×3 + 0，右边 删除 / 符号 / 空格 / 回车
            func d(_ s: String) -> Key { Key(kind: .char(s), label: s, width: 2) }
            func p(_ s: String, _ alts: [String] = []) -> Key {
                var k = Key(kind: .char(s), label: s, width: 1); k.alts = alts; return k
            }
            var comma = Key(kind: .char(","), label: ",", width: 2); comma.alts = ["，", "、", "；", ";"]   // build-12：去掉和键本身相同的 ,
            var dot = Key(kind: .char("."), label: ".", width: 2); dot.alts = ["。", "…", ":", "："]   // build-12：去掉和键本身相同的 .
            // build-29（用户 2026-10-24）：右列 退格 / 符 / 空格 / 回车，去掉挤在一起的「#+=」（符 › 更多 里都有）；
            // 左下「返回」拆成「中」「英」：直接回字母键盘并定好中英状态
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
            // build-28（用户 2026-10-24，参考百度五笔）：「符」先进这一页——第一排数字，下面两排常用标点；
            // 标点键长按出同一个标点的中文 / 英文两种写法（默认选中键上的那个）；「更多」进完整符号面板（分类竖排）。
            // 底行：返回 / 表情 / 123 / 中英（build-29：直接回中文字母键盘）/ 空格 / 发送；退格在第三排右边。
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
            let r2 = zh ? "- / ： ； （ ） — @ “ ”" : "- / : ; ( ) _ @ \" '"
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
            // build-30（用户 2026-10-24）：去掉左下「返回」——和「中英」键重复（中英键直接回字母键盘），空出的宽度给空格
            var bottom = [Key(kind: .emojiPanel, label: "😊", width: fn),
                          Key(kind: .page(3), label: "123", width: fn)]
            if globe { bottom.append(globeKey) }
            bottom.append(Key(kind: .lang, label: zh ? "中" : "英", width: fn))
            let used = bottom.reduce(0) { $0 + $1.width } + ret.width
            bottom.append(Key(kind: .space, label: spaceLabel(), width: 10 - used))
            bottom.append(ret)
            rows.append(bottom)
        case 1, 2:
            // build-18：「#+=」页按 iOS 系统键盘的第二页符号重做（用户 2026-10-20）。
            // 原来九宫格数字的「#+=」进的是一个又带一排数字的 10 列符号页（第 1 页），第三排左键又叫「#+=」、
            // 再进第 2 页，第 2 页同一个键却叫「123」回第 1 页；底行还有「123」回九宫格数字——三套数字 / 符号页互跳、
            // 数字重复、同一个位置的键名字和去向都不一致。现在只留一页：
            //   第一排 [ ] { } # % ^ * + =，第二排 _ \ | ~ < > € £ ¥ •，第三排「123」（回九宫格数字）. , ? ! ' ⌫；
            //   中文状态用全角：【 】 ｛ ｝ # % ^ * + = / _ — \ | ～ 《 》 ￥ & · / … ， 、 ？ ！ ‘（照系统中文键盘）。
            // 键的样式、高度和字母页相同（同一个 KeyboardView）。第 1 页不再使用（.page(1) 也到这一页）。
            let zh = chinese
            let r1 = zh ? "【 】 ｛ ｝ # % ^ * + =" : "[ ] { } # % ^ * + ="
            let r2 = zh ? "_ — \\ | ～ 《 》 ￥ & ·" : "_ \\ | ~ < > € £ ¥ •"
            let r3 = zh ? "… ， 、 ？ ！ ‘" : ". , ? ! '"
            let r3keys = r3.split(separator: " ").map(String.init)
            let side: CGFloat = 1.4
            let midW = (10 - side * 2) / CGFloat(r3keys.count)
            rows = [r1.split(separator: " ").map { ch(String($0)) },
                    r2.split(separator: " ").map { ch(String($0)) },
                    [Key(kind: .page(3), label: "123", width: side)]
                        + r3keys.map { Key(kind: .char($0), label: $0, width: midW) } + [back]]
            var bottom = [Key(kind: .page(0), label: "返回", width: 1.3),
                          Key(kind: .symPanel, label: "符", width: 1.2),
                          Key(kind: .emojiPanel, label: "😊", width: 1.2)]       // build-13：副布局直接到表情
            if globe { bottom.append(globeKey) }
            let used = bottom.reduce(0) { $0 + $1.width } + ret.width
            bottom.append(Key(kind: .space, label: spaceLabel(), width: 10 - used))
            bottom.append(ret)
            rows.append(bottom)
        default:
            let up = shift != .off
            let zh = chinese
            let zhUp = zh && Settings.shared.zhUpper     // build-54：中文时字母显示大写（开关，默认开）
            func L(_ s: String, _ alts: String) -> [Key] {
                let a = alts.split(separator: " ").map(String.init)
                return s.split(separator: " ").enumerated().map { i, c in
                    let t = up ? c.uppercased() : String(c)
                    var k = Key(kind: .char(t), label: (up || zhUp) ? c.uppercased() : String(c))
                    k.alt = i < a.count ? a[i] : nil
                    k.alts = Self.longPressChoices(letter: String(c), alt: k.alt, chinese: zh, upper: up)
                    return k
                }
            }
            // build-31（用户 2026-10-29）：iPad 中文字母页改成斜排——Q 左顶格，A 退半格，Z 再退半格（M 落在 J、K 之间）；
            // 「、」放第一排最右，「。」放第二排最右，「，」放 M 右边一格（点按 / 上划 / 长按同 iPhone 的快捷标点键），退格占后两格；
            // 底行 中英 /（地球）/ 123 | 空格（居中）| 符 / 回车。具体位置由 KeyboardView.layoutPadStagger 排。
            // build-35（用户 2026-10-31）：取消斜排和「、」「。」键，见下面 padZh；底行由 KeyboardView.layoutPadBottom 排（中英文一样）。
            let padZh = isPad && zh
            func punctKey() -> Key {
                // build-14/15/18/19：「，。」键：点按 / 上划 / 长按一排 / 默认选中 都来自设置「自定义快捷标点键位」（PunctKey.swift）
                let pk = PunctKeyStore.load()
                var cp = Key(kind: .punct(Self.punctKind(pk.tap)), label: pk.keyLabel)
                cp.alt = pk.up
                cp.alts = pk.long
                cp.altDefault = pk.longDefaultIndex
                return cp
            }
            let row1 = L("q w e r t y u i o p", "1 2 3 4 5 6 7 8 9 0")
            var row2 = L("a s d f g h j k l", zh ? "！ @ # ￥ % & * （ ）" : "! @ # $ % & * ( )")
            if zh && Engine.schemeUsesSemicolon {
                // 2026-12-10（用户：照原生键盘）微软 / 搜狗 / 紫光双拼的 ing 在分号键：中文第二行 L 右边加「;」。
                // KeyboardView 按键宽单位排，第二行 10 个键就和第一行一样铺满（iPad 同）。打拼音时 ; = 韵母 ing，没打字时按标点规则出 ；
                var semi = Key(kind: .char(";"), label: ";")
                semi.alt = "："
                semi.alts = ["；", ";", "：", ":"]
                row2.append(semi)
            }
            // build-69（用户 2026-11-30）：没有地球键的 iPhone（全面屏）第三排左边改放「符」（中英文一样，切换不挪位置），
            // 中文去掉上档（大写靠长按字母）；英文上档挪到底行空格右边，顶替「/」（「/」并进「.」的长按）。
            // 底行 123 / 中英 各 1.25 → 空格左沿对齐 X 左沿；中文空格到 N 右沿（正中，同系统键盘），英文到 B 右沿。
            let symRow = !isPad && !globe
            var row3: [Key] = [symRow ? Key(kind: .symPanel, label: "符", width: 1.2) : Key(kind: .shift, label: "", width: 1.2)]
                + L("z x c v b n m", zh ? "- ： ； “ ” 、 ？" : "- : ; \" ' / ?")
            if padZh {
                // build-35（用户 2026-10-31）：iPad 中文字母页改成和英文一样的疏朗排法（不再斜排），去掉第一、二排右边的「、」「。」；
                // M 右边是「，」快捷标点键，点按 / 上划 / 长按一排和 iPhone 完全一样（长按里有 。、 等）。
                row3.append(punctKey())
            }
            if padZh {
                // build-35：多了「，」键，退格让出宽度（1.4 → 0.8），第三排总宽和第一排一样，字母键大小和英文状态相同
                var b = back; b.width = 0.8
                row3.append(b)
            } else {
                row3.append(back)
            }
            // build-14：shift 和底行 123 一样宽（1.2），在 KeyboardView 里贴最左排，和 Z 之间留空隙（参考百度）
            rows = [row1, row2, row3]
            // 2026-12-10（用户）：独立数字行——26 个字母键上面一行 1～0（iPhone / iPad、中英文；数字页不加）。
            // 念青拼音（2026-12-11）：只在中文布局 = 26 键时；九宫格布局时整个键盘都不加（NqPrefs.numRowActive）
            // 键盘高度在 KeyboardGeometry 里多算一行（行高不变）；点按直接上屏数字（打着编码时先上屏，同数字页），见 handle
            if KeyboardGeometry.numberRow {
                rows.insert("1234567890".map { c -> Key in
                    var k = Key(kind: .char(String(c)), label: String(c)); k.numRow = true; return k
                }, at: 0)
            }
            keys.padStagger = false      // build-35：不再斜排（layoutPadStagger 保留不用）
            keys.padBottom = isPad
            keys.nativeLetters = !isPad  // 2026-12-12（用户）：iPhone 竖屏字母区按原生几何（NativeGeometry.swift；横屏 / Duo 内屏在 KeyboardView 里判断后不走）
            // build-14：符 / 123 / 中（英）一样宽 = 原来的 123（1.2）；空格左边的逗号键去掉，空出的宽度给空格
            // build-28（用户 2026-10-24）：中、英文状态底行左边顺序一样：符 / 123 /（地球）/ 中英，切换时不挪位置；
            // 中英键画成「中英」两个字，现在的那个用强调色（KeyboardView.langText）
            let fn: CGFloat = 1.2
            let symRight = !isPad && globe
            var retB = ret
            var bottom: [Key]
            if isPad {
                // 用户 2026-10-29 23:00：iPad 习惯左下是 中英 / 地球 / 123
                // build-35（用户 2026-10-31）：英文状态也一样，切换时 中英 键不再跑到第四个位置
                bottom = [Key(kind: .lang, label: chinese ? "中" : "英", width: fn)]
                if globe { bottom.append(globeKey) }
                bottom.append(Key(kind: .page(3), label: "123", width: fn))
            } else if symRight {
                // build-55（用户 2026-11-17）：有地球键的 iPhone（iPhone Duo、带 Home 键的 SE 等）参考 iPad，「符」挪到空格右边，
                // 左 123 / 地球 / 中英 = 右 符 /（，。或 .）/ 回车 = 3.5 键宽，空格居中（3.0 键宽）
                bottom = [Key(kind: .page(3), label: "123", width: fn), globeKey,
                          Key(kind: .lang, label: chinese ? "中" : "英", width: fn)]
            } else {
                // build-69：「符」已挪到第三排左边（symRow），这里只剩 123 / 中英
                bottom = [Key(kind: .page(3), label: "123", width: 1.25),
                          Key(kind: .lang, label: chinese ? "中" : "英", width: 1.25)]
            }
            if chinese {
                if padZh {
                    // build-31：空格宽度、两边键宽由 layoutPadStagger 按“空格居中”重新分配，这里的宽度只是占位
                    // build-36：占位宽度凑满 10，否则底行比字母行宽，maxUnits 变大，整个键盘两边空出约一个键位
                    let used = bottom.reduce(0) { $0 + $1.width } + 1 + ret.width
                    bottom.append(Key(kind: .space, label: spaceLabel(), width: max(1, 10 - used)))
                    bottom.append(Key(kind: .symPanel, label: "符", width: 1))
                } else if symRight {
                    retB.width = 1.5
                    bottom.append(Key(kind: .space, label: spaceLabel(), width: 10 - 3.5 - 3.5))
                    bottom.append(Key(kind: .symPanel, label: "符", width: 1))
                    bottom.append(punctKey())
                } else {
                    // build-69：2.5 | 空格 5（X 左沿～N 右沿，居中）| ，。1 + 回车 1.5
                    retB.width = 1.5
                    bottom.append(Key(kind: .space, label: spaceLabel(), width: 5))
                    bottom.append(punctKey())
                }
            } else {
                // build-13：英文状态底行：123 (地球) 英 @ 空格 / . 回车
                // build-28：@ 移到候选栏右上角（原简 / 繁的位置），这里改放「符」，和中文状态对齐
                // build-58（用户 2026-11-22）：「.」长按 = 英文常用标点一排（仿中文「，。」键长按，往左滑选别的）；
                // 点按已经是 .，长按默认选最右边的 ,；不常用的标点放「/」长按（不放网址后缀）
                let dotCommon = ["@", ";", ":", "'", "\"", "!", "?", ".", ","]
                var slash = Key(kind: .char("/"), label: "/")
                slash.alts = ["/", "\\", "|", "…", "#", "&", "-", "_", "="]
                var dot = Key(kind: .char("."), label: "."); dot.alts = dotCommon; dot.altDefault = dotCommon.count - 1
                if isPad {
                    // build-35（用户 2026-10-31）：iPad 英文底行 = 中英 / 地球 / 123 | 空格 | 符 . / 回车（宽度由 layoutPadBottom 分）
                    // build-36：占位宽度凑满 10（同上，英文状态原来两边空出约一个退格键宽）
                    let used = bottom.reduce(0) { $0 + $1.width } + 3 + ret.width
                    bottom.append(Key(kind: .space, label: spaceLabel(), width: max(1, 10 - used)))
                    bottom.append(Key(kind: .symPanel, label: "符", width: 1))
                    bottom.append(dot)
                    bottom.append(slash)
                } else if symRight {
                    // build-55：右边只放 符 / . / 回车（3.5），「/」并进「.」的长按第一个
                    retB.width = 1.7
                    var d = dot; d.width = 0.9; d.alts = ["/"] + dot.alts; d.altDefault = d.alts.count - 1   // 没有「/」键：/ 放最左
                    bottom.append(Key(kind: .space, label: spaceLabel(), width: 10 - 3.5 - 3.5))
                    bottom.append(Key(kind: .symPanel, label: "符", width: 0.9))
                    bottom.append(d)
                } else {
                    // build-69：2.5 | 空格 4（X 左沿～B 右沿）| 上档 1 + . 1 + 回车 1.5；「/」并进「.」长按最左
                    retB.width = 1.5
                    // build-69（用户 2026-11-30 20:02）：仿中文「，。」键：键面 ,. 上角 ?；点按 , 上划 ? 长按一排（/ 最左，默认 .）
                    // 2026-12-07（用户）：这个键也可以在「自定义快捷标点键位 › 英文」里改（PunctKeyStore english）；
                    // 没改时键面是按系统字形排的「,.」（CommaDotKey.swift），改了就显示 点按 + 长按默认 的字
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
        rows = decorateAtPhrases(rows)       // 2026-12-10 @键短语
        KeyCap.altStyle = NqPrefs.altStyle   // 2026-12-10 上档显示（KeyCap.setKey 里用）
        keys.popupChinese = page == 4 ? symChinese : chinese   // 2026-12-12 长按「全 / 半」角标：符号页按 symChinese，其余按 chinese
        keys.setRows(rows)
        // build-15：中文字母页 + 九宫格设置 = 显示九宫格，26 键藏起来
        let t9 = useT9
        keys.isHidden = t9
        t9View.isHidden = !t9
        // build-17：双保险——藏起来的那个不收触摸，显示的那个排在另一个上面（同一块区域）
        keys.isUserInteractionEnabled = !t9
        t9View.isUserInteractionEnabled = t9
        // 只调这两个之间的前后，不动盖在上面的面板
        if t9 { content.insertSubview(t9View, aboveSubview: keys) } else { content.insertSubview(keys, aboveSubview: t9View) }
        if !t9 && !t9Digits.isEmpty { t9Reset() }
        NqDiag.mode = (t9 ? "九宫格" : "26键") + (chinese ? "中" : "英") + " 第\(page)页"
        updateShiftLook()
        updateReturnKey()
        lastKeysSignature = keysSignature()
    }

    /// 2026-12-10 @键短语：单独的 @ 键长按（规则见 AtPhrase.decorate；2026-12-13 用户 12:23：一律 = 候选栏 @ 那一排，邮箱在前 + ＠ @，没设只有 ＠ @；「，。」「.」「%」、字母键等长按一排不动）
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
    /// 2026-12-10 @键短语：上屏一条短语——打着编码时先上屏（同其他长按符号），文字原样（不做英文自动大写等），
    /// 不记常用 / 最近用过 / 词频（无痕时同样只上屏）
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

    /// 2026-12-10 独立数字行：按设置更新 KeyboardGeometry.numberRow，变了返回 true（调用处再 updateHeight / 重排）。
    /// 只在键盘将出现、关设置面板时调——设置面板开着时高度不跟着跳
    @discardableResult private func syncNumberRow() -> Bool {
        let v = NqPrefs.numRowActive          // 念青拼音：中文布局是九宫格时不加（英文的 26 键也不加，键盘高度不随中英切换跳）
        guard v != KeyboardGeometry.numberRow else { return false }
        KeyboardGeometry.numberRow = v
        return true
    }

    /// build-23：按键布局取决于这些；重新出现时一样就不重排（只更新回车 / 空格的字），少一次整排按键重建
    private var lastKeysSignature = ""
    private func keysSignature() -> String {
        "\(page)|\(chinese)|\(symChinese)|\(shift)|\(pxNeedsGlobe())|\(Settings.shared.t9)|\(isPad)|\(Settings.shared.zhUpper)|\(Engine.schemeUsesSemicolon)|\(noTrace)|\(KeyboardGeometry.numberRow)|\(NqPrefs.altStyle)|\(NqPrefs.atEmails.joined(separator: "\u{1}"))"     // 2026-12-10：无痕（空格键字样）
    }
    private func rebuildKeysIfNeeded(force: Bool) {
        if force || keysSignature() != lastKeysSignature { rebuildKeys() } else { updateReturnKey() }
    }

    /// build-19：「，。」键点按的标点 → Key.punct 的参数。， 和 。 仍走引擎（打着编码时先上屏首选，和 build-18 一样），
    /// 其它标点原样输出（先上屏正在打的编码）
    private static func punctKind(_ tap: String) -> String {
        switch tap { case "，": return ","; case "。": return "."; default: return "\u{1}" + tap }
    }

    /// 长按字母键弹出的选择：键上的小字、数字、小写 / 大写字母、相关标点
    private static func longPressChoices(letter: String, alt: String?, chinese: Bool, upper: Bool) -> [String] {
        let digits: [String: String] = ["q": "1", "w": "2", "e": "3", "r": "4", "t": "5",
                                        "y": "6", "u": "7", "i": "8", "o": "9", "p": "0"]
        let extra: [String: [String]] = [
            "！": ["!"], "@": [], "#": [], "￥": ["$", "¥"], "%": [], "&": [], "*": [], "（": ["("], "）": [")"],
            "-": ["——", "_"], "：": [":"], "；": [";"], "“": ["‘", "\""], "”": ["’"], "、": ["《", "/", "\\"],
            "？": ["》", "！", "?", "…"],   // build-31（用户 2026-10-29）：N 长按有《，M 长按有》（iPhone、iPad 都是）
            "!": ["！"], "$": ["¥", "￥"], "(": ["（"], ")": ["）"], ":": ["："], ";": ["；"],
            "\"": ["“", "”"], "'": ["‘", "’"], "/": ["、", "\\"], "?": ["？", "!"],
        ]
        var out: [String] = []
        func add(_ s: String?) { if let s, !s.isEmpty, !out.contains(s) { out.append(s) } }
        add(alt)
        add(digits[letter])
        // 1.0.1（交接说明 三 D）：26 键长按 x / X 加 𝕏（U+1D54F，数学双线体大写 X），iPhone、iPad 同一处。
        // build-58（用户 2026-11-22）：中文、英文都加，紧跟在大写 X 后面
        let dsX = letter.lowercased() == "x"
        if upper { add(letter.uppercased()); if dsX { add("\u{1D54F}") }; add(letter) }
        else { add(letter); add(letter.uppercased()); if dsX { add("\u{1D54F}") } }
        if let a = alt { extra[a]?.forEach { add($0) } }
        return out
    }

    private func returnLabel() -> String {
        if phraseEdit != nil && !engine.isComposing && pinyin == nil { return wordEditStep != nil ? "确定" : "保存" }
        if pinyin != nil { return "英文" }
        if !t9Digits.isEmpty { return (t9Py || Settings.shared.isOn(option("enterEnglish"))) ? "英文" : "清空" }
        if chinese && engine.isComposing { return Settings.shared.isOn(option("enterEnglish")) ? "英文" : "清空" }
        // build-14：出联想词时回车键不再变成「取消联想」，保持 发送 / 换行 等本来的样子，按下直接生效
        switch pxReturnKeyType() ?? .default {
        case .send: return "发送"
        case .search, .google, .yahoo: return "搜索"
        case .go: return "前往"
        case .done: return "完成"
        case .next: return "下一项"
        case .join: return "加入"
        case .route: return "路线"
        case .continue: return "继续"
        case .emergencyCall: return "紧急"
        default: return "换行"
        }
    }

    /// 2026-12-10 念青拼音：五笔专用的开关（编码提示、回车英文上屏、邻键矫正、猜词…）已从设置里删掉，问到时一律当“关”
    private func option(_ key: String) -> Settings.Option {
        Settings.shared.options.first { $0.key == key } ?? NqOption(key: key, title: "", detail: "", opt: -1, def: false)
    }

    private func updateReturnKey() {
        guard !uiReleased else { return }            // build-47
        let label = returnLabel()
        let accent: Bool = {
            if phraseEdit != nil || photoActive { return true }      // 2026-12-07 整图皮肤：回车键一直用图里取的强调色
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
            // 念青拼音：左上「，。」键打字时是「分词」（= 1 / '），右列切换键是「26键」（回到 26 键布局）
            t9View.configure(pinyin: t9Py, spaceLabel: sp, returnLabel: label, accentReturn: accent,
                             langLabel: "中", globe: pxNeedsGlobe(),
                             separator: t9Nq && !t9Digits.isEmpty, pinyinOnly: NqApp.pinyinOnly)
        }
    }

    private func updateShiftLook() {
        guard !uiReleased else { return }            // build-47
        // build-8：三种状态三个样子：关 = 空心 ⇧，单次大写 = 实心 ⇧，大写锁定 = ⇪（带底杠，键也高亮）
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

    /// 文字出去：正在编常用语时进编辑框，否则进程序
    /// build-50（用户 2026-11-08 20:51）：英文联想词上屏时自带一个空格；紧接着按标点（. , ? ! ; : 等，含全角）时
    /// 先吃掉这个空格，同系统键盘（docker␣ + . → docker.）。只认“上屏联想词后光标前文字没变过”这一种情况：
    /// 记下上屏后光标前的文字，下一次上屏时还相同、末尾是空格、要上屏的是标点才删；其它任何上屏 / 删字都把记录清掉。
    private var sugSpaceContext: String? = nil
    private static let spaceEatingPunct: Set<Character> = [".", ",", "?", "!", ";", ":", ")", "]", "}",            // 半角 ' " 可能是开引号，不吃
        "。", "，", "？", "！", "；", "：", "、", "）", "」", "』", "”", "’", "…"]
    private static let spaceAfterPunct: Set<Character> = [".", ",", "?", "!", ";", ":"]

    private func emit(_ text: String) {
        guard !text.isEmpty else { return }
        var s = text
        var swapped = false
        if let ctx = sugSpaceContext {
            sugSpaceContext = nil
            if phraseEdit == nil, let c = s.first, Self.spaceEatingPunct.contains(c),
               let cur = pxBefore(), cur == ctx, cur.hasSuffix(" ") {
                deleteBack()
                // 用户 20:53：半角 . , ? ! ; : 同系统键盘，空格挪到标点后面（docker␣ + ; → docker;␣），接着打单词不用再按空格
                // 2026-12-07（用户）：标点只吃掉前面的空格，后面不再补空格——之后连打，除非自己按空格（原 build-50 空格挪到标点后面）
            }
        }
        if var e = phraseEdit {
            e.text += s
            phraseEdit = e
            pendingCalc = Calc.endsWithEquals(s) ? Calc.result(before: e.text) : nil
        } else {
            if !chinese && !verbatimEmit { s = englishFix(s) }      // 2026-12-10 @键短语：原样上屏
            let preRead = pxBefore()
            let pre = preRead ?? ""
            let tailBefore = calcTail.text
            proxy.insertText(s)
            // 2026-12-10 候选栏计算器（用户：一键一键打「23*4=」不出结果）：任何上屏路径（键、长按、符号面板、标点、引擎上屏）
            // 只要上屏的文字以 = / ＝ 结尾都在这里算；结果先放 pendingCalc，等这一键的 afterCommit / clearAssoc 之后（insertPlain / refresh）再放进候选栏。
            // 有的宿主 insertText 后光标前文字还没更新、或读不到：用上屏前文字 + 这次上屏，再不行用键盘自己记的末尾（calcTail）
            if Calc.endsWithEquals(s) {
                pendingCalc = Calc.resultAfterCommit(cur: pxBefore(), pre: preRead, emitted: s, tail: tailBefore + s)
            } else { pendingCalc = nil }
            #if NQ_DIAG
            // build-45 诊断版：上屏流水——insertText 前 / 刚 insertText 后 / 下一轮主循环 的光标前文字（正式版没有这段）
            CommitDiag.add("上屏「\(s)」 键前码「\(CommitDiag.codeBeforeKey)」 现码「\(engine.isComposing ? engine.code : "")」 前「\(CommitDiag.tail(pre))」→后「\(CommitDiag.tail(pxBefore()))」")
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                CommitDiag.add("　+1轮 光标前「\(CommitDiag.tail(self.pxBefore()))」")
            }
            #endif
            noteOwnEdit(pre: pre) { $0 + s }
            // 挪过来的空格同样可被下一个标点吃掉（docker. + . → docker..␣）
            if swapped { sugSpaceContext = pxBefore() }
        }
        trackQuestion(s)
    }

    /// build-23：自己上屏 / 删字以后，记下“光标前文字现在应该是”的几种，textDidChange 时这些都不算“宿主改了文字”。
    /// 代理一般当场就更新上下文（cur != pre）：只收 cur。万一还没更新（cur == pre）：把之前收的每一种都按这次的改动
    /// 推一步，连同改动前后一起收（最多 8 种），等下一次 textDidChange 读到真实文字后再收成一种。
    /// 不在代理已更新时收“改动前”的文字——否则空输入框上屏一个字后按宿主的发送，发送后的空文字会被当成“改动前”，联想就留下了。
    private func noteOwnEdit(pre: String, apply: (String) -> String) {
        let cur = pxBefore() ?? ""
        // 2026-12-10：计算器兜底用的“自己上屏过的末尾”跟着改动走；代理当场更新了就照读到的重设
        if cur != pre && !cur.isEmpty { calcTail.set(cur) } else { calcTail.set(apply(calcTail.text)) }
        var l: [String]
        if cur != pre { l = [cur] }
        else { l = acceptedBefore + acceptedBefore.map(apply) + [pre, apply(pre)] }
        var seen = Set<String>(); l = l.filter { seen.insert($0).inserted }
        acceptedBefore = Array(l.suffix(8))
        if Self.lastField?.owner == ownerID { Self.lastField?.before = cur; Self.lastField?.at = Date() }
    }

    /// build-18（第 8 点）：上屏文字里出现“什么”（繁体 什麼 / 甚麼）→ 固定「？」；上屏了 ？（任何方式）→ 去掉。
    /// 只看中文状态；按顺序算：同一次上屏里“什么”在最后一个 ？ 后面才算。
    private func trackQuestion(_ s: String) {
        let text = lastEmitTail + s
        lastEmitTail = s.last.map { String($0) } ?? lastEmitTail
        func lastRange(_ k: String) -> String.Index? { text.range(of: k, options: .backwards)?.upperBound }
        let q = [lastRange("？"), lastRange("?")].compactMap { $0 }.max()
        let w = ["什么", "什麼", "甚麼", "甚么"].compactMap { lastRange($0) }.max()
        if let w, chinese, q == nil || w > q! { pinQuestion = true }
        else if q != nil { pinQuestion = false }
    }

    // MARK: 英文自动处理（用户 2026-11-17：参考系统英文键盘）
    /// 按输入框的 autocapitalizationType 决定下一个字母要不要大写：
    /// none 不大写；allCharacters 一直大写；words 词首；sentences（默认）段首、换行后、. ! ? 加空格之后。
    /// 密码框、设置里关掉「英文自动大写」时不处理。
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
            // 句末标点后面可以跟右引号 / 右括号（He said "Hi." She…）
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

    /// 英文字母键盘：自动开 / 关一次性 Shift。用户手动锁定（.lock）或手动按过 Shift 时不动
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

    /// 英文上屏前（用户 2026-11-17：参考系统键盘 / Word）：按空格或标点时
    /// ① 单独的 i 改成 I；② 缩写补撇号：dont → don’t、isnt → isn’t、……（只收不会和普通单词混淆的）。
    /// 输入框关了自动更正、密码 / 网址 / 邮箱 / 搜索框、或设置里关了「英文自动大写」时不改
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
        // 光标前的整个单词（前面是空白 / 标点 / 开头）
        var word = ""
        for ch in before.reversed() { if ch.isLetter && ch.isASCII { word.insert(ch, at: word.startIndex) } else { break } }
        guard !word.isEmpty else { return s }
        let prev = before.dropLast(word.count).last
        if let p = prev, p.isNumber || "_-/.@’'".contains(p) { return s }
        if let g = fixUndone, g == word { fixUndone = nil; return s }   // 刚按删除撤回过的词，不再改
        fixUndone = nil
        var fixed: String? = nil
        if word == "i" { if st.autoCap { fixed = "I" } }        // 按 ' 时也改：i'm → I'm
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

    /// 用户 2026-11-17：自动改完（im → I’m）紧接着按删除 = 撤回，恢复原词，同 Word / 系统键盘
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

    /// build-60（用户 2026-11-22）：候选栏最右 ✕：编码 / 拼音 / 九宫格 / 联想全清掉（不上屏），英文补全收起到下一次打字，
    /// 回到没打字的样子（常用字 + 常用语 / 简繁 / 收起键盘）
    private var enDismissedAt: String?
    private func closeToIdle() {
        if !enSugs.isEmpty { enDismissedAt = phraseEdit?.text ?? (pxBefore() ?? "") }
        resetComposition(closePanels: false)
        refresh()
    }

    /// build-60：英文补全被 ✕ 收起后，文字没动过就不再出（打了下一个字母 / 删了字才重新出）
    private func enDismissed(_ before: String) -> Bool {
        if let d = enDismissedAt, d == before { return true }
        enDismissedAt = nil
        return false
    }

    private func clearAssoc() {
        assocList = []; assocLearned = []; calcCand = false
        lastUnit = nil; recentText = ""
    }

    /// 上屏之后：学习（常用字、连打记录），然后出联想
    /// engineAssoc：五笔码表自己的联想词（引擎刚上屏时给的）
    private func afterCommit(_ s: String, engineAssoc: [Cand] = []) {
        assocList = []; assocLearned = []; calcCand = false
        guard Self.isHan(s), s.count <= 16 else { lastUnit = nil; recentText = ""; return }
        if s.count == 1 { learn.usedChar(s) }
        if let p = lastUnit { learn.usedPair(p, s) }
        lastUnit = s
        recentText = String((recentText + s).suffix(2))
        guard Settings.shared.isOn(option("assoc")), !engine.isRecording else { return }

        var seen = Set<String>()
        var list: [Cand] = []
        // build-34（= Windows r19 联想靠后词表，用户 2026-10-30）：表里的词（国葬 在劫难逃 ……）不管来自连打记录、
        // 拼音词库还是码表联想，都先放一边，最后接在列表末尾（顺序不变）。iOS 没有「联想按码表原顺序」设置，总是这样排。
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
        // build-15：句末语气词（吧 吗 呢 啊……，繁体 嗎 麼 等）后面先给 ？ ！
        // 中文状态的标点都是全角（iOS 版没有“中文用英文标点”的状态），所以给全角的 ？！
        if let last = s.last, Self.particles.contains(last) {
            add(Cand(word: "？")); add(Cand(word: "！"))
        }
        // build-54（用户 2026-11-13）：连打记录存简体，按当前简繁转换后再显示
        let ss = Learn.simplifiedText(s)
        for n in learn.next(after: s) { add(Cand(word: engine.toOutput(n), demote: Engine.isDemotedWord(ss + n)), learned: true) }
        for c in engineAssoc where c.user { add(c) }
        do {                                  // 词库（码表里的 2～4 字词，按常用程度排）是简体的；build-54：繁体状态按简体查、转繁显示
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
        for t in tail where list.count < 60 {     // build-34：联想靠后词表的词接在最后
            if t.learned { assocLearned.insert(list.count) }
            list.append(t.c)
        }
        assocList = list
    }

    /// build-15：句末语气词
    private static let particles: Set<Character> = ["吧", "吗", "嘛", "呢", "啊", "呀", "么", "哦", "啦", "哈", "呗", "咯", "喔", "噢",
                                                    "哇", "嘞", "呐", "咧", "嗎", "麼", "唄", "囉", "吶", "啰"]

    /// 引擎有结果就上屏，造词完成就加词，然后刷新候选栏
    private func flushOutput() {
        let s = engine.takeResult()
        var ea: [Cand] = []
        if engine.isAssoc {
            ea = (0..<engine.candCount).map { Cand(word: engine.word($0), user: engine.isUser($0), demote: engine.isDemoted($0)) }
            engine.escape()               // 联想交给键盘这一层（连续联想）
        }
        if !s.isEmpty {
            emit(s)
            afterCommit(s, engineAssoc: ea)
        }
        if let nw = engine.takeNewWord() {
            // 2026-12-10：无痕模式不造词
            if noTrace { Toast.show("无痕模式：不造词", in: view, theme: theme); refresh(); return }
            let r = engine.addUserWord(code: nw.codeUnits, word: nw.wordUnits)
            Toast.show(r == 1 ? "已造词：\(nw.word) = \(nw.code)" : (r == 0 ? "\(nw.word) 已经有了" : "造词失败"),
                       in: view, theme: theme)
        }
        refresh()
    }

    /// 现在该显示什么候选
    private func computeCands() {
        guessList = []; adjCount = 0; adjCodes = []; adjRed = nil; engMap = nil; engAdj = []
        if useT9 && !t9Digits.isEmpty {
            computeT9()
            return
        }
        if engine.isComposing && engine.isLocked {
            // build-15：空码猜词（四码空码才有）
            guessList = engine.guesses()
            // 1.0.1 邻键纠错 → 2026-12-06 邻键矫正：四码空码、26 键、内置 86 / 98 / 新世纪码表时，每次换一码：触点那一侧的邻键优先，
            // 再盲试其余位置左右邻键，最后上下相邻；换出来是码表真实词条的（不限个数）排在「猜」前面，带「邻」；
            // 和猜词重复的不列；编码栏把换掉的那一码标红。不自动上屏（空格 / 点选 / 标点同猜词）
            let adj = adjacentWords(excluding: Set(guessList))
            if !adj.isEmpty {
                let a = Set(adj.map { $0.word })
                guessList = adj.map { $0.word } + guessList.filter { !a.contains($0) }
                adjCount = adj.count
                adjCodes = adj.map { $0.code }
                adjRed = adj.first?.pos
            }
            // 2026-12-09（用户）：uuid 是空码，直出一个小写带 - 的 UUID 排第一（点选 / 空格 / 标点上屏，不记词频）
            if let u = uuidNow() {
                guessList = [u] + guessList
                adjCount = 0; adjCodes = []; adjRed = nil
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
            for c in pinyinList(py) where seen.insert(c.word).inserted { pyCands.append(c) }
            let hint = !NqApp.pinyinOnly && Settings.shared.isOn(option("codeHint"))   // 念青拼音：不做五笔反查
            cands = pyCands.map { Cand(word: engine.toOutput($0.word), hint: hint ? engine.wubiCode($0.word) : "") }
        } else if engine.isComposing || (engine.candCount > 0 && !engine.isAssoc) {
            source = .engine
            // build-18：重码补词 / 无重码猜词的猜词带“猜”。build-52（用户 2026-11-11，= Windows r21）：
            // 猜词紧接重码排，不再在第一个猜词前空一格（build-18～51 有 22pt / iPad 27pt 的空位）
            cands = (0..<engine.candCount).map { i in
                Cand(word: engine.word(i), hint: engine.hint(i), user: engine.isUser(i), guess: engine.isGuess(i))
            }
            insertEngineAdjacent()
        } else if !assocList.isEmpty {
            source = .assoc
            cands = assocList
        } else if !chinese {
            // build-13：英文状态：有半个词 / 网址 / @ / . 时出补全，否则空闲（右边出常用功能图标，不显示中文常用字）
            let before = phraseEdit?.text ?? (pxBefore() ?? "")
            enSugs = enDismissed(before) ? [] : EnglishSuggest.suggest(before: before) { [learn] p in learn.englishPicked(prefix: p) }
            // build-54（用户 2026-11-14）：联想词 + “.” 挪过来的空格还在、文字没动过时，出域名后缀
            if enSugs.isEmpty, enDismissedAt == nil, phraseEdit == nil, let ctx = sugSpaceContext, ctx == before {
                enSugs = EnglishSuggest.suffixAfterMovedSpace(before: before)
            }
            // 2026-12-07（用户）：没打字时出默认英文候选（句首 I The…，句中 the a and…）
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
            // build-15：中文状态（例如 123 数字页）打了 xxx@ 以后，也出常用邮箱域名
            let before = phraseEdit?.text ?? (pxBefore() ?? "")
            let mail = enDismissed(before) ? [] : EnglishSuggest.mailOnly(before: before)
            if !mail.isEmpty {
                enSugs = mail
                source = .english
                cands = mail.map { Cand(word: $0.show) }
                return
            }
            source = .freq
            // build-28：转成繁体后可能撞字（如 这/這 都在），按显示的字再去重一次
            var shown = Set<String>()
            let top = Learn.loaded ? learn.topChars() : Learn.seedTop()     // 2026-12-06：没读完不在主线程等
            cands = top.map { engine.toOutput($0) }.filter { shown.insert($0).inserted }.map { Cand(word: $0) }
        }
    }

    // MARK: 九宫格（build-15）
    private func t9Reset() {
        t9Digits = ""; t9Pinned = ""; t9Cands = []; t9Choices = []; t9Shown = ""; t9Swipe = [:]
    }

    /// build-18：交给 C 的“定好的字母”：先是左栏定好的前几位（小写），后面每一位是划动选的字母（大写）或 '?'（照常模糊）
    private func t9PinnedArg() -> String {
        var a = Array(t9Pinned)
        let n = min(t9Digits.count, max(a.count, (t9Swipe.keys.max() ?? -1) + 1))
        while a.count < n { a.append(t9Swipe[a.count].map { Character($0.uppercased()) } ?? "?") }
        return String(a)
    }

    /// 按现在的数字和定好的字母算候选和左栏
    private func computeT9() {
        source = .t9
        let hint = !NqApp.pinyinOnly && Settings.shared.isOn(option("codeHint"))
        if t9Nq {
            // 念青拼音：顺序、调频都在 Core/nqpy.c（整句在第一个）；左栏 = 还没定的数字开头能拼的音节；编码行 = 引擎的切分
            engine.applyScheme()                       // 模糊音同步（九宫格不跟双拼）
            let raw = engine.t9Pinyin(digits: t9Digits, pinned: t9PinnedArg())
            t9Cands = raw.map { (word: $0.word, used: $0.used) }
            cands = raw.map { Cand(word: engine.toOutput($0.word)) }
            var rest = Substring(t9Digits.dropFirst(t9Pinned.count))
            while rest.first == "'" { rest = rest.dropFirst() }
            t9Choices = engine.t9Syllables(String(rest))
            let pe = engine.pinyinPreedit()
            t9Shown = pe.isEmpty ? t9Digits : pe
        } else if t9Py {
            let raw = engine.t9Pinyin(digits: t9Digits, pinned: t9PinnedArg())
            let boosted = learn.boostPinyin(raw.map { (word: $0.word, used: $0.used, exact: $0.exact) })
            t9Cands = boosted
            cands = boosted.map { Cand(word: engine.toOutput($0.word), hint: hint ? engine.wubiCode($0.word) : "") }
            let rest = String(t9Digits.dropFirst(t9Pinned.count))
            t9Choices = engine.t9Syllables(rest)
            // 编码条：定好的字母 + 第一个候选的拼音（够长时），否则数字
            if let f = raw.first, f.py.count >= t9Digits.count, f.py.hasPrefix(t9Pinned) {
                t9Shown = String(f.py.prefix(t9Digits.count))
            } else {
                t9Shown = t9Pinned + rest
            }
        } else {
            let r = engine.t9Wubi(digits: t9Digits, pinned: t9PinnedArg())
            t9Cands = r.cands.map { (word: $0.word, used: t9Digits.count) }
            cands = r.cands.map { Cand(word: engine.toOutput($0.word), hint: hint ? $0.code : "", user: $0.user) }
            t9Choices = r.codes
            t9Shown = r.codes.first ?? t9Digits
        }
    }

    /// 九宫格：点了第 i 个候选
    /// 1.0.1 表情候选（设置「候选栏显示表情」，默认关；Keyboard/EmojiKeywords.swift）：五笔 / 拼音 / 九宫格的候选词
    /// 正好是表情关键词时，紧接着插表情（每词最多 2 个）。表情不参与自动上屏、空格上屏（第一个永远是原候选）、词频和编码提示
    private func insertEmojiCands() {
        emojiMap = nil
        extraEmoji = []
        guard chinese, source == .engine || source == .pinyin || source == .t9, !cands.isEmpty,
              Settings.shared.isOn(option("emojiCand")), phraseEdit == nil else { return }
        let trad = Settings.shared.trad
        let words: [(shown: String, simplified: String?)] = cands.indices.map { i in
            switch source {
            case .pinyin: return (cands[i].word, i < pyCands.count ? pyCands[i].word : nil)
            case .t9: return (cands[i].word, i < t9Cands.count ? t9Cands[i].word : nil)
            default: return (cands[i].word, nil)
            }
        }
        // 2026-12-06（用户：简繁用词都查简繁两份关键词，公交车 / 公交車 / 巴士 都出 🚌）：繁体输出时没给简体的候选按字转回简体补上；
        // 简体词另由 toTrad（Core s2t）补繁体形，两份关键词都查（EmojiKeywords.emojis）
        if EmojiKeywords.toTrad == nil { EmojiKeywords.toTrad = { Engine.toTrad($0) } }
        let withSimp: [(shown: String, simplified: String?)] = words.map { w in
            (shown: w.shown, simplified: w.simplified ?? (trad ? Learn.simplifiedText(w.shown) : nil))
        }
        let m = EmojiKeywords.arrange(words: withSimp, traditional: trad)
        // build-65（用户 2026-11-29）：表情不再插在候选里，改放编码行右边（barExtras），点了上屏
        var seen = Set<String>()
        extraEmoji = m.compactMap { $0.emoji }.filter { seen.insert($0).inserted }.prefix(6).map { $0 }
    }

    /// build-65：表情（insertEmojiCands 收集）
    private var extraEmoji: [String] = []
    /// build-65（用户 2026-11-29）：前几个候选里有 日期 / 时间（繁 時間）时，编码行右边显示当前日期 / 时间，点了上屏
    private func barExtras() -> [String] {
        guard chinese, composing, phraseEdit == nil else { return [] }
        let top = cands.prefix(5).map { $0.word }
        var out: [String] = []
        let now = Date()
        func f(_ fmt: String) -> String { let d = DateFormatter(); d.locale = Locale(identifier: "zh_CN"); d.dateFormat = fmt; return d.string(from: now) }
        if top.contains("日期") { out += [f("yyyy年M月d日"), f("yyyy-MM-dd")] }
        if top.contains("时间") || top.contains("時間") { out += [f("HH:mm"), f("yyyy-MM-dd HH:mm")] }
        // 2026-12-09（用户）：打 uuid 时编码行右边也出这个 UUID，点了上屏
        if let u = uuidNow(), !out.contains(u) { out.append(u) }
        return out + extraEmoji
    }

    /// 2026-12-09（用户）：五笔打 uuid（四码空码）→ 一个 UUID（小写、带 -，如 3f2b…-…）；同一次编码内不变，换编码再生成
    private var uuidCache: String?
    private func uuidNow() -> String? {
        guard chinese, pinyin == nil, !(useT9 && !t9Digits.isEmpty), engine.isComposing, engine.isLocked,
              engine.code.lowercased() == "uuid" else { uuidCache = nil; return nil }
        if uuidCache == nil { uuidCache = UUID().uuidString.lowercased() }
        return uuidCache
    }

    /// 点了表情候选：表情代替正在打的编码 / 拼音 / 九宫格数字上屏；不记词频、不进学习、不出联想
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
        if t9Py { learn.usedPinyin(c.word) }
        if t9Nq {
            // 同 26 键 commitPinyin：调频表（单个选择）；一串数字分几次选完时整串记成用户词（只存本机）
            let p = engine.lastPinyinPy[c.word] ?? ""
            engine.pickPinyin(c.word)
            if !p.isEmpty { pyParts.append((c.word, p)) } else { pyParts = [] }
        }
        let used = min(c.used, t9Digits.count)
        t9Digits = String(t9Digits.dropFirst(used))
        t9Swipe = Dictionary(uniqueKeysWithValues: t9Swipe.compactMap { e -> (Int, Character)? in
            e.key >= used ? (e.key - used, e.value) : nil
        })
        t9Pinned = used >= t9Pinned.count ? "" : String(t9Pinned.dropFirst(used))
        if t9Nq {
            while t9Digits.first == "'" {          // 剩下的开头是分隔符：一起去掉
                t9Digits.removeFirst()
                t9Swipe = Dictionary(uniqueKeysWithValues: t9Swipe.compactMap { e -> (Int, Character)? in e.key >= 1 ? (e.key - 1, e.value) : nil })
                if !t9Pinned.isEmpty { t9Pinned.removeFirst() }
            }
        }
        if t9Digits.isEmpty {
            t9Reset()
            if t9Nq {
                if pyParts.count >= 2 {
                    let w = pyParts.map { $0.0 }.joined(), p = pyParts.map { $0.1 }.joined(separator: " ")
                    if w.count <= 8 && p.split(separator: " ").count == w.count { engine.learnPinyin(w, py: p) }
                }
                pyParts = []
            }
        }
        afterCommit(out)
    }

    /// 九宫格：点了左栏第 i 项（没打字时是标点；五笔 = 定下整个编码；拼音 = 定下一个音节）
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
        if t9Nq {
            // 念青拼音：定下一个音节（或声母）。数字串里在它后面插一个分隔符，引擎按“整段一个音节”认
            var d = Array(t9Digits), pin = Array(t9Pinned)
            while pin.count < d.count, d[pin.count] == "'" { pin.append("'") }
            let at = pin.count
            guard at + c.count <= d.count, !d[at..<(at + c.count)].contains("'") else { refresh(); return }
            pin += Array(c)
            let end = at + c.count
            if end < d.count && d[end] != "'" {
                d.insert("'", at: end)
                t9Swipe = Dictionary(uniqueKeysWithValues: t9Swipe.map { e -> (Int, Character) in (e.key >= end ? e.key + 1 : e.key, e.value) })
            }
            if end < d.count { pin.append("'") }
            t9Digits = String(d); t9Pinned = String(pin)
        } else if t9Py {
            if t9Pinned.count + c.count <= t9Digits.count { t9Pinned += c }
        } else {
            t9Pinned = c
        }
        refresh()
    }

    /// 九宫格的数字键 2～9
    private func t9Digit(_ d: Int, letter: Character? = nil) {
        assocList = []; assocLearned = []; calcCand = false
        if t9Py {
            if t9Digits.isEmpty { pyParts = [] }
            if t9Digits.count < (t9Nq ? 40 : 24) {
                if let l = letter { t9Swipe[t9Digits.count] = l }
                t9Digits += String(d)
            }
        } else {
            // 2026-12-13 念青拼音一号 / 二号词库：上限按词库码长（1～8）；五笔固定 4
            if t9Digits.count >= SlotT9.maxDigits(pinyinOnly: NqApp.pinyinOnly, maxCodes: engine.maxCodes) {   // 满码后再按：先上屏第一个候选（和五笔第 5 码顶字一样）
                if !t9Cands.isEmpty { commitT9(0) } else { t9Reset() }
                t9Reset()
                assocList = []; assocLearned = []; calcCand = false
            }
            if let l = letter { t9Swipe[t9Digits.count] = l }   // build-18：划动选定的字母只管这一位
            t9Digits += String(d)
        }
        refresh()
    }

    /// build-60：英文正在打一个词（光标前是字母，没按空格 / 标点）
    private func enMidWord() -> Bool {
        let before = phraseEdit?.text ?? (pxBefore() ?? "")
        guard let c = before.last else { return false }
        return c.isASCII && c.isLetter
    }

    private func refresh() {
        // build-47：界面已释放（键盘不在屏幕上，例如宿主隐藏时改了文字）：不算候选、不碰视图，只按现在的编码更新存档；重建后 viewWillAppear 会 refresh
        guard !uiReleased else { saveCodeSnapshot(); return }
        let pendingApplied = applyPendingCalc()      // 2026-12-10：引擎上屏（flushOutput → afterCommit 清了联想）等路径的「=」结果
        updateLiveCalc(keep: pendingApplied)         // 2026-12-10（用户 21:31）：不打 = 也出结果
        if let p = symPanel { let f = symPanelFrame; if p.frame != f { p.frame = f } }
        computeCands()
        insertEmojiCands()
        var code = ""
        if let py = pinyin { code = NqApp.pinyinOnly ? engine.pinyinPreedit() : "拼 " + py }
        else if source == .t9 { code = (t9Py && !NqApp.pinyinOnly ? "拼 " : "") + t9Shown + (cands.isEmpty && !t9Nq ? "  空码" : "") }
        else if source == .engine || source == .guess { code = engine.isLocked ? engine.code + "  空码" : engine.code }
        if useT9 {
            if t9Digits.isEmpty { t9View.setChoices(Self.t9Puncts, punct: true) }
            else { t9View.setChoices(t9Choices, punct: false) }
        }
        if composing { qingHidden = true }              // build-18：一开始打字就藏「青」
        bar.codeRed = source == .guess ? adjRed : nil   // 2026-12-06 邻键矫正：编码栏标红换掉的那一码
        bar.show(cands: cands, code: code, highlightFirst: source == .engine || source == .pinyin || source == .t9 || source == .guess,   // build-52：空码猜词第一个 = 空格上屏的那个
                 idle: source == .freq, recording: engine.isRecording, toolsOpen: toolsOpen,
                 showQing: !qingHidden, pinQuestion: chinese && pinQuestion, english: !chinese,
                 atKey: page != 4 && symPanel == nil,   // build-29：标点页、符号面板本身有 @
                 enTyping: source == .english && enMidWord())   // build-60：只有英文连续打字母时最右才可能是 ⌄
        bar.setExtras(barExtras())
        // 2026-12-10（用户 21:33 / 21:34）：这一键的结果来自邻键矫正 / 猜词（第一个候选是「邻」或「猜」）时，这一键震两下（变成这种状态时一次）
        let first = cands.first
        let fuzzy = (source == .guess || source == .engine) && composing && (first?.guess == true || first?.adjacent == true)
        if fuzzy && !lastFuzzy { haptics.fuzzyResult() }
        lastFuzzy = fuzzy
        bar.setClipVisible(clipEnabled)          // build-71
        if let g = grid {
            if cands.count > 1 && source != .freq { g.reload(cands: cands, highlightFirst: source != .assoc && source != .english, theme: theme) }   // build-52：空码猜词也高亮第一个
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
            editStrip?.apply(theme: theme, text: e.text, prefix: atEdit != nil ? "@键短语：" : wordEditStep == .word ? "加词：" : (wordEditStep == .code ? "编码：" : "常用语："))
        } else if editStrip != nil {
            editStrip?.removeFromSuperview(); editStrip = nil
            updateHeight()
            view.setNeedsLayout()
        }
        updateReturnKey()
        updateAutoShift()
        saveCodeSnapshot()              // build-46：每次按键 / 上屏 / 清空后都会走到这里
    }

    // MARK: build-46 键盘进程被结束后恢复编码
    /// 存现在的编码（空、编常用语、九宫格、造词中 = 删掉存档）。只写键盘自己的 UserDefaults.standard 一个字典，不同步 App Group、不 synchronize。
    private func saveCodeSnapshot() {
        guard Self.codeRestoreChecked, !skipCodeSaveOnce else { return }
        guard engine.isComposing, phraseEdit == nil, pinyin == nil, !useT9, !engine.isRecording else { CodeKeeper.save(nil); return }
        let tails = acceptedBefore.isEmpty ? [pxBefore() ?? ""] : acceptedBefore
        CodeKeeper.save(CodeSnapshot(code: engine.code, at: Date(), tails: tails, table: engine.selected, chinese: chinese,
                                     pid: ProcessInfo.processInfo.processIdentifier))
    }

    /// 新进程第一次出现时调用（viewWillAppear，同步）：存的编码非空、距存时 ≤ 10 秒、码表与中英相同、光标前文字末尾一致 → 按原编码重打一遍；
    /// 不论恢复与否都删掉存档。重打后编码对不上（或冒出要上屏的字）就清掉、放弃。
    /// 将出现时宿主有时还没把光标前文字同步过来（读到空）：只差文字这一条时先记在 pendingRestore，到 viewDidAppear 再读一次文字定。
    private func restoreCodeIfFresh(before: String) {
        guard let snap = CodeKeeper.load() else { return }
        CodeKeeper.clear()
        tryRestore(snap, before: before, final: !before.isEmpty)
    }
    /// build-46：等 viewDidAppear 再定的存档（只在将出现时读到的光标前文字为空、其余条件都对时）
    private var pendingRestore: CodeSnapshot?
    /// 返回 true = 恢复了
    @discardableResult private func tryRestore(_ snap: CodeSnapshot, before: String, final: Bool) -> Bool {
        let busy = composing || phraseEdit != nil || !assocList.isEmpty
        let pid = ProcessInfo.processInfo.processIdentifier
        let v = CodeKeeper.decide(snap, table: engine.selected, chinese: chinese, t9: useT9, before: before, pid: pid, busy: busy, now: Date())
        if v != .restore && !final && CodeKeeper.decide(snap, table: engine.selected, chinese: chinese, t9: useT9, before: snap.tails.first ?? "",
                                                         pid: pid, busy: busy, now: Date()) == .restore {
            pendingRestore = snap         // 只差光标前文字（现在读到空）：出现后再看
            return false
        }
        #if NQ_DIAG
        let age = String(format: "%.1f", Date().timeIntervalSince(snap.at))
        let when = final && pendingRestoreWasUsed ? "（出现时再查）" : ""
        #endif
        guard v == .restore, engine.ready else {
            #if NQ_DIAG
            let why = engine.ready ? v.reason : "引擎没准备好"
            CommitDiag.add("放弃恢复编码「\(snap.code)」：\(why)（距存时 \(age) 秒）\(when)")
            PassiveDiag.note("放弃恢复编码「\(snap.code)」：\(why)\(when)")
            #endif
            return false
        }
        for ch in snap.code { _ = engine.char(ch, chinesePunct: true) }
        if engine.code != snap.code || engine.hasResult {
            _ = engine.takeResult()
            engine.escape()
            #if NQ_DIAG
            CommitDiag.add("放弃恢复编码「\(snap.code)」：重打后编码不一致（距存时 \(age) 秒）\(when)")
            PassiveDiag.note("放弃恢复编码「\(snap.code)」：重打后编码不一致")
            #endif
            return false
        }
        assocList = []; assocLearned = []; calcCand = false
        #if NQ_DIAG
        CommitDiag.add("恢复编码「\(snap.code)」（上一进程存的，距存时 \(age) 秒）\(when)")
        PassiveDiag.note("恢复编码「\(snap.code)」（距存时 \(age) 秒）\(when)")
        #endif
        return true
    }
    #if NQ_DIAG
    private var pendingRestoreWasUsed = false
    #endif

    /// 打着编码 / 拼音时去按别的键：先把第一个候选上屏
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
        if pinyin != nil {
            var guardN = 0
            while let py = pinyin, !py.isEmpty, guardN < 20 {
                guardN += 1
                let c = pinyinList(py)
                if let f = c.first { commitPinyin(f.word, used: f.used) }
                else { emit(py); pinyin = nil }
            }
            pinyin = nil
        }
        if engine.isComposing {
            if engine.candCount > 0 && !engine.isLocked { engine.select(0) }
            else if engine.isLocked && source == .guess && !guessList.isEmpty {
                // build-52b（用户 2026-11-11，= Windows r21b）：空码猜词时按标点等别的键，先上屏第一个猜词（和 selectCand 的 .guess 一样），
                // 不再清掉编码；没有猜词（纯空码）时照旧清掉
                let g = guessList[0]
                if let u = uuidCache, g == u {
                    engine.escape(); uuidCache = nil
                    emit(u)
                } else {
                    let w = engine.toOutput(g)
                    engine.escape()
                    emit(w)
                    engine.record(g)
                    afterCommit(w)
                }
            } else { engine.escape() }
            flushOutput()
        }
        engine.escape()
        assocList = []; assocLearned = []; calcCand = false
    }

    /// 1.0.1 邻键纠错（Keyboard/AdjacentKey.swift 的规则）：只 26 键、不在九宫格 / 拼音、码表是内置 86 / 98 / 新世纪
    private func adjacentWords(excluding: Set<String>) -> [(word: String, code: String, pos: Int)] {
        guard chinese, !useT9, pinyin == nil, page == 0, NqEdition.all.contains(engine.selected),
              Settings.shared.isOn(option("adjFix")),
              let code = engine.locked4() else { return [] }
        return AdjacentKey.pick(code: code, taps: adjTrail.taps, exclude: excluding) { [engine] c in engine.exactWords(c) }
    }

    /// 2026-12-07 邻键矫正扩到有重码的码（用户定）：三码、四码（二码不做），正确候选 + 猜词库补词（拼字不算）不超过 5 个时，
    /// 「邻」接在 正确候选 → 猜词库 之后、拼字之前，不挤掉正确候选。三码只试触点那一侧的邻键，四码全试。
    /// 唯一候选：四码唯一会自动上屏（无重码猜词关时）走不到这里；只有一个候选时要「无重码猜词」开着才出「邻」（关着 = 空格就上屏，照旧）。
    /// 空码（锁定）走上面 adjacentWords，不经这里；九宫格、拼音、一号 / 二号词库不做；「邻键矫正」开关关了不做。
    private func insertEngineAdjacent() {
        guard chinese, !useT9, pinyin == nil, page == 0, NqEdition.all.contains(engine.selected),
              Settings.shared.isOn(option("adjFix")), engine.isComposing, !engine.isAssoc else { return }
        let code = engine.code.lowercased()
        guard !(engine.isLocked && code.count >= 4) else { return }     // 四码空码归 adjacentWords（排在猜词前）；三码空码在这里
        guard code.count >= AdjacentKey.minLen, code.count <= 4, code.allSatisfy({ AdjacentKey.isLetter($0) }), !code.contains("z") else { return }
        let n = engine.candCount
        // 正确候选 + 猜词库补词的个数（拼字不算）；「邻」插在它们后面
        var at = n, exact = n
        let gap = engine.gapAt
        if gap > 0, gap < n, engine.isGuess(gap) { exact = gap; at = min(n, gap + engine.guessDictCount) }
        guard at <= 5 else { return }
        if exact == 1 && !Settings.shared.isOn(option("guessUniq")) { return }
        let have = Set((0..<n).map { engine.word($0) })
        // 2026-12-07（用户 hrf：候选只有逐键提示 目的地 hrfb、瞃 hrfh，没出「邻」）：三码本身没有字词、只有往下的提示时，
        // 等于三码空码，邻键全试（同四码空码）；三码有字词时才只试触点那一侧
        let sideOnly = code.count < 4 && !engine.exactWords(code).isEmpty
        let adj = AdjacentKey.pick(code: code, taps: adjTrail.taps, exclude: have, sideOnly: sideOnly) { [engine] c in engine.exactWords(c) }
        guard !adj.isEmpty else { return }
        // 一页 10 个：「邻」先占 正确候选 + 猜词库 后面的位置，拼字补到 10 个为止（多出的拼字不列）
        let use = Array(adj.prefix(max(1, 10 - at)))
        let tail = min(n - at, max(0, 10 - at - use.count))
        engAdj = use.map { ($0.word, $0.code) }
        var map = Array(0..<at)
        map += (0..<use.count).map { -1 - $0 }
        map += Array(at..<(at + tail))
        engMap = map
        let adjCands = use.map { Cand(word: engine.toOutput($0.word), guess: true, adjacent: true) }
        cands = Array(cands[0..<at]) + adjCands + Array(cands[at..<(at + tail)])
        adjCodes = use.map { $0.code }
        adjRed = use.first?.pos
    }

    private func commitPinyin(_ word: String, used: Int) {
        let out = engine.toOutput(word)
        emit(out)
        engine.record(word)
        learn.usedPinyin(word)
        if NqApp.pinyinOnly {
            // 念青拼音：调频表（单个选择，2026-12-10 规则）；一串拼音分几次选完（中国 + 人民）时，整串记成用户词（只存本机）
            let p = engine.lastPinyinPy[word] ?? ""
            engine.pickPinyin(word)
            if !p.isEmpty { pyParts.append((word, p)) } else { pyParts = [] }
        }
        if var py = pinyin {
            py.removeFirst(min(used, py.count))
            pinyin = py.isEmpty ? nil : py
        }
        if NqApp.pinyinOnly && pinyin == nil {
            if pyParts.count >= 2 {
                let w = pyParts.map { $0.0 }.joined(), p = pyParts.map { $0.1 }.joined(separator: " ")
                if w.count <= 8 && p.split(separator: " ").count == w.count { engine.learnPinyin(w, py: p) }
            }
            pyParts = []
        }
        afterCommit(out)
    }
    /// 念青拼音：这一串拼音里已经分段选了的（词, 音节）
    private var pyParts: [(String, String)] = []

    /// 拼音候选（词, 用掉的按键数）。念青拼音：顺序、调频都在 Core/nqpy.c 里（整句在第一个），不再按 Learn 挪；方案先同步
    private func pinyinList(_ py: String) -> [(word: String, used: Int)] {
        if NqApp.pinyinOnly {
            engine.applyScheme()
            return engine.pinyinCands(py).map { (word: $0.word, used: $0.used) }
        }
        return learn.boostPinyin(engine.pinyinCands(py))
    }

    private func insertPlain(_ s: String) {
        emit(s)
        if let c = s.first, s.count == 1 { engine.passed(c) }
        clearAssoc()
        // 2026-12-07 候选栏计算器：「23*4=」照常上屏，结果只作候选（点了补上 92）。2026-12-10 起在 emit 里算（所有上屏路径）
        _ = applyPendingCalc()
    }
    /// 2026-12-07：候选栏现在这个联想是计算结果（点了只上屏，不记常用、不接联想）
    private var calcCand = false {
        didSet {
            // 2026-12-10：数字页（候选栏让给按键）/ 符号面板（盖住候选栏）出结果时让出候选栏，结果没了再盖回去
            if calcCand && page == 3 { numBarSticky = true }
            if calcCand != oldValue && !uiReleased && isViewLoaded && (page == 3 || symPanel != nil) { view.setNeedsLayout() }
        }
    }
    /// 2026-12-10（用户 21:36）无痕模式：设置开着（NqPrefs.incognito，跨启动保留）时什么都不学。
    /// 念青拼音（用户 2026-12-11）：只有手动无痕——密码 / 验证码框不自动开（那里照旧不自动大写、不补撇号）
    private var incognitoSetting = false
    private var noTrace: Bool { incognitoSetting }
    /// 读设置并套用：Learn / 剪贴板 / 拼音引擎（调频表、用户词）暂停，空格键换字
    private func applyNoTrace(reloadSetting: Bool = false) {
        if reloadSetting { incognitoSetting = NqPrefs.incognito }
        let on = noTrace
        let changed = Learn.paused != on
        Learn.paused = on
        ClipStore.paused = on
        if changed { pyParts = [] }
        if changed && !uiReleased && isViewLoaded { rebuildKeys(); bar.setIncognito(on) }
    }
    /// 将出现：按设置重读（在 rebuildKeysIfNeeded 前调；空格键字样随 keysSignature 里的 noTrace 变）
    private func applyNoTraceOnAppear() {
        incognitoSetting = NqPrefs.incognito
        Learn.paused = noTrace
        ClipStore.paused = noTrace
        if !uiReleased && isViewLoaded { bar.setIncognito(noTrace) }
    }
    /// 2026-12-10：震动反馈
    private let haptics = KeyHaptics()
    private var lastFuzzy = false
    private func configureHaptics() { haptics.configure(level: Settings.shared.haptic, allowed: hasFullAccess) }
    /// 2026-12-10：emit 里算出的结果，等这一键清完联想后放进候选栏
    private var pendingCalc: String? = nil
    /// 2026-12-10：键盘自己上屏过的文字末尾（光标前文字读不到时给计算器兜底）
    private var calcTail = CalcTail()
    @discardableResult private func applyPendingCalc() -> Bool {
        guard let r = pendingCalc else { return false }
        pendingCalc = nil
        assocList = [Cand(word: r)]; assocLearned = []
        calcCand = true
        return true
    }
    /// 2026-12-10（用户 21:31）：没在打编码 / 拼音 / 九宫格时，光标前（键盘记的 calcTail，编常用语时是编辑框）末尾是算得出的
    /// 算式（有运算符）就出结果候选，每改一个数字 / 运算符跟着变，算不出就收掉。空格 / 回车照旧，不上屏结果。
    /// keep = 这一轮刚放进 = 的结果（emit 里用上屏前后文字算的），算式读不出也不收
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
    /// 2026-12-10：数字页出过结果候选后，到离开数字页为止都露着候选栏（不随算式算得出 / 算不出来回跳，免得按键位置一直变）
    private var numBarSticky = false

    // MARK: keys
    private func handle(_ k: Key) {
        pendingCalc = nil
        NqDiag.handled(k)
        PassiveDiag.keyPressed(composing: composing)
        #if NQ_DIAG
        CommitDiag.codeBeforeKey = engine.isComposing ? engine.code : ""     // build-45：上屏流水
        CommitDiag.add("键 \(NqDiag.key) 码「\(CommitDiag.codeBeforeKey)」")
        LaunchDiag.keyMemory()          // build-46：每键存当前内存 / 峰值 / 余量，进程被结束后新进程能看到
        #endif
        if toolsOpen { toolsOpen = false }
        if useT9 && !t9Digits.isEmpty {
            // 九宫格打着数字时：空格 / 退格 / 回车 / 重输 先归九宫格
            switch k.kind {
            case .space:
                if !t9Cands.isEmpty { commitT9(0) } else { t9Reset() }
                refresh(); return
            case .backspace:
                t9Digits.removeLast()
                t9Swipe[t9Digits.count] = nil
                if t9Pinned.count > t9Digits.count { t9Pinned = String(t9Pinned.prefix(t9Digits.count)) }
                if t9Digits.isEmpty { t9Reset() }
                refresh(); return
            case .punct(",") where t9Nq:
                // 念青拼音九宫格：打字时「，。」键 = 分词（1）；连按两次只记一个
                if t9Digits.last != "'" && t9Digits.count < 40 { t9Digits += "'" }
                refresh(); return
            case .ret:
                // 拼音 / “回车把编码字母上屏”开着：字母原样上屏；否则清空
                if t9Nq { emit(t9Shown.replacingOccurrences(of: "'", with: "")) }
                else if t9Py || Settings.shared.isOn(option("enterEnglish")) { emit(t9Shown) }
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
        case .t9mode:
            // 念青拼音：九宫格只有拼音（去掉了五笔 / 拼音切换），这个键回到 26 键（同设置里的「中文键盘布局」）
            t9Reset(); clearAssoc()
            Settings.shared.t9 = false
            // 回到 26 键：独立数字行（只在 26 键）开着的话键盘长高一行（先定高度再排键）
            let numRowChanged = syncNumberRow()
            if numRowChanged { updateHeight() }
            rebuildKeys()
            if numRowChanged { applyTheme(refreshing: false); view.setNeedsLayout() }
            refresh()
        case .char(let s) where k.numRow:
            // 2026-12-10 独立数字行：同数字页的数字——先上屏正在打的拼音（首选）/ 九宫格，再输入数字；不选候选、不进拼音
            finishComposition()
            insertPlain(s)
            refresh()
        case .char(let s) where wordEditStep == .code && s.count == 1 && (s.first?.isASCII ?? false) && (s.first?.isLetter ?? false):
            // 2026-12-11 加词：打自定编码时字母原样进编辑条（不进拼音），大写当小写
            finishComposition()
            emit(s.lowercased())
            refresh()
        case .char(let s):
            if page != 0 {
                finishComposition()
                insertPlain(s)
                refresh()
            } else if chinese && shift == .off, let c = s.first {
                if c == ";" && Engine.schemeUsesSemicolon, let py = pinyin {
                    // 分号键：双拼一个音节的第二键（x; = xing）才算拼音；在声母位置时先上屏再出标点
                    if !py.isEmpty && py.filter({ $0 != "'" }).count % 2 == 1 {
                        pinyin! += ";"; assocList = []
                        refresh()
                        return
                    }
                    finishComposition()
                    if engine.char(c, chinesePunct: true) { flushOutput() } else { insertPlain("；"); refresh() }
                    return
                }
                if pinyin != nil {
                    if c.isLetter && c.isASCII { pinyin! += s.lowercased(); assocList = [] }
                    refresh()
                    return
                }
                // build-49：码表选了临时拼音：没在打编码时按字母直接进拼音（不用 zz；z 也是普通拼音字母）
                if engine.pinyinTable && !engine.isComposing && c.isLetter && c.isASCII {
                    pinyin = s.lowercased()
                    pyParts = []
                    assocList = []; assocLearned = []; calcCand = false
                    refresh()
                    return
                }
                // 2026-12-10 念青拼音：去掉五笔的 zz 临时拼音入口（字母都在上面直接进拼音）
                assocList = []; assocLearned = []; calcCand = false
                let wasIdle = !engine.isComposing
                // 1.0.1 邻键纠错：记下这个字母按在键的哪一侧（不是这一下的触点 = 记成按在中间，四码对齐时自然不会换它）
                let lc: Character = s.lowercased().first ?? c
                let tap = pendingTap.flatMap { $0.letter == lc ? $0 : nil }
                    ?? AdjTap(letter: lc, left: nil, right: nil, side: 0, depth: 1)
                pendingTap = nil
                adjTrail.add(tap, newCode: wasIdle)
                if engine.char(c, chinesePunct: true) {
                    // build-16 保险：没在打编码时按第一个字母，引擎说吃掉了，却既没有编码也没有要上屏的字
                    // （不该发生；“取消空码锁定”只会在第二码以后清编码），就把字母原样打出去——26 键无论如何都要有反应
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
            // build-15：iPad 的「、」键等：先上屏正在打的，再输入这个标点
            // build-19：自定义快捷标点键位点按设成 ， 。 以外的标点也走这里（前缀 \u{1} = 原样输出，半角 , . 也不转全角）
            finishComposition()
            insertPlain(ascii.hasPrefix("\u{1}") ? String(ascii.dropFirst()) : ascii)
            refresh()
        case .punct(let ascii):
            // build-52b：空码猜词时「，。」键先上屏第一个猜词（finishComposition），再出标点（引擎此时没有编码，照常转成全角）
            if pinyin != nil || !t9Digits.isEmpty || (source == .guess && !guessList.isEmpty && engine.isLocked) { finishComposition() }
            assocList = []
            if let c = ascii.first, engine.char(c, chinesePunct: true) { flushOutput() }
            else { insertPlain(ascii == "," ? "，" : (ascii == "." ? "。" : k.label)); refresh() }   // build-14：「，。」键点一下只出 ，
        case .space:
            if let py = pinyin {
                if let f = pyCands.first { commitPinyin(f.word, used: f.used) }
                else { emit(py); pinyin = nil }
                refresh()
            } else if chinese && source == .assoc && !engine.isComposing && Settings.shared.spaceAssoc && !cands.isEmpty && !calcCand {   // 2026-12-10：计算结果不被空格上屏
                // build-19（第 5 条）：设置「空格键上屏联想词」打开时 = build-13 的行为：空格上屏第一个联想字词
                selectCand(0)
            } else if chinese && source == .guess && !guessList.isEmpty {
                // build-52（用户 2026-11-11，= Windows r21）：空码猜词时空格上屏第一个猜词（build-15～51 空格清掉编码）；
                // 只有一个猜词时也不自动上屏，等空格 / 点选。没有猜词时 source 不是 .guess，空格照旧清掉空码
                selectCand(0)
            } else if chinese && source == .assoc && !engine.isComposing {
                // build-14：出联想词时空格 = 普通空格（联想词只能点候选栏选）；打编码时空格上屏首选不变
                clearAssoc()
                insertPlain(" ")
                refresh()
            } else if chinese && engine.char(" ", chinesePunct: true) { flushOutput() }
            else { insertPlain(" "); refresh() }
        case .backspace:
            if var py = pinyin {
                if py.isEmpty { pinyin = nil } else { py.removeLast(); pinyin = py }
                // build-49：临时拼音码表里退格到空就退出拼音状态（仍在临时拼音码表，下一个字母再进）；zz 进的照旧要多按一次
                if engine.pinyinTable && pinyin == "" { pinyin = nil }
                refresh()
            } else if engine.isComposing {
                adjTrail.removeLast()                         // 1.0.1 邻键纠错：退一码，记录也退一个
                if engine.backspace() { flushOutput() } else { deleteBack(); refresh() }
            } else {
                clearAssoc()
                deleteBack()
                refresh()
            }
        case .ret:
            if let py = pinyin {
                emit(py)                                       // 回车：字母原样上屏
                pinyin = nil
                clearAssoc()
                refresh()
            } else if engine.isComposing {
                if engine.enter() { flushOutput() } else { insertPlain("\n"); refresh() }
            } else if source == .assoc && chinese {
                clearAssoc()                                   // build-14：联想栏直接关掉，回车照常发送 / 换行
                finishReturn()
            } else {
                finishReturn()
            }
        case .langSet(let zh):
            // build-29：123 页左下「中」「英」——回字母键盘，中英状态直接定成按的那个
            finishComposition()
            clearAssoc()
            chinese = zh
            Settings.shared.chinese = chinese
            page = 0; shift = .off
            rebuildKeys()
            refresh()
            view.setNeedsLayout()
        case .lang where page == 4:
            // build-29（用户 2026-10-24）：标点页的「中英」不切标点，直接回到中文字母键盘（原始状态）
            clearAssoc()
            if !chinese { chinese.toggle() }
            Settings.shared.chinese = chinese
            page = 0; shift = .off
            rebuildKeys()
            refresh()
        case .lang:
            if let py = pinyin { emit(py); pinyin = nil }
            if !t9Digits.isEmpty { if t9Py { emit(t9Shown) }; t9Reset() }
            if engine.isComposing { engine.commitRaw(); flushOutput() } else { engine.escape() }
            clearAssoc()
            chinese.toggle()
            Settings.shared.chinese = chinese
            shift = .off
            rebuildKeys()
            refresh()
            layoutNow()      // build-36：切中英后马上无动画排好，避免新键先在旧位置/零大小画一帧（偶尔“一跳”）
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
            outputPhrase(s)                  // 2026-12-10 @键短语：长按选出来的短语
        case .symbol(let s):
            // 拼音状态上滑数字：选第几个候选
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
            page = p == 1 ? 2 : p                // build-18：第 1 页已并入「#+=」页
            shift = .off
            rebuildKeys()
            refresh()                            // build-29：英文 @ 跟着页面显示 / 隐藏
            view.setNeedsLayout()                // build-29：123 页按键占上候选栏那一条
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

    /// 回车键的本来作用：编常用语时 = 保存，否则换行 / 发送
    private func finishReturn() {
        if phraseEdit != nil { savePhrase(); return }
        insertPlain("\n")
        // build-18：回车发送 / 换行完成：「青」回来；“什么”后面固定的「？」也去掉（消息已经发出去了）
        qingHidden = false
        pinQuestion = false
        lastEmitTail = ""
        refresh()
    }

    /// build-13：长按回车 / 发送键 = 只换行，不发送。
    /// 正在打编码 / 拼音时先把第一个候选上屏（和点别的键一样）。编常用语时换行进常用语正文。
    /// 回车键是“发送 / 搜索 / 完成”等时插入 \r：微信等程序靠“插入了 \n”来判断按了发送，\r 在文本框里同样显示为换行
    /// （搜狗等输入法的做法）；普通“换行”键插入 \n。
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

    /// 移动光标（正数往右），一次挪 n 个字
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
        acceptedBefore = []; calcTail.reset()       // build-23：自己挪了光标，下一次 textDidChange 读到的就是新位置，不算宿主改了文字
        refresh()
    }

    // MARK: candidates
    private func selectCand(_ shown: Int) {
        click()
        toolsOpen = false
        guard shown >= 0, shown < cands.count else { return }
        // 1.0.1 表情候选：显示下标 → 原候选下标；点的是表情就直接上屏表情
        var i = shown
        if let m = emojiMap, shown < m.count {
            if let e = m[shown].emoji { commitEmojiCand(e); return }
            i = m[shown].orig
        }
        switch source {
        case .engine:
            if let m = engMap, i < m.count {
                if m[i] < 0 {
                    // 2026-12-07 邻键矫正：点的是「邻」，同猜词直接上屏（不自动存成自造词）
                    let a = engAdj[-1 - m[i]]
                    let w = engine.toOutput(a.word)
                    engine.escape()
                    emit(w)
                    engine.record(a.word)
                    afterCommit(w)
                    break
                }
                i = m[i]
            }
            engine.select(i)
            closeGrid()
            flushOutput()
            return
        case .pinyin:
            commitPinyin(pyCands[i].word, used: pyCands[i].used)
        case .guess:
            // build-15：猜的词直接上屏（和拼音、联想上屏一样，不自动存成自造词）
            guard i < guessList.count else { return }
            if let u = uuidCache, guessList[i] == u {
                engine.escape(); uuidCache = nil
                emit(u)
                break
            }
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
            // build-50：自带空格的联想词上屏后，记下光标前文字；紧接着按标点时吃掉这个空格（见 emit）
            if phraseEdit == nil, sug.insert.hasSuffix(" ") { sugSpaceContext = pxBefore() }
            if let w = sug.learnWord { learn.usedEnglish(w) }
        case .assoc where calcCand:
            // 2026-12-10（用户 21:31）：光标前已经是 = / ＝ 就只补结果，否则补「=结果」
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
        // 1.0.1 表情候选：长按表情不出菜单；其余换回原候选下标（引擎 / 拼音 / 九宫格按原下标）
        var i = shown
        if let m = emojiMap, shown < m.count {
            if m[shown].emoji != nil { return }
            i = m[shown].orig
        }
        var acts: [(String, () -> Void)] = []
        switch source {
        case .engine:
            if let m = engMap, i < m.count {
                if m[i] < 0 {
                    Toast.show("这是邻键矫正的词（按到了旁边的键？编码 \(engAdj[-1 - m[i]].code)）", in: root, theme: theme)
                    return
                }
                i = m[i]
            }
            if engine.isGuess(i) {
                Toast.show("这是猜的词（词库词或拼字），觉得常用可以用“造词”加进自造词", in: root, theme: theme)
                return
            }
            if engine.canMove(i) {
                acts.append(("往前挪一位", { [weak self] in
                    guard let self else { return }
                    self.engine.moveUp(i); self.refresh()
                }))
            }
            if engine.isUser(i) {
                acts.append(("删除这个自造词", { [weak self] in
                    guard let self else { return }
                    self.engine.deleteUserCand(i); self.refresh()
                    Toast.show("已删除：\(word)", in: self.view, theme: self.theme)
                }))
            }
            if acts.isEmpty {
                Toast.show("只有同码的重码字词能往前挪，自造词能删除", in: root, theme: theme)
                return
            }
        case .assoc:
            guard assocLearned.contains(i), let prev = lastUnit else {
                Toast.show("这个联想词来自词库，不能调整", in: root, theme: theme); return
            }
            acts.append(("删除这条联想记录", { [weak self] in
                guard let self else { return }
                self.learn.forgetPair(prev, word)
                self.afterCommitRefreshAssoc()
            }))
        case .freq:
            acts.append(("从常用字里去掉", { [weak self] in
                self?.learn.forgetChar(word); self?.refresh()
            }))
        case .pinyin, .t9:
            Toast.show((source == .t9 ? t9Nq : NqApp.pinyinOnly) ? "拼音候选的顺序会按你的选择自动调整" : (source == .t9 ? "九宫格候选不能调整，要调重码顺序请用 26 键" : "拼音候选不能调整"), in: root, theme: theme)
            return
        case .guess:
            if i < adjCount, i < adjCodes.count {
                Toast.show("这是邻键矫正的词（按到了旁边的键？编码 \(adjCodes[i])）", in: root, theme: theme)
                return
            }
            Toast.show("这是按前两码、后两码猜的词，觉得常用可以用“造词”加进自造词", in: root, theme: theme)
            return
        case .english:
            return
        }
        let m = ActionMenu(title: word, actions: acts, theme: theme)
        m.frame = root.bounds
        m.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        root.addSubview(m)
    }

    /// 删掉一条连打记录后重新算联想（不再记一次学习）
    private func afterCommitRefreshAssoc() {
        rebuildAssocOnly()
        refresh()
    }

    private func rebuildAssocOnly() {
        guard let s = lastUnit, Settings.shared.isOn(option("assoc")) else { return }
        var seen = Set<String>(); var list: [Cand] = []; assocLearned = []
        var tail: [(c: Cand, learned: Bool)] = []          // build-34：联想靠后词表的词最后接上（同 afterCommit）
        let ss = Learn.simplifiedText(s)      // build-54：连打记录存简体，按当前简繁显示
        for n0 in learn.next(after: s) {
            let n = engine.toOutput(n0)
            guard seen.insert(n).inserted else { continue }
            if Engine.isDemotedWord(ss + n0) { tail.append((Cand(word: n, demote: true), true)); continue }
            assocLearned.insert(list.count); list.append(Cand(word: n))
        }
        do {                                  // build-54：繁体状态也给词库联想（按简体查、转繁显示）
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
        if t == "cursorEnd" { refresh(); return }    // build-42：松开 ◀ / ▶，上面一行按当前状态重排（不响按键声）
        click()
        if t.hasPrefix("band"), let i = Int(t.dropFirst(4)) { bandShortcut(i); return }   // build-44：iPad 上排快捷键
        switch t {
        case "qmark", "excl", "colon":
            // build-43（iPad 上面一行）：？！： 和打标点键一样——打着编码先上屏（有候选上第一个，空码清掉），再输入全角标点
            toolsOpen = false
            finishComposition()
            insertPlain(t == "qmark" ? "？" : (t == "excl" ? "！" : "："))
            refresh()
        case "quotes":
            // build-43：“” 一对，光标放在两个引号中间（编辑常用语时只追加，不挪光标）
            toolsOpen = false
            finishComposition()
            insertPlain("“”")
            if phraseEdit == nil {
                proxy.adjustTextPosition(byCharacterOffset: -1)
                acceptedBefore = []; calcTail.reset()       // 同 moveCursor：自己挪了光标，下一次 textDidChange 不算宿主改了文字
            }
            refresh()
        case "tools":
            toolsOpen = true
            refresh()
        case "back":
            toolsOpen = false
            refresh()
        case "addword":
            // 2026-12-11（用户定）：键盘里手动加词（念青拼音的工具栏「加词」，原五笔「造词」的位置）
            guard NqApp.pinyinOnly else { break }
            toolsOpen = false
            if wordDraft.word.isEmpty { beginWordEdit() } else { showAddWord() }
        case "record":
            guard !NqApp.pinyinOnly else { break }       // 念青拼音：没有五笔造词（工具栏也不放这个按钮）
            finishComposition()
            engine.toggleRecord()
            flushOutput()
            if engine.isRecording { Toast.show("开始造词：接着打字，打完点左上角“结束造词”", in: view, theme: theme) }
        case "trad":
            Settings.shared.trad.toggle()
            // build-54（用户 2026-11-13）：正显示着的联想词跟着换简繁（先回简体，再按新状态转）
            if !assocList.isEmpty {
                assocList = assocList.map { var c = $0; c.word = engine.toOutput(Learn.simplifiedText(c.word)); return c }
            }
            refresh()
            Toast.show(Settings.shared.trad ? "繁体输出" : "简体输出", in: view, theme: theme)
        case "phrases":
            showPhrases()
        case "incognito":
            // 2026-12-10：工具栏「无痕」开关（存设置，跨启动保留）
            NqPrefs.incognito.toggle()
            applyNoTrace(reloadSetting: true)
            refresh()
            Toast.show(NqPrefs.incognito ? "无痕模式：打字不留痕迹" : "已关无痕模式", in: view, theme: theme)
        case "clip":
            showPhrases(tab: 1)
        case "emoji":
            showEmoji()
        case "settings":
            showSettings()
        case "hide":
            dismissKeyboard()
        case "at":
            // build-28：英文状态候选栏右上角的 @（同按键盘上的 @ 键：邮箱域名补全照常出）
            handle(Key(kind: .char("@"), label: "@"))
        case "zhat":
            // 2026-12-13（用户）：中文候选栏的 @——单点输入半角 @，原样上屏、不记录
            outputRaw("@")
        case "pinq":
            // build-18：固定的「？」：和打 ？ 一样——打着编码时先上屏第一个候选，再输入全角 ？（随后「？」消失）
            finishComposition()
            insertPlain("？")
            refresh()
        default: break
        }
    }

    /// build-44（用户 2026-11-01）：iPad 上排快捷键第 i 格（PadBandStore）。功能键：表情 = 内置表情面板、Tab = 输入制表符；
    /// 文字：和 build-43 的 ？！：“” 一样——打着编码先上屏（有候选上第一个，空码清掉），再原样输入；英文状态标点换半角
    /// （PadBand.text），、 在英文状态不显示也不响应；成对的（“” "" （） 《》 ‘’）插一对、光标放中间（编辑常用语时只追加）。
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
            acceptedBefore = []; calcTail.reset()       // 同 moveCursor：自己挪了光标，下一次 textDidChange 不算宿主改了文字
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
        p.onSkinPack = { [weak self] in          // 1.0.1 皮肤
            guard let self else { return }
            self.applyTheme()
            self.settingsPanel?.build(theme: self.theme)
        }
        p.onCustomColor = { [weak self] in self?.showColorPanel() }
        // build-35：设置里换了码表 86 / 98 → 先结束正在打的编码，再换码表，重排按键（空格上的名字）、刷新候选栏
        p.onEdition = { [weak self] in
            guard let self else { return }
            self.resetComposition(closePanels: false)
            if self.engine.switchEditionIfNeeded() {     // 念青拼音 2026-12-13：拼音 ↔ 一号 / 二号词库
                self.syncPinyinTable()       // build-49
                self.t9Reset()
                if Settings.shared.t9 { self.engine.t9Prepare() }
                self.rebuildKeys()
                self.refresh()
            }
            if NqApp.pinyinOnly {
                // 2026-12-13 念青拼音：键盘设置里点了拼音方案 → 立即交给引擎，重排按键（微软 / 搜狗 / 紫光的分号键即时出现 / 消失）
                self.engine.applyScheme()
                self.rebuildKeys()
                self.refresh()
            }
            self.settingsPanel?.build(theme: self.theme)
        }
        p.onEditAt = { [weak self] i in self?.beginAtEdit(i) }      // 2026-12-13 @键短语：键盘里新增 / 修改
        p.onFuzzy = { [weak self] in
            // 2026-12-13：键盘设置里改了模糊音 → 立即交给引擎（全拼、双拼、简拼、九宫格都按新的查）
            guard let self else { return }
            self.resetComposition(closePanels: false)
            self.engine.applyScheme()
            self.refresh()
        }
        p.onHaptic = { [weak self] in self?.configureHaptics() }
        p.onIncognito = { [weak self] in self?.applyNoTrace(reloadSetting: true) }
        p.onLayout = { [weak self] in
            guard let self else { return }
            self.t9Reset()
            if Settings.shared.t9 { self.engine.t9Prepare() }
            self.rebuildKeys()
            self.refresh()
        }
        // build-19：快捷标点键位改了 → 重排键（「，。」键的点按 / 上划 / 长按一排马上生效）
        p.onPunctKey = { [weak self] in self?.rebuildKeys() }
        // build-26：默认候选字改了 → 空闲候选栏马上换（设置关上后看得到）
        p.onIdleChars = { [weak self] in self?.refresh() }
        p.onPadBand = { [weak self] in self?.refresh() }      // build-44：上排快捷键改了，候选栏重建那一组
        // 2026-12-06（用户 20:11：点设置后键盘顶部直接一次拉到当前设定的最高值，稳定显示）：
        // 不再跟手长高（build-19 的 onGrow）。原因：列表的 scrollViewDidScroll 把“内容偏移”当成手指拉动交给 growSettings，
        // 长高后表格变高、表头重新量、自动行高 / 安全区让 contentOffset 又变，再触发一次长高——
        // 不碰屏幕也会每 1/30 秒长一点（系统给的高度还晚一步，中间夹着校正），一直长到上限才停 = 用户看到的“慢慢闪着往上长”。
        // 现在 onGrow 不接（列表只在面板里正常滚动），打开时一次定到上限。
        p.onGrow = nil
        p.frame = root.bounds
        root.addSubview(p)
        settingsPanel = p
        setSettingsHeightOnce(settingsMaxExtra())
        p.frame = CGRect(x: 0, y: 0, width: content.bounds.width, height: layoutMetrics().total)
    }

    /// build-28：左下「符」→ 标点页（第 4 页）。中英文标点跟着现在的中英状态
    private func showPunctPage() {
        if !t9Digits.isEmpty { finishComposition() }
        symChinese = chinese
        click()
        closePanels()
        page = 4; shift = .off
        rebuildKeys()
        refresh()                         // build-29：标点页右上角不放 @
    }

    /// 完整符号面板（build-28 起从标点页的「更多」进，分类竖排在左边；默认分类 = 标点页现在的中 / 英文）
    private func showSymbols() {
        let root = content
        closePanels()
        let p = GridPanel.symbols()
        // 2026-12-07 改版：顶上一排最近用过；成对括号点 = 一对、光标放中间，长按 = 左半边
        p.recentFor = { [weak self] in self?.learn.recentSymbols ?? [] }
        let pick: (String, Bool) -> Void = { [weak self] s, pair in
            guard let self else { return }
            self.click()
            self.finishComposition()
            self.insertPlain(s)
            if pair && self.phraseEdit == nil {
                self.proxy.adjustTextPosition(byCharacterOffset: -1)
                self.acceptedBefore = []; self.calcTail.reset()       // 同 moveCursor：自己挪了光标，下一次 textDidChange 不算宿主改了文字
            }
            self.learn.usedSymbol(s)
            self.refresh()
        }
        p.onPick = { s in pick(s, GridPanel.isPair(s)) }
        p.onPickSingle = { s in pick(s, false) }
        p.atChoices = { AtPhrase.barChoices(NqPrefs.atEmails) }           // 2026-12-13（用户 12:23）：符号面板 @ / ＠ 长按 = 同候选栏 @
        p.onPickText = { [weak self] s in self?.click(); self?.outputRaw(s) }      // 原样上屏、不记录
        p.onBack = { [weak self] in self?.gotoPage(4) }                      // build-28：返回标点页
        p.onNumbers = { [weak self] in self?.gotoPage(3) }
        p.onSwitch = { [weak self] in self?.click(); self?.showEmoji() }      // build-13：符号 → 表情
        p.onDelete = { [weak self] in self?.click(); self?.handle(Key(kind: .backspace, label: "")) }
        p.apply(theme: symTheme)
        p.select(tab: page == 4 && !symChinese ? 1 : 0)
        p.frame = symPanelFrame
        p.clipsToBounds = true
        root.addSubview(p)
        symPanel = p
        refresh()
    }

    /// build-29（用户 2026-10-24）：「更多」符号面板不留候选栏：从候选栏顶到按键区底，盖在两者上面。
    /// 只用已经排好的 bar / keys 的 frame（常数算出来的），不改容器高度，键盘总高不变。
    private var symPanelFrame: CGRect {
        // build-42：候选栏顶上空的那段（iPad 35）不盖，从候选内容区顶开始
        // 2026-12-10：有计算结果候选（刚在面板里点了 ＝）时露出候选栏，面板只盖按键区
        let top = bar.isHidden || calcCand ? keys.frame.minY : min(bar.frame.minY + bar.topInset, keys.frame.minY)
        return CGRect(x: keys.frame.minX, y: top, width: keys.frame.width, height: keys.frame.maxY - top)
    }

    /// build-8：各个副布局之间直接互跳
    private func gotoPage(_ p: Int) {
        click()
        closePanels()
        if page != p { page = p; shift = .off; rebuildKeys() }
        refresh()                         // build-29：离开标点页 / 符号面板，英文 @ 回到右上角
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
        p.onSwitch = { [weak self] in self?.showPunctPage() }                // build-28：表情 → 标点页
        p.onDelete = { [weak self] in self?.click(); self?.handle(Key(kind: .backspace, label: "")) }
        p.apply(theme: theme)
        p.select(tab: learn.recentEmoji.isEmpty ? 1 : 0)
        p.frame = keys.frame
        root.addSubview(p)
        emojiPanel = p
        refresh()                            // build-29：从符号面板过来时恢复候选栏右上角
    }

    /// build-71：剪贴板记录开关（设置）；clipEnabled = 开关开着且有完全访问（没开完全访问时入口都藏起来）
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
            // 2026-12-10：点剪贴板记录上屏时去掉网址追踪参数（常用语是自己写的，不动）
            self.emit(self.phrasePanel?.tab == 1 ? ClipStore.cleanIfOn(s) : s)
            self.clearAssoc()
            self.closePanels()
        }
        p.onBack = { [weak self] in self?.closePanels() }
        p.onEdit = { [weak self] i in self?.beginPhraseEdit(i) }
        p.onSaveBefore = { [weak self] in
            guard let self else { return }
            let before = self.pxBefore() ?? ""
            let line = before.split(separator: "\n", omittingEmptySubsequences: false).last.map(String.init) ?? ""
            let t = String(line.trimmingCharacters(in: .whitespaces).suffix(100))
            if t.isEmpty { Toast.show("光标前面没有文字", in: self.view, theme: self.theme); return }
            var l = self.learn.phrases
            l.removeAll { $0 == t }
            l.insert(t, at: 0)
            self.learn.phrases = l
            self.phrasePanel?.reload(theme: self.theme)
            Toast.show("已加入常用语", in: self.view, theme: self.theme)
        }
        p.onLong = { [weak self] i in self?.phraseMenu(i) }
        p.reload(theme: theme)
        p.frame = keys.frame
        root.addSubview(p)
        phrasePanel = p
    }

    /// build-71：剪贴板页长按：置顶 / 取消置顶、存为常用语、删除
    private func clipMenu(_ i: Int) {
        let root = content
        let l = ClipStore.items
        guard i < l.count else { return }
        let it = l[i]
        let m = ActionMenu(title: String(it.text.prefix(12)), actions: [
            (it.pinned ? "取消置顶" : "置顶", { [weak self] in
                guard let self else { return }
                ClipStore.togglePin(i)
                self.phrasePanel?.reload(theme: self.theme)
            }),
            ("存为常用语", { [weak self] in
                guard let self else { return }
                let t = it.text.trimmingCharacters(in: .whitespacesAndNewlines)
                var p = self.learn.phrases
                p.removeAll { $0 == t }
                p.insert(t, at: 0)
                self.learn.phrases = p
                Toast.show("已加入常用语", in: self.view, theme: self.theme)
            }),
            ("删除", { [weak self] in
                guard let self else { return }
                ClipStore.remove(i)
                self.phrasePanel?.reload(theme: self.theme)
            }),
        ], theme: theme)
        m.frame = root.bounds
        m.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        root.addSubview(m)
    }

    /// build-71（用户 2026-11-30）：编常用语时「粘贴」——把系统剪贴板的文字接到正在编的文字后面（要完全访问）
    private func pasteIntoPhrase() {
        guard var e = phraseEdit else { return }
        guard hasFullAccess else {
            Toast.show("粘贴要在系统设置里打开“允许完全访问”", in: view, theme: theme); return
        }
        guard let s = UIPasteboard.general.string, !s.isEmpty else {
            Toast.show("剪贴板里没有文字", in: view, theme: theme); return
        }
        click()
        finishComposition()
        e = phraseEdit ?? e
        e.text = String((e.text + ClipStore.cleanIfOn(s)).prefix(1000))     // 2026-12-10：去网址追踪参数
        phraseEdit = e
        refresh()
    }

    private func phraseMenu(_ i: Int) {
        let root = content
        guard i < learn.phrases.count else { return }
        let text = learn.phrases[i]
        let m = ActionMenu(title: String(text.prefix(12)), actions: [
            ("编辑", { [weak self] in self?.beginPhraseEdit(i) }),
            ("移到最前", { [weak self] in
                guard let self else { return }
                var l = self.learn.phrases
                guard i < l.count else { return }
                let s = l.remove(at: i); l.insert(s, at: 0)
                self.learn.phrases = l
                self.phrasePanel?.reload(theme: self.theme)
            }),
            ("删除", { [weak self] in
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
        finishComposition()
        let l = learn.phrases
        phraseEdit = (index: i, text: (i != nil && i! < l.count) ? l[i!] : "")
        closePanels()
        Toast.show(hasFullAccess ? "用键盘打字或点“粘贴”，打好点“保存”" : "用键盘打字，打好点“保存”", in: view, theme: theme)
    }

    private func savePhrase() {
        guard let e = phraseEdit else { return }
        finishComposition()
        if atEdit != nil { finishAtEdit(save: true); return }          // 2026-12-13 @键短语
        if let step = wordEditStep { finishWordEdit(step, text: phraseEdit?.text ?? e.text); return }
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
        let wasWord = wordEditStep != nil
        phraseEdit = nil
        clearAssoc()
        refresh()
        if reopen {
            if wasWord { if !wordDraft.word.isEmpty { showAddWord() } }      // 加词时取消：回到加词面板（还没打词就直接关）
            else { showPhrases() }
        }
    }

    #if DEBUG && targetEnvironment(simulator)
    // MARK: 2026-12-11 商店截图演示（只在模拟器 Debug 版；正式包不含）。
    // tools/shots/shot_store.py 在宿主机写 /tmp/nqshot_scene.txt（第一行场景名，其余行参数），键盘出现 1.5 秒后读到就照着点（同用户点键），
    // 读完改名成 .done，键盘再出现不重放。
    private func scheduleShotScene() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.runShotScene() }
    }
    private func runShotScene() {
        let path = "/tmp/nqshot_scene.txt"
        guard let raw = try? String(contentsOfFile: path, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(atPath: path + ".done")
        try? FileManager.default.moveItem(atPath: path, toPath: path + ".done")
        let lines = raw.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let arg = lines.count > 1 ? lines[1] : ""
        func typeKeys(_ s: String) { for c in s { handle(Key(kind: .char(String(c)), label: String(c))) } }
        func relayout() {
            let ch = syncNumberRow()
            if ch { updateHeight() }
            rebuildKeys()
            applyTheme(refreshing: false); view.setNeedsLayout()
            refresh()
        }
        let scene = lines.first ?? ""
        // 每个场景先回到基准（上一个场景开的九宫格 / 无痕 / 数字行会留在设置里）
        var changed = false
        if scene != "t9" && Settings.shared.t9 { Settings.shared.t9 = false; changed = true }
        if scene != "numrow" && NqPrefs.numRow { SharedPrefs.shared.set(false, forKey: "numRow"); changed = true }
        if scene != "incognito" && NqPrefs.incognito { NqPrefs.incognito = false; applyNoTrace(reloadSetting: true); changed = true }
        if scene != "shuangpin" && NqPrefs.shuangpin != 0 { NqPrefs.shuangpin = 0; engine.applyScheme(); changed = true }
        if scene != "fuzzy" && NqPrefs.fuzzy != 0 { NqPrefs.fuzzy = 0; engine.applyScheme() }
        if scene != "trad" && Settings.shared.trad { Settings.shared.trad = false }
        if scene != "numrow" && KeyboardGeometry.numberRow && !NqPrefs.numRowActive { changed = true }
        if changed { relayout() }
        if !chinese { handle(Key(kind: .lang, label: "")) }      // 上一个场景可能停在英文
        switch scene {
        case "shuangpin":                        // 双拼（小鹤）打一句
            NqPrefs.shuangpin = 1; engine.applyScheme(); relayout()
            typeKeys(arg.isEmpty ? "womfyiqiqukjdmykba" : arg)
        case "manualuse":                        // 手动加的词：打编码排第一（第 3 行起：词|编码|读音，可多行）
            for l in lines.dropFirst(2) where !l.isEmpty {
                let f = l.components(separatedBy: "|")
                if f.count >= 2 { _ = engine.manualAdd(word: f[0], syl: f.count > 2 ? ManualWord.syllables(f[2]) : [], code: f[1]) }
            }
            typeKeys(arg.isEmpty ? "gs" : arg)
        case "fuzzy":                            // 模糊音：z=zh c=ch s=sh n=l 时 zongguoren 也出 中国人
            NqPrefs.fuzzy = 15; engine.applyScheme()
            typeKeys(arg.isEmpty ? "zongguoren" : arg)
        case "trad":                             // 繁体输出
            Settings.shared.trad = true; refresh()
            typeKeys(arg.isEmpty ? "woaizhongguo" : arg)
        case "english":                          // 2026-12-13 英文 26 键（看右下「? , .」键）
            if chinese { handle(Key(kind: .lang, label: "")) }
        case "chinese":                          // 2026-12-13 中文 26 键、不打字（看右下「？ ，。」键）
            break
        case "sentence":                         // 1 整句
            typeKeys(arg.isEmpty ? "nihaowomenyiqichifanba" : arg)
        case "t9":                               // 3 九宫格（左栏拼音选择）
            if !Settings.shared.t9 { Settings.shared.t9 = true; relayout() }
            for c in (arg.isEmpty ? "64426" : arg) { if let d = c.wholeNumberValue { t9Digit(d) } }
            refresh()
        case "addword":                          // 4 键盘内手动加词：单 → shan，编码 zs
            setDraftWord(arg.isEmpty ? "单小明" : arg)
            if !wordDraft.syl.isEmpty { wordDraft.syl[0] = "shan" }
            wordDraft.custom = lines.count > 2 && !lines[2].isEmpty ? lines[2] : "zs"
            wordDraft.kind = .custom
            showAddWord()
        case "calc":                             // 5 计算器实时结果
            for c in (arg.isEmpty ? "23*4" : arg) { insertPlain(String(c)) }
            refresh()
        case "incognito":                        // 6 无痕（空格键显示「无痕」）
            if !NqPrefs.incognito { tool("incognito") }
            if !arg.isEmpty { typeKeys(arg) }
        case "urlclean":                         // 7 粘贴去追踪参数：把网址按「粘贴」的规则清理后上屏
            insertPlain(ClipStore.cleanIfOn(arg))
            refresh()
        case "numrow":                           // 8 独立数字行 + 符页 @ 长按邮箱
            SharedPrefs.shared.set(true, forKey: "numRow")
            if NqPrefs.atEmails.isEmpty { NqPrefs.atEmails = ["me@example.com", "work@example.com", "hi@nianqing.net"] }
            relayout()
            if !KeyboardGeometry.numberRow {             // 第一轮截图里设置没生效：截图时直接加这一行（同设置开着时的样子）
                KeyboardGeometry.numberRow = true
                updateHeight(); rebuildKeys(); applyTheme(refreshing: false); view.setNeedsLayout(); refresh()
            }
            if arg == "at" {
                // 英文状态：候选栏右上角的 @ 长按 = 邮箱（同 atLong）；数字行留在键盘上
                if chinese { handle(Key(kind: .lang, label: "")) }
                refresh()
                let r = bar.convert(CGRect(x: bar.bounds.maxX - 48, y: 0, width: 44, height: min(bar.bounds.height, 44)), to: content)
                atTracker.begin(choices: AtPhrase.barChoices(NqPrefs.atEmails), anchor: r, in: content, theme: theme, below: true)
            }
        default: break
        }
    }
    #endif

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
        Toast.show("用英文键盘打出短语（如邮箱），打好点“保存”", in: view, theme: theme)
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

    // MARK: 2026-12-11（用户定）键盘里「加词」
    /// 打（或粘贴）要加的词：用常用语那条编辑条，键盘照常打拼音选字
    private func beginWordEdit() {
        finishComposition()
        closePanels()
        phraseEdit = (index: nil, text: wordDraft.word)
        wordEditStep = .word
        refresh()
        Toast.show(hasFullAccess ? "打出要加的词，或点“粘贴”；好了点“确定”" : "打出要加的词，好了点“确定”（粘贴要打开“允许完全访问”）", in: view, theme: theme)
    }
    /// 打自定编码：字母原样进编辑条
    private func beginCodeEdit() {
        finishComposition()
        closePanels()
        phraseEdit = (index: nil, text: wordDraft.custom)
        wordEditStep = .code
        refresh()
        Toast.show(useT9 ? "打编码（字母 a-z）：九宫格请先切到英文或 26 键" : "打编码（字母 a-z），如 zs；好了点“确定”", in: view, theme: theme)
    }
    private func finishWordEdit(_ step: WordEditStep, text: String) {
        switch step {
        case .word:
            let w = ManualWord.cleanWord(text)
            if w.isEmpty { Toast.show("先打出要加的词", in: view, theme: theme); return }
            phraseEdit = nil
            setDraftWord(w)
        case .code:
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty {
                phraseEdit = nil
                if wordDraft.kind == .custom && wordDraft.custom.isEmpty { wordDraft.kind = wordDraft.syl.isEmpty ? .custom : .full }
            } else if let c = ManualWord.cleanCode(t) {
                phraseEdit = nil
                wordDraft.custom = c; wordDraft.kind = .custom
            } else {
                Toast.show("编码只能用字母 a-z，最多 \(ManualWord.maxCodeLength) 个", in: view, theme: theme); return
            }
        }
        clearAssoc()
        refresh()
        showAddWord()
    }
    /// 新词：按词库标读音（多音字可以点着换）；没有读音的（英文、符号、超过 8 个字）只能用自定编码
    private func setDraftWord(_ w: String) {
        var d = AddWordPanel.Model()
        d.word = w
        d.custom = wordDraft.custom
        d.chars = w.map { String($0) }
        if let syl = engine.manualWordPy(w), ManualWord.canHaveReading(word: w, syl: syl) {
            d.syl = syl
            d.multi = w.map { engine.manualCharPys($0).count > 1 }
            d.kind = .full
        } else {
            d.kind = .custom
        }
        wordDraft = d
    }
    private func showAddWord(listMode: Bool = false) {
        let root = content
        closePanels()
        var m = wordDraft
        m.listMode = listMode
        m.list = engine.manualList()
        let code = ManualWord.code(kind: m.kind, syl: m.syl, custom: m.custom)
        if m.syl.isEmpty && !m.word.isEmpty {
            m.note = "这个词没有拼音读音（或超过 8 个字），只能用自定编码打出" + (code.isEmpty ? "：点“自定…”设一个" : "：打 \(code) 排第一")
        } else if !m.word.isEmpty {
            m.note = "打 \(code) 时「\(m.word)」排第一；按读音也打得出。读音不对：点带 ▾ 的字换（如姓「单」读 shan）"
        }
        if noTrace { m.note += "\n无痕模式下也可以加：这是你自己加的词" }
        let p = AddWordPanel()
        p.onClose = { [weak self] in self?.closePanels() }
        p.onEditWord = { [weak self] in self?.beginWordEdit() }
        p.onCustomCode = { [weak self] in self?.beginCodeEdit() }
        p.onKind = { [weak self] k in
            guard let self, !self.wordDraft.syl.isEmpty else { return }
            self.click(); self.wordDraft.kind = k; self.showAddWord()
        }
        p.onCycle = { [weak self] i in
            guard let self, i < self.wordDraft.syl.count, i < self.wordDraft.chars.count, let ch = self.wordDraft.chars[i].first else { return }
            self.click()
            self.wordDraft.syl[i] = ManualWord.nextReading(self.wordDraft.syl[i], options: self.engine.manualCharPys(ch))
            self.showAddWord()
        }
        p.onList = { [weak self] on in
            guard let self else { return }
            self.click()
            if !on && self.wordDraft.word.isEmpty { self.beginWordEdit() } else { self.showAddWord(listMode: on) }
        }
        p.onDelete = { [weak self] i in self?.manualWordMenu(i) }
        p.onSave = { [weak self] in self?.saveManualWord() }
        p.reload(m, theme: theme)
        p.frame = keys.frame
        root.addSubview(p)
        addWordPanel = p
    }
    private func saveManualWord() {
        let d = wordDraft
        guard !d.word.isEmpty else { beginWordEdit(); return }
        let code = ManualWord.code(kind: d.kind, syl: d.syl, custom: d.custom)
        if code.isEmpty { Toast.show("点“自定…”设一个编码（字母 a-z）", in: view, theme: theme); return }
        click()
        let r = engine.manualAdd(word: d.word, syl: d.syl, code: code)
        if r >= 0 {
            wordDraft = AddWordPanel.Model()
            showAddWord(listMode: true)
            Toast.show("已加「\(d.word)」：打 \(code) 排第一", in: view, theme: theme)
        } else {
            Toast.show(r == -4 ? "手动加的词已满（最多 1000 个），先删掉一些" : "加不进去：请检查词和编码", in: view, theme: theme)
        }
    }
    private func manualWordMenu(_ i: Int) {
        let l = engine.manualList()
        guard i < l.count else { return }
        let it = l[i]
        let m = ActionMenu(title: String(it.word.prefix(12)), actions: [
            ("删除", { [weak self] in
                guard let self else { return }
                self.engine.manualDelete(i)
                self.showAddWord(listMode: true)
            }),
        ], theme: theme)
        m.frame = content.bounds
        m.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        content.addSubview(m)
    }

    /// 自定义颜色（build-8）：盖在按键区上，候选栏和面板本身就是实时预览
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
            // build-19：先在面板还在时动画缩回原高度，再拿掉面板（高度变化不动编码）
            // build-24：出现过程中（firstFrameGuard）不做动画，一步回到原高度
            resetSettingsHeight(animated: !firstFrameGuard)
            settingsPanel?.removeFromSuperview(); settingsPanel = nil
            let numRowChanged = syncNumberRow()  // 2026-12-10 独立数字行：设置面板开着时不改高度，关面板这一步一起改
            updateHeight()
            rebuildKeysIfNeeded(force: false)    // build-54：「中文键盘字母大写」改了 → 关设置时重排键帽
            if numRowChanged { applyTheme(refreshing: false); view.setNeedsLayout() }   // 皮肤背景图 拉伸 ↔ 等比裁切
        }
        symPanel?.removeFromSuperview(); symPanel = nil
        emojiPanel?.removeFromSuperview(); emojiPanel = nil
        phrasePanel?.removeFromSuperview(); phrasePanel = nil
        addWordPanel?.removeFromSuperview(); addWordPanel = nil
        closeGrid()
        refresh()
    }
}

/// 2026-12-10（用户）：震动反馈 关 / 轻 / 中 / 重。每个键按下时一下（同系统键盘），UIImpactFeedbackGenerator 级别变了才新建、
/// 只在那时 prepare 一次，按键时不分配任何东西。没有完全访问时（系统不给扩展震动）什么都不做。
/// 邻键矫正 / 猜词：这一键震两下（按下时的一下 + 结果出来时补一下，两下相隔约 70 ms；按得久的话第二下在结果出来时马上补）。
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

    /// 这一键的结果来自邻键矫正 / 猜词：补第二下，凑成两下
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
/// build-24 诊断：CADisplayLink 的目标（弱引用控制器，控制器释放后自己停）
private final class FrameProbeTarget: NSObject {
    weak var owner: KeyboardViewController?
    init(_ o: KeyboardViewController) { owner = o }
    @objc func tick(_ link: CADisplayLink) {
        if let o = owner { o.probeTick() } else { link.invalidate() }
    }
}
#endif

// MARK: build-75 位置记录（用户 2026-12-01：iOS 27 切到系统英文键盘再切回 / 回主屏再进 App 后，候选栏上方约 17pt 浅色带）
/// 只在模拟器 Debug 版记录（tools/shots/shot_switch.py 读 /tmp/nqshot_geom.txt）；正式包里 geomRecord 是空函数，零行为变化。
/// 记：根视图高 / 要的高 / 在窗口里的 y / 安全区、根视图上的高度约束、窗口、往上 5 层、容器 / 候选栏位置。
#if DEBUG && targetEnvironment(simulator)
enum GeomDiagLog {
    static var lastSig = ""
    static var header: String {
        let model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? "?"
        let s = UIScreen.main
        return "iOS \(UIDevice.current.systemVersion) \(model)(模拟器) 屏\(Int(s.bounds.width))×\(Int(s.bounds.height))@\(Int(s.scale))"
    }
}
#endif

extension KeyboardViewController {
    func geomRecord(_ tag: String, force: Bool = false) {
        #if DEBUG && targetEnvironment(simulator)
        guard isViewLoaded else { return }
        let f = { (x: CGFloat) -> String in x == x.rounded() ? "\(Int(x))" : String(format: "%.1f", x) }
        let v = view!
        let w = v.window
        var parts: [String] = []
        let ry = w.map { v.convert(CGPoint.zero, to: $0).y } ?? -1
        parts.append("根 h\(f(v.bounds.height)) 要\(f(targetHeight())) 窗y\(f(ry)) fy\(f(v.frame.minY)) 安全区t\(f(v.safeAreaInsets.top))b\(f(v.safeAreaInsets.bottom)) 自适应\((inputView as? UIInputView)?.allowsSelfSizing == true ? "是" : "否")")
        let cons = rootHeightConstraints().map { c -> String in
            let id = c.identifier ?? ""
            let tag = c === heightConstraint ? "我" : id.contains("Encapsulated") ? "系" : String(describing: type(of: c)).contains("Autoresizing") ? "自" : "他"
            return "\(tag)\(f(c.constant))@\(Int(c.priority.rawValue))"
        }
        parts.append("约束 " + (cons.isEmpty ? "无" : cons.joined(separator: " ")) + " 我的\(heightConstraint?.isActive == true ? "生效" : "未生效")")
        if let w {
            parts.append("窗 \(f(w.frame.minY))+\(f(w.bounds.height)) 安全区t\(f(w.safeAreaInsets.top))b\(f(w.safeAreaInsets.bottom)) \(String(describing: type(of: w)).prefix(20))")
        } else { parts.append("窗 无") }
        var chain: [String] = []
        var sv = v.superview; var n = 1
        while let a = sv, n <= 5 {
            let y = w.map { a.convert(CGPoint.zero, to: $0).y } ?? a.frame.minY
            var name = String(describing: type(of: a)); if name.count > 16 { name = String(name.prefix(16)) }
            chain.append("L\(n)\(name) y\(f(y)) h\(f(a.bounds.height))" + (a.safeAreaInsets.top != 0 || a.safeAreaInsets.bottom != 0 ? " sa\(f(a.safeAreaInsets.top))/\(f(a.safeAreaInsets.bottom))" : ""))
            sv = a.superview; n += 1
        }
        parts.append("上层 " + (chain.isEmpty ? "无" : chain.joined(separator: " | ")))
        let barY = _bar.map { $0.convert(CGPoint.zero, to: v).y } ?? -1
        parts.append("容y\(f(content.frame.minY)) h\(f(content.frame.height)) 栏y\(f(barY)) 校正\(HeightDiag.fixes) 被改\(HeightDiag.forced) 本次\(fixesThisAppear)")
        let body = parts.joined(separator: "\n  ")
        guard force || body != GeomDiagLog.lastSig else { return }
        GeomDiagLog.lastSig = body
        let d = DateFormatter(); d.dateFormat = "HH:mm:ss.S"
        let t = "\(d.string(from: Date())) #\(appearSeq) \(tag)\n  " + body + "\n"
        if let h = FileHandle(forWritingAtPath: "/tmp/nqshot_geom.txt") { h.seekToEndOfFile(); h.write(t.data(using: .utf8)!); h.closeFile() }
        else { FileManager.default.createFile(atPath: "/tmp/nqshot_geom.txt", contents: (GeomDiagLog.header + "\n" + t).data(using: .utf8)) }
        #endif
    }
}
