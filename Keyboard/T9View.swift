import UIKit

/// build-15：中文九宮格鍵盤（設定 → 中文鍵盤佈局 → 九宮格）。參考百度九宮格。三種排法（跟當前方案走，2026-11-28 批次 A）：
///
///   倉頡類（倉頡 / 倉頡三代 / 速成）       粵拼                                 注音（傳統手機注音排法）
///   ┌────┬────┬────┬────┬────┐        ┌────┬────┬────┬────┬────┐        ┌────┬────┬────┬────┬────┐
///   │左欄│，。│ABC │DEF │ ⌫  │        │左欄│，。│ABC │DEF │ ⌫  │        │左欄│ㄅㄆ│ㄉㄊ│ㄍㄎ│ ⌫  │
///   │    ├────┼────┼────┼────┤        │    ├────┼────┼────┼────┤        │    ├────┼────┼────┼────┤
///   │    │GHI │JKL │MNO │重輸│        │    │GHI │JKL │MNO │重輸│        │    │ㄐㄑ│ㄓㄔ│ㄗㄘ│聲調│
///   │    ├────┼────┼────┼────┤        │    ├────┼────┼────┼────┤        │    ├────┼────┼────┼────┤
///   │    │PQRS│TUV │WXYZ│回車│        │    │PQRS│TUV │WXYZ│聲調│        │    │ㄧㄨ│ㄚㄛ│ㄞㄟ│ㄢㄣ│
///   ├────┼────┼────┼────┤（兩 │        ├────┼────┼────┼────┼────┤        ├────┼────┼────┼────┼────┤
///   │ 符 │123 │空格│中英│ 行）│        │ 符 │123 │空格│中英│回車│        │ 符 │123 │空格│中英│回車│
///   └────┴────┴────┴────┴────┘        └────┴────┴────┴────┴────┘        └────┴────┴────┴────┴────┘
///
///   左欄：沒打字時是常用標點；打字時是可能的編碼（倉頡）/ 下一個音節（注音、粵拼），點一個就定下來。
///   注音：1 ㄅㄆㄇㄈ 2 ㄉㄊㄋㄌ 3 ㄍㄎㄏ 4 ㄐㄑㄒ 5 ㄓㄔㄕㄖ 6 ㄗㄘㄙ 7 ㄧㄨㄩ 8 ㄚㄛㄜㄝ 9 ㄞㄟㄠㄡ 0 ㄢㄣㄤㄥㄦ；
///         九宮格只有 9 格，「1」佔「，。」的位置，「0」放在右欄「9」的右邊（7 8 9 0 一排），「重輸」由候選欄最右 ✕ 代替。
///   聲調鍵：點一下給前一個音節加聲調，再點換下一個聲調（注音 ˉ ˊ ˇ ˋ ˙、粵拼 1～6），轉完一圈取消。不打聲調 = 不過濾。
///   批次 B：長按聲調鍵 0.4 秒彈出聲調選單（TonePicker），按住划到某個聲調鬆手 = 選定；不划直接鬆手 = 選單留着，再點選單上的聲調
///   選定，點別處收起（那一下照常當按鍵）。選定 = Key.t9toneSet(n)，前一個音節有聲調就換掉。單擊循環照舊。
///   原來的「拼音 / 五筆」切換鍵（五筆遺留，繁體版沒有拼音庫）已刪除；倉頡類用回車佔兩行，不留空鍵。
///
/// 鍵的外觀用 KeyCap（和 26 鍵同一個），觸摸自己處理：點按、退格連刪、長按回車只換行、
/// 字母鍵划動選字母（倉頡類、粵拼；注音不划）。真正“按了鍵做什麼”在 KeyboardViewController 裏。
final class T9View: UIView {
    var onKey: ((Key) -> Void)?
    var onKeyDown: ((Key) -> Void)?
    var onChoice: ((Int) -> Void)?
    var onReturnLong: (() -> Void)?
    /// 系統的“切換輸入法”地球鍵必須是真按鈕（需要時放在左欄最下面）
    let globeButton = UIButton(type: .custom)
    var theme: Theme = .classic { didSet { applyTheme() } }
    /// 1.0.1 皮膚（同 KeyboardView）：中間九格（「，。」和 2～9）用字母鍵鍵面，左欄、右欄、底行用功能鍵鍵面，
    /// 空格 / 回車用各自的圖，按下用按下鍵面；左欄（標點 / 編碼列表）墊功能鍵鍵面。nil = 原來的樣子
    struct Skin: Equatable {
        var letter: UIImage?, fn: UIImage?, pressed: UIImage?, space: UIImage?, ret: UIImage?, spaceFill: UIColor?
        var spaceArt: ClosedRange<CGFloat> = 0...1
        var flowers: [Int: SkinLetterArt] = [:]      // build-60：2～9 鍵的角花（木棉）
        static func == (a: Skin, b: Skin) -> Bool {
            a.flowers.count == b.flowers.count && a.flowers.allSatisfy({ b.flowers[$0.key] === $0.value }) &&
            a.letter === b.letter && a.fn === b.fn && a.pressed === b.pressed && a.space === b.space && a.ret === b.ret && a.spaceFill == b.spaceFill && a.spaceArt == b.spaceArt
        }
    }
    var skin = Skin() { didSet { if skin != oldValue { applyTheme() } } }
    private var listBg: UIImageView?

