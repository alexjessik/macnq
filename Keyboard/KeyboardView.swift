import UIKit
import CoreText

/// 一个键
struct Key {
    enum Kind: Equatable {
        case char(String)        // 字母、数字、符号
        case punct(String)       // 中文状态底行的 ，。（会先让引擎处理）
        case shift, backspace, space, ret, lang, globe
        case page(Int)           // 切换到 0 字母 / 1 数字 / 2 符号
        case symPanel            // 中文状态左下角的“符”：弹出中文标点面板
        case emojiPanel          // build-13：数字 / 符号布局里直接开表情面板
        case langSet(Bool)       // build-29：123 页「中」「英」：回字母键盘并定中英
        case moreSymbols         // build-28：标点页（第 4 页）的「更多」：打开完整符号面板（分类竖排在左边）
        case symbol(String)      // 上滑输入的数字 / 符号
        case t9(Int)             // build-15：九宫格 2～9 键
        case t9clear             // build-15：九宫格「重输」
        case t9mode              // build-15：九宫格左上「拼音 / 五笔」切换键
        case t9swipe(Int, String) // build-18：九宫格数字键明确划向某个方向，选定了这个键上的一个字母（小写）
    }
    var kind: Kind
    var label: String
    var width: CGFloat = 1       // 以一个字母键的宽度为单位
    var alt: String? = nil       // 键上角的小字：上滑输入
    var alts: [String] = []      // 长按弹出的候选（默认选中第 altDefault 个），空 = 没有长按菜单
    var altDefault = 0           // build-14：长按弹出时默认选中哪个（中文「，。」键默认选最右边的 。，往左滑选别的）
    var numRow = false           // 2026-12-10：独立数字行的数字键（直接上屏数字，不选候选、不进编码）
    var longText: String? = nil  // 2026-12-10 @键短语：长按（不弹选择条）直接上屏这段文字（只设了一个邮箱的 @ 键）
    var atKey = false            // 2026-12-13 @ 键（AtPhrase.decorate 换过长按一排）：选择条选出来的原样上屏、不记录（outputRaw）
    var altWide: Set<Int> = []   // 2026-12-10 @键短语：alts 里哪几格是短语（邮箱），按文字量定宽；空 = 全部等宽（原来的样子）
    var special: Bool {
        switch kind { case .char, .punct, .space, .symbol, .t9, .t9swipe: return false; default: return true }
    }
}

/// 键的外观
final class KeyCap: UIView {
    let label = UILabel()
    let altLabel = UILabel()
    let image = UIImageView()
    var key: Key
    var pressed = false { didSet { applyColors() } }
    var theme: Theme = .classic { didSet { applyColors() } }
    var accentReturn = false { didSet { applyColors() } }
    var lit = false { didSet { applyColors() } }      // shift 按住 / 锁定时高亮
    /// 1.0.1 皮肤：键面整张图（字母键 / 功能键 / 回车九宫格拉伸）。nil = 原来的样子，不建任何视图
    /// 空格（skinFill != nil）：底色先铺满整个键，图按键高等比缩放、居中，不拉伸；键窄到放不下图里的画（skinArt 范围）时只显示底色
    var skinImage: UIImage? { didSet { if skinImage !== oldValue { applySkin() } } }
    /// 按下时的键面（nil = 原图变淡，露出按下色）
    var skinPressed: UIImage? { didSet { if skinPressed !== oldValue { applyColors() } } }
    /// 空格的底色（nil = 键面九宫格拉伸铺满）
    var skinFill: UIColor? { didSet { if skinFill != oldValue { applySkin() } } }
    /// build-74（用户 2026-11-30）：空格的键面底图（= 功能键 中/英 的键面，九宫格拉伸）；有它时空格图是抠掉底色的画，叠在上面，不再铺 skinFill、不盖淡黑
    var skinBase: UIImage? { didSet { if skinBase !== oldValue { applySkin() } } }
    /// 空格图里画的横向范围（0～1，两边是纯底色）；放不下的判断只看这一段
    var skinArt: ClosedRange<CGFloat> = 0...1 { didSet { if skinArt != oldValue { setNeedsLayout() } } }
    /// build-59：字母键每键一张图（木棉起）：等比铺满、锚在花所在的角；按下时叠一层按下色（约 70%）。nil = 用 skinImage（竹熊等不变）
    var skinLetterArt: SkinLetterArt? { didSet { if skinLetterArt !== oldValue { applySkin() } } }
    private var letterView: UIImageView?
    private var pressOverlay: UIView?
    /// build-69（用户 2026-11-30）：皮肤里空格和字母键几乎一样浅、边界看不清——空格画上面再盖一层淡黑，比字母键深一档（不到功能键那么深）
    private var spaceShade: UIView?
    private var baseShadow: Float = 1
    private var artView: UIImageView?
    private func applySkin() {
        if let art = skinLetterArt {
            let v = skinView ?? UIImageView()
            v.contentMode = .scaleToFill
            v.clipsToBounds = true
            v.isUserInteractionEnabled = false
            v.image = art.overlay ? skinImage : nil        // build-60：九宫格角花叠在键面图上
            v.backgroundColor = nil
            artView?.removeFromSuperview(); artView = nil
            let a = letterView ?? UIImageView()
            a.image = art.image; a.contentMode = .scaleToFill; a.isUserInteractionEnabled = false
            if letterView == nil { letterView = a; v.addSubview(a) }
            let o = pressOverlay ?? UIView()
            o.isUserInteractionEnabled = false; o.isHidden = true
            if pressOverlay == nil { pressOverlay = o; v.addSubview(o) }
            if skinView == nil { skinView = v; insertSubview(v, at: 0); baseShadow = layer.shadowOpacity }
            layer.shadowOpacity = 0                 // 键面图自带阴影
            setNeedsLayout()
        } else if let i = skinImage {
            letterView?.removeFromSuperview(); letterView = nil
            pressOverlay?.removeFromSuperview(); pressOverlay = nil
            let v = skinView ?? UIImageView()
            v.contentMode = .scaleToFill
            v.clipsToBounds = true
            v.isUserInteractionEnabled = false
            if let fill = skinFill {
                v.image = skinBase
                v.backgroundColor = skinBase == nil ? fill : nil
                let a = artView ?? UIImageView()
                a.image = i; a.contentMode = .scaleToFill; a.isUserInteractionEnabled = false
                if artView == nil { artView = a; v.addSubview(a) }
                if skinBase == nil {
                    let sh = spaceShade ?? UIView()
                    sh.isUserInteractionEnabled = false
                    sh.backgroundColor = UIColor.black.withAlphaComponent(0.12)
                    if spaceShade == nil { spaceShade = sh }
                    v.addSubview(sh)                    // 每次挪到最上（盖住空格画）
                } else {
                    spaceShade?.removeFromSuperview(); spaceShade = nil
                }
            } else {
                spaceShade?.removeFromSuperview(); spaceShade = nil
                v.image = i
                v.backgroundColor = nil
                artView?.removeFromSuperview(); artView = nil
            }
            if skinView == nil { skinView = v; insertSubview(v, at: 0); baseShadow = layer.shadowOpacity }
            layer.shadowOpacity = 0                 // 键面图自带阴影
            setNeedsLayout()
        } else if let v = skinView {
            v.removeFromSuperview(); skinView = nil; artView = nil; letterView = nil; pressOverlay = nil; spaceShade = nil
            layer.shadowOpacity = baseShadow
        }
        if key.kind == .space {             // 皮肤开关会改变「空格」是否走小字右下角
            let f = Self.fontScale
            label.font = nameStyle ? .systemFont(ofSize: 11.5 * f) : (Self.isNameLabel(key.label) ? label.font : .systemFont(ofSize: 17 * f, weight: .medium))
        }
        applyColors()
    }
    /// 空格上的字是否按「输入法名字」排（11.5pt 淡色小字、放得下就右下角）：念青五笔 / 拼音 等；
    /// build-58（用户 2026-11-22）：皮肤空格有画时，英文 / 数字页的「空格」两字也这样排，不盖住画
    private var nameStyle: Bool {
        key.kind == .space && (Self.isNameLabel(key.label) || (key.label == "空格" && artView != nil))
    }
    /// 空格画：按键高等比缩放、水平居中；画的部分（skinArt）比键宽就藏起来
    private func layoutSkinArt() {
        guard let a = artView, let i = a.image, i.size.height > 0 else { return }
        let h = bounds.height, w = i.size.width * h / i.size.height
        let artW = w * (skinArt.upperBound - skinArt.lowerBound)
        a.isHidden = artW > bounds.width + 0.5
        a.frame = CGRect(x: (bounds.width - w) / 2, y: 0, width: w, height: h)
    }
    private var skinView: UIImageView?
    /// shift 键的状态（build-8）：0 关（空心 ⇧） 1 单次大写（实心 ⇧） 2 大写锁定（⇪）
    var shiftState = 0 { didSet { lit = shiftState != 0; applyColors() } }
    private var shiftSymbol: String {
        switch shiftState {
        case 1: return "shift.fill"
        case 2: return "capslock.fill"
        default: return "shift"
        }
    }
    /// iPad 上字大一点
    static var fontScale: CGFloat = 1
    /// 2026-12-10（用户）：「上档显示」——字母键角上的小字（上划 / 下拉输入的符号）0 不显示 / 1 默认 / 2 同深 / 3 更深（NqPrefs.altStyle）。
    /// 只改键面的画法，上划 / 长按照旧。由控制器在重排按键前设（变了会重排，keysSignature）
    static var altStyle = 1
    /// 这个键是不是字母键（只有字母键的上档小字受「上档显示」影响）
    private var isLetterKey: Bool {
        if case .char(let s) = key.kind, s.count == 1, let c = s.first, c.isASCII, c.isLetter || c == ";" { return true }   // 念青拼音：字母行里双拼的「;」键同字母键
        return false
    }
    /// build-60 二改：当前皮肤空格画出来时藏输入法名字（SkinManifest.spaceHideName，木棉）
    static var hideNameOnArt = false
    /// 空格键下面的“⎵”记号
    private let spaceMark = CAShapeLayer()

    /// build-19：空格键上显示的是输入法名字（念青五笔 / 拼音）——这种用淡色小字、放右下角或底部居中；“空格”照旧
    /// build-35：98 码表「念青五笔98」。build-49：码表「临时拼音」、一号 / 二号词库名（含自定义名，用户 18:52：参照「念青五笔」的样式）
    /// 也用同样的淡色小字；名字长时由 label 的 adjustsFontSizeToFitWidth（最小 0.5 倍）缩小再截断，键宽不变。英文状态的「空格」永远是普通样式
    static func isNameLabel(_ s: String) -> Bool {
        if s == NqApp.name || s == "拼音" || s == "全拼" || s.hasPrefix("双拼-") { return true }
        return s != "空格" && (s == NqTable.label(1) || s == NqTable.label(2))
    }
    /// build-19：次要色 = 按键文字色往按键底色退一档（经典浅色 ≈ #3C3C43 的 72%，深色 ≈ 白 72%）。
    /// 百度五笔截图里退格键描边比字母黑字浅一档、线也更细，这里用 72% 不透明度 + light 字重。
    static func secondary(_ t: Theme, pressed: Bool) -> UIColor { t.keyText.withAlphaComponent(pressed ? 0.85 : 0.72) }

