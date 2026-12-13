import UIKit

/// 符號 / 表情面板：上面一排分類，中間一格一格點了就輸入，下面 返回 和 刪除。
/// 蓋在按鍵區上面（候選欄還在）。
final class GridPanel: UIView {
    var onPick: ((String) -> Void)?
    var onBack: (() -> Void)?
    var onDelete: (() -> Void)?
    /// build-8：直接跳到 九宮格數字
    var onNumbers: (() -> Void)?
    /// build-13：符號面板 ↔ 表情面板互跳（底欄“表情” / “符號”按鈕）
    var onSwitch: (() -> Void)?
    /// 切換分類時取內容（表情的“最近”每次重新取）
    var itemsFor: ((Int) -> [String])?
    /// 2026-12-07 符號面板改版：格子上面一排「最近用過」（每次打開 / 換分類時重新取；空就不佔地方）
    var recentFor: (() -> [String])?
    /// 2026-12-07：成對括號鍵長按只輸入左半邊
    var onPickSingle: ((String) -> Void)?
    /// 2026-12-10 @鍵短語：@ / ＠ 格子長按（「英文」「中文」分類）——取設定的短語（空 = 照舊長按輸入 @）；選中的經 onPickText 原樣上屏（不進最近用過）
    var atChoices: (() -> [String])?
    var onPickText: ((String) -> Void)?
    private let atTracker = AltPopupTracker()
    private var recentLabels: [UILabel] = []
    private var recent: [String] = []
    private let recentRow = UIView()
    private let recentLine = UIView()

    private let tabs = UIScrollView()
    /// build-49（用户 2026-11-07：分類與符號混在一起、沒有層次）：左列分類自成一條底色 + 分隔線；選中分類加強調豎條
    private let tabsBg = UIView()
    private let tabsLine = UIView()
    private var tabBars: [UIView] = []
    private var tabButtons: [UIButton] = []
    private let grid = UIScrollView()
    private var labels: [UILabel] = []
    private var items: [String] = []
    private let back = UIButton(type: .system)
    private let del = UIButton(type: .system)
    private let num = UIButton(type: .system)
    private let sw = UIButton(type: .system)
    private var theme: Theme = .classic
    private var cellW: CGFloat = 44
    private let fontSize: CGFloat
    private(set) var current = 0
    /// build-28（用户 2026-10-24）：分類豎排在左邊（完整符號面板）；表情面板仍橫排在上面
    var verticalTabs = false

