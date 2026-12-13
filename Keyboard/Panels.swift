import UIKit

/// 點候選欄右邊的箭頭：所有候選鋪滿鍵盤區
final class CandGridView: UIView {
    var onSelect: ((Int) -> Void)?
    var onLong: ((Int) -> Void)?
    var onClose: (() -> Void)?
    private let scroll = UIScrollView()
    private let close = UIButton(type: .system)
    private var cells: [CandCell] = []
    private let sep: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(scroll)
        scroll.nqNoEdgeEffect()
        close.setTitle("返回", for: .normal)
        close.titleLabel?.font = .systemFont(ofSize: 16)
        close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        addSubview(close)
    }
    required init?(coder: NSCoder) { fatalError() }

    func reload(cands: [Cand], highlightFirst: Bool, theme t: Theme) {
        backgroundColor = t.background
        close.tintColor = t.keyText
        cells.forEach { $0.removeFromSuperview() }
        cells = cands.indices.map { i in
            let c = CandCell()
            c.set(word: cands[i].word, hint: cands[i].hint, index: i, theme: t, first: i == 0 && highlightFirst, user: cands[i].user,
                  guess: cands[i].guess, adjacent: cands[i].adjacent)
            c.backgroundColor = .clear
            c.onTap = { [weak self] i in self?.onSelect?(i) }
            c.onLong = { [weak self] i in self?.onLong?(i) }
            scroll.addSubview(c)
            return c
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        close.frame = CGRect(x: bounds.width - 70, y: bounds.height - 44, width: 64, height: 40)
        scroll.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - 46)
        let rowH: CGFloat = 46
        let minW = (bounds.width - 8) / 6
        var x: CGFloat = 4, y: CGFloat = 0
        for c in cells {
            let w = max(minW, c.preferredWidth)
            if x + w > bounds.width - 4 && x > 4 { x = 4; y += rowH }
            c.frame = CGRect(x: x, y: y, width: min(w, bounds.width - 8), height: rowH)
            x += w
        }
        scroll.contentSize = CGSize(width: bounds.width, height: y + rowH)
    }

    @objc private func closeTapped() { onClose?() }
}

/// 鍵盤裏的設定面板（點候選欄上的齒輪）。
/// build-19 重做（用户 2026-10-21）：
///  - iOS 原生分組圓角列表（UITableView .insetGrouped），系統背景色 / 標籤色、原生 UISwitch，強調色 = 主題強調色；
///    分組和標題、腳註和主程式的全屏設定頁同一套（SharedSettings.swift NqSettingsLayout）。build-16～18 的卡片樣式、
///    次要色小字、頂上的“高度 要/實”診斷行都去掉。深淺色：經典深色（或深色底的自定義配色）用深色外觀，其餘淺色。
///  - 打開時鍵盤高度不變；列表往上拉時鍵盤跟手長高（像拉一張底部面板，頂部不鎖、不吸附），長到上限後才在列表裏滾動；
///    往下拉回跟手變矮，最低回到原高度；鬆手停在當前高度（列表自己的減速會再帶一點）。高度怎麼改由控制器決定
///    （onGrow，節流 30 次/秒），這裏只把“拉了多少”交出去，並把用掉的那部分從列表滾動量里扣掉（內容在螢幕上不跳）。
///  - 使用說明、快捷標點鍵位、界面風格是蓋在上面的子頁（SettingsPages.swift）。
final class SettingsPanel: UIView, UITableViewDataSource, UITableViewDelegate {
    var onClose: (() -> Void)?
    var onSkin: (() -> Void)?
    var onSkinPack: (() -> Void)?      // 1.0.1：皮膚
    var onCustomColor: (() -> Void)?
    /// build-15：中文鍵盤佈局改了（26 鍵 / 九宮格）
    var onLayout: (() -> Void)?
    /// 2026-12-10：無痕模式改了
    var onIncognito: (() -> Void)?
    /// 2026-12-10：震動反饋改了
    var onHaptic: (() -> Void)?
    /// build-35：碼表 86 / 98 換了
    var onEdition: (() -> Void)?
    /// build-19：自定義快捷標點鍵位改了
    var onPunctKey: (() -> Void)?
    /// build-26：預設候選字改了
    var onIdleChars: (() -> Void)?
    /// build-44：iPad 上排快捷鍵改了
    var onPadBand: (() -> Void)?
    /// build-19：要求鍵盤長高 delta（負 = 變矮），返回實際改了多少
    var onGrow: ((CGFloat) -> CGFloat)?

