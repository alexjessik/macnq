import Foundation
#if canImport(CoreGraphics)
#if canImport(CoreGraphics)
import CoreGraphics      // build-48：NumSidesLayout 用 CGRect（Linux 上 Foundation 自带）
#endif   // Linux（tests-linux.yml）：CGFloat / CGRect 在 Foundation 里
#endif

/// build-23：正在打的编码 / 候选 / 联想 / 九宫格 / 拼音 什么时候保留、什么时候清空。
/// 只用 Foundation（不碰 UIKit），tools/test/keeprule_test.swift 在 CI 上和它一起单独编译运行（单元测试）。
///
/// 背景：编码在 Engine.shared 里，整个键盘进程只有一份；iOS 换 App / 换输入框时常常新建一个键盘控制器，
/// 但进程还是那个，编码还在。build-18～22 的规则（新控制器 lastDoc == nil、读不到输入框 ID 都当“没换”）会把
/// 上一个 App 里没上屏的编码带到下一个 App。build-23 改成下面的规则，记录（FieldMark）整个进程一份。
struct FieldMark: Equatable {
    /// 读到的输入框 ID（UITextDocumentProxy.documentIdentifier，用 safeDocumentID 读；读不到 = nil）
    var doc: UUID?
    /// 光标前文字（documentContextBeforeInput，nil 当 ""）
    var before: String
    /// 记下的时间：离开（将消失）时 = 离开的时间；没离开时 = 最后一次看到的时间
    var at: Date
    /// 记下它的控制器（ObjectIdentifier 的 hashValue；只用来判断是不是同一个控制器）
    var owner: Int
    /// 是不是在“将消失”时记的
    var left: Bool
}

enum KeepRule {
    /// 读到了输入框 ID、而且和上次相同时，离开多久以内还保留（build-18 起就是 30 秒）
    static let maxAwayWithID: TimeInterval = 30
    /// 读不到输入框 ID 时，只有离开极短（宿主收起又马上弹出、reloadInputViews 等）才保留
    static let maxAwayWithoutID: TimeInterval = 1.5

    enum Verdict: Equatable {
        case keep(String)
        case clear(String)
        var isKeep: Bool { if case .keep = self { return true } else { return false } }
        var reason: String { switch self { case .keep(let s), .clear(let s): return s } }
    }

    /// 键盘（重新）出现时：和上次记下的输入框比，决定保留还是清空。
    /// - last: 上次记录（整个进程一份）；nil = 这个进程还没见过输入框
    /// - doc / before: 现在读到的输入框 ID 和光标前文字
    /// - owner: 现在这个控制器
    static func onAppear(last: FieldMark?, doc: UUID?, before: String, owner: Int, now: Date) -> Verdict {
        guard let last else { return .clear("没有上次输入框的记录") }
        // 同一个控制器、中间没有“将消失”（宿主直接重新挂键盘）= 没离开过，离开时间按 0 算
        let away = (last.left || last.owner != owner) ? max(0, now.timeIntervalSince(last.at)) : 0
        let a = String(format: "%.1f", away)
        if let d0 = last.doc, let d1 = doc {
            if d0 != d1 { return .clear("换了输入框（ID 不同）") }
            if last.before != before { return .clear("光标前文字变了（ID 相同）") }
            if away > maxAwayWithID { return .clear("离开 \(a) 秒，超过 \(Int(maxAwayWithID)) 秒（ID 相同）") }
            return .keep("同一输入框（ID 相同、文字相同、离开 \(a) 秒）")
        }
        let which = last.doc == nil && doc == nil ? "上次和这次" : (doc == nil ? "这次" : "上次")
        if last.before != before { return .clear("光标前文字变了（\(which)读不到 ID）") }
        if away > maxAwayWithoutID { return .clear("离开 \(a) 秒，超过 \(maxAwayWithoutID) 秒（\(which)读不到 ID）") }
        return .keep("离开 \(a) 秒、文字相同（\(which)读不到 ID）")
    }

    /// 两段“光标前文字”是不是同一个状态：只比末尾（宿主给的上下文长度不一定一样，可能被截短）。
    /// 一边空、一边不空 = 不同（宿主发送后清空了输入框）。
    static func sameTail(_ a: String, _ b: String, max n: Int = 32) -> Bool {
        if a.isEmpty || b.isEmpty { return a.isEmpty && b.isEmpty }
        let k = min(n, a.count, b.count)
        return a.suffix(k) == b.suffix(k)
    }

