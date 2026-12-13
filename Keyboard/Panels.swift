import UIKit

/// 点候选栏右边的箭头：所有候选铺满键盘区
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

/// 键盘里的设置面板（点候选栏上的齿轮）。
/// build-19 重做（用户 2026-10-21）：
///  - iOS 原生分组圆角列表（UITableView .insetGrouped），系统背景色 / 标签色、原生 UISwitch，强调色 = 主题强调色；
///    分组和标题、脚注和主程序的全屏设置页同一套（SharedSettings.swift NqSettingsLayout）。build-16～18 的卡片样式、
///    次要色小字、顶上的“高度 要/实”诊断行都去掉。深浅色：经典深色（或深色底的自定义配色）用深色外观，其余浅色。
///  - 打开时键盘高度不变；列表往上拉时键盘跟手长高（像拉一张底部面板，顶部不锁、不吸附），长到上限后才在列表里滚动；
///    往下拉回跟手变矮，最低回到原高度；松手停在当前高度（列表自己的减速会再带一点）。高度怎么改由控制器决定
///    （onGrow，节流 30 次/秒），这里只把“拉了多少”交出去，并把用掉的那部分从列表滚动量里扣掉（内容在屏幕上不跳）。
///  - 2026-12-06（用户）：键盘不再跟手长高——打开设置时键盘一次定到最高（KeyboardViewController.setSettingsHeightOnce），
///    控制器不接 onGrow，下面的跟手代码不会被调用（onGrow == nil 时 scrollViewDidScroll 直接返回）。
///    同日晚：打开 / 关闭各做一次 0.2 秒 ease-out 动画（只动一次约束常数），仍不跟手。
///  - 使用说明、快捷标点键位、界面风格是盖在上面的子页（SettingsPages.swift）。
final class SettingsPanel: UIView, UITableViewDataSource, UITableViewDelegate {
    var onClose: (() -> Void)?
    var onSkin: (() -> Void)?
    var onSkinPack: (() -> Void)?      // 1.0.1：皮肤
    var onCustomColor: (() -> Void)?
    /// build-15：中文键盘布局改了（26 键 / 九宫格）
    var onLayout: (() -> Void)?
    /// 2026-12-10：震动反馈改了
    var onHaptic: (() -> Void)?
    /// 2026-12-10：无痕模式改了
    var onIncognito: (() -> Void)?
    /// build-35：码表 86 / 98 换了
    var onEdition: (() -> Void)?
    /// 2026-12-13：模糊音改了
    var onFuzzy: (() -> Void)?
    /// build-19：自定义快捷标点键位改了
    var onPunctKey: (() -> Void)?
    /// build-26：默认候选字改了
    var onIdleChars: (() -> Void)?
    /// build-44：iPad 上排快捷键改了
    var onPadBand: (() -> Void)?
    /// build-19：要求键盘长高 delta（负 = 变矮），返回实际改了多少
    var onGrow: ((CGFloat) -> CGFloat)?

    private let header = UIView()
    private let titleLabel = UILabel()
    private let done = UIButton(type: .system)
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private var theme: Theme = .classic
    private var subPage: UIView?
    /// 2026-12-07（用户）：底部四个标签 输入 / 外观 / 词库 / 关于；sections = 当前标签的分组
    private let tabs = NqSettingsLayout.tabs(pad: UIDevice.current.userInterfaceIdiom == .pad)   // build-44：上排快捷键只 iPad
    private var tab = 0
    private var sections: [NqSettingsLayout.Section] { tabs[tab].sections }
    private let tabBar = UIView()
    private var tabButtons: [UIButton] = []
    private static let tabBarHeight: CGFloat = 44
    /// 2026-12-07（用户定：长说明收起）：每个开关的说明默认不显示，点标题右边的 ⓘ 才在这一行下面展开（再点收起）
    private var expanded = Set<String>()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemGroupedBackground
        titleLabel.text = "\(NqApp.name)输入法设置"   // build-45（用户 2026-11-02 00:42/00:51）：原「设置」太单薄
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.adjustsFontSizeToFitWidth = true     // build-45：窄屏/大字时缩一点，不压「完成」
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
        // 顶部一行说明：全部设置也在主程序里（键盘扩展不能直接打开主程序，见 docs/程序说明.md）
        let tip = UILabel()
        tip.text = "改动立即生效。"  // build-28；2026-12-07 收短（同步说明在应用里）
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
        // 底栏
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