    enum Mode { case cangjie, zhuyin, jyut }
    private(set) var mode: Mode = .cangjie
    private var caps: [KeyCap] = []
    private var cells: [(c: Int, r: Int, rows: Int)] = []   // 每個鍵的位置：列（0 左欄 … 4 右欄）、行、佔幾行
    private var frames: [CGRect] = []
    private let list = UIScrollView()
    private var listButtons: [UIButton] = []
    private var choices: [String] = []
    private var choicesArePunct = true
    private var showGlobe = false
    private var active: [ObjectIdentifier: Int] = [:]
    private var startY: [ObjectIdentifier: CGFloat] = [:]
    private var swiped: Set<ObjectIdentifier> = []
    private var repeatTimer: Timer?
    private var retTimer: Timer?
    private var retTouch: ObjectIdentifier?
    private var retFired: Set<ObjectIdentifier> = []
    private let preview = KeyPreview()
    /// build-18：按住數字鍵時向上彈出的字母（左 / 上 / 右，四個字母的鍵另有下）
    private let swipePop = SwipePopup()
    private var swipeStart: [ObjectIdentifier: CGPoint] = [:]
    private var swipePick: [ObjectIdentifier: String] = [:]
    /// 批次 B：長按聲調鍵的選單
    private let tonePicker = TonePicker()
    private var toneTimer: Timer?
    private var toneTouch: ObjectIdentifier?
    private var toneHeld: Set<ObjectIdentifier> = []     // 選單已彈出、手指還按着聲調鍵
    private var toneSticky = false                       // 不划直接鬆手：選單留着等點選

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        list.showsVerticalScrollIndicator = false
        list.nqNoEdgeEffect()
        list.alwaysBounceVertical = true
        list.layer.cornerRadius = 5
        addSubview(list)
        addSubview(preview)
        preview.isHidden = true
        addSubview(swipePop)
        swipePop.isHidden = true
        addSubview(tonePicker)
        tonePicker.isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 重新放鍵。mode = 倉頡類 / 注音 / 粵拼（見文件頭的三種排法）
    func configure(mode: Mode, spaceLabel: String, returnLabel: String, accentReturn: Bool, langLabel: String, globe: Bool) {
        showGlobe = globe
        self.mode = mode
        var keys: [(Key, Int, Int, Int)] = []          // 鍵、列、行、佔幾行
        if mode == .zhuyin {
            for d in 1...9 {
                let pos = d - 1
                keys.append((Key(kind: .t9(d), label: Phonetic.zyT9Bopo[Character(String(d))] ?? ""), 1 + pos % 3, pos / 3, 1))
            }
        } else {
            // build-16：左上角是「，。」（點 = ，  上滑 = 1）
            var cp = Key(kind: .punct(","), label: "，。"); cp.alt = "1"
            keys.append((cp, 1, 0, 1))
            // build-54：跟設定「中文鍵盤字母大寫」走（關 → abc def …）
            let up = Settings.shared.zhUpper
            let letters = ["ABC", "DEF", "GHI", "JKL", "MNO", "PQRS", "TUV", "WXYZ"].map { up ? $0 : $0.lowercased() }
            for d in 2...9 {
                // build-18：數字鍵不再上滑出數字（划動改為選字母，見 SwipePopup），鍵上也不再寫小數字
                let pos = d - 1
                keys.append((Key(kind: .t9(d), label: letters[d - 2]), 1 + pos % 3, pos / 3, 1))
            }
        }
        keys.append((Key(kind: .backspace, label: ""), 4, 0, 1))
        switch mode {
        case .cangjie:
            keys.append((Key(kind: .t9clear, label: "重輸"), 4, 1, 1))
            keys.append((Key(kind: .ret, label: returnLabel), 4, 2, 2))
        case .jyut:
            keys.append((Key(kind: .t9clear, label: "重輸"), 4, 1, 1))
            keys.append((Key(kind: .t9tone, label: "聲調"), 4, 2, 1))
            keys.append((Key(kind: .ret, label: returnLabel), 4, 3, 1))
        case .zhuyin:
            keys.append((Key(kind: .t9tone, label: "ˊˇˋ˙"), 4, 1, 1))
            keys.append((Key(kind: .t9(0), label: Phonetic.zyT9Bopo["0"] ?? ""), 4, 2, 1))
            keys.append((Key(kind: .ret, label: returnLabel), 4, 3, 1))
        }
        keys.append((Key(kind: .symPanel, label: "符"), 0, 3, 1))
        keys.append((Key(kind: .page(3), label: "123"), 1, 3, 1))
        var sp = Key(kind: .space, label: spaceLabel); sp.alt = "0"
        keys.append((sp, 2, 3, 1))
        keys.append((Key(kind: .lang, label: langLabel), 3, 3, 1))
        if globe { keys.append((Key(kind: .globe, label: ""), 0, 2, 1)) }
        cells = keys.map { (c: $0.1, r: $0.2, rows: $0.3) }
        // 鍵的種類沒變就只改文字，不重建（打字時每次刷新都會調用）
        if caps.count == keys.count, zip(caps, keys).allSatisfy({ sameKind($0.key.kind, $1.0.kind) }) {
            for (c, k) in zip(caps, keys.map { $0.0 }) where c.key.label != k.label || c.key.alt != k.alt { c.setKey(k) }
        } else {
            cancelAll()
            caps.forEach { $0.removeFromSuperview() }
            caps = keys.map { KeyCap(key: $0.0) }
            caps.forEach { insertSubview($0, belowSubview: preview) }
            bringSubviewToFront(swipePop)
            bringSubviewToFront(tonePicker)
            globeButton.removeFromSuperview()
            applyTheme()
            setNeedsLayout()
        }
        for c in caps { if case .ret = c.key.kind { c.accentReturn = accentReturn } }
    }