    /// 宿主改了光标前文字（发送后清空、点了别处、换了输入框）= 不是我们自己上屏 / 删字造成的。
    /// - accepted: 我们自己知道的“现在应该是”的几种文字（上次看到的、自己上屏 / 删字前后的）
    /// - now: textDidChange 时读到的光标前文字
    /// 上次看到的是空的、现在不空：可能只是宿主刚把上下文同步过来（键盘刚出现时常见），不算被宿主改了；
    /// 这时只在 ID 明确不同的情况下才清（交给 onAppear）。
    static func hostChanged(accepted: [String], now: String) -> Bool {
        let known = accepted.filter { !$0.isEmpty }
        if known.isEmpty { return false }
        return !accepted.contains { sameTail($0, now) }
    }
}

/// build-46（用户 2026-11-04）：键盘进程在打字中被系统结束（诊断版：“距上次按键 0.2 秒，原因不明：可能被系统结束”，
/// 没有崩溃记录），已打的编码跟着进程一起没了。现在每次按键后把编码存一份（键盘自己的 UserDefaults.standard，
/// 不写 App Group、不 synchronize），新进程第一次出现时，存的编码够新、码表 / 中英 / 光标前文字都对得上就恢复。
/// 存取和判断都只用 Foundation，tools/test/keeprule 里和保留规则一起做单元测试。
struct CodeSnapshot: Equatable {
    /// 正在打的五笔编码（引擎 code；空就不存）
    var code: String
    /// 存的时间
    var at: Date
    /// 光标前文字末尾（最多 tailLength 个字）；可能有几种（自己刚上屏、宿主还没同步时上屏前 / 后都算）
    var tails: [String]
    /// 码表：86 / 98 / 1（一号词库）/ 2（二号词库）
    var table: Int
    /// 中文状态
    var chinese: Bool
    /// 存它的进程（同一进程不恢复：同一进程里编码本来就在，保留 / 清空由 KeepRule 定）
    var pid: Int32
}

enum CodeKeeper {
    /// 存的编码多久以内才恢复（秒）
    static let maxAge: TimeInterval = 10
    /// 光标前文字比末尾多少个字
    static let tailLength = 32
    static let key = "nq.codeKeep"

    enum Verdict: Equatable {
        case restore
        case drop(String)
        var reason: String { if case .drop(let s) = self { return s } else { return "恢复" } }
    }

    /// 新进程第一次出现时：要不要恢复存的编码
    /// - now… 现在的状态（码表、中英、九宫格、光标前文字、本进程号、现在是不是已经在打字）
    static func decide(_ s: CodeSnapshot?, table: Int, chinese: Bool, t9: Bool, before: String,
                       pid: Int32, busy: Bool, now: Date) -> Verdict {
        guard let s, !s.code.isEmpty else { return .drop("没有存的编码") }
        if s.pid == pid { return .drop("同一进程") }
        if busy { return .drop("现在已经在打字") }
        let age = now.timeIntervalSince(s.at)
        if age < -1 || age > maxAge { return .drop(String(format: "距存时 %.1f 秒，超过 %.0f 秒", age, maxAge)) }
        if s.table != table { return .drop("码表不同（存时 \(s.table)，现在 \(table)）") }
        if s.chinese != chinese || !chinese { return .drop("中英状态不同或现在是英文") }
        if t9 { return .drop("现在是九宫格") }
        if !s.tails.contains(where: { KeepRule.sameTail($0, before, max: tailLength) }) {
            return .drop("光标前文字变了")
        }
        return .restore
    }

    // MARK: 存取（UserDefaults.standard，一个字典）
    static func save(_ s: CodeSnapshot?, to d: UserDefaults = .standard) {
        guard let s, !s.code.isEmpty else {
            if d.object(forKey: key) != nil { d.removeObject(forKey: key) }
            return
        }
        d.set(["code": s.code, "at": s.at.timeIntervalSince1970,
               "tails": s.tails.map { String($0.suffix(tailLength)) },
               "table": s.table, "zh": s.chinese, "pid": Int(s.pid)] as [String: Any], forKey: key)
    }
    static func load(from d: UserDefaults = .standard) -> CodeSnapshot? {
        guard let m = d.dictionary(forKey: key), let code = m["code"] as? String, let at = m["at"] as? Double,
              let tails = m["tails"] as? [String], let table = m["table"] as? Int, let zh = m["zh"] as? Bool,
              let pid = m["pid"] as? Int else { return nil }
        return CodeSnapshot(code: code, at: Date(timeIntervalSince1970: at), tails: tails, table: table, chinese: zh, pid: Int32(pid))
    }
    static func clear(in d: UserDefaults = .standard) { d.removeObject(forKey: key) }
}