    init(tabTitles: [String], cellWidth: CGFloat, fontSize: CGFloat, switchTitle: String) {
        self.cellW = cellWidth
        self.fontSize = fontSize
        super.init(frame: .zero)
        tabs.showsHorizontalScrollIndicator = false
        tabs.nqNoEdgeEffect(); grid.nqNoEdgeEffect()
        addSubview(tabsBg); addSubview(tabsLine); addSubview(recentRow); addSubview(recentLine)
        addSubview(tabs); addSubview(grid); addSubview(back); addSubview(del); addSubview(num); addSubview(sw)
        sw.setTitle(switchTitle, for: .normal)
        sw.titleLabel?.font = .systemFont(ofSize: 16)
        sw.addAction(UIAction { [weak self] _ in self?.onSwitch?() }, for: .touchUpInside)
        num.setTitle("123", for: .normal)
        num.titleLabel?.font = .systemFont(ofSize: 16)
        num.addAction(UIAction { [weak self] _ in self?.onNumbers?() }, for: .touchUpInside)
        for (i, t) in tabTitles.enumerated() {
            let b = UIButton(type: .system)
            b.setTitle(t, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 16)
            b.layer.cornerRadius = 6
            b.addAction(UIAction { [weak self] _ in self?.select(tab: i) }, for: .touchUpInside)
            tabs.addSubview(b)
            tabButtons.append(b)
            let bar = UIView()
            bar.layer.cornerRadius = 1.5
            bar.isUserInteractionEnabled = false
            b.addSubview(bar)
            tabBars.append(bar)
        }
        back.setTitle("返回", for: .normal)
        back.titleLabel?.font = .systemFont(ofSize: 16)
        back.addAction(UIAction { [weak self] _ in self?.onBack?() }, for: .touchUpInside)
        del.setImage(UIImage(systemName: "delete.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .light)), for: .normal)   // build-19：同鍵盤退格鍵
        del.addAction(UIAction { [weak self] _ in self?.onDelete?() }, for: .touchUpInside)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        grid.addGestureRecognizer(tap)
        let lp = UILongPressGestureRecognizer(target: self, action: #selector(pressed(_:)))
        lp.minimumPressDuration = 0.4
        grid.addGestureRecognizer(lp)
        tap.require(toFail: lp)
        let rtap = UITapGestureRecognizer(target: self, action: #selector(recentTapped(_:)))
        recentRow.addGestureRecognizer(rtap)
    }
    required init?(coder: NSCoder) { fatalError() }

    func apply(theme t: Theme) {
        theme = t
        backgroundColor = t.background
        back.tintColor = t.keyText
        del.tintColor = KeyCap.secondary(t, pressed: false)   // build-19：退格圖標次要色
        num.tintColor = t.keyText
        num.backgroundColor = t.special; num.layer.cornerRadius = 5
        sw.tintColor = t.keyText
        sw.backgroundColor = t.special; sw.layer.cornerRadius = 5
        back.backgroundColor = t.special; back.layer.cornerRadius = 5
        del.backgroundColor = t.special; del.layer.cornerRadius = 5
        tabsBg.isHidden = true                     // 2026-12-07 改版：左列不再單獨一條底色，只留分隔線
        tabsLine.isHidden = !verticalTabs
        recentLine.backgroundColor = t.shadow
        tabsBg.backgroundColor = t.special
        tabsLine.backgroundColor = t.shadow      // 分隔線用鍵陰影色：粉色 / 海洋藍 / 經典 / 深色都看得出
        for (i, b) in tabButtons.enumerated() {
            let sel = i == current
            b.backgroundColor = sel ? t.key : .clear
            if verticalTabs {
                // 2026-12-07 改版：選中 = 強調色膠囊 + 白字粗體；未選 = 透明底常規字（左列底色去掉，和格子同一塊底）
                b.backgroundColor = sel ? t.accent : .clear
                b.tintColor = sel ? t.accentText : t.keyText
                b.setTitleColor(sel ? t.accentText : t.keyText, for: .normal)
                b.titleLabel?.font = .systemFont(ofSize: 15, weight: sel ? .semibold : .regular)
                tabBars[i].isHidden = true
            } else {
                b.tintColor = t.keyText
                tabBars[i].isHidden = true
            }
        }
        for l in labels + recentLabels {
            l.textColor = t.keyText
            if verticalTabs {
                // 符號格做成小鍵（鍵色底、圓角、底部細陰影），和左邊分類分開
                l.layer.backgroundColor = t.key.cgColor
                l.layer.cornerRadius = 5
                l.layer.shadowColor = t.shadow.cgColor
                l.layer.shadowOpacity = 1
                l.layer.shadowRadius = 0
                l.layer.shadowOffset = CGSize(width: 0, height: 1)
            }
        }
    }

    func select(tab i: Int) {
        current = i
        items = itemsFor?(i) ?? []
        labels.forEach { $0.removeFromSuperview() }
        labels = items.map { s in
            let l = UILabel()
            let wide = GridPanel.isWide(s)
            l.text = wide ? GridPanel.wideLabel(s) : s
            l.textAlignment = .center
            l.font = .systemFont(ofSize: wide ? 14 : fontSize)
            l.adjustsFontSizeToFitWidth = true
            l.minimumScaleFactor = 0.5
            l.textColor = theme.keyText
            grid.addSubview(l)
            return l
        }
        grid.contentOffset = .zero
        reloadRecent()
        apply(theme: theme)
        setNeedsLayout()
    }

    /// 2026-12-07：最近用過的符號一排（最多一行放得下的個數，排版時截）
    func reloadRecent() {
        recent = recentFor?() ?? []
        recentLabels.forEach { $0.removeFromSuperview() }
        recentLabels = recent.map { s in
            let l = UILabel()
            l.text = GridPanel.isWide(s) ? GridPanel.wideLabel(s) : s
            l.textAlignment = .center
            l.font = .systemFont(ofSize: GridPanel.isWide(s) ? 13 : fontSize)
            l.adjustsFontSizeToFitWidth = true
            l.minimumScaleFactor = 0.5
            recentRow.addSubview(l)
            return l
        }
    }

    private var cols = 8
    private var recentFrames: [CGRect] = []
    /// 每格整格範圍（含空隙），點擊判定用
    private var cellFrames: [CGRect] = []
    /// build-49：全角空格（U+3000）在格子裏寫成「全角空格」，佔兩格
    static func isWide(_ s: String) -> Bool { s == "\u{3000}" }
    static func wideLabel(_ s: String) -> String { s == "\u{3000}" ? "全角空格" : s }
    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds
        let tabH: CGFloat = 38, botH: CGFloat = 44
        if verticalTabs {
            // 左邊一列分類（上下滾動），右邊是符號格
            let colW: CGFloat = 62, rowH: CGFloat = 32
            tabs.frame = CGRect(x: 0, y: 4, width: colW, height: b.height - botH - 8)
            tabs.showsVerticalScrollIndicator = false
            for (i, btn) in tabButtons.enumerated() {
                btn.frame = CGRect(x: 6, y: CGFloat(i) * (rowH + 4), width: colW - 12, height: rowH)
                btn.layer.cornerRadius = rowH / 2     // 膠囊
            }
            tabs.contentSize = CGSize(width: colW, height: CGFloat(tabButtons.count) * (rowH + 4))
            tabsBg.frame = CGRect(x: 0, y: 0, width: colW, height: b.height - botH - 2)
            tabsLine.frame = CGRect(x: colW, y: 4, width: 1 / max(1, UIScreen.main.scale), height: b.height - botH - 10)
            // 最近一排：有就佔 40pt + 分隔線，沒有就不佔
            let gx = colW + 4, gw = b.width - colW - 8
            let rh: CGFloat = recent.isEmpty ? 0 : 40
            recentRow.isHidden = recent.isEmpty; recentLine.isHidden = recent.isEmpty
            recentRow.frame = CGRect(x: gx, y: 2, width: gw, height: rh)
            recentLine.frame = CGRect(x: gx + 4, y: 2 + rh + 1, width: gw - 8, height: 1 / max(1, UIScreen.main.scale))
            grid.frame = CGRect(x: gx, y: 2 + (rh > 0 ? rh + 4 : 0), width: gw, height: b.height - botH - 6 - (rh > 0 ? rh + 4 : 0))
        } else {
            recentRow.isHidden = true; recentLine.isHidden = true
            tabs.frame = CGRect(x: 0, y: 0, width: b.width, height: tabH)
            var x: CGFloat = 6
            for btn in tabButtons {
                let w = max(44, btn.intrinsicContentSize.width + 16)
                btn.frame = CGRect(x: x, y: 3, width: w, height: tabH - 6)
                x += w + 2
            }
            tabs.contentSize = CGSize(width: x + 6, height: tabH)
            grid.frame = CGRect(x: 4, y: tabH, width: b.width - 8, height: b.height - tabH - botH - 4)
        }
        cols = max(4, Int(grid.bounds.width / cellW))
        let cw = grid.bounds.width / CGFloat(cols), ch: CGFloat = max(40, min(52, cw))
        // build-49：「全角空格」等寬格佔兩格；豎排分類（符號面板）時符號格四周留 3pt 空隙，像一個個小鍵
        let gap: CGFloat = verticalTabs ? 3 : 0
        var pos = 0
        cellFrames = []
        for (i, l) in labels.enumerated() {
            let span = GridPanel.isWide(items[i]) ? min(2, cols) : 1
            if pos % cols + span > cols { pos += cols - pos % cols }     // 放不下就換行
            let f = CGRect(x: CGFloat(pos % cols) * cw, y: CGFloat(pos / cols) * ch, width: cw * CGFloat(span), height: ch)
            cellFrames.append(f)
            l.frame = f.insetBy(dx: gap, dy: gap)
            pos += span
        }
        grid.contentSize = CGSize(width: grid.bounds.width, height: CGFloat((pos + cols - 1) / cols) * ch)
        // 最近一排：和下面格子同寬，一行放不下的不顯示
        recentFrames = []
        for (i, l) in recentLabels.enumerated() {
            if i >= cols { l.isHidden = true; continue }
            l.isHidden = false
            let f = CGRect(x: CGFloat(i) * cw, y: 0, width: cw, height: recentRow.bounds.height)
            recentFrames.append(f)
            l.frame = f.insetBy(dx: gap, dy: gap)
        }
        // build-13：返回 | 123 | 表情/符號 …… 刪除
        back.frame = CGRect(x: 6, y: b.height - botH, width: 76, height: botH - 6)
        num.frame = CGRect(x: 88, y: b.height - botH, width: 64, height: botH - 6)
        sw.frame = CGRect(x: 158, y: b.height - botH, width: 64, height: botH - 6)
        del.frame = CGRect(x: b.width - 94, y: b.height - botH, width: 88, height: botH - 6)
    }

    @objc private func recentTapped(_ g: UITapGestureRecognizer) {
        let p = g.location(in: recentRow)
        for (i, f) in recentFrames.enumerated() where f.contains(p) && i < recent.count {
            bounce(recentLabels[i])
            onPick?(recent[i])
            return
        }
    }
    @objc private func pressed(_ g: UILongPressGestureRecognizer) {
        // 2026-12-10 @鍵短語：選擇條開着時跟手選、鬆手上屏
        if atTracker.isOpen {
            switch g.state {
            case .changed: atTracker.move(toX: g.location(in: self).x)
            case .ended: if let s = atTracker.end() { onPickText?(s) }
            default: atTracker.cancel()
            }
            return
        }
        guard g.state == .began else { return }
        let p = g.location(in: grid)
        for (i, f) in cellFrames.enumerated() where f.contains(p) && i < items.count {
            let s = items[i]
            if AtPhrase.isAtCell(s), let ch = atChoices?(), !ch.isEmpty {     // 2026-12-13（用户 12:23）：同候选栏 @，一律弹条
                bounce(labels[i])
                atTracker.begin(choices: ch, anchor: grid.convert(f, to: self), in: self, theme: theme)
                return
            }
            if GridPanel.isPair(s), let c = s.first { bounce(labels[i]); onPickSingle?(String(c)) }
            else { bounce(labels[i]); onPick?(s) }
            return
        }
    }
    private func bounce(_ l: UILabel) {
        UIView.animate(withDuration: 0.08, animations: { l.transform = CGAffineTransform(scaleX: 1.3, y: 1.3) }) { _ in
            UIView.animate(withDuration: 0.08) { l.transform = .identity }
        }
    }
    /// 2026-12-07：成對括號 / 引號合成一個鍵（點 = 輸入一對、光標放中間；長按 = 只輸入左半邊）
    static let pairs: Set<String> = ["“”", "‘’", "（）", "《》", "〈〉", "【】", "「」", "『』", "〔〕", "()", "[]", "{}", "<>", "\"\"", "''"]
    static func isPair(_ s: String) -> Bool { pairs.contains(s) }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        let p = g.location(in: grid)
        for (i, l) in labels.enumerated() where (i < cellFrames.count ? cellFrames[i] : l.frame).contains(p) {
            UIView.animate(withDuration: 0.08, animations: { l.transform = CGAffineTransform(scaleX: 1.3, y: 1.3) }) { _ in
                UIView.animate(withDuration: 0.08) { l.transform = .identity }
            }
            onPick?(items[i])
            return
        }
    }

    // MARK: 內容
    /// 符號面板的分類
    static let symbolTabs: [(String, String)] = [
        ("中文", "\u{3000} ， 。 ？ ！ 、 ： ； 「」 『』 （） 《》 〈〉 【】 “” ‘’ 〔〕 … — · ～ ￥ ％ ＃ ＆ ＊ ＋ － ＝ ／ ＼ ｜ ＠ ＿ ＾ 〃 ※ 々 〇"),
        ("英文", ", . ? ! : ; \"\" '' () [] {} <> ' \" @ # $ % ^ & * - _ + = / \\ | ~ ` …"),
        ("數字", "０ １ ２ ３ ４ ５ ６ ７ ８ ９ ⁰ ¹ ² ³ ⁴ ⁵ ⁶ ⁷ ⁸ ⁹ ₀ ₁ ₂ ₃ ₄ ₅ ₆ ₇ ₈ ₉ ½ ⅓ ⅔ ¼ ¾ ‰ ‱ ％"),
        ("數學", "＋ － × ÷ ＝ ≠ ≈ ± ≤ ≥ ＜ ＞ √ ∞ ∑ ∏ ∫ ∠ ⊥ ∥ ∵ ∴ ° ℃ ℉ ‰ π ∈ ∪ ∩ ⊂ ⊃ ½ ⅓ ¼ ² ³"),
        ("序號", "① ② ③ ④ ⑤ ⑥ ⑦ ⑧ ⑨ ⑩ ⑴ ⑵ ⑶ ⑷ ⑸ ⒈ ⒉ ⒊ ⒋ ⒌ Ⅰ Ⅱ Ⅲ Ⅳ Ⅴ Ⅵ Ⅶ Ⅷ Ⅸ Ⅹ 一 二 三 四 五 六 七 八 九 十 甲 乙 丙 丁"),
        ("特殊", "★ ☆ ○ ● ◎ ◇ ◆ □ ■ △ ▲ ▽ ▼ → ← ↑ ↓ ↖ ↗ ↘ ↙ ⇒ ⇔ √ × ♀ ♂ ♪ ♫ ☀ ☁ ☂ ☎ ✓ ✔ ✕ ✖ § № ® © ™ ¥ $ € £"),
        ("花體", GridPanel.fancyLetters),
    ]

    /// 2026-12-07（用户：花體字母做成符號面板的一類，不加到字母長按裏）：
    /// 雙線大寫、雙線小寫、花體粗大寫、花體粗小寫、哥特粗大寫、圈字母。雙線大寫裏 C H N P Q R Z 用字母符號區的字（數學區那幾格是空的）。
    static let fancyLetters: String = {
        func run(_ base: UInt32, _ holes: [Character: Character] = [:], lower: Bool = false) -> [String] {
            (0..<26).map { i -> String in
                let ch = Character(UnicodeScalar((lower ? 97 : 65) + UInt32(i))!)
                if let h = holes[ch] { return String(h) }
                return String(Character(UnicodeScalar(base + UInt32(i))!))
            }
        }
        let ds: [Character: Character] = ["C": "ℂ", "H": "ℍ", "N": "ℕ", "P": "ℙ", "Q": "ℚ", "R": "ℝ", "Z": "ℤ"]
        let all = run(0x1D538, ds) + run(0x1D552, lower: true) + run(0x1D4D0) + run(0x1D4EA, lower: true)
                + run(0x1D56C) + run(0x24B6)
        return all.joined(separator: " ")
    }()

    static func symbols() -> GridPanel {
        let p = GridPanel(tabTitles: GridPanel.symbolTabs.map { $0.0 }, cellWidth: 48, fontSize: 23, switchTitle: "表情")   // 2026-12-07：字號 20 → 23
        p.verticalTabs = true
        p.itemsFor = { i in GridPanel.symbolTabs[i].1.split(separator: " ").map(String.init) }
        return p
    }

    static func emoji() -> GridPanel {
        let p = GridPanel(tabTitles: ["🕘"] + EmojiData.groups.map { $0.0 }, cellWidth: 44, fontSize: 28, switchTitle: "符號")
        p.itemsFor = { i in
            if i == 0 { return Learn.shared.recentEmoji }
            let all = EmojiData.groups[i - 1].2.split(separator: " ").map(String.init)
            // build-35：最低 iOS 15.0。Emoji 14.0（🫠 🥹 🫶 …）iOS 15.4 起才有字形，15.0～15.3 不列出（否則是方塊）
            if #available(iOS 15.4, *) { return all }
            return all.filter { !GridPanel.emoji14.contains($0) }
        }
        return p
    }
    private static let emoji14 = Set(EmojiData.e14.split(separator: " ").map(String.init))
}

/// 常用語面板：點一條輸入；長按可以編輯、刪除、移到最前；“新建”用鍵盤自己打字
/// build-71（用户 2026-11-30）：剪貼板記錄。只存鍵盤自己的 UserDefaults.standard（不進 App Group、不出本機）。
/// 最多 20 條未置頂的，置頂的另算且排在前面；鍵盤每次將出現時看系統剪貼板的 changeCount，變了才讀一次文字。
struct ClipItem: Codable, Equatable { var text: String; var pinned: Bool }

enum ClipStore {
    static let limit = 20
    private static let key = "clipItems", changeKey = "clipChange"
    static var items: [ClipItem] {
        get {
            guard let d = UserDefaults.standard.data(forKey: key),
                  let l = try? JSONDecoder().decode([ClipItem].self, from: d) else { return [] }
            return l
        }
        set {
            if newValue.isEmpty { UserDefaults.standard.removeObject(forKey: key); return }
            if let d = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(d, forKey: key) }
        }
    }
    /// 加一條：同樣的文字挪到最前（保留置頂狀態），置頂的始終在前，未置頂的超過 20 條去掉最舊的
    /// 2026-12-10：設定「粘貼時去除網址追蹤參數」開着時去掉網址追蹤參數（URLClean）
    static func cleanIfOn(_ s: String) -> String {
        (NqOption.all.first { $0.key == "cleanURL" }?.isOn ?? true) ? URLClean.clean(s) : s
    }
    static func add(_ raw: String) {
        let t = String(raw.prefix(2000))
        guard !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        var l = items
        let wasPinned = l.first { $0.text == t }?.pinned ?? false
        l.removeAll { $0.text == t }
        l.insert(ClipItem(text: t, pinned: wasPinned), at: 0)
        items = normalize(l)
    }
    static func normalize(_ l: [ClipItem]) -> [ClipItem] {
        l.filter { $0.pinned } + Array(l.filter { !$0.pinned }.prefix(limit))
    }
    static func togglePin(_ i: Int) {
        var l = items; guard i < l.count else { return }
        l[i].pinned.toggle()
        let it = l.remove(at: i)
        l.insert(it, at: 0)                   // 置頂 → 最前；取消置頂 → 未置頂裏的最前
        items = normalize(l)
    }
    static func remove(_ i: Int) { var l = items; guard i < l.count else { return }; l.remove(at: i); items = l }
    static func clearUnpinned() { items = items.filter { $0.pinned } }
    /// 2026-12-06（搜索框卡死）：键盘出现时用这个——开关关着照旧同步清空（只动本键盘 UserDefaults）；
    /// 读系统剪贴板放到后台串行队列：别的 App 延迟提供的剪贴板内容，读 string 会同步等那个 App 交数据，
    /// 宿主（百度等搜索页）这时自己也在读剪贴板 / 忙着转场，主线程等在这里键盘就卡死。
    private static let queue = DispatchQueue(label: "nq.clip.capture", qos: .utility)
    private static var pending = false      // 只在主线程读写
    /// 2026-12-10：無痕模式：不讀剪貼板、不記（也不因此清空已有記錄）
    static var paused = false
    static func captureInBackground(enabled: Bool, fullAccess: Bool) {
        guard !paused else { return }
        guard enabled, fullAccess else { capture(enabled: enabled, fullAccess: fullAccess); return }
        guard !pending else { return }
        pending = true
        queue.async {
            capture(enabled: true, fullAccess: true)
            DispatchQueue.main.async { pending = false }
        }
    }
    /// 將出現時調：開關關着 → 清空記錄；開着且有完全訪問 → 剪貼板變過才讀
    static func capture(enabled: Bool, fullAccess: Bool) {
        guard !paused else { return }
        guard enabled else {
            if UserDefaults.standard.object(forKey: key) != nil { items = [] }
            return
        }
        guard fullAccess else { return }
        let pb = UIPasteboard.general
        let c = pb.changeCount
        guard c != UserDefaults.standard.integer(forKey: changeKey) else { return }
        UserDefaults.standard.set(c, forKey: changeKey)
        guard pb.hasStrings, let s = pb.string else { return }
        add(cleanIfOn(s))
    }
}

final class PhrasePanel: UIView {
    var onPick: ((String) -> Void)?
    var onBack: (() -> Void)?
    var onEdit: ((Int?) -> Void)?          // nil = 新建
    var onSaveBefore: (() -> Void)?        // 把光標前的文字存為常用語
    var onLong: ((Int) -> Void)?
    var onClipLong: ((Int) -> Void)?       // build-71：剪貼板頁長按
    var onClearClips: (() -> Void)?

