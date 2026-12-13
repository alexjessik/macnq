import UIKit

/// 一个候选：字 + 编码提示
final class CandCell: UIControl {
    let word = UILabel()
    let hint = UILabel()
    var index = 0
    var onTap: ((Int) -> Void)?
    var onLong: ((Int) -> Void)?
    /// 2026-12-10 @键短语：长按的每一步（开始 / 移动 / 松手）都报，给候选栏右端的 @ 弹选择条用
    var onLongTrack: ((UILongPressGestureRecognizer) -> Void)?
    /// build-43：候选字 / 编码提示字号。候选栏在 iPad 上设 25 / 14（+1/4），iPhone 和全部候选面板仍 20 / 12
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
        hint.text = adjacent ? "邻" : (guess ? "猜" : h)
        word.alpha = guess ? 0.72 : 1
        index = i
        word.textColor = first ? theme.candFirst : theme.candText
        // 2026-12-13 彩色主题：第一个候选垫 candidateSelectedHighlight 底色（字仍是 candidateTextColor）；其它主题 nil = 不垫
        restBg = first ? (theme.candHighlight ?? .clear) : .clear
        if !isHighlighted { backgroundColor = restBg }
        hint.textColor = theme.hint
        hint.font = .systemFont(ofSize: hintSize)
        word.font = first ? .systemFont(ofSize: fontSize, weight: .semibold) : .systemFont(ofSize: fontSize)
        accessibilityLabel = w
        // 自造词下面一条小虚线，方便认出来（长按可删）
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
    /// 2026-12-13 没按着时的底色（彩色主题第一个候选的高亮，其它 = 透明）
    private var restBg: UIColor = .clear

    @objc private func tapped() { onTap?(index) }
    @objc private func longPressed(_ g: UILongPressGestureRecognizer) {
        onLongTrack?(g)
        if g.state == .began { onLong?(index) }
    }
}

/// 候选栏里的一项（五笔候选、拼音候选、联想词、常用字都一样显示）
struct Cand {
    var word: String
    var hint: String = ""
    var user = false
    /// build-15：空码猜出来的词（字色淡一点，后面一个小“猜”字）
    var guess = false
    /// build-34：联想靠后词表里的词（= Windows r19 联想靠后：国葬 尸解 在劫难逃 ……），拼联想列表时放到最后
    var demote = false
    /// 1.0.1 邻键纠错的词（四码空码时把按在键边缘的字母换成邻键、码表里真有的词），后面一个小“邻”字，排在“猜”前面
    var adjacent = false
}

/// build-18：按“实际渲染出来的墨迹”量位置（第 5 点：图标和候选字按字形视觉中线对齐，不只是 frame 居中）。
/// 做法：把要比的东西（候选字用的 UILabel、SF Symbol 图标）真的画到一张位图上，逐行找有墨迹（alpha > 0.15）的上下边，
/// 取中点。结果按字体 / 高度缓存，一个尺寸只画一次。
enum InkMeter {
    private static var labelCache: [String: CGFloat] = [:]
    /// build-47：图片墨迹缓存改用弱引用键（NSMapTable，按对象地址比）。原来按 ObjectIdentifier 记：图片释放后地址可能被新图片复用，
    /// 取到别的图片的框（键盘消失后释放界面、再出现重建时新建的图标更容易撞上），而且条目永远不删。现在图片一释放，它那条就失效。
    private static let imageCache = NSMapTable<UIImage, NSValue>(keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .strongMemory)

    /// 位图里有墨迹的范围（像素），没有墨迹 = nil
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
        // CGContext 的原点在左下：换成从上往下数
        return CGRect(x: minX, y: h - 1 - maxY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    /// 一个 UILabel（宽够、高 h、文字居中）画出来以后墨迹垂直中心离 label 顶边多少 pt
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
        // drawText(in:) = UILabel 自己画字的那一步（同样的垂直居中），不需要放进窗口
        let img = UIGraphicsImageRenderer(bounds: l.bounds, format: fmt).image { _ in l.drawText(in: l.bounds) }
        var v = h / 2
        if let cg = img.cgImage, let r = inkBounds(cg) { v = r.midY / 3 }
        labelCache[key] = v
        return v
    }