/// build-47（用户 2026-11-04 / 05）：键盘消失后释放本控制器自己的界面，防止旧控制器连同视图越积越多。
/// 背景（另一款键盘作者实测，未在本机证实）：iOS 每切一个 App（微信有时每发送一次）新建一个键盘控制器，旧的连同视图不一定释放，
/// 累积到约 60MB 键盘进程被系统结束，没有崩溃记录。
/// 做法：控制器消失（viewDidDisappear）、内存警告、或别的控制器出现时发现它已不在窗口上 → 只拿掉它自己的按键区 / 候选栏 / 九宫格 / 面板
/// 和显示用的候选数组；同一控制器再次出现时（viewWillAppear，同步）按当前状态完整重建。
/// 共享状态（Engine.shared 编码、Learn、Settings、App Group 设置、码表 mmap、拼音数据、lastField、CodeKeeper）一律不碰。
/// 这里只放纯判断（只用 Foundation），tools/test/uirelease 单元测试；正式版也编译，所以这里不写诊断用的中文字样。
enum UIRelease {
    /// 释放时开着的面板（同一输入框保留时重新打开；不保留时本来就会关掉）
    enum Panel: Int, Equatable {
        case none = 0, settings, symbols, emoji, phrases, color
    }

    /// 能不能释放：视图已建、界面还在、不在窗口上、不在“将出现 → 已消失”之间
    static func shouldRelease(loaded: Bool, released: Bool, inWindow: Bool, showing: Bool) -> Bool {
        loaded && !released && !inWindow && !showing
    }

    /// 开着的面板（同时有几个时按这个顺序取一个；设置盖在最上面，自定义颜色从设置里打开）
    static func openPanel(settings: Bool, color: Bool, symbols: Bool, emoji: Bool, phrases: Bool) -> Panel {
        if color { return .color }
        if settings { return .settings }
        if symbols { return .symbols }
        if emoji { return .emoji }
        if phrases { return .phrases }
        return .none
    }

    /// 重建后要不要重开面板：只在 KeepRule 判保留（同一输入框、文字没变）时；编常用语时不开（编辑条由 refresh 重建）
    static func reopen(_ p: Panel, keep: Bool, phraseEditing: Bool) -> Panel {
        guard keep else { return .none }
        if phraseEditing && p == .phrases { return .none }
        return p
    }

    /// 一个控制器的状况（给 othersToRelease 判断用）
    struct Peer: Equatable {
        var id: Int
        var loaded: Bool
        var released: Bool
        var inWindow: Bool
        /// 在“将出现 → 已消失”之间
        var showing: Bool
        /// 最近一次“将出现”的序号（整个进程递增；0 = 没出现过）
        var appearSeq: Int
    }

    /// 2026-12-06 搜索框卡死：一个控制器最近收到的出现 / 消失回调
    enum Phase: Int, Equatable { case none = 0, willAppear, didAppear, willDisappear, didDisappear }

    /// 收到 viewDidDisappear 时，这次“已消失”是不是过时的：最近一次回调是“将出现”（宿主连着收起 / 弹出键盘，
    /// 例如搜索页一打开就让搜索框成为焦点、又马上刷新输入视图，系统回调交错成 将出现 → 将消失 → 将出现 → 已消失）。
    /// 过时的“已消失”不能把正在出现的界面放掉。
    static func disappearIsStale(last: Phase) -> Bool { last == .willAppear }

    /// “已消失”当时视图还挂在窗口上：延迟一会儿再看，放不放：
    /// 期间没有新的出现 / 消失回调（same），不在显示中，并且已经离开窗口或窗口已隐藏，才放；
    /// 还在可见的窗口上（宿主合并了收起 / 弹出、没给“将出现”）就不放，免得屏幕上的键盘变成空的。
    static func releaseAfterDisappear(same: Bool, showing: Bool, inWindow: Bool, windowHidden: Bool) -> Bool {
        same && !showing && (!inWindow || windowHidden)
    }

    /// 某个控制器已出现（viewDidAppear）时，别的控制器里哪些可以释放界面：
    /// 不在窗口上、界面还在；没在显示的直接放；还标着“在显示”但比我更早开始出现的（系统没给它“已消失”）也放；
    /// 比我晚开始出现的（正在出现、还没挂上窗口）不动。
    static func othersToRelease(me: Peer, peers: [Peer]) -> [Int] {
        peers.filter { p in
            guard p.id != me.id, p.loaded, !p.released, !p.inWindow else { return false }
            return !p.showing || p.appearSeq < me.appearSeq
        }.map { $0.id }
    }
}

