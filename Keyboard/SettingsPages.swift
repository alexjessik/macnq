import UIKit

/// build-19：设置面板里的两个子页（盖在设置上面，左上「‹ 设置」返回）：
///   - HelpPage：使用说明（第 11 条）
///   - PunctKeyEditor：自定义快捷标点键位（第 4 条）
///   - IdleCharsEditor：默认候选字（build-26）
///   - PadBandEditor：iPad 上排快捷键（build-44）
/// build-19：都用系统控件和系统颜色（systemGroupedBackground / label / secondaryLabel），强调色 = 主题强调色，
/// 深浅色跟设置面板（overrideUserInterfaceStyle）。
///   - ChoicePage：单选列表（界面风格）

/// 子页顶栏：左「‹ 设置」，中间标题
private func subHeader(_ title: String, theme t: Theme, back: @escaping () -> Void) -> UIView {
    let bar = UIView()
    let b = UIButton(type: .system)
    b.setTitle("‹ 设置", for: .normal)
    b.titleLabel?.font = .systemFont(ofSize: 17)
    b.tintColor = t.accent
    b.contentHorizontalAlignment = .left
    b.addAction(UIAction { _ in back() }, for: .touchUpInside)
    let l = UILabel()
    l.text = title
    l.font = .systemFont(ofSize: 17, weight: .semibold)
    l.textColor = .label
    l.textAlignment = .center
    [b, l].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; bar.addSubview($0) }
    NSLayoutConstraint.activate([
        b.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 12),
        b.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
        b.widthAnchor.constraint(equalToConstant: 80),
        l.centerXAnchor.constraint(equalTo: bar.centerXAnchor),
        l.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
        l.leadingAnchor.constraint(greaterThanOrEqualTo: b.trailingAnchor, constant: 4),
    ])
    return bar
}

/// 使用说明：一个只读、自己滚动的 UITextView（高度不靠自动布局估算）
final class HelpPage: UIView {
    var onBack: (() -> Void)?
    private var header: UIView!
    private let text = UITextView()

    init(theme t: Theme) {
        super.init(frame: .zero)
        backgroundColor = .systemGroupedBackground
        header = subHeader("使用说明", theme: t) { [weak self] in self?.onBack?() }
        addSubview(header)
        text.isEditable = false
        text.isSelectable = false
        text.backgroundColor = .clear
        text.textContainerInset = UIEdgeInsets(top: 4, left: 14, bottom: 20, right: 14)
        text.attributedText = Self.render(theme: t)
        text.showsVerticalScrollIndicator = true
        text.alwaysBounceVertical = true
        addSubview(text)
    }
    required init?(coder: NSCoder) { fatalError() }

    static func render(theme t: Theme) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let body = NSMutableParagraphStyle()
        body.lineSpacing = 3; body.paragraphSpacing = 6
        body.headIndent = 12; body.firstLineHeadIndent = 0
        let head = NSMutableParagraphStyle()
        head.paragraphSpacingBefore = 10; head.paragraphSpacing = 4
        let termStyle = NSMutableParagraphStyle()          // build-44：「·  术语」一行，下面紧接说明
        termStyle.lineSpacing = 3; termStyle.paragraphSpacing = 1
        termStyle.headIndent = 12; termStyle.firstLineHeadIndent = 0
        let bodyAfterTerm = NSMutableParagraphStyle()      // build-44：术语下面的说明，和术语文字对齐
        bodyAfterTerm.lineSpacing = 3; bodyAfterTerm.paragraphSpacing = 6
        bodyAfterTerm.headIndent = 12; bodyAfterTerm.firstLineHeadIndent = 12
        for (i, s) in HelpText.sections.enumerated() {
            out.append(NSAttributedString(string: (i == 0 ? "" : "\n") + s.title + "\n", attributes: [
                .font: UIFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: UIColor.label, .paragraphStyle: head]))
            for it in s.items {
                // build-28：“术语｜说明”——术语用主题强调色加粗，说明用次要色
                let p = HelpText.split(it)
                out.append(NSAttributedString(string: "·  ", attributes: [
                    .font: UIFont.systemFont(ofSize: 15), .foregroundColor: UIColor.secondaryLabel, .paragraphStyle: p.term == nil ? body : termStyle]))
                // build-44：术语单独一行，说明另起一段、段首空两格（HelpText.split 已加），同主程序的使用说明
                if let term = p.term {
                    out.append(NSAttributedString(string: term + "\n", attributes: [
                        .font: UIFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: t.accent, .paragraphStyle: termStyle]))
                }
                out.append(NSAttributedString(string: p.body + "\n", attributes: [
                    .font: UIFont.systemFont(ofSize: 15), .foregroundColor: UIColor.secondaryLabel, .paragraphStyle: p.term == nil ? body : bodyAfterTerm]))
            }
        }
        return out
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        header.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 36)
        text.frame = CGRect(x: 0, y: 36, width: bounds.width, height: max(0, bounds.height - 36))
    }
}