    private let header = UIView()
    private let titleLabel = UILabel()
    private let done = UIButton(type: .system)
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private var theme: Theme = .classic
    private var subPage: UIView?
    /// 2026-12-07（用户）：底部四個標籤 輸入 / 外觀 / 詞庫 / 關於；sections = 當前標籤的分組
    private let tabs = NqSettingsLayout.tabs(pad: UIDevice.current.userInterfaceIdiom == .pad)   // build-44：上排快捷鍵只 iPad
    private var tab = 0
    private var sections: [NqSettingsLayout.Section] { tabs[tab].sections }
    private let tabBar = UIView()
    private var tabButtons: [UIButton] = []
    private static let tabBarHeight: CGFloat = 44
    /// 2026-12-07（用户定：長說明收起）：每個開關的說明預設不顯示，點標題右邊的 ⓘ 才在這一行下面展開（再點收起）
    private var expanded = Set<String>()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemGroupedBackground
        titleLabel.text = "念青輸入法設定"   // build-45（用户 2026-11-02 00:42/00:51）：原「設定」太單薄
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.adjustsFontSizeToFitWidth = true     // build-45：窄屏/大字時縮一點，不壓「完成」
        titleLabel.minimumScaleFactor = 0.8
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center
        done.setTitle("完成", for: .normal)
        done.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        done.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)
        header.addSubview(titleLabel)
        header.addSubview(done)
        addSubview(header)
        table.dataSource = self
        table.delegate = self
        table.backgroundColor = .clear
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 48
        table.sectionFooterHeight = UITableView.automaticDimension
        table.alwaysBounceVertical = true
        table.keyboardDismissMode = .none
        addSubview(table)
        // 頂部一行說明：全部設定也在主程式裏（鍵盤擴展不能直接打開主程式，見 docs/程式說明.md）
        let tip = UILabel()
        tip.text = "改動立即生效。"  // build-28；2026-12-07 收短（同五筆，同步說明在應用裏）
        tip.font = .systemFont(ofSize: 13)
        tip.textColor = .secondaryLabel
        tip.numberOfLines = 0
        let tipBox = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        tip.translatesAutoresizingMaskIntoConstraints = false
        tipBox.addSubview(tip)
        NSLayoutConstraint.activate([
            tip.leadingAnchor.constraint(equalTo: tipBox.leadingAnchor, constant: 20),
            tip.trailingAnchor.constraint(equalTo: tipBox.trailingAnchor, constant: -20),
            tip.topAnchor.constraint(equalTo: tipBox.topAnchor, constant: 6),
            tip.bottomAnchor.constraint(equalTo: tipBox.bottomAnchor, constant: -2),
        ])
        table.tableHeaderView = tipBox
        // 底欄
        tabBar.backgroundColor = .secondarySystemGroupedBackground
        let line = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 1 / UIScreen.main.scale))
        line.backgroundColor = .separator
        line.autoresizingMask = [.flexibleWidth]
        tabBar.addSubview(line)
        for (i, t) in tabs.enumerated() {
            var cfg = UIButton.Configuration.plain()
            cfg.image = UIImage(systemName: t.icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium))
            cfg.imagePlacement = .top
            cfg.imagePadding = 2
            cfg.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 0, bottom: 2, trailing: 0)
            var title = AttributedString(t.title)
            title.font = UIFont.systemFont(ofSize: 10, weight: .medium)
            cfg.attributedTitle = title
            let b = UIButton(configuration: cfg)
            b.tag = i
            b.addAction(UIAction { [weak self] _ in self?.selectTab(i) }, for: .touchUpInside)
            tabBar.addSubview(b)
            tabButtons.append(b)
        }
        addSubview(tabBar)
        updateTabButtons()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func selectTab(_ i: Int) {
        guard i != tab, i < tabs.count else { return }
        tab = i
        updateTabButtons()
        table.tableHeaderView?.isHidden = i != 0
        table.reloadData()
        table.setContentOffset(CGPoint(x: 0, y: -table.adjustedContentInset.top), animated: false)
    }
    private func updateTabButtons() {
        for b in tabButtons { b.tintColor = b.tag == tab ? theme.accent : .secondaryLabel }
    }

    /// 深色底的主題用深色外觀（系統顏色跟着變）
    static func isDark(_ t: Theme) -> Bool {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        t.background.getRed(&r, green: &g, blue: &b, alpha: &a)
        return 0.299 * r + 0.587 * g + 0.114 * b < 0.45
    }

    func build(theme t: Theme) {
        theme = t
        overrideUserInterfaceStyle = Self.isDark(t) ? .dark : .light
        tintColor = t.accent
        done.tintColor = t.accent
        updateTabButtons()
        table.reloadData()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        header.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 40)
        titleLabel.frame = header.bounds.insetBy(dx: 72, dy: 0)   // build-45：兩邊各讓出「完成」的 72，標題仍居中
        done.frame = CGRect(x: bounds.width - 72, y: 0, width: 64, height: 40)
        let tb = Self.tabBarHeight + safeAreaInsets.bottom
        table.frame = CGRect(x: 0, y: 40, width: bounds.width, height: max(0, bounds.height - 40 - tb))
        tabBar.frame = CGRect(x: 0, y: bounds.height - tb, width: bounds.width, height: tb)
        if let line = tabBar.subviews.first { line.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1 / UIScreen.main.scale) }
        let bw = bounds.width / CGFloat(max(1, tabButtons.count))
        for (i, b) in tabButtons.enumerated() { b.frame = CGRect(x: CGFloat(i) * bw, y: 0, width: bw, height: Self.tabBarHeight) }
        if let h = table.tableHeaderView {
            let fit = h.systemLayoutSizeFitting(CGSize(width: table.bounds.width, height: 0),
                                                withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
            if abs(h.frame.height - fit.height) > 0.5 || abs(h.frame.width - table.bounds.width) > 0.5 {
                h.frame = CGRect(x: 0, y: 0, width: table.bounds.width, height: fit.height)
                table.tableHeaderView = h
            }
        }
        subPage?.frame = bounds
    }

    // MARK: 跟手長高
    private var adjusting = false
    private var lastGrow: CFTimeInterval = 0
    private var growPending = false
    private static let growInterval: CFTimeInterval = 1.0 / 30

    func scrollViewDidScroll(_ sv: UIScrollView) {
        guard !adjusting, onGrow != nil else { return }
        let now = CACurrentMediaTime()
        if now - lastGrow < Self.growInterval {
            guard !growPending else { return }
            growPending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + (Self.growInterval - (now - lastGrow))) { [weak self] in
                guard let self else { return }
                self.growPending = false
                self.growStep(self.table)
            }
            return
        }
        growStep(sv)
    }

    private func growStep(_ sv: UIScrollView) {
        guard let grow = onGrow else { return }
        let top = -sv.adjustedContentInset.top
        let y = sv.contentOffset.y - top               // > 0：內容被往上推了；< 0：在頂上往下拉
        guard abs(y) >= 1 else { return }
        lastGrow = CACurrentMediaTime()
        let applied = grow(y)                           // 往上推 → 長高；往下拉 → 變矮（到原高度為止）
        guard abs(applied) >= 0.5 else { return }
        adjusting = true
        // 鍵盤長高 d：面板頂邊往上 d；把滾動量也減 d，內容在螢幕上的位置不變（跟着手指走）
        sv.contentOffset = CGPoint(x: sv.contentOffset.x, y: sv.contentOffset.y - applied)
        adjusting = false
    }

    // MARK: 子頁
    private func showSub(_ v: UIView) {
        subPage?.removeFromSuperview()
        v.frame = bounds
        addSubview(v)
        subPage = v
    }
    private func closeSub() { subPage?.removeFromSuperview(); subPage = nil; table.reloadData() }

    private func openHelp() {
        let v = HelpPage(theme: theme)
        v.overrideUserInterfaceStyle = overrideUserInterfaceStyle
        v.onBack = { [weak self] in self?.closeSub() }
        showSub(v)
    }
    private func openPunctKey() {
        let v = PunctKeyEditor(theme: theme)
        v.overrideUserInterfaceStyle = overrideUserInterfaceStyle
        v.onBack = { [weak self] in self?.closeSub() }
        v.onChange = { [weak self] in self?.onPunctKey?() }
        showSub(v)
    }
    private func openIdleChars() {
        let v = IdleCharsEditor(theme: theme)
        v.overrideUserInterfaceStyle = overrideUserInterfaceStyle
        v.onBack = { [weak self] in self?.closeSub() }
        v.onChange = { [weak self] in self?.onIdleChars?() }
        showSub(v)
    }
    private func openPadBand() {
        let v = PadBandEditor(theme: theme)
        v.overrideUserInterfaceStyle = overrideUserInterfaceStyle
        v.onBack = { [weak self] in self?.closeSub() }
        v.onChange = { [weak self] in self?.onPadBand?() }
        showSub(v)
    }
    /// 2026-12-13：@键短语二级页（AtPhraseEditor，三款共用）。新增 / 改一条交给键盘控制器（onEditAt）：收起设置、用英文键盘打进编辑条
    static let atText = AtPhraseEditorText(
        title: "@鍵短語", back: "設定", add: "新增", full: "已滿 5 個（刪除一個才能再加）", empty: "尚未設定",
        header: "已設 %d 個，最多 %d 個",
        footer: "長按 @ 鍵時列出（電郵在前，全形＠、半形@ 在後）。點一條修改、點「新增」加入：鍵盤會換成英文鍵盤，在上方編輯列打字，打好點「保存」。左邊 ⊖ 刪除，按住右邊 ≡ 拖動排序。與「念青輸入法」App 裏的同一份（需開啟「允許完全取用」才同步）。")
    var onEditAt: ((Int?) -> Void)?
    func openAtPhrases() {
        let v = AtPhraseEditor(text: Self.atText, accent: theme.accent, load: { NqPrefs.atEmails }, save: { NqPrefs.atEmails = $0 })
        v.overrideUserInterfaceStyle = overrideUserInterfaceStyle
        v.onBack = { [weak self] in self?.closeSub() }
        v.onEdit = { [weak self] i in self?.onEditAt?(i) }
        showSub(v)
    }
    private func openSkin() {
        // 2026-12-13：按顯示順序列（經典 可愛粉色 海洋藍 彩虹 極光幻彩 自定義），選中項 / 點選都換算成存值
        let order = NqSettingsLayout.skinChoices
        let v = ChoicePage(title: "界面風格", choices: order.map { $0.name }, selected: order.firstIndex { $0.value == ColorThemes.normalizedStyle(Settings.shared.skin) } ?? 0, theme: theme,
                           footer: "經典、彩虹、極光幻彩跟隨系統深淺色。選「自定義」後挑一個顏色，其餘顏色自動配好。")
        v.overrideUserInterfaceStyle = overrideUserInterfaceStyle
        v.onBack = { [weak self] in self?.closeSub() }
        v.onPick = { [weak self] i in
            guard let self else { return }
            self.closeSub()
            let s = order[max(0, min(order.count - 1, i))].value
            if s == 3 { self.onCustomColor?(); return }
            Settings.shared.skin = s
            self.onSkin?()
        }
        showSub(v)
    }

    /// 1.0.1 皮膚：無 / 內置皮膚（SkinCatalog）。和「界面風格」疊加：皮膚只換按鍵底紋、鍵盤背景等，其餘照界面風格
    private func openSkinPack() {
        // 內購：皮膚是完整版功能。鍵盤裏不放購買界面（App 審核 4.4.1），只提示到主程式解鎖
        guard NqUnlock.isUnlocked else { Toast.show("皮膚屬完整版功能，請在「念青輸入法」應用中解鎖", in: self, theme: theme); return }
        let v = ChoicePage(title: "皮膚", choices: SkinCatalog.choiceNames, selected: SkinCatalog.index(of: NqPrefs.skinPack), theme: theme,
                           footer: "皮膚只換鍵盤背景和按鍵底紋，候選欄、「繁」和麪板仍按界面風格。選「無」即原來的樣子。\n「我的照片」：在「念青輸入法」應用的設定裏選照片、調鍵面透明度和模糊；鍵盤需開啟「允許完全取用」才能讀到照片。")
        v.overrideUserInterfaceStyle = overrideUserInterfaceStyle
        v.onBack = { [weak self] in self?.closeSub() }
        v.onPick = { [weak self] i in
            guard let self else { return }
            self.closeSub()
            NqPrefs.skinPack = SkinCatalog.id(at: i)
            self.onSkinPack?()
        }
        showSub(v)
    }

    // MARK: 表格
    func numberOfSections(in tableView: UITableView) -> Int { sections.count }
    func tableView(_ tableView: UITableView, numberOfRowsInSection s: Int) -> Int { sections[s].rows.count }
    func tableView(_ tableView: UITableView, titleForHeaderInSection s: Int) -> String? { sections[s].title }
    func tableView(_ tableView: UITableView, titleForFooterInSection s: Int) -> String? { sections[s].footer }
    /// build-45（用户 2026-11-02）：頂部說明（tableHeaderView）和第一組「輸入」標題之間太開 → 只把第 0 組標題的高度收緊
    /// （標題文字仍貼在標題區底部，上方留白變小）；其它組仍用系統預設高度，iPhone / iPad 同樣。
    static let firstHeaderHeight: CGFloat = 30
    func tableView(_ tableView: UITableView, heightForHeaderInSection s: Int) -> CGFloat {
        s == 0 && !sections[s].title.isEmpty ? Self.firstHeaderHeight : UITableView.automaticDimension
    }
    /// build-35：組標題用組的顏色、加粗
    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection s: Int) {
        guard let h = view as? UITableViewHeaderFooterView else { return }
        h.textLabel?.textColor = Self.color(NqSettingsLayout.tint(sections[s].title))
        h.textLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
    }
    private static func color(_ t: (r: Double, g: Double, b: Double)) -> UIColor {
        UIColor(red: t.r, green: t.g, blue: t.b, alpha: 1)
    }
    /// build-35：行前面的圖標 = 組顏色的圓角小方塊 + 白色符號（29×29，和系統設定一樣）
    private static var iconCache: [String: UIImage] = [:]
    private static func iconImage(_ name: String, _ bg: UIColor) -> UIImage? {
        let key = name + bg.description
        if let i = iconCache[key] { return i }
        let size = CGSize(width: 29, height: 29)
        let cfg = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        let sym = (UIImage(systemName: name, withConfiguration: cfg) ?? UIImage(systemName: "circle", withConfiguration: cfg))?
            .withTintColor(.white, renderingMode: .alwaysOriginal)
        let img = UIGraphicsImageRenderer(size: size).image { _ in
            bg.setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 7).fill()
            if let sym {
                // 2026-12-07（用户：碼表旁的表格圖標又下沉）：按符號的對齊框居中（SF 符號的 size 含基線下的留白，直接居中會偏下）
                let s = sym.size, a = sym.alignmentRectInsets
                let w = s.width - a.left - a.right, h = s.height - a.top - a.bottom
                sym.draw(in: CGRect(x: (size.width - w) / 2 - a.left, y: (size.height - h) / 2 - a.top, width: s.width, height: s.height))
            }
        }
        iconCache[key] = img
        return img
    }
    private func decorate(_ c: UITableViewCell, _ ip: IndexPath) -> UITableViewCell {
        let sec = sections[ip.section]
        c.imageView?.image = Self.iconImage(NqSettingsLayout.icon(sec.rows[ip.row]), Self.color(NqSettingsLayout.tint(sec.title)))
        return c
    }

    private func option(_ key: String) -> NqOption? { NqOption.all.first { $0.key == key } }

    func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        decorate(makeCell(ip), ip)
    }

    private func makeCell(_ ip: IndexPath) -> UITableViewCell {
        let row = sections[ip.section].rows[ip.row]
        let c = IconTopCell(style: .subtitle, reuseIdentifier: nil)
        c.selectionStyle = .none
        c.textLabel?.font = .systemFont(ofSize: 17)
        c.textLabel?.textColor = .label
        c.textLabel?.numberOfLines = 0
        c.detailTextLabel?.font = .systemFont(ofSize: 13)
        c.detailTextLabel?.textColor = .secondaryLabel
        c.detailTextLabel?.numberOfLines = 0
        switch row {
        case .option(let key):
            guard let o = option(key) else { break }
            c.textLabel?.text = o.title
            c.detailTextLabel?.text = expanded.contains(key) ? o.detail : nil
            c.indentationLevel = key == "spaceSeg" ? 1 : 0      // 2026-12-06：整句切分從屬於空格上屏
            let sw = UISwitch()
            sw.isOn = o.isOn
            sw.onTintColor = theme.accent
            sw.addAction(UIAction { [weak sw, weak self] _ in
                Settings.shared.set(o, sw?.isOn ?? false)
                if o.key == "zWild" { self?.onEdition?() }      // 2026-12-04：萬能鍵 z 開關 = 換碼表（NqCj5 ↔ NqCj5Z），同「碼表」切換
            }, for: .valueChanged)
            // 2026-12-07（同五筆）：ⓘ + 開關
            let info = UIButton(type: .system)
            info.setImage(UIImage(systemName: expanded.contains(key) ? "info.circle.fill" : "info.circle",
                                  withConfiguration: UIImage.SymbolConfiguration(pointSize: 17)), for: .normal)
            info.tintColor = .tertiaryLabel
            info.accessibilityLabel = "說明"
            info.addAction(UIAction { [weak self] _ in self?.toggleInfo(key) }, for: .touchUpInside)
            sw.sizeToFit()
            let box = UIView(frame: CGRect(x: 0, y: 0, width: 36 + sw.bounds.width, height: max(36, sw.bounds.height)))
            info.frame = CGRect(x: 0, y: (box.bounds.height - 36) / 2, width: 36, height: 36)
            sw.frame.origin = CGPoint(x: 36, y: (box.bounds.height - sw.bounds.height) / 2)
            box.addSubview(info); box.addSubview(sw)
            c.accessoryView = box
        case .edition:
            // build-35：碼表 86 / 98（一個鍵盤裏切換；自造詞、詞序、導入詞庫各自分開）
            // build-44：四選一 86五筆 / 98五筆 / 一號詞庫 / 二號詞庫（未導入的不出現）。四個放不下右邊，分段控件放在說明下面整行
            // build-49：86五筆 / 98五筆 / 臨時拼音 / 一號詞庫 / 二號詞庫（一號、二號未導入的不出現）；至少三個，分段控件總是整行
            c.textLabel?.text = "碼表"
            let cur = NqPrefs.selectedTable(available: Engine.shared.availableSlots)
            // build-51：最多六段（86 / 98 / 新世紀 / 臨時拼音 / 一號 / 二號）；六段擺不下時不列新世紀（正選着時照列）。
            // 行寬 = 設定面板寬減兩邊邊距和留白（保守按 72）
            let rowW = (table.bounds.width > 0 ? table.bounds.width : UIScreen.main.bounds.width) - 72
            let tables = NqTable.shown(available: Engine.shared.availableSlots, selected: cur,
                                       fits: { FitSegmentedControl.fits($0.map { NqTable.short($0) }, width: rowW) })
            c.detailTextLabel?.text = nil       // 2026-12-07：說明收起（組底一句已說清）
            let seg = FitSegmentedControl(items: tables.map { NqTable.short($0) })   // build-49：詞庫名長時自動縮小字號（≥ 0.6 倍）再截斷
            seg.selectedSegmentIndex = tables.firstIndex(of: cur) ?? 0
            seg.addAction(UIAction { [weak self, weak seg] _ in
                let i = seg?.selectedSegmentIndex ?? 0
                NqPrefs.selectTable(tables[max(0, min(tables.count - 1, i))])
                self?.onEdition?()
            }, for: .valueChanged)
            if tables.count > 2 {
                c.detailTextLabel?.text = "\n\n"   // 給下面的分段控件留出位置
                seg.translatesAutoresizingMaskIntoConstraints = false
                c.contentView.addSubview(seg)
                NSLayoutConstraint.activate([
                    seg.leadingAnchor.constraint(equalTo: c.contentView.layoutMarginsGuide.leadingAnchor),
                    seg.trailingAnchor.constraint(equalTo: c.contentView.layoutMarginsGuide.trailingAnchor),
                    seg.bottomAnchor.constraint(equalTo: c.contentView.bottomAnchor, constant: -10),
                ])
            } else {
                seg.sizeToFit()
                c.accessoryView = seg
            }
        case .conv:
            c.textLabel?.text = "簡繁轉換"
            let seg = UISegmentedControl(items: ["不轉換", "转简", "轉繁"])
            seg.selectedSegmentIndex = Settings.shared.conv
            seg.addAction(UIAction { [weak seg] _ in Settings.shared.conv = seg?.selectedSegmentIndex ?? 0 }, for: .valueChanged)
            seg.sizeToFit()
            c.accessoryView = seg
        case .keyface:
            c.textLabel?.text = "中文鍵面"
            let seg = UISegmentedControl(items: ["字根", "大寫", "小寫"])
            seg.selectedSegmentIndex = Settings.shared.cjFace
            seg.addAction(UIAction { [weak self, weak seg] _ in
                Settings.shared.cjFace = seg?.selectedSegmentIndex ?? 0
                self?.onLayout?()
            }, for: .valueChanged)
            seg.sizeToFit()
            c.accessoryView = seg
        case .layout:
            c.textLabel?.text = "中文鍵盤佈局"
            let seg = UISegmentedControl(items: ["26 鍵", "九宮格"])
            seg.selectedSegmentIndex = Settings.shared.t9 ? 1 : 0
            seg.addAction(UIAction { [weak self, weak seg] _ in
                Settings.shared.t9 = (seg?.selectedSegmentIndex ?? 0) == 1
                self?.onLayout?()
            }, for: .valueChanged)
            seg.sizeToFit()
            c.accessoryView = seg
        case .skin:
            let v1 = UITableViewCell(style: .value1, reuseIdentifier: nil)
            v1.textLabel?.text = "界面風格"
            v1.detailTextLabel?.text = NqSettingsLayout.skinNames[ColorThemes.normalizedStyle(Settings.shared.skin)]
            v1.accessoryType = .disclosureIndicator
            return v1
        case .skinPack:
            let v1 = UITableViewCell(style: .value1, reuseIdentifier: nil)
            v1.textLabel?.text = "皮膚"
            v1.detailTextLabel?.text = NqUnlock.isUnlocked ? SkinCatalog.choiceNames[SkinCatalog.index(of: NqPrefs.skinPack)] : "完整版"
            v1.accessoryType = .disclosureIndicator
            return v1
        case .customColor:
            c.textLabel?.text = "自定義顏色"
            c.detailTextLabel?.text = nil
            c.accessoryType = .disclosureIndicator
            c.selectionStyle = .default
        case .clicks:
            c.textLabel?.text = "按鍵聲音"
            let sw = UISwitch()
            sw.isOn = Settings.shared.clicks
            sw.onTintColor = theme.accent
            sw.addAction(UIAction { [weak sw] _ in Settings.shared.clicks = sw?.isOn ?? true }, for: .valueChanged)
            c.accessoryView = sw
        case .incognito:
            c.textLabel?.text = "無痕模式"
            c.detailTextLabel?.text = "不調詞序、不造詞、不記聯想和剪貼板；只在你手動打開時生效"
            let sw = UISwitch()
            sw.isOn = NqPrefs.incognito
            sw.onTintColor = theme.accent
            sw.addAction(UIAction { [weak self, weak sw] _ in
                NqPrefs.incognito = sw?.isOn ?? false
                self?.onIncognito?()
            }, for: .valueChanged)
            c.accessoryView = sw
        case .altStyle:
            // 2026-12-10 上檔顯示：字母鍵角上的小字（關設定面板時重排鍵帽生效）
            c.textLabel?.text = "上檔顯示"
            let seg = UISegmentedControl(items: NqPrefs.altStyleNames)
            seg.selectedSegmentIndex = NqPrefs.altStyle
            seg.addAction(UIAction { [weak seg] _ in NqPrefs.altStyle = seg?.selectedSegmentIndex ?? 1 }, for: .valueChanged)
            seg.sizeToFit()
            c.accessoryView = seg
        case .atEmails:
            // 2026-12-13（用戶）：@鍵短語在鍵盤裏也能編輯——點進二級頁（AtPhraseEditor，三款共用）增刪改、排序，最多 5 個
            let v1 = UITableViewCell(style: .value1, reuseIdentifier: nil)
            let n = NqPrefs.atEmails.count
            v1.textLabel?.text = "@鍵短語"
            v1.detailTextLabel?.text = n == 0 ? "未設定" : "已設 \(n) 個"
            v1.accessoryType = .disclosureIndicator
            return v1
        case .haptic:
            c.textLabel?.text = "震動反饋"
            let seg = UISegmentedControl(items: NqPrefs.hapticNames)
            seg.selectedSegmentIndex = Settings.shared.haptic
            seg.addAction(UIAction { [weak self, weak seg] _ in
                Settings.shared.haptic = seg?.selectedSegmentIndex ?? 0
                self?.onHaptic?()
            }, for: .valueChanged)
            seg.sizeToFit()
            c.accessoryView = seg
        case .punctKey:
            let v1 = UITableViewCell(style: .value1, reuseIdentifier: nil)
            let pk = PunctKeyStore.load()
            v1.textLabel?.text = "自定義快捷標點鍵位"
            v1.detailTextLabel?.text = "點 \(pk.tap)  上劃 \(pk.up)"
            v1.accessoryType = .disclosureIndicator
            return v1
        case .padBand:
            // build-44：iPad 上排快捷鍵
            let v1 = UITableViewCell(style: .value1, reuseIdentifier: nil)
            v1.textLabel?.text = "上排快捷鍵"
            v1.detailTextLabel?.text = PadBandStore.load().prefix(5).map { PadBand.title($0) }.joined(separator: " ") + "…"
            v1.accessoryType = .disclosureIndicator
            return v1
        case .idleChars:
            let v1 = UITableViewCell(style: .value1, reuseIdentifier: nil)
            v1.textLabel?.text = "預設候選字"
            v1.detailTextLabel?.text = IdleCharsStore.load().prefix(6).joined() + "…"
            v1.accessoryType = .disclosureIndicator
            return v1
        case .about:
            // build-35：98 碼表時顯示「念青五筆98」；build-51：不再顯示版本特徵詞（上架版，用户 2026-11-10）
            let ed = Engine.shared.edition
            c.textLabel?.text = "念青輸入法 \(Settings.buildInfo)"
            // build-44：碼表名按四選一（一號 / 二號詞庫）；build-49：臨時拼音顯示「臨時拼音（86五筆）」——自造詞是底層五筆的
            let tname = Engine.shared.phonetic != 0 ? NqTable.label(Engine.shared.phonetic) : Engine.shared.pinyinTable ? "\(NqTable.label(NqTable.pinyin))（\(NqEdition.label(ed))）" : NqTable.label(Engine.shared.table)
            var d = "碼表：\(tname)　自造詞 \(nq_user_count()) 個"
            // build-21：「名稱校驗」一行不再顯示（build-48 起校驗本身也已去掉）。
            // build-48（上架預審）：碼表沒讀出來時的提示改成面向用户、說清楚怎麼辦
            if !Engine.shared.ready { d += "\n碼表未能載入，暫時無法輸入中文。請收起鍵盤後重新打開；仍不行時，請重啟裝置，或在系統「設定」中刪除並重新加入念青輸入法鍵盤。" }
            // build-28：導入詞庫狀態
            if Engine.shared.importCount > 0 {
                d += "\n\(NqTable.label(Engine.shared.table)) \(Engine.shared.importCount) 條（已替換內置碼表），碼長 \(Engine.shared.maxCodes)"
                if !SharedPrefs.groupAllowed { d += "\n未開啟「允許完全取用」：繼續使用已導入的詞庫，更換或更新需開啟" }
            }
            else if !SharedPrefs.groupAllowed && Engine.shared.availableSlots.isEmpty { d += "\n導入詞庫：未開啟「允許完全取用」，使用內置碼表" }
            else if Engine.shared.availableSlots.isEmpty { d += "\n導入詞庫：未導入（可在「念青輸入法」應用中導入）" }
            else { d += "\n導入詞庫：" + ImportDict.slots.filter { Engine.shared.availableSlots.contains($0) }.map { NqTable.label($0) }.joined(separator: "、") + " 已導入，可在「碼表」中選用" }
            #if NQ_DIAG
            // build-21：控制器實例記錄 = 每個實例一行（建於進程+X；其餘毫秒從該實例創建算）；啟動記錄 = 每進程一行
            // build-24：「出現高度」挪到【診斷版】第一行下面（build-23 放在最後，截圖裏看不到）
            d += "\n【診斷版】\(LaunchDiag.line)"
            d += "\n出現高度（最近 4 次；鍵頂 = 按鍵區頂邊，正常 iPhone 豎屏根 262、鍵頂比根頂低 46；iPad 豎屏根 355、鍵頂 85——build-42）：\n" + HeightDiag.appearLines.joined(separator: "\n")
            // build-45：上屏流水（微信搜索框“一跳”/第一個字被扣住）
            d += "\n上屏流水（build-45，最近 40 條，新的在上；前/後 = insertText 前 / 剛 insertText 後的游標前文字，+1輪 = 下一輪主循環再讀）：\n" + CommitDiag.lines.joined(separator: "\n")
            // build-47：鍵盤消失時釋放界面（防舊控制器連同視圖越積越多）；第一行【診斷版】末尾有存活控制器數
            d += "\n界面釋放記錄（build-47，最近 16 條，新的在上；釋放前→後內存、1 秒後再量、重建用時、控制器釋放時存活數）：\n" + LaunchDiag.uiLines.joined(separator: "\n")
            d += "\n" + HeightDiag.cacheLine
            d += "\niPad 重新啟用高度（build-40，最近 24 條）：\n" + HeightDiag.reassertLines.joined(separator: "\n")
            d += "\n控制器實例（最近 8 個，毫秒從實例創建算）：\n" + LaunchDiag.instanceLines.joined(separator: "\n")
            d += "\n啟動記錄（最近 8 個進程）：\n" + LaunchDiag.lines.joined(separator: "\n")
            d += "\n出現記錄：\n" + LaunchDiag.appearLines.joined(separator: "\n")
            d += "\n\(NqDiag.line)\n\(PassiveDiag.line)\n最近記錄：\n" + PassiveDiag.log.prefix(24).joined(separator: "\n")
            #endif
            c.detailTextLabel?.text = d
            c.detailTextLabel?.font = .systemFont(ofSize: 15)      // build-19 第 10 條：和設定項一樣大
        case .help:
            c.textLabel?.text = "使用說明"
            c.accessoryType = .disclosureIndicator
            c.selectionStyle = .default
        }
        return c
    }

    private func toggleInfo(_ key: String) {
        if expanded.contains(key) { expanded.remove(key) } else { expanded.insert(key) }
        guard let ip = sections.indices.lazy.compactMap({ s -> IndexPath? in
            guard let r = self.sections[s].rows.firstIndex(where: { if case .option(let k) = $0 { return k == key }; return false }) else { return nil }
            return IndexPath(row: r, section: s)
        }).first else { return }
        UIView.performWithoutAnimation { table.reloadRows(at: [ip], with: .none) }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        switch sections[ip.section].rows[ip.row] {
        case .skin: openSkin()
        case .skinPack: openSkinPack()
        case .customColor: onCustomColor?()
        case .punctKey: openPunctKey()
        case .idleChars: openIdleChars()
        case .padBand: openPadBand()
        case .help: openHelp()
        case .atEmails: openAtPhrases()
        default: break
        }
    }
    func tableView(_ tableView: UITableView, shouldHighlightRowAt ip: IndexPath) -> Bool {
        switch sections[ip.section].rows[ip.row] {
        case .skin, .skinPack, .customColor, .punctKey, .idleChars, .padBand, .help, .atEmails: return true
        default: return false
        }
    }

    @objc private func doneTapped() { onClose?() }
}

