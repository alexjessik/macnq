import Foundation
#if canImport(CoreGraphics)
#if canImport(CoreGraphics)
import CoreGraphics      // build-48：NumSidesLayout 用 CGRect（Linux 上 Foundation 自帶）
#endif   // Linux（tests-linux.yml）：CGFloat / CGRect 在 Foundation 裏
#endif

/// build-23：正在打的編碼 / 候選 / 聯想 / 九宮格 / 拼音 什麼時候保留、什麼時候清空。
/// 只用 Foundation（不碰 UIKit），tools/test/keeprule_test.swift 在 CI 上和它一起單獨編譯運行（單元測試）。
///
/// 背景：編碼在 Engine.shared 裏，整個鍵盤進程只有一份；iOS 換 App / 換輸入框時常常新建一個鍵盤控制器，
/// 但進程還是那個，編碼還在。build-18～22 的規則（新控制器 lastDoc == nil、讀不到輸入框 ID 都當“沒換”）會把
/// 上一個 App 裏沒上屏的編碼帶到下一個 App。build-23 改成下面的規則，記錄（FieldMark）整個進程一份。
struct FieldMark: Equatable {
    /// 讀到的輸入框 ID（UITextDocumentProxy.documentIdentifier，用 safeDocumentID 讀；讀不到 = nil）
    var doc: UUID?
    /// 光標前文字（documentContextBeforeInput，nil 當 ""）
    var before: String
    /// 記下的時間：離開（將消失）時 = 離開的時間；沒離開時 = 最後一次看到的時間
    var at: Date
    /// 記下它的控制器（ObjectIdentifier 的 hashValue；只用來判斷是不是同一個控制器）
    var owner: Int
    /// 是不是在“將消失”時記的
    var left: Bool
}

enum KeepRule {
    /// 讀到了輸入框 ID、而且和上次相同時，離開多久以內還保留（build-18 起就是 30 秒）
    static let maxAwayWithID: TimeInterval = 30
    /// 讀不到輸入框 ID 時，只有離開極短（宿主收起又馬上彈出、reloadInputViews 等）才保留
    static let maxAwayWithoutID: TimeInterval = 1.5

    enum Verdict: Equatable {
        case keep(String)
        case clear(String)
        var isKeep: Bool { if case .keep = self { return true } else { return false } }
        var reason: String { switch self { case .keep(let s), .clear(let s): return s } }
    }

    /// 鍵盤（重新）出現時：和上次記下的輸入框比，決定保留還是清空。
    /// - last: 上次記錄（整個進程一份）；nil = 這個進程還沒見過輸入框
    /// - doc / before: 現在讀到的輸入框 ID 和光標前文字
    /// - owner: 現在這個控制器
    static func onAppear(last: FieldMark?, doc: UUID?, before: String, owner: Int, now: Date) -> Verdict {
        guard let last else { return .clear("沒有上次輸入框的記錄") }
        // 同一個控制器、中間沒有“將消失”（宿主直接重新掛鍵盤）= 沒離開過，離開時間按 0 算
        let away = (last.left || last.owner != owner) ? max(0, now.timeIntervalSince(last.at)) : 0
        let a = String(format: "%.1f", away)
        if let d0 = last.doc, let d1 = doc {
            if d0 != d1 { return .clear("換了輸入框（ID 不同）") }
            if last.before != before { return .clear("游標前文字變了（ID 相同）") }
            if away > maxAwayWithID { return .clear("離開 \(a) 秒，超過 \(Int(maxAwayWithID)) 秒（ID 相同）") }
            return .keep("同一輸入框（ID 相同、文字相同、離開 \(a) 秒）")
        }
        let which = last.doc == nil && doc == nil ? "上次和這次" : (doc == nil ? "這次" : "上次")
        if last.before != before { return .clear("游標前文字變了（\(which)讀不到 ID）") }
        if away > maxAwayWithoutID { return .clear("離開 \(a) 秒，超過 \(maxAwayWithoutID) 秒（\(which)讀不到 ID）") }
        return .keep("離開 \(a) 秒、文字相同（\(which)讀不到 ID）")
    }

    /// 兩段“光標前文字”是不是同一個狀態：只比末尾（宿主給的上下文長度不一定一樣，可能被截短）。
    /// 一邊空、一邊不空 = 不同（宿主發送後清空了輸入框）。
    static func sameTail(_ a: String, _ b: String, max n: Int = 32) -> Bool {
        if a.isEmpty || b.isEmpty { return a.isEmpty && b.isEmpty }
        let k = min(n, a.count, b.count)
        return a.suffix(k) == b.suffix(k)
    }