    /// build-71：有「剪貼板」頁（開了剪貼板記錄 + 完全訪問）；tab 0 = 常用語，1 = 剪貼板
    var showClipTab = false
    var tab = 0

    private let scroll = UIScrollView()
    private var rows: [UIButton] = []
    private let empty = UILabel()
    private let back = UIButton(type: .system)
    private let add = UIButton(type: .system)
    private let addBefore = UIButton(type: .system)
    private let clear = UIButton(type: .system)
    private let tabPhrase = UIButton(type: .system)
    private let tabClip = UIButton(type: .system)
    private var theme: Theme = .classic

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(scroll); addSubview(back); addSubview(add); addSubview(addBefore); addSubview(clear)
        addSubview(tabPhrase); addSubview(tabClip)
        scroll.nqNoEdgeEffect()
        scroll.addSubview(empty)
        empty.font = .systemFont(ofSize: 14)
        empty.textAlignment = .center
        empty.numberOfLines = 2
        back.setTitle("返回", for: .normal)
        add.setTitle("＋ 新建", for: .normal)
        addBefore.setTitle("＋ 游標前的文字", for: .normal)
        clear.setTitle("清除（保留置頂）", for: .normal)
        tabPhrase.setTitle("常用語", for: .normal)
        tabClip.setTitle("剪貼板", for: .normal)
        for b in [back, add, addBefore, clear, tabPhrase, tabClip] { b.titleLabel?.font = .systemFont(ofSize: 16); b.layer.cornerRadius = 5 }
        back.addAction(UIAction { [weak self] _ in self?.onBack?() }, for: .touchUpInside)
        add.addAction(UIAction { [weak self] _ in self?.onEdit?(nil) }, for: .touchUpInside)
        addBefore.addAction(UIAction { [weak self] _ in self?.onSaveBefore?() }, for: .touchUpInside)
        clear.addAction(UIAction { [weak self] _ in self?.onClearClips?() }, for: .touchUpInside)
        tabPhrase.addAction(UIAction { [weak self] _ in self?.switchTab(0) }, for: .touchUpInside)
        tabClip.addAction(UIAction { [weak self] _ in self?.switchTab(1) }, for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func switchTab(_ t: Int) {
        guard t != tab else { return }
        tab = t
        reload(theme: theme)
        scroll.contentOffset = .zero
    }

    func reload(theme t: Theme) {
        theme = t
        if !showClipTab { tab = 0 }
        backgroundColor = t.background
        for b in [back, add, addBefore, clear] { b.tintColor = t.keyText; b.backgroundColor = t.special }
        for (i, b) in [tabPhrase, tabClip].enumerated() {
            let on = i == tab
            b.tintColor = on ? t.accent : t.keyText
            b.backgroundColor = on ? t.key : .clear
            b.titleLabel?.font = .systemFont(ofSize: 15, weight: on ? .semibold : .regular)
            b.isHidden = !showClipTab
        }
        let clip = tab == 1
        // 內購：自訂常用語是完整版功能，未解鎖時不顯示新建按鈕（長按菜單在 KeyboardViewController.phraseMenu 擋）
        add.isHidden = clip || !NqUnlock.isUnlocked
        addBefore.isHidden = clip || !NqUnlock.isUnlocked
        clear.isHidden = !clip
        empty.textColor = t.hint
        rows.forEach { $0.removeFromSuperview() }
        let list: [(String, String)]     // (顯示, 上屏)
        if clip {
            list = ClipStore.items.map { (($0.pinned ? "📌 " : "") + $0.text.replacingOccurrences(of: "\n", with: " ⏎ "), $0.text) }
            empty.text = "還沒有記錄\n複製文字後再打開鍵盤，就會出現在這裏"
        } else {
            list = Learn.shared.phrases.map { ($0, $0) }
            empty.text = "還沒有常用語，點「新建」加一條"
        }
        empty.isHidden = !list.isEmpty
        rows = list.enumerated().map { i, item in
            let b = UIButton(type: .system)
            b.setTitle(item.0, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 17)
            b.titleLabel?.lineBreakMode = .byTruncatingTail
            b.contentHorizontalAlignment = .left
            b.contentEdgeInsets = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
            b.tintColor = t.keyText
            b.backgroundColor = t.key
            b.layer.cornerRadius = 6
            let s = item.1
            b.addAction(UIAction { [weak self] _ in self?.onPick?(s) }, for: .touchUpInside)
            let lp = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
            b.tag = i
            b.addGestureRecognizer(lp)
            scroll.addSubview(b)
            return b
        }
        setNeedsLayout()
    }

    @objc private func longPressed(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let v = g.view else { return }
        if tab == 1 { onClipLong?(v.tag) } else { onLong?(v.tag) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds, botH: CGFloat = 44
        let topH: CGFloat = showClipTab ? 34 : 0
        if showClipTab {
            let w: CGFloat = 84
            tabPhrase.frame = CGRect(x: 6, y: 3, width: w, height: topH - 6)
            tabClip.frame = CGRect(x: 6 + w + 4, y: 3, width: w, height: topH - 6)
        }
        scroll.frame = CGRect(x: 6, y: 4 + topH, width: b.width - 12, height: b.height - botH - 8 - topH)
        var y: CGFloat = 0
        for r in rows { r.frame = CGRect(x: 0, y: y, width: scroll.bounds.width, height: 40); y += 44 }
        empty.frame = CGRect(x: 0, y: 14, width: scroll.bounds.width, height: 44)
        scroll.contentSize = CGSize(width: scroll.bounds.width, height: y)
        let by = b.height - botH
        back.frame = CGRect(x: 6, y: by, width: 80, height: botH - 6)
        addBefore.frame = CGRect(x: b.width - 6 - 150, y: by, width: 150, height: botH - 6)
        add.frame = CGRect(x: addBefore.frame.minX - 100, y: by, width: 94, height: botH - 6)
        clear.frame = CGRect(x: b.width - 6 - 160, y: by, width: 160, height: botH - 6)
    }
}

/// 編輯常用語時在候選欄上面多出的一條：顯示正在編的文字 + 保存 / 取消
final class EditStrip: UIView {
    let label = UILabel()
    let save = UIButton(type: .system)
    let cancel = UIButton(type: .system)
    let paste = UIButton(type: .system)      // build-71（用户 2026-11-30）：新建 / 編輯常用語時可以粘貼
    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 15)
        label.lineBreakMode = .byTruncatingHead
        save.setTitle("保存", for: .normal)
        cancel.setTitle("取消", for: .normal)
        save.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        cancel.titleLabel?.font = .systemFont(ofSize: 16)
        paste.setTitle("貼上", for: .normal)
        paste.titleLabel?.font = .systemFont(ofSize: 16)
        addSubview(label); addSubview(save); addSubview(cancel); addSubview(paste)
    }
    required init?(coder: NSCoder) { fatalError() }
    /// 2026-12-13：prefix = 常用语 / @键短语（键盘里编辑 @键短语也用这条编辑条）
    func apply(theme t: Theme, text: String, prefix: String = "常用語：") {
        backgroundColor = t.key
        label.textColor = t.keyText
        save.tintColor = t.accent
        cancel.tintColor = t.keyText
        paste.tintColor = t.keyText
        label.text = prefix + text + "▏"
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds
        save.frame = CGRect(x: b.width - 58, y: 0, width: 54, height: b.height)
        cancel.frame = CGRect(x: b.width - 112, y: 0, width: 54, height: b.height)
        paste.frame = CGRect(x: b.width - 166, y: 0, width: 54, height: b.height)
        label.frame = CGRect(x: 10, y: 0, width: b.width - 180, height: b.height)
    }
}

/// 自定義顏色（build-8）：24 個預設色塊 + 色相 / 亮度兩個滑條。蓋在按鍵區上，
/// 改動立刻存進設定並重新上色（候選欄和這個面板本身就是預覽）。
/// 鍵盤擴展裏 UIColorPickerViewController 用不了，所以自己畫。
final class ColorPanel: UIView {
    var onChange: (() -> Void)?
    var onDone: (() -> Void)?

