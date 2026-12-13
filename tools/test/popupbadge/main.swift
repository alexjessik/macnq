// 2026-12-12：长按弹出层「全 / 半」角标单元测试（Keyboard/PopupBadge.swift，三款共用）。
// 覆盖：哪些弹出层、哪几格命中（用正式键盘各页实际的长按选项）；角标位置 / 字号 / 字重 / 透明度按系统版本、浅深色取值；只 iPhone 竖屏。
// CI：swiftc -O Keyboard/PopupBadge.swift tools/test/popupbadge/main.swift -o /tmp/popupbadge && /tmp/popupbadge
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

var failed = 0, passed = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    if ok { passed += 1 } else { failed += 1; print("FAIL " + name + (detail.isEmpty ? "" : "  → " + detail)) }
}
func marks(_ c: [String], _ zh: Bool?) -> String {
    zip(c, PopupBadge.forms(c, chinese: zh)).map { s, f in f == nil ? s : s + (f == .full ? "全" : "半") }.joined(separator: " ")
}
func expect(_ name: String, _ c: [String], zh: Bool?, _ want: String) { let got = marks(c, zh); check(name, got == want, got) }

// 规则（用户 2026-12-12）：只标与当前键盘状态宽度不同的那一格——中文状态标半角那格「半」，英文状态标全角那格「全」；
// 同一层里要有这个符号的另一种宽度；配对 = U+FF01～FF5E ↔ ASCII、￥ ↔ ¥、“ ” ↔ "、‘ ’ ↔ '；。和 . 不配。