    /// 深色底的主题用深色外观（系统颜色跟着变）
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
        titleLabel.frame = header.bounds.insetBy(dx: 72, dy: 0)   // build-45：两边各让出「完成」的 72，标题仍居中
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

    // MARK: 跟手长高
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
        let y = sv.contentOffset.y - top               // > 0：内容被往上推了；< 0：在顶上往下拉
        guard abs(y) >= 1 else { return }
        lastGrow = CACurrentMediaTime()
        let applied = grow(y)                           // 往上推 → 长高；往下拉 → 变矮（到原高度为止）
        guard abs(applied) >= 0.5 else { return }
        adjusting = true
        // 键盘长高 d：面板顶边往上 d；把滚动量也减 d，内容在屏幕上的位置不变（跟着手指走）
        sv.contentOffset = CGPoint(x: sv.contentOffset.x, y: sv.contentOffset.y - applied)
        adjusting = false
    }

    // MARK: 子页
    private func showSub(_ v: UIView) {
        subPage?.removeFromSuperview()
        v.frame = bounds
        addSubview(v)
        KeyboardViewController.noEdgeBlur(v)   // build-67：设置子页（说明、选择页）的滚动区也关边缘模糊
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
    /// 2026-12-13（用户）：@键短语二级页（AtPhraseEditor，三款共用）。新增 / 改一条交给键盘控制器（onEditAt）：收起设置、用英文键盘打进编辑条
    static let atText = AtPhraseEditorText(
        title: "@键短语", back: "设置", add: "新增", full: "已满 5 个（删掉一个才能再加）", empty: "还没有设置",
        header: "已设 %d 个，最多 %d 个",
        footer: "长按 @ 键时列出（邮箱在前，全角＠、半角@ 在后）。点一条修改、点「新增」添加：键盘会换成英文键盘，在上方编辑条里打字，打好点“保存”。左边 ⊖ 删除，按住右边 ≡ 拖动排序。与「念青拼音」App 里的同一份（需打开“允许完全访问”才同步）。")
    var onEditAt: ((Int?) -> Void)?
    func openAtPhrases() {
        let v = AtPhraseEditor(text: Self.atText, accent: theme.accent, load: { NqPrefs.atEmails }, save: { NqPrefs.atEmails = $0 })
        v.overrideUserInterfaceStyle = overrideUserInterfaceStyle
        v.onBack = { [weak self] in self?.closeSub() }
        v.onEdit = { [weak self] i in self?.onEditAt?(i) }
        showSub(v)
    }
    /// 2026-12-13（用户）：模糊音二级页——11 组逐组开关，改了立即 applyScheme（onFuzzy）
    private func openFuzzy() {
        let v = FuzzyPage(theme: theme)
        v.overrideUserInterfaceStyle = overrideUserInterfaceStyle
        v.onBack = { [weak self] in self?.closeSub() }
        v.onChange = { [weak self] in self?.onFuzzy?() }
        showSub(v)
    }
    private func openSkin() {
        // 2026-12-13：按显示顺序列（经典 可爱粉色 海洋蓝 彩虹 极光幻彩 自定义），选中项 / 点选都换算成存值
        let order = NqSettingsLayout.skinChoices
        let v = ChoicePage(title: "界面风格", choices: order.map { $0.name }, selected: order.firstIndex { $0.value == ColorThemes.normalizedStyle(Settings.shared.skin) } ?? 0, theme: theme,
                           footer: "经典、彩虹、极光幻彩跟随系统深浅色。选“自定义”后挑一个颜色，其余颜色自动配好。")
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

    /// 1.0.1 皮肤：无 / 内置皮肤（SkinCatalog）。和「界面风格」叠加：皮肤只换按键底纹、键盘背景等，其余照界面风格
    private func openSkinPack() {
        let v = ChoicePage(title: "皮肤", choices: SkinCatalog.choiceNames, selected: SkinCatalog.index(of: NqPrefs.skinPack), theme: theme,
                           footer: "皮肤只换键盘背景和按键底纹，候选栏、「青」和面板仍按界面风格。选“无”即原来的样子。\n「我的照片」：在\(NqApp.name)主程序的设置里选照片、调键面透明度和模糊；键盘需打开“允许完全访问”才能读到照片。")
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
    /// build-45（用户 2026-11-02）：顶部说明（tableHeaderView）和第一组「输入」标题之间太开 → 只把第 0 组标题的高度收紧
    /// （标题文字仍贴在标题区底部，上方留白变小）；其它组仍用系统默认高度，iPhone / iPad 同样。
    static let firstHeaderHeight: CGFloat = 30
    func tableView(_ tableView: UITableView, heightForHeaderInSection s: Int) -> CGFloat {
        s == 0 && !sections[s].title.isEmpty ? Self.firstHeaderHeight : UITableView.automaticDimension
    }
    /// build-35：组标题用组的颜色、加粗
    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection s: Int) {
        guard let h = view as? UITableViewHeaderFooterView else { return }
        h.textLabel?.textColor = Self.color(NqSettingsLayout.tint(sections[s].title))
        h.textLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
    }
    private static func color(_ t: (r: Double, g: Double, b: Double)) -> UIColor {
        UIColor(red: t.r, green: t.g, blue: t.b, alpha: 1)
    }
    /// build-35：行前面的图标 = 组颜色的圆角小方块 + 白色符号（29×29，和系统设置一样）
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
                // 2026-12-07（用户：码表旁的表格图标又下沉）：按符号的对齐框居中（SF 符号的 size 含基线下的留白，直接居中会偏下）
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
        let c = makeCell(ip)
        return c is SchemePickerCell ? c : decorate(c, ip)      // 2026-12-13：方案点选整行是按钮，不放行首图标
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
            let sw = UISwitch()
            sw.isOn = o.isOn
            sw.onTintColor = theme.accent
            sw.addAction(UIAction { [weak sw] _ in Settings.shared.set(o, sw?.isOn ?? false) }, for: .valueChanged)
            // ⓘ + 开关
            let info = UIButton(type: .system)
            info.setImage(UIImage(systemName: expanded.contains(key) ? "info.circle.fill" : "info.circle",
                                  withConfiguration: UIImage.SymbolConfiguration(pointSize: 17)), for: .normal)
            info.tintColor = .tertiaryLabel
            info.accessibilityLabel = "说明"
            info.addAction(UIAction { [weak self] _ in self?.toggleInfo(key) }, for: .touchUpInside)
            sw.sizeToFit()
            let box = UIView(frame: CGRect(x: 0, y: 0, width: 36 + sw.bounds.width, height: max(36, sw.bounds.height)))
            info.frame = CGRect(x: 0, y: (box.bounds.height - 36) / 2, width: 36, height: 36)
            sw.frame.origin = CGPoint(x: 36, y: (box.bounds.height - sw.bounds.height) / 2)
            box.addSubview(info); box.addSubview(sw)
            c.accessoryView = box
        case .edition:
            // 2026-12-13（用户）：键盘里直接点选拼音方案——第一行「全拼」单独一个按钮，下面「双拼」4×2（ShuangpinData.names 1～8 的顺序）；
            // 点了立即生效（NqPrefs.shuangpin → engine.applyScheme() → 重排按键：微软 / 搜狗 / 紫光的分号键即时出现 / 消失）。
            // 选中样式同五笔码表的分段控件（FitSegmentedControl）：三排分段控件里只有一排有选中段
            // 2026-12-13（用户）：导入了一号 / 二号词库时方案区多一行「自定义词库」（没导入的不出现），选中时走码表引擎
            let avail = Engine.shared.availableSlots
            let slots = ImportDict.slots.filter { avail.contains($0) }
            return SchemePickerCell(choice: NqPrefs.schemeChoice(available: avail),
                                    slots: slots.map { (NqPrefs.slotChoiceBase + $0, NqTable.label($0)) }) { [weak self] v in
                guard NqPrefs.schemeChoice(available: avail) != v else { return }
                NqPrefs.pickScheme(v)
                self?.onEdition?()
            }
        case .fuzzy:
            // 2026-12-13（用户）：方案下面独立一行，右边显示开了几组；点进二级页逐组开关（同主程序「词库」那 11 组）
            let v1 = UITableViewCell(style: .value1, reuseIdentifier: nil)
            v1.textLabel?.text = "模糊音"
            let n = NqPrefs.fuzzyCount
            v1.detailTextLabel?.text = n == 0 ? "未开" : "已开 \(n) 组"
            v1.accessoryType = .disclosureIndicator
            return v1
        case .layout:
            c.textLabel?.text = "中文键盘布局"
            let seg = UISegmentedControl(items: ["26 键", "九宫格"])
            seg.selectedSegmentIndex = Settings.shared.t9 ? 1 : 0
            seg.addAction(UIAction { [weak self, weak seg] _ in
                Settings.shared.t9 = (seg?.selectedSegmentIndex ?? 0) == 1
                self?.onLayout?()
            }, for: .valueChanged)
            seg.sizeToFit()
            c.accessoryView = seg
        case .skin:
            let v1 = UITableViewCell(style: .value1, reuseIdentifier: nil)
            v1.textLabel?.text = "界面风格"
            v1.detailTextLabel?.text = NqSettingsLayout.skinNames[ColorThemes.normalizedStyle(Settings.shared.skin)]
            v1.accessoryType = .disclosureIndicator
            return v1
        case .skinPack:
            let v1 = UITableViewCell(style: .value1, reuseIdentifier: nil)
            v1.textLabel?.text = "皮肤"
            v1.detailTextLabel?.text = SkinCatalog.choiceNames[SkinCatalog.index(of: NqPrefs.skinPack)]
            v1.accessoryType = .disclosureIndicator
            return v1
        case .customColor:
            c.textLabel?.text = "自定义颜色"
            c.detailTextLabel?.text = nil
            c.accessoryType = .disclosureIndicator
            c.selectionStyle = .default
        case .clicks:
            c.textLabel?.text = "按键声音"
            let sw = UISwitch()
            sw.isOn = Settings.shared.clicks
            sw.onTintColor = theme.accent
            sw.addAction(UIAction { [weak sw] _ in Settings.shared.clicks = sw?.isOn ?? true }, for: .valueChanged)
            c.accessoryView = sw
        case .incognito:
            c.textLabel?.text = "无痕模式"
            c.detailTextLabel?.text = "不调候选顺序、不记用户词、不记联想和剪贴板"
            let sw = UISwitch()
            sw.isOn = NqPrefs.incognito
            sw.onTintColor = theme.accent
            sw.addAction(UIAction { [weak self, weak sw] _ in
                NqPrefs.incognito = sw?.isOn ?? false
                self?.onIncognito?()
            }, for: .valueChanged)
            c.accessoryView = sw
        case .altStyle:
            // 2026-12-10 上档显示：字母键角上的小字（关设置面板时重排键帽生效）
            c.textLabel?.text = "上档显示"
            let seg = UISegmentedControl(items: NqPrefs.altStyleNames)
            seg.selectedSegmentIndex = NqPrefs.altStyle
            seg.addAction(UIAction { [weak seg] _ in NqPrefs.altStyle = seg?.selectedSegmentIndex ?? 1 }, for: .valueChanged)
            seg.sizeToFit()
            c.accessoryView = seg
        case .atEmails:
            // 2026-12-13（用户）：@键短语在键盘里也能编辑——点进二级页（AtPhraseEditor，三款共用）增删改、排序，最多 5 个
            let v1 = UITableViewCell(style: .value1, reuseIdentifier: nil)
            let n = NqPrefs.atEmails.count
            v1.textLabel?.text = "@键短语"
            v1.detailTextLabel?.text = n == 0 ? "未设置" : "已设 \(n) 个"
            v1.accessoryType = .disclosureIndicator
            return v1
        case .haptic:
            c.textLabel?.text = "震动反馈"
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
            v1.textLabel?.text = "自定义快捷标点键位"
            v1.detailTextLabel?.text = "点 \(pk.tap)  上划 \(pk.up)"
            v1.accessoryType = .disclosureIndicator
            return v1
        case .padBand:
            // build-44：iPad 上排快捷键
            let v1 = UITableViewCell(style: .value1, reuseIdentifier: nil)
            v1.textLabel?.text = "上排快捷键"
            v1.detailTextLabel?.text = PadBandStore.load().prefix(5).map { PadBand.title($0) }.joined(separator: " ") + "…"
            v1.accessoryType = .disclosureIndicator
            return v1
        case .idleChars:
            let v1 = UITableViewCell(style: .value1, reuseIdentifier: nil)
            v1.textLabel?.text = "默认候选字"
            v1.detailTextLabel?.text = IdleCharsStore.load().prefix(6).joined() + "…"
            v1.accessoryType = .disclosureIndicator
            return v1
        case .about:
            // build-35：98 码表时显示「念青五笔98」；build-51：不再显示版本特征词（上架版，用户 2026-11-10）
            let ed = Engine.shared.edition
            c.textLabel?.text = "\(NqEdition.name(ed)) \(Settings.buildInfo)"
            // 2026-12-10 念青拼音：拼音方案 + 用户词条数（没有五笔码表 / 导入词库）
            var d = "拼音方案：\(NqPrefs.pinyinLabel)　自造词 \(nqpy_user_count()) 个"
            // 2026-12-13：正用着一号 / 二号词库时显示词库名、条数、码长和它自己的自造词数（与拼音的分开）
            if !Engine.shared.pinyinTable && NqTable.isSlot(Engine.shared.table) {
                d = "正在用：\(NqTable.label(Engine.shared.table)) \(Engine.shared.importCount) 条，码长 \(Engine.shared.maxCodes)　自造词 \(nq_user_count()) 个"
                if !SharedPrefs.groupAllowed { d += "\n未开启“允许完全访问”：继续使用已导入的副本，更换或更新需开启" }
            }
            if !Engine.shared.ready { d += "\n键盘未能准备好，暂时无法输入中文。请收起键盘后重新打开；仍不行时，请重启设备，或在系统「设置」中删除并重新添加\(NqApp.name)键盘。" }
            #if NQ_DIAG
            // build-21：控制器实例记录 = 每个实例一行（建于进程+X；其余毫秒从该实例创建算）；启动记录 = 每进程一行
            // build-24：「出现高度」挪到【诊断版】第一行下面（build-23 放在最后，截图里看不到）
            d += "\n【诊断版】\(LaunchDiag.line)"
            d += "\n出现高度（最近 4 次；键顶 = 按键区顶边，正常 iPhone 竖屏根 262、键顶比根顶低 46；iPad 竖屏根 355、键顶 85——build-42）：\n" + HeightDiag.appearLines.joined(separator: "\n")
            // build-45：上屏流水（微信搜索框“一跳”/第一个字被扣住）
            d += "\n上屏流水（build-45，最近 40 条，新的在上；前/后 = insertText 前 / 刚 insertText 后的光标前文字，+1轮 = 下一轮主循环再读）：\n" + CommitDiag.lines.joined(separator: "\n")
            // build-47：键盘消失时释放界面（防旧控制器连同视图越积越多）；第一行【诊断版】末尾有存活控制器数
            d += "\n界面释放记录（build-47，最近 16 条，新的在上；释放前→后内存、1 秒后再量、重建用时、控制器释放时存活数）：\n" + LaunchDiag.uiLines.joined(separator: "\n")
            d += "\n" + HeightDiag.cacheLine
            d += "\niPad 重新激活高度（build-40，最近 24 条）：\n" + HeightDiag.reassertLines.joined(separator: "\n")
            d += "\n控制器实例（最近 8 个，毫秒从实例创建算）：\n" + LaunchDiag.instanceLines.joined(separator: "\n")
            d += "\n启动记录（最近 8 个进程）：\n" + LaunchDiag.lines.joined(separator: "\n")
            d += "\n出现记录：\n" + LaunchDiag.appearLines.joined(separator: "\n")
            d += "\n\(NqDiag.line)\n\(PassiveDiag.line)\n最近记录：\n" + PassiveDiag.log.prefix(24).joined(separator: "\n")
            #endif
            c.detailTextLabel?.text = d
            c.detailTextLabel?.font = .systemFont(ofSize: 15)      // build-19 第 10 条：和设置项一样大
        case .help:
            c.textLabel?.text = "使用说明"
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
        case .fuzzy: openFuzzy()
        case .atEmails: openAtPhrases()
        default: break
        }
    }
    func tableView(_ tableView: UITableView, shouldHighlightRowAt ip: IndexPath) -> Bool {
        switch sections[ip.section].rows[ip.row] {
        case .skin, .skinPack, .customColor, .punctKey, .idleChars, .padBand, .help, .fuzzy, .atEmails: return true
        default: return false
        }
    }

    @objc private func doneTapped() { onClose?() }
}

