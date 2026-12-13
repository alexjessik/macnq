import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif   // Linux（tests-linux.yml）：CGFloat / CGRect 在 Foundation 里

/// build-24：新控制器的第一帧就是最终高度、最终布局。
///
/// 真机证据（build-23 诊断版，2026-10-22）：VOICE 每发送一次，宿主就把旧 KeyboardViewController 收起并释放、
/// 在同一进程里新建一个（实例#2/#3/#4 建于进程 +5201 / +10596 / +17980 ms，各自 init→loadView+5→载入→将出现+50～60→出现+56～67）。
/// 录屏重新出现那一帧整排键（连候选栏）上移约 46pt、下面空一截，下一帧恢复；其它 App 不重建控制器所以不跳。
/// 46pt = 262（我们的高度：候选栏 46 + 按键 216）− 216（系统给新键盘根视图的默认高度）。
/// 旧写法：loadView 建的根视图 frame 是 .zero，高度约束到 viewDidLoad 才建；内容容器高 262、用 Auto Layout 贴根视图底边。
/// 新控制器第一帧根视图还是系统默认的 216，而宿主的键盘区已经是上一个实例的 262（根视图贴在它顶边）——
/// 容器贴底就整体伸出根视图上沿 46pt（候选栏盖住输入框）、键盘区下面空 46pt；下一帧约束生效根视图变 262，恢复。
///
/// 这里放纯计算（不依赖 UIKit，方便单元测试 tools/test/firstframe）：
///  ① 各部分高度（候选栏 / 按键区 / 常用语编辑条 / 设置面板长高）只由 设备 / 横竖屏 / 状态 决定；
///  ② 进程级缓存：build-25 起只存我们自己算出来的 KeyboardGeometry（按 iPad / 横竖屏分开记），**从不存系统给的 view.bounds**；
///  ③ 内容容器的 frame：只用常数算（见 contentFrame），根视图被系统临时给矮了（默认 216）时也画在最终位置。
/// build-25（用户真机报 build-24“候选框高度不断推高”，和 build-11 同一类回归）：
///  build-12 定下的原则是“高度只由常数算、绝不把系统给的 view.bounds 回灌回来”。build-24 违反了两处：
///   · 缓存 record(width:height:) 收的是 view.bounds（KeyboardViewController.swift build-24 :412、:608 recordGeometry），
///     宽、高都来自系统给的大小——系统给多少就可能记多少；
///   · 内容容器改成手动 frame 时，把 build-12～23 容器上那条“顶边贴根视图 @999 + 高 = 要的 required + 贴底”的约束链一起删了，
///     根视图除了我们那条 required 高度约束之外再没有任何“要的高度”来源；那条约束一旦在和系统
///     UIView-Encapsulated-Layout-Height 的冲突里被系统打断，根视图的高度就只剩 autoresizing 按“当前 frame”生成的约束
///     ——等于用系统上一次给的大小当下一次的起点，宿主（微信表情推荐条那类）每次加一点就越叠越高（推断，真机待诊断确认）。
///  build-25：
///   · KeyboardGeometry 只能用 make(设备, 横竖屏, 状态) 得到（init 私有、字段只读），缓存只收 KeyboardGeometry，
///     类型上就不可能把 bounds / frame 写进缓存（lint + 单元测试守着）；
///   · loadView 的根视图大小 = 屏幕宽 × 算出的高度，高度约束 / 容器高度同一个算出值；
///   · 恢复 build-12 的“第二条腿”：一个看不见的 UILayoutGuide（高 = 要 required、贴根视图底 required、顶 999），
///     只给根视图提供“要的高度”，不摆任何内容，所以不会带回 build-23 那一帧伸出上沿 46pt。
struct KeyboardGeometry: Equatable {
    let strip: CGFloat          // 常用语编辑条（编辑常用语时 36，否则 0）
    let bar: CGFloat            // 候选栏（一直显示：iPhone 52（build-44，原 46）/ iPad 85——build-42 由 50 加高；build-43 iPad 候选行 44 贴底，上面一行 41）
    let keys: CGFloat           // 按键区
    let extra: CGFloat          // 设置面板跟手长高的部分
    /// build-43：候选栏里候选行（贴底）的高度：iPad 44（候选字 25pt）、iPhone = 整个候选栏 52（build-44）
    let candRow: CGFloat
    var total: CGFloat { strip + bar + keys + extra }
    /// 候选栏是不是显示（念青五笔候选栏一直占位：没打字时显示常用字 /「青」，不会先藏后显）
    var barShown: Bool { bar > 0 }
    /// 平时的状态（没编辑常用语、设置面板没拉高）——只有这种才进缓存
    var isBase: Bool { strip == 0 && extra == 0 }