// —— 中文字母页（键上小字 = 上档，长按 = 上档 + 数字 + 小写 / 大写 + 相关标点，见 longPressChoices）
expect("中文 A（！）", ["！", "a", "A", "!"], zh: true, "！ a A !半")
expect("中文 F（￥）：¥ 半，$ 没有全角形态在层里", ["￥", "f", "F", "$", "¥"], zh: true, "￥ f F $ ¥半")
expect("中文 K（（）", ["（", "k", "K", "("], zh: true, "（ k K (半")
expect("中文 L（））", ["）", "l", "L", ")"], zh: true, "） l L )半")
expect("中文 Z（-）：没有 －", ["-", "z", "Z", "——", "_"], zh: true, "- z Z —— _")
expect("中文 X（：）", ["：", "x", "X", "\u{1D54F}", ":"], zh: true, "： x X \u{1D54F} :半")
expect("中文 C（；）", ["；", "c", "C", ";"], zh: true, "； c C ;半")
expect("中文 V（“）：\" 标半", ["“", "v", "V", "‘", "\""], zh: true, "“ v V ‘ \"半")
expect("中文 B（”）：没有半角 \" 不标", ["”", "b", "B", "’"], zh: true, "” b B ’")
expect("中文 N（、）：、和 \\ 不配对", ["、", "n", "N", "《", "/", "\\"], zh: true, "、 n N 《 / \\")
expect("中文 M（？）", ["？", "m", "M", "》", "！", "?", "…"], zh: true, "？ m M 》 ！ ?半 …")
expect("Q（1）只有数字字母", ["1", "q", "Q"], zh: true, "1 q Q")
// 仓颉中文字母页（引号用「」）：「」『』不在配对里
expect("仓颉中文 V（「）", ["「", "v", "V", "『", "“", "\""], zh: true, "「 v V 『 “ \"半")
expect("仓颉中文 B（」）", ["」", "b", "B", "』", "”"], zh: true, "」 b B 』 ”")
// —— 英文字母页
expect("英文 A（!）", ["!", "a", "A", "！"], zh: false, "! a A ！全")
expect("英文 F（$）：¥ 是半角不标", ["$", "f", "F", "¥", "￥"], zh: false, "$ f F ¥ ￥全")
expect("英文 K（(）", ["(", "k", "K", "（"], zh: false, "( k K （全")
expect("英文 L（)）", [")", "l", "L", "）"], zh: false, ") l L ）全")
expect("英文 Z（-）", ["-", "z", "Z", "——", "_"], zh: false, "- z Z —— _")
expect("英文 X（:）", [":", "x", "X", "\u{1D54F}", "："], zh: false, ": x X \u{1D54F} ：全")
expect("英文 C（;）", [";", "c", "C", "；"], zh: false, "; c C ；全")
expect("英文 V（\"）：“ ” 都标全", ["\"", "v", "V", "“", "”"], zh: false, "\" v V “全 ”全")
expect("英文 B（'）：‘ ’ 都标全", ["'", "b", "B", "‘", "’"], zh: false, "' b B ‘全 ’全")
expect("英文 N（/）", ["/", "n", "N", "、", "\\"], zh: false, "/ n N 、 \\")
expect("英文 M（?）", ["?", "m", "M", "？", "!"], zh: false, "? m M ？全 !")
// —— 快捷标点键（中文「，。」、英文「,.」）默认长按：没有成对的，不标
expect("中文「，。」键", ["…", "：", "@", "/", "！", "？", "、", "，", "。"], zh: true, "… ： @ / ！ ？ 、 ， 。")
expect("英文「,.」键", ["/", "@", ";", ":", "'", "\"", "!", "?", ",", "."], zh: false, "/ @ ; : ' \" ! ? , .")
expect("自定义快捷标点 中文：，和 , 成对（。和 . 不配）", ["，", "。", ",", "."], zh: true, "， 。 ,半 .")
expect("自定义快捷标点 英文", ["，", "。", ",", "."], zh: false, "，全 。 , .")
// —— 数字页（iPhone）：全是半角，不标（中英都一样）
for c in [["+", "±"], ["-", "_"], ["*", "×"], ["/", "÷"], ["%", "‰", "@"], [".", ",", ":", ";", "?", "!"]] {
    expect("数字页 中 \(c[0])", c, zh: true, c.joined(separator: " "))
    expect("数字页 英 \(c[0])", c, zh: false, c.joined(separator: " "))
}
// —— 符号页：同一标点的中文 / 英文两种写法 [中文形, 英文形]
let pairs: [(String, String, Bool)] = [
    ("，", ",", true), ("。", ".", false), ("？", "?", true), ("！", "!", true), ("：", ":", true), ("；", ";", true),
    ("（", "(", true), ("）", ")", true), ("“", "\"", true), ("”", "\"", true), ("‘", "'", true), ("’", "'", true),
    ("～", "~", true), ("－", "-", true), ("／", "/", true), ("＠", "@", true),
    ("、", "\\", false), ("—", "_", false), ("…", "...", false), ("《", "<", false), ("》", ">", false),
    ("【", "[", false), ("】", "]", false), ("·", "`", false),
    ("「", "\"", false), ("」", "\"", false), ("『", "'", false), ("』", "'", false),   // 仓颉
]
for (z, e, hit) in pairs {
    expect("符号页 中 \(z) \(e)", [z, e], zh: true, hit ? "\(z) \(e)半" : "\(z) \(e)")
    expect("符号页 英 \(z) \(e)", [z, e], zh: false, hit ? "\(z)全 \(e)" : "\(z) \(e)")
}
// —— #+= 页没有长按选项；空 / 单个不标；nil（@键短语等）不标
expect("空", [], zh: true, "")
expect("单个", ["，"], zh: false, "，")
expect("nil 不标", ["，", ","], zh: nil, "， ,")
expect("．和 .（中）", ["…", "．", "."], zh: true, "… ． .半")
expect("．和 .（英）", ["…", "．", "."], zh: false, "… ．全 .")
expect("＂ “ 和 \"（中）", ["＂", "“", "\""], zh: true, "＂ “ \"半")
expect("＇ ‘ 和 '（英）", ["＇", "‘", "'"], zh: false, "＇全 ‘全 '")
expect("＃ ％ ＊ ＋ ＝ ＼ ＾ ＿ ｛ ｜ ｝（英）", ["＃", "#", "％", "%", "＊", "*", "＋", "+", "＝", "=", "＼", "\\", "＾", "^", "＿", "_", "｛", "{", "｜", "|", "｝", "}"], zh: false,
       "＃全 # ％全 % ＊全 * ＋全 + ＝全 = ＼全 \\ ＾全 ^ ＿全 _ ｛全 { ｜全 | ｝全 }")