/// 自定义快捷标点键位：UITableView（分组样式），四节 + 恢复默认。
///   点按 / 上划：点一行进选择列表（打勾），选了就回来；
///   长按一排：已选的在上面（≡ 拖动排顺序，点一下取消），没选的在下面（点一下加到末尾）；最多 10 个、至少 1 个；
///   长按默认选中：点一行进选择列表（只列已选的）。
/// 每次改动立即保存（PunctKeyStore.save），onChange 让键盘重排键。
final class PunctKeyEditor: UIView, UITableViewDataSource, UITableViewDelegate {
    var onBack: (() -> Void)?
    var onChange: (() -> Void)?
    private let theme: Theme
    private var header: UIView!
    private let table: UITableView
    private var cfg = PunctKeyStore.load()
    /// 2026-12-07（用户）：顶上「中文 | 英文」切换——英文 = 全面屏 iPhone 英文键盘的「,.」键
    private var english = false
    private let langSeg = UISegmentedControl(items: ["中文「，。」键", "英文「,.」键"])
    /// nil = 主列表；否则正在选哪一项
    private enum Pick { case tap, up, def }
    private var picking: Pick?

    init(theme t: Theme) {
        theme = t
        table = UITableView(frame: .zero, style: .insetGrouped)
        super.init(frame: .zero)
        backgroundColor = .systemGroupedBackground
        header = subHeader("快捷标点键位", theme: t) { [weak self] in self?.backTapped() }
        addSubview(header)
        table.dataSource = self
        table.delegate = self
        table.backgroundColor = .clear
        table.tintColor = t.accent
        table.allowsSelectionDuringEditing = true
        table.rowHeight = 40
        table.sectionHeaderHeight = UITableView.automaticDimension
        langSeg.selectedSegmentIndex = 0
        langSeg.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.english = self.langSeg.selectedSegmentIndex == 1
            self.cfg = PunctKeyStore.load(english: self.english)
            self.picking = nil
            self.reload()
        }, for: .valueChanged)
        let hv = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        langSeg.frame = hv.bounds.insetBy(dx: 16, dy: 6)
        langSeg.autoresizingMask = [.flexibleWidth]
        hv.addSubview(langSeg)
        table.tableHeaderView = hv
        addSubview(table)
        reload()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        header.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 36)
        table.frame = CGRect(x: 0, y: 36, width: bounds.width, height: max(0, bounds.height - 36))
    }

    private func backTapped() {
        if picking != nil { picking = nil; reload(); return }
        onBack?()
    }
    private func reload() {
        table.setEditing(picking == nil, animated: false)     // 主列表一直是编辑状态（长按一排显示 ≡）
        table.tableHeaderView?.isHidden = picking != nil
        table.reloadData()
    }
    private func commit() {
        cfg = cfg.normalized(english: english)
        PunctKeyStore.save(cfg, english: english)
        onChange?()
    }
    private var unused: [String] { PunctKeyConfig.palette.filter { !cfg.long.contains($0) } }
    private var pickChoices: [String] {
        switch picking { case .def: return cfg.long; default: return PunctKeyConfig.palette }
    }

    // MARK: data
    func numberOfSections(in tableView: UITableView) -> Int { picking == nil ? 5 : 1 }
    func tableView(_ tableView: UITableView, numberOfRowsInSection s: Int) -> Int {
        if picking != nil { return pickChoices.count }
        switch s {
        case 0, 1, 3, 4: return 1
        default: return cfg.long.count + unused.count
        }
    }
    func tableView(_ tableView: UITableView, titleForHeaderInSection s: Int) -> String? {
        if let p = picking {
            switch p { case .tap: return "点按输出"; case .up: return "上划输出"; case .def: return "长按时默认选中" }
        }
        switch s {
        case 0: return "点按"
        case 1: return "上划"
        case 2: return "长按一排（已选 \(cfg.long.count) 个，最多 \(PunctKeyConfig.maxLong) 个）"
        case 3: return "长按默认选中"
        default: return nil
        }
    }
    func tableView(_ tableView: UITableView, titleForFooterInSection s: Int) -> String? {
        if picking != nil { return nil }
        switch s {
        case 2: return "打勾的出现在长按弹出的一排里，按 ≡ 拖动排顺序；点没打勾的加到末尾，点打勾的去掉。"
        case 4: return "默认：点按 ，  上划 ？  长按 … ： @ / ！ ？ 、 ， 。（默认选中 。）。这里改的只在键盘里生效（主程序里的同名设置不同步到键盘）。"
        default: return nil
        }
    }
    private func style(_ c: UITableViewCell) {
        c.textLabel?.textColor = .label
        c.textLabel?.font = .systemFont(ofSize: 17)
        c.detailTextLabel?.textColor = .secondaryLabel
        c.tintColor = theme.accent
        c.accessoryType = .none
        c.editingAccessoryType = .none
        c.selectionStyle = .default
    }
    func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = UITableViewCell(style: .value1, reuseIdentifier: nil)
        style(c)
        if let p = picking {
            let v = pickChoices[ip.row]
            c.textLabel?.text = v
            let cur: String = { switch p { case .tap: return cfg.tap; case .up: return cfg.up; case .def: return cfg.longDefault } }()
            c.accessoryType = v == cur ? .checkmark : .none
            return c
        }
        switch ip.section {
        case 0:
            c.textLabel?.text = "点按输出"; c.detailTextLabel?.text = cfg.tap; c.editingAccessoryType = .disclosureIndicator
        case 1:
            c.textLabel?.text = "上划输出"; c.detailTextLabel?.text = cfg.up; c.editingAccessoryType = .disclosureIndicator
        case 2:
            if ip.row < cfg.long.count {
                let v = cfg.long[ip.row]
                c.textLabel?.text = v
                c.detailTextLabel?.text = v == cfg.longDefault ? "默认" : nil
                c.editingAccessoryType = .checkmark
            } else {
                c.textLabel?.text = unused[ip.row - cfg.long.count]
                c.textLabel?.textColor = .tertiaryLabel
            }
        case 3:
            c.textLabel?.text = "默认选中"; c.detailTextLabel?.text = cfg.longDefault; c.editingAccessoryType = .disclosureIndicator
        default:
            c.textLabel?.text = "恢复默认"
            c.textLabel?.textColor = theme.accent
            c.textLabel?.textAlignment = .center
        }
        return c
    }

    // MARK: 编辑（只有“长按一排”里已选的能拖动）
    func tableView(_ tableView: UITableView, editingStyleForRowAt ip: IndexPath) -> UITableViewCell.EditingStyle { .none }
    func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt ip: IndexPath) -> Bool { false }
    func tableView(_ tableView: UITableView, canMoveRowAt ip: IndexPath) -> Bool {
        picking == nil && ip.section == 2 && ip.row < cfg.long.count
    }
    func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt src: IndexPath,
                   toProposedIndexPath dst: IndexPath) -> IndexPath {
        if dst.section < 2 { return IndexPath(row: 0, section: 2) }
        if dst.section > 2 || dst.row >= cfg.long.count { return IndexPath(row: cfg.long.count - 1, section: 2) }
        return dst
    }
    func tableView(_ tableView: UITableView, moveRowAt src: IndexPath, to dst: IndexPath) {
        guard src.row < cfg.long.count, dst.row < cfg.long.count else { return }
        let v = cfg.long.remove(at: src.row)
        cfg.long.insert(v, at: dst.row)
        commit()
    }

    func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        if let p = picking {
            let v = pickChoices[ip.row]
            switch p { case .tap: cfg.tap = v; case .up: cfg.up = v; case .def: cfg.longDefault = v }
            commit()
            picking = nil
            reload()
            return
        }
        switch ip.section {
        case 0: picking = .tap; reload()
        case 1: picking = .up; reload()
        case 3: picking = .def; reload()
        case 2:
            if ip.row < cfg.long.count {
                guard cfg.long.count > 1 else { return }          // 至少留一个
                cfg.long.remove(at: ip.row)
            } else {
                guard cfg.long.count < PunctKeyConfig.maxLong else { return }
                cfg.long.append(unused[ip.row - cfg.long.count])
            }
            commit()
            reload()
        default:
            cfg = english ? .englishDefaults : .defaults
            commit()
            reload()
        }
    }
}