/// build-47 诊断用计数（纯计算；正式版也编译但不用）：存活控制器（init +1、deinit −1）、带界面的、最多同时存活、释放 / 重建次数
struct InstanceTally: Equatable {
    private(set) var alive = 0
    private(set) var peak = 0
    private(set) var created = 0
    private(set) var freed = 0
    private(set) var withUI = 0
    private(set) var releases = 0
    private(set) var rebuilds = 0

    mutating func controllerCreated() {
        created += 1; alive += 1
        if alive > peak { peak = alive }
    }
    mutating func controllerFreed(hadUI: Bool) {
        freed += 1
        alive = max(0, alive - 1)
        if hadUI { withUI = max(0, withUI - 1) }
    }
    /// 第一次建界面（viewDidLoad）
    mutating func uiBuilt() { withUI = min(alive, withUI + 1) }
    mutating func uiReleased() { releases += 1; withUI = max(0, withUI - 1) }
    mutating func uiRebuilt() { rebuilds += 1; withUI = min(alive, withUI + 1) }
}

/// build-48（用户 2026-11-05 草案三改）：iPhone 数字页侧列排法的几何（KeyboardView.layoutNumSides 用；只用 Foundation，
/// tools/test/numpad 单元测试和它一起单独编译）。键盘分五列等宽，数字在中间三列：
///   · 中间三列、右列 4 行，行高 / 上下位置和 build-47 的四行数字页相同（rowH = (高 − vGap/2) / 4）；
///   · 左列 5 键平分同样的总高度（每格 = 4/5 行高），第一键与第一行同顶、最后一键与第四行同底；
///   · lastCount == 2（有地球键）时，第 5 格「返回」与地球键左右各占一半。
/// 返回 [第 0～3 行各 5 个框（第 0 个是左列第 1～4 键）, 第 4 行 1～2 个框（返回、地球）]；尺寸不合理时返回 nil。
enum NumSidesLayout {
    /// build-51（用户 2026-11-10 21:46 定）：左右两侧列收窄到数字格的 0.8，数字格相应变宽（约 +13%），左右仍对称。
    static let sideRatio: CGFloat = 0.8
    static func frames(width: CGFloat, height: CGFloat, maxUnitWidth: CGFloat, hGap: CGFloat, vGap: CGFloat,
                       side: CGFloat, lastCount: Int) -> [[CGRect]]? {
        guard width.isFinite, height.isFinite, (1...2).contains(lastCount) else { return nil }
        let rowH = (height - vGap / 2) / 4
        let maxUnits: CGFloat = 10
        let unitW = min(maxUnitWidth, (width - side * 2 - hGap * (maxUnits - 1)) / maxUnits)
        let fullW = maxUnits * unitW + (maxUnits - 1) * hGap
        let left = max(side, (width - fullW) / 2)
        let rightEdge = width - left
        let inner = rightEdge - left - 4 * hGap
        let digitW = inner / (3 + 2 * sideRatio)
        let sideW = digitW * sideRatio
        guard rowH.isFinite, digitW.isFinite, sideW > 8, rowH > vGap + 4 else { return nil }
        // 各列左边 x 与宽：侧列、三列数字、侧列
        var xs: [CGFloat] = [left], ws: [CGFloat] = [sideW]
        var x = left + sideW + hGap
        for _ in 0..<3 { xs.append(x); ws.append(digitW); x += digitW + hGap }
        xs.append(x); ws.append(rightEdge - x)
        let slot = rowH * 4 / 5
        let kh = slot - vGap
        var out: [[CGRect]] = []
        for ri in 0..<4 {
            var row = [CGRect(x: left, y: CGFloat(ri) * slot + vGap / 2, width: sideW, height: kh)]
            for ci in 1..<5 {
                row.append(CGRect(x: xs[ci], y: CGFloat(ri) * rowH + vGap / 2, width: ws[ci], height: rowH - vGap))
            }
            out.append(row)
        }
        let y5 = 4 * slot + vGap / 2
        if lastCount == 2 {
            let half = (sideW - hGap) / 2
            out.append([CGRect(x: left, y: y5, width: half, height: kh),
                        CGRect(x: left + half + hGap, y: y5, width: sideW - half - hGap, height: kh)])
        } else {
            out.append([CGRect(x: left, y: y5, width: sideW, height: kh)])
        }
        return out
    }
}
