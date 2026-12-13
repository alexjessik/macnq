import UIKit

/// build-19：設定面板裏的兩個子頁（蓋在設定上面，左上「‹ 設定」返回）：
///   - HelpPage：使用說明（第 11 條）
///   - PunctKeyEditor：自定義快捷標點鍵位（第 4 條）
///   - IdleCharsEditor：預設候選字（build-26）
///   - PadBandEditor：iPad 上排快捷鍵（build-44）
/// build-19：都用系統控件和系統顏色（systemGroupedBackground / label / secondaryLabel），強調色 = 主題強調色，
/// 深淺色跟設定面板（overrideUserInterfaceStyle）。
///   - ChoicePage：單選列表（界面風格）

/// 子頁頂欄：左「‹ 設定」，中間標題
private func subHeader(_ title: String, theme t: Theme, back: @escaping () -> Void) -> UIView {
    let bar = UIView()
    let b = UIButton(type: .system)
    b.setTitle("‹ 設定", for: .normal)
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

/// 使用說明：一個只讀、自己滾動的 UITextView（高度不靠自動佈局估算）
final class HelpPage: UIView {
    var onBack: (() -> Void)?
    private var header: UIView!
    private let text = UITextView()

    init(theme t: Theme) {
        super.init(frame: .zero)
        backgroundColor = .systemGroupedBackground
        header = subHeader("使用說明", theme: t) { [weak self] in self?.onBack?() }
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
        let termStyle = NSMutableParagraphStyle()          // build-44：「·  術語」一行，下面緊接說明
        termStyle.lineSpacing = 3; termStyle.paragraphSpacing = 1
        termStyle.headIndent = 12; termStyle.firstLineHeadIndent = 0
        let bodyAfterTerm = NSMutableParagraphStyle()      // build-44：術語下面的說明，和術語文字對齊
        bodyAfterTerm.lineSpacing = 3; bodyAfterTerm.paragraphSpacing = 6
        bodyAfterTerm.headIndent = 12; bodyAfterTerm.firstLineHeadIndent = 12
        for (i, s) in HelpText.sections.enumerated() {
            out.append(NSAttributedString(string: (i == 0 ? "" : "\n") + s.title + "\n", attributes: [
                .font: UIFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: UIColor.label, .paragraphStyle: head]))
            for it in s.items {
                // build-28：“術語｜說明”——術語用主題強調色加粗，說明用次要色
                let p = HelpText.split(it)
                out.append(NSAttributedString(string: "·  ", attributes: [
                    .font: UIFont.systemFont(ofSize: 15), .foregroundColor: UIColor.secondaryLabel, .paragraphStyle: p.term == nil ? body : termStyle]))
                // build-44：術語單獨一行，說明另起一段、段首空兩格（HelpText.split 已加），同主程式的使用說明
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

/// 自定義快捷標點鍵位：UITableView（分組樣式），四節 + 恢復預設。
///   點按 / 上劃：點一行進選擇列表（打勾），選了就回來；
///   長按一排：已選的在上面（≡ 拖動排順序，點一下取消），沒選的在下面（點一下加到末尾）；最多 10 個、至少 1 個；
///   長按預設選中：點一行進選擇列表（只列已選的）。
/// 每次改動立即保存（PunctKeyStore.save），onChange 讓鍵盤重排鍵。
final class PunctKeyEditor: UIView, UITableViewDataSource, UITableViewDelegate {
    var onBack: (() -> Void)?
    var onChange: (() -> Void)?
    private let theme: Theme
    private var header: UIView!
    private let table: UITableView
    private var cfg = PunctKeyStore.load()
    /// 2026-12-07（用户，同五筆）：頂上「中文 | 英文」切換——英文 = 全螢幕 iPhone 英文鍵盤的「,.」鍵
    private var english = false
    private let langSeg = UISegmentedControl(items: ["中文「，。」鍵", "英文「,.」鍵"])
    /// nil = 主列表；否則正在選哪一項
    private enum Pick { case tap, up, def }
    private var picking: Pick?

    init(theme t: Theme) {
        theme = t
        table = UITableView(frame: .zero, style: .insetGrouped)
        super.init(frame: .zero)
        backgroundColor = .systemGroupedBackground
        header = subHeader("快捷標點鍵位", theme: t) { [weak self] in self?.backTapped() }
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
        table.setEditing(picking == nil, animated: false)     // 主列表一直是編輯狀態（長按一排顯示 ≡）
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
            switch p { case .tap: return "點按輸出"; case .up: return "上劃輸出"; case .def: return "長按時預設選中" }
        }
        switch s {
        case 0: return "點按"
        case 1: return "上劃"
        case 2: return "長按一排（已選 \(cfg.long.count) 個，最多 \(PunctKeyConfig.maxLong) 個）"
        case 3: return "長按預設選中"
        default: return nil
        }
    }
    func tableView(_ tableView: UITableView, titleForFooterInSection s: Int) -> String? {
        if picking != nil { return nil }
        switch s {
        case 2: return "打勾的出現在長按彈出的一排裏，按 ≡ 拖動排順序；點沒打勾的加到末尾，點打勾的去掉。"
        case 4: return "預設：點按 ，  上劃 ？  長按 … ： @ / ！ ？ 、 ， 。（預設選中 。）。這裏改的只在鍵盤裏生效（主程式裏的同名設定不同步到鍵盤）。"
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
            c.textLabel?.text = "點按輸出"; c.detailTextLabel?.text = cfg.tap; c.editingAccessoryType = .disclosureIndicator
        case 1:
            c.textLabel?.text = "上劃輸出"; c.detailTextLabel?.text = cfg.up; c.editingAccessoryType = .disclosureIndicator
        case 2:
            if ip.row < cfg.long.count {
                let v = cfg.long[ip.row]
                c.textLabel?.text = v
                c.detailTextLabel?.text = v == cfg.longDefault ? "預設" : nil
                c.editingAccessoryType = .checkmark
            } else {
                c.textLabel?.text = unused[ip.row - cfg.long.count]
                c.textLabel?.textColor = .tertiaryLabel
            }
        case 3:
            c.textLabel?.text = "預設選中"; c.detailTextLabel?.text = cfg.longDefault; c.editingAccessoryType = .disclosureIndicator
        default:
            c.textLabel?.text = "恢復預設"
            c.textLabel?.textColor = theme.accent
            c.textLabel?.textAlignment = .center
        }
        return c
    }

    // MARK: 編輯（只有“長按一排”裏已選的能拖動）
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
                guard cfg.long.count > 1 else { return }          // 至少留一個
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

/// build-26：預設候選字（沒打字、沒聯想時候選欄顯示的字）。仿 PunctKeyEditor 的“長按一排”：
///   打勾的在上面按順序顯示（≡ 拖動排序，點一下去掉，至少留 1 個）；沒打勾的在下面（點一下加到末尾，最多 25 個）；
///   最後“恢復預設”。每次改動立即保存（IdleCharsStore.save），onChange 讓鍵盤刷新候選欄。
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
        header = subHeader("預設候選字", theme: t) { [weak self] in self?.onBack?() }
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
        s == 0 ? "候選欄的字（已選 \(chars.count) 個，最多 \(IdleChars.count) 個）" : nil
    }
    func tableView(_ tableView: UITableView, titleForFooterInSection s: Int) -> String? {
        if s == 0 { return "沒打字、也沒有聯想時候選欄顯示這些字。你上屏過的字會按次數排在前面，其餘按這裏的順序補足。按 ≡ 拖動排順序；點沒打勾的加到末尾，點打勾的去掉。" }
        return "預設：" + IdleChars.defaults.joined(separator: " ") + "。這裏改的只在鍵盤裏生效（主程式裏的同名設定不同步到鍵盤）。"
    }
    func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = UITableViewCell(style: .value1, reuseIdentifier: nil)
        c.textLabel?.font = .systemFont(ofSize: 17)
        c.textLabel?.textColor = .label
        c.tintColor = theme.accent
        c.accessoryType = .none
        c.editingAccessoryType = .none
        if ip.section == 1 {
            c.textLabel?.text = "恢復預設"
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
            guard chars.count > 1 else { return }          // 至少留一個
            chars.remove(at: ip.row)
        } else {
            guard chars.count < IdleChars.count else { return }
            chars.append(unused[ip.row - chars.count])
        }
        commit()
    }
}

/// build-44：iPad 上排快捷鍵（候選欄上面一行左邊那組）。同 IdleCharsEditor：打勾的在上面按順序顯示（≡ 拖動排序，
///   點一下去掉，至少留 1 個）；沒打勾的在下面（功能鍵、標點、常用字、英文字詞，點一下加到末尾，最多 PadBand.maxItems 個）；
///   最後“恢復預設”。鍵盤裏沒法打字，自己寫的文字（任意標點、漢字、英文字詞）在「念青五筆」應用的同名頁里加。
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
        header = subHeader("上排快捷鍵", theme: t) { [weak self] in self?.onBack?() }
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
        s == 0 ? "上排快捷鍵（已選 \(items.count) 個，最多 \(PadBand.maxItems) 個）" : nil
    }
    func tableView(_ tableView: UITableView, titleForFooterInSection s: Int) -> String? {
        if s == 0 { return "iPad 候選欄上面一行左邊的按鍵，按這裏的順序排列；寬度不夠時從末尾去掉。英文狀態下標點自動換成英文半角（、不顯示，…… 顯示為 ...），漢字和英文字詞照常。按 ≡ 拖動排順序；點沒打勾的加到末尾，點打勾的去掉。" }
        return "預設：表情 ？ ！ ： “” 、 ……。自己寫的文字（任意標點、漢字或英文字詞）請在「念青輸入法」應用的同名設定中加入。"
    }
    func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = UITableViewCell(style: .value1, reuseIdentifier: nil)
        c.textLabel?.font = .systemFont(ofSize: 17)
        c.textLabel?.textColor = .label
        c.tintColor = theme.accent
        c.accessoryType = .none
        c.editingAccessoryType = .none
        if ip.section == 1 {
            c.textLabel?.text = "恢復預設"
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
            guard items.count > 1 else { return }          // 至少留一個
            items.remove(at: ip.row)
        } else {
            guard items.count < PadBand.maxItems else { return }
            items.append(unused[ip.row - items.count])
        }
        commit()
    }
}

/// build-19：單選列表（界面風格等），點一項就選定並返回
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