    /// 图片（SF Symbol 等）墨迹所在的矩形（pt，相对图片左上角）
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

/// build-18：候选栏上的一个小图标按钮（右侧常用功能、左上「青」）。图标 / 文字的位置由候选栏按墨迹中线算好后给出，
/// 按钮本身的点击范围就是它的 frame（不向外扩）。
final class BarIcon: UIControl {
    let imageView = UIImageView()
    let label = UILabel()
    /// 图标墨迹中心要放在这个 y（本视图坐标）
    var inkCenterY: CGFloat = 0 { didSet { setNeedsLayout() } }
    var onTap: (() -> Void)?
    /// 2026-12-10 @键短语：长按（英文状态的 @ 才开，见 atLongEnabled；其他时候和原来一样只有点按）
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

/// 键盘最上面一条：
/// - 打字时：编码（拼音时前面有“拼”）+ 候选
/// - 上屏后：联想词
/// - 没有联想：左边一个工具按钮（build-18：细线「青」标志）+ 最常用的 25 个字，最右边三个常用功能图标（常用语、简/繁、收起）
/// - 点工具按钮：常用语、造词、简繁、表情、设置、收起
/// build-18：
/// - 「青」标志在开始打字后隐藏、按回车发送 / 换行后才回来（showQing，控制器决定）；隐藏时候选从最左边开始排、不留空位。
///   标志的点击范围只在候选栏里、底下留 6pt 不响应，第一排键（Q）优先（另见 KeyboardViewController 的内容容器 hitTest）。
/// - 右侧图标、「青」、候选字共用编码条以下的同一块内容区，按渲染出来的字形墨迹中线对齐（InkMeter）。
/// - pinQ：上屏过“什么”以后，候选 / 联想栏最右端固定一个「？」，点了输入 ？（控制器管什么时候出现 / 消失）。
/// - 重码补词 / 无重码猜词：猜词紧接重码排（build-52 起不再空一格），猜词后面带小“猜”。
final class CandidateBar: UIView {
    var onSelect: ((Int) -> Void)?
    var onLong: ((Int) -> Void)?
    var onExpand: (() -> Void)?
    /// build-60（用户 2026-11-22）：候选栏最右常驻 ✕：打编码 / 拼音 / 联想 / 英文补全时都有，点了清掉正在打的、回到没打字的样子
    /// （常用字 + 常用语 / 简繁 / 收起键盘）。只有英文连续打字母、补全多到一行放不下时才换成 ⌄ 展开全部（中文不用 ⌄，左右滑看其余）
    var onClose: (() -> Void)?
    private var expandAllowed = false
    private var closeMode = true
    /// build-65（用户 2026-11-29）：编码行右边的「附加项」：打 日期 / 时间 时显示当前日期 / 时间，候选词有表情时列出表情；点了上屏
    var onExtra: ((String) -> Void)?
    private let extrasView = UIView()
    private var extraButtons: [UIButton] = []
    func setExtras(_ items: [String]) {
        if extraButtons.compactMap({ $0.currentTitle }) == items { return }
        extraButtons.forEach { $0.removeFromSuperview() }
        extraButtons = items.map { t in
            let b = UIButton(type: .system)
            b.setTitle(t, for: .normal)
            let emoji = !t.contains(where: { $0.isNumber })       // 日期 / 时间带数字，其余是表情
            b.titleLabel?.font = .systemFont(ofSize: emoji ? (Self.isPad ? 22 : 17) : (Self.isPad ? 16 : 13), weight: .medium)
            b.setTitleColor(theme.candFirst, for: .normal)
            b.accessibilityLabel = "上屏 " + t
            b.addAction(UIAction { [weak self] _ in self?.onExtra?(t) }, for: .touchUpInside)
            extrasView.addSubview(b)
            return b
        }
        setNeedsLayout()
    }
    /// 放附加项：右边界 right，竖直范围 y..y+h；返回占用宽度（0 = 没有）
    private func layoutExtras(right: CGFloat, y: CGFloat, h: CGFloat, maxW: CGFloat) -> CGFloat {
        extrasView.isHidden = extraButtons.isEmpty || codeLabel.isHidden
        guard !extrasView.isHidden else { return 0 }
        var x: CGFloat = 0
        for b in extraButtons {
            let w = ceil(b.sizeThatFits(CGSize(width: 400, height: h)).width) + 12
            if x + w > maxW { b.isHidden = true; continue }
            b.isHidden = false
            b.frame = CGRect(x: x, y: 0, width: w, height: h); x += w
        }
        extrasView.frame = CGRect(x: right - x, y: y, width: x, height: h)
        bringSubviewToFront(extrasView)
        return x
    }
    private var clipToolButton = UIButton(type: .system)
    /// build-71：工具栏里的剪贴板按钮显示 / 隐藏
    func setClipVisible(_ on: Bool) { if clipToolButton.isHidden == on { clipToolButton.isHidden = !on } }
    /// 2026-12-10：无痕模式时工具栏「无痕」按钮实心、红色（空格键上另有「无痕」字样）
    func setIncognito(_ on: Bool) {
        guard incognitoOn != on else { return }
        incognitoOn = on
        incognitoButton.setImage(UIImage(systemName: on ? "eye.slash.fill" : "eye.slash", withConfiguration: Self.iconConfig("incognito")), for: .normal)
        incognitoButton.tintColor = on ? .systemRed : nil
        incognitoButton.accessibilityLabel = on ? "无痕模式：开，点按关闭" : "无痕模式：关，点按打开"
    }
    private var incognitoOn = false
    private var incognitoButton = UIButton(type: .system)
    /// 2026-12-10 @键短语：英文候选栏右端 @ 长按（手势、@ 在候选栏里的位置）
    var onAtLong: ((UILongPressGestureRecognizer, CGRect) -> Void)?
    var onTool: ((String) -> Void)?       // "record" "trad" "phrases" "emoji" "settings" "hide" "tools" "back" "pinq"

