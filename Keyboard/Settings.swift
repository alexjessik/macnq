import Foundation
import CoreGraphics
import os          // build-19：诊断版 os_proc_available_memory

/// build-8：高度诊断（设置面板顶部显示），方便对照“想要的高度”和“系统实际给的高度”
enum HeightDiag {
    static var wanted: CGFloat = 0
    static var actual: CGFloat = 0
    static var maxActual: CGFloat = 0
    static var fixes = 0
    /// build-11：系统 / 宿主程序把高度改成不是我们要的数的次数（微信表情包推荐条弹出等）
    static var forced = 0
    /// build-11：校正后高度回到要的数的次数
    static var restored = 0
    /// build-11：系统自己加在根视图上的高度约束（UIView-Encapsulated-Layout-Height）现在的值，0 = 没找到
    static var systemConstraint: CGFloat = 0
    /// build-12：根视图 systemLayoutSizeFitting 量出来的高度（应当 = 要）
    static var fitting: CGFloat = 0
    /// build-12：内容容器实际高度、最高的子视图（高度 + 类名）、根视图上所有高度约束（我/系/自/他 值@优先级）
    static var contentActual: CGFloat = 0
    static var tallest: CGFloat = 0
    static var tallestName = "-"
    static var constraints = "-"
    /// build-12：键盘控制器提供的“现在量一次”，设置面板每秒调用刷新诊断行
    static var measure: (() -> Void)?
    /// build-13：高度已正常，设置面板只显示一行：要 / 实
    static var short: String { "高度 要\(Int(wanted)) 实\(Int(actual))" }
    /// 两行：第一行系统给的高度和校正情况，第二行我们自己视图量出来的值
    static var text: String {
        "高度 要\(Int(wanted)) 实\(Int(actual)) 最大\(Int(maxActual)) 被改\(forced) 校正\(fixes) 恢复\(restored) 系\(Int(systemConstraint))\n"
        + "量\(Int(fitting)) 容\(Int(contentActual)) 子\(Int(tallest))(\(tallestName)) 约束 \(constraints)"
    }

    #if NQ_DIAG
    // build-23 诊断版：每次（重新）出现前后 1.5 秒内根视图高度怎么变（VOICE 发送时一帧上移 / 行距压缩）。
    // 一次出现一行：将出现 高 → 事件+毫秒 高（≠要的高）…；只记高度有变化的排版，最近 4 次。
    private static var appearCur: [String] = []
    private static var appearPast: [String] = []
    private static var appearAt = Date.distantPast
    private static var appearLastH: CGFloat = -1
    static func appearBegin(_ h: CGFloat) {
        appearFlush()
        appearAt = Date(); appearLastH = h
        appearCur = ["将出现 \(Int(h))"]
    }
    static func appearMark(_ what: String, _ h: CGFloat, want: CGFloat) {
        let ms = Int(Date().timeIntervalSince(appearAt) * 1000)
        guard !appearCur.isEmpty, ms <= 1500, appearCur.count < 28 else { return }
        if what == "排版" && abs(h - appearLastH) < 0.5 { return }
        appearLastH = h
        appearCur.append("\(what)+\(ms) \(Int(h))" + (abs(h - want) > 1 ? "≠要\(Int(want))" : ""))
    }
    /// build-24：自由文字（将出现排好后的根视图高 / 容器 y / 键顶，逐帧记录 帧n 根高@根在窗口 y 键顶在窗口 y）
    static func appearNote(_ s: String) {
        let ms = Int(Date().timeIntervalSince(appearAt) * 1000)
        guard !appearCur.isEmpty, ms <= 1500, appearCur.count < 28 else { return }
        appearCur.append("\(s)+\(ms)")
    }
    /// build-24：进程级高度缓存（FirstFrame）现在记着什么；build-25：只记算出来的高度（候选栏+按键），不记系统给的大小
    static var cacheLine: String {
        let c = FirstFrame.remembered
        if c.isEmpty { return "高度缓存：无（本进程还没算过）" }
        return "高度缓存（算出值）：" + c.sorted { ($0.key.pad ? 1 : 0, $0.key.landscape ? 1 : 0) < ($1.key.pad ? 1 : 0, $1.key.landscape ? 1 : 0) }
            .map { "\($0.key.pad ? "iPad" : "iPhone")\($0.key.landscape ? "横" : "竖") \(Int($0.value.bar))+\(Int($0.value.keys))=\(Int($0.value.total))" }
            .joined(separator: " · ") + (c.keys.contains { $0.pad } ? "（build-42：iPad 候选栏 85，候选内容贴底 50；竖 85+270=355）" : "")
    }
    private static func appearFlush() {
        guard !appearCur.isEmpty else { return }
        appearPast.insert(appearCur.joined(separator: " → "), at: 0)
        if appearPast.count > 4 { appearPast.removeLast(appearPast.count - 4) }
        appearCur = []
    }
    static var appearLines: [String] {
        (appearCur.isEmpty ? [] : [appearCur.joined(separator: " → ")]) + appearPast
    }
    /// build-40（iPad）：重新激活高度约束的记录，不限出现后 1.5 秒（打字中系统顶栏换样子也记），最近 16 条：
    /// 「时:分:秒 reassert 根375→要320」「… 结果 根320 正常」
    private static var reassertItems: [String] = []
    static func reassertLog(_ s: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        reassertItems.append(f.string(from: Date()) + " " + s)
        if reassertItems.count > 24 { reassertItems.removeFirst(reassertItems.count - 24) }   // build-42：16 → 24（build-43 去掉试验 J，条数不变）
    }
    static var reassertLines: [String] { reassertItems.isEmpty ? ["（无）"] : reassertItems }
    #endif
}

