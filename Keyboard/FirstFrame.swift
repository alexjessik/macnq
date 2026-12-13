import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif   // Linux（tests-linux.yml）：CGFloat / CGRect 在 Foundation 裏

/// build-24：新控制器的第一幀就是最終高度、最終佈局。
///
/// 真機證據（build-23 診斷版，2026-10-22）：VOICE 每發送一次，宿主就把舊 KeyboardViewController 收起並釋放、
/// 在同一進程裏新建一個（實例#2/#3/#4 建於進程 +5201 / +10596 / +17980 ms，各自 init→loadView+5→載入→將出現+50～60→出現+56～67）。
/// 錄屏重新出現那一幀整排鍵（連候選欄）上移約 46pt、下面空一截，下一幀恢復；其它 App 不重建控制器所以不跳。
/// 46pt = 262（我們的高度：候選欄 46 + 按鍵 216）− 216（系統給新鍵盤根視圖的預設高度）。
/// 舊寫法：loadView 建的根視圖 frame 是 .zero，高度約束到 viewDidLoad 才建；內容容器高 262、用 Auto Layout 貼根視圖底邊。
/// 新控制器第一幀根視圖還是系統預設的 216，而宿主的鍵盤區已經是上一個實例的 262（根視圖貼在它頂邊）——
/// 容器貼底就整體伸出根視圖上沿 46pt（候選欄蓋住輸入框）、鍵盤區下面空 46pt；下一幀約束生效根視圖變 262，恢復。
///
/// 這裏放純計算（不依賴 UIKit，方便單元測試 tools/test/firstframe）：
///  ① 各部分高度（候選欄 / 按鍵區 / 常用語編輯條 / 設定面板長高）只由 設備 / 橫豎屏 / 狀態 決定；
///  ② 進程級緩存：build-25 起只存我們自己算出來的 KeyboardGeometry（按 iPad / 橫豎屏分開記），**從不存系統給的 view.bounds**；
///  ③ 內容容器的 frame：只用常數算（見 contentFrame），根視圖被系統臨時給矮了（預設 216）時也畫在最終位置。
/// build-25（用户真機報 build-24“候選框高度不斷推高”，和 build-11 同一類迴歸）：
///  build-12 定下的原則是“高度只由常數算、絕不把系統給的 view.bounds 回灌回來”。build-24 違反了兩處：
///   · 緩存 record(width:height:) 收的是 view.bounds（KeyboardViewController.swift build-24 :412、:608 recordGeometry），
///     寬、高都來自系統給的大小——系統給多少就可能記多少；
///   · 內容容器改成手動 frame 時，把 build-12～23 容器上那條“頂邊貼根視圖 @999 + 高 = 要的 required + 貼底”的約束鏈一起刪了，
///     根視圖除了我們那條 required 高度約束之外再沒有任何“要的高度”來源；那條約束一旦在和系統
///     UIView-Encapsulated-Layout-Height 的衝突裏被系統打斷，根視圖的高度就只剩 autoresizing 按“當前 frame”生成的約束
///     ——等於用系統上一次給的大小當下一次的起點，宿主（微信表情推薦條那類）每次加一點就越疊越高（推斷，真機待診斷確認）。
///  build-25：
///   · KeyboardGeometry 只能用 make(設備, 橫豎屏, 狀態) 得到（init 私有、字段只讀），緩存只收 KeyboardGeometry，
///     類型上就不可能把 bounds / frame 寫進緩存（lint + 單元測試守着）；
///   · loadView 的根視圖大小 = 螢幕寬 × 算出的高度，高度約束 / 容器高度同一個算出值；
///   · 恢復 build-12 的“第二條腿”：一個看不見的 UILayoutGuide（高 = 要 required、貼根視圖底 required、頂 999），
///     只給根視圖提供“要的高度”，不擺任何內容，所以不會帶回 build-23 那一幀伸出上沿 46pt。
struct KeyboardGeometry: Equatable {
    let strip: CGFloat          // 常用語編輯條（編輯常用語時 36，否則 0）
    let bar: CGFloat            // 候選欄（一直顯示：iPhone 52（build-44，原 46）/ iPad 85——build-42 由 50 加高；build-43 iPad 候選行 44 貼底，上面一行 41）
    let keys: CGFloat           // 按鍵區
    let extra: CGFloat          // 設定面板跟手長高的部分
    /// build-43：候選欄裏候選行（貼底）的高度：iPad 44（候選字 25pt）、iPhone = 整個候選欄 52（build-44）
    let candRow: CGFloat
    var total: CGFloat { strip + bar + keys + extra }
    /// 候選欄是不是顯示（念青五筆候選欄一直佔位：沒打字時顯示常用字 /「青」，不會先藏後顯）
    var barShown: Bool { bar > 0 }
    /// 平時的狀態（沒編輯常用語、設定面板沒拉高）——只有這種才進緩存
    var isBase: Bool { strip == 0 && extra == 0 }