    /// build-17：診斷 / 重新出現時清狀態
    var frameSummary: String { "\(caps.filter { $0.frame.width > 1 && $0.frame.height > 1 }.count)/\(caps.count)" }
    func resetTouches() { cancelAll() }

    private func sameKind(_ a: Key.Kind, _ b: Key.Kind) -> Bool {
        switch (a, b) {
        case (.punct(let x), .punct(let y)): return x == y
        case (.t9tone, .t9tone), (.backspace, .backspace), (.t9clear, .t9clear), (.ret, .ret), (.symPanel, .symPanel),
             (.space, .space), (.lang, .lang), (.globe, .globe): return true
        case (.t9(let x), .t9(let y)): return x == y
        case (.page(let x), .page(let y)): return x == y
        default: return false
        }
    }

    /// 左欄內容：punct = true 時是標點（點了直接輸入），否則是字母編碼 / 音節
    func setChoices(_ items: [String], punct: Bool) {
        guard items != choices || punct != choicesArePunct else { return }
        choices = items
        choicesArePunct = punct
        while listButtons.count < items.count {
            let b = UIButton(type: .system)
            b.tag = listButtons.count
            b.titleLabel?.adjustsFontSizeToFitWidth = true
            b.titleLabel?.minimumScaleFactor = 0.6
            b.addAction(UIAction { [weak self, weak b] _ in
                guard let self, let b else { return }
                self.onChoice?(b.tag)
            }, for: .touchUpInside)
            list.addSubview(b)
            listButtons.append(b)
        }
        for (i, b) in listButtons.enumerated() {
            b.isHidden = i >= items.count
            if i < items.count {
                b.setTitle(items[i], for: .normal)
                b.titleLabel?.font = punct ? .systemFont(ofSize: 18 * KeyCap.fontScale)
                                           : .systemFont(ofSize: 15 * KeyCap.fontScale, weight: i == 0 ? .semibold : .regular)
            }
        }
        list.contentOffset = .zero
        applyTheme()
        setNeedsLayout()
    }

