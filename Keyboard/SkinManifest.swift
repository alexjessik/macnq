import Foundation

/// 1.0.1 皮膚框架（交接說明 三 E）。這一文件只用 Foundation：皮膚清單（skin_<id>.json）的格式、解析、取部件；
/// 鍵盤和主程式都編譯（主程式設定頁列出內置皮膚的名字）。把圖貼到鍵盤上的是 Keyboard/Skin.swift（UIKit）。單元測試 tools/test/skin/main.swift。
///
/// 一套皮膚 = 鍵盤擴展資源裏的一個 skin_<id>.json + 若干 PNG（都放在 Keyboard/Skins/，加進 tools/gen_pbxproj.py 的 skin_res，打包時平鋪在擴展根目錄）。
/// json 格式：
///   { "id": "zhuxiong", "name": "竹熊",
///     "light": { "keyboardBg": "x.png", "candBarBg": "x.png", "spaceKey": "x.png", "returnKey": "x.png",
///                "letterTile": "x.png", "funcTile": "x.png", "pressedKey": "x.png", "pressed": "#RRGGBB[AA]", "keyText": "#RRGGBB[AA]",
///                "keyboardColor": "#RRGGBB"（可選：鍵盤底用純色，不要 keyboardBg 圖；build-60） },
///     "dark":  { …同上… },
///     "t9Keys": { "light": { "2": "x.png", … }, "dark": { … } } }      ← 九宮格每鍵一張圖：預留，現在只解析不顯示
/// 每個部件分淺色 / 深色兩版；哪一版缺哪個部件，就用當前界面風格（經典 / 粉 / 藍 / 自定義）原來的樣子——不拿另一版來頂。
/// 圖都按 @3x 讀（1170 px 寬 = 390 pt）。鍵面（字母鍵 / 功能鍵 / 按下 / 回車）九宮格拉伸，四角各 10pt 不拉；
/// 空格鍵左右各 32pt（96 px）是純色、可拉的只在兩邊，中間畫不拉（畫師 colors.txt）。背景、候選欄背景鋪滿。
/// 「無」（預設，存儲鍵 skinPack = ""）時鍵盤完全是原來的樣子。
enum SkinPart: String, CaseIterable {
    case keyboardBg      // 鍵盤整體背景（鋪滿，不平鋪）
    case candBarBg       // 候選欄背景（鋪滿）
    case spaceKey        // 空格鍵圖（拉伸鋪滿鍵）
    case returnKey       // 回車鍵圖（拉伸鋪滿鍵）
    case letterTile      // 字母鍵鍵面（九宮格拉伸：四角各 10pt 不拉，中間拉）
    case funcTile        // 功能鍵鍵面（同上）
    case pressedKey      // 按下時的鍵面（同上；缺 = 原圖變淡露出按下色）
}

struct SkinRGBA: Equatable {
    let r: Double, g: Double, b: Double, a: Double
    /// "#RRGGBB" 或 "#RRGGBBAA"（# 可省），不對 = nil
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
    /// build-60（用户 2026-11-22）：鍵盤整體底色（純色，代替 keyboardBg 圖；兩者都有時用圖）。木棉：淺 #FCE7CB、深 #4F3A2B
    var keyboardColor: SkinRGBA?
    var t9Keys: [String: String] = [:]      // 預留
    var isEmpty: Bool { images.isEmpty && pressed == nil && keyText == nil && keyboardColor == nil }
}

struct SkinManifest: Equatable {
    let id: String
    let name: String
    let light: SkinVariant
    let dark: SkinVariant
    /// build-60 二改（用户 2026-11-22 14:13）：空格畫出來時是否藏輸入法名字（念青五筆 等）。木棉 true（滿鍵花枝）；
    /// 竹熊等預設 false：熊貓在中間、名字照常在右下角
    var spaceHideName = false

    func variant(dark d: Bool) -> SkinVariant { d ? dark : light }
    /// 清單裏提到的全部圖片文件名（打包檢查用）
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

    /// 字母鍵每鍵一張圖（木棉起）：不寫在 json 裏，按文件名找 skin_<id>_key_<a～z>_<light|dark>.png，
    /// 有就用它，沒有就回退到 letterTile。大小寫同一張。竹熊等沒有每鍵圖的皮膚行為不變。
    static let letters: [Character] = Array("abcdefghijklmnopqrstuvwxyz")
    static func letterKeyFile(id: String, letter: Character, dark: Bool) -> String {
        "skin_\(id)_key_\(letter)_\(dark ? "dark" : "light").png"
    }

    /// 只認擴展根目錄裏的 png 文件名（不許帶路徑）
    static func okFile(_ f: String) -> Bool {
        !f.isEmpty && !f.contains("/") && !f.contains("..") && f.lowercased().hasSuffix(".png")
    }
}

/// 內置皮膚（順序 = 設定裏的順序）。id 對應擴展資源 skin_<id>.json。
/// 第一套「竹熊」：2026-11-22 畫師交圖（@3x，1170 寬；原圖包 zhuxiong_skin.zip），之前是純色佔位圖（tools/gen_skin_placeholder.py）。
/// 以後的 貓狗、梅花、木棉、雨景、雪景 同一格式：放 json + 圖進 Keyboard/Skins/、加進 gen_pbxproj.py 的 skin_res、在這裏加一行。
enum SkinCatalog {
    static let builtIn: [(id: String, name: String)] = [
        ("zhuxiong", "竹熊"),
        ("mumian", "木棉"),        // build-59：字母鍵每鍵一張圖（畫師 2026-11-22 第一版），沒有按下鍵面圖（按下疊一層按下色）
    ]
    /// 2026-12-07：內置整圖皮膚（PhotoSkin，id 以 photo_ 開頭；圖是擴展資源 skin_<id>_light/_dark.jpg）
    static let builtInPhotos: [(id: String, name: String)] = [
        ("photo_snow", "雪原"),      // 2026-12-07 用户給的兩套整圖（1470×1070，淺深各一張）
        ("photo_sunset", "霞光"),
    ]
    /// 設定裏的選項：第 0 個是「無」，然後內置皮膚、內置整圖皮膚，最後「我的照片」
    static var all: [(id: String, name: String)] { builtIn + builtInPhotos + [("photo", "我的照片")] }   // = PhotoSkin.userId / userName（這個文件只用 Foundation，不引用 PhotoSkin）
    static var choiceNames: [String] { ["無"] + all.map { $0.name } }
    static func index(of id: String) -> Int { (all.firstIndex { $0.id == id }).map { $0 + 1 } ?? 0 }
    static func id(at index: Int) -> String { index >= 1 && index <= all.count ? all[index - 1].id : "" }
    /// 存的值不認識（以後刪了某套皮膚）= 無
    static func normalized(_ id: String) -> String { all.contains { $0.id == id } ? id : "" }
}