    private let deco = DecoView()
    private let codeLabel = UILabel()
    /// 2026-12-06 邻键矫正：编码栏里第几码（编码最后一串小写字母里，0 起）显示红色 = 用户按偏的那一码；nil = 不标。控制器在 show 之前设
    var codeRed: Int?
    private let scroll = UIScrollView()
    private let expand = UIButton(type: .system)
    private let tools = UIStackView()
    private let qing = BarIcon()
    private let recordButton = UIButton(type: .system)
    private let tradButton = UIButton(type: .system)
    /// build-13：空闲时候选栏最右边的常用功能图标（从左到右：常用语、简/繁、收起键盘）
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
    /// build-42 / build-43（用户 2026-11-01）：iPad 上面一行（候选栏顶上 41，候选行以上）= 左边编码文字 + 右边一组按钮（右对齐），
    /// 打字 / 不打字完全一样，◀ ▶ 永远不挪位置。左→右：表情、？、！、：、“”、设置、短语、简繁、[空一格] ◀ ▶ [空一格] 收起键盘。
    /// 不压编码文字：放不下时依次去掉 “”、：、！、？、表情、设置、短语、简繁（都在 ◀ 左边，去掉也不动 ◀ ▶ 收起）。
    /// build-43：iPhone 没有这一行（太小难按），候选栏恢复 build-41 原样。
    /// build-44（用户 2026-11-01 21:31–21:35）：左边那组「上排快捷键」改为设置项（PadBandStore，默认 表情 ？ ！ ： “” 、 ……），
    /// 每格按 PadBand 的一项建（bandShortcuts，tag "band<序号>"）；英文状态标点换半角、、 不显示（位置留着）。
    /// 放不下时先从这组末尾去掉，再去 设置 短语 简繁；◀ ▶ 两边的空格、收起的位置不变。
    private let band = UIView()
    private var bandSettings = BarIcon(), bandPhrases = BarIcon(), bandTrad = BarIcon(), bandHide = BarIcon()
    private var bandShortcuts: [BarIcon] = []
    /// 每格宽（中文、英文两种样子取宽的那个，中英切换时按钮不挪）
    private var bandShortW: [CGFloat] = []
    /// 英文状态不显示的格（、）：位置照留
    private var bandBlank = Set<Int>()
    private var bandSig = ""
    private let bandLeft = BarIcon(), bandRight = BarIcon()
    private var bandAll: [BarIcon] { bandShortcuts + [bandSettings, bandPhrases, bandTrad, bandLeft, bandRight, bandAt, bandHide] }
    private var bandTradOK = true                // 英文状态在标点页 / 符号面板上（已有 @）：@ 不显示，位置照留
    private var cursorTimer: Timer?
    private var cursorDir = 0
    private var cursorTicks = 0
    /// 按住 ◀ / ▶ 期间
    private(set) var cursorHolding = false
    /// ◀ ▶：(步数, 是不是按下的第一下)。第一下由控制器先上屏正在打的编码
    var onCursor: ((Int, Bool) -> Void)?
    /// build-18：固定在最右边的「？」
    private let pinQ = CandCell()
    /// build-28：英文状态（右上角是 @ 而不是简 / 繁）
    private var english = false
    private let pinSep = UIView()
    private var cells: [CandCell] = []
    private var theme: Theme = .classic
    private var recording = false
    private var idle = false
    private var toolsOpen = false
    private var showQing = true
    private var showPinQ = false

    /// build-15：编码条的高度（候选栏最上面，一直留着）
    static let codeBand: CGFloat = 15
    /// build-44（用户 2026-11-01 21:39）：iPhone 候选栏 46 → 52，多出的 6 放在编码条上面（编码提示不再贴上边线）；
    /// 候选行（编码条以下）高度不变 = 31。只是 iPhone 编码条往下挪 6，其它都按 codeTop 算
    static let phoneTopPad: CGFloat = 6
    /// iPhone 候选行顶边 = 6 + 15 = 21（build-43 是 15）
    static var phoneCodeTop: CGFloat { phoneTopPad + codeBand }
    /// build-18：「青」标志的点击范围底下让出多少给第一排键
    static let qingBottomInset: CGFloat = 6

    /// build-42：候选栏顶上那一段的高度（控制器按 KeyboardGeometry.barInset 给：build-43 iPad 41 = 85 − 候选行 44，iPhone 0）。
    /// iPad：这一段是上面一行（编码 + 按钮组，垂直居中）；候选行、「青」、工具栏贴底排在下面 44。
    var topInset: CGFloat = 0 { didSet { if topInset != oldValue { setNeedsLayout() } } }
    /// build-43：iPad 上面一行的高度（候选行顶边）
    private var padUpperH: CGFloat {
        let h = topInset > 0 ? topInset : bounds.height - KeyboardGeometry.padCandRow
        return min(max(0, h), max(0, bounds.height - 20))
    }
    static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    /// build-43：候选栏里候选字 / 编码提示字号（iPad 放大 1/4）
    static var candSize: CGFloat { isPad ? 25 : 20 }
    static var hintSize: CGFloat { isPad ? 14 : 12 }

    /// 候选栏里最多放几个，其余的点右边的箭头看
    static let barMax = 40