/// build-26：默认候选字（没打字、没联想时候选栏显示的字）。仿 PunctKeyEditor 的“长按一排”：
///   打勾的在上面按顺序显示（≡ 拖动排序，点一下去掉，至少留 1 个）；没打勾的在下面（点一下加到末尾，最多 25 个）；
///   最后“恢复默认”。每次改动立即保存（IdleCharsStore.save），onChange 让键盘刷新候选栏。
final class IdleCharsEditor: UIView, UITableViewDataSource, UITableViewDelegate {
    var onBack: (() -> Void)?
    var onChange: (() -> Void)?
    private let theme: Theme
    private var header: UIView!
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private var chars = IdleCharsStore.load()

    init(theme t: Theme) {
        theme = t
        super.init(frame: .zero)
        backgroundColor = .systemGroupedBackground
        header = subHeader("默认候选字", theme: t) { [weak self] in self?.onBack?() }
        addSubview(header)
        table.dataSource = self
        table.delegate = self
        table.backgroundColor = .clear
        table.tintColor = t.accent
        table.allowsSelectionDuringEditing = true
        table.rowHeight = 40
        addSubview(table)
        table.setEditing(true, animated: false)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        header.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 36)
        table.frame = CGRect(x: 0, y: 36, width: bounds.width, height: max(0, bounds.height - 36))
    }

    private var unused: [String] { IdleChars.palette.filter { !chars.contains($0) } }
    private func commit() {
        IdleCharsStore.save(chars)
        chars = IdleCharsStore.load()
        onChange?()
        table.reloadData()
    }

    func numberOfSections(in tableView: UITableView) -> Int { 2 }
    func tableView(_ tableView: UITableView, numberOfRowsInSection s: Int) -> Int { s == 0 ? chars.count + unused.count : 1 }
    func tableView(_ tableView: UITableView, titleForHeaderInSection s: Int) -> String? {
        s == 0 ? "候选栏的字（已选 \(chars.count) 个，最多 \(IdleChars.count) 个）" : nil
    }
    func tableView(_ tableView: UITableView, titleForFooterInSection s: Int) -> String? {
        if s == 0 { return "没打字、也没有联想时候选栏显示这些字。你上屏过的字会按次数排在前面，其余按这里的顺序补足。按 ≡ 拖动排顺序；点没打勾的加到末尾，点打勾的去掉。" }
        return "默认：" + IdleChars.defaults.joined(separator: " ") + "。这里改的只在键盘里生效（主程序里的同名设置不同步到键盘）。"
    }
    func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = UITableViewCell(style: .value1, reuseIdentifier: nil)
        c.textLabel?.font = .systemFont(ofSize: 17)
        c.textLabel?.textColor = .label
        c.tintColor = theme.accent
        c.accessoryType = .none
        c.editingAccessoryType = .none
        if ip.section == 1 {
            c.textLabel?.text = "恢复默认"
            c.textLabel?.textColor = theme.accent
            c.textLabel?.textAlignment = .center
            return c
        }
        if ip.row < chars.count {
            c.textLabel?.text = chars[ip.row]
            c.editingAccessoryType = .checkmark
        } else {
            c.textLabel?.text = unused[ip.row - chars.count]
            c.textLabel?.textColor = .tertiaryLabel
        }
        return c
    }

    func tableView(_ tableView: UITableView, editingStyleForRowAt ip: IndexPath) -> UITableViewCell.EditingStyle { .none }
    func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt ip: IndexPath) -> Bool { false }
    func tableView(_ tableView: UITableView, canMoveRowAt ip: IndexPath) -> Bool { ip.section == 0 && ip.row < chars.count }
    func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt src: IndexPath,
                   toProposedIndexPath dst: IndexPath) -> IndexPath {
        if dst.section > 0 || dst.row >= chars.count { return IndexPath(row: chars.count - 1, section: 0) }
        return dst
    }
    func tableView(_ tableView: UITableView, moveRowAt src: IndexPath, to dst: IndexPath) {
        guard src.row < chars.count, dst.row < chars.count else { return }
        let v = chars.remove(at: src.row)
        chars.insert(v, at: dst.row)
        commit()
    }
    func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        if ip.section == 1 { chars = IdleChars.defaults; commit(); return }
        if ip.row < chars.count {
            guard chars.count > 1 else { return }          // 至少留一个
            chars.remove(at: ip.row)
        } else {
            guard chars.count < IdleChars.count else { return }
            chars.append(unused[ip.row - chars.count])
        }
        commit()
    }
}