    init(key: Key) {
        self.key = key
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.cornerRadius = 5
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowRadius = 0
        layer.shadowOpacity = 1
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        addSubview(label)
        altLabel.textAlignment = .center
        altLabel.font = .systemFont(ofSize: 10)
        addSubview(altLabel)
        image.contentMode = .center
        addSubview(image)
        spaceMark.fillColor = UIColor.clear.cgColor
        spaceMark.lineWidth = 1.5
        spaceMark.lineCap = .round
        spaceMark.lineJoin = .round
        layer.addSublayer(spaceMark)
        setKey(key)
    }
    required init?(coder: NSCoder) { fatalError() }

    func setKey(_ k: Key) {
        key = k
        let sym: String?
        switch k.kind {
        case .backspace: sym = "delete.left"
        case .shift: sym = shiftSymbol
        case .globe: sym = "globe"
        default: sym = nil
        }
        if let s = sym {
            // build-19（第 3 条，参考百度五笔）：退格键用空心描边的 delete.left、细一档（light），颜色见 applyColors（次要色）
            let w: UIImage.SymbolWeight = k.kind == .backspace ? .light : .regular
            image.image = UIImage(systemName: s, withConfiguration: UIImage.SymbolConfiguration(pointSize: k.kind == .backspace ? 19 : 18, weight: w))
            label.text = nil
        } else if Self.commaDotStyle(k) != nil {
            // 2026-12-13（用户 12:38 / 12:41）英文「? , .」、中文「？ ，。」默认键面：系统字体的字形按键大小排（CommaDotKey.swift），在 layoutSubviews 里画
            image.image = nil
            label.text = nil
        } else {
            image.image = nil
            label.text = k.label
        }
        altLabel.text = k.alt
        altLabel.isHidden = Self.commaDotStyle(k) != nil      // 2026-12-13：「? , .」/「？ ，。」的问号画在键面图里
        // 2026-12-10「上档显示」：不显示 = 字母键不画小字（字母放大、居中，见下）；更深 = 小字 11.5 半粗；默认 / 同深 = 10 常规（原来）
        let letterAlt = isLetterKey && k.alt != nil
        if letterAlt && Self.altStyle == 0 { altLabel.text = nil }
        altLabel.font = letterAlt && Self.altStyle == 3 ? .systemFont(ofSize: 11.5, weight: .semibold) : .systemFont(ofSize: 10)
        if case .lang = k.kind { applyColors() }      // build-74：中英键是图，换了状态马上重画（不能留着 label.text）
        let f = Self.fontScale
        switch k.kind {
        // 1.0.1（用户 2026-11-18）：小写字母 x 高只有大写的七成，看着小很多；小写单独放大约 15%（同苹果自带键盘），大写不变
        // 用户 2026-11-18 定方案 A（同一基线保留高低）；26 号（用户 23:28 定，先试），粗细在常规与中粗之间（0.1），略清晰不发黑
        // 2026-12-10「上档显示 › 不显示」：没有小字的字母键字母放大 12%（小写 26→29、大写 23→26），在整个键上居中
        case .char(let s) where s.count == 1 && s.first!.isLowercase:
            label.font = .systemFont(ofSize: 26 * f * (letterAlt && Self.altStyle == 0 ? 1.12 : 1), weight: UIFont.Weight(0.1))
        case .char(let s) where s.count == 1: label.font = .systemFont(ofSize: 23 * f * (letterAlt && Self.altStyle == 0 ? 1.12 : 1))
        case .punct: label.font = .systemFont(ofSize: 21 * f)
        case .space where nameStyle: label.font = .systemFont(ofSize: 11.5 * f)   // build-19：「念青五笔 / 拼音」淡色小字
        case .space: label.font = .systemFont(ofSize: 17 * f, weight: .medium)
        case .symPanel: label.font = .systemFont(ofSize: 18 * f)
        case .t9: label.font = .systemFont(ofSize: 19 * f, weight: .medium)
        default: label.font = .systemFont(ofSize: 15 * f)
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)     // build-24：不要隐式动画
        spaceMark.isHidden = k.kind != .space || (artView.map { !$0.isHidden } ?? false)   // build-60：空格画显示时不画 ⎵
        CATransaction.commit()
        setNeedsLayout()
        applyColors()
    }

    /// 2026-12-13：英文右下「,.」键（默认键面）/ 中文「，。」键（默认键面）用 CommaDot 排字形；自定义了快捷标点的照旧写字
    static func commaDotStyle(_ k: Key) -> CommaDot.Style? {
        if case .char(",") = k.kind, k.label == ",." { return .english }
        if case .punct(",") = k.kind, k.label == "\u{FF0C}\u{3002}" { return .chinese(size: 21 * fontScale) }    // 字号同原来 .punct 的 21pt
        return nil
    }
    /// 放大气泡上的字（键面是图时 label 没字）
    var previewText: String? { label.text ?? (Self.commaDotStyle(key) != nil ? key.label : nil) }