/// build-7：判断正在运行的键盘是不是“装新版之前就启动的旧进程”。
/// iOS 装了新版本后不一定立刻结束旧的键盘进程，于是还在用旧程序（以前只能重启手机）。
/// 办法：运行中的程序自己的 build 号 和 磁盘上（直接读文件，不用缓存的 Bundle.main.infoDictionary）
/// 键盘扩展 Info.plist 里的 CFBundleVersion 比较，不一样就退出，iOS 下次会用新程序启动键盘。
enum BuildCheck {
    /// GitHub Actions 编译前把下面的占位符换成第几次编译（和 CFBundleVersion 同一个数）。
    /// 本地用 Xcode 编译时保持占位符，这时用“进程启动时读到的版本号”代替。
    static let compiled = "__NQ_BUILD__"

    private static var plistURL: URL { Bundle.main.bundleURL.appendingPathComponent("Info.plist") }

    /// 直接读磁盘上的 Info.plist
    static func diskBuild() -> String? {
        guard let d = try? Data(contentsOf: plistURL),
              let p = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil) as? [String: Any]
        else { return nil }
        return p["CFBundleVersion"] as? String
    }

    /// 进程启动（第一次用到）时磁盘上的版本号
    static let atLaunch: String? = diskBuild()

    /// 这个进程跑的程序是哪个 build
    static var running: String? {
        compiled.hasPrefix("__") ? atLaunch : compiled
    }

    /// build-20：只有确实读到磁盘上的 build 号、而且它是比正在运行的更大的数字时才算旧进程。
    /// build-19 及以前：读不到 / 不一样（含变小、不是数字）/ 文件不在了都会退出——误判一次就是一次冷启动，
    /// 冷启动慢了 iOS 就换下一个键盘，所以宁可漏判（漏判只是旧进程多用一会儿）也不误判。
    static func isStale() -> Bool {
        #if NQ_APPSTORE
        return false                                    // build-26：App Store 版从不判旧进程（见 exitIfStale）
        #else
        _ = atLaunch                                    // 确保启动时的值已经记下
        guard let run = running.flatMap({ Int($0) }),
              let now = diskBuild().flatMap({ Int($0) }) else { return false }
        return now > run
        #endif
    }
}

/// build-18（第 7 点）：“被动清空”诊断。被动清空 = 不是用户自己的操作（按键、选候选、上屏、回车、切换）
/// 却把正在打的编码 / 候选 / 拼音 / 九宫格数字清掉。计数和最近几次原因存在 UserDefaults（进程重启也留着），
/// 关于页显示一行；诊断版（编译条件 NQ_DIAG）另外每次弹提示、关于页列出最近 6 条。
enum PassiveDiag {
    private static let d = UserDefaults.standard
    /// 被动清空次数（含“进程重启时正在打字”）
    static var clears: Int { d.integer(forKey: "nq.diag.clears") }
    /// 本应清空、build-18 起保留下来的次数（宿主刷新导致的重新出现等）
    static var kept: Int { d.integer(forKey: "nq.diag.kept") }
    static var log: [String] { d.stringArray(forKey: "nq.diag.log") ?? [] }
    static var lastReason: String { log.first ?? "—" }