    private func applyTheme() {
        backgroundColor = .clear
        caps.forEach { c in
            c.theme = theme
            switch c.key.kind {
            case .space: c.skinArt = skin.spaceArt; c.skinBase = skin.space == nil ? nil : skin.fn; c.skinFill = skin.spaceFill; c.skinImage = skin.space; c.skinPressed = nil
            case .ret: c.skinFill = nil; c.skinImage = skin.ret; c.skinPressed = skin.ret == nil ? nil : skin.pressed
            default:
                c.skinFill = nil
                c.skinImage = c.key.special ? skin.fn : skin.letter
                c.skinPressed = c.skinImage == nil ? nil : skin.pressed
                if case .t9(let d) = c.key.kind, skin.letter != nil { c.skinLetterArt = skin.flowers[d] } else { c.skinLetterArt = nil }
            }
        }
        if let i = skin.fn {
            let v = listBg ?? UIImageView()
            v.image = i; v.contentMode = .scaleToFill; v.clipsToBounds = true; v.isUserInteractionEnabled = false
            v.layer.cornerRadius = list.layer.cornerRadius
            if listBg == nil { listBg = v; insertSubview(v, belowSubview: list); setNeedsLayout() }
        } else { listBg?.removeFromSuperview(); listBg = nil }
        list.backgroundColor = listBg == nil ? theme.special : .clear
        listButtons.forEach { $0.tintColor = theme.keyText; $0.setTitleColor(theme.keyText, for: .normal) }
        preview.backgroundColor = theme.key.withAlphaComponent(1)
        preview.label.textColor = theme.keyText
        preview.layer.shadowColor = theme.shadow.cgColor
        swipePop.theme = theme
        tonePicker.theme = theme
    }

    // MARK: layout
    private let gap: CGFloat = 6

    /// 2026-12-07 整圖皮膚：同 KeyboardView.onLayout / frostRects；左欄（標點 / 編碼列表）也磨砂
    var onLayout: (() -> Void)?
    func frostRects(in v: UIView) -> [(rect: CGRect, radius: CGFloat)] {
        var out: [(rect: CGRect, radius: CGFloat)] = caps.filter { !$0.isHidden && $0.alpha > 0.01 && $0.frame.width > 1 && $0.frame.height > 1 }
            .map { (rect: $0.convert($0.bounds, to: v), radius: $0.layer.cornerRadius) }
        if !list.isHidden, list.frame.width > 1 { out.append((rect: convert(list.frame, to: v), radius: list.layer.cornerRadius)) }
        return out
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        defer { onLayout?() }
        guard caps.count >= 16, cells.count == caps.count else { return }
        // build-31：寬高不正常（NaN / 太小）時不排，等下一次
        guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 40, bounds.height > 20 else { return }
        // 列寬：左欄、右欄 0.82，中間三列 1（iPad 上整體限寬居中）
        let units: CGFloat = 0.82 + 3 + 0.82
        var w = bounds.width - 8
        if KeyCap.fontScale > 1 { w = min(w, 560) }
        let x0 = (bounds.width - w) / 2
        let uw = (w - gap * 4) / units
        let colW: [CGFloat] = [0.82 * uw, uw, uw, uw, 0.82 * uw]
        var colX: [CGFloat] = []
        var x = x0
        for cw in colW { colX.append(x); x += cw + gap }
        let rowH = (bounds.height - gap / 2) / 4
        func cell(_ c: Int, _ r: Int, cols: Int = 1, rows: Int = 1) -> CGRect {
            let wd = (0..<cols).reduce(CGFloat(0)) { $0 + colW[c + $1] } + gap * CGFloat(cols - 1)
            return NqSafe.rect(CGRect(x: colX[c], y: CGFloat(r) * rowH + gap / 2, width: wd, height: rowH * CGFloat(rows) - gap))
        }
        frames = cells.map { cell($0.c, $0.r, rows: $0.rows) }
        let listFrame: CGRect
        if showGlobe, let gi = caps.firstIndex(where: { $0.key.kind == .globe }) {
            globeButton.frame = frames[gi]
            if globeButton.superview == nil { addSubview(globeButton) }
            listFrame = cell(0, 0, rows: 2)
        } else {
            globeButton.removeFromSuperview()
            listFrame = cell(0, 0, rows: 3)
        }
        for (c, f) in zip(caps, frames) { c.frame = f }
        list.frame = listFrame
        listBg?.frame = listFrame
        let ih: CGFloat = choicesArePunct ? 38 : 36
        for (i, b) in listButtons.enumerated() where !b.isHidden {
            b.frame = CGRect(x: 0, y: CGFloat(i) * ih, width: listFrame.width, height: ih)
        }
        list.contentSize = CGSize(width: listFrame.width, height: CGFloat(choices.count) * ih)
    }