    /// build-16：九宫格的五笔 / 拼音切换键画成「五│拼」，现在用的那个用强调色加粗，另一个淡灰。
    /// key.label 是“现在”的模式（"五笔" / "拼音"）
    private func modeText() -> NSAttributedString {
        let f = Self.fontScale
        // 念青拼音（2026-12-11 截图发现）：九宫格左下这个键只是「回到 26 键」，原来照五笔版画成「五│拼」——改成照写 key.label（26键）
        if NqApp.pinyinOnly {
            return NSAttributedString(string: key.label, attributes: [.font: UIFont.systemFont(ofSize: 15 * f, weight: .regular), .foregroundColor: theme.keyText])
        }
        let wubi = key.label != "拼音"
        let on: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 17 * f, weight: .bold), .foregroundColor: theme.accent]
        let off: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 14 * f, weight: .regular), .foregroundColor: theme.keyText.withAlphaComponent(0.4)]
        let bar: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 13 * f, weight: .light), .foregroundColor: theme.keyText.withAlphaComponent(0.3)]
        let s = NSMutableAttributedString(string: "五", attributes: wubi ? on : off)
        s.append(NSAttributedString(string: " │ ", attributes: bar))
        s.append(NSAttributedString(string: "拼", attributes: wubi ? off : on))
        return s
    }

    /// build-28（用户 2026-10-24）：中英切换键画成「中英」，像简 / 繁图标：现在的那个强调色加粗、大一点，另一个淡灰小字，
    /// 斜着错开（中 偏左上、英 偏右下）。key.label 是现在的状态（"中" / "英"）
    private func langText() -> NSAttributedString {
        let f = Self.fontScale
        let zh = key.label != "英"
        let on: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 17 * f, weight: .bold), .foregroundColor: theme.accent]
        let off: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 12 * f, weight: .regular), .foregroundColor: theme.keyText.withAlphaComponent(0.4)]
        var a = zh ? on : off, b = zh ? off : on
        a[.baselineOffset] = 3 * f
        b[.baselineOffset] = -3 * f
        let s = NSMutableAttributedString(string: "中", attributes: a)
        s.append(NSAttributedString(string: "英", attributes: b))
        return s
    }

    /// build-74：「中英」画成图：两个字按各自基线摆，现在的那个比另一个高 6pt（同 build-28 的错开），画布按字形实际上下沿留够
    private func langImage() -> UIImage? {
        let s = langText()
        guard s.length == 2 else { return nil }
        let a = s.attributedSubstring(from: NSRange(location: 0, length: 1)), b = s.attributedSubstring(from: NSRange(location: 1, length: 1))
        guard let fa = a.attribute(.font, at: 0, effectiveRange: nil) as? UIFont,
              let fb = b.attribute(.font, at: 0, effectiveRange: nil) as? UIFont else { return nil }
        let oa = (a.attribute(.baselineOffset, at: 0, effectiveRange: nil) as? CGFloat) ?? 0
        let ob = (b.attribute(.baselineOffset, at: 0, effectiveRange: nil) as? CGFloat) ?? 0
        func plain(_ x: NSAttributedString) -> NSAttributedString {
            let m = NSMutableAttributedString(attributedString: x); m.removeAttribute(.baselineOffset, range: NSRange(location: 0, length: m.length)); return m
        }
        let pa = plain(a), pb = plain(b)
        let wa = ceil(pa.size().width), wb = ceil(pb.size().width)
        // 基线 y = base - offset（offset 正 = 往上）；字形上沿 = 基线 - ascender，下沿 = 基线 - descender（descender 为负）
        let top = min(-oa - fa.ascender, -ob - fb.ascender)
        let bottom = max(-oa - fa.descender, -ob - fb.descender)
        let size = CGSize(width: wa + wb + 1, height: ceil(bottom - top) + 2)
        let fmt = UIGraphicsImageRendererFormat.preferred(); fmt.opaque = false
        return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in
            pa.draw(at: CGPoint(x: 0, y: -oa - fa.ascender - top + 1))
            pb.draw(at: CGPoint(x: wa + 1, y: -ob - fb.ascender - top + 1))
        }
    }

    func applyColors() {
        let isRet: Bool = { if case .ret = key.kind { return true }; return false }()
        // 2026-12-13 彩色主题：回车一直用主题紫（returnKeyBackground / returnIconColor），按下用按下色；其它主题照旧看 accentReturn
        if isRet, let rk = theme.returnKey {
            backgroundColor = pressed ? theme.keyPressed : rk
            label.textColor = theme.returnText ?? theme.accentText
        } else if isRet && accentReturn {
            backgroundColor = pressed ? theme.special : theme.accent
            label.textColor = theme.accentText
        } else {
            let base = (key.special && !lit) ? theme.special : theme.key
            // build-68（用户 2026-11-30）：木棉功能键键面改成和回车同色后，按下若仍露字母键色就几乎看不出；有皮肤时功能键按下也用按下色
            backgroundColor = pressed ? ((key.special && skinView == nil) ? theme.key : theme.keyPressed) : base
            label.textColor = theme.letterColor(key.kind) ?? theme.keyText      // 2026-12-13 彩色主题：字母按列上色（其它主题 nil = keyText）
            // 2026-12-07 整图皮肤（键面半透明）：九宫格中间的字母键一键多码、字小，键面比别的键实一档（不透明度 +0.12），字更清楚
            if case .t9 = key.kind, !pressed {
                let a = base.cgColor.alpha
                if a < 0.999 { backgroundColor = base.withAlphaComponent(min(0.95, a + 0.12)) }
            }
        }
        if case .t9mode = key.kind { label.attributedText = modeText() }
        // build-74（用户 2026-11-30：小「英」仍被裁掉半边）：不再用 baselineOffset 交给 UILabel 排（它按行高裁字），自己按基线画成一张图
        if case .lang = key.kind { label.attributedText = nil; label.text = nil; image.image = langImage() }
        if case .lang = key.kind { accessibilityLabel = key.label == "英" ? "英文，点按切换中文" : "中文，点按切换英文" }
        image.tintColor = label.textColor
        // build-19（第 3 条）：退格键图标比字母键文字浅一档（次要色），各主题 / 深浅色都由按键文字色推出
        if key.kind == .backspace { image.tintColor = Self.secondary(theme, pressed: pressed) }
        // build-19：空格上的输入法名字（念青五笔 / 拼音）用三级色小字，不抢眼
        if nameStyle { label.textColor = theme.keyText.withAlphaComponent(0.42) }
        altLabel.textColor = (key.kind == .space ? theme.keyText : label.textColor).withAlphaComponent(0.6)   // 1.0.1（用户 2026-11-18）：灰字 0.45→0.6，略明显
        // 2026-12-10「上档显示」（字母键）：同深 = 和字母同色同透明度；更深 = 按键文字色不透明（字形另加粗、加大，见 setKey）。
        // 都从当前主题 / 皮肤的按键文字色推出（深浅色、皮肤自动跟），不写死颜色
        if isLetterKey {
            if Self.altStyle == 2 { altLabel.textColor = label.textColor }
            else if Self.altStyle == 3 { altLabel.textColor = theme.keyText.withAlphaComponent(1) }
        }
        // 2026-12-13 彩色主题：字母键右上小数字用表里的 numberColor（三种上档显示都是这个色，「更深」仍加粗加大）
        if isLetterKey, let n = theme.number { altLabel.textColor = n }
        applyGlow(theme.glow != nil && theme.letterColor(key.kind) != nil && skinView == nil)
        CATransaction.begin(); CATransaction.setDisableActions(true)     // build-24：不要隐式动画
        spaceMark.strokeColor = theme.keyText.withAlphaComponent(0.55).cgColor   // build-19：不跟淡色的名字走
        CATransaction.commit()
        layer.shadowColor = theme.shadow.cgColor
        if let v = skinView {                                        // 1.0.1 皮肤：按下换按下键面；没有就变淡，露出按下色
            if letterView != nil {                                   // build-59 每键图：按下叠按下色 70%，花略透出
                v.alpha = 1
                pressOverlay?.backgroundColor = theme.keyPressed.withAlphaComponent(0.7)
                pressOverlay?.isHidden = !pressed
            } else if let p = skinPressed { v.image = pressed ? p : skinImage; v.alpha = 1 } else { v.alpha = pressed ? 0.6 : 1 }
            if artView != nil { v.image = nil }
            if isRet { label.textColor = theme.keyText }             // 回车有图时不用强调色的字（浅底白字看不清）
        }
        if case .shift = key.kind {
            image.image = UIImage(systemName: shiftSymbol,
                                  withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: shiftState == 2 ? .semibold : .regular))
            // 锁定时键用强调色，一眼和单次大写区分开
            if shiftState == 2 && !pressed {
                backgroundColor = theme.accent
                image.tintColor = theme.accentText
                skinView?.alpha = 0.35                  // 1.0.1 皮肤：键面图变淡，锁定的强调色透出来
            }
        }
    }

    /// 2026-12-13 彩色主题发光（只 极光幻彩 深色：#69CFFF、4）：字母的字形加 NSShadow（无偏移、模糊 = glowRadius），
    /// 由 CoreText 画进标签自己的位图，不另开离屏渲染、不加图层、不 shouldRasterize；没有发光的主题一点不碰（glowing = false 直接返回）
    private var glowing = false
    private func applyGlow(_ on: Bool) {
        guard on || glowing else { return }
        let s = label.text
        if on, let g = theme.glow, let s, !s.isEmpty, let f = label.font {
            let sh = NSShadow()
            sh.shadowColor = g
            sh.shadowBlurRadius = theme.glowRadius
            sh.shadowOffset = .zero
            label.attributedText = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: label.textColor as Any, .shadow: sh])
            glowing = true
        } else {
            let c = label.textColor
            label.attributedText = nil
            label.text = s
            label.textColor = c
            glowing = false
        }
    }

    /// ⎵ 记号：宽 ≤30pt、高 4pt，底边在 bottomY
    private func drawSpaceMark(bottom bottomY: CGFloat) {
        let w: CGFloat = min(30, bounds.width * 0.4), h: CGFloat = 4
        let x0 = bounds.midX - w / 2
        let p = UIBezierPath()
        p.move(to: CGPoint(x: x0, y: bottomY - h))
        p.addLine(to: CGPoint(x: x0, y: bottomY))
        p.addLine(to: CGPoint(x: x0 + w, y: bottomY))
        p.addLine(to: CGPoint(x: x0 + w, y: bottomY - h))
        // build-24：独立 CALayer 改 path / frame 默认有 0.25 秒隐式动画；新控制器第一帧也要一步到位
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        spaceMark.path = p.cgPath
        spaceMark.frame = bounds
        CATransaction.commit()
    }

    /// build-19：空格键上的「念青五笔」（拼音时「拼音」）——仿百度五笔空格右下角的浅灰小字「五笔」。
    /// build-18 及以前：17pt 中粗、按键文字色、整键居中再上移 5pt，下面紧贴一个 ⎵：名字比字母还大还黑，
    /// 和 ⎵ 上下挤在键中央，看着像键上的主文字而不是空格；九宫格空格角上还有个 0，三样东西叠在中线附近。
    /// 现在：⎵ 是主记号，放在键的垂直中间；名字是 11.5pt 三级色小字：
    ///  - 空格够宽（≥ 名字宽 × 2 + 右边距，名字整个落在右半边、离 ⎵ 和圆角都有距离）→ 右下角，右距 8pt、下距 4pt；
    ///  - 不够宽（iPhone 有地球键时等）→ 水平居中、贴近键底（下距 3pt），⎵ 往上挪一点，两者不重叠。
    ///  九宫格空格角上的 0 仍在顶上正中。
    private func layoutNameSpace() {
        let b = bounds
        let hasAlt = altLabel.text?.isEmpty == false
        altLabel.frame = hasAlt ? CGRect(x: 0, y: 2, width: b.width, height: 12) : .zero
        let ts = label.sizeThatFits(CGSize(width: b.width, height: 40))
        let lw = min(ceil(ts.width), b.width - 8), lh = ceil(ts.height)
        let rightInset: CGFloat = max(8, layer.cornerRadius + 3)
        let corner = b.width >= lw * 2 + rightInset + 6 && b.height >= 34
        // build-60 五改（用户 2026-11-22 15:36）：空格画显示时名字一律放右下角（和没有画时一样），
        // 画整体左移让开文字（可见部分右边离文字 ≥4pt）；左移后左边出界就等比缩小、垂直居中。九宫格空格同样
        if let a = artView, !a.isHidden, a.frame.width > 0, !label.isHidden {
            let edge: CGFloat = max(5, layer.cornerRadius * 0.6), gap: CGFloat = 4
            let lw2 = min(lw, b.width * 0.45)
            label.frame = CGRect(x: b.width - rightInset - lw2, y: b.height - 4 - lh, width: lw2, height: lh)
            let lo = skinArt.lowerBound, hi = skinArt.upperBound
            var f = a.frame
            let limit = label.frame.minX - gap
            let visR = f.minX + f.width * hi
            if visR > limit {
                f.origin.x -= visR - limit
                if f.minX + f.width * lo < edge {
                    let visW = f.width * (hi - lo)
                    let k = visW > 0 ? max(0.3, (limit - edge) / visW) : 1
                    let nw = f.width * k, nh = f.height * k
                    f = CGRect(x: edge - nw * lo, y: (b.height - nh) / 2, width: nw, height: nh)
                }
                a.frame = f
            }
            return
        }
        if corner {
            label.frame = CGRect(x: b.width - rightInset - lw, y: b.height - 4 - lh, width: lw, height: lh)
            drawSpaceMark(bottom: b.midY + 2 + (hasAlt ? 3 : 0))
        } else {
            label.frame = CGRect(x: (b.width - lw) / 2, y: b.height - 3 - lh, width: lw, height: lh)
            drawSpaceMark(bottom: min(label.frame.minY - 3, b.midY + (hasAlt ? 3 : 0)))
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let v = skinView {
            v.frame = bounds; v.layer.cornerRadius = layer.cornerRadius; layoutSkinArt()
            pressOverlay?.frame = v.bounds
            spaceShade?.frame = v.bounds
        }
        if key.kind == .space {
            // build-60（用户 2026-11-22）：空格画显示出来时不画 ⎵、不显示输入法名字（念青五笔 等），不压在画上；
            // 键窄到画藏起来（只剩底色）时照旧。英文「空格」两字照 build-58 放右下角
            // build-60 二改（用户 14:13）：竹熊要熊猫和右下角「念青五笔」都在；只有清单写了 spaceHideName 的皮肤（木棉）才藏名字
            let artShown = artView.map { !$0.isHidden } ?? false
            label.isHidden = artShown && Self.hideNameOnArt && Self.isNameLabel(key.label)
            CATransaction.begin(); CATransaction.setDisableActions(true)
            spaceMark.isHidden = artShown
            CATransaction.commit()
        }
        if nameStyle {
            layoutNameSpace()                       // build-19：九宫格空格（角上有 0）也走这里
        } else if altLabel.text?.isEmpty == false {
            altLabel.frame = CGRect(x: 0, y: 2, width: bounds.width, height: isLetterKey && Self.altStyle == 3 ? 14 : 12)
            label.frame = CGRect(x: 2, y: 6, width: bounds.width - 4, height: bounds.height - 6)
            // 1.0.1：带灰字提示的小写字母键下移半点，给 b d h k l 的上伸部分和灰字留出空隙
            if case .char(let c) = key.kind, c.count == 1, c.first!.isLowercase { label.frame = label.frame.offsetBy(dx: 0, dy: 0.5) }
        } else if key.kind == .space {
            // 文字稍微往上，下面画一个“⎵”，一看就知道是空格
            altLabel.frame = .zero
            label.frame = CGRect(x: 2, y: -5, width: bounds.width - 4, height: bounds.height)
            drawSpaceMark(bottom: min(bounds.height - 5, bounds.midY + 13))
        } else {
            altLabel.frame = .zero
            label.frame = bounds.insetBy(dx: 2, dy: 0)
            // 1.0.1：小写字母墨迹偏下（x 高区域在基线上方、没有大写那么高），整体上提约 1/10 字号，看上去居中
            if case .char(let c) = key.kind, c.count == 1, c.first!.isLowercase {
                label.frame = label.frame.offsetBy(dx: 0, dy: -label.font.pointSize * 0.1)
            }
        }
        // build-15：全角标点（，。、：；）的字形画在字框左半边，键上看着偏左。
        // 只把键上的文字往右挪约 0.28 个字宽，看上去居中；输出的仍是全角标点。
        if case .punct = key.kind, let first = label.text?.unicodeScalars.first, "，。、：；".unicodeScalars.contains(first) {
            label.frame = label.frame.offsetBy(dx: label.font.pointSize * 0.28, dy: 0)
        }
        image.frame = bounds
        if let st = Self.commaDotStyle(key) {
            // 2026-12-13：问号、逗号、句号都按字形墨迹画在一张图里（上下左右留空对称，见 CommaDotKey.swift）；角上的副字不显示（上划照旧出问号）
            image.image = CommaDot.image(size: bounds.size, style: st, letterSize: 26 * Self.fontScale)
        }
        // build-60 四改：花按键高缩放、贴角，离字母字形至少 4pt（字母排好之后再算）
        if let v = skinView, let a = letterView, let art = skinLetterArt {
            a.frame = art.frame(in: v.bounds, avoiding: letterInk().map { convert($0, to: v) })
        }
    }

    /// build-60 四改：键上主文字（字母 / abc）实际字形的范围（键的坐标）；没有字 = nil
    private func letterInk() -> CGRect? {
        guard let t = label.text, !t.isEmpty, !label.isHidden, let font = label.font else { return nil }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [.font: font]))
        let gb = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)          // 基线原点、y 向上
        let tw = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        guard gb.width > 0, gb.height > 0, tw > 0 else { return nil }
        let f = label.frame
        let k = min(1, f.width / tw)                                            // adjustsFontSizeToFitWidth 缩小时近似
        let baseline = f.midY - font.lineHeight * k / 2 + font.ascender * k
        let x0 = f.midX - tw * k / 2
        return CGRect(x: x0 + gb.minX * k, y: baseline - gb.maxY * k, width: gb.width * k, height: gb.height * k)
    }
}

