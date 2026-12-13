import Foundation

/// 念青倉頡（2026-11-26）：倉頡專用的常量（只用 Foundation，主程式和鍵盤都編）。
enum NqCj {
    /// 五筆的 zz 臨時拼音：倉頡版關閉（z 是萬能鍵，zz = 兩個萬能碼；也不帶拼音庫）
    static let zzPinyin = false
    /// 連打記錄（Learn）按上屏原樣存，不歸成簡體
    static let learnAsTyped = true
    /// 字母 → 倉頡字根鍵帽（x = 難，z = 重 / 萬能鍵）
    static let radicals: [String: String] = {
        let k = Array("abcdefghijklmnopqrstuvwxyz"), r = Array("日月金木水火土竹戈十大中一弓人心手口尸廿山女田難卜重")
        var m = [String: String]()
        for i in 0..<26 { m[String(k[i])] = String(r[i]) }
        return m
    }()
    /// 批次 B（2026-11-28）：九宮格倉頡類最多按幾鍵 = 當前碼表碼長（倉頡五代 / 三代 5、速成 2；導入的四碼詞庫 4），
    /// 上限 5（Core nq_t9w_search 本身按碼表碼長截斷，這裏只決定第幾鍵頂字）。原來固定 4 鍵，五代 / 三代第 5 碼打不進去
    static func t9MaxKeys(maxCodes: Int) -> Int { min(max(maxCodes, 1), 5) }
    /// 已按了 count 鍵、再按一鍵時是否先上屏第一個候選（頂字）再開始新的一串
    static func t9TopsUp(count: Int, maxCodes: Int) -> Bool { count >= t9MaxKeys(maxCodes: maxCodes) }
    /// 編碼串顯示成字根（候選欄編碼提示用），例：hqi → 竹手戈
    static func radicalString(_ code: String) -> String {
        String(code.lowercased().map { radicals[String($0)].map(Character.init) ?? $0 })
    }
}