    override init(frame: CGRect) {
        super.init(frame: frame)
        codeLabel.font = .monospacedSystemFont(ofSize: Self.isPad ? Self.padCodeSize : 13, weight: .medium)   // build-43：iPad 编码字放大
        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        addSubview(deco); addSubview(codeLabel); addSubview(extrasView); addSubview(scroll); addSubview(expand); addSubview(tools)
        addSubview(qing); addSubview(recordButton); addSubview(quick); addSubview(pinSep); addSubview(pinQ)
        expand.setImage(UIImage(systemName: "xmark.circle", withConfiguration: Self.closeConfig), for: .normal)
        expand.accessibilityLabel = "关闭，回到初始状态"
        expand.addTarget(self, action: #selector(expandTapped), for: .touchUpInside)
        qing.imageView.image = Self.qingMark(color: Self.logoBlue)
        qing.accessibilityLabel = "工具"
        qing.onTap = { [weak self] in self?.onTool?("tools") }
        recordButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        recordButton.setTitle("● 结束造词", for: .normal)
        recordButton.tintColor = .systemRed
        recordButton.addAction(UIAction { [weak self] _ in self?.onTool?("record") }, for: .touchUpInside)
        pinQ.onTap = { [weak self] _ in self?.onTool?(self?.english == true ? "at" : "pinq") }
        // 2026-12-10 @键短语：英文状态候选栏右端的 @ 长按（控制器按设置：1 个直接上屏、多个弹选择条）；「？」不管
        pinQ.onLongTrack = { [weak self] g in
            guard let self, self.english else { return }
            self.onAtLong?(g, self.pinQ.frame)
        }
        // 空闲时右上角的 @（iPhone quickTrad / iPad 上面一行 bandTrad）：同上；中文状态（简 / 繁）不开长按
        for icon in [quickTrad, bandTrad] {
            icon.onLongTrack = { [weak self, weak icon] g in
                guard let self, let icon, self.english else { return }
                self.onAtLong?(g, icon.convert(icon.bounds, to: self))
            }
        }
        pinQ.accessibilityLabel = "问号"
        pinQ.fontSize = Self.candSize; pinQ.hintSize = Self.hintSize

        // build-71：剪贴板记录（开了「剪贴板记录」且有完全访问才显示，setClipVisible）
        clipToolButton = btn(nil, "doc.on.clipboard", "clip")
        clipToolButton.isHidden = true
        incognitoButton = btn(nil, "eye.slash", "incognito")       // 2026-12-10 无痕模式
        incognitoButton.accessibilityLabel = "无痕模式：关，点按打开"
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
        // build-43：工具栏里的 简/繁 也用「简 / 繁」双字图标（同候选栏右侧那个），不再是一个字
        tradButton.addAction(UIAction { [weak self] _ in self?.onTool?("trad") }, for: .touchUpInside)
        tradButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 34).isActive = true
        // build-13：去掉 ◁ ▷；常用语移到“造词”前面；设置换成更小更细的齿轮
        // 念青拼音（2026-12-11）：不放「造词」——那是五笔按码表取码规则造词（念青拼音没有五笔码表）；拼音的自造词靠分段选完自动记。
        // 同一天（用户定）：这个位置换成「加词」——键盘里手动加词（读音可改、自定编码，打编码时排第一）
        let recordTool: UIButton? = NqApp.pinyinOnly ? btn("加词", nil, "addword") : btn("造词", nil, "record")
        for b in [btn(nil, "chevron.left", "back"), btn(nil, "text.bubble", "phrases"), clipToolButton, recordTool, tradButton, incognitoButton,
                  btn("😊", nil, "emoji"),
                  btn(nil, "gearshape", "settings"), btn(nil, "keyboard.chevron.compact.down", "hide")].compactMap({ $0 }) {
            tools.addArrangedSubview(b)
        }

        // build-13：空闲态右侧图标（build-18：BarIcon，按墨迹中线和候选字对齐）
        quickTrad.label.font = .systemFont(ofSize: 16)
        quickTrad.onTap = { [weak self] in self?.onTool?(self?.english == true ? "at" : "trad") }   // build-28：英文状态这里是 @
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
            icon.accessibilityLabel = "输入 @，长按选邮箱"
            icon.onTap = { [weak self] in self?.onTool?("zhat") }
            icon.atLongEnabled = true
            icon.onLongTrack = { [weak self, weak icon] g in
                guard let self, let icon else { return }
                self.onZhAtLong?(g, icon.convert(icon.bounds, to: self))
            }
        }
        quickButtons = [qbtn("text.bubble", "phrases", "常用语"), quickTrad, quickAt, qbtn("keyboard.chevron.compact.down", "hide", "收起键盘")]
        quickButtons.forEach { quick.addSubview($0) }

        // build-42 / 43：iPad 上面一行的按钮组（iPhone 不加）
        if Self.isPad { addSubview(band) }
        func bicon(_ sym: String, _ tag: String, _ name: String) -> BarIcon {
            let b = BarIcon()
            b.imageView.image = UIImage(systemName: sym, withConfiguration: Self.bandConfig)?.withRenderingMode(.alwaysTemplate)
            b.onTap = { [weak self] in self?.onTool?(tag) }
            b.accessibilityLabel = name
            return b
        }
        bandSettings = bicon("gearshape", "settings", "设置")
        bandPhrases = bicon("text.bubble", "phrases", "常用语")
        bandHide = bicon("keyboard.chevron.compact.down", "hide", "收起键盘")
        bandTrad.onTap = { [weak self] in self?.onTool?(self?.english == true ? "at" : "trad") }
        bandTrad.label.font = .systemFont(ofSize: Self.bandIcon + 2)
        for (b, sym, name, dir) in [(bandLeft, "chevron.left", "光标左移", -1), (bandRight, "chevron.right", "光标右移", 1)] {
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

    /// build-44：按 PadBandStore 和中 / 英状态重建左边那组（内容没变就不动）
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
                b.accessibilityLabel = "输入 " + show
            }
            b.tintColor = theme.keyText
            b.label.textColor = theme.keyText
            bandShortcuts.append(b); bandShortW.append(w)
            band.addSubview(b)
        }
        setNeedsLayout()
    }
    /// 一两个字的标点 / 汉字 22pt（同 build-43 的全角标点），更长的英文字词 18pt
    private static func bandTextSize(_ t: String) -> CGFloat { t.count <= 2 ? bandPunctSize : 18 }

