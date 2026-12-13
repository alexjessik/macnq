import UIKit

/// 一個候選：字 + 編碼提示
final class CandCell: UIControl {
    let word = UILabel()
    let hint = UILabel()
    var index = 0
    var onTap: ((Int) -> Void)?
    var onLong: ((Int) -> Void)?
    /// 2026-12-10 @鍵短語：長按的每一步（開始 / 移動 / 鬆手）都報，給候選欄右端的 @ 彈選擇條用
    var onLongTrack: ((UILongPressGestureRecognizer) -> Void)?
    /// build-43：候選字 / 編碼提示字號。候選欄在 iPad 上設 25 / 14（+1/4），iPhone 和全部候選面板仍 20 / 12
    var fontSize: CGFloat = 20
    var hintSize: CGFloat = 12

    override init(frame: CGRect) {
        super.init(frame: frame)
        word.font = .systemFont(ofSize: 20)
        hint.font = .systemFont(ofSize: 12)
        addSubview(word); addSubview(hint)
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
        let lp = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
        lp.minimumPressDuration = 0.5
        addGestureRecognizer(lp)
        layer.cornerRadius = 6
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(word w: String, hint h: String, index i: Int, theme: Theme, first: Bool, user: Bool, guess: Bool = false, adjacent: Bool = false) {
        word.text = w
        hint.text = adjacent ? "鄰" : (guess ? "猜" : h)
        word.alpha = guess ? 0.72 : 1
        index = i
        word.textColor = first ? theme.candFirst : theme.candText
        // 2026-12-13 彩色主題：第一個候選墊 candidateSelectedHighlight 底色（字仍是 candidateTextColor）；其它主題 nil = 不墊
        restBg = first ? (theme.candHighlight ?? .clear) : .clear
        if !isHighlighted { backgroundColor = restBg }
        hint.textColor = theme.hint
        hint.font = .systemFont(ofSize: hintSize)
        word.font = first ? .systemFont(ofSize: fontSize, weight: .semibold) : .systemFont(ofSize: fontSize)
        accessibilityLabel = w
        // 自造詞下面一條小虛線，方便認出來（長按可刪）
        layer.borderWidth = 0
        if user { word.attributedText = NSAttributedString(string: w, attributes: [
            .underlineStyle: NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue,
            .underlineColor: theme.hint, .foregroundColor: word.textColor as Any, .font: word.font as Any]) }
    }

    var preferredWidth: CGFloat {
        let ww = word.sizeThatFits(CGSize(width: 1000, height: 40)).width
        let hw = hint.text?.isEmpty == false ? hint.sizeThatFits(CGSize(width: 1000, height: 40)).width + 2 : 0
        return max(36, ww + hw + 20)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let ww = word.sizeThatFits(CGSize(width: 1000, height: 40)).width
        let hw = hint.text?.isEmpty == false ? hint.sizeThatFits(CGSize(width: 1000, height: 40)).width : 0
        let x0 = (bounds.width - ww - (hw > 0 ? hw + 2 : 0)) / 2
        word.frame = CGRect(x: x0, y: 0, width: ww, height: bounds.height)
        hint.frame = CGRect(x: x0 + ww + 2, y: 2, width: hw, height: bounds.height - 4)
    }

    override var isHighlighted: Bool {
        didSet { backgroundColor = isHighlighted ? UIColor.gray.withAlphaComponent(0.25) : restBg }
    }
    /// 2026-12-13 沒按着時的底色（彩色主題第一個候選的高亮，其它 = 透明）
    private var restBg: UIColor = .clear

    @objc private func tapped() { onTap?(index) }
    @objc private func longPressed(_ g: UILongPressGestureRecognizer) {
        onLongTrack?(g)
        if g.state == .began { onLong?(index) }
    }
}

/// 候選欄裏的一項（五筆候選、拼音候選、聯想詞、常用字都一樣顯示）
struct Cand {
    var word: String
    var hint: String = ""
    var user = false
    /// build-15：空碼猜出來的詞（字色淡一點，後面一個小“猜”字）
    var guess = false
    /// build-34：聯想靠後詞表裏的詞（= Windows r19 聯想靠後：國葬 尸解 在劫難逃 ……），拼聯想列表時放到最後
    var demote = false
    /// 1.0.1 鄰鍵糾錯的詞（四碼空碼時把按在鍵邊緣的字母換成鄰鍵、碼表裏真有的詞），後面一個小“鄰”字，排在“猜”前面
    var adjacent = false
}

/// build-18：按“實際渲染出來的墨跡”量位置（第 5 點：圖標和候選字按字形視覺中線對齊，不只是 frame 居中）。
/// 做法：把要比的東西（候選字用的 UILabel、SF Symbol 圖標）真的畫到一張位圖上，逐行找有墨跡（alpha > 0.15）的上下邊，
/// 取中點。結果按字體 / 高度緩存，一個尺寸只畫一次。
enum InkMeter {
    private static var labelCache: [String: CGFloat] = [:]
    /// build-47：圖片墨跡緩存改用弱引用鍵（NSMapTable，按對象地址比）。原來按 ObjectIdentifier 記：圖片釋放後地址可能被新圖片複用，
    /// 取到別的圖片的框（鍵盤消失後釋放界面、再出現重建時新建的圖標更容易撞上），而且條目永遠不刪。現在圖片一釋放，它那條就失效。
    private static let imageCache = NSMapTable<UIImage, NSValue>(keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .strongMemory)

