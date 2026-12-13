import Foundation

/// 1.0.1 皮肤框架（交接说明 三 E）。这一文件只用 Foundation：皮肤清单（skin_<id>.json）的格式、解析、取部件；
/// 键盘和主程序都编译（主程序设置页列出内置皮肤的名字）。把图贴到键盘上的是 Keyboard/Skin.swift（UIKit）。单元测试 tools/test/skin/main.swift。
///
/// 一套皮肤 = 键盘扩展资源里的一个 skin_<id>.json + 若干 PNG（都放在 Keyboard/Skins/，加进 tools/gen_pbxproj.py 的 skin_res，打包时平铺在扩展根目录）。
/// json 格式：
///   { "id": "zhuxiong", "name": "竹熊",
///     "light": { "keyboardBg": "x.png", "candBarBg": "x.png", "spaceKey": "x.png", "returnKey": "x.png",
///                "letterTile": "x.png", "funcTile": "x.png", "pressedKey": "x.png", "pressed": "#RRGGBB[AA]", "keyText": "#RRGGBB[AA]",
///                "keyboardColor": "#RRGGBB"（可选：键盘底用纯色，不要 keyboardBg 图；build-60） },
///     "dark":  { …同上… },
///     "t9Keys": { "light": { "2": "x.png", … }, "dark": { … } } }      ← 九宫格每键一张图：预留，现在只解析不显示
/// 每个部件分浅色 / 深色两版；哪一版缺哪个部件，就用当前界面风格（经典 / 粉 / 蓝 / 自定义）原来的样子——不拿另一版来顶。
/// 图都按 @3x 读（1170 px 宽 = 390 pt）。键面（字母键 / 功能键 / 按下 / 回车）九宫格拉伸，四角各 10pt 不拉；
/// 空格键左右各 32pt（96 px）是纯色、可拉的只在两边，中间画不拉（画师 colors.txt）。背景、候选栏背景铺满。
/// 「无」（默认，存储键 skinPack = ""）时键盘完全是原来的样子。
enum SkinPart: String, CaseIterable {
    case keyboardBg      // 键盘整体背景（铺满，不平铺）
    case candBarBg       // 候选栏背景（铺满）
    case spaceKey        // 空格键图（拉伸铺满键）
    case returnKey       // 回车键图（拉伸铺满键）
    case letterTile      // 字母键键面（九宫格拉伸：四角各 10pt 不拉，中间拉）
    case funcTile        // 功能键键面（同上）
    case pressedKey      // 按下时的键面（同上；缺 = 原图变淡露出按下色）
}

struct SkinRGBA: Equatable {
    let r: Double, g: Double, b: Double, a: Double
    /// "#RRGGBB" 或 "#RRGGBBAA"（# 可省），不对 = nil
    static func hex(_ s: String) -> SkinRGBA? {
        var t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.count == 6 || t.count == 8, let v = UInt64(t, radix: 16) else { return nil }
        let n = t.count == 6 ? (v << 8) | 0xFF : v
        return SkinRGBA(r: Double((n >> 24) & 0xFF) / 255, g: Double((n >> 16) & 0xFF) / 255,
                        b: Double((n >> 8) & 0xFF) / 255, a: Double(n & 0xFF) / 255)
    }
}

struct SkinVariant: Equatable {
    var images: [SkinPart: String] = [:]
    var pressed: SkinRGBA?
    var keyText: SkinRGBA?
    /// build-60（用户 2026-11-22）：键盘整体底色（纯色，代替 keyboardBg 图；两者都有时用图）。木棉：浅 #FCE7CB、深 #4F3A2B
    var keyboardColor: SkinRGBA?
    var t9Keys: [String: String] = [:]      // 预留
    var isEmpty: Bool { images.isEmpty && pressed == nil && keyText == nil && keyboardColor == nil }
}

struct SkinManifest: Equatable {
    let id: String
    let name: String
    let light: SkinVariant
    let dark: SkinVariant
    /// build-60 二改（用户 2026-11-22 14:13）：空格画出来时是否藏输入法名字（念青五笔 等）。木棉 true（满键花枝）；
    /// 竹熊等默认 false：熊猫在中间、名字照常在右下角
    var spaceHideName = false