    /// 宿主改了光標前文字（發送後清空、點了別處、換了輸入框）= 不是我們自己上屏 / 刪字造成的。
    /// - accepted: 我們自己知道的“現在應該是”的幾種文字（上次看到的、自己上屏 / 刪字前後的）
    /// - now: textDidChange 時讀到的光標前文字
    /// 上次看到的是空的、現在不空：可能只是宿主剛把上下文同步過來（鍵盤剛出現時常見），不算被宿主改了；
    /// 這時只在 ID 明確不同的情況下才清（交給 onAppear）。
    static func hostChanged(accepted: [String], now: String) -> Bool {
        let known = accepted.filter { !$0.isEmpty }
        if known.isEmpty { return false }
        return !accepted.contains { sameTail($0, now) }
    }
}

/// build-46（用户 2026-11-04）：鍵盤進程在打字中被系統結束（診斷版：“距上次按鍵 0.2 秒，原因不明：可能被系統結束”，
/// 沒有崩潰記錄），已打的編碼跟着進程一起沒了。現在每次按鍵後把編碼存一份（鍵盤自己的 UserDefaults.standard，
/// 不寫 App Group、不 synchronize），新進程第一次出現時，存的編碼夠新、碼表 / 中英 / 光標前文字都對得上就恢復。
/// 存取和判斷都只用 Foundation，tools/test/keeprule 裏和保留規則一起做單元測試。
struct CodeSnapshot: Equatable {
    /// 正在打的五筆編碼（引擎 code；空就不存）
    var code: String
    /// 存的時間
    var at: Date
    /// 光標前文字末尾（最多 tailLength 個字）；可能有幾種（自己剛上屏、宿主還沒同步時上屏前 / 後都算）
    var tails: [String]
    /// 碼表：86 / 98 / 1（一號詞庫）/ 2（二號詞庫）
    var table: Int
    /// 中文狀態
    var chinese: Bool
    /// 存它的進程（同一進程不恢復：同一進程裏編碼本來就在，保留 / 清空由 KeepRule 定）
    var pid: Int32
}

enum CodeKeeper {
    /// 存的編碼多久以內才恢復（秒）
    static let maxAge: TimeInterval = 10
    /// 光標前文字比末尾多少個字
    static let tailLength = 32
    static let key = "nq.codeKeep"

    enum Verdict: Equatable {
        case restore
        case drop(String)
        var reason: String { if case .drop(let s) = self { return s } else { return "恢復" } }
    }

    /// 新進程第一次出現時：要不要恢復存的編碼
    /// - now… 現在的狀態（碼表、中英、九宮格、光標前文字、本進程號、現在是不是已經在打字）
    static func decide(_ s: CodeSnapshot?, table: Int, chinese: Bool, t9: Bool, before: String,
                       pid: Int32, busy: Bool, now: Date) -> Verdict {
        guard let s, !s.code.isEmpty else { return .drop("沒有存的編碼") }
        if s.pid == pid { return .drop("同一進程") }
        if busy { return .drop("現在已經在打字") }
        let age = now.timeIntervalSince(s.at)
        if age < -1 || age > maxAge { return .drop(String(format: "距存時 %.1f 秒，超過 %.0f 秒", age, maxAge)) }
        if s.table != table { return .drop("碼表不同（存時 \(s.table)，現在 \(table)）") }
        if s.chinese != chinese || !chinese { return .drop("中英狀態不同或現在是英文") }
        if t9 { return .drop("現在是九宮格") }
        if !s.tails.contains(where: { KeepRule.sameTail($0, before, max: tailLength) }) {
            return .drop("游標前文字變了")
        }
        return .restore
    }

