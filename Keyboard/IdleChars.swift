import Foundation

/// build-26（用户 2026-10-23）：沒打字、也沒有聯想時候選欄顯示的“預設候選字”，可以在設定「預設候選字」裏編輯
/// （仿「自定義快捷標點鍵位」：打勾的按順序顯示，≡ 拖動排序，點沒打勾的加到末尾，可恢復預設）。
/// 顯示規則不變（Learn.topChars）：你上屏過的單字按次數排在前面，不夠 25 個時按這裏的順序補足。
///
/// 預設 = 你 是 我 這 好 不 那 說 沒 行 對 要 他 她 就 哦 嗯，其後按 build-25 及以前的舊預設
/// （“的一是了我不在人有這中上為國和要以發地產工經民同主”）的順序補上沒出現過的字，湊滿原有的 25 個。
///
/// 存儲同 PunctKeyStore（這個文件主程式也編譯，只用 Foundation）：App Group（鍵盤只有完全訪問時才碰）
/// + 本進程 UserDefaults.standard，各帶保存時間 at，讀的時候用新的那份。
enum IdleChars {
    /// build-25 及以前的預設（Learn.seed）
    static let oldSeed = Array("的一是了我不在人有這中上為國和要以發地產工經民同主").map(String.init)
    /// 候選欄一次顯示的個數（Learn.topChars 的預設 n）
    static let count = 25
    static let defaults: [String] = {
        var out = Array("你是我這好不那說沒行對要他她就哦嗯").map(String.init)
        for s in IdleChars.oldSeed where out.count < IdleChars.count && !out.contains(s) { out.append(s) }
        return out
    }()
    /// 設定裏可以選的字（預設的 + 舊預設裏其餘的 + 一些常用字）；順序 = 沒打勾的那些的顯示順序
    static let palette: [String] = {
        var out: [String] = []
        let extra = Array("為國和以發地產工經民同主啊吧呢嗎呀哈嘿喔啦嘛們個來去會能想看還都也很吃給讓把到裏謝早晚等先再又").map(String.init)
        for s in IdleChars.defaults + IdleChars.oldSeed + extra where !out.contains(s) { out.append(s) }
        return out
    }()

    /// 規整：只留單個漢字、去重、最多 25 個；空了用預設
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

    /// 鍵盤每次刷新空閒候選都會讀：讀過一次就緩存，save / reload 時更新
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

    /// 重新從存儲讀（鍵盤每次出現、主程式回到前台時可調用）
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