    private var swatches: [UIButton] = []
    private let hue = UISlider()
    private let bright = UISlider()
    private let hueTrack = CAGradientLayer()
    private let brightTrack = CAGradientLayer()
    private let hueLabel = UILabel()
    private let brightLabel = UILabel()
    private let done = UIButton(type: .system)
    private let reset = UIButton(type: .system)
    private var theme: Theme = .classic

    override init(frame: CGRect) {
        super.init(frame: frame)
        for (i, sw) in Theme.swatches.enumerated() {
            let b = UIButton(type: .custom)
            b.backgroundColor = UIColor(hue: sw.0, saturation: sw.1, brightness: sw.2, alpha: 1)
            b.layer.cornerRadius = 6
            b.layer.borderWidth = 1
            b.tag = i
            b.addAction(UIAction { [weak self] _ in self?.pickSwatch(i) }, for: .touchUpInside)
            addSubview(b)
            swatches.append(b)
        }
        hueTrack.startPoint = CGPoint(x: 0, y: 0.5); hueTrack.endPoint = CGPoint(x: 1, y: 0.5)
        hueTrack.colors = stride(from: 0.0, through: 1.0, by: 1.0 / 12).map {
            UIColor(hue: CGFloat($0), saturation: 0.8, brightness: 0.95, alpha: 1).cgColor
        }
        brightTrack.startPoint = CGPoint(x: 0, y: 0.5); brightTrack.endPoint = CGPoint(x: 1, y: 0.5)
        for (l, tr) in [(hueTrack, hue), (brightTrack, bright)] {
            l.cornerRadius = 5
            layer.addSublayer(l)
            tr.minimumTrackTintColor = .clear
            tr.maximumTrackTintColor = .clear
            tr.setMinimumTrackImage(UIImage(), for: .normal)
            tr.setMaximumTrackImage(UIImage(), for: .normal)
            addSubview(tr)
        }
        hue.minimumValue = 0; hue.maximumValue = 1
        bright.minimumValue = 0.12; bright.maximumValue = 1
        hue.addAction(UIAction { [weak self] _ in self?.slid() }, for: .valueChanged)
        bright.addAction(UIAction { [weak self] _ in self?.slid() }, for: .valueChanged)
        hueLabel.text = "色相"; brightLabel.text = "亮度"
        for l in [hueLabel, brightLabel] { l.font = .systemFont(ofSize: 14); addSubview(l) }
        done.setTitle("完成", for: .normal)
        reset.setTitle("經典配色", for: .normal)
        for b in [done, reset] {
            b.titleLabel?.font = .systemFont(ofSize: 16, weight: .medium)
            b.layer.cornerRadius = 5
            addSubview(b)
        }
        done.addAction(UIAction { [weak self] _ in self?.onDone?() }, for: .touchUpInside)
        reset.addAction(UIAction { [weak self] _ in
            Settings.shared.skin = 0
            self?.onChange?()
            self?.onDone?()
        }, for: .touchUpInside)
        syncSliders()
    }
    required init?(coder: NSCoder) { fatalError() }