    /// 位圖裏有墨跡的範圍（像素），沒有墨跡 = nil
    private static func inkBounds(_ cg: CGImage) -> CGRect? {
        let w = cg.width, h = cg.height
        guard w > 0, h > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var minX = w, maxX = -1, minY = h, maxY = -1
        for y in 0..<h {
            for x in 0..<w where buf[(y * w + x) * 4 + 3] > 38 {
                if x < minX { minX = x }; if x > maxX { maxX = x }
                if y < minY { minY = y }; if y > maxY { maxY = y }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        // CGContext 的原點在左下：換成從上往下數
        return CGRect(x: minX, y: h - 1 - maxY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    /// 一個 UILabel（寬夠、高 h、文字居中）畫出來以後墨跡垂直中心離 label 頂邊多少 pt
    static func labelInkMidY(_ text: String, font: UIFont, height h: CGFloat) -> CGFloat {
        let key = "\(text)|\(font.fontName)|\(font.pointSize)|\(h)"
        if let v = labelCache[key] { return v }
        let l = UILabel(frame: CGRect(x: 0, y: 0, width: font.pointSize * CGFloat(max(1, text.count)) + 16, height: h))
        l.font = font
        l.text = text
        l.textAlignment = .center
        l.textColor = .black
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 3
        fmt.opaque = false
        // drawText(in:) = UILabel 自己畫字的那一步（同樣的垂直居中），不需要放進窗口
        let img = UIGraphicsImageRenderer(bounds: l.bounds, format: fmt).image { _ in l.drawText(in: l.bounds) }
        var v = h / 2
        if let cg = img.cgImage, let r = inkBounds(cg) { v = r.midY / 3 }
        labelCache[key] = v
        return v
    }

    /// 圖片（SF Symbol 等）墨跡所在的矩形（pt，相對圖片左上角）
    static func imageInk(_ img: UIImage) -> CGRect {
        if let v = imageCache.object(forKey: img) { return v.cgRectValue }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 3
        fmt.opaque = false
        let size = img.size
        let pic = UIGraphicsImageRenderer(size: size, format: fmt).image { _ in
            img.withTintColor(.black, renderingMode: .alwaysOriginal).draw(in: CGRect(origin: .zero, size: size))
        }
        var r = CGRect(origin: .zero, size: size)
        if let cg = pic.cgImage, let b = inkBounds(cg) { r = CGRect(x: b.minX / 3, y: b.minY / 3, width: b.width / 3, height: b.height / 3) }
        imageCache.setObject(NSValue(cgRect: r), forKey: img)
        return r
    }
}

/// build-18：候選欄上的一個小圖標按鈕（右側常用功能、左上「繁」）。圖標 / 文字的位置由候選欄按墨跡中線算好後給出，
/// 按鈕本身的點擊範圍就是它的 frame（不向外擴）。
final class BarIcon: UIControl {
    let imageView = UIImageView()
    let label = UILabel()
    /// 圖標墨跡中心要放在這個 y（本視圖座標）
    var inkCenterY: CGFloat = 0 { didSet { setNeedsLayout() } }
    var onTap: (() -> Void)?
    /// 2026-12-10 @鍵短語：長按（英文狀態的 @ 才開，見 atLongEnabled；其他時候和原來一樣只有點按）
    var onLongTrack: ((UILongPressGestureRecognizer) -> Void)?
    private lazy var longGR: UILongPressGestureRecognizer = {
        let g = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
        g.minimumPressDuration = 0.5
        g.isEnabled = false
        addGestureRecognizer(g)
        return g
    }()
    var atLongEnabled: Bool {
        get { longGR.isEnabled }
        set { if newValue != longGR.isEnabled { longGR.isEnabled = newValue } }
    }
    @objc private func longPressed(_ g: UILongPressGestureRecognizer) { onLongTrack?(g) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(imageView)
        addSubview(label)
        label.textAlignment = .center
        isAccessibilityElement = true
        accessibilityTraits = .button
        addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.45 : 1 } }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let img = imageView.image, label.text?.isEmpty ?? true {
            label.isHidden = true
            imageView.isHidden = false
            let ink = InkMeter.imageInk(img)
            let s = img.size
            imageView.frame = CGRect(x: (bounds.width - s.width) / 2 + (s.width / 2 - ink.midX),
                                     y: inkCenterY - ink.midY, width: s.width, height: s.height)
        } else {
            imageView.isHidden = true
            label.isHidden = false
            let h = bounds.height
            let mid = InkMeter.labelInkMidY(label.text ?? "", font: label.font, height: h)
            label.frame = CGRect(x: 0, y: inkCenterY - mid, width: bounds.width, height: h)
        }
    }
}

/// 鍵盤最上面一條：
/// - 打字時：編碼（拼音時前面有“拼”）+ 候選
/// - 上屏後：聯想詞
/// - 沒有聯想：左邊一個工具按鈕（「青」字標誌，與 App 圖標同）+ 最常用的 25 個字，最右邊三個常用功能圖標（常用語、簡/繁、收起）
/// - 點工具按鈕：常用語、造詞、簡繁、表情、設定、收起
/// build-18：
/// - 「繁」標誌（變數名沿用 qing）在開始打字後隱藏、按回車發送 / 換行後才回來（showQing，控制器決定）；隱藏時候選從最左邊開始排、不留空位。
///   標誌的點擊範圍只在候選欄裏、底下留 6pt 不響應，第一排鍵（Q）優先（另見 KeyboardViewController 的內容容器 hitTest）。
/// - 右側圖標、「青」、候選字共用編碼條以下的同一塊內容區，按渲染出來的字形墨跡中線對齊（InkMeter）。
/// - pinQ：上屏過“什麼”以後，候選 / 聯想欄最右端固定一個「？」，點了輸入 ？（控制器管什麼時候出現 / 消失）。
/// - 重碼補詞 / 無重碼猜詞：猜詞緊接重碼排（build-52 起不再空一格），猜詞後面帶小“猜”。
final class CandidateBar: UIView {
    var onSelect: ((Int) -> Void)?
    var onLong: ((Int) -> Void)?
    var onExpand: (() -> Void)?
    /// build-60（用户 2026-11-22）：候選欄最右常駐 ✕：打編碼 / 拼音 / 聯想 / 英文補全時都有，點了清掉正在打的、回到沒打字的樣子
    /// （常用字 + 常用語 / 簡繁 / 收起鍵盤）。只有英文連續打字母、補全多到一行放不下時才換成 ⌄ 展開全部（中文不用 ⌄，左右滑看其餘）
    var onClose: (() -> Void)?
    private var expandAllowed = false
    private var closeMode = true
    /// 2026-11-28：編碼條右側的日期 / 時間 / 表情按鈕（BarExtras），點了把按鈕上的文字交給控制器上屏
    var onExtra: ((String) -> Void)?
    private var extraButtons: [UIButton] = []
    private var extraItems: [String] = []
    private var clipToolButton = UIButton(type: .system)
    /// build-71：工具欄裏的剪貼板按鈕顯示 / 隱藏
    func setClipVisible(_ on: Bool) { if clipToolButton.isHidden == on { clipToolButton.isHidden = !on } }
    /// 2026-12-10：無痕模式時工具欄「無痕」按鈕實心、紅色（空格鍵上另有「無痕」字樣）
    func setIncognito(_ on: Bool) {
        guard incognitoOn != on else { return }
        incognitoOn = on
        incognitoButton.setImage(UIImage(systemName: on ? "eye.slash.fill" : "eye.slash", withConfiguration: Self.iconConfig("incognito")), for: .normal)
        incognitoButton.tintColor = on ? .systemRed : nil
        incognitoButton.accessibilityLabel = on ? "無痕模式：開，點按關閉" : "無痕模式：關，點按打開"
    }
    private var incognitoOn = false
    private var incognitoButton = UIButton(type: .system)
    /// 2026-12-10 @鍵短語：英文候選欄右端 @ 長按（手勢、@ 在候選欄裏的位置）
    var onAtLong: ((UILongPressGestureRecognizer, CGRect) -> Void)?
    var onTool: ((String) -> Void)?       // "record" "trad" "phrases" "emoji" "settings" "hide" "tools" "back" "pinq"

    private let deco = DecoView()
    private let codeLabel = UILabel()
    /// 2026-12-05 鄰鍵矯正：編碼欄裏第幾碼（編碼最後一串字母裏，0 起）顯示紅色 = 用户按錯的那個字根；nil = 不標。控制器在 show 之前設
    var codeRed: Int?
    private let scroll = UIScrollView()
    private let expand = UIButton(type: .system)
    private let tools = UIStackView()
    private let qing = BarIcon()
    private let recordButton = UIButton(type: .system)
    private let tradButton = UIButton(type: .system)
    /// build-13：空閒時候選欄最右邊的常用功能圖標（從左到右：常用語、簡/繁、收起鍵盤）
    private let quick = UIView()
    private var quickButtons: [BarIcon] = []
    private let quickTrad = BarIcon()
    /// 2026-12-13（用户）：中文候选栏的 @（空闲时右侧图标里、收起键盘左边；英文状态简 / 繁那格本来就是 @，这格不显示）
    private let quickAt = BarIcon()
    /// iPad 上面一行的 @（收起键盘左边，没打编码时才显示）
    private let bandAt = BarIcon()
    private var bandAtShown = false
    /// 中文 @：单点 onTool("zhat")，长按 onZhAtLong（邮箱 + ＠ @，跟手选、松手上屏）
    var onZhAtLong: ((UILongPressGestureRecognizer, CGRect) -> Void)?
    private static let quickW: CGFloat = 42
    /// build-42 / build-43（用户 2026-11-01）：iPad 上面一行（候選欄頂上 41，候選行以上）= 左邊編碼文字 + 右邊一組按鈕（右對齊），
    /// 打字 / 不打字完全一樣，◀ ▶ 永遠不挪位置。左→右：表情、？、！、：、“”、設定、短語、簡繁、[空一格] ◀ ▶ [空一格] 收起鍵盤。
    /// 不壓編碼文字：放不下時依次去掉 “”、：、！、？、表情、設定、短語、簡繁（都在 ◀ 左邊，去掉也不動 ◀ ▶ 收起）。
    /// build-43：iPhone 沒有這一行（太小難按），候選欄恢復 build-41 原樣。
    /// build-44（用户 2026-11-01 21:31–21:35）：左邊那組「上排快捷鍵」改為設定項（PadBandStore，預設 表情 ？ ！ ： “” 、 ……），
    /// 每格按 PadBand 的一項建（bandShortcuts，tag "band<序號>"）；英文狀態標點換半角、、 不顯示（位置留着）。
    /// 放不下時先從這組末尾去掉，再去 設定 短語 簡繁；◀ ▶ 兩邊的空格、收起的位置不變。
    private let band = UIView()
    private var bandSettings = BarIcon(), bandPhrases = BarIcon(), bandTrad = BarIcon(), bandHide = BarIcon()
    private var bandShortcuts: [BarIcon] = []
    /// 每格寬（中文、英文兩種樣子取寬的那個，中英切換時按鈕不挪）
    private var bandShortW: [CGFloat] = []
    /// 英文狀態不顯示的格（、）：位置照留
    private var bandBlank = Set<Int>()
    private var bandSig = ""
    private let bandLeft = BarIcon(), bandRight = BarIcon()
    private var bandAll: [BarIcon] { bandShortcuts + [bandSettings, bandPhrases, bandTrad, bandLeft, bandRight, bandAt, bandHide] }
    private var bandTradOK = true                // 英文狀態在標點頁 / 符號面板上（已有 @）：@ 不顯示，位置照留
    private var cursorTimer: Timer?
    private var cursorDir = 0
    private var cursorTicks = 0
    /// 按住 ◀ / ▶ 期間
    private(set) var cursorHolding = false
    /// ◀ ▶：(步數, 是不是按下的第一下)。第一下由控制器先上屏正在打的編碼
    var onCursor: ((Int, Bool) -> Void)?
    /// build-18：固定在最右邊的「？」
    private let pinQ = CandCell()
    /// build-28：英文狀態（右上角是 @ 而不是簡 / 繁）
    private var english = false
    private let pinSep = UIView()
    private var cells: [CandCell] = []
    private var theme: Theme = .classic
    private var recording = false
    private var idle = false
    private var toolsOpen = false
    private var showQing = true
    private var showPinQ = false

    /// build-15：編碼條的高度（候選欄最上面，一直留着）
    static let codeBand: CGFloat = 15
    /// build-44（用户 2026-11-01 21:39）：iPhone 候選欄 46 → 52，多出的 6 放在編碼條上面（編碼提示不再貼上邊線）；
    /// 候選行（編碼條以下）高度不變 = 31。只是 iPhone 編碼條往下挪 6，其它都按 codeTop 算
    static let phoneTopPad: CGFloat = 6
    /// iPhone 候選行頂邊 = 6 + 15 = 21（build-43 是 15）
    static var phoneCodeTop: CGFloat { phoneTopPad + codeBand }
    /// build-18：「青」標誌的點擊範圍底下讓出多少給第一排鍵
    static let qingBottomInset: CGFloat = 6

    /// build-42：候選欄頂上那一段的高度（控制器按 KeyboardGeometry.barInset 給：build-43 iPad 41 = 85 − 候選行 44，iPhone 0）。
    /// iPad：這一段是上面一行（編碼 + 按鈕組，垂直居中）；候選行、「青」、工具欄貼底排在下面 44。
    var topInset: CGFloat = 0 { didSet { if topInset != oldValue { setNeedsLayout() } } }
    /// build-43：iPad 上面一行的高度（候選行頂邊）
    private var padUpperH: CGFloat {
        let h = topInset > 0 ? topInset : bounds.height - KeyboardGeometry.padCandRow
        return min(max(0, h), max(0, bounds.height - 20))
    }
    static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    /// build-43：候選欄裏候選字 / 編碼提示字號（iPad 放大 1/4）
    static var candSize: CGFloat { isPad ? 25 : 20 }
    static var hintSize: CGFloat { isPad ? 14 : 12 }

    /// 候選欄裏最多放幾個，其餘的點右邊的箭頭看
    static let barMax = 40

    override init(frame: CGRect) {
        super.init(frame: frame)
        codeLabel.font = .monospacedSystemFont(ofSize: Self.isPad ? Self.padCodeSize : 13, weight: .medium)   // build-43：iPad 編碼字放大
        scroll.showsHorizontalScrollIndicator = false
        scroll.nqNoEdgeEffect()          // iOS 26+：候選欄貼着鍵盤頂邊，系統的滾動邊緣模糊會把整排候選糊掉
        scroll.alwaysBounceHorizontal = true
        addSubview(deco); addSubview(codeLabel); addSubview(scroll); addSubview(expand); addSubview(tools)
        addSubview(qing); addSubview(recordButton); addSubview(quick); addSubview(pinSep); addSubview(pinQ)
        expand.setImage(UIImage(systemName: "xmark.circle", withConfiguration: Self.closeConfig), for: .normal)
        expand.accessibilityLabel = "關閉，回到初始狀態"
        expand.addTarget(self, action: #selector(expandTapped), for: .touchUpInside)
        qing.imageView.image = Self.qingMark(color: Self.logoBlue)
        qing.accessibilityLabel = "工具"
        qing.onTap = { [weak self] in self?.onTool?("tools") }
        recordButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        recordButton.setTitle("● 結束造詞", for: .normal)
        recordButton.tintColor = .systemRed
        recordButton.addAction(UIAction { [weak self] _ in self?.onTool?("record") }, for: .touchUpInside)
        pinQ.onTap = { [weak self] _ in self?.onTool?(self?.english == true ? "at" : "pinq") }
        // 2026-12-10 @鍵短語：英文狀態候選欄右端的 @ 長按（控制器按設定：1 個直接上屏、多個彈選擇條）；「？」不管
        pinQ.onLongTrack = { [weak self] g in
            guard let self, self.english else { return }
            self.onAtLong?(g, self.pinQ.frame)
        }
        // 空閒時右上角的 @（iPhone quickTrad / iPad 上面一行 bandTrad）：同上；中文狀態（簡 / 繁）不開長按
        for icon in [quickTrad, bandTrad] {
            icon.onLongTrack = { [weak self, weak icon] g in
                guard let self, let icon, self.english else { return }
                self.onAtLong?(g, icon.convert(icon.bounds, to: self))
            }
        }
        pinQ.accessibilityLabel = "問號"
        pinQ.fontSize = Self.candSize; pinQ.hintSize = Self.hintSize

        // build-71：剪貼板記錄（開了「剪貼板記錄」且有完全訪問才顯示，setClipVisible）
        clipToolButton = btn(nil, "doc.on.clipboard", "clip")
        clipToolButton.isHidden = true
        incognitoButton = btn(nil, "eye.slash", "incognito")       // 2026-12-10 無痕模式
        incognitoButton.accessibilityLabel = "無痕模式：關，點按打開"
        tools.axis = .horizontal
        tools.distribution = .equalSpacing
        tools.alignment = .center
        func btn(_ title: String?, _ sym: String?, _ tag: String) -> UIButton {
            let b = UIButton(type: .system)
            if let t = title { b.setTitle(t, for: .normal); b.titleLabel?.font = .systemFont(ofSize: 16) }
            if let s = sym { b.setImage(UIImage(systemName: s, withConfiguration: Self.iconConfig(tag)), for: .normal) }
            b.addAction(UIAction { [weak self] _ in self?.onTool?(tag) }, for: .touchUpInside)
            b.widthAnchor.constraint(greaterThanOrEqualToConstant: 34).isActive = true
            b.heightAnchor.constraint(equalToConstant: 40).isActive = true
            return b
        }
        // build-43：工具欄裏的 簡/繁 也用「簡 / 繁」雙字圖標（同候選欄右側那個），不再是一個字
        tradButton.addAction(UIAction { [weak self] _ in self?.onTool?("trad") }, for: .touchUpInside)
        tradButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 34).isActive = true
        // build-13：去掉 ◁ ▷；常用語移到“造詞”前面；設定換成更小更細的齒輪
        for b in [btn(nil, "chevron.left", "back"), btn(nil, "text.bubble", "phrases"), clipToolButton, btn("造詞", nil, "record"), tradButton, incognitoButton,
                  btn("😊", nil, "emoji"),
                  btn(nil, "gearshape", "settings"), btn(nil, "keyboard.chevron.compact.down", "hide")] {
            tools.addArrangedSubview(b)
        }

        // build-13：空閒態右側圖標（build-18：BarIcon，按墨跡中線和候選字對齊）
        quickTrad.label.font = .systemFont(ofSize: 16)
        quickTrad.onTap = { [weak self] in self?.onTool?(self?.english == true ? "at" : "trad2") }   // build-28：英文狀態這裏是 @
        func qbtn(_ sym: String, _ tag: String, _ name: String) -> BarIcon {
            let b = BarIcon()
            b.imageView.image = UIImage(systemName: sym, withConfiguration: Self.iconConfig(tag))?.withRenderingMode(.alwaysTemplate)
            b.onTap = { [weak self] in self?.onTool?(tag) }
            b.accessibilityLabel = name
            return b
        }
        // 2026-12-13：中文 @（单点输入 @，长按邮箱 + ＠ @）；和其他图标同色（apply 里 quickButtons / bandAll 一起着色）
        for icon in [quickAt, bandAt] {
            icon.label.text = "@"
            icon.label.font = .systemFont(ofSize: icon === bandAt ? Self.bandIcon + 2 : 19)
            icon.accessibilityLabel = "輸入 @，長按選電郵"
            icon.onTap = { [weak self] in self?.onTool?("zhat") }
            icon.atLongEnabled = true
            icon.onLongTrack = { [weak self, weak icon] g in
                guard let self, let icon else { return }
                self.onZhAtLong?(g, icon.convert(icon.bounds, to: self))
            }
        }
        quickButtons = [qbtn("text.bubble", "phrases", "常用語"), quickTrad, quickAt, qbtn("keyboard.chevron.compact.down", "hide", "收起鍵盤")]
        quickButtons.forEach { quick.addSubview($0) }

        // build-42 / 43：iPad 上面一行的按鈕組（iPhone 不加）
        if Self.isPad { addSubview(band) }
        func bicon(_ sym: String, _ tag: String, _ name: String) -> BarIcon {
            let b = BarIcon()
            b.imageView.image = UIImage(systemName: sym, withConfiguration: Self.bandConfig)?.withRenderingMode(.alwaysTemplate)
            b.onTap = { [weak self] in self?.onTool?(tag) }
            b.accessibilityLabel = name
            return b
        }
        bandSettings = bicon("gearshape", "settings", "設定")
        bandPhrases = bicon("text.bubble", "phrases", "常用語")
        bandHide = bicon("keyboard.chevron.compact.down", "hide", "收起鍵盤")
        bandTrad.onTap = { [weak self] in self?.onTool?(self?.english == true ? "at" : "trad2") }
        bandTrad.label.font = .systemFont(ofSize: Self.bandIcon + 2)
        for (b, sym, name, dir) in [(bandLeft, "chevron.left", "游標左移", -1), (bandRight, "chevron.right", "游標右移", 1)] {
            b.imageView.image = UIImage(systemName: sym, withConfiguration: Self.bandConfig)?.withRenderingMode(.alwaysTemplate)
            b.accessibilityLabel = name
            b.addAction(UIAction { [weak self] _ in self?.cursorDown(dir) }, for: .touchDown)
            for ev in [UIControl.Event.touchUpInside, .touchUpOutside, .touchCancel] {
                b.addAction(UIAction { [weak self] _ in self?.cursorUp() }, for: ev)
            }
        }
        bandAll.forEach { band.addSubview($0) }
    }
    required init?(coder: NSCoder) { fatalError() }

    /// build-44：按 PadBandStore 和中 / 英狀態重建左邊那組（內容沒變就不動）
    private func rebuildBandShortcuts() {
        let items = PadBandStore.load()
        let sig = items.joined(separator: "\u{2}") + (english ? "|en" : "|zh")
        guard sig != bandSig else { return }
        bandSig = sig
        bandShortcuts.forEach { $0.removeFromSuperview() }
        bandShortcuts = []; bandShortW = []; bandBlank = []
        for (i, it) in items.enumerated() {
            let b = BarIcon()
            let tag = "band\(i)"
            b.onTap = { [weak self] in self?.onTool?(tag) }
            var w = Self.bandItemW
            if PadBand.isFunction(it) {
                let sym = it == PadBand.tab ? "arrow.right.to.line" : "face.smiling"
                b.imageView.image = UIImage(systemName: sym, withConfiguration: Self.bandConfig)?.withRenderingMode(.alwaysTemplate)
                b.accessibilityLabel = PadBand.title(it)
            } else {
                let zh = PadBand.text(it, english: false) ?? it
                let en = PadBand.text(it, english: true)
                for t in [zh, en ?? ""] where !t.isEmpty {
                    w = max(w, ceil(Self.textMark(t, size: Self.bandTextSize(t)).size.width) + 16)
                }
                if english, en == nil { bandBlank.insert(i) }
                let show = english ? (en ?? "") : zh
                b.imageView.image = show.isEmpty ? nil : Self.textMark(show, size: Self.bandTextSize(show))
                b.accessibilityLabel = "輸入 " + show
            }
            b.tintColor = theme.keyText
            b.label.textColor = theme.keyText
            bandShortcuts.append(b); bandShortW.append(w)
            band.addSubview(b)
        }
        setNeedsLayout()
    }
    /// 一兩個字的標點 / 漢字 22pt（同 build-43 的全角標點），更長的英文字詞 18pt
    private static func bandTextSize(_ t: String) -> CGFloat { t.count <= 2 ? bandPunctSize : 18 }

    /// build-43：iPad 上面一行的尺寸（build-42 圖標 15pt、編碼 13pt → 放大）：圖標 20pt、全角標點 22pt、簡繁圖標 25pt 見方、
    /// 編碼 18pt 等寬；每個按鈕寬 44（點按區 = 上面一行整高 41）；◀ ▶ 左右各空一格（一個按鈕寬 44）防誤碰
    private static let bandIcon: CGFloat = 20
    /// 候選欄右側關閉鍵：小圓圈細叉（仿百度，用户 2026-11-22 嫌原來過大過顯眼）
    private static let closeConfig = UIImage.SymbolConfiguration(pointSize: 15, weight: .ultraLight)
    private static let bandPunctSize: CGFloat = 22
    private static let bandTradSide: CGFloat = 25
    /// 2026-12-03 簡繁轉換三檔的讀屏文字
    static var convLabel: String { ["不轉換，點按切換", "转为简体，點按切換", "轉為繁體，點按切換"][Settings.shared.conv] }
    static let padCodeSize: CGFloat = 18
    private static var bandConfig: UIImage.SymbolConfiguration { UIImage.SymbolConfiguration(pointSize: bandIcon, weight: .regular) }
    private static let bandItemW: CGFloat = 44
    private static let bandGapW: CGFloat = 44
    /// 編碼文字至少留這麼寬（不打字也按它算，按鈕組不隨打字 / 不打字變；更長的編碼——拼音——才再去掉按鈕）
    private static let codeReserveSample = "wwww  空碼"

    // build-42：◀ ▶ 按下就挪一格，按住 0.45 秒後每 0.08 秒一格（同退格連刪的節奏），鬆開 / 取消停
    private func cursorDown(_ dir: Int) {
        cursorTimer?.invalidate()
        cursorDir = dir; cursorTicks = 0
        cursorHolding = true
        onCursor?(dir, true)
        cursorTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.cursorTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.cursorTicks += 1
                if self.cursorTicks > 600 { self.cursorUp(); return }      // 保險：最多連挪約 48 秒
                self.onCursor?(self.cursorDir, false)
            }
        }
    }
    private func cursorUp() {
        cursorTimer?.invalidate(); cursorTimer = nil
        guard cursorHolding else { return }
        cursorHolding = false
        onTool?("cursorEnd")
    }
    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { cursorUp() }
    }