    // MARK: touches
    private func keyAt(_ p: CGPoint) -> Int? {
        var best: Int?
        var bestD = CGFloat.greatestFiniteMagnitude
        for (i, f0) in frames.enumerated() {
            if case .globe = caps[i].key.kind { continue }
            let f = f0.insetBy(dx: -gap / 2, dy: -gap / 2)
            if f.contains(p) { return i }
            let dx = max(f.minX - p.x, 0, p.x - f.maxX), dy = max(f.minY - p.y, 0, p.y - f.maxY)
            let d = dx * dx + dy * dy
            if d < bestD { bestD = d; best = i }
        }
        return bestD < 200 ? best : nil
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // build-17：重寫 hitTest 時 UIKit 不再替我們跳過“隱藏 / 不可交互 / 透明”的視圖。
        // build-15/16 少了這一行：選 26 鍵時九宮格雖然 isHidden，但它蓋在 26 鍵上面、同樣大小，
        // 照樣把所有觸摸收走（又沒有鍵可按）→ 26 鍵（中文、英文、123）全部沒反應。
        guard !isHidden, isUserInteractionEnabled, alpha > 0.01 else { return nil }
        if globeButton.superview != nil, globeButton.frame.contains(point) { return globeButton }
        if list.frame.contains(point) { return list.hitTest(convert(point, to: list), with: event) ?? list }
        return bounds.contains(point) ? self : nil
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        NqDiag.touched("九宮格", key: touches.first.flatMap { keyAt($0.location(in: self)) }.map { caps[$0].key.label })
        for t in touches {
            // 批次 B：聲調選單留着時，點選單上的聲調 = 選定；點別處 = 收起選單，那一下照常當按鍵
            if toneSticky {
                let p = t.location(in: self)
                let i = tonePicker.frame.insetBy(dx: -4, dy: -6).contains(p) ? tonePicker.index(at: convert(p, to: tonePicker).x) : nil
                hideTonePicker()
                if let i { onKey?(Key(kind: .t9toneSet(i + 1), label: tonePicker.labels[i])); continue }
            }
            guard let k = keyAt(t.location(in: self)) else { continue }
            // 快速連打：前一個還沒抬起的鍵先算按下
            for (id, old) in active where caps[old].key.kind != .backspace {
                if toneHeld.remove(id) != nil { press(old, false); finishTonePick() }
                else if retFired.remove(id) != nil { press(old, false) }
                else if let l = swipePick.removeValue(forKey: id), case .t9(let d) = caps[old].key.kind { press(old, false); onKey?(Key(kind: .t9swipe(d, l), label: l)) }
                else if swiped.remove(id) != nil, let alt = caps[old].key.alt { press(old, false); onKey?(Key(kind: .symbol(alt), label: alt)) }
                else { fire(old) }
                active[id] = nil; startY[id] = nil; swipeStart[id] = nil; swipePick[id] = nil
            }
            cancelRetLong()
            let id = ObjectIdentifier(t)
            active[id] = k
            startY[id] = t.location(in: self).y
            swipeStart[id] = t.location(in: self)
            press(k, true)
            onKeyDown?(caps[k].key)
            switch caps[k].key.kind {
            case .backspace:
                onKey?(caps[k].key)
                startRepeat(caps[k].key)
            case .ret:
                startRetLong(id, k)
            case .t9tone:
                startToneLong(id, k)
            default: break
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let id = ObjectIdentifier(t)
            if toneHeld.contains(id) {          // 批次 B：按住划到某個聲調
                tonePicker.select(tonePicker.index(at: t.location(in: tonePicker).x))
                continue
            }
            guard let k = active[id], caps[k].key.kind != .backspace, !retFired.contains(id) else { continue }
            if case .t9 = caps[k].key.kind, mode != .zhuyin, let p0 = swipeStart[id] {
                // build-18：划動選字母。只有明確的划動才選定（夠遠 + 方向清楚），否則照舊模糊
                let p = t.location(in: self)
                let l = SwipePopup.pick(dx: p.x - p0.x, dy: p.y - p0.y, letters: swipePop.letters)
                if l != swipePick[id] {
                    swipePick[id] = l
                    swipePop.select(l)
                }
                continue
            }
            if let y0 = startY[id], y0 - t.location(in: self).y > 18, let alt = caps[k].key.alt, !swiped.contains(id) {
                swiped.insert(id)                   // 上滑：輸入鍵上的小字（數字）
                preview.label.text = alt
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let id = ObjectIdentifier(t)
            guard let k = active.removeValue(forKey: id) else { continue }
            startY[id] = nil
            swipeStart[id] = nil
            if id == retTouch { cancelRetLong() }
            if id == toneTouch { cancelToneLong() }
            if toneHeld.remove(id) != nil {     // 批次 B：划到聲調鬆手 = 選定；沒划到 = 選單留着等點選
                press(k, false)
                if tonePicker.picked != nil { finishTonePick() } else { toneSticky = true }
                continue
            }
            if retFired.remove(id) != nil { press(k, false); continue }
            if let l = swipePick.removeValue(forKey: id), case .t9(let d) = caps[k].key.kind {
                press(k, false)
                onKey?(Key(kind: .t9swipe(d, l), label: l))
                continue
            }
            if swiped.remove(id) != nil, let alt = caps[k].key.alt {
                press(k, false)
                onKey?(Key(kind: .symbol(alt), label: alt))
                continue
            }
            if caps[k].key.kind == .backspace { stopRepeat(); press(k, false) } else { fire(k) }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let id = ObjectIdentifier(t)
            if let k = active.removeValue(forKey: id) { press(k, false) }
            startY[id] = nil
            swipeStart[id] = nil
            swipePick[id] = nil
            swiped.remove(id)
            retFired.remove(id)
            if id == retTouch { cancelRetLong() }
            if id == toneTouch { cancelToneLong() }
            if toneHeld.remove(id) != nil { hideTonePicker() }
        }
        stopRepeat()
    }

    private func fire(_ k: Int) {
        press(k, false)
        onKey?(caps[k].key)
    }

    private func press(_ k: Int, _ on: Bool) {
        guard k < caps.count else { return }
        let cap = caps[k]
        cap.pressed = on
        if case .t9 = cap.key.kind, mode != .zhuyin {
            // build-18：數字鍵按下時向上彈出這個鍵上的字母（左 / 上 / 右 [/ 下]），代替放大預覽
            preview.isHidden = true
            if on {
                swipePop.show(letters: cap.key.label.lowercased().map(String.init), over: cap.frame, in: bounds)
                bringSubviewToFront(swipePop)
            } else {
                swipePop.isHidden = true
            }
            return
        }
        if !on { preview.isHidden = true }
    }

    private func cancelAll() {
        for (_, k) in active where k < caps.count { press(k, false) }
        active.removeAll(); startY.removeAll(); swiped.removeAll(); retFired.removeAll()
        swipeStart.removeAll(); swipePick.removeAll(); swipePop.isHidden = true
        stopRepeat(); cancelRetLong(); cancelToneLong(); toneHeld.removeAll(); hideTonePicker()
    }

    private func startRepeat(_ k: Key) {
        stopRepeat()
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in self?.onKey?(k) }
        }
    }
    private func stopRepeat() { repeatTimer?.invalidate(); repeatTimer = nil }