/// 長按候選彈出的小菜單
final class ActionMenu: UIView {
    private let stack = UIStackView()
    init(title: String, actions: [(String, () -> Void)], theme t: Theme) {
        super.init(frame: .zero)
        backgroundColor = UIColor.black.withAlphaComponent(0.25)
        let box = UIView()
        box.backgroundColor = t.key
        box.layer.cornerRadius = 12
        box.translatesAutoresizingMaskIntoConstraints = false
        addSubview(box)
        stack.axis = .vertical
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(stack)
        let tl = UILabel()
        tl.text = title
        tl.textAlignment = .center
        tl.font = .systemFont(ofSize: 20, weight: .semibold)
        tl.textColor = t.keyText
        tl.heightAnchor.constraint(equalToConstant: 40).isActive = true
        stack.addArrangedSubview(tl)
        for (name, act) in actions + [("取消", {})] {
            let b = UIButton(type: .system)
            b.setTitle(name, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 17)
            b.tintColor = name.hasPrefix("刪除") ? .systemRed : t.accent
            b.heightAnchor.constraint(equalToConstant: 44).isActive = true
            b.addAction(UIAction { [weak self] _ in act(); self?.removeFromSuperview() }, for: .touchUpInside)
            stack.addArrangedSubview(b)
        }
        NSLayoutConstraint.activate([
            box.centerXAnchor.constraint(equalTo: centerXAnchor),
            box.centerYAnchor.constraint(equalTo: centerYAnchor),
            box.widthAnchor.constraint(equalToConstant: 240),
            stack.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            stack.topAnchor.constraint(equalTo: box.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -4),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// 一閃而過的提示
final class Toast {
    static func show(_ text: String, in view: UIView, theme t: Theme) {
        let l = PaddedLabel()
        l.text = text
        l.font = .systemFont(ofSize: 15)
        l.textColor = t.accentText
        l.backgroundColor = t.accent.withAlphaComponent(0.92)
        l.layer.cornerRadius = 10
        l.clipsToBounds = true
        l.numberOfLines = 2
        l.textAlignment = .center
        let s = l.sizeThatFits(CGSize(width: view.bounds.width - 40, height: 100))
        l.frame = CGRect(x: (view.bounds.width - s.width) / 2, y: 56, width: s.width, height: s.height)
        view.addSubview(l)
        UIView.animate(withDuration: 0.3, delay: 1.6, options: []) { l.alpha = 0 } completion: { _ in l.removeFromSuperview() }
    }
}

final class PaddedLabel: UILabel {
    private let pad = UIEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: pad)) }
    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let s = super.sizeThatFits(CGSize(width: size.width - pad.left - pad.right, height: size.height))
        return CGSize(width: s.width + pad.left + pad.right, height: s.height + pad.top + pad.bottom)
    }
}

