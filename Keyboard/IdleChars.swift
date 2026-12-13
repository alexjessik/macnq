import Foundation

/// build-26（用户 2026-10-23）：没打字、也没有联想时候选栏显示的“默认候选字”，可以在设置「默认候选字」里编辑
/// （仿「自定义快捷标点键位」：打勾的按顺序显示，≡ 拖动排序，点没打勾的加到末尾，可恢复默认）。
/// 显示规则不变（Learn.topChars）：你上屏过的单字按次数排在前面，不够 25 个时按这里的顺序补足。
///
/// 默认 = 你 是 我 这 好 不 那 说 没 行 对 要 他 她 就 哦 嗯，其后按 build-25 及以前的旧默认
/// （“的一是了我不在人有这中上为国和要以发地产工经民同主”）的顺序补上没出现过的字，凑满原有的 25 个。
///
/// 存储同 PunctKeyStore（这个文件主程序也编译，只用 Foundation）：App Group（键盘只有完全访问时才碰）
/// + 本进程 UserDefaults.standard，各带保存时间 at，读的时候用新的那份。
enum IdleChars {
    /// build-25 及以前的默认（Learn.seed）
    static let oldSeed = Array("的一是了我不在人有这中上为国和要以发地产工经民同主").map(String.init)
    /// 候选栏一次显示的个数（Learn.topChars 的默认 n）
    static let count = 25
    static let defaults: [String] = {
        var out = Array("你是我这好不那说没行对要他她就哦嗯").map(String.init)
        for s in IdleChars.oldSeed where out.count < IdleChars.count && !out.contains(s) { out.append(s) }
        return out
    }()
    /// 设置里可以选的字（默认的 + 旧默认里其余的 + 一些常用字）；顺序 = 没打勾的那些的显示顺序
    static let palette: [String] = {
        var out: [String] = []
        let extra = Array("为国和以发地产工经民同主啊吧呢吗呀哈嘿喔啦嘛们个来去会能想看还都也很吃给让把到里谢早晚等先再又").map(String.init)
        for s in IdleChars.defaults + IdleChars.oldSeed + extra where !out.contains(s) { out.append(s) }
        return out
    }()

    /// 规整：只留单个汉字、去重、最多 25 个；空了用默认
    static func normalized(_ a: [String]) -> [String] {
        var seen = Set<String>()
        var out = a.filter { $0.count == 1 && seen.insert($0).inserted }
        if out.count > IdleChars.count { out = Array(out.prefix(IdleChars.count)) }
        return out.isEmpty ? IdleChars.defaults : out
    }
}

enum IdleCharsStore {
    private static let key = "idleChars"
    private static var cached: [String]?

    private static func decode(_ d: UserDefaults?) -> ([String], Double)? {
        guard let dict = d?.dictionary(forKey: key), let a = dict["chars"] as? [String] else { return nil }
        return (IdleChars.normalized(a), dict["at"] as? Double ?? 0)
    }

    /// 键盘每次刷新空闲候选都会读：读过一次就缓存，save / reload 时更新
    static func load() -> [String] {
        if let c = cached { return c }
        let a = decode(PunctKeyStore.shared), b = decode(UserDefaults.standard)
        let v: [String]
        switch (a, b) {
        case let (x?, y?): v = x.1 >= y.1 ? x.0 : y.0
        case let (x?, nil): v = x.0
        case let (nil, y?): v = y.0
        default: v = IdleChars.defaults
        }
        cached = v
        return v
    }

    /// 重新从存储读（键盘每次出现、主程序回到前台时可调用）
    static func reload() { cached = nil }

    static func save(_ a: [String]) {
        let n = IdleChars.normalized(a)
        let dict: [String: Any] = ["chars": n, "at": Date().timeIntervalSince1970]
        PunctKeyStore.shared?.set(dict, forKey: key)
        UserDefaults.standard.set(dict, forKey: key)
        cached = n
    }

    static func reset() { save(IdleChars.defaults) }
}