    /// 長按回車 0.5 秒 = 只換行（和 26 鍵一樣）
    private func startRetLong(_ id: ObjectIdentifier, _ k: Int) {
        cancelRetLong()
        retTouch = id
        retTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            guard let self, self.retTouch == id, self.active[id] == k else { return }
            self.retTimer = nil; self.retTouch = nil
            self.retFired.insert(id)
            let f = self.caps[k].frame
            let w: CGFloat = max(64, f.width)
            var pf = CGRect(x: f.midX - w / 2, y: f.minY - 44, width: w, height: 40)
            pf.origin.x = min(max(pf.minX, 0), self.bounds.width - w)
            self.preview.frame = pf
            self.preview.label.text = "↵ 換行"
            self.preview.isHidden = false
            self.onReturnLong?()
        }
    }
    private func cancelRetLong() { retTimer?.invalidate(); retTimer = nil; retTouch = nil }

    /// 批次 B：長按聲調鍵 0.4 秒彈出聲調選單（注音 ˉ ˊ ˇ ˋ ˙、粵拼 1～6），放在鍵的上方、不出鍵盤
    private func startToneLong(_ id: ObjectIdentifier, _ k: Int) {
        cancelToneLong()
        hideTonePicker()
        toneTouch = id
        toneTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            guard let self, self.toneTouch == id, self.active[id] == k else { return }
            self.toneTimer = nil; self.toneTouch = nil
            self.toneHeld.insert(id)
            self.preview.isHidden = true
            self.tonePicker.show(labels: Phonetic.t9ToneLabels(zhuyin: self.mode == .zhuyin), over: self.caps[k].frame, in: self.bounds)
            self.bringSubviewToFront(self.tonePicker)
        }
    }
    private func cancelToneLong() { toneTimer?.invalidate(); toneTimer = nil; toneTouch = nil }
    /// 選單上選中了聲調：發 t9toneSet，收起選單；沒選中只收起
    private func finishTonePick() {
        if let i = tonePicker.picked, i < tonePicker.labels.count { onKey?(Key(kind: .t9toneSet(i + 1), label: tonePicker.labels[i])) }
        hideTonePicker()
    }
    private func hideTonePicker() { tonePicker.isHidden = true; tonePicker.select(nil); toneSticky = false }

    #if DEBUG && targetEnvironment(simulator)
    /// App Store 截圖專用（模擬器 Debug，正式包不含；tools/shots/shot.py 經 /tmp/nqshot.json 的 shotType 調用）：
    /// "0"～"9" = 點數字鍵（倉頡類 / 粵拼 2～9、注音 1～9 和 0），"," = 「，。」鍵，" " = 空格
    func debugTap(_ ch: String) {
        for cap in caps {
            switch cap.key.kind {
            case .t9(let d) where String(d) == ch: onKey?(cap.key); return
            case .punct where ch == ",": onKey?(cap.key); return
            case .space where ch == " ": onKey?(cap.key); return
            default: continue
            }
        }
    }
    /// 彈出聲調選單（同長按聲調鍵、不划直接鬆手時留着的樣子），highlight = 高亮第幾個（0 起）
    func debugToneMenu(highlight: Int?) {
        guard let k = caps.firstIndex(where: { if case .t9tone = $0.key.kind { return true }; return false }) else { return }
        tonePicker.show(labels: Phonetic.t9ToneLabels(zhuyin: mode == .zhuyin), over: caps[k].frame, in: bounds)
        bringSubviewToFront(tonePicker)
        toneSticky = true
        tonePicker.select(highlight)
    }
    #endif
}

