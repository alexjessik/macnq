import Foundation
import os
#if canImport(Darwin)
import Darwin
#endif

/// 2026-12-06 键盘启动 / 出现记录（正式版、TestFlight 版都有；用户看不到，不影响打字）。
///
/// 为什么要它：Reddit 搜索框「我们的键盘是第一个键盘、随搜索框冷启动」时宿主卡住（念青五笔、念青倉頡都会），
/// 模拟器复现不了，build-19 起的 NQ_DIAG 诊断版又只能侧载、TestFlight 拿不到。这里在所有版本里记一份很小的时间线：
///   进程启动 → init → loadView → viewDidLoad 开始 / 结束 → 将出现 开始 / 结束 → 出现 → 已稳定 → 将消失 → 已消失，
///   每一步带「进程启动后多少毫秒、内存占用（phys_footprint）、离系统上限还剩多少」，外加：
///   · 出现过程中根视图高度每次变化（系统给的高 / 我们要的高 / 宽 / 在不在窗口上）；
///   · 高度校正（摘装约束）每一次、以及「出现过程中想校正、按规则没做」；
///   · 主线程卡顿：出现前后 8 秒内后台每 0.25 秒问一次主线程，超过 0.4 秒没回应就记一条「主线程卡 x ms」；
///   · 释放 / 重建界面、内存警告、控制器释放。
/// 不记任何打的字、输入框内容、剪贴板。
///
/// 存放：开了「完全访问」时写 App Group 容器里的 nq_startlog.txt（主程序「键盘启动记录」页可看、可复制、可分享）；
/// 没开完全访问时键盘碰不到共享容器，只写键盘自己的 Caches（主程序看不到，页面上会提示要先开完全访问）。
/// 写文件全在后台串行队列；主线程只往内存数组里加一行（加锁），不碰文件、不碰 App Group。
/// 文件超过 96KB 时只留后 48KB。进程被系统结束时，最后一条停在哪一步就说明死在哪一步。
enum StartupLog {
    static let fileName = "nq_startlog.txt"
    private static let maxBytes = 96 * 1024
    private static let keepBytes = 48 * 1024
    private static let queue = DispatchQueue(label: "nq.startlog", qos: .utility)
    private static let lock = NSLock()
    private static var pending: [String] = []
    private static var flushScheduled = false
    /// 键盘里由控制器在 viewDidLoad 设（= hasFullAccess）；主程序恒为 true
    static var groupAllowed: Bool = !(Bundle.main.bundleIdentifier ?? "").hasSuffix(".keyboard") {
        didSet { decided = true }
    }
    /// 键盘里 viewDidLoad 定下 groupAllowed 之前先不写文件（最多等 3 秒，之后写本进程 Caches）
    private static var decided = !(Bundle.main.bundleIdentifier ?? "").hasSuffix(".keyboard")
    private static var started = false
    private static var firstFlushed = false
    private static var seqCounter = 0
    /// 本进程里第几个键盘控制器（记录里写「实例#n」）
    static func latestSeq() -> Int { lock.lock(); let n = seqCounter; lock.unlock(); return n }
    static func nextSeq() -> Int { lock.lock(); seqCounter += 1; let n = seqCounter; lock.unlock(); return n }