    /// build-25：私有。KeyboardGeometry 只能由 make 按 設備 / 橫豎屏 / 狀態 算出來，不能拿任何量出來的大小拼一個
    private init(strip: CGFloat, bar: CGFloat, keys: CGFloat, extra: CGFloat, candRow: CGFloat) {
        self.strip = strip; self.bar = bar; self.keys = keys; self.extra = extra; self.candRow = candRow
    }

    /// 2026-12-07 鍵盤高度倍數（橫屏 = true）。鍵盤控制器設成讀 NqPrefs.keyScale；單元測試裏預設 1（不編 SharedSettings）
    static var keyScale: (Bool) -> Double = { _ in 1 }
    /// 2026-12-10（用户）：獨立數字行（設定，預設關）。開 = 按鍵區多一行（= 原按鍵區的 1/4，字母頁 4 行 → 5 行，行高不變）。
    /// 鍵盤控制器在 loadView 裏按設定定好（第一幀就是最終高度），之後只在鍵盤將出現 / 關設定面板時按設定改（見 syncNumberRow）
    static var numberRow = false
    /// 2026-12-13（用户）：注音大千排（選了注音，或 zz 臨時注音）不加獨立數字行——設定開着也保持 4 行；其他排法照常。
    /// 鍵盤控制器給 numberRow 賦值只經這裏（lint 守衛）
    static func wantsNumberRow(setting: Bool, zhuyinPad: Bool) -> Bool { setting && !zhuyinPad }
    /// 2026-12-12（用户）：iPhone 竖屏按键区高度 = 系统原生键盘的（NativeGeometry.areaHeight，按屏幕 / 系统；参数 = 行数 4 或 5）。
    /// 键盘控制器在 loadView 前设好（只按屏幕尺寸和系统版本算，绝不读 view.bounds）；nil = 原来的 216（单元测试默认、iPad、横屏不用）
    static var phonePortraitKeys: (Int) -> CGFloat? = { _ in nil }

    static func make(pad: Bool, landscape: Bool, phraseEdit: Bool, settingsExtra: CGFloat) -> KeyboardGeometry {
        // build-42（用户 2026-11-01）：iPad 候選欄 50 → 85（橫豎屏都是），按鍵區不變；候選字 / 按鈕貼候選欄底邊排在下面 50 裏，
        // 表情鍵盤切回後 iPadOS 快捷欄錯壓頂部約 55 時仍露出約 30 一行候選可點（參照百度）。iPhone 不變。
        // build-44（用户 2026-11-01 21:39）：iPhone 候選欄 46 → 52（豎 268 / 橫 212），多出的 6 在編碼條上面；只改這個常數，
        // 高度仍由這裏算、固定 required 約束給系統（build-25 起的機制不動）
        let bar: CGFloat = pad ? 85 : 52
        // 2026-12-07（用户定）：鍵盤高度可調，按鍵區 × 90%～115%，豎橫屏分開（NqPrefs.keyScale）；候選欄不變。
        // 仍是算出來的常數、走 required 約束（build-25 起的機制不變），取整到整點避免小數高度
        // 2026-12-10：獨立數字行開 → 按鍵區 × 5/4（iPhone 豎 216→270、橫 160→200；iPad 豎 270→338、橫 330→413，再乘高度倍數）
        let rowsK: CGFloat = numberRow ? 1.25 : 1
        var base: CGFloat = (pad ? (landscape ? 330 : 270) : (landscape ? 160 : 216)) * rowsK
        if !pad && !landscape, let n = phonePortraitKeys(numberRow ? 5 : 4), n.isFinite, n > 100, n < 400 { base = n }   // 2026-12-12 原生高度（已含數字行）
        let keys: CGFloat = (base * CGFloat(keyScale(landscape))).rounded()
        // build-43（用户 2026-11-01）：iPad 候選字 20 → 25pt，候選行 44 貼底；上面一行（編碼 + 按鈕）佔頂上 41，垂直居中
        let row: CGFloat = pad ? KeyboardGeometry.padCandRow : bar
        return KeyboardGeometry(strip: phraseEdit ? 36 : 0, bar: bar, keys: keys, extra: max(0, settingsExtra), candRow: row)
    }