/// 字母键的放大预览
final class KeyPreview: UIView {
    let label = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.cornerRadius = 8
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 2
        layer.shadowOffset = CGSize(width: 0, height: 1)
        label.textAlignment = .center
        label.font = .systemFont(ofSize: 32)
        label.adjustsFontSizeToFitWidth = true      // build-13：长按回车的“↵ 换行”也放得下
        label.minimumScaleFactor = 0.4
        addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews(); label.frame = bounds
        if let v = artClip, let a = art { v.frame = bounds; v.layer.cornerRadius = layer.cornerRadius; artImage?.frame = a.frame(in: v.bounds) }
    }
    /// build-59：放大气泡也用这个键自己的每键图（nil = 原来的纯色气泡）
    private var art: SkinLetterArt?
    private var artClip: UIView?
    private var artImage: UIImageView?
    func setArt(_ a: SkinLetterArt?) {
        guard a !== art else { return }
        art = a
        if let a {
            let v = artClip ?? UIView(), i = artImage ?? UIImageView()
            v.clipsToBounds = true; v.isUserInteractionEnabled = false
            i.contentMode = .scaleToFill; i.image = a.image
            if artClip == nil { artClip = v; insertSubview(v, at: 0); v.addSubview(i); artImage = i }
        } else {
            artClip?.removeFromSuperview(); artClip = nil; artImage = nil
        }
        setNeedsLayout()
    }
}

/// 长按字母 / 标点键弹出的一排选择（和系统键盘一样：滑到哪个，松手输入哪个）
final class AltPopup: UIView {
    private var cells: [UILabel] = []
    /// 2026-12-12「全 / 半」角标（PopupBadge.swift，三款共用）：nil = 这格不标
    private var badges: [UILabel?] = []
    private(set) var choices: [String] = []
    private(set) var selected = 0
    private var theme: Theme = .classic
    private let cellW: CGFloat
    /// 2026-12-10 @键短语：每格宽度（邮箱这种长选项按文字量宽，短的仍 cellW）；nil = 全部 cellW（原来的样子）
    private let widths: [CGFloat]

    /// 各格宽度：wide 以外 = cellW；wide 里的（邮箱等短语）= 16pt 字宽 + 16（54～220）；总宽超过 maxWidth 时整体等比缩
    /// （字随 adjustsFontSizeToFitWidth 缩）。wide 空 = 全部 cellW，和原来完全一样
    static func cellWidths(_ choices: [String], cellW: CGFloat, wide: Set<Int>, maxWidth: CGFloat) -> [CGFloat] {
        guard !wide.isEmpty else { return choices.map { _ in cellW } }
        let f = UIFont.systemFont(ofSize: 16)
        var w = choices.enumerated().map { i, c -> CGFloat in
            guard wide.contains(i) else { return cellW }
            let tw = (c as NSString).size(withAttributes: [.font: f]).width
            return min(220, max(54, ceil(tw) + 16))
        }
        let total = w.reduce(0, +) + 8
        if maxWidth > 40, total > maxWidth { let k = (maxWidth - 8) / (total - 8); w = w.map { floor($0 * k) } }
        return w
    }

    init(choices: [String], cellW: CGFloat, theme: Theme, selected sel: Int = 0, wide: Set<Int> = [], maxWidth: CGFloat = 0,
         chinese: Bool? = nil) {
        self.choices = choices
        self.cellW = cellW
        self.widths = AltPopup.cellWidths(choices, cellW: cellW, wide: wide, maxWidth: maxWidth)
        self.theme = theme
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = (theme.popup ?? theme.key).withAlphaComponent(1)      // 2026-12-13 彩色主题 popupBackground；2026-12-07 整图皮肤：长按条不透明
        layer.cornerRadius = 8
        layer.shadowOpacity = 0.35
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowColor = theme.shadow.cgColor
        for (i, c) in choices.enumerated() {
            let l = UILabel()
            l.text = c
            l.textAlignment = .center
            l.font = .systemFont(ofSize: wide.contains(i) ? 16 : (c.count > 1 ? 18 : 24))
            l.adjustsFontSizeToFitWidth = true
            l.minimumScaleFactor = 0.5
            l.layer.cornerRadius = 6
            l.clipsToBounds = true
            addSubview(l)
            cells.append(l)
        }
        badges = PopupBadge.makeLabels(for: choices, chinese: chinese)   // chinese：所在键盘的中 / 英状态（nil = 不标）
        badges.forEach { if let b = $0 { addSubview(b) } }
        select(sel)
    }
    required init?(coder: NSCoder) { fatalError() }

    var preferredWidth: CGFloat { widths.reduce(0, +) + 8 }
    /// 第 i 格左边（相对弹出条左沿，含 4pt 边距）
    func cellX(_ i: Int) -> CGFloat { 4 + widths.prefix(max(0, min(i, widths.count))).reduce(0, +) }
    func cellWidth(_ i: Int) -> CGFloat { i >= 0 && i < widths.count ? widths[i] : cellW }

    func select(_ i: Int) {
        selected = max(0, min(choices.count - 1, i))
        for (k, l) in cells.enumerated() {
            l.backgroundColor = k == selected ? (theme.selected ?? theme.accent) : .clear       // 2026-12-13 彩色主题：选中格 selectedColor
            l.textColor = k == selected ? (theme.selectedText ?? theme.accentText) : theme.keyText
        }
        layoutBadges()
    }

    /// 手指在键盘区坐标 x 处：选中对应的格子
    func select(atX x: CGFloat) {
        let dx = x - frame.minX
        var i = 0
        while i < widths.count - 1 && dx >= cellX(i + 1) { i += 1 }
        select(dx < 4 ? 0 : i)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for (k, l) in cells.enumerated() {
            l.frame = CGRect(x: cellX(k), y: 4, width: cellWidth(k), height: bounds.height - 8)
        }
        layoutBadges()
    }

    /// 2026-12-12 角标随格子位置、选中状态（文字色）更新
    private func layoutBadges() {
        for (k, b) in badges.enumerated() where b != nil && k < cells.count {
            PopupBadge.update(b, cell: cells[k].frame, keyText: theme.keyText, accentText: theme.selectedText ?? theme.accentText, selected: k == selected)
            // 2026-12-13 彩色主题：「全」「半」角标用表里的 fullWidthLabelColor / halfWidthLabelColor（不乘透明度）；其它主题 nil = 照旧
            if let b, let c = b.text == PopupBadge.text(.full) ? theme.fullLabel : theme.halfLabel { b.textColor = c }
        }
    }
}

/// 2026-12-10 @键短语：在按键区以外（符号面板、候选栏）长按时也用同一个长按选择条（AltPopup）：
/// 长按开始时弹出，手指左右移动选，松手上屏选中的，取消就收起
final class AltPopupTracker {
    private(set) var popup: AltPopup?
    var isOpen: Bool { popup != nil }
    /// anchor：被长按的东西在 host 里的位置；below = 放在它下面（候选栏在最上面，上面没地方）
    func begin(choices: [String], anchor: CGRect, in host: UIView, theme: Theme, below: Bool = false) {
        cancel()
        guard !choices.isEmpty else { return }
        let cw: CGFloat = 44
        let p = AltPopup(choices: choices, cellW: cw, theme: theme, selected: 0, wide: Set(choices.indices), maxWidth: host.bounds.width)
        let w = p.preferredWidth, h = max(44, min(anchor.height, 52)) + 8
        var x = anchor.midX - p.cellWidth(0) / 2 - 4
        x = min(max(x, 0), max(0, host.bounds.width - w))
        var y = below ? anchor.maxY + 2 : anchor.minY - h - 2
        if !below && y < 0 { y = anchor.maxY + 2 }
        p.frame = CGRect(x: x, y: y, width: w, height: h)
        host.addSubview(p)
        popup = p
    }
    func move(toX x: CGFloat) { popup?.select(atX: x) }
    /// 松手：返回选中的（并收起）
    func end() -> String? {
        guard let p = popup else { return nil }
        let s = p.choices.indices.contains(p.selected) ? p.choices[p.selected] : nil
        cancel()
        return s
    }
    func cancel() { popup?.removeFromSuperview(); popup = nil }
}