    private static func stamp() -> String {
        let f = DateFormatter(); f.dateFormat = "MM-dd HH:mm:ss"; return f.string(from: Date())
    }
    private static func push(_ s: String) {
        #if !NQ_DIAG
        return              // build-19：正式版不记诊断（关于页也不再显示）；诊断版照旧
        #endif
        var l = log; l.insert("\(stamp()) \(s)", at: 0); if l.count > 30 { l.removeLast(l.count - 30) }
        d.set(l, forKey: "nq.diag.log")
    }
    static func cleared(_ reason: String) {
        #if !NQ_DIAG
        return
        #endif
        d.set(clears + 1, forKey: "nq.diag.clears"); push("清空：" + reason)
        #if NQ_DIAG
        CommitDiag.add("清空：" + reason)       // build-45：上屏流水里也记保留 / 清空原因（KeepRule）
        #endif
    }
    static func keptState(_ reason: String) {
        #if !NQ_DIAG
        return
        #endif
        d.set(kept + 1, forKey: "nq.diag.kept"); push("保留：" + reason)
        #if NQ_DIAG
        CommitDiag.add("保留：" + reason)
        #endif
    }
    static func note(_ s: String) { push(s) }

    /// 每次按键记下时间和“是不是正在打字”。新进程启动时看上一个进程最后一次按键：
    /// 正在打字、而且不到 30 秒就换了新进程 = 键盘进程被重启（旧进程退出 / 被系统结束 / 崩溃），算一次被动清空。
    static func keyPressed(composing: Bool) {
        #if !NQ_DIAG
        return
        #endif
        d.set(Date().timeIntervalSince1970, forKey: "nq.diag.lastKeyAt")
        d.set(composing, forKey: "nq.diag.lastComposing")
        event(composing ? "按键（打字中）" : "按键")
    }
    /// build-20 诊断版：最近一次生命周期 / 按键事件（时间 + 名称），进程重启也留着。
    /// 新进程启动时不论是否在打字都记一条“距上次事件 x 秒（上次：…）”——build-19 只在打字中才记，发送后正好记不到。
    static func event(_ what: String) {
        #if NQ_DIAG
        d.set(Date().timeIntervalSince1970, forKey: "nq.diag.lastEventAt")
        d.set(what, forKey: "nq.diag.lastEvent")
        #endif
    }
    static func processStarted() {
        #if NQ_DIAG
        let lastEv = d.double(forKey: "nq.diag.lastEventAt")
        if lastEv > 0 {
            note(String(format: "进程启动：距上次事件 %.1f 秒（上次：%@）", Date().timeIntervalSince1970 - lastEv,
                        d.string(forKey: "nq.diag.lastEvent") ?? "?"))
        } else {
            note("进程启动：没有上次事件记录")
        }
        event("进程启动")
        #endif
        let last = d.double(forKey: "nq.diag.lastKeyAt")
        let was = d.bool(forKey: "nq.diag.lastComposing")
        let gap = Date().timeIntervalSince1970 - last
        let why = d.string(forKey: "nq.diag.exitReason")
        d.removeObject(forKey: "nq.diag.exitReason")
        var mem = ""
        #if NQ_DIAG
        // build-46：上一个进程最后一次按键时的内存（每键存），本进程第一次进来时记一条（同一进程后建的控制器不再记）
        if !memNoted {
            memNoted = true
            mem = LaunchDiag.lastProcessMemory()
            if !mem.isEmpty { note("进程启动：" + mem); CommitDiag.add("进程启动：" + mem) }
        }
        #endif
        if last > 0, was, gap < 30 {
            cleared(String(format: "键盘进程重启（距上次按键 %.1f 秒%@）", gap, why.map { "，" + $0 } ?? "，原因不明：可能被系统结束") + (mem.isEmpty ? "" : " · " + mem))
        } else if let why { note("进程重启：" + why) }
        d.set(false, forKey: "nq.diag.lastComposing")
    }
    #if NQ_DIAG
    private static var memNoted = false
    #endif
    /// 自己退出前记一下原因（旧进程检测）
    static func willExit(_ why: String) { d.set(why, forKey: "nq.diag.exitReason") }