    /// 工具欄圖標統一大小；設定齒輪小一號、細一點（build-13：用户嫌原來的太大）
    private static func iconConfig(_ tag: String) -> UIImage.SymbolConfiguration {
        tag == "settings" ? UIImage.SymbolConfiguration(pointSize: 14, weight: .light)
                          : UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)
    }

    /// 左上角工具按鈕的標誌 = App 圖標裏的行書「青」（2026-12-01 用户：改名念青，圖標換回五筆的青字圖標；11-28～12-01 曾用毛筆「繁」）。
    /// 字形 = 圖標 App/Assets.xcassets/AppIcon.appiconset/icon-1024.png 裏青字的藍色墨跡（只取墨跡框，不留白），
    /// 存成 60×72 像素灰度透明 PNG（下面 base64；變數名沿用 qing*），顯示高 18pt，按顏色上色。
    /// 顏色 = 圖標的靛藍（圖標墨色中位數 #1B3CC9，沿用 #1A3AC8）；經典深色主題換成同色相提亮的 #6F86FF。
    /// 圖片大小 = 墨跡框本身，BarIcon 按墨跡居中 = 按字形居中，和右邊三個圖標、候選字同一條中線。
    static let qingPNG = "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"
    static let logoBlue = UIColor(red: 0x1A / 255.0, green: 0x3A / 255.0, blue: 0xC8 / 255.0, alpha: 1)
    /// 畫好的圖按顏色緩存（InkMeter 按圖片對象緩存墨跡框，圖片要一直留着，不能每次重畫新對象）
    private static var markCache: [String: UIImage] = [:]
    private static let qingMask: UIImage? = Data(base64Encoded: qingPNG).flatMap { UIImage(data: $0, scale: 4) }
    static func qingMark(color: UIColor, height: CGFloat = 18) -> UIImage {
        let key = "q|\(color)|\(height)"
        if let img = markCache[key] { return img }
        let img = drawQing(color: color, height: height)
        markCache[key] = img
        return img
    }
    private static func drawQing(color: UIColor, height: CGFloat) -> UIImage {
        guard let mask = qingMask, mask.size.height > 0 else { return UIImage() }
        let size = CGSize(width: (mask.size.width * height / mask.size.height).rounded(), height: height)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.opaque = false
        return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in
            mask.withTintColor(color, renderingMode: .alwaysOriginal).draw(in: CGRect(origin: .zero, size: size))
        }.withRenderingMode(.alwaysOriginal)
    }
    static func qingColor(_ t: Theme) -> UIColor {
        if t.variantDark != nil { return t.keyText }      // 2026-12-13 彩色主題：「青」也跟主題的中性圖標色（functionIconColor），不用品牌藍
        if Settings.shared.skin == 0 && t.background == Theme.classicDark.background {
            return UIColor(red: 0x6F / 255.0, green: 0x86 / 255.0, blue: 1, alpha: 1)
        }
        return logoBlue
    }

    /// build-43：上面一行的全角標點按鈕（？！：“”）畫成圖片（模板色，跟主題），BarIcon 按墨跡上下左右居中
    static func textMark(_ text: String, size: CGFloat) -> UIImage {
        let key = "x|\(text)|\(size)"
        if let img = markCache[key] { return img }
        let a = NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: size, weight: .medium),
                                                              .foregroundColor: UIColor.black])
        let r = a.boundingRect(with: CGSize(width: 500, height: 500), options: [.usesLineFragmentOrigin], context: nil)
        let sz = CGSize(width: ceil(r.width) + 2, height: ceil(r.height) + 2)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.opaque = false
        let img = UIGraphicsImageRenderer(size: sz, format: fmt).image { _ in a.draw(at: CGPoint(x: 1, y: 1)) }
            .withRenderingMode(.alwaysTemplate)
        markCache[key] = img
        return img
    }

    /// build-19（用户 2026-10-21）：右側「簡 / 繁」按鈕——一個 21pt 方框裏同時放「簡」「繁」兩個字：
    /// 「簡」在左上、「繁」在右下（斜着錯開一點，兩個字都完整可認）。現在用的那個粗體 + 強調色，另一個細體、淡的次要色。
    /// 尺寸和其它 17pt 工具圖標一樣（21×21pt），按墨跡中線和另外兩個圖標、候選字對齊（BarIcon 處理）。
    static func tradMark(trad: Bool, theme t: Theme, side: CGFloat = 21, none: Bool = false) -> UIImage {
        let key = "t|\(trad)|\(none)|\(t.accent)|\(t.keyText)|\(side)"
        if let img = markCache[key] { return img }
        let img = drawTrad(trad: trad, theme: t, side: side, none: none)
        markCache[key] = img
        return img
    }
    private static func drawTrad(trad: Bool, theme t: Theme, side: CGFloat, none: Bool = false) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.opaque = false
        let on = t.accent
        let off = t.keyText.withAlphaComponent(0.38)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: fmt).image { _ in
            func draw(_ ch: String, bold: Bool, color: UIColor, center: CGPoint) {
                let f = UIFont.systemFont(ofSize: 12.5 * side / 21, weight: bold ? .bold : .regular)   // build-43：隨大小縮放（21 時同原來）
                let a = NSAttributedString(string: ch, attributes: [.font: f, .foregroundColor: color])
                let ink = a.boundingRect(with: CGSize(width: 50, height: 50), options: [.usesLineFragmentOrigin, .usesDeviceMetrics], context: nil)
                let r = ink.width > 1 ? ink : a.boundingRect(with: CGSize(width: 50, height: 50), options: [.usesLineFragmentOrigin], context: nil)
                a.draw(at: CGPoint(x: center.x - r.midX, y: center.y - r.midY))
            }
            // 先畫不顯眼的那個，再畫選中的（重疊的一點點由選中的蓋住）
            let pJian = CGPoint(x: side * 0.32, y: side * 0.33), pFan = CGPoint(x: side * 0.68, y: side * 0.67)
            if none {                  // 2026-12-03：不轉換 = 兩字都不強調（工具欄用）
                draw("簡", bold: false, color: off, center: pJian); draw("繁", bold: false, color: off, center: pFan)
            } else if trad {
                draw("簡", bold: false, color: off, center: pJian); draw("繁", bold: true, color: on, center: pFan)
            } else {
                draw("繁", bold: false, color: off, center: pFan); draw("簡", bold: true, color: on, center: pJian)
            }
        }.withRenderingMode(.alwaysOriginal)
    }

    /// build-18：次要文字色。經典主題用系統 secondaryLabel（按鍵盤深淺色解析），其它主題用按鍵文字色 60%
    static func secondaryColor(_ t: Theme) -> UIColor {
        if Settings.shared.skin == 0 {
            let dark = t.background == Theme.classicDark.background
            return UIColor.secondaryLabel.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
        }
        return t.keyText.withAlphaComponent(0.6)
    }

    /// 1.0.1 皮膚：候選欄背景圖（鋪滿，墊在最底層；「青」和候選字照主題上色）。nil = 原來的樣子，不建視圖
    private var skinBgView: UIImageView?
    /// build-73：頂部空白條和候選欄底圖拼成一整塊畫布時，候選欄只顯示底圖下面 (1 - top) 那部分；0 = 整張
    func setSkinCanvasTop(_ top: CGFloat) {
        guard let l = skinBgView?.layer else { return }
        let r = CGRect(x: 0, y: top, width: 1, height: 1 - top)
        if l.contentsRect != r { CATransaction.begin(); CATransaction.setDisableActions(true); l.contentsRect = r; CATransaction.commit() }
    }
    var hasSkinBackground: Bool { skinBgView != nil }
    /// build-74：iOS 27 頂部圓角——只裁候選欄的皮膚底圖（單獨的 UIImageView），候選欄本身不裁
    private var topCorners: CGFloat = 0
    func setTopCorners(_ r: CGFloat) {
        topCorners = r
        guard let l = skinBgView?.layer else { return }
        l.cornerRadius = r; l.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]; l.cornerCurve = .continuous
        l.masksToBounds = r > 0
    }
    func setSkin(background img: UIImage?) {
        guard let img else { skinBgView?.removeFromSuperview(); skinBgView = nil; return }
        let v = skinBgView ?? UIImageView()
        v.image = img
        v.contentMode = .scaleToFill
        v.isUserInteractionEnabled = false
        v.frame = bounds
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if skinBgView == nil { skinBgView = v; insertSubview(v, at: 0); setTopCorners(topCorners) }
    }

    func apply(theme t: Theme) {
        theme = t
        backgroundColor = t.bar
        codeLabel.textColor = t.codeText ?? t.candFirst       // 2026-12-13 彩色主題：編碼用 codeTextColor
        for b in extraButtons { b.setTitleColor(t.candFirst, for: .normal) }   // 2026-11-28：日期 / 時間按鈕同編碼字顏色
        expand.tintColor = t.keyText.withAlphaComponent(0.55)   // 關閉鍵淡一點（仿百度）
        tools.arrangedSubviews.forEach { $0.tintColor = t.keyText }
        quickButtons.forEach { $0.tintColor = t.keyText; $0.label.textColor = t.keyText }
        bandAll.forEach { $0.tintColor = t.keyText; $0.label.textColor = t.keyText }
        qing.imageView.image = Self.qingMark(color: Self.qingColor(t))     // build-19：圖標原色，不跟主題
        if !english {
            quickTrad.imageView.image = Self.tradMark(trad: Settings.shared.trad, theme: t)
            bandTrad.imageView.image = Self.tradMark(trad: Settings.shared.trad, theme: t, side: Self.bandTradSide)
        }
        tradButton.setImage(Self.tradMark(trad: Settings.shared.trad, theme: t, none: Settings.shared.conv == 0), for: .normal)   // build-43
        pinSep.backgroundColor = t.hint.withAlphaComponent(0.35)
        deco.kind = t.decoKind
        deco.color = t.deco
    }

    /// 重畫。code 為空表示沒在打字；idle 表示顯示的是常用字（沒有聯想）
    func show(cands: [Cand], code: String, highlightFirst: Bool, idle: Bool, recording: Bool, toolsOpen: Bool,
              showQing: Bool = true, pinQuestion: Bool = false, english: Bool = false, atKey: Bool = true, enTyping: Bool = false) {
        self.english = english
        expandAllowed = english && enTyping
        self.recording = recording
        self.idle = idle
        self.toolsOpen = toolsOpen
        self.showQing = showQing
        // build-28：英文狀態右上角固定一個 @（沒候選時在右側圖標裏代替簡 / 繁，有候選時固定在最右端）
        // build-29（用户 2026-10-24）：標點頁 / 符號面板上已有 @，右上角不再放（atKey = false）
        self.showPinQ = (english ? (!idle && atKey) : pinQuestion) && !toolsOpen
        // build-43：工具欄 簡/繁 = 同款雙字圖標（原圖顏色，不被按鈕着色）
        tradButton.setTitle(nil, for: .normal)
        tradButton.setImage(Self.tradMark(trad: Settings.shared.trad, theme: theme, none: Settings.shared.conv == 0), for: .normal)
        tradButton.accessibilityLabel = Self.convLabel
        if english {                                // build-28（用户 2026-10-24）：英文鍵盤不需要簡 / 繁，這個位置放 @
            quickTrad.imageView.image = nil
            quickTrad.label.text = "@"
            quickTrad.label.font = .systemFont(ofSize: 19)
            quickTrad.accessibilityLabel = "輸入 @"
        } else {
            quickTrad.label.text = nil                  // build-19：改為「簡 / 繁」雙字圖標
            quickTrad.imageView.image = Self.tradMark(trad: Settings.shared.trad, theme: theme)
            quickTrad.accessibilityLabel = Self.convLabel
        }
        quickTrad.setNeedsLayout()
        if english {
            bandTrad.imageView.image = nil
            bandTrad.label.text = "@"
            bandTrad.accessibilityLabel = "輸入 @"
        } else {
            bandTrad.label.text = nil
            bandTrad.imageView.image = Self.tradMark(trad: Settings.shared.trad, theme: theme, side: Self.bandTradSide)
            bandTrad.accessibilityLabel = quickTrad.accessibilityLabel
        }
        bandTrad.setNeedsLayout()
        quickTrad.atLongEnabled = english       // 2026-12-10 @鍵短語：只有 @ 時才有長按
        bandTrad.atLongEnabled = english
        // build-13：沒在打字、沒有候選 / 聯想（顯示的是常用字或什麼都沒有）時，右邊出常用功能圖標
        // build-43：iPad 候選行不再放這三個（全在上面一行）；iPhone 同 build-41
        quick.isHidden = Self.isPad || toolsOpen || !code.isEmpty || !idle
        quickAt.isHidden = english              // 2026-12-13：中文 @ 只在中文；打字时整个 quick 都藏（宽度让给候选）
        bandAtShown = !english && code.isEmpty  // iPad：没打编码时才显示（打字时不占位）
        quickTrad.isHidden = english ? !atKey : Settings.shared.conv == 0   // 2026-12-03：不轉換時不出簡 / 繁圖標
        // build-43：iPad 上面一行一直顯示、內容不隨狀態變（工具欄打開時也在，工具欄只佔候選行）；iPhone 沒有
        band.isHidden = !Self.isPad
        if Self.isPad { rebuildBandShortcuts() }        // build-44：設定改了 / 中英切換了才重建
        bandTradOK = english ? atKey : Settings.shared.conv != 0   // 2026-12-03：不轉換時簡 / 繁圖標不出，位置照留
        // 念青倉頡：純字母編碼顯示成字根（hqi → 竹手戈）
        codeLabel.text = code.isEmpty ? nil : (!english && code.allSatisfy({ $0 >= "a" && $0 <= "z" }) ? NqCj.radicalString(code) : code)
        if !english, let red = codeRed, let a = Self.redCode(code, red: red, color: codeLabel.textColor ?? .label, font: codeLabel.font) { codeLabel.attributedText = a }
        codeLabel.isHidden = code.isEmpty || toolsOpen
        tools.isHidden = !toolsOpen
        // 造詞中一直顯示“結束造詞”；否則「青」按控制器的意思顯示 / 隱藏（build-18）
        recordButton.isHidden = toolsOpen || !recording
        scroll.isHidden = toolsOpen || cands.isEmpty
        expand.isHidden = toolsOpen || idle || (cands.isEmpty && code.isEmpty)   // build-60：打字 / 聯想時常駐（空碼也有 ✕）
        // 2026-12-06（用户）：「青」和右側 ✕ 至少一個一直顯示——✕ 不出的時候（回到初始狀態，如退格、英文、回車後）「青」就出來
        qing.isHidden = toolsOpen || recording || (!showQing && !expand.isHidden)
        pinQ.isHidden = !showPinQ
        pinSep.isHidden = !showPinQ
        if showPinQ {
            pinQ.set(word: english ? "@" : "？", hint: "", index: -1, theme: theme, first: false, user: false)
            pinQ.accessibilityLabel = english ? "輸入 @" : "問號"
        }

        let shown = min(cands.count, Self.barMax)
        while cells.count < shown {
            let c = CandCell()
            c.fontSize = Self.candSize; c.hintSize = Self.hintSize      // build-43：iPad 25 / 14
            c.onTap = { [weak self] i in self?.onSelect?(i) }
            c.onLong = { [weak self] i in self?.onLong?(i) }
            cells.append(c); scroll.addSubview(c)
        }
        for (i, c) in cells.enumerated() {
            c.isHidden = i >= shown
            if i < shown {
                c.set(word: cands[i].word, hint: cands[i].hint, index: i, theme: theme,
                      first: i == 0 && highlightFirst, user: cands[i].user, guess: cands[i].guess, adjacent: cands[i].adjacent)
            }
        }
        scroll.contentOffset = .zero
        setNeedsLayout()
    }

    /// 2026-12-05 鄰鍵矯正：編碼最後一串小寫字母顯示成字根，第 red 碼紅色（例：okhkn → 人大竹大弓，弓 紅）；前後的字（整句、「空碼」）照原樣。
    /// 找不到那一碼 = nil（照舊顯示）
    static func redCode(_ code: String, red: Int, color: UIColor, font: UIFont? = nil) -> NSAttributedString? {
        let ch = Array(code)
        func isL(_ c: Character) -> Bool { c >= "a" && c <= "z" }
        guard let end = ch.lastIndex(where: isL) else { return nil }
        var start = end
        while start > 0 && isL(ch[start - 1]) { start -= 1 }
        guard red >= 0, start + red <= end else { return nil }
        let out = NSMutableAttributedString()
        var base: [NSAttributedString.Key: Any] = [.foregroundColor: color]
        if let font { base[.font] = font }
        var redA = base; redA[.foregroundColor] = UIColor.systemRed
        out.append(NSAttributedString(string: String(ch[..<start]), attributes: base))
        for (i, c) in ch[start...end].enumerated() {
            let r = NqCj.radicalString(String(c))
            out.append(NSAttributedString(string: r, attributes: i == red ? redA : base))
        }
        out.append(NSAttributedString(string: String(ch[(end + 1)...]), attributes: base))
        return out
    }

    /// 候選字（iPhone 20pt / build-43 iPad 25pt）墨跡中線在本視圖裏的 y：候選行那塊內容區裏、候選格（整高）中字形實際的中線
    private func candInkY() -> CGFloat {
        let codeH = Self.isPad ? padUpperH : Self.phoneCodeTop  // build-43：iPad 候選行從上面一行下沿開始；build-44：iPhone 21
        let h = max(1, bounds.height - codeH)
        return codeH + InkMeter.labelInkMidY("中", font: .systemFont(ofSize: Self.candSize), height: h)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds
        deco.isHidden = true
        deco.frame = .zero
        // build-15：最上面一條（codeH 高）一直留給編碼，候選行在它下面（iPhone = build-41 原樣）。
        // build-43：iPad 最上面是上面一行（頂上 41：編碼 + 按鈕組，垂直居中），候選行貼底 44
        let pad = Self.isPad
        let codeH = pad ? padUpperH : Self.phoneCodeTop          // build-44：iPhone 編碼條上面空 6
        let contentH = b.height - codeH
        let inkY = candInkY()
        var left: CGFloat = 0
        if !recordButton.isHidden {
            recordButton.frame = CGRect(x: 6, y: codeH, width: 96, height: contentH)
            left = 6 + 96 + 2
        } else if !qing.isHidden {
            // 點擊範圍：候選欄內、編碼條以下，底下讓出 qingBottomInset 給第一排鍵
            let w: CGFloat = 40
            qing.frame = CGRect(x: 6, y: codeH, width: w, height: contentH - Self.qingBottomInset)
            qing.inkCenterY = inkY - codeH
            left = 6 + w + 2
        } else {
            left = 0                    // build-18：「青」隱藏時候選從最左邊開始，不留空位
        }
        if pad {
            layoutPadBand(width: b.width, upperH: codeH)
        } else {
            // 2026-11-28：右側日期 / 時間 / 表情按鈕（點擊高度取整條 0～21，不壓候選行）
            // 2026-12-07（用户，同五筆）：右下有 ✕ 時，表情不排到 ✕ 那一列（✕ 寬 44），免得點表情時誤點 ✕
            let xRight = expand.isHidden ? b.width - 6 : b.width - 44 - 4
            let el = layoutExtras(right: xRight, y: 0, height: Self.phoneCodeTop, minCode: 90)
            codeLabel.frame = CGRect(x: 10, y: Self.phoneTopPad + 1, width: max(0, min(b.width - 60, el - 14)), height: Self.codeBand - 1)
        }
        let ex: CGFloat = expand.isHidden ? 0 : 44
        // build-18：展開箭頭也只佔內容區，按墨跡中線放
        expand.frame = CGRect(x: b.width - 44, y: codeH, width: 44, height: contentH)
        if let img = expand.currentImage {
            let ink = InkMeter.imageInk(img)
            let dy = (inkY - codeH) - (contentH / 2 - img.size.height / 2 + ink.midY)
            expand.imageEdgeInsets = UIEdgeInsets(top: dy, left: 0, bottom: -dy, right: 0)
        }
        // 2026-12-06（用户：不轉換時簡繁圖標不出，中間空一格）：只排顯示着的按鈕，靠右擠緊
        let shownQuick = quickButtons.filter { !$0.isHidden }
        let qw: CGFloat = quick.isHidden ? 0 : Self.quickW * CGFloat(shownQuick.count) + 4
        // build-18（第 5 點）：右側圖標和候選字用同一塊內容區（編碼條以下），不再按整個候選欄居中
        quick.frame = CGRect(x: b.width - qw, y: codeH, width: qw, height: contentH)
        for (i, q) in shownQuick.enumerated() {
            q.frame = CGRect(x: CGFloat(i) * Self.quickW, y: 0, width: Self.quickW, height: contentH)
            q.inkCenterY = inkY - codeH
        }
        let pw: CGFloat = showPinQ ? (pad ? 48 : 40) : 0
        let rightEdge = b.width - max(ex, qw)
        if showPinQ {
            pinQ.frame = CGRect(x: rightEdge - pw, y: codeH, width: pw, height: contentH)
            pinSep.frame = CGRect(x: rightEdge - pw, y: codeH + contentH * 0.25, width: 1 / UIScreen.main.scale, height: contentH * 0.5)
        }
        scroll.frame = CGRect(x: left, y: codeH, width: max(0, rightEdge - pw - left), height: contentH)
        // iPhone：工具欄佔整個候選欄（build-41）；iPad：只佔候選行，上面一行照常顯示
        tools.frame = pad ? CGRect(x: 4, y: codeH, width: b.width - 8, height: contentH) : CGRect(x: 4, y: 0, width: b.width - 8, height: b.height)
        var x: CGFloat = left == 0 ? 4 : 0
        let minW: CGFloat = idle ? (pad ? 48 : 40) : 0
        // build-52（用户 2026-11-11）：重碼補詞的猜詞前不再空一格（build-18～51：iPhone 22pt / iPad 27pt）
        for c in cells where !c.isHidden {
            let w = max(minW, c.preferredWidth)
            c.frame = CGRect(x: x, y: 0, width: w, height: scroll.bounds.height)
            x += w
        }
        scroll.contentSize = CGSize(width: x, height: scroll.bounds.height)
        setCloseMode(!(expandAllowed && x > scroll.bounds.width + 0.5))
    }

    /// build-60：最右按鈕 ✕（回到沒打字）或 ⌄（只在英文連續打字母、補全一行放不下時）
    private func setCloseMode(_ close: Bool) {
        if close == closeMode && expand.currentImage != nil { return }
        closeMode = close
        expand.setImage(close ? UIImage(systemName: "xmark.circle", withConfiguration: Self.closeConfig) : UIImage(systemName: "chevron.down"), for: .normal)
        expand.accessibilityLabel = close ? "關閉，回到初始狀態" : "全部候選"
        setNeedsLayout()                // 換圖後按新圖的墨跡重新對中線（只在變了時，不會循環）
    }

    /// build-43：iPad 上面一行。編碼文字在左（至少留 codeReserveSample 寬，不壓），按鈕組右對齊：
    /// [上排快捷鍵（build-44 設定項，預設 表情 ？ ！ ： “” 、 ……）] 設定 短語 簡繁 [空] ◀ ▶ [空] 收起。
    /// 寬度不夠時從快捷鍵末尾依次去掉，再去 設定 短語 簡繁（預設時 = …… 、 “” ： ！ ？ 表情 設定 短語 簡繁）；
    /// 還不夠再去掉 ◀ ▶ 兩邊的空格；再不夠整組不顯示（只有很窄的浮動鍵盤才會）。
    /// 返回實際排進去的按鈕（左→右，診斷 / 說明用）
    @discardableResult
    private func layoutPadBand(width W: CGFloat, upperH: CGFloat) -> [BarIcon] {
        let iw = Self.bandItemW
        let font = codeLabel.font ?? .monospacedSystemFont(ofSize: Self.padCodeSize, weight: .medium)
        let reserve = ceil((Self.codeReserveSample as NSString).size(withAttributes: [.font: font]).width)
        let codeW = codeLabel.isHidden ? 0 : ceil(codeLabel.sizeThatFits(CGSize(width: 4000, height: upperH)).width)
        let avail = W - 10 - max(reserve, codeW) - 8
        // build-44：左邊 = 上排快捷鍵（設定項，各格寬 bandShortW）+ 設定 短語 簡繁；放不下時從快捷鍵末尾去掉，再去 設定 短語 簡繁
        var lefts: [(v: BarIcon, w: CGFloat)] = []
        for (i, v) in bandShortcuts.enumerated() { lefts.append((v: v, w: i < bandShortW.count ? bandShortW[i] : iw)) }
        for v in [bandSettings, bandPhrases, bandTrad] { lefts.append((v: v, w: iw)) }
        var gap = Self.bandGapW
        let atW: CGFloat = bandAtShown ? iw : 0       // 2026-12-13 中文 @（收起键盘左边）
        func groupW() -> CGFloat { lefts.reduce(0) { $0 + $1.w } + 3 * iw + atW + 2 * gap }
        for d in bandShortcuts.reversed() + [bandSettings, bandPhrases, bandTrad] where groupW() > avail {
            lefts.removeAll { $0.v === d }
        }
        if groupW() > avail { gap = 0 }
        let fits = groupW() <= avail
        let gw = fits ? groupW() : 0
        band.frame = CGRect(x: W - gw, y: 0, width: gw, height: upperH)
        let mid = upperH / 2
        var placed: [BarIcon] = []
        if fits {
            var x: CGFloat = 0
            func put(_ v: BarIcon, _ w: CGFloat) {
                v.frame = CGRect(x: x, y: 0, width: w, height: upperH)
                v.inkCenterY = mid
                placed.append(v); x += w
            }
            lefts.forEach { put($0.v, $0.w) }
            x += gap; put(bandLeft, iw); put(bandRight, iw); x += gap
            if bandAtShown { put(bandAt, iw) }
            put(bandHide, iw)
        }
        for v in bandAll { v.isHidden = !placed.contains { $0 === v } }
        for i in bandBlank where i < bandShortcuts.count { bandShortcuts[i].isHidden = true }   // build-44：英文狀態的 、：不顯示，位置照留
        if !bandTradOK { bandTrad.isHidden = true }      // 英文狀態在標點頁 / 符號面板：@ 不顯示，位置照留（別的按鈕不挪）
        // 編碼文字：左邊，和按鈕同一條中線（按小寫字母墨跡居中）
        let inkMid = InkMeter.labelInkMidY("abcd", font: font, height: upperH)
        // 2026-11-28：日期 / 時間 / 表情按鈕排在按鈕組左邊（右對齊），編碼文字讓出位置
        let el = layoutExtras(right: W - gw - 8, y: 0, height: upperH, minCode: reserve)
        codeLabel.frame = CGRect(x: 10, y: mid - inkMid, width: max(0, min(W - 10 - gw - 8, el - 18)), height: upperH)
        return placed
    }

    /// build-18：「青」標誌顯示時，它所在那一列靠近候選欄底邊的地方不響應（讓給第一排鍵）
    var qingDeadZone: CGRect {
        guard !qing.isHidden else { return .null }
        return CGRect(x: 0, y: qing.frame.maxY, width: qing.frame.maxX + 4, height: bounds.height - qing.frame.maxY)
    }

    @objc private func expandTapped() { if closeMode { onClose?() } else { onExpand?() } }

    // MARK: 2026-11-28 編碼條右側：日期 / 時間 / 表情（BarExtras.items 給的文字，左→右）
    /// 控制器每次 refresh 都調；內容沒變不重建。工具欄打開時不顯示
    func setExtras(_ items: [String]) {
        guard items != extraItems else { return }
        extraItems = items
        while extraButtons.count < items.count {
            let b = UIButton(type: .custom)
            b.titleLabel?.adjustsFontSizeToFitWidth = false
            b.addTarget(self, action: #selector(extraTapped(_:)), for: .touchUpInside)
            extraButtons.append(b); addSubview(b)
        }
        for (i, b) in extraButtons.enumerated() {
            b.isHidden = i >= items.count
            guard i < items.count else { continue }
            let t = items[i]
            b.tag = i
            b.setTitle(t, for: .normal)
            b.titleLabel?.font = Self.extraFont(emoji: Self.isEmojiItem(t))
            b.setTitleColor(theme.candFirst, for: .normal)
            b.accessibilityLabel = Self.isEmojiItem(t) ? t : "輸入 \(t)"
        }
        setNeedsLayout()
    }

    private static func isEmojiItem(_ t: String) -> Bool { !t.unicodeScalars.contains { $0.value < 0x2000 || ($0.value >= 0x4E00 && $0.value <= 0x9FFF) } }
    private static func extraFont(emoji: Bool) -> UIFont {
        let sz: CGFloat = isPad ? padCodeSize : 13
        return emoji ? .systemFont(ofSize: sz + 2) : .monospacedDigitSystemFont(ofSize: sz, weight: .medium)
    }

    @objc private func extraTapped(_ b: UIButton) {
        guard b.tag >= 0, b.tag < extraItems.count else { return }
        onExtra?(extraItems[b.tag])
    }

    /// 編碼條那一行右側排按鈕（右對齊，右邊界 right），回最左按鈕的 x（沒有按鈕 = right）。
    /// 左邊至少給編碼文字留 minCode 寬（從 10 起），放不下時從末尾（表情）去掉
    private func layoutExtras(right: CGFloat, y: CGFloat, height: CGFloat, minCode: CGFloat) -> CGFloat {
        let n = toolsOpen ? 0 : extraItems.count
        var ws: [CGFloat] = []
        for i in 0..<n {
            let b = extraButtons[i]
            let w = ceil((extraItems[i] as NSString).size(withAttributes: [.font: b.titleLabel?.font ?? Self.extraFont(emoji: false)]).width) + 12
            ws.append(w)
        }
        while !ws.isEmpty && right - ws.reduce(0, +) < 10 + minCode { ws.removeLast() }
        var x = right - ws.reduce(0, +)
        let left = x
        for (i, b) in extraButtons.enumerated() {
            b.isHidden = i >= ws.count
            if i < ws.count { b.frame = CGRect(x: x, y: y, width: ws[i], height: height); x += ws[i] }
        }
        return left
    }
}

extension UIScrollView {
    /// 2026-11-28（App Store 截圖發現）：iOS 26 起 UIScrollView 預設在四邊加「滾動邊緣效果」（模糊淡出，配合 Liquid Glass 系統欄）。
    /// 鍵盤擴展裏候選欄就在窗口頂邊，整排候選被模糊得看不清；鍵盤裏的滾動視圖一律關掉。iOS 15～18 沒有這個 API，不受影響。
    func nqNoEdgeEffect() {
        if #available(iOS 26.0, *) {
            topEdgeEffect.isHidden = true
            bottomEdgeEffect.isHidden = true
            leftEdgeEffect.isHidden = true
            rightEdgeEffect.isHidden = true
        }
    }
}