    /// build-43：iPad 上面一行的尺寸（build-42 图标 15pt、编码 13pt → 放大）：图标 20pt、全角标点 22pt、简繁图标 25pt 见方、
    /// 编码 18pt 等宽；每个按钮宽 44（点按区 = 上面一行整高 41）；◀ ▶ 左右各空一格（一个按钮宽 44）防误碰
    private static let bandIcon: CGFloat = 20
    /// 候选栏右侧关闭键：小圆圈细叉（仿百度，用户 2026-11-22 嫌原来过大过显眼）
    private static let closeConfig = UIImage.SymbolConfiguration(pointSize: 15, weight: .ultraLight)
    private static let bandPunctSize: CGFloat = 22
    private static let bandTradSide: CGFloat = 25
    static let padCodeSize: CGFloat = 18
    private static var bandConfig: UIImage.SymbolConfiguration { UIImage.SymbolConfiguration(pointSize: bandIcon, weight: .regular) }
    private static let bandItemW: CGFloat = 44
    private static let bandGapW: CGFloat = 44
    /// 编码文字至少留这么宽（不打字也按它算，按钮组不随打字 / 不打字变；更长的编码——拼音——才再去掉按钮）
    private static let codeReserveSample = "wwww  空码"

    // build-42：◀ ▶ 按下就挪一格，按住 0.45 秒后每 0.08 秒一格（同退格连删的节奏），松开 / 取消停
    private func cursorDown(_ dir: Int) {
        cursorTimer?.invalidate()
        cursorDir = dir; cursorTicks = 0
        cursorHolding = true
        onCursor?(dir, true)
        cursorTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.cursorTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.cursorTicks += 1
                if self.cursorTicks > 600 { self.cursorUp(); return }      // 保险：最多连挪约 48 秒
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

    /// 工具栏图标统一大小；设置齿轮小一号、细一点（build-13：用户嫌原来的太大）
    private static func iconConfig(_ tag: String) -> UIImage.SymbolConfiguration {
        tag == "settings" ? UIImage.SymbolConfiguration(pointSize: 14, weight: .light)
                          : UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)
    }