    func variant(dark d: Bool) -> SkinVariant { d ? dark : light }
    /// 清单里提到的全部图片文件名（打包检查用）
    var allFiles: Set<String> {
        var s = Set<String>()
        for v in [light, dark] { v.images.values.forEach { s.insert($0) }; v.t9Keys.values.forEach { s.insert($0) } }
        return s
    }

    static func parse(_ data: Data) -> SkinManifest? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = o["id"] as? String, !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }),
              let name = o["name"] as? String, !name.isEmpty else { return nil }
        let t9 = o["t9Keys"] as? [String: Any]
        func variant(_ k: String) -> SkinVariant {
            var v = SkinVariant()
            if let d = o[k] as? [String: Any] {
                for p in SkinPart.allCases {
                    if let f = d[p.rawValue] as? String, Self.okFile(f) { v.images[p] = f }
                }
                v.pressed = (d["pressed"] as? String).flatMap(SkinRGBA.hex)
                v.keyText = (d["keyText"] as? String).flatMap(SkinRGBA.hex)
                v.keyboardColor = (d["keyboardColor"] as? String).flatMap(SkinRGBA.hex)
            }
            if let t = t9?[k] as? [String: String] {
                for (key, f) in t where ["2", "3", "4", "5", "6", "7", "8", "9"].contains(key) && Self.okFile(f) { v.t9Keys[key] = f }
            }
            return v
        }
        return SkinManifest(id: id, name: name, light: variant("light"), dark: variant("dark"),
                            spaceHideName: (o["spaceHideName"] as? Bool) ?? false)
    }

    /// 字母键每键一张图（木棉起）：不写在 json 里，按文件名找 skin_<id>_key_<a～z>_<light|dark>.png，
    /// 有就用它，没有就回退到 letterTile。大小写同一张。竹熊等没有每键图的皮肤行为不变。
    static let letters: [Character] = Array("abcdefghijklmnopqrstuvwxyz")
    static func letterKeyFile(id: String, letter: Character, dark: Bool) -> String {
        "skin_\(id)_key_\(letter)_\(dark ? "dark" : "light").png"
    }

    /// 只认扩展根目录里的 png 文件名（不许带路径）
    static func okFile(_ f: String) -> Bool {
        !f.isEmpty && !f.contains("/") && !f.contains("..") && f.lowercased().hasSuffix(".png")
    }
}

/// 内置皮肤（顺序 = 设置里的顺序）。id 对应扩展资源 skin_<id>.json。
/// 第一套「竹熊」：2026-11-22 画师交图（@3x，1170 宽；原图包 zhuxiong_skin.zip），之前是纯色占位图（tools/gen_skin_placeholder.py）。
/// 以后的 猫狗、梅花、木棉、雨景、雪景 同一格式：放 json + 图进 Keyboard/Skins/、加进 gen_pbxproj.py 的 skin_res、在这里加一行。
enum SkinCatalog {
    static let builtIn: [(id: String, name: String)] = [
        ("zhuxiong", "竹熊"),
        ("mumian", "木棉"),        // build-59：字母键每键一张图（画师 2026-11-22 第一版），没有按下键面图（按下叠一层按下色）
    ]
    /// 2026-12-07：内置整图皮肤（PhotoSkin，id 以 photo_ 开头；图是扩展资源 skin_<id>_light/_dark.jpg）。图定了再加，例：("photo_snow", "雪原")
    static let builtInPhotos: [(id: String, name: String)] = [
        ("photo_snow", "雪原"),      // 2026-12-07 用户给的两套整图（1470×1070，浅深各一张）
        ("photo_sunset", "霞光"),
    ]
    /// 设置里的选项：第 0 个是「无」，然后内置皮肤、内置整图皮肤，最后「我的照片」
    static var all: [(id: String, name: String)] { builtIn + builtInPhotos + [("photo", "我的照片")] }   // = PhotoSkin.userId / userName（这个文件只用 Foundation，不引用 PhotoSkin）
    static var choiceNames: [String] { ["无"] + all.map { $0.name } }
    static func index(of id: String) -> Int { (all.firstIndex { $0.id == id }).map { $0 + 1 } ?? 0 }
    static func id(at index: Int) -> String { index >= 1 && index <= all.count ? all[index - 1].id : "" }
    /// 存的值不认识（以后删了某套皮肤）= 无
    static func normalized(_ id: String) -> String { all.contains { $0.id == id } ? id : "" }
}