/// build-44：iPad 上排快捷键（候选栏上面一行左边那组）。同 IdleCharsEditor：打勾的在上面按顺序显示（≡ 拖动排序，
///   点一下去掉，至少留 1 个）；没打勾的在下面（功能键、标点、常用字、英文字词，点一下加到末尾，最多 PadBand.maxItems 个）；
///   最后“恢复默认”。键盘里没法打字，自己写的文字（任意标点、汉字、英文字词）在「念青五笔」应用的同名页里加。
final class PadBandEditor: UIView, UITableViewDataSource, UITableViewDelegate {
    var onBack: (() -> Void)?
    var onChange: (() -> Void)?
    private let theme: Theme
    private var header: UIView!
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private var items = PadBandStore.load()

    init(theme t: Theme) {
        theme = t
        super.init(frame: .zero)
        backgroundColor = .systemGroupedBackground
        header = subHeader("上排快捷键", theme: t) { [weak self] in self?.onBack?() }
        addSubview(header)
        table.dataSource = self
        table.delegate = self
        table.backgroundColor = .clear
        table.tintColor = t.accent
        table.allowsSelectionDuringEditing = true
        table.rowHeight = 40
        addSubview(table)
        table.setEditing(true, animated: false)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        header.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 36)
        table.frame = CGRect(x: 0, y: 36, width: bounds.width, height: max(0, bounds.height - 36))
    }

    private var unused: [String] { PadBand.palette.filter { !items.contains($0) } }
    private func commit() {
        PadBandStore.save(items)
        items = PadBandStore.load()
        onChange?()
        table.reloadData()
    }

    func numberOfSections(in tableView: UITableView) -> Int { 2 }
    func tableView(_ tableView: UITableView, numberOfRowsInSection s: Int) -> Int { s == 0 ? items.count + unused.count : 1 }
    func tableView(_ tableView: UITableView, titleForHeaderInSection s: Int) -> String? {
        s == 0 ? "上排快捷键（已选 \(items.count) 个，最多 \(PadBand.maxItems) 个）" : nil
    }
    func tableView(_ tableView: UITableView, titleForFooterInSection s: Int) -> String? {
        if s == 0 { return "iPad 候选栏上面一行左边的按键，按这里的顺序排列；宽度不够时从末尾去掉。英文状态下标点自动换成英文半角（、不显示，…… 显示为 ...），汉字和英文字词照常。按 ≡ 拖动排顺序；点没打勾的加到末尾，点打勾的去掉。" }
        return "默认：表情 ？ ！ ： “” 、 ……。自己写的文字（任意标点、汉字或英文字词）请在「\(NqApp.name)」应用的同名设置中添加。"
    }
    func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = UITableViewCell(style: .value1, reuseIdentifier: nil)
        c.textLabel?.font = .systemFont(ofSize: 17)
        c.textLabel?.textColor = .label
        c.tintColor = theme.accent
        c.accessoryType = .none
        c.editingAccessoryType = .none
        if ip.section == 1 {
            c.textLabel?.text = "恢复默认"
            c.textLabel?.textColor = theme.accent
            c.textLabel?.textAlignment = .center
            return c
        }
        if ip.row < items.count {
            c.textLabel?.text = PadBand.title(items[ip.row])
            c.editingAccessoryType = .checkmark
        } else {
            c.textLabel?.text = PadBand.title(unused[ip.row - items.count])
            c.textLabel?.textColor = .tertiaryLabel
        }
        return c
    }

    func tableView(_ tableView: UITableView, editingStyleForRowAt ip: IndexPath) -> UITableViewCell.EditingStyle { .none }
    func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt ip: IndexPath) -> Bool { false }
    func tableView(_ tableView: UITableView, canMoveRowAt ip: IndexPath) -> Bool { ip.section == 0 && ip.row < items.count }
    func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt src: IndexPath,
                   toProposedIndexPath dst: IndexPath) -> IndexPath {
        if dst.section > 0 || dst.row >= items.count { return IndexPath(row: items.count - 1, section: 0) }
        return dst
    }
    func tableView(_ tableView: UITableView, moveRowAt src: IndexPath, to dst: IndexPath) {
        guard src.row < items.count, dst.row < items.count else { return }
        let v = items.remove(at: src.row)
        items.insert(v, at: dst.row)
        commit()
    }
    func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        if ip.section == 1 { items = PadBand.defaults; commit(); return }
        if ip.row < items.count {
            guard items.count > 1 else { return }          // 至少留一个
            items.remove(at: ip.row)
        } else {
            guard items.count < PadBand.maxItems else { return }
            items.append(unused[ip.row - items.count])
        }
        commit()
    }
}