    /// build-51：左上角工具按钮的标志 = 新 App 图标里的行书「青」（2026-11-11 用户定，不要太显眼）。
    /// 以前（build-19～50）是旧图标的 12×15 点阵青、纯蓝 #0000FF；旧图存 docs/icon-1024_像素青_原版.png。
    /// 字形 = 图标 icon-1024.png 里青字的墨迹（只取墨迹框，不留白），存成 60×72 像素灰度透明 PNG（下面 base64），
    /// 显示高 18pt（宽 15pt），按颜色上色。颜色 = 图标的靛蓝 #1A3AC8；经典深色主题换成同色相提亮的 #6F86FF。
    /// 图片大小 = 墨迹框本身，BarIcon 按墨迹居中 = 按字形居中，和右边三个图标、候选字同一条中线。
    static let qingPNG = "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"
    static let logoBlue = UIColor(red: 0x1A / 255.0, green: 0x3A / 255.0, blue: 0xC8 / 255.0, alpha: 1)
    /// 画好的图按颜色缓存（InkMeter 按图片对象缓存墨迹框，图片要一直留着，不能每次重画新对象）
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
        if t.variantDark != nil { return t.keyText }      // 2026-12-13 彩色主题：「青」也跟主题的中性图标色（functionIconColor），不用品牌蓝
        if Settings.shared.skin == 0 && t.background == Theme.classicDark.background {
            return UIColor(red: 0x6F / 255.0, green: 0x86 / 255.0, blue: 1, alpha: 1)
        }
        return logoBlue
    }

    /// build-43：上面一行的全角标点按钮（？！：“”）画成图片（模板色，跟主题），BarIcon 按墨迹上下左右居中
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

    /// build-19（用户 2026-10-21）：右侧「简 / 繁」按钮——一个 21pt 方框里同时放「简」「繁」两个字：
    /// 「简」在左上、「繁」在右下（斜着错开一点，两个字都完整可认）。现在用的那个粗体 + 强调色，另一个细体、淡的次要色。
    /// 尺寸和其它 17pt 工具图标一样（21×21pt），按墨迹中线和另外两个图标、候选字对齐（BarIcon 处理）。
    static func tradMark(trad: Bool, theme t: Theme, side: CGFloat = 21) -> UIImage {
        let key = "t|\(trad)|\(t.accent)|\(t.keyText)|\(side)"
        if let img = markCache[key] { return img }
        let img = drawTrad(trad: trad, theme: t, side: side)
        markCache[key] = img
        return img
    }
    private static func drawTrad(trad: Bool, theme t: Theme, side: CGFloat) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.opaque = false
        let on = t.accent
        let off = t.keyText.withAlphaComponent(0.38)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: fmt).image { _ in
            func draw(_ ch: String, bold: Bool, color: UIColor, center: CGPoint) {
                let f = UIFont.systemFont(ofSize: 12.5 * side / 21, weight: bold ? .bold : .regular)   // build-43：随大小缩放（21 时同原来）
                let a = NSAttributedString(string: ch, attributes: [.font: f, .foregroundColor: color])
                let ink = a.boundingRect(with: CGSize(width: 50, height: 50), options: [.usesLineFragmentOrigin, .usesDeviceMetrics], context: nil)
                let r = ink.width > 1 ? ink : a.boundingRect(with: CGSize(width: 50, height: 50), options: [.usesLineFragmentOrigin], context: nil)
                a.draw(at: CGPoint(x: center.x - r.midX, y: center.y - r.midY))
            }
            // 先画不显眼的那个，再画选中的（重叠的一点点由选中的盖住）
            let pJian = CGPoint(x: side * 0.32, y: side * 0.33), pFan = CGPoint(x: side * 0.68, y: side * 0.67)
            if trad {
                draw("简", bold: false, color: off, center: pJian); draw("繁", bold: true, color: on, center: pFan)
            } else {
                draw("繁", bold: false, color: off, center: pFan); draw("简", bold: true, color: on, center: pJian)
            }
        }.withRenderingMode(.alwaysOriginal)
    }

    /// build-18：次要文字色。经典主题用系统 secondaryLabel（按键盘深浅色解析），其它主题用按键文字色 60%
    static func secondaryColor(_ t: Theme) -> UIColor {
        if Settings.shared.skin == 0 {
            let dark = t.background == Theme.classicDark.background
            return UIColor.secondaryLabel.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
        }
        return t.keyText.withAlphaComponent(0.6)
    }

    /// 1.0.1 皮肤：候选栏背景图（铺满，垫在最底层；「青」和候选字照主题上色）。nil = 原来的样子，不建视图
    private var skinBgView: UIImageView?
    /// build-74：iOS 27 顶部圆角——只裁候选栏的皮肤底图（单独的 UIImageView），候选栏本身不裁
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
        codeLabel.textColor = t.codeText ?? t.candFirst       // 2026-12-13 彩色主题：编码用 codeTextColor
        extraButtons.forEach { $0.setTitleColor(t.candFirst, for: .normal) }
        expand.tintColor = t.keyText.withAlphaComponent(0.55)   // 关闭键淡一点（仿百度）
        tools.arrangedSubviews.forEach { $0.tintColor = t.keyText }
        quickButtons.forEach { $0.tintColor = t.keyText; $0.label.textColor = t.keyText }
        bandAll.forEach { $0.tintColor = t.keyText; $0.label.textColor = t.keyText }
        qing.imageView.image = Self.qingMark(color: Self.qingColor(t))     // build-19：图标原色，不跟主题
        if !english {
            quickTrad.imageView.image = Self.tradMark(trad: Settings.shared.trad, theme: t)
            bandTrad.imageView.image = Self.tradMark(trad: Settings.shared.trad, theme: t, side: Self.bandTradSide)
        }
        tradButton.setImage(Self.tradMark(trad: Settings.shared.trad, theme: t), for: .normal)   // build-43
        pinSep.backgroundColor = t.hint.withAlphaComponent(0.35)
        deco.kind = t.decoKind
        deco.color = t.deco
    }

    /// 重画。code 为空表示没在打字；idle 表示显示的是常用字（没有联想）
    func show(cands: [Cand], code: String, highlightFirst: Bool, idle: Bool, recording: Bool, toolsOpen: Bool,
              showQing: Bool = true, pinQuestion: Bool = false, english: Bool = false, atKey: Bool = true, enTyping: Bool = false) {
        self.english = english
        expandAllowed = english && enTyping
        self.recording = recording
        self.idle = idle
        self.toolsOpen = toolsOpen
        self.showQing = showQing
        // build-28：英文状态右上角固定一个 @（没候选时在右侧图标里代替简 / 繁，有候选时固定在最右端）
        // build-29（用户 2026-10-24）：标点页 / 符号面板上已有 @，右上角不再放（atKey = false）
        self.showPinQ = (english ? (!idle && atKey) : pinQuestion) && !toolsOpen
        // build-43：工具栏 简/繁 = 同款双字图标（原图颜色，不被按钮着色）
        tradButton.setTitle(nil, for: .normal)
        tradButton.setImage(Self.tradMark(trad: Settings.shared.trad, theme: theme), for: .normal)
        tradButton.accessibilityLabel = Settings.shared.trad ? "繁体，点按切换简体" : "简体，点按切换繁体"
        if english {                                // build-28（用户 2026-10-24）：英文键盘不需要简 / 繁，这个位置放 @
            quickTrad.imageView.image = nil
            quickTrad.label.text = "@"
            quickTrad.label.font = .systemFont(ofSize: 19)
            quickTrad.accessibilityLabel = "输入 @"
        } else {
            quickTrad.label.text = nil                  // build-19：改为「简 / 繁」双字图标
            quickTrad.imageView.image = Self.tradMark(trad: Settings.shared.trad, theme: theme)
            quickTrad.accessibilityLabel = Settings.shared.trad ? "繁体，点按切换简体" : "简体，点按切换繁体"
        }
        quickTrad.setNeedsLayout()
        if english {
            bandTrad.imageView.image = nil
            bandTrad.label.text = "@"
            bandTrad.accessibilityLabel = "输入 @"
        } else {
            bandTrad.label.text = nil
            bandTrad.imageView.image = Self.tradMark(trad: Settings.shared.trad, theme: theme, side: Self.bandTradSide)
            bandTrad.accessibilityLabel = quickTrad.accessibilityLabel
        }
        bandTrad.setNeedsLayout()
        quickTrad.atLongEnabled = english       // 2026-12-10 @键短语：只有 @ 时才有长按
        bandTrad.atLongEnabled = english
        // build-13：没在打字、没有候选 / 联想（显示的是常用字或什么都没有）时，右边出常用功能图标
        // build-43：iPad 候选行不再放这三个（全在上面一行）；iPhone 同 build-41
        quick.isHidden = Self.isPad || toolsOpen || !code.isEmpty || !idle
        quickTrad.isHidden = english && !atKey
        quickAt.isHidden = english              // 2026-12-13：中文 @ 只在中文；打字时整个 quick 都藏（宽度让给候选）
        bandAtShown = !english && code.isEmpty  // iPad：没打编码时才显示（打字时不占位）
        // build-43：iPad 上面一行一直显示、内容不随状态变（工具栏打开时也在，工具栏只占候选行）；iPhone 没有
        band.isHidden = !Self.isPad
        if Self.isPad { rebuildBandShortcuts() }        // build-44：设置改了 / 中英切换了才重建
        bandTradOK = !(english && !atKey)
        codeLabel.text = code.isEmpty ? nil : code
        if !english, let red = codeRed, let a = Self.redCode(code, red: red, color: codeLabel.textColor ?? .label, font: codeLabel.font) { codeLabel.attributedText = a }
        codeLabel.isHidden = code.isEmpty || toolsOpen
        tools.isHidden = !toolsOpen
        // 造词中一直显示“结束造词”；否则「青」按控制器的意思显示 / 隐藏（build-18）
        recordButton.isHidden = toolsOpen || !recording
        scroll.isHidden = toolsOpen || cands.isEmpty
        expand.isHidden = toolsOpen || idle || (cands.isEmpty && code.isEmpty)   // build-60：打字 / 联想时常驻（空码也有 ✕）
        // 2026-12-06（用户）：「青」和右侧 ✕ 至少一个一直显示——✕ 不出的时候（回到初始状态，如退格、英文、回车后）「青」就出来
        qing.isHidden = toolsOpen || recording || (!showQing && !expand.isHidden)
        pinQ.isHidden = !showPinQ
        pinSep.isHidden = !showPinQ
        if showPinQ {
            pinQ.set(word: english ? "@" : "？", hint: "", index: -1, theme: theme, first: false, user: false)
            pinQ.accessibilityLabel = english ? "输入 @" : "问号"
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

    /// 2026-12-06 邻键矫正：编码最后一串小写字母里第 red 码显示红色（例：tgph  空码，h 红）；前后的字（「空码」等）照原样。
    /// 找不到那一码 = nil（照旧显示）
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
        out.append(NSAttributedString(string: String(ch[..<(start + red)]), attributes: base))
        out.append(NSAttributedString(string: String(ch[start + red]), attributes: redA))
        out.append(NSAttributedString(string: String(ch[(start + red + 1)...]), attributes: base))
        return out
    }

    /// 候选字（iPhone 20pt / build-43 iPad 25pt）墨迹中线在本视图里的 y：候选行那块内容区里、候选格（整高）中字形实际的中线
    private func candInkY() -> CGFloat {
        let codeH = Self.isPad ? padUpperH : Self.phoneCodeTop  // build-43：iPad 候选行从上面一行下沿开始；build-44：iPhone 21
        let h = max(1, bounds.height - codeH)
        return codeH + InkMeter.labelInkMidY("中", font: .systemFont(ofSize: Self.candSize), height: h)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds
        deco.isHidden = true
        deco.frame = .zero
        // build-15：最上面一条（codeH 高）一直留给编码，候选行在它下面（iPhone = build-41 原样）。
        // build-43：iPad 最上面是上面一行（顶上 41：编码 + 按钮组，垂直居中），候选行贴底 44
        let pad = Self.isPad
        let codeH = pad ? padUpperH : Self.phoneCodeTop          // build-44：iPhone 编码条上面空 6
        let contentH = b.height - codeH
        let inkY = candInkY()
        var left: CGFloat = 0
        if !recordButton.isHidden {
            recordButton.frame = CGRect(x: 6, y: codeH, width: 96, height: contentH)
            left = 6 + 96 + 2
        } else if !qing.isHidden {
            // 点击范围：候选栏内、编码条以下，底下让出 qingBottomInset 给第一排键
            let w: CGFloat = 40
            qing.frame = CGRect(x: 6, y: codeH, width: w, height: contentH - Self.qingBottomInset)
            qing.inkCenterY = inkY - codeH
            left = 6 + w + 2
        } else {
            left = 0                    // build-18：「青」隐藏时候选从最左边开始，不留空位
        }
        if pad {
            layoutPadBand(width: b.width, upperH: codeH)
        } else {
            // 2026-12-07（用户）：右下有 ✕ 时，表情不排到 ✕ 那一列（✕ 宽 44），免得点表情时误点 ✕
            let xRight = expand.isHidden ? b.width - 8 : b.width - 44 - 4
            let xw = layoutExtras(right: xRight, y: 0, h: Self.phoneCodeTop, maxW: b.width * 0.6)
            codeLabel.frame = CGRect(x: 10, y: Self.phoneTopPad + 1, width: max(0, b.width - 60), height: Self.codeBand - 1)
            if xw > 0 { codeLabel.frame.size.width = max(0, b.width - 60 - xw) }
        }
        let ex: CGFloat = expand.isHidden ? 0 : 44
        // build-18：展开箭头也只占内容区，按墨迹中线放
        expand.frame = CGRect(x: b.width - 44, y: codeH, width: 44, height: contentH)
        if let img = expand.currentImage {
            let ink = InkMeter.imageInk(img)
            let dy = (inkY - codeH) - (contentH / 2 - img.size.height / 2 + ink.midY)
            expand.imageEdgeInsets = UIEdgeInsets(top: dy, left: 0, bottom: -dy, right: 0)
        }
        let qs = quickButtons.filter { $0 !== quickAt || !quickAt.isHidden }      // 2026-12-13：英文状态不排中文 @ 那格
        let qw: CGFloat = quick.isHidden ? 0 : Self.quickW * CGFloat(qs.count) + 4
        // build-18（第 5 点）：右侧图标和候选字用同一块内容区（编码条以下），不再按整个候选栏居中
        quick.frame = CGRect(x: b.width - qw, y: codeH, width: qw, height: contentH)
        for (i, q) in qs.enumerated() {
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
        // iPhone：工具栏占整个候选栏（build-41）；iPad：只占候选行，上面一行照常显示
        tools.frame = pad ? CGRect(x: 4, y: codeH, width: b.width - 8, height: contentH) : CGRect(x: 4, y: 0, width: b.width - 8, height: b.height)
        var x: CGFloat = left == 0 ? 4 : 0
        let minW: CGFloat = idle ? (pad ? 48 : 40) : 0
        // build-52（用户 2026-11-11）：重码补词的猜词前不再空一格（build-18～51：iPhone 22pt / iPad 27pt）
        for c in cells where !c.isHidden {
            let w = max(minW, c.preferredWidth)
            c.frame = CGRect(x: x, y: 0, width: w, height: scroll.bounds.height)
            x += w
        }
        scroll.contentSize = CGSize(width: x, height: scroll.bounds.height)
        setCloseMode(!(expandAllowed && x > scroll.bounds.width + 0.5))
    }

    /// build-60：最右按钮 ✕（回到没打字）或 ⌄（只在英文连续打字母、补全一行放不下时）
    private func setCloseMode(_ close: Bool) {
        if close == closeMode && expand.currentImage != nil { return }
        closeMode = close
        expand.setImage(close ? UIImage(systemName: "xmark.circle", withConfiguration: Self.closeConfig) : UIImage(systemName: "chevron.down"), for: .normal)
        expand.accessibilityLabel = close ? "关闭，回到初始状态" : "全部候选"
        setNeedsLayout()                // 换图后按新图的墨迹重新对中线（只在变了时，不会循环）
    }

    /// build-43：iPad 上面一行。编码文字在左（至少留 codeReserveSample 宽，不压），按钮组右对齐：
    /// [上排快捷键（build-44 设置项，默认 表情 ？ ！ ： “” 、 ……）] 设置 短语 简繁 [空] ◀ ▶ [空] 收起。
    /// 宽度不够时从快捷键末尾依次去掉，再去 设置 短语 简繁（默认时 = …… 、 “” ： ！ ？ 表情 设置 短语 简繁）；
    /// 还不够再去掉 ◀ ▶ 两边的空格；再不够整组不显示（只有很窄的浮动键盘才会）。
    /// 返回实际排进去的按钮（左→右，诊断 / 说明用）
    @discardableResult
    private func layoutPadBand(width W: CGFloat, upperH: CGFloat) -> [BarIcon] {
        let iw = Self.bandItemW
        let font = codeLabel.font ?? .monospacedSystemFont(ofSize: Self.padCodeSize, weight: .medium)
        let reserve = ceil((Self.codeReserveSample as NSString).size(withAttributes: [.font: font]).width)
        let codeW = codeLabel.isHidden ? 0 : ceil(codeLabel.sizeThatFits(CGSize(width: 4000, height: upperH)).width)
        let avail = W - 10 - max(reserve, codeW) - 8
        // build-44：左边 = 上排快捷键（设置项，各格宽 bandShortW）+ 设置 短语 简繁；放不下时从快捷键末尾去掉，再去 设置 短语 简繁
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
        for i in bandBlank where i < bandShortcuts.count { bandShortcuts[i].isHidden = true }   // build-44：英文状态的 、：不显示，位置照留
        if !bandTradOK { bandTrad.isHidden = true }      // 英文状态在标点页 / 符号面板：@ 不显示，位置照留（别的按钮不挪）
        // 编码文字：左边，和按钮同一条中线（按小写字母墨迹居中）
        let inkMid = InkMeter.labelInkMidY("abcd", font: font, height: upperH)
        let codeW2 = codeLabel.isHidden ? 0 : ceil(codeLabel.sizeThatFits(CGSize(width: 4000, height: upperH)).width)
        let xw = layoutExtras(right: W - gw - 8, y: 0, h: upperH, maxW: max(0, W - gw - 8 - 10 - codeW2 - 12))
        codeLabel.frame = CGRect(x: 10, y: mid - inkMid, width: max(0, W - 10 - gw - 8 - xw), height: upperH)
        return placed
    }

    /// build-18：「青」标志显示时，它所在那一列靠近候选栏底边的地方不响应（让给第一排键）
    var qingDeadZone: CGRect {
        guard !qing.isHidden else { return .null }
        return CGRect(x: 0, y: qing.frame.maxY, width: qing.frame.maxX + 4, height: bounds.height - qing.frame.maxY)
    }

    @objc private func expandTapped() { if closeMode { onClose?() } else { onExpand?() } }
}