    // MARK: 存取（UserDefaults.standard，一個字典）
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

/// build-47（用户 2026-11-04 / 05）：鍵盤消失後釋放本控制器自己的界面，防止舊控制器連同視圖越積越多。
/// 背景（另一款鍵盤作者實測，未在本機證實）：iOS 每切一個 App（微信有時每發送一次）新建一個鍵盤控制器，舊的連同視圖不一定釋放，
/// 累積到約 60MB 鍵盤進程被系統結束，沒有崩潰記錄。
/// 做法：控制器消失（viewDidDisappear）、內存警告、或別的控制器出現時發現它已不在窗口上 → 只拿掉它自己的按鍵區 / 候選欄 / 九宮格 / 面板
/// 和顯示用的候選數組；同一控制器再次出現時（viewWillAppear，同步）按當前狀態完整重建。
/// 共享狀態（Engine.shared 編碼、Learn、Settings、App Group 設定、碼表 mmap、拼音數據、lastField、CodeKeeper）一律不碰。
/// 這裏只放純判斷（只用 Foundation），tools/test/uirelease 單元測試；正式版也編譯，所以這裏不寫診斷用的中文字樣。
enum UIRelease {
    /// 釋放時開着的面板（同一輸入框保留時重新打開；不保留時本來就會關掉）
    enum Panel: Int, Equatable {
        case none = 0, settings, symbols, emoji, phrases, color
    }

    /// 能不能釋放：視圖已建、界面還在、不在窗口上、不在“將出現 → 已消失”之間
    static func shouldRelease(loaded: Bool, released: Bool, inWindow: Bool, showing: Bool) -> Bool {
        loaded && !released && !inWindow && !showing
    }

    /// 開着的面板（同時有幾個時按這個順序取一個；設定蓋在最上面，自定義顏色從設定裏打開）
    static func openPanel(settings: Bool, color: Bool, symbols: Bool, emoji: Bool, phrases: Bool) -> Panel {
        if color { return .color }
        if settings { return .settings }
        if symbols { return .symbols }
        if emoji { return .emoji }
        if phrases { return .phrases }
        return .none
    }

    /// 重建後要不要重開面板：只在 KeepRule 判保留（同一輸入框、文字沒變）時；編常用語時不開（編輯條由 refresh 重建）
    static func reopen(_ p: Panel, keep: Bool, phraseEditing: Bool) -> Panel {
        guard keep else { return .none }
        if phraseEditing && p == .phrases { return .none }
        return p
    }

    /// 一個控制器的狀況（給 othersToRelease 判斷用）
    struct Peer: Equatable {
        var id: Int
        var loaded: Bool
        var released: Bool
        var inWindow: Bool
        /// 在“將出現 → 已消失”之間
        var showing: Bool
        /// 最近一次“將出現”的序號（整個進程遞增；0 = 沒出現過）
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

    /// 某個控制器已出現（viewDidAppear）時，別的控制器裏哪些可以釋放界面：
    /// 不在窗口上、界面還在；沒在顯示的直接放；還標着“在顯示”但比我更早開始出現的（系統沒給它“已消失”）也放；
    /// 比我晚開始出現的（正在出現、還沒掛上窗口）不動。
    static func othersToRelease(me: Peer, peers: [Peer]) -> [Int] {
        peers.filter { p in
            guard p.id != me.id, p.loaded, !p.released, !p.inWindow else { return false }
            return !p.showing || p.appearSeq < me.appearSeq
        }.map { $0.id }
    }
}

/// build-47 診斷用計數（純計算；正式版也編譯但不用）：存活控制器（init +1、deinit −1）、帶界面的、最多同時存活、釋放 / 重建次數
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

/// build-48（用户 2026-11-05 草案三改）：iPhone 數字頁側列排法的幾何（KeyboardView.layoutNumSides 用；只用 Foundation，
/// tools/test/numpad 單元測試和它一起單獨編譯）。鍵盤分五列等寬，數字在中間三列：
///   · 中間三列、右列 4 行，行高 / 上下位置和 build-47 的四行數字頁相同（rowH = (高 − vGap/2) / 4）；
///   · 左列 5 鍵平分同樣的總高度（每格 = 4/5 行高），第一鍵與第一行同頂、最後一鍵與第四行同底；
///   · lastCount == 2（有地球鍵）時，第 5 格「返回」與地球鍵左右各佔一半。
/// 返回 [第 0～3 行各 5 個框（第 0 個是左列第 1～4 鍵）, 第 4 行 1～2 個框（返回、地球）]；尺寸不合理時返回 nil。
enum NumSidesLayout {
    /// build-51（用户 2026-11-10 21:46 定）：左右兩側列收窄到數字格的 0.8，數字格相應變寬（約 +13%），左右仍對稱。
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
        // 各列左邊 x 與寬：側列、三列數字、側列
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