/// build-49（用户 2026-11-07 18:54）：分段控件——字擺不下時先縮小字號（最小 0.6 倍）再由系統截斷；擺得下時不改字號（= 系統預設 13pt）。
/// 一號 / 二號詞庫可改名（最多 16 個字符），五段並排在 iPhone SE 上也不溢出、不改佈局。
final class FitSegmentedControl: UISegmentedControl {
    static let baseSize: CGFloat = 13
    static let minScale: CGFloat = 0.6
    /// build-51：這組標題在 width 寬的一行裏擺不擺得下（最寬的標題按粗體、最小 0.6 倍字號算，同 fitTitles）
    static func fits(_ titles: [String], width: CGFloat) -> Bool {
        guard !titles.isEmpty, width > 0 else { return true }
        let per = width / CGFloat(titles.count) - 14
        let bold = UIFont.systemFont(ofSize: baseSize, weight: .semibold)
        let widest = titles.map { ($0 as NSString).size(withAttributes: [.font: bold]).width }.max() ?? 0
        return widest * minScale <= per
    }

    private var applied: CGFloat = 0          // 0 = 沒改過（系統預設字號）

    override func layoutSubviews() {
        fitTitles()
        super.layoutSubviews()
    }

    /// 每段可用寬 = 總寬 / 段數 − 段內左右留白；按最寬的標題（選中時粗體）算縮放
    private func fitTitles() {
        let n = numberOfSegments
        guard n > 0, bounds.width > 0 else { return }
        let per = bounds.width / CGFloat(n) - 14
        let bold = UIFont.systemFont(ofSize: Self.baseSize, weight: .semibold)
        var widest: CGFloat = 0
        for i in 0..<n {
            let t = (titleForSegment(at: i) ?? "") as NSString
            widest = max(widest, t.size(withAttributes: [.font: bold]).width)
        }
        let scale = widest > per && widest > 0 ? max(Self.minScale, per / widest) : 1
        let fs = (Self.baseSize * scale * 2).rounded(.down) / 2
        if applied == 0 && scale >= 1 { return }  // 擺得下：保持系統預設
        guard fs != applied else { return }
        applied = fs
        setTitleTextAttributes([.font: UIFont.systemFont(ofSize: fs)], for: .normal)
        setTitleTextAttributes([.font: UIFont.systemFont(ofSize: fs, weight: .semibold)], for: .selected)
    }
}


/// 2026-12-07（用户：碼表旁的圖標下沉）：多行說明 / 下面還有分段控件的行，系統把圖標放在整行豎直中間，看着往下掉。
/// 圖標改為和標題第一行對齊（單行的行不變）。
final class IconTopCell: UITableViewCell {
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let iv = imageView, iv.image != nil, let tl = textLabel, tl.frame.height > 0 else { return }
        let line = tl.font.lineHeight
        let y = tl.frame.minY + line / 2
        if abs(iv.center.y - y) > 0.5, contentView.bounds.height > 60 { iv.center.y = y }
    }
}
