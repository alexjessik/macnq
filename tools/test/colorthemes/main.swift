// 2026-12-13 彩色主題「彩虹」「極光幻彩」單元測試（Keyboard/ColorThemes.swift，三款共用、逐字節一致）。
// 1) 代碼裏的色值 = 設計稿 JSON（tools/test/colorthemes/theme_colors_v1.1.json，只覈對 彩虹、極光幻彩；霓虹、馬卡龍不用）；
// 2) 每個字母色對本主題 letterKeyBackground 的對比度 ≥ 4.5:1（WCAG）；
// 3) 存值 4 = 彩虹、5 = 極光幻彩、3 仍是自定義；列表順序；26 鍵按列、九宮格 t9KeyColumnMap。
// CI：swiftc -O Keyboard/ColorThemes.swift tools/test/colorthemes/main.swift -o /tmp/colorthemes && /tmp/colorthemes tools/test/colorthemes/theme_colors_v1.1.json
import Foundation

var failed = 0, passed = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    if ok { passed += 1 } else { failed += 1; print("FAIL " + name + (detail.isEmpty ? "" : "  → " + detail)) }
}
func hex(_ s: Any?) -> UInt32? {
    guard var t = s as? String, t.hasPrefix("#") else { return nil }
    t.removeFirst()
    return UInt32(t, radix: 16)
}
let path = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "tools/test/colorthemes/theme_colors_v1.1.json"
guard let data = FileManager.default.contents(atPath: path),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let themes = root["themes"] as? [String: Any] else { print("讀不到 \(path)"); exit(1) }
check("schemaVersion 1.1", (root["schemaVersion"] as? String) == "1.1")

let scalar: [(String, KeyPath<ColorThemeVariant, UInt32>)] = [
    ("keyboardBackground", \.keyboardBackground), ("letterKeyBackground", \.letterKeyBackground),
    ("functionKeyBackground", \.functionKeyBackground), ("pressedStateBackground", \.pressedStateBackground),
    ("numberColor", \.numberColor), ("functionIconColor", \.functionIconColor),
    ("returnKeyBackground", \.returnKeyBackground), ("returnIconColor", \.returnIconColor),
    ("candidateBarBackground", \.candidateBarBackground), ("candidateTextColor", \.candidateTextColor),
    ("candidateSelectedHighlight", \.candidateSelectedHighlight), ("codeTextColor", \.codeTextColor),
    ("popupBackground", \.popupBackground), ("selectedColor", \.selectedColor),
    ("fullWidthLabelColor", \.fullWidthLabelColor), ("halfWidthLabelColor", \.halfWidthLabelColor),
]