expect("＃ ％ ＋（中）", ["＃", "#", "％", "%", "＋", "+"], zh: true, "＃ #半 ％ %半 ＋ +半")
expect("全角字母数字不算", ["Ａ", "A", "１", "1"], zh: true, "Ａ A １ 1")
expect("邮箱 + ＠ @（中）", ["a@x.com", "＠", "@"], zh: true, "a@x.com ＠ @半")
expect("邮箱 + ＠ @（英）", ["a@x.com", "＠", "@"], zh: false, "a@x.com ＠全 @")
// 每个成对的都覆盖：配对表 = 全角标点 32 个 + ￥ + 4 个引号
check("配对表 37 项", PopupBadge.fullToHalf.count == 37, "\(PopupBadge.fullToHalf.count)")
check("。不配对", PopupBadge.fullToHalf["。"] == nil)
check("“ → \"", PopupBadge.fullToHalf["“"] == "\"" && PopupBadge.fullToHalf["’"] == "'")
check("text", PopupBadge.text(.full) == "全" && PopupBadge.text(.half) == "半")

// —— 只 iPhone 竖屏
check("iPhone 竖屏", PopupBadge.applies(isPad: false, screenWidth: 393, screenHeight: 852))
check("iPhone SE 竖屏", PopupBadge.applies(isPad: false, screenWidth: 375, screenHeight: 667))
check("iPhone 横屏不加", !PopupBadge.applies(isPad: false, screenWidth: 852, screenHeight: 393))
check("iPad 不加", !PopupBadge.applies(isPad: true, screenWidth: 820, screenHeight: 1180))
check("Duo 内屏不加", !PopupBadge.applies(isPad: false, screenWidth: 669, screenHeight: 951))