    static var line: String { "被动清空 \(clears) 次 · 保留 \(kept) 次 · 最近：\(lastReason)" }
}

/// 键盘设置。build-19 起存在 SharedPrefs（SharedSettings.swift：App Group 共享 + 键盘自己一份，取较新的；
/// build-18 及以前存在 UserDefaults.standard 的旧键照常读出）。开关的定义、默认值、分组在 SharedSettings.swift，
/// 主程序的全屏设置页用同一份。默认值和 Windows 版一致。
final class Settings {
    static let shared = Settings()
    typealias Option = NqOption

    /// 版本号，例如“版本 1.0”（build-52 r21d，用户 2026-11-12：不再显示 build 号；以前“版本 1.0.12（build 12）”）。
    /// 名字 buildInfo 不改（Panels.swift 关于一行用它）；build 号仍由 GitHub 编译时写入 CFBundleVersion，只是不给用户看。
    static var buildInfo: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        return "版本 \(v)"
    }
    private var d: SharedPrefs { .shared }

    /// 设置里的开关（定义见 SharedSettings.swift NqOption.all）
    let options: [Option] = NqOption.all

    func isOn(_ o: Option) -> Bool { o.isOn }
    func set(_ o: Option, _ on: Bool) {
        d.set(on, forKey: o.key)
        if o.opt >= 0 { nq_set_opt(o.opt, Self.engineValue(o, on) ? 1 : 0) }
    }

    /// build-19：空格键上屏联想词（默认关；不进 C 引擎）
    var spaceAssoc: Bool { options.first { $0.key == "spaceAssoc" }?.isOn ?? false }
    /// build-54：中文状态字母键显示大写（默认开；不进 C 引擎）
    var zhUpper: Bool { options.first { $0.key == "zhUpper" }?.isOn ?? false }   // 1.0.1：默认关
    var autoCap: Bool { options.first { $0.key == "autoCap" }?.isOn ?? true }          // 用户 2026-11-17
    var apostrophe: Bool { options.first { $0.key == "apostrophe" }?.isOn ?? true }    // 用户 2026-11-17

    /// 2026-12-10：无痕模式 / 密码框（Learn.paused）时智能调频在引擎里一律关（设置里存的值不动）
    static func engineValue(_ o: Option, _ on: Bool) -> Bool { o.key == "autoFreq" && Learn.paused ? false : on }

    func applyToEngine() {
        for o in options where o.opt >= 0 { nq_set_opt(o.opt, Self.engineValue(o, isOn(o)) ? 1 : 0) }
        nq_set_opt(NQ_OPT_ASSOCENTER, 1)
        nq_set_opt(NQ_OPT_TRAD, trad ? 1 : 0)
    }

    /// build-19：键盘每次弹出时重新读设置；变了返回 true。
    /// build-20：比较基准一开始就是 SharedPrefs 创建时的指纹（build-19 是 ""，每个进程第一次弹出一定算“变了”，
    /// 九宫格用户会在 viewDidLoad 之外再派一次后台 nq_t9_prepare）。lazy：Settings 创建时不碰 SharedPrefs。
    /// 键盘没有完全访问时只读自己的设置，这里基本不会变；打开了完全访问时主程序里改过的设置这时生效。
    private lazy var lastPrint: String = d.initialFingerprint
    @discardableResult func reloadShared() -> Bool {
        let old = lastPrint
        d.reload()
        IdleCharsStore.reload()         // build-26：默认候选字（打开了完全访问时主程序里改过的这时生效）
        PadBandStore.reload()           // build-44：iPad 上排快捷键（同上）
        let fp = d.fingerprint
        guard fp != old else { return false }
        lastPrint = fp
        if nq_ready() != 0 { applyToEngine() }
        return true
    }

    /// 界面风格：0 经典（跟随系统深浅色）1 可爱粉色 2 海洋蓝 3 自定义（build-8）；4 彩虹 5 极光幻彩（2026-12-13）
    var skin: Int {
        get { NqPrefs.skin }
        set { NqPrefs.skin = newValue }
    }

    /// 自定义配色选的颜色（色相、饱和度、亮度，0～1）
    var customColor: (h: CGFloat, s: CGFloat, b: CGFloat) {
        get {
            guard d.object(forKey: "customH") != nil else { return (0.53, 0.45, 0.90) }
            return (CGFloat(d.double(forKey: "customH")), CGFloat(d.double(forKey: "customS")), CGFloat(d.double(forKey: "customB")))
        }
        set {
            d.set(Double(newValue.h), forKey: "customH")
            d.set(Double(newValue.s), forKey: "customS")
            d.set(Double(newValue.b), forKey: "customB")
        }
    }

    /// 按键声音（需要在 iPhone 设置 → 声音与触感 → 键盘反馈 里打开“声音”）
    var clicks: Bool {
        get { NqPrefs.clicks }
        set { NqPrefs.clicks = newValue }
    }

    /// 2026-12-10：震动反馈 0 关 / 1 轻 / 2 中 / 3 重
    var haptic: Int {
        get { NqPrefs.haptic }
        set { NqPrefs.haptic = newValue }
    }

    /// 输出繁体字
    var trad: Bool {
        get { d.bool(forKey: "trad") }
        set { d.set(newValue, forKey: "trad"); nq_set_opt(NQ_OPT_TRAD, newValue ? 1 : 0) }
    }

    /// build-15：中文键盘布局 false = 26 键（默认） true = 九宫格
    var t9: Bool {
        get { NqPrefs.t9 }
        set { NqPrefs.t9 = newValue }
    }

    /// 上次用的是中文还是英文（只存键盘自己这里）
    var chinese: Bool {
        get { UserDefaults.standard.object(forKey: "chinese") == nil ? true : UserDefaults.standard.bool(forKey: "chinese") }
        set { UserDefaults.standard.set(newValue, forKey: "chinese") }
    }
}