    /// 进程启动时刻（Unix 秒）
    static let processStart: Double = {
        var kp = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &kp, &size, nil, 0) == 0 else { return Date().timeIntervalSince1970 }
        let t = kp.kp_proc.p_un.__p_starttime
        return Double(t.tv_sec) + Double(t.tv_usec) / 1e6
    }()

    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }
    static func availableMB() -> Double { Double(os_proc_available_memory()) / 1_048_576 }

    private static let timeFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "MM-dd HH:mm:ss.SSS"; return f
    }()

    /// 记一条（任何线程都可调用；主线程上只是加锁追加内存数组）
    static func mark(_ what: String) {
        #if NQ_APPSTORE
        return          // 2026-12-07（用户）：商店版 / TF 不写启动记录
        #endif
        let now = Date()
        let ms = (now.timeIntervalSince1970 - processStart) * 1000
        var line = String(format: "+%.0fms %.1fMB 余%.0fMB ", ms, footprintMB(), availableMB()) + what
        lock.lock()
        if !started {
            started = true
            let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "?"
            let ver = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "?"
            let os = ProcessInfo.processInfo.operatingSystemVersion
            var mach = utsname(); uname(&mach)
            let model = withUnsafePointer(to: &mach.machine) { $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) } }
            pending.append("==== \(timeFmt.string(from: Date(timeIntervalSince1970: processStart))) 进程 \(getpid()) 启动 · \(ver)(\(build)) · iOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion) · \(model)")
        }
        line = timeFmt.string(from: now) + " " + line
        pending.append(line)
        let first = pending.count <= 2 && !firstFlushed
        if first { firstFlushed = true }
        let schedule = !flushScheduled && !first
        if schedule { flushScheduled = true }
        lock.unlock()
        // build-88：进程的第一条（启动头 + 第一行）当场同步写，进程启动后几十毫秒就被系统结束也留得下
        if first { flush(); return }
        if schedule { queue.asyncAfter(deadline: .now() + 0.05) { flush() } }
    }

    /// 后台：把内存里的行写进文件
    /// build-82：不再等 viewDidLoad 定 groupAllowed。Reddit 搜索框冷启动时控制器 init 了却一直没 loadView / viewDidLoad，
    /// 以前等 3 秒后写进键盘自己的 Caches，主程序看不到 = 「没有记录」。现在：还没定下时先试写共享容器，写不进（没开完全访问）再写 Caches。
    private static func flush() {
        lock.lock()
        let lines = pending
        pending = []
        flushScheduled = false
        let group = groupAllowed
        let known = decided
        lock.unlock()
        guard !lines.isEmpty else { return }
        let data = Data((lines.joined(separator: "\n") + "\n").utf8)
        if (group || !known), let url = fileURL(group: true), append(data, to: url) { return }
        if let url = fileURL(group: false) { _ = append(data, to: url) }
    }
    @discardableResult
    private static func append(_ data: Data, to url: URL) -> Bool {
        if let h = try? FileHandle(forWritingTo: url) {
            let size = h.seekToEndOfFile()
            h.write(data)
            h.closeFile()
            if Int(size) + data.count > maxBytes, let all = try? Data(contentsOf: url) {
                try? all.suffix(keepBytes).write(to: url, options: .atomic)
            }
            return true
        }
        return FileManager.default.createFile(atPath: url.path, contents: data)
    }

    /// 日志文件位置：允许用 App Group 时在共享容器（主程序能读），否则在本进程 Caches
    static func fileURL(group: Bool) -> URL? {
        if group, let c = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: PunctKeyStore.groupID) {
            return c.appendingPathComponent(fileName)
        }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent(fileName)
    }

    // MARK: 主线程卡顿探测（只在出现前后 8 秒内开）
    private static var watchUntil: Double = 0
    private static var timer: DispatchSourceTimer?
    private static var pingSentAt: Double = 0
    private static var pingAnswered = true
    private static var stallReported = false

    /// 键盘控制器在 viewWillAppear 开头调用：接下来 8 秒后台每 0.25 秒 ping 一次主线程
    static func watchMainThread(_ why: String) {
        #if NQ_APPSTORE
        return          // 2026-12-07：商店版不做卡顿探测
        #endif
        queue.async {
            watchUntil = Date().timeIntervalSince1970 + 8
            guard timer == nil else { return }
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + 0.25, repeating: 0.25, leeway: .milliseconds(50))
            t.setEventHandler { tick() }
            timer = t
            pingAnswered = true
            t.resume()
        }
    }
    private static func tick() {
        let now = Date().timeIntervalSince1970
        if !pingAnswered {
            let waited = (now - pingSentAt) * 1000
            if waited > 400 && !stallReported {
                stallReported = true
                mark(String(format: "⚠️主线程已 %.0f ms 没回应（还在卡）", waited))
            }
            if now > watchUntil + 30 { timer?.cancel(); timer = nil }   // 卡死太久就不再探
            return
        }
        guard now < watchUntil else { timer?.cancel(); timer = nil; return }
        pingAnswered = false
        stallReported = false
        pingSentAt = now
        let sent = now
        DispatchQueue.main.async {
            let back = Date().timeIntervalSince1970
            queue.async {
                pingAnswered = true
                let lag = (back - sent) * 1000
                if lag > 400 { mark(String(format: "⚠️主线程卡 %.0f ms（已恢复）", lag)) }
            }
        }
    }

    // MARK: 2026-12-06 build-79 心跳（从控制器 init 起 15 秒，每 0.5 秒一条）
    // 后台每 0.5 秒往主线程丢一个空活；主线程回来就记「心跳 n 主线程 x ms」，超过 0.4 秒还没回来记 ⚠️（主线程卡住时也能记到）。
    private static var hbTimer: DispatchSourceTimer?
    private static var hbUntil: Double = 0
    private static var hbN = 0
    private static var hbSent: Double = 0
    private static var hbAnswered = true
    private static var hbWarned = false
    private static var hbTag = ""
    /// 键盘控制器 init 时调用（每个新控制器重新算 15 秒）
    static func startHeartbeat(_ tag: String, seconds: Double = 15) {
        queue.async {
            hbUntil = Date().timeIntervalSince1970 + seconds
            hbTag = tag
            guard hbTimer == nil else { return }
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + 0.5, repeating: 0.5, leeway: .milliseconds(30))
            t.setEventHandler { hbTick() }
            hbTimer = t
            hbAnswered = true
            t.resume()
        }
    }
    private static func hbTick() {
        let now = Date().timeIntervalSince1970
        if !hbAnswered {
            let waited = (now - hbSent) * 1000
            if waited > 400 && !hbWarned {
                hbWarned = true
                mark(String(format: "⚠️心跳 %d 主线程 %.0f ms 未响应（%@）", hbN, waited, hbTag))
            }
            if now > hbUntil + 60 { hbTimer?.cancel(); hbTimer = nil }
            return
        }
        guard now < hbUntil else { hbTimer?.cancel(); hbTimer = nil; return }
        hbN += 1
        let n = hbN
        hbAnswered = false
        hbWarned = false
        hbSent = now
        let sent = now
        DispatchQueue.main.async {
            let back = Date().timeIntervalSince1970
            queue.async {
                hbAnswered = true
                let lag = (back - sent) * 1000
                mark(String(format: "心跳 %d 主线程 %.0f ms", n, lag) + (lag > 400 ? " ⚠️" : ""))
            }
        }
    }

    // MARK: 2026-12-06 build-79 极简键盘（诊断）开关：主程序「键盘启动记录」页写 App Group，键盘 loadView 时读（需完全访问）
    /// build-84：极简键盘高度对照 0 = required 约束（默认）/ 1 = 无约束 / 2 = 自适应 + 内容撑高 / 3 = 268@999（build-85）
    static let minimalHeightKey = "nq.minimalHeightMode"
    static var minimalHeightMode: Int {
        get { PunctKeyStore.groupDefaults?.integer(forKey: minimalHeightKey) ?? 0 }
        set { PunctKeyStore.groupDefaults?.set(newValue, forKey: minimalHeightKey) }
    }
    static let minimalKey = "nq.minimalKeyboard"
    static var minimalEnabled: Bool {
        get {
            #if NQ_APPSTORE
            return false    // 2026-12-07：商店版没有极简键盘（以前 TF 里开过也不生效）
            #else
            return PunctKeyStore.groupDefaults?.bool(forKey: minimalKey) ?? false
            #endif
        }
        set { PunctKeyStore.groupDefaults?.set(newValue, forKey: minimalKey) }
    }

    // MARK: 主程序用
    static func read() -> String {
        guard let u = fileURL(group: true), let d = try? Data(contentsOf: u) else { return "" }
        return String(decoding: d, as: UTF8.self)
    }
    static func clear() {
        guard let u = fileURL(group: true) else { return }
        try? FileManager.default.removeItem(at: u)
    }
}
