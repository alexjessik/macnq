import UIKit

/// 2026-12-13（用户）：@键短语在键盘里可编辑（念青拼音、念青五笔、念青輸入法三款共用这个文件，逐字节一致；文案由各自的 Panels.swift 传进来）。
/// 键盘设置「@键短语」点进来：列表增删改、拖动排序，最多 AtPhrase.maxCount（5）个；删除、排序立即保存（save，存 NqPrefs.atEmails，
/// 经 AtPhrase.normalize）。键盘扩展里输入框弹不出系统键盘，所以「新增」「点一条改」不在这里打字：交给 onEdit（index nil = 新增），
/// 由键盘控制器收起设置、换成本键盘的英文键盘，把打的字送进编辑条，保存后回到这一页。
struct AtPhraseEditorText {
    var title: String           // 页标题
    var back: String            // 左上返回
    var add: String             // 新增一行
    var full: String            // 满 5 个时代替「新增」
    var empty: String           // 一个都没有时列表里的提示
    var header: String          // 组标题，%d / %d = 已设 / 最多
    var footer: String          // 组下说明
}

final class AtPhraseEditor: UIView, UITableViewDataSource, UITableViewDelegate {
    var onBack: (() -> Void)?
    /// 新增（nil）或改第 i 条：键盘控制器接手打字
    var onEdit: ((Int?) -> Void)?
    private let text: AtPhraseEditorText
    private let load: () -> [String]
    private let save: ([String]) -> Void
    private let accent: UIColor
    private var items: [String]
    private let bar = UIView()
    private let table = UITableView(frame: .zero, style: .insetGrouped)

    init(text: AtPhraseEditorText, accent: UIColor, load: @escaping () -> [String], save: @escaping ([String]) -> Void) {
        self.text = text; self.accent = accent; self.load = load; self.save = save
        items = AtPhrase.normalize(load())
        super.init(frame: .zero)
        backgroundColor = .systemGroupedBackground
        let b = UIButton(type: .system)
        b.setTitle("‹ " + text.back, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 17)
        b.tintColor = accent
        b.contentHorizontalAlignment = .left
        b.addAction(UIAction { [weak self] _ in self?.onBack?() }, for: .touchUpInside)
        let l = UILabel()
        l.text = text.title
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
        addSubview(bar)
        table.dataSource = self
        table.delegate = self
        table.backgroundColor = .clear
        table.tintColor = accent
        table.allowsSelectionDuringEditing = true
        table.rowHeight = 44
        addSubview(table)
        table.setEditing(true, animated: false)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        bar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 36)
        table.frame = CGRect(x: 0, y: 36, width: bounds.width, height: max(0, bounds.height - 36))
    }

    /// 重新读（键盘控制器保存了一条之后）
    func reload() {
        items = AtPhrase.normalize(load())
        table.reloadData()
    }
    private func commit() {
        save(items)
        items = AtPhrase.normalize(load())
        table.reloadData()
    }

    func numberOfSections(in tableView: UITableView) -> Int { 2 }
    func tableView(_ tableView: UITableView, numberOfRowsInSection s: Int) -> Int { s == 0 ? max(1, items.count) : 1 }
    func tableView(_ tableView: UITableView, titleForHeaderInSection s: Int) -> String? {
        s == 0 ? String(format: text.header, items.count, AtPhrase.maxCount) : nil
    }
    func tableView(_ tableView: UITableView, titleForFooterInSection s: Int) -> String? { s == 1 ? text.footer : nil }
    func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = UITableViewCell(style: .default, reuseIdentifier: nil)
        c.textLabel?.font = .systemFont(ofSize: 17)
        c.tintColor = accent
        if ip.section == 1 {
            let canAdd = items.count < AtPhrase.maxCount
            c.textLabel?.text = canAdd ? text.add : text.full
            c.textLabel?.textColor = canAdd ? accent : .secondaryLabel
            c.textLabel?.textAlignment = .center
            c.selectionStyle = canAdd ? .default : .none
            return c
        }
        if items.isEmpty {
            c.textLabel?.text = text.empty
            c.textLabel?.textColor = .secondaryLabel
            c.selectionStyle = .none
            return c
        }
        c.textLabel?.text = items[ip.row]
        c.textLabel?.textColor = .label
        c.textLabel?.lineBreakMode = .byTruncatingMiddle
        c.editingAccessoryType = .disclosureIndicator
        return c
    }
    private func isItem(_ ip: IndexPath) -> Bool { ip.section == 0 && ip.row < items.count }
    func tableView(_ tableView: UITableView, canEditRowAt ip: IndexPath) -> Bool { isItem(ip) }
    func tableView(_ tableView: UITableView, editingStyleForRowAt ip: IndexPath) -> UITableViewCell.EditingStyle { isItem(ip) ? .delete : .none }
    func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt ip: IndexPath) -> Bool { isItem(ip) }
    func tableView(_ tableView: UITableView, commit style: UITableViewCell.EditingStyle, forRowAt ip: IndexPath) {
        guard style == .delete, isItem(ip) else { return }
        items.remove(at: ip.row)
        commit()
    }
    func tableView(_ tableView: UITableView, canMoveRowAt ip: IndexPath) -> Bool { isItem(ip) && items.count > 1 }
    func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt src: IndexPath,
                   toProposedIndexPath dst: IndexPath) -> IndexPath {
        dst.section == 0 ? IndexPath(row: min(dst.row, items.count - 1), section: 0) : IndexPath(row: items.count - 1, section: 0)
    }
    func tableView(_ tableView: UITableView, moveRowAt src: IndexPath, to dst: IndexPath) {
        guard src.row < items.count, dst.row < items.count else { return }
        let s = items.remove(at: src.row)
        items.insert(s, at: dst.row)
        save(items)
    }
    func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        if ip.section == 1 {
            guard items.count < AtPhrase.maxCount else { return }
            onEdit?(nil)
        } else if isItem(ip) {
            onEdit?(ip.row)
        }
    }
}