#if NQ_DIAG

/// build-19 诊断版：记录键盘进程的启动耗时和内存。只在诊断版（编译条件 NQ_DIAG）里编译，正式版没有这段。
/// build-21：改为按“控制器实例”记录。build-20 的进程行只记第一个控制器的 init / loadView / 将出现，
///   “→载入”却记最后一次 viewDidLoad，于是“系统新建控制器 → 没出现就丢掉 → 用户 4～13 秒后切回来又建一个”
///   被读成了“启动 7 秒”（误读）。现在每个 KeyboardViewController 实例单独一行：
///   建于进程+X ms，之后 init / loadView / viewDidLoad / 将出现 / 出现 / 将消失 都从这个实例创建时算（毫秒），
///   带 keyboardType / returnKeyType / secureTextEntry（nil 写 nil）；deinit 时没出现过 → 标「建好但未出现就被释放」。
///   进程被系统直接结束时 deinit 不会跑，那一行就停在“未出现（未见释放）”。
///   每进程另有一行：构造（Core constructor）/ 设置（SharedPrefs）/ 本进程实例数 / 内存。都存 UserDefaults，关于页显示。
enum LaunchDiag {
    private static let d = UserDefaults.standard
    static var processStart: Double = {
        var kp = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &kp, &size, nil, 0) == 0 else { return Date().timeIntervalSince1970 }
        let t = kp.kp_proc.p_un.__p_starttime
        return Double(t.tv_sec) + Double(t.tv_usec) / 1e6
    }()
    static var peakMB: Double = 0
    static var warnings = 0
    static var appears = 0
    static var instances = 0
    static var fullAccess: Bool?
    /// build-47：存活控制器（init +1、deinit −1）/ 带界面的 / 最多同时 / 释放·重建次数（纯计数在 KeepRule.swift InstanceTally）
    static var tally = InstanceTally()
    static var tallyText: String {
        "存活控制器 \(tally.alive) 个（带界面 \(tally.withUI)，最多同时 \(tally.peak)）· 释放界面 \(tally.releases) 次 · 重建 \(tally.rebuilds) 次"
    }
    /// build-47：界面释放记录（最近 16 条，新的在上；存 nq.diag.uiRelease，同时进上屏流水）
    private static let uiKey = "nq.diag.uiRelease"
    static func uiLog(_ s: String) {
        var l = d.stringArray(forKey: uiKey) ?? []
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"
        l.insert(f.string(from: Date()) + " " + s, at: 0)
        if l.count > 16 { l.removeLast(l.count - 16) }
        d.set(l, forKey: uiKey)
        CommitDiag.add(s)
    }
    static var uiLines: [String] { (d.stringArray(forKey: uiKey) ?? []).isEmpty ? ["（无）"] : (d.stringArray(forKey: uiKey) ?? []) }
    private static var token: String { "\(getpid())-\(Int(processStart))" }

    static func now() -> Double { Date().timeIntervalSince1970 }
    private static func ms(_ t: Double) -> String { t > 0 ? String(format: "%.0f", (t - processStart) * 1000) : "—" }
    static func stamp(_ t: Double) -> String {
        let f = DateFormatter(); f.dateFormat = "MM-dd HH:mm:ss"; return f.string(from: Date(timeIntervalSince1970: t))
    }

    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }
    static func availableMB() -> Double {
        Double(os_proc_available_memory()) / 1_048_576
    }
    @discardableResult static func sample() -> Double {
        let m = footprintMB(); if m > peakMB { peakMB = m }; return m
    }
    /// build-46：每次按键存一次当前内存 / 本进程峰值 / 离上限还剩（进程被系统结束时 deinit、将消失都不会跑，只能每键存）
    private static let memKey = "nq.diag.lastMem"
    static func keyMemory() {
        let m = sample()
        d.set([m, peakMB, availableMB(), Double(getpid()), Double(tally.alive), Double(tally.withUI)], forKey: memKey)   // build-47：加存活 / 带界面控制器数
    }
    /// 新进程启动时：上一个进程最后存的内存（存的是本进程自己的就不算）→「上一进程最后内存 x MB / 峰值 y MB / 离上限还剩 z MB」
    static func lastProcessMemory() -> String {
        guard let a = d.array(forKey: memKey) as? [Double], a.count >= 4, Int32(a[3]) != getpid() else { return "" }
        let alive = a.count >= 6 ? String(format: " / 存活控制器 %.0f 个（带界面 %.0f）", a[4], a[5]) : ""     // build-47
        return String(format: "上一进程最后内存 %.1f MB / 峰值 %.1f MB / 离上限还剩 %.0f MB", a[0], a[1], a[2]) + alive
    }

    /// 输入框属性（textDocumentProxy 的可选属性读不到时为 nil）
    struct Traits {
        var keyboardType: Int?; var returnKeyType: Int?; var secure: Bool?
        var text: String {
            "类型\(keyboardType.map(String.init) ?? "nil") 回车\(returnKeyType.map(String.init) ?? "nil") 密码\(secure.map { $0 ? "是" : "否" } ?? "nil")"
        }
    }

    /// 一个 KeyboardViewController 实例的记录。控制器第一个存储属性就是它（比 init 函数体更早）。
    final class Instance {
        let seq: Int
        let created: Double
        private var initEnd = 0.0, loadViewAt = 0.0, loadBegin = 0.0, loadEnd = 0.0
        private var willAppearAt = 0.0, didAppearAt = 0.0, willDisappearAt = 0.0
        private var willAppearN = 0, didAppearN = 0, willDisappearN = 0
        private var traits = Traits()
        private var released = false
        /// build-47：现在带不带界面（viewDidLoad / 重建 = 带；释放界面 = 不带）
        private var hasUI = false
        /// build-24：几何记录（缓存 = loadView 用的大小及是否命中缓存；将出现 / 首帧 / 出现 = 根视图高 + 按键区顶边在根视图里的 y）
        private var geo: [(String, String)] = []
        func geom(_ name: String, _ value: String) {
            if let i = geo.firstIndex(where: { $0.0 == name }) { geo[i].1 = value } else { geo.append((name, value)) }
            write()
        }
        private var key: String { "\(LaunchDiag.token)#\(seq)" }

        init() {
            _ = LaunchDiag.processStart
            LaunchDiag.tally.controllerCreated()     // build-47
            LaunchDiag.instances += 1
            seq = LaunchDiag.instances
            created = LaunchDiag.now()
        }
        private func rel(_ t: Double) -> String { t > 0 ? String(format: "%.0f", (t - created) * 1000) : "—" }
        func initEnded() { if initEnd == 0 { initEnd = LaunchDiag.now() } }
        func loadView() { if loadViewAt == 0 { loadViewAt = LaunchDiag.now() } }
        func loadBegan() { if loadBegin == 0 { loadBegin = LaunchDiag.now() }; LaunchDiag.sample() }
        func loadEnded(_ t: Traits, fullAccess fa: Bool) {
            if loadEnd == 0 { loadEnd = LaunchDiag.now() }
            traits = t; LaunchDiag.fullAccess = fa; LaunchDiag.sample()
            write(); LaunchDiag.writeProcessLine()
        }
        func willAppear(_ t: Traits) {
            willAppearN += 1; if willAppearAt == 0 { willAppearAt = LaunchDiag.now() }
            traits = t; write()
        }
        func didAppear(_ t: Traits) {
            didAppearN += 1; if didAppearAt == 0 { didAppearAt = LaunchDiag.now() }
            traits = t; LaunchDiag.appeared(seq: seq, t); write(); LaunchDiag.writeProcessLine()
        }
        func willDisappear(_ t: Traits) {
            willDisappearN += 1; willDisappearAt = LaunchDiag.now()
            traits = t; write()
        }
        func deinitCalled() {
            released = true
            LaunchDiag.tally.controllerFreed(hadUI: hasUI)      // build-47
            LaunchDiag.uiLog("控制器释放 实例#\(seq)\(hasUI ? "（带着界面）" : "") · " + LaunchDiag.tallyText + String(format: " · 内存 %.1fMB", LaunchDiag.sample()))
            write(); LaunchDiag.writeProcessLine()
        }
        // build-47：界面建 / 放 / 重建
        func uiBuilt() {
            guard !hasUI else { return }
            hasUI = true; LaunchDiag.tally.uiBuilt()
        }
        func uiReleased(_ why: String, memBefore: Double) {
            if hasUI { hasUI = false; LaunchDiag.tally.uiReleased() }
            let after = LaunchDiag.sample()
            let s = seq
            LaunchDiag.uiLog(String(format: "释放界面 实例#%ld（%@）：内存 %.1f → %.1fMB · ", s, why, memBefore, after) + LaunchDiag.tallyText)
            // 释放后 1 秒再量一次（视图的图层 / 后备存储可能稍后才还），只记诊断，不碰界面
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                let later = LaunchDiag.sample()
                LaunchDiag.uiLog(String(format: "释放界面 实例#%ld 1 秒后：内存 %.1fMB（比释放前 %+.1fMB）", s, later, later - memBefore))
            }
            write(); LaunchDiag.writeProcessLine()
        }
        func uiRebuilt(_ why: String, memBefore: Double, ms: Double) {
            if !hasUI { hasUI = true; LaunchDiag.tally.uiRebuilt() }
            LaunchDiag.uiLog(String(format: "重建界面 实例#%ld（%@）：内存 %.1f → %.1fMB · 用 %.1f ms · ", seq, why, memBefore, LaunchDiag.sample(), ms) + LaunchDiag.tallyText)
            write(); LaunchDiag.writeProcessLine()
        }

        private func write() {
            let state: String
            if didAppearN > 0 { state = released ? "已出现，已释放" : "已出现" }
            else { state = released ? "⚠️建好但未出现就被释放" : "未出现（未见释放）" }
            let line = "\(LaunchDiag.stamp(created)) 实例#\(seq) 建于进程+\(LaunchDiag.ms(created))ms：\(state)"
                + " · init→+\(rel(initEnd)) · loadView+\(rel(loadViewAt)) · 载入+\(rel(loadBegin))→+\(rel(loadEnd))"
                + " · 将出现+\(rel(willAppearAt))(×\(willAppearN)) · 出现+\(rel(didAppearAt))(×\(didAppearN))"
                + " · 将消失+\(rel(willDisappearAt))(×\(willDisappearN)) · " + traits.text
                + (geo.isEmpty ? "" : " · 高：" + geo.map { "\($0.0) \($0.1)" }.joined(separator: "，"))
            var l = LaunchDiag.d.stringArray(forKey: "nq.diag.inst") ?? []
            let tag = key + "\t"
            if let i = l.firstIndex(where: { $0.hasPrefix(tag) }) { l[i] = tag + line } else { l.insert(tag + line, at: 0) }
            if l.count > 8 { l.removeLast(l.count - 8) }
            LaunchDiag.d.set(l, forKey: "nq.diag.inst")
        }
    }

    /// 每次出现都记输入框属性（单独 8 条）
    fileprivate static func appeared(seq: Int, _ t: Traits) {
        appears += 1
        var a = d.stringArray(forKey: "nq.diag.appear") ?? []
        a.insert("\(stamp(now())) 出现 实例#\(seq) \(t.text) 本进程第\(appears)次", at: 0); if a.count > 8 { a.removeLast(a.count - 8) }
        d.set(a, forKey: "nq.diag.appear")
    }
    /// 每进程一行（同一进程再写时替换自己那行）
    fileprivate static func writeProcessLine() {
        let ctor = nq_image_load_time()
        let sp = SharedPrefs.initAt > 0 ? "+\(ms(SharedPrefs.initAt))（用\(String(format: "%.0f", SharedPrefs.initMs))）" : "未用"
        let line = "\(stamp(processStart)) 进程启动 · 构造+\(ms(ctor)) · 设置\(sp) · 控制器实例 \(instances) 个 · 出现 \(appears) 次"
            + " · 完全访问 \(fullAccess.map { $0 ? "是" : "否" } ?? "?")" + " · " + tallyText
            + String(format: " · 内存 %.1fMB 峰 %.1fMB 余 %.0fMB", footprintMB(), peakMB, availableMB())
        var l = d.stringArray(forKey: "nq.diag.launch") ?? []
        if d.string(forKey: "nq.diag.launchToken") == token, !l.isEmpty { l[0] = line } else { l.insert(line, at: 0) }
        if l.count > 8 { l.removeLast(l.count - 8) }
        d.set(l, forKey: "nq.diag.launch")
        d.set(token, forKey: "nq.diag.launchToken")
    }
    static func memoryWarning() { warnings += 1; sample(); PassiveDiag.note(String(format: "内存警告（%.1fMB）", peakMB)) }
    static var lines: [String] { d.stringArray(forKey: "nq.diag.launch") ?? [] }
    static var appearLines: [String] { d.stringArray(forKey: "nq.diag.appear") ?? [] }
    /// 最近 8 个控制器实例（去掉内部用的键）
    static var instanceLines: [String] {
        (d.stringArray(forKey: "nq.diag.inst") ?? []).map { s in s.firstIndex(of: "\t").map { String(s[s.index(after: $0)...]) } ?? s }
    }
    static var line: String {
        String(format: "本进程：控制器实例 %ld 个 · 出现 %ld 次 · 内存 %.1fMB（峰 %.1fMB，离上限还剩 %.0fMB）· 内存警告 %ld",
               instances, appears, sample(), peakMB, availableMB(), warnings) + " · " + tallyText     // build-47
    }
}
#endif