// —— 样式按系统版本：iOS 26 起 glass，iOS 18 及以下 classic；小屏（≤375pt）只 classic 不同（数值 = 测量.md）
for os in [15, 16, 17, 18] {
    check("iOS \(os) 浅 = classic", PopupBadge.style(osMajor: os, dark: false) == PopupBadge.classicLight)
    check("iOS \(os) 深 = classic", PopupBadge.style(osMajor: os, dark: true) == PopupBadge.classicDark)
    check("iOS \(os) 小屏浅", PopupBadge.style(osMajor: os, dark: false, compact: true) == PopupBadge.classicLightCompact)
    check("iOS \(os) 小屏深", PopupBadge.style(osMajor: os, dark: true, compact: true) == PopupBadge.classicDarkCompact)
}
for os in [26, 27] {
    for c in [false, true] {
        check("iOS \(os) 浅 = glass（小屏 \(c)）", PopupBadge.style(osMajor: os, dark: false, compact: c) == PopupBadge.glassLight)
        check("iOS \(os) 深 = glass（小屏 \(c)）", PopupBadge.style(osMajor: os, dark: true, compact: c) == PopupBadge.glassDark)
    }
}
// 具体数值（设定值；对应原生墨迹位置见 PopupBadge.swift 注释、测量.md）
func S(_ r: CGFloat, _ t: CGFloat, _ a: CGFloat, _ sa: CGFloat, _ acc: Bool) -> PopupBadge.Style {
    PopupBadge.Style(right: r, top: t, size: 10, weight: 0, alpha: a, selectedAlpha: sa, selectedAccent: acc)
}
check("classicLight = 5/4.33 α0.40 选中1", PopupBadge.classicLight == S(5, 4.33, 0.40, 1, true))
check("classicDark = 5/4.33 α1 选中1", PopupBadge.classicDark == S(5, 4.33, 1, 1, true))
check("classicLightCompact = 4.5/4.5 α0.40 选中1", PopupBadge.classicLightCompact == S(4.5, 4.5, 0.40, 1, true))
check("classicDarkCompact = 4.5/4.5 α1 选中1", PopupBadge.classicDarkCompact == S(4.5, 4.5, 1, 1, true))
check("glassLight = 2.67/1.67 α0.454 选中0.42", PopupBadge.glassLight == S(2.67, 1.67, 0.454, 0.42, false))
check("glassDark = 2.67/1.67 α0.537 选中0.54", PopupBadge.glassDark == S(2.67, 1.67, 0.537, 0.54, false))
check("iOS 26 选中格跟文字色（浅：黑 × α，深：白 × α）", !PopupBadge.glassLight.selectedAccent && !PopupBadge.glassDark.selectedAccent)
check("iOS 18 选中格用选中文字色不透明", PopupBadge.classicLight.selectedAccent && PopupBadge.classicLight.selectedAlpha == 1 && PopupBadge.classicDark.selectedAlpha == 1)
check("字号 10 常规", [PopupBadge.classicLight, PopupBadge.classicDark, PopupBadge.glassLight, PopupBadge.glassDark].allSatisfy { $0.size == 10 && $0.weight == 0 })
for s in [PopupBadge.classicLight, PopupBadge.classicDark, PopupBadge.glassLight, PopupBadge.glassDark] {
    check("样式范围 \(s)", s.size >= 7 && s.size <= 14 && s.alpha > 0 && s.alpha <= 1 && s.selectedAlpha > 0 && s.selectedAlpha <= 1 && s.right >= 0 && s.top >= 0)
}
// —— 位置：墨迹右上角对齐格子右上角（right / top）
let st = PopupBadge.Style(right: 3, top: 4, size: 10, weight: 0, alpha: 0.5, selectedAlpha: 0.8, selectedAccent: false)
let cell = CGRect(x: 40, y: 4, width: 44, height: 52)
let lab = CGSize(width: 10, height: 12)
let f = PopupBadge.frame(cell: cell, labelSize: lab, style: st)
let inkRight = f.maxX - PopupBadge.inkRight * st.size
let inkTop = f.minY + PopupBadge.inkTop * st.size
check("墨迹右沿 = 格右 − right", abs(inkRight - (cell.maxX - 3)) < 0.001, "\(inkRight)")
check("墨迹上沿 = 格顶 + top", abs(inkTop - (cell.minY + 4)) < 0.001, "\(inkTop)")
check("角标在格子右上角内", f.maxX <= cell.maxX + 0.5 && f.minY >= cell.minY - 2 && f.minX > cell.midX)

// —— 像素对齐：原点落在屏幕像素格上（弹出层原点在窗口里是小数时也一样）
for px in [CGFloat(2), 3] {
    for o in [CGPoint(x: 0, y: 0), CGPoint(x: 10.3333, y: 200.5), CGPoint(x: 7.25, y: 3.1)] {
        let g = PopupBadge.frame(cell: CGRect(x: 40.4, y: 4, width: 37.33, height: 45), labelSize: CGSize(width: 10.2, height: 12), style: PopupBadge.glassLight, pixel: px, origin: o)
        let sx = (g.minX + o.x) * px, sy = (g.minY + o.y) * px
        check("像素对齐 \(px)x \(o)", abs(sx - sx.rounded()) < 0.001 && abs(sy - sy.rounded()) < 0.001, "\(sx) \(sy)")
        let u = PopupBadge.frame(cell: CGRect(x: 40.4, y: 4, width: 37.33, height: 45), labelSize: CGSize(width: 10.2, height: 12), style: PopupBadge.glassLight)
        check("对齐只挪不到半个像素 \(px)x", abs(g.minX - u.minX) <= 0.5 / px + 0.001 && abs(g.minY - u.minY) <= 0.5 / px + 0.001)
    }
}

print("popupbadge: \(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