/// build-19：单选列表（界面风格等），点一项就选定并返回
final class ChoicePage: UIView, UITableViewDataSource, UITableViewDelegate {
    var onBack: (() -> Void)?
    var onPick: ((Int) -> Void)?
    private var header: UIView!
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private let choices: [String]
    private let selected: Int
    private let footer: String?
    private let accent: UIColor

    init(title: String, choices: [String], selected: Int, theme t: Theme, footer: String? = nil) {
        self.choices = choices; self.selected = selected; self.footer = footer; accent = t.accent
        super.init(frame: .zero)
        backgroundColor = .systemGroupedBackground
        header = subHeader(title, theme: t) { [weak self] in self?.onBack?() }
        addSubview(header)
        table.dataSource = self; table.delegate = self
        table.backgroundColor = .clear
        table.tintColor = t.accent
        addSubview(table)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        header.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 36)
        table.frame = CGRect(x: 0, y: 36, width: bounds.width, height: max(0, bounds.height - 36))
    }
    func tableView(_ tableView: UITableView, numberOfRowsInSection s: Int) -> Int { choices.count }
    func tableView(_ tableView: UITableView, titleForFooterInSection s: Int) -> String? { footer }
    func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = UITableViewCell(style: .default, reuseIdentifier: nil)
        c.textLabel?.text = choices[ip.row]
        c.textLabel?.textColor = .label
        c.tintColor = accent
        c.accessoryType = ip.row == selected ? .checkmark : .none
        return c
    }
    func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        onPick?(ip.row)
    }
}