/// 长按候选弹出的小菜单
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
            b.tintColor = name.hasPrefix("删除") ? .systemRed : t.accent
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

/// 一闪而过的提示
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

/// 2026-12-13（用户）：键盘设置「拼音方案」点选——第一行「全拼」单独一个按钮；下面小标题「双拼」，4×2：
/// 小鹤 自然码 微软 搜狗 / 智能ABC 拼音加加 紫光 国标（ShuangpinData.names 1～8）。三排都是分段控件（同五笔码表的 FitSegmentedControl，
/// 字摆不下时先缩小字号），当前方案所在那排选中、其余各排不选（noSegment）。
/// 2026-12-13（用户）：导入了一号 / 二号词库时再多一排「自定义词库」（slots：取值 101 / 102 与显示名；没导入的不出现）。
/// choice = 现在选的（0～8 方案、101 / 102 词库，NqPrefs.schemeChoice）；点了交出新的取值（NqPrefs.pickScheme）。
final class SchemePickerCell: UITableViewCell {
    static let rows: [[Int]] = [[0], [1, 2, 3, 4], [5, 6, 7, 8]]
    private var segs: [FitSegmentedControl] = []
    private let onPick: (Int) -> Void

    init(choice scheme: Int, slots: [(Int, String)], onPick: @escaping (Int) -> Void) {
        self.onPick = onPick
        super.init(style: .default, reuseIdentifier: nil)
        selectionStyle = .none
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        var rows: [[(Int, String)]] = Self.rows.map { ids in ids.map { id in (id, id == 0 ? "全拼" : ShuangpinData.names[id]) } }
        if !slots.isEmpty { rows.append(slots) }
        for (r, row) in rows.enumerated() {
            let ids = row.map { $0.0 }
            if r == 1 || r == 3 {
                let l = UILabel()
                l.text = r == 1 ? "双拼" : "自定义词库"
                l.font = .systemFont(ofSize: 13)
                l.textColor = .secondaryLabel
                stack.addArrangedSubview(l)
            }
            let seg = FitSegmentedControl(items: row.map { $0.1 })
            seg.selectedSegmentIndex = ids.firstIndex(of: scheme) ?? UISegmentedControl.noSegment
            seg.accessibilityLabel = r == 0 ? "全拼" : r == 3 ? "自定义词库" : "双拼方案"
            seg.addAction(UIAction { [weak self, weak seg] _ in
                guard let self, let seg, seg.selectedSegmentIndex >= 0, seg.selectedSegmentIndex < ids.count else { return }
                let sp = ids[seg.selectedSegmentIndex]
                for o in self.segs where o !== seg { o.selectedSegmentIndex = UISegmentedControl.noSegment }
                self.onPick(sp)
            }, for: .valueChanged)
            segs.append(seg)
            stack.addArrangedSubview(seg)
        }
        let g = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: g.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: g.trailingAnchor),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// build-49（用户 2026-11-07 18:54）：分段控件——字摆不下时先缩小字号（最小 0.6 倍）再由系统截断；摆得下时不改字号（= 系统默认 13pt）。
final class FitSegmentedControl: UISegmentedControl {
    static let baseSize: CGFloat = 13
    static let minScale: CGFloat = 0.6
    /// build-51：这组标题在 width 宽的一行里摆不摆得下（最宽的标题按粗体、最小 0.6 倍字号算，同 fitTitles）
    static func fits(_ titles: [String], width: CGFloat) -> Bool {
        guard !titles.isEmpty, width > 0 else { return true }
        let per = width / CGFloat(titles.count) - 14
        let bold = UIFont.systemFont(ofSize: baseSize, weight: .semibold)
        let widest = titles.map { ($0 as NSString).size(withAttributes: [.font: bold]).width }.max() ?? 0
        return widest * minScale <= per
    }

    private var applied: CGFloat = 0          // 0 = 没改过（系统默认字号）

    override func layoutSubviews() {
        fitTitles()
        super.layoutSubviews()
    }

    /// 每段可用宽 = 总宽 / 段数 − 段内左右留白；按最宽的标题（选中时粗体）算缩放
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
        if applied == 0 && scale >= 1 { return }  // 摆得下：保持系统默认
        guard fs != applied else { return }
        applied = fs
        setTitleTextAttributes([.font: UIFont.systemFont(ofSize: fs)], for: .normal)
        setTitleTextAttributes([.font: UIFont.systemFont(ofSize: fs, weight: .semibold)], for: .selected)
    }
}

/// 2026-12-07（用户：码表旁的图标下沉）：多行说明 / 下面还有分段控件的行，系统把图标放在整行竖直中间，看着往下掉。
/// 图标改为和标题第一行对齐（单行的行不变）。
final class IconTopCell: UITableViewCell {
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let iv = imageView, iv.image != nil, let tl = textLabel, tl.frame.height > 0 else { return }
        let line = tl.font.lineHeight
        let y = tl.frame.minY + line / 2
        if abs(iv.center.y - y) > 0.5, contentView.bounds.height > 60 { iv.center.y = y }
    }
}