/// 键盘按键区：自己排版、自己处理触摸（按键之间的缝也算最近的键，打字不漏键）
final class KeyboardView: UIView {
    var onKey: ((Key) -> Void)?
    var onKeyDown: ((Key) -> Void)?
    /// 1.0.1 邻键纠错：字母键按下生效前（onKey 之前）报一次触点在键的哪一侧边缘（AdjacentKey.tap）
    var onCharTap: ((AdjTap) -> Void)?
    /// 长按空格再左右滑：移动光标（正数往右）
    var onCursor: ((Int) -> Void)?
    /// build-13：长按回车 / 发送键 = 只换行（不触发发送）。松手后不再执行回车本来的作用
    var onReturnLong: (() -> Void)?
    /// 一个字母键最宽多少（iPad 上不要拉得太宽）
    var maxUnitWidth: CGFloat = .greatestFiniteMagnitude
    /// build-31：iPad 中文字母页的斜排（见 layoutPadStagger）
    /// build-31：iPad 上下拉也输入键上的灰字
    var downSwipe = false
    var padStagger = false { didSet { if padStagger != oldValue { setNeedsLayout() } } }
    /// build-35（用户 2026-10-31）：iPad 字母页底行（中、英文都用）：左边 中英 / 地球 / 123 的位置固定，
    /// 右边 回车 和中文状态一样宽，其余键（符、英文的 . /）略窄，剩下的都给空格。见 layoutPadBottom
    var padBottom = false { didSet { if padBottom != oldValue { setNeedsLayout() } } }
    /// build-48（用户 2026-11-05 草案三改）：iPhone 数字页的侧列排法（见 layoutNumSides）
    var numSides = false { didSet { if numSides != oldValue { setNeedsLayout() } } }
    /// 2026-12-12（用户）：字母页（page 0）。iPhone 竖屏时字母区按系统原生键盘的几何排（NativeGeometry.swift，三款共用）
    var nativeLetters = false { didSet { if nativeLetters != oldValue { setNeedsLayout() } } }
    /// 2026-12-12（用户）：长按弹出层「全 / 半」角标按这一页所处的中 / 英状态标（PopupBadge.forms）；控制器 setRows 前设
    var popupChinese = true
    /// 系统的“切换输入法”地球键必须是真按钮
    let globeButton = UIButton(type: .custom)

    private(set) var rows: [[Key]] = []
    private var caps: [[KeyCap]] = []
    private var active: [ObjectIdentifier: (r: Int, c: Int)] = [:]
    private var startY: [ObjectIdentifier: CGFloat] = [:]
    /// 1.0.1 邻键纠错：每个手指最后的位置（生效时用来判断按在键的哪一侧边缘）
    private var lastPt: [ObjectIdentifier: CGPoint] = [:]
    private var swiped: Set<ObjectIdentifier> = []
    private var spaceTouch: ObjectIdentifier?
    private var cursorMode = false
    private var cursorX: CGFloat = 0
    private var spaceTimer: Timer?
    private var repeatTimer: Timer?
    private let preview = KeyPreview()
    /// 长按弹出的选择条
    private var popup: AltPopup?
    private var popupTouch: ObjectIdentifier?
    private var popupAtKey = false       // 2026-12-13：开着的选择条是 @ 键的（Key.atKey）
    private var lpTimer: Timer?
    private var lpTouch: ObjectIdentifier?
    private var retTimer: Timer?
    private var retTouch: ObjectIdentifier?
    private var retFired: Set<ObjectIdentifier> = []
    var theme: Theme = .classic { didSet { applyTheme() } }
    /// 1.0.1 皮肤：空格键、回车键的整张图（nil = 无皮肤或皮肤没给这个部件）
    var skinSpace: UIImage? { didSet { if skinSpace !== oldValue { applyTheme() } } }
    var skinReturn: UIImage? { didSet { if skinReturn !== oldValue { applyTheme() } } }
    var skinLetter: UIImage? { didSet { if skinLetter !== oldValue { applyTheme() } } }
    var skinFunc: UIImage? { didSet { if skinFunc !== oldValue { applyTheme() } } }
    var skinPressed: UIImage? { didSet { if skinPressed !== oldValue { applyTheme() } } }
    var skinSpaceFill: UIColor? { didSet { if skinSpaceFill != oldValue { applyTheme() } } }
    var skinSpaceArt: ClosedRange<CGFloat> = 0...1 { didSet { if skinSpaceArt != oldValue { applyTheme() } } }
    /// build-59：字母键每键一张图（小写字母 → 图）；空 = 全用 skinLetter
    var skinLetterKeys: [Character: SkinLetterArt] = [:] {
        didSet { if skinLetterKeys.count != oldValue.count || skinLetterKeys.contains(where: { oldValue[$0.key] !== $0.value }) { applyTheme() } }
    }
    /// build-68（用户 2026-11-30 02:31）：123 页的花参照九宫格放大到 1.5 倍（花碰到数字时 frame(avoiding:) 会自动缩小）；按字母缓存，换皮肤时清掉
    private var bigArts: [Character: SkinLetterArt] = [:]
    private var bigArtsSource: [Character: SkinLetterArt] = [:]
    private func bigArt(_ ch: Character) -> SkinLetterArt? {
        guard let a = skinLetterKeys[ch] else { return nil }
        if bigArtsSource[ch] !== a { bigArtsSource[ch] = a; bigArts[ch] = nil }
        if let b = bigArts[ch] { return b }
        guard a.overlay else { return a }
        let b = SkinLetterArt(image: a.image, top: a.top, right: a.right, overlay: true, box: a.box, scale: 1.5)
        bigArts[ch] = b
        return b
    }
    static func letterChar(_ k: Key) -> Character? {
        guard case .char(let s) = k.kind, s.count == 1, let c = s.lowercased().first, c >= "a" && c <= "z" else { return nil }
        return c
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        addSubview(preview)
        preview.isHidden = true
        globeButton.backgroundColor = .clear
    }
    required init?(coder: NSCoder) { fatalError() }

    /// build-17：诊断用——有几个键、几个键的大小不是零
    var frameSummary: String {
        let all = caps.flatMap { $0 }
        return "\(all.filter { $0.frame.width > 1 && $0.frame.height > 1 }.count)/\(all.count)"
    }
    /// build-17：键盘重新出现时清掉没收尾的触摸状态
    func resetTouches() { cancelAll() }

    func setRows(_ r: [[Key]]) {
        cancelAll()
        caps.flatMap { $0 }.forEach { $0.removeFromSuperview() }
        rows = r
        caps = r.map { $0.map { KeyCap(key: $0) } }
        styledCount = -1                // 2026-12-12：新键要重新套圆角 / 阴影
        for c in caps.flatMap({ $0 }) { insertSubview(c, belowSubview: preview) }
        globeButton.removeFromSuperview()
        applyTheme()
        setNeedsLayout()
    }

    /// 更新某些键的文字而不重建（回车键的文字、shift 状态）
    func update(_ body: (KeyCap) -> Void) { caps.flatMap { $0 }.forEach(body) }

    private func applyTheme() {
        backgroundColor = .clear
        caps.flatMap { $0 }.forEach { c in
            c.theme = theme
            switch c.key.kind {
            case .space: c.skinArt = skinSpaceArt; c.skinBase = skinSpace == nil ? nil : skinFunc; c.skinFill = skinSpaceFill; c.skinImage = skinSpace; c.skinPressed = nil
            case .ret: c.skinBase = nil; c.skinFill = nil; c.skinImage = skinReturn; c.skinPressed = skinReturn == nil ? nil : skinPressed
            default:
                c.skinBase = nil
                c.skinFill = nil
                c.skinImage = c.key.special ? skinFunc : skinLetter
                c.skinPressed = c.skinImage == nil ? nil : skinPressed
            }
            c.skinLetterArt = c.key.special ? nil : Self.letterChar(c.key).flatMap { skinLetterKeys[$0] }
        }
        // build-68（用户 2026-11-30）：数字 / 符号页（123）也配木棉花，参照九宫格（放大 1.5 倍）：非功能键按所在行、行内位置借同位置字母键的花
        // （第 1 行 1～0 ↔ q～p，第 2 行 ↔ a～l，第 3 行 ↔ z～m，超出就循环）；字母页不受影响（已有自己的花）
        if !skinLetterKeys.isEmpty {
            let qwerty: [[Character]] = [Array("qwertyuiop"), Array("asdfghjkl"), Array("zxcvbnm")]
            for (i, row) in caps.prefix(3).enumerated() {
                // 2026-12-10：字母页第二行的「;」（微软 / 搜狗 / 紫光双拼）不借花——字母行里不借
                if row.contains(where: { Self.letterChar($0.key) != nil }) { continue }
                let plain = row.filter { !$0.key.special && $0.key.kind != .space && $0.key.kind != .ret && !$0.key.numRow }   // 2026-12-10：字母页数字行不借花
                for (j, c) in plain.enumerated() where c.skinLetterArt == nil && c.skinImage != nil {
                    let letters = qwerty[i]
                    c.skinLetterArt = bigArt(letters[j % letters.count])
                }
            }
        }
        preview.backgroundColor = theme.key.withAlphaComponent(1)      // 2026-12-07 整图皮肤键面半透明，放大预览要不透明
        preview.label.textColor = theme.keyText
        preview.layer.shadowColor = theme.shadow.cgColor
    }

    // MARK: layout
    private let hGap: CGFloat = 6, vGap: CGFloat = 10, side: CGFloat = 4