/// 2026-12-13（用户）：键盘设置「模糊音」二级页——同主程序「词库」那 11 组（NqPrefs.fuzzyPairs，顺序同 Core/nqpy.h nqpy_set_fuzzy），
/// 每组一个开关，改了立即存（NqPrefs.fuzzy，App Group 同步）并 onChange（键盘 engine.applyScheme()）。全拼、双拼、简拼、九宫格都适用。
final class FuzzyPage: UIView, UITableViewDataSource, UITableViewDelegate {
    var onBack: (() -> Void)?
    var onChange: (() -> Void)?
    private let theme: Theme
    private var header: UIView!
    private let table = UITableView(frame: .zero, style: .insetGrouped)

    init(theme t: Theme) {
        theme = t
        super.init(frame: .zero)
        backgroundColor = .systemGroupedBackground
        header = subHeader("模糊音", theme: t) { [weak self] in self?.onBack?() }
        addSubview(header)
        table.dataSource = self
        table.delegate = self
        table.backgroundColor = .clear
        table.tintColor = t.accent
        table.rowHeight = 44
        addSubview(table)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        header.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 36)
        table.frame = CGRect(x: 0, y: 36, width: bounds.width, height: max(0, bounds.height - 36))
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection s: Int) -> Int { NqPrefs.fuzzyPairs.count }
    func tableView(_ tableView: UITableView, titleForHeaderInSection s: Int) -> String? {
        let n = NqPrefs.fuzzyCount
        return n == 0 ? "未开" : "已开 \(n) 组"
    }
    func tableView(_ tableView: UITableView, titleForFooterInSection s: Int) -> String? { NqPrefs.fuzzyNote }
    func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = UITableViewCell(style: .default, reuseIdentifier: nil)
        c.selectionStyle = .none
        c.textLabel?.text = NqPrefs.fuzzyPairs[ip.row]
        c.textLabel?.font = .systemFont(ofSize: 17)
        c.textLabel?.textColor = .label
        let bit = 1 << ip.row
        let sw = UISwitch()
        sw.isOn = NqPrefs.fuzzy & bit != 0
        sw.onTintColor = theme.accent
        sw.addAction(UIAction { [weak self, weak sw] _ in
            guard let self else { return }
            let on = sw?.isOn ?? false
            NqPrefs.fuzzy = on ? (NqPrefs.fuzzy | bit) : (NqPrefs.fuzzy & ~bit)
            self.onChange?()
            if let h = self.table.headerView(forSection: 0) {
                h.textLabel?.text = self.tableView(self.table, titleForHeaderInSection: 0)
                h.setNeedsLayout()
            }
        }, for: .valueChanged)
        c.accessoryView = sw
        return c
    }
}