#if NQ_DIAG
/// build-45 诊断版：上屏流水（用户 2026-11-03：iPhone 微信搜索框偶发“一跳”——打 lq 空格，“罗”没显示，再打 lq 空格出现“罗罗”，
/// 第一个像被扣住，下次一起出现）。每次按键 / 上屏 / 宿主文字事件 / 出现消失 / 保留·清空原因记一条，最近 40 条，关于页显示（新的在上）。
/// 上屏一条 = 上屏文字、当时编码、insertText 前与刚 insertText 后的光标前文字（最后约 6 个字）；下一轮主循环再读一次（+1轮）。
/// 判断：insertText 后光标前文字已有“罗” = 我们已交给宿主，宿主没画出来（显示滞后）；没有 = 宿主没收下。
/// build-45 只在将消失时存一次 UserDefaults；build-46 起每加一条就存（每次按键、上屏后都存），进程被系统结束时最后几条也留得下。正式版没有这段。
enum CommitDiag {
    private static let key = "nq.diag.commitFlow"
    private static var items: [String] = UserDefaults.standard.stringArray(forKey: key) ?? []
    private static let fmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"; return f }()
    /// 按键前的编码（上屏时编码多半已清空，记按这个键之前是什么编码）
    static var codeBeforeKey = ""
    /// 光标前文字的最后约 6 个字，换行写成 ⏎，nil 写 nil
    static func tail(_ s: String?) -> String {
        guard let s else { return "nil" }
        return String(s.suffix(6)).replacingOccurrences(of: "\n", with: "⏎")
    }
    static func add(_ s: String) {
        items.insert(fmt.string(from: Date()) + " " + s, at: 0)
        if items.count > 40 { items.removeLast(items.count - 40) }
        save()                          // build-46：每条都存（键盘自己的 UserDefaults.standard，不 synchronize）
    }
    static func save() { UserDefaults.standard.set(items, forKey: key) }
    static var lines: [String] { items.isEmpty ? ["（无）"] : items }
}
#endif