    /// build-25：私有。KeyboardGeometry 只能由 make 按 设备 / 横竖屏 / 状态 算出来，不能拿任何量出来的大小拼一个
    private init(strip: CGFloat, bar: CGFloat, keys: CGFloat, extra: CGFloat, candRow: CGFloat) {
        self.strip = strip; self.bar = bar; self.keys = keys; self.extra = extra; self.candRow = candRow
    }

    /// 2026-12-07 键盘高度倍数（横屏 = true）。键盘控制器设成读 NqPrefs.keyScale；单元测试里默认 1（不编 SharedSettings）
    static var keyScale: (Bool) -> Double = { _ in 1 }
    /// 2026-12-10（用户）：独立数字行（设置，默认关）。开 = 按键区多一行（= 原按键区的 1/4，字母页 4 行 → 5 行，行高不变）。
    /// 键盘控制器在 loadView 里按设置定好（第一帧就是最终高度），之后只在键盘将出现 / 关设置面板时按设置改（见 syncNumberRow）
    static var numberRow = false
    /// 2026-12-12（用户）：iPhone 竖屏按键区高度 = 系统原生键盘的（NativeGeometry.areaHeight，按屏幕 / 系统；参数 = 行数 4 或 5）。
    /// 键盘控制器在 loadView 前设好（只按屏幕尺寸和系统版本算，绝不读 view.bounds）；nil = 原来的 216（单元测试默认、iPad、横屏不用）
    static var phonePortraitKeys: (Int) -> CGFloat? = { _ in nil }

    static func make(pad: Bool, landscape: Bool, phraseEdit: Bool, settingsExtra: CGFloat) -> KeyboardGeometry {
        // build-42（用户 2026-11-01）：iPad 候选栏 50 → 85（横竖屏都是），按键区不变；候选字 / 按钮贴候选栏底边排在下面 50 里，
        // 表情键盘切回后 iPadOS 快捷栏错压顶部约 55 时仍露出约 30 一行候选可点（参照百度）。iPhone 不变。
        // build-44（用户 2026-11-01 21:39）：iPhone 候选栏 46 → 52（竖 268 / 横 212），多出的 6 在编码条上面；只改这个常数，
        // 高度仍由这里算、固定 required 约束给系统（build-25 起的机制不动）
        let bar: CGFloat = pad ? 85 : 52
        // 2026-12-07（用户定）：键盘高度可调，按键区 × 90%～115%，竖横屏分开（NqPrefs.keyScale）；候选栏不变。
        // 仍是算出来的常数、走 required 约束（build-25 起的机制不变），取整到整点避免小数高度
        // 2026-12-10：独立数字行开 → 按键区 × 5/4（iPhone 竖 216→270、横 160→200；iPad 竖 270→338、横 330→413，再乘高度倍数）
        let rowsK: CGFloat = numberRow ? 1.25 : 1
        var base: CGFloat = (pad ? (landscape ? 330 : 270) : (landscape ? 160 : 216)) * rowsK
        if !pad && !landscape, let n = phonePortraitKeys(numberRow ? 5 : 4), n.isFinite, n > 100, n < 400 { base = n }   // 2026-12-12 原生高度（已含数字行）
        let keys: CGFloat = (base * CGFloat(keyScale(landscape))).rounded()
        // build-43（用户 2026-11-01）：iPad 候选字 20 → 25pt，候选行 44 贴底；上面一行（编码 + 按钮）占顶上 41，垂直居中
        let row: CGFloat = pad ? KeyboardGeometry.padCandRow : bar
        return KeyboardGeometry(strip: phraseEdit ? 36 : 0, bar: bar, keys: keys, extra: max(0, settingsExtra), candRow: row)
    }