/// 批次 B（2026-11-28）：九宮格長按聲調鍵彈出的聲調選單，一排（注音 5 個、粵拼 6 個）。
/// 自己不收觸摸：按住划動 / 鬆手後點選都由 T9View 按位置換算成第幾個（index(at:)）。
final class TonePicker: UIView {
    var theme: Theme = .classic { didSet { restyle() } }
    private(set) var labels: [String] = []
    private(set) var picked: Int?
    private var cells: [UILabel] = []
    private let cw: CGFloat = 38, ch: CGFloat = 40, pad: CGFloat = 4

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.cornerRadius = 10
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 1)
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(labels l: [String], over key: CGRect, in area: CGRect) {
        labels = l
        picked = nil
        while cells.count < l.count {
            let c = UILabel()
            c.textAlignment = .center
            c.layer.cornerRadius = 7
            c.clipsToBounds = true
            addSubview(c)
            cells.append(c)
        }
        let w = cw * CGFloat(l.count) + pad * 2, h = ch + pad * 2
        var f = CGRect(x: key.maxX - w, y: key.minY - h - 4, width: w, height: h)   // 聲調鍵在右欄：選單右邊對齊鍵、向左展開
        f.origin.x = min(max(f.minX, area.minX + 2), area.maxX - w - 2)
        f.origin.y = max(f.minY, area.minY + 2)
        frame = f
        for (i, c) in cells.enumerated() {
            c.isHidden = i >= l.count
            guard i < l.count else { continue }
            c.text = l[i]
            c.frame = CGRect(x: pad + CGFloat(i) * cw, y: pad, width: cw, height: ch)
        }
        restyle()
        isHidden = false
    }

    /// 選單裏的 x（本視圖座標）→ 第幾個；超出左右邊 = 最近的那個以外不算（返回 nil）
    func index(at x: CGFloat) -> Int? {
        guard !labels.isEmpty else { return nil }
        let i = Int(floor((x - pad) / cw))
        return (0..<labels.count).contains(i) ? i : nil
    }

    func select(_ i: Int?) {
        picked = i
        restyle()
    }

    private func restyle() {
        backgroundColor = (theme.popup ?? theme.key).withAlphaComponent(1)      // 2026-12-13 彩色主題：彈出層底色 popupBackground
        layer.shadowColor = theme.shadow.cgColor
        for (i, c) in cells.enumerated() where i < labels.count {
            let on = i == picked
            c.font = .systemFont(ofSize: 22 * KeyCap.fontScale, weight: on ? .bold : .regular)
            c.textColor = on ? (theme.selectedText ?? theme.accentText) : theme.keyText      // 2026-12-13 彩色主題：選中格 selectedColor
            c.backgroundColor = on ? (theme.selected ?? theme.accent) : .clear
        }
    }
}