    /// 在內容容器（高 = total）裏從下往上排：按鍵區貼底，候選欄在它上面，編輯條再上面
    var keysY: CGFloat { total - keys }
    var barY: CGFloat { keysY - bar }
    var stripY: CGFloat { barY - strip }
    /// build-42：候選內容實際佔的高度 = 候選欄底下這一段。build-43：iPad = 候選行 44（編碼移到上面一行），iPhone = 整個候選欄
    static let padCandRow: CGFloat = 44
    var barContent: CGFloat { min(bar, candRow) }
    /// 候選欄頂上那一段 = iPad 上面一行（編碼 + 按鈕，build-43：41），iPhone 0；候選行從 barY + barInset 開始，貼底
    var barInset: CGFloat { bar - barContent }
}

/// 進程級的“上次算出來的鍵盤高度”。同一進程裏 VOICE 每發送一次就新建控制器。
/// build-25：只存 KeyboardGeometry（我們算的常數），不存系統給的大小；新實例的高度永遠按現在的狀態重新算，
/// 緩存只用來在診斷版裏顯示“命中”（和上一個實例算的一樣）。
enum FirstFrame {
    struct Key: Hashable { let pad: Bool; let landscape: Bool }
    struct Entry: Equatable { var width: CGFloat; var height: CGFloat }

    private(set) static var remembered: [Key: KeyboardGeometry] = [:]
    /// 診斷用：最近一次 initialSize 算出的高度和上一個實例記下的一樣
    private(set) static var lastHit = false

    static func isLandscape(screenWidth w: CGFloat, screenHeight h: CGFloat) -> Bool { w > h }

    /// 記下算出來的幾何（只收 KeyboardGeometry；編輯常用語 / 設定面板長高時的臨時高度不記）
    static func remember(_ g: KeyboardGeometry, pad: Bool, landscape: Bool) {
        guard g.isBase, g.total > 0 else { return }
        remembered[Key(pad: pad, landscape: landscape)] = g
    }

    /// 新實例 loadView 時根視圖的大小：寬 = 螢幕寬（系統隨後按 autoresizing 給準確寬度），高 = 現在算出來的要的高度。
    static func initialSize(pad: Bool, landscape: Bool, screenWidth: CGFloat, wanted: KeyboardGeometry) -> Entry {
        lastHit = remembered[Key(pad: pad, landscape: landscape)] == wanted
        return Entry(width: max(1, screenWidth), height: wanted.total)
    }

    /// 內容容器在根視圖裏的 frame（y, 高），高永遠 = 要的高度（算出的常數）：
    ///  · 根視圖 = 要的高度：y = 0（正常情況）；
    ///  · 根視圖比要的矮（新控制器第一幀系統先給預設高度 216，而宿主的鍵盤區已經是上次的 262，根視圖貼在鍵盤區頂邊）
    ///    → 容器貼根視圖**頂邊**、往下伸出根視圖（不裁），候選欄和按鍵就在宿主鍵盤區裏的最終位置（build-24）；
    ///  · 根視圖比要的高（宿主硬給大了）→ 貼底邊，多出來的在最上面、按鍵仍貼底（build-12 的做法）。
    /// 根視圖高度只用來定 y，從不進任何高度（容器、約束、緩存）。
    static func contentFrame(rootHeight: CGFloat, wanted: CGFloat) -> (y: CGFloat, height: CGFloat) {
        (rootHeight > wanted ? rootHeight - wanted : 0, wanted)
    }

    #if NQ_TEST
    static func resetForTest() { remembered = [:]; lastHit = false }
    #endif
}