    /// 在内容容器（高 = total）里从下往上排：按键区贴底，候选栏在它上面，编辑条再上面
    var keysY: CGFloat { total - keys }
    var barY: CGFloat { keysY - bar }
    var stripY: CGFloat { barY - strip }
    /// build-42：候选内容实际占的高度 = 候选栏底下这一段。build-43：iPad = 候选行 44（编码移到上面一行），iPhone = 整个候选栏
    static let padCandRow: CGFloat = 44
    var barContent: CGFloat { min(bar, candRow) }
    /// 候选栏顶上那一段 = iPad 上面一行（编码 + 按钮，build-43：41），iPhone 0；候选行从 barY + barInset 开始，贴底
    var barInset: CGFloat { bar - barContent }
}

/// 进程级的“上次算出来的键盘高度”。同一进程里 VOICE 每发送一次就新建控制器。
/// build-25：只存 KeyboardGeometry（我们算的常数），不存系统给的大小；新实例的高度永远按现在的状态重新算，
/// 缓存只用来在诊断版里显示“命中”（和上一个实例算的一样）。
enum FirstFrame {
    struct Key: Hashable { let pad: Bool; let landscape: Bool }
    struct Entry: Equatable { var width: CGFloat; var height: CGFloat }

    private(set) static var remembered: [Key: KeyboardGeometry] = [:]
    /// 诊断用：最近一次 initialSize 算出的高度和上一个实例记下的一样
    private(set) static var lastHit = false

    static func isLandscape(screenWidth w: CGFloat, screenHeight h: CGFloat) -> Bool { w > h }

    /// 记下算出来的几何（只收 KeyboardGeometry；编辑常用语 / 设置面板长高时的临时高度不记）
    static func remember(_ g: KeyboardGeometry, pad: Bool, landscape: Bool) {
        guard g.isBase, g.total > 0 else { return }
        remembered[Key(pad: pad, landscape: landscape)] = g
    }

    /// 新实例 loadView 时根视图的大小：宽 = 屏幕宽（系统随后按 autoresizing 给准确宽度），高 = 现在算出来的要的高度。
    static func initialSize(pad: Bool, landscape: Bool, screenWidth: CGFloat, wanted: KeyboardGeometry) -> Entry {
        lastHit = remembered[Key(pad: pad, landscape: landscape)] == wanted
        return Entry(width: max(1, screenWidth), height: wanted.total)
    }

    /// 内容容器在根视图里的 frame（y, 高），高永远 = 要的高度（算出的常数）：
    ///  · 根视图 = 要的高度：y = 0（正常情况）；
    ///  · 根视图比要的矮（新控制器第一帧系统先给默认高度 216，而宿主的键盘区已经是上次的 262，根视图贴在键盘区顶边）
    ///    → 容器贴根视图**顶边**、往下伸出根视图（不裁），候选栏和按键就在宿主键盘区里的最终位置（build-24）；
    ///  · 根视图比要的高（宿主硬给大了）→ 贴底边，多出来的在最上面、按键仍贴底（build-12 的做法）。
    /// 根视图高度只用来定 y，从不进任何高度（容器、约束、缓存）。
    static func contentFrame(rootHeight: CGFloat, wanted: CGFloat) -> (y: CGFloat, height: CGFloat) {
        (rootHeight > wanted ? rootHeight - wanted : 0, wanted)
    }

    #if NQ_TEST
    static func resetForTest() { remembered = [:]; lastHit = false }
    #endif
}