    /// 2026-12-07 整图皮肤：排完键后通知控制器重画磨砂形状（nil = 没有整图皮肤）
    var onLayout: (() -> Void)?
    /// 看得见的键在 v 坐标里的位置和圆角（磨砂形状用）
    func frostRects(in v: UIView) -> [(rect: CGRect, radius: CGFloat)] {
        caps.joined().filter { !$0.isHidden && $0.alpha > 0.01 && $0.frame.width > 1 && $0.frame.height > 1 }
            .map { (rect: $0.convert($0.bounds, to: v), radius: $0.layer.cornerRadius) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        defer { onLayout?() }
        guard !rows.isEmpty else { return }
        // build-31：iOS 27 测试版有第三方键盘因尺寸算出 NaN 崩溃——宽高不正常时先不排，等下一次正常的 layout
        guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 40, bounds.height > 20 else { return }
        let nm = nativeMetrics()
        applyNativeStyle(nm)          // 2026-12-12：iPhone 竖屏所有页的键圆角 / 阴影跟原生（横屏、iPad 还原 5 / 1pt 阴影）
        if nativeLetters, let m = nm, layoutNative(m) { return }
        if padStagger, layoutPadStagger() { return }
        if numSides, layoutNumSides() { return }
        let rowH = NqSafe.v((bounds.height - vGap / 2) / CGFloat(rows.count))
        let maxUnits = max(1, rows.map { $0.reduce(0) { $0 + $1.width } }.max() ?? 10)
        let unitW = NqSafe.v(min(maxUnitWidth, (bounds.width - side * 2 - hGap * (maxUnits - 1)) / maxUnits))
        // 整个键盘居中；键太宽时（iPad）两边留空
        let fullW = maxUnits * unitW + (maxUnits - 1) * hGap
        let left = max(side, (bounds.width - fullW) / 2)
        for (ri, row) in rows.enumerated() {
            let units = row.reduce(0) { $0 + $1.width }
            // 宽键本身吃掉了 (width-1) 个缝，所以整行占的宽度是 units 个键 + (units-1) 个缝
            let rowW = units * unitW + (units - 1) * hGap
            var x: CGFloat
            var stretch: CGFloat = 0
            if units < maxUnits - 0.01 && rowContainsOnlyChars(row) {
                x = (bounds.width - rowW) / 2          // 第二行字母居中
            } else {
                x = left
                stretch = (bounds.width - left * 2 - rowW) / max(1, CGFloat(row.count))
            }
            let y = CGFloat(ri) * rowH + vGap / 2
            if layoutShiftRow(ri, row, y: y, rowH: rowH, unitW: unitW, left: left) { continue }
            for (ci, k) in row.enumerated() {
                let w = k.width * unitW + (k.width - 1) * hGap + stretch
                let f = NqSafe.rect(CGRect(x: x, y: y, width: w, height: rowH - vGap))
                caps[ri][ci].frame = f
                if case .globe = k.kind {
                    globeButton.frame = f
                    if globeButton.superview == nil { addSubview(globeButton) }
                }
                x += w + hGap
            }
        }
        if padBottom { layoutPadBottom(rowH: rowH, unitW: unitW, left: left) }
    }

    /// build-35（用户 2026-10-31）：iPad 字母页底行。左边几个键按“5 个键位宽的空格居中”时的左半边平分——
    /// 中文、英文状态一样，切换时 中英 键不挪位置；右边最后一个（回车）宽度 = 中文状态右半边对半分；
    /// 右边其余的键：只有一个（中文的「符」）时和回车一样宽，多个（英文的 符 . /）时各约 0.75 个字母键宽；剩下的全给空格。
    /// 2026-12-12：iPhone 竖屏的原生几何数值（iPad、横屏、Duo 内屏等宽屏 = nil）
    private func nativeMetrics() -> NativeGeometry.Metrics? {
        let sc = window?.windowScene?.screen.bounds ?? UIScreen.main.bounds
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        guard NativeGeometry.applies(isPad: pad, screenWidth: sc.width, screenHeight: sc.height) else { return nil }
        let os = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        return NativeGeometry.metrics(screenWidth: sc.width, screenHeight: sc.height, osMajor: os)
    }

    private var styleApplied: NativeGeometry.Metrics?
    private var styledCount = -1
    /// 圆角、键底阴影：原生数值（nil = 还原 KeyCap 默认 5 / 1pt 阴影）
    private func applyNativeStyle(_ m: NativeGeometry.Metrics?) {
        let n = caps.reduce(0) { $0 + $1.count }
        guard m?.radius != styleApplied?.radius || m?.shadow != styleApplied?.shadow || m?.continuousCorners != styleApplied?.continuousCorners
                || n != styledCount || (m == nil) != (styleApplied == nil) else { return }
        styleApplied = m; styledCount = n
        let r = m?.radius ?? 5
        let off = CGSize(width: 0, height: (m?.shadow ?? true) ? 1 : 0)
        let cont = m?.continuousCorners ?? false
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for c in caps.joined() {
            c.layer.cornerRadius = r
            if #available(iOS 13.0, *) { c.layer.cornerCurve = cont ? .continuous : .circular }
            c.layer.shadowOffset = off
            c.setNeedsLayout()
        }
        CATransaction.commit()
    }

    /// 2026-12-12：屏幕像素倍数（2 / 3），原生几何按它取整到像素（NativeGeometry.frames 的 scale）
    private var pixelScale: CGFloat {
        if let s = window?.windowScene?.screen.scale, s > 0 { return s }
        return traitCollection.displayScale > 0 ? traitCollection.displayScale : UIScreen.main.scale
    }

    /// 2026-12-12：iPhone 竖屏字母页按原生几何排。行的样子不认识（不该发生）时返回 false，按旧办法排。
    private func layoutNative(_ m: NativeGeometry.Metrics) -> Bool {
        guard rows.count >= 4 else { return false }
        var kinds: [NativeGeometry.RowKind] = []
        for (ri, row) in rows.enumerated() {
            if ri == rows.count - 1 { kinds.append(.bottom); continue }
            let chars = row.allSatisfy { k in if case .char = k.kind { return k.width == 1 } else { return false } }
            if chars && row.count <= 10 { kinds.append(.letters); continue }
            if row.count >= 3, row.first?.kind == .shift || row.first?.kind == .symPanel, row.last?.kind == .backspace,
               row[1..<(row.count - 1)].allSatisfy({ k in if case .char = k.kind { return k.width == 1 } else { return false } }) {
                kinds.append(.shiftRow); continue
            }
            return false
        }
        guard let fr = NativeGeometry.frames(width: bounds.width, height: bounds.height,
                                             rows: rows.map { $0.map { $0.width } }, kinds: kinds, metrics: m,
                                             scale: pixelScale) else { return false }
        for (ri, row) in fr.enumerated() {
            for (ci, f) in row.enumerated() {
                let r = NqSafe.rect(f)
                caps[ri][ci].frame = r
                if case .globe = rows[ri][ci].kind {
                    globeButton.frame = r
                    if globeButton.superview == nil { addSubview(globeButton) }
                }
            }
        }
        return true
    }

    /// （以下原有）iPad 字母页底行
    private func layoutPadBottom(rowH: CGFloat, unitW: CGFloat, left: CGFloat) {
        let ri = rows.count - 1
        let bottom = rows[ri]
        guard let si = bottom.firstIndex(where: { $0.kind == .space }), si > 0, si < bottom.count - 1 else { return }
        let pitch = unitW + hGap
        let y = CGFloat(ri) * rowH + vGap / 2
        let h = NqSafe.v(rowH - vGap)
        let rightEdge = bounds.width - left
        func put(_ ci: Int, _ x: CGFloat, _ w: CGFloat) {
            let f = NqSafe.rect(CGRect(x: x, y: y, width: w, height: h))
            caps[ri][ci].frame = f
            if case .globe = caps[ri][ci].key.kind {
                globeButton.frame = f
                if globeButton.superview == nil { addSubview(globeButton) }
            }
        }
        let refSpace = 5 * pitch - hGap
        let side = (rightEdge - left - refSpace) / 2 - hGap        // 中文状态下空格两边各自的宽度
        let leftN = CGFloat(si)
        let lw = (side - (leftN - 1) * hGap) / leftN
        guard lw > 20 else { return }
        let retW = (side - hGap) / 2
        let rest = Array((si + 1)..<(bottom.count - 1))
        let otherW = rest.count <= 1 ? retW : min(retW, unitW * 0.75)
        let rightW = retW + CGFloat(rest.count) * (otherW + hGap)
        let spaceX = left + side + hGap
        let spaceW = rightEdge - rightW - hGap - spaceX
        guard spaceW > unitW else { return }
        for ci in 0..<si { put(ci, left + CGFloat(ci) * (lw + hGap), lw) }
        put(si, spaceX, spaceW)
        var x = spaceX + spaceW + hGap
        for ci in rest { put(ci, x, otherW); x += otherW + hGap }
        put(bottom.count - 1, x, rightEdge - x)
    }

    /// build-14（参考百度）：字母第三行 = shift 贴最左、删除贴最右，中间 Z～M 按字母键原宽居中，
    /// shift 和 Z 之间留出空隙。屏幕太窄放不下时返回 false，按普通方式排。
    private func layoutShiftRow(_ ri: Int, _ row: [Key], y: CGFloat, rowH: CGFloat, unitW: CGFloat, left: CGFloat) -> Bool {
        // build-30：中间允许 iPad 中文第三排的「、」「。」「，」（.punct）
        guard row.count > 2, row.first?.kind == .shift || row.first?.kind == .symPanel, row.last?.kind == .backspace,
              row[1..<(row.count - 1)].allSatisfy({ k in
                  switch k.kind { case .char, .punct: return true; default: return false }
              }) else { return false }
        func wOf(_ k: Key) -> CGFloat { k.width * unitW + (k.width - 1) * hGap }
        let mid = row[1..<(row.count - 1)]
        let mu = mid.reduce(0) { $0 + $1.width }
        let midW = mu * unitW + (mu - 1) * hGap
        let shiftW = wOf(row[0]), backW = wOf(row[row.count - 1])
        var x = (bounds.width - midW) / 2
        let rightEdge = bounds.width - left
        if x < left + shiftW + hGap || x + midW + hGap > rightEdge - backW {
            // build-30：居中放不下时，中间这段放在 shift 和退格之间，两边空隙一样大；连这样都放不下才按普通方式排
            let free = rightEdge - backW - (left + shiftW) - midW
            guard free >= hGap * 2 - 0.5 else { return false }   // build-35：iPad 中文第三排正好放满（差一点浮点误差也算放得下）
            x = left + shiftW + free / 2
        }
        let h = rowH - vGap
        caps[ri][0].frame = NqSafe.rect(CGRect(x: left, y: y, width: shiftW, height: h))
        caps[ri][row.count - 1].frame = NqSafe.rect(CGRect(x: rightEdge - backW, y: y, width: backW, height: h))
        for ci in 1..<(row.count - 1) {
            let w = wOf(row[ci])
            caps[ri][ci].frame = NqSafe.rect(CGRect(x: x, y: y, width: w, height: h))
            x += w + hGap
        }
        return true
    }

    /// build-31（用户 2026-10-29）：iPad 中文字母页斜排。每排按 11 个键位的格子排（第一排 Q～P + 「、」正好 11 个）：
    ///  - 第一排从左边顶格开始；第二排退半格（A 在 Q、W 之间）；第三排再退半格（Z 在 A、S 之间，M 落在 J、K 之间），
    ///    shift 占 Z 左边那一格，Z～M 之后的键各占一格，最后一个键（退格）一直拉到右边；
    ///  - 前三排每排最后一个键拉到右边对齐；
    ///  - 底行：空格居中，空格左边的键平分左边、右边的键平分右边。
    /// 行数 / 键不符合时返回 false，按普通方式排。
    private func layoutPadStagger() -> Bool {
        guard rows.count == 4, rows[2].first?.kind == .shift,
              let si = rows[3].firstIndex(where: { $0.kind == .space }) else { return false }
        let W = bounds.width
        let edge: CGFloat = 3
        let pitch = (W - edge * 2 + hGap) / 11            // 一个键位（键宽 + 缝）
        let keyW = pitch - hGap
        guard pitch.isFinite, keyW > 8 else { return false }
        let rowH = NqSafe.v((bounds.height - vGap / 2) / 4)
        let h = NqSafe.v(rowH - vGap)
        let rightEdge = W - edge
        func put(_ ri: Int, _ ci: Int, _ x: CGFloat, _ w: CGFloat) {
            let f = NqSafe.rect(CGRect(x: x, y: CGFloat(ri) * rowH + vGap / 2, width: w, height: h))
            caps[ri][ci].frame = f
            if case .globe = caps[ri][ci].key.kind {
                globeButton.frame = f
                if globeButton.superview == nil { addSubview(globeButton) }
            }
        }
        // 第一、二排
        for ri in 0..<2 {
            let row = rows[ri]
            var x = edge + CGFloat(ri) * pitch / 2
            for ci in row.indices {
                let w = ci == row.count - 1 ? max(keyW, rightEdge - x) : keyW
                put(ri, ci, x, w)
                x += pitch
            }
        }
        // 第三排：shift 占左边一格（顶格到 Z 前面），Z 从第 1 格开始
        let r3 = rows[2]
        put(2, 0, edge, keyW)
        var x = edge + pitch
        for ci in 1..<r3.count {
            let w = ci == r3.count - 1 ? max(keyW, rightEdge - x) : keyW
            put(2, ci, x, w)
            x += pitch
        }
        // 底行：空格居中
        let bottom = rows[3]
        let leftN = CGFloat(si), rightN = CGFloat(bottom.count - si - 1)
        var spaceW = 5 * pitch - hGap
        // 两边的键至少要有一个键位宽的 0.8
        let minSide = max(leftN, rightN) * (keyW * 0.8 + hGap)
        spaceW = min(spaceW, W - edge * 2 - minSide * 2)
        guard spaceW > keyW else { return false }
        let spaceX = (W - spaceW) / 2
        let leftArea = spaceX - hGap - edge
        if leftN > 0 {
            let w = (leftArea - (leftN - 1) * hGap) / leftN
            for ci in 0..<si { put(3, ci, edge + CGFloat(ci) * (w + hGap), w) }
        }
        put(3, si, spaceX, spaceW)
        if rightN > 0 {
            let x0 = spaceX + spaceW + hGap
            let w = (rightEdge - x0 - (rightN - 1) * hGap) / rightN
            for (k, ci) in ((si + 1)..<bottom.count).enumerated() { put(3, ci, x0 + CGFloat(k) * (w + hGap), w) }
        }
        return true
    }

    /// build-48（用户 2026-11-05 草案三改）：iPhone 数字页。键盘分五列等宽（每列 = 2 个字母键宽 + 1 个缝，和 build-47 的
    /// 数字键一样宽），数字在中间三列，左右各一列，数字整体居中：
    ///   · 中间三列、右列：按 4 行排，行高、上下位置和 build-47 的四行数字页完全相同；
    ///   · 左列（rows 每行第 0 个键 + 最后一行的「返回」）：5 个键平分同样的总高度（每格 = 4/5 行高），第一键与第一行同顶，
    ///     最后一键与第四行同底；最后一行有地球键时，「返回」与地球键左右各占一半。
    /// rows 必须是 [左, 1, 2, 3, 退格] [左, 4, 5, 6, %] [左, 7, 8, 9, 符] [左, 空格, 0, ., 回车] [返回(, 地球)]，否则返回 false，按普通方式排。
    private func layoutNumSides() -> Bool {
        guard rows.count == 5, rows[0..<4].allSatisfy({ $0.count == 5 }),
              let fr = NumSidesLayout.frames(width: bounds.width, height: bounds.height, maxUnitWidth: maxUnitWidth,
                                             hGap: hGap, vGap: vGap, side: side, lastCount: rows[4].count),
              fr.count == 5, fr[4].count == rows[4].count else { return false }
        for (ri, row) in fr.enumerated() {
            for (ci, f) in row.enumerated() {
                let r = NqSafe.rect(f)
                caps[ri][ci].frame = r
                if case .globe = caps[ri][ci].key.kind {
                    globeButton.frame = r
                    if globeButton.superview == nil { addSubview(globeButton) }
                }
            }
        }
        return true
    }

    private func rowContainsOnlyChars(_ row: [Key]) -> Bool {
        row.allSatisfy { if case .char = $0.kind { return true }; return false }
    }

    // MARK: touches
    private func keyAt(_ p: CGPoint) -> (r: Int, c: Int)? {
        var best: (Int, Int)?
        var bestD = CGFloat.greatestFiniteMagnitude
        for (ri, row) in caps.enumerated() {
            for (ci, cap) in row.enumerated() {
                if case .globe = cap.key.kind { continue }
                let f = cap.frame.insetBy(dx: -hGap / 2, dy: -vGap / 2)
                if f.contains(p) { return (ri, ci) }
                let dx = max(f.minX - p.x, 0, p.x - f.maxX), dy = max(f.minY - p.y, 0, p.y - f.maxY)
                let d = dx * dx + dy * dy
                if d < bestD { bestD = d; best = (ri, ci) }
            }
        }
        return bestD < 400 ? best.map { (r: $0.0, c: $0.1) } : nil
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // build-17：见 T9View.hitTest——重写后必须自己跳过隐藏的视图
        guard !isHidden, isUserInteractionEnabled, alpha > 0.01 else { return nil }
        if globeButton.superview != nil, globeButton.frame.contains(point) { return globeButton }
        return bounds.contains(point) ? self : nil
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        NqDiag.touched("26键", key: touches.first.flatMap { keyAt($0.location(in: self)) }.map { caps[$0.r][$0.c].key.label })
        for t in touches {
            guard let k = keyAt(t.location(in: self)) else { continue }
            // 快速连打：前一个还没抬起的键先算按下
            if let sid = spaceTouch, active[sid] != nil {     // 正在按着空格时又按了别的键
                if cursorMode, let old = active[sid] { press(old, false); active[sid] = nil; startY[sid] = nil }
                endSpace()
            }
            for (id, old) in active where caps[old.r][old.c].key.kind != .backspace {
                if retFired.remove(id) != nil {
                    press(old, false)                      // 长按回车已经换过行了
                } else if id == popupTouch {
                    press(old, false)
                    commitPopup()
                } else if swiped.remove(id) != nil, let alt = caps[old.r][old.c].key.alt {
                    press(old, false)
                    onKey?(Key(kind: .symbol(alt), label: alt))
                } else {
                    fire(old, at: lastPt[id])
                }
                active[id] = nil; startY[id] = nil; lastPt[id] = nil
            }
            cancelLongPress()
            cancelRetLong()
            active[ObjectIdentifier(t)] = k
            startY[ObjectIdentifier(t)] = t.location(in: self).y
            lastPt[ObjectIdentifier(t)] = t.location(in: self)
            press(k, true)
            startLongPress(ObjectIdentifier(t), k)
            if caps[k.r][k.c].key.kind == .ret { startRetLong(ObjectIdentifier(t), k) }
            onKeyDown?(caps[k.r][k.c].key)
            if caps[k.r][k.c].key.kind == .backspace {
                onKey?(caps[k.r][k.c].key)
                startRepeat(caps[k.r][k.c].key)
            }
            if caps[k.r][k.c].key.kind == .space {
                spaceTouch = ObjectIdentifier(t)
                cursorMode = false
                cursorX = t.location(in: self).x
                spaceTimer?.invalidate()
                spaceTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
                    self?.cursorMode = true
                }
            }
        }
    }