for (name, style, pair) in [("彩虹", 4, ColorThemes.rainbow), ("极光幻彩", 5, ColorThemes.aurora)] {      // 設計稿 JSON 的鍵名是簡體「极光幻彩」
    check("\(name) 存值 \(style)", ColorThemes.pair(style: style) == pair)
    guard let t = themes[name] as? [String: Any] else { check("JSON 有 \(name)", false); continue }
    for (mode, dark) in [("light", false), ("dark", true)] {
        let v = pair.variant(dark: dark)
        guard let j = t[mode] as? [String: Any] else { check("JSON \(name).\(mode)", false); continue }
        // JSON 裏每個鍵都覈對到（不多不少）
        let known = Set(scalar.map { $0.0 } + ["columnLetterColors", "glow"])
        check("\(name).\(mode) 鍵齊全", Set(j.keys) == known, "\(Set(j.keys).symmetricDifference(known))")
        for (k, kp) in scalar {
            let want = hex(j[k])
            check("\(name).\(mode).\(k)", want == v[keyPath: kp], "代碼 \(String(v[keyPath: kp], radix: 16)) JSON \(String(describing: j[k]))")
        }
        let cols = (j["columnLetterColors"] as? [Any])?.compactMap(hex) ?? []
        check("\(name).\(mode).columnLetterColors", cols == v.columnLetterColors && cols.count == 10, "\(cols.count)")
        if let g = j["glow"] as? [String: Any], let gs = g["color"] as? String {
            let raw = hex(gs) ?? 0
            let rgba = gs.count == 7 ? (raw << 8 | 0xFF) : raw        // #RRGGBB = 不透明
            check("\(name).\(mode).glow.color", rgba == v.glowColor, String(v.glowColor, radix: 16))
            check("\(name).\(mode).glow.radiusPx", (g["radiusPx"] as? Int) == v.glowRadiusPx)
        } else { check("\(name).\(mode).glow", false) }
        // 對比度：每個字母色 vs letterKeyBackground ≥ 4.5
        for (i, c) in v.columnLetterColors.enumerated() {
            let r = ColorThemes.contrast(c, v.letterKeyBackground)
            check("\(name).\(mode) 第 \(i + 1) 列對比度 ≥ 4.5", r >= 4.5, String(format: "%.2f", r))
        }
    }
    // 發光：只有深色裏表格定義了纔有（實際只有 極光幻彩 深色 #69CFFF 4px）；淺色一律無
    check("\(name) 淺色無發光", !pair.light.hasGlow)
}
check("極光幻彩 深色發光 #69CFFF 4px", ColorThemes.aurora.dark.hasGlow && ColorThemes.aurora.dark.glowColor == 0x69CFFFFF && ColorThemes.aurora.dark.glowRadiusPx == 4)
check("彩虹 深色無發光", !ColorThemes.rainbow.dark.hasGlow)

// 九宮格
let jmap = (root["t9KeyColumnMap"] as? [Int]) ?? []
check("t9KeyColumnMap = JSON", jmap == ColorThemes.t9KeyColumnMap, "\(jmap)")
check("九宮格 2 鍵 = 第 1 列", ColorThemes.t9Column(digit: 2) == 0)
check("九宮格 9 鍵 = 第 10 列", ColorThemes.t9Column(digit: 9) == 9)
check("九宮格 4 鍵 = 第 4 列（GHI 跳過第 3 列）", ColorThemes.t9Column(digit: 4) == 3)
check("九宮格 1 / 0 / 10 不上色", ColorThemes.t9Column(digit: 1) == nil && ColorThemes.t9Column(digit: 0) == nil && ColorThemes.t9Column(digit: 10) == nil)

// 26 鍵按列（三行對齊到第一行的列）
func cols(_ s: String) -> [Int] { s.compactMap { ColorThemes.letterColumn($0) } }
check("QWERTYUIOP = 1～10 列", cols("qwertyuiop") == Array(0...9))
check("ASDFGHJKL = 1～9 列", cols("ASDFGHJKL") == Array(0...8))
check("ZXCVBNM = 2～8 列", cols("zxcvbnm") == Array(1...7))
check("數字 / 符號不上色", ColorThemes.letterColumn("1") == nil && ColorThemes.letterColumn(",") == nil && ColorThemes.letterColumn("，") == nil)
check("26 個字母都有列", cols("abcdefghijklmnopqrstuvwxyz").count == 26)

// 存值
check("界面風格順序 經典 粉 海洋 彩虹 極光 自定義", ColorThemes.styleOrder == [0, 1, 2, 4, 5, 3])
check("3 不是彩色主題（自定義不變）", !ColorThemes.isColorStyle(3) && ColorThemes.pair(style: 3) == nil)
check("跟隨系統深淺：經典、彩虹、極光幻彩", (0...5).filter(ColorThemes.followsSystem) == [0, 4, 5])
check("未知存值當經典", ColorThemes.normalizedStyle(6) == 0 && ColorThemes.normalizedStyle(-1) == 0 && ColorThemes.normalizedStyle(5) == 5)
// 對比度函數本身（WCAG 例：黑白 21:1）
check("contrast 黑白 = 21", abs(ColorThemes.contrast(0x000000, 0xFFFFFF) - 21) < 0.001)

print("colorthemes: \(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
