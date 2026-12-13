import Foundation

/// 2026-11-28（用户）：編碼條右側的小按鈕——日期、時間、表情。只用 Foundation（單元測試 tools/test/barextras/main.swift），不聯網。
/// - 當前候選（倉頡五代 / 三代 / 速成 / 注音 / 粵拼 / 九宮格，打繁出簡也一樣）裏有「日期」：右側出當天日期「2026年11月28日」；
///   有「時間」（打繁出簡時顯示為「时间」）：出當前時間「14:38:04」（24 小時制）。都取裝置本地時間，顯示時取當下，不每秒刷新。
/// - 表情（設定「候選欄顯示表情」打開時）：當前候選裏正好是表情名稱的詞，它們的表情依次排在右側（不再插在候選詞後面），
///   每詞最多 2 個、同一表情不重複（規則同 EmojiKeywords.arrange）。
/// - 次序：日期、時間在前，表情在後。點按鈕 = 上屏按鈕上的文字（控制器 KeyboardViewController.commitBarExtra）。
enum BarExtras {
    static let dateWords: Set<String> = ["日期"]
    static let timeWords: Set<String> = ["時間", "时间"]

    /// 公曆、裝置時區：「2026年11月28日」（月、日不補零）
    static func dateString(_ d: Date, timeZone: TimeZone = .current) -> String {
        let c = comps(d, timeZone)
        return "\(c.year ?? 0)年\(c.month ?? 0)月\(c.day ?? 0)日"
    }

    /// 24 小時制「14:38:04」（時、分、秒都補零）
    static func timeString(_ d: Date, timeZone: TimeZone = .current) -> String {
        let c = comps(d, timeZone)
        return String(format: "%02d:%02d:%02d", c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }

    private static func comps(_ d: Date, _ tz: TimeZone) -> DateComponents {
        var cal = Calendar(identifier: .gregorian)     // 裝置設成佛曆 / 和曆時也按公曆年
        cal.timeZone = tz
        return cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: d)
    }

    /// words = 候選欄上顯示的詞（插表情之前）；emojis = 按候選先後收好的表情（可空）。
    /// 回右側按鈕的文字，左→右：日期、時間、表情（去重）。
    static func items(words: [String], emojis: [String], now: Date, timeZone: TimeZone = .current, maxEmoji: Int = 8) -> [String] {
        var out: [String] = []
        if words.contains(where: { dateWords.contains($0) }) { out.append(dateString(now, timeZone: timeZone)) }
        if words.contains(where: { timeWords.contains($0) }) { out.append(timeString(now, timeZone: timeZone)) }
        var seen = Set(out), n = 0
        for e in emojis where n < maxEmoji && seen.insert(e).inserted { out.append(e); n += 1 }
        return out
    }
}