    private func endSpace() {
        spaceTimer?.invalidate(); spaceTimer = nil
        spaceTouch = nil
        cursorMode = false
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let id = ObjectIdentifier(t)
            guard let old = active[id], caps[old.r][old.c].key.kind != .backspace else { continue }
            lastPt[id] = t.location(in: self)
            if id == popupTouch, let p = popup {
                p.select(atX: t.location(in: self).x)
                continue
            }
            if id == spaceTouch {
                // 空格：长按后（或直接横着滑开）左右移动光标，每 10pt 一个字
                let x = t.location(in: self).x
                if !cursorMode && abs(x - cursorX) > 16 { cursorMode = true; cursorX += x > cursorX ? 6 : -6 }
                if cursorMode {
                    let steps = Int((x - cursorX) / 10)
                    if steps != 0 { onCursor?(steps); cursorX += CGFloat(steps) * 10 }
                }
                continue
            }
            // 上滑超过 18pt：输入键上的小字
            // build-31（用户 2026-10-29）：iPad 上往下拉也算（iPad 系统键盘是下拉输入键上的灰字）
            if let y0 = startY[id], y0 - t.location(in: self).y > 18 || (downSwipe && t.location(in: self).y - y0 > 18),
               let alt = caps[old.r][old.c].key.alt {
                if !swiped.contains(id) {
                    swiped.insert(id)
                    preview.label.text = alt
                    if let n = theme.number { preview.label.textColor = n }      // 2026-12-13 彩色主题：上滑出的数字用 numberColor
                    if id == lpTouch { cancelLongPress() }
                }
                continue
            }
            guard !swiped.contains(id), !retFired.contains(id), let k = keyAt(t.location(in: self)), k != old else { continue }
            if id == retTouch { cancelRetLong() }
            press(old, false)
            active[id] = k
            press(k, true)
            if id == lpTouch { cancelLongPress(); startLongPress(id, k) }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let id = ObjectIdentifier(t)
            guard let k = active[id] else { continue }
            active[id] = nil
            startY[id] = nil
            lastPt[id] = nil
            if id == lpTouch { cancelLongPress() }
            if id == retTouch { cancelRetLong() }
            if retFired.remove(id) != nil { press(k, false); continue }
            if id == popupTouch {
                press(k, false)
                swiped.remove(id)
                commitPopup()
                continue
            }
            if id == spaceTouch {
                let moved = cursorMode
                endSpace()
                if moved { press(k, false); continue }
            }
            if swiped.remove(id) != nil, let alt = caps[k.r][k.c].key.alt {
                press(k, false)
                onKey?(Key(kind: .symbol(alt), label: alt))
                continue
            }
            if caps[k.r][k.c].key.kind == .backspace { stopRepeat(); press(k, false) } else { fire(k, at: t.location(in: self)) }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            if let k = active.removeValue(forKey: ObjectIdentifier(t)) { press(k, false) }
            startY[ObjectIdentifier(t)] = nil
            lastPt[ObjectIdentifier(t)] = nil
            swiped.remove(ObjectIdentifier(t))
            if ObjectIdentifier(t) == spaceTouch { endSpace() }
            if ObjectIdentifier(t) == lpTouch { cancelLongPress() }
            if ObjectIdentifier(t) == retTouch { cancelRetLong() }
            retFired.remove(ObjectIdentifier(t))
            if ObjectIdentifier(t) == popupTouch { closePopup() }
        }
        stopRepeat()
    }

    private func fire(_ k: (r: Int, c: Int), at p: CGPoint? = nil) {
        press(k, false)
        if let p { reportCharTap(k, at: p) }
        onKey?(caps[k.r][k.c].key)
    }

    /// 1.0.1 邻键纠错：小写单字母键生效时，告诉控制器触点落在键的哪一侧边缘、那一侧同排紧挨的是哪个字母键
    private func reportCharTap(_ k: (r: Int, c: Int), at p: CGPoint) {
        guard let cb = onCharTap, k.r < caps.count, k.c < caps[k.r].count else { return }
        func letter(_ key: Key) -> Character? {
            guard case .char(let s) = key.kind, s.count == 1, let ch = s.lowercased().first, AdjacentKey.isLetter(ch) else { return nil }
            return ch
        }
        let row = caps[k.r]
        guard let me = letter(row[k.c].key) else { return }
        let f = row[k.c].frame
        let l = k.c > 0 ? letter(row[k.c - 1].key) : nil
        let r = k.c + 1 < row.count ? letter(row[k.c + 1].key) : nil
        cb(AdjacentKey.tap(letter: me, x: Double(p.x), minX: Double(f.minX), width: Double(f.width), left: l, right: r))
    }

    private func cancelAll() {
        for (_, k) in active where k.r < caps.count && k.c < caps[k.r].count { press(k, false) }
        active.removeAll()
        startY.removeAll(); swiped.removeAll(); lastPt.removeAll()
        endSpace()
        stopRepeat()
        cancelLongPress()
        cancelRetLong()
        retFired.removeAll()
        closePopup()
    }

    // MARK: 长按回车 = 换行（build-13）
    private func startRetLong(_ id: ObjectIdentifier, _ k: (r: Int, c: Int)) {
        cancelRetLong()
        retTouch = id
        retTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            guard let self, self.retTouch == id, let cur = self.active[id], cur == k else { return }
            self.retTimer = nil
            self.retTouch = nil
            self.retFired.insert(id)
            // 小提示：键上方冒一个“换行”气泡，松手消失
            let f = self.caps[k.r][k.c].frame
            let w: CGFloat = max(64, f.width), h = f.height + 8
            var pf = CGRect(x: f.midX - w / 2, y: f.minY - h - 4, width: w, height: h)
            pf.origin.x = min(max(pf.minX, 0), self.bounds.width - w)
            self.preview.frame = pf
            self.preview.setArt(nil)
            self.preview.label.text = "↵ 换行"
            self.preview.label.textColor = self.theme.keyText
            self.preview.isHidden = false
            self.onReturnLong?()
        }
    }

    private func cancelRetLong() {
        retTimer?.invalidate(); retTimer = nil
        retTouch = nil
    }

    // MARK: 长按选择
    private func startLongPress(_ id: ObjectIdentifier, _ k: (r: Int, c: Int)) {
        let direct = caps[k.r][k.c].key.longText
        guard caps[k.r][k.c].key.alts.count > 1 || direct != nil else { return }
        lpTouch = id
        lpTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            guard let self, self.lpTouch == id, let cur = self.active[id], cur == k, !self.swiped.contains(id) else { return }
            self.lpTimer = nil
            if let t = direct {
                // 2026-12-10 @键短语（只设了一个）：长按到时直接上屏，松手不再出 @（同长按回车：记进 retFired，松手只收起按下态）
                self.lpTouch = nil
                self.retFired.insert(id)
                self.preview.isHidden = true
                self.onKey?(Key(kind: .symbol(t), label: t))
                return
            }
            self.openPopup(id, k)
        }
    }

    private func cancelLongPress() {
        lpTimer?.invalidate(); lpTimer = nil
        lpTouch = nil
    }

    private func openPopup(_ id: ObjectIdentifier, _ k: (r: Int, c: Int)) {
        closePopup()
        let cap = caps[k.r][k.c]
        let f = cap.frame
        // build-13：.com / .com.cn 这类多字母选项格子宽一点
        // 2026-12-10 @键短语：选项里有邮箱这种长文字时，那几格按文字量宽（AltPopup.cellWidths），其余照旧
        let wide = cap.key.altWide
        let cw = cap.key.alts.enumerated().contains(where: { $1.count > 2 && !wide.contains($0) }) ? 54 : max(30, min(f.width, 44))
        let sel = max(0, min(cap.key.alts.count - 1, cap.key.altDefault))
        let p = AltPopup(choices: cap.key.alts, cellW: cw, theme: theme, selected: sel, wide: wide, maxWidth: bounds.width,
                         chinese: popupChinese)
        let w = p.preferredWidth, h = f.height + 8
        var x = f.midX - p.cellWidth(sel) / 2 - p.cellX(sel)   // 默认选中的格子对准按键
        x = min(max(x, 0), bounds.width - w)
        p.frame = CGRect(x: x, y: f.minY - h - 2, width: w, height: h)
        addSubview(p)
        popup = p
        popupTouch = id
        popupAtKey = cap.key.atKey
        preview.isHidden = true
        lpTouch = nil
    }

    private func closePopup() {
        popup?.removeFromSuperview(); popup = nil
        popupTouch = nil
    }

    private func commitPopup() {
        guard let p = popup else { closePopup(); return }
        let s = p.choices[p.selected]
        closePopup()
        // build-8：长按选出来的一律直接上屏（小写字母也不进五笔编码），正在打的编码先上屏
        var picked = Key(kind: .symbol(s), label: s)
        picked.atKey = popupAtKey
        onKey?(picked)
    }

    private func press(_ k: (r: Int, c: Int), _ on: Bool) {
        let cap = caps[k.r][k.c]
        cap.pressed = on
        var showPreview = false
        if case .char(let s) = cap.key.kind, s.count <= 2 { showPreview = true }
        if case .punct = cap.key.kind { showPreview = true }
        // build-50（用户 2026-11-10 定）：点按放大气泡只留给 iPhone 的字母和标点（手指会挡住键）；
        // 数字键（含数字键盘）两种设备都不弹，iPad 所有键都不弹——只按 theme.keyPressed 原地加深，和系统键盘一致。长按选字的 AltPopup 不变。
        if case .char(let s) = cap.key.kind, !s.isEmpty, s.allSatisfy({ $0.isASCII && $0.isNumber }) { showPreview = false }
        if UIDevice.current.userInterfaceIdiom == .pad { showPreview = false }
        if on && showPreview && popup == nil {
            let f = cap.frame
            let w = f.width + 16, h = f.height + 12
            var pf = CGRect(x: f.midX - w / 2, y: f.minY - h - 4, width: w, height: h)
            pf.origin.x = min(max(pf.minX, 0), bounds.width - w)
            preview.frame = pf
            preview.setArt(cap.skinLetterArt)
            preview.label.text = cap.previewText
            preview.label.textColor = theme.letterColor(cap.key.kind) ?? theme.keyText    // 2026-12-13 彩色主题：放大气泡里的字母同列色
            preview.isHidden = false
        } else if !on {
            preview.isHidden = true
        }
    }

    #if DEBUG
    /// build-59 截图用：按住标签为 ch（不分大小写）的键，不松手
    func debugPress(_ ch: String) {
        for (r, row) in caps.enumerated() {
            for (c, cap) in row.enumerated() where cap.key.label.lowercased() == ch.lowercased() { press((r, c), true); return }
        }
    }
    /// build-60 截图用：点一下标签为 ch 的键（" " = 空格），走和真按一样的 onKey
    func debugTap(_ ch: String) {
        for row in caps {
            for cap in row {
                let hit = ch == " " ? cap.key.kind == .space : cap.key.label.lowercased() == ch.lowercased()
                if hit { onKey?(cap.key); return }
            }
        }
    }
    #endif

    private func startRepeat(_ k: Key) {
        stopRepeat()
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
                self?.onKey?(k)
            }
        }
    }
    private func stopRepeat() { repeatTimer?.invalidate(); repeatTimer = nil }
}