/// build-18：九宮格划動選字母（用户 2026-10-18 定稿）。
/// 按下數字鍵時在鍵的上方展開這個鍵的字母：第 1 個在左、第 2 個在上、第 3 個在右（PQRS / WXYZ 的第 4 個在下）。
/// 手指明確划向某個方向（離按下點 ≥ 26pt，且這個方向的位移 ≥ 另一個方向的 1.6 倍）時，那個字母加粗、底色變成強調色，
/// 鬆手就選定這一位的字母；劃得不夠遠或斜着劃 = 沒選，鬆手照舊按模糊（這個鍵的所有字母）處理。不出數字。
final class SwipePopup: UIView {
    var theme: Theme = .classic { didSet { restyle() } }
    private(set) var letters: [String] = []
    private var cells: [UILabel] = []
    private var picked: String?
    static let minDist: CGFloat = 26
    static let ratio: CGFloat = 1.6

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.cornerRadius = 10
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 1)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 方向 → 字母（左 = 0、上 = 1、右 = 2、下 = 3），不明確時 nil
    static func pick(dx: CGFloat, dy: CGFloat, letters: [String]) -> String? {
        let ax = abs(dx), ay = abs(dy)
        guard max(ax, ay) >= minDist else { return nil }
        var i: Int?
        if ax >= ay * ratio { i = dx < 0 ? 0 : 2 }
        else if ay >= ax * ratio { i = dy < 0 ? 1 : 3 }
        guard let n = i, n < letters.count else { return nil }
        return letters[n]
    }

    func show(letters l: [String], over key: CGRect, in area: CGRect) {
        letters = l
        picked = nil
        while cells.count < 4 {
            let c = UILabel()
            c.textAlignment = .center
            c.layer.cornerRadius = 7
            c.clipsToBounds = true
            addSubview(c)
            cells.append(c)
        }
        let cw = max(30, min(40, key.width * 0.48)), ch: CGFloat = 34, pad: CGFloat = 4
        let w = cw * 3 + pad * 2, h = ch * 2 + pad * 2
        var f = CGRect(x: key.midX - w / 2, y: key.minY - h + 6, width: w, height: h)
        f.origin.x = min(max(f.minX, area.minX + 2), area.maxX - w - 2)
        f.origin.y = max(f.minY, area.minY - 40)         // 第一排鍵：最多伸進候選欄 40pt（不出鍵盤頂邊）
        frame = f
        // 第 1 個左下、第 2 個正上、第 3 個右下、第 4 個正下（中間下面那格）
        let pos = [CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 0), CGPoint(x: 2, y: 1), CGPoint(x: 1, y: 1)]
        for (i, c) in cells.enumerated() {
            c.isHidden = i >= l.count
            guard i < l.count else { continue }
            c.text = l[i]
            c.frame = CGRect(x: pad + pos[i].x * cw, y: pad + pos[i].y * ch, width: cw, height: ch)
        }
        restyle()
        isHidden = false
    }

    func select(_ l: String?) {
        picked = l
        restyle()
    }

    private func restyle() {
        backgroundColor = (theme.popup ?? theme.key).withAlphaComponent(1)      // 2026-12-13 彩色主題：彈出層底色 popupBackground
        layer.shadowColor = theme.shadow.cgColor
        for (i, c) in cells.enumerated() where i < letters.count {
            let on = letters[i] == picked
            c.font = .systemFont(ofSize: 22 * KeyCap.fontScale, weight: on ? .bold : .regular)
            c.textColor = on ? (theme.selectedText ?? theme.accentText) : theme.keyText      // 2026-12-13 彩色主題：選中格 selectedColor
            c.backgroundColor = on ? (theme.selected ?? theme.accent) : .clear
        }
    }
}