    func apply(theme t: Theme) {
        theme = t
        backgroundColor = t.background
        hueLabel.textColor = t.candText
        brightLabel.textColor = t.candText
        done.backgroundColor = t.accent; done.tintColor = t.accentText
        reset.backgroundColor = t.key; reset.tintColor = t.keyText
        let c = Settings.shared.customColor
        for (i, b) in swatches.enumerated() {
            let sw = Theme.swatches[i]
            let on = abs(sw.0 - c.h) < 0.005 && abs(sw.1 - c.s) < 0.005 && abs(sw.2 - c.b) < 0.005
            b.layer.borderColor = (on ? t.candText : t.shadow.withAlphaComponent(0.4)).cgColor
            b.layer.borderWidth = on ? 3 : 1
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        brightTrack.colors = [UIColor(hue: c.h, saturation: c.s, brightness: 0.12, alpha: 1).cgColor,
                              UIColor(hue: c.h, saturation: c.s, brightness: 1, alpha: 1).cgColor]
        CATransaction.commit()
        hue.thumbTintColor = UIColor(hue: c.h, saturation: max(c.s, 0.6), brightness: 0.95, alpha: 1)
        bright.thumbTintColor = UIColor(hue: c.h, saturation: c.s, brightness: c.b, alpha: 1)
    }

    private func syncSliders() {
        let c = Settings.shared.customColor
        hue.value = Float(c.h)
        bright.value = Float(c.b)
    }

    private func pickSwatch(_ i: Int) {
        let sw = Theme.swatches[i]
        Settings.shared.customColor = (sw.0, sw.1, sw.2)
        Settings.shared.skin = 3
        syncSliders()
        onChange?()
    }

    private func slid() {
        var c = Settings.shared.customColor
        let newH = CGFloat(hue.value)
        if abs(newH - c.h) > 0.001 && c.s < 0.15 { c.s = 0.5 }     // 灰色時拖色相：給點飽和度才看得出
        c.h = newH
        c.b = CGFloat(bright.value)
        Settings.shared.customColor = c
        Settings.shared.skin = 3
        onChange?()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds, pad: CGFloat = 8
        let cols = b.width > 560 ? 12 : 8, rows = (swatches.count + cols - 1) / cols
        let botH: CGFloat = 40, sliderH: CGFloat = 34
        let gridH = max(36, b.height - botH - sliderH * 2 - 8)
        let cw = (b.width - pad * 2) / CGFloat(cols)
        let ch = min(36, gridH / CGFloat(rows))
        for (i, s) in swatches.enumerated() {
            s.frame = CGRect(x: pad + CGFloat(i % cols) * cw + 3, y: 6 + CGFloat(i / cols) * ch + 3,
                             width: cw - 6, height: ch - 6)
        }
        var y = 6 + CGFloat(rows) * ch + 2
        for (l, tr, track) in [(hueLabel, hue, hueTrack), (brightLabel, bright, brightTrack)] {
            l.frame = CGRect(x: pad + 2, y: y, width: 40, height: sliderH)
            tr.frame = CGRect(x: pad + 46, y: y, width: b.width - pad * 2 - 50, height: sliderH)
            CATransaction.begin(); CATransaction.setDisableActions(true)
            track.frame = CGRect(x: tr.frame.minX, y: tr.frame.midY - 5, width: tr.frame.width, height: 10)
            CATransaction.commit()
            y += sliderH
        }
        let by = b.height - botH
        reset.frame = CGRect(x: pad, y: by, width: 100, height: botH - 6)
        done.frame = CGRect(x: b.width - pad - 100, y: by, width: 100, height: botH - 6)
    }
}