/// build-17：真机排查用的触摸记录，显示在设置页“关于”。
/// target = 按键区最近一次触摸落到的视图（类名），view = 收到 touchesBegan 的键盘（26键 / 九宫格）和次数，
/// key = 最近交给 handle() 的键。用户读出来就能知道触摸被谁收走了。
enum NqDiag {
    static var target = "—"          // 按键区最近一次触摸落到的视图类名
    static var point = "—"           // 那次触摸的位置（按键区内坐标）
    static var view = "—"            // 收到 touchesBegan 的键盘（26键 / 九宫格）
    static var viewCount = 0
    static var resolved = "—"        // 那个键盘把触摸解析成哪个键（“无”= 落在键外）
    static var key = "—"             // 最近交给 handle() 的键
    static var keyCount = 0
    static var mode = "—"            // 现在的布局（26键 / 九宫格，第几页）
    static var frames = "—"          // 26 键 / 九宫格 各有几个非零大小的键
    static var check = "自检未运行"
    static func touched(_ v: String, key k: String?) {
        if v != view { viewCount = 0 }
        view = v; viewCount += 1
        resolved = k.map { $0.isEmpty ? "(无字键)" : $0 } ?? "无"
    }
    static func handled(_ k: Key) {
        keyCount += 1
        switch k.kind {
        case .char(let c): key = c
        case .space: key = "空格"
        case .backspace: key = "删除"
        case .ret: key = "回车"
        default: key = k.label.isEmpty ? "\(k.kind)" : k.label
        }
    }
    static var line: String {
        "诊断：\(mode) · 键框 \(frames)\n触摸 \(point) → \(target) → \(view)×\(viewCount) 解析 \(resolved)\n上屏键 \(key)×\(keyCount) · \(check)"
    }
}

/// build-17：键盘内容容器。只多做一件事：记下按键区的触摸落到了哪个视图（不改变命中结果）
final class TouchDiagView: UIView {
    var shouldRecord: ((CGPoint) -> Bool)?
    /// build-18：某些点改交给别的视图（「青」标志下沿让给第一排键）。返回 nil = 照常
    var redirect: ((CGPoint) -> UIView?)?
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let v = redirect?(point) ?? super.hitTest(point, with: event)
        if event?.type == .touches, shouldRecord?(point) ?? false {
            NqDiag.point = "(\(Int(point.x)),\(Int(point.y)))"
            if let v {
                var name = String(describing: type(of: v))
                if v.isHidden { name += "(隐藏)" }
                NqDiag.target = name
            } else {
                NqDiag.target = "无"
            }
        }
        return v
    }
    /// build-67：之后才加进来的面板（展开候选、符号、常用语、设置、菜单等）也关掉 iOS 26+ 滚动边缘模糊；
    /// build-65 只在 applyTheme 时扫一遍，后开的面板没覆盖到（iPhone iOS 27 上会整行糊）
    override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        KeyboardViewController.noEdgeBlur(subview)
    }
}

/// build-31：排版尺寸防护。iOS 27.2 测试版上有第三方键盘因宽高算出 NaN / 无穷崩溃（CALayer 拿到 NaN 会直接抛异常），
/// 所有自己算的宽高都先过一遍：非有限数 → 0，负数 → 0。
enum NqSafe {
    static func v(_ x: CGFloat) -> CGFloat { x.isFinite ? max(0, x) : 0 }
    static func rect(_ r: CGRect) -> CGRect {
        let x = r.origin.x.isFinite ? r.origin.x : 0, y = r.origin.y.isFinite ? r.origin.y : 0
        return CGRect(x: x, y: y, width: v(r.width), height: v(r.height)).integral
    }
}
