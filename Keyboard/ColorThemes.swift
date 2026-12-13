import Foundation

// Colour keyboard themes "Rainbow" (style value 4) and "Aurora" (style value 5).
//
// This file is shared by the Wubi, Pinyin and Cangjie keyboards and must stay byte-for-byte
// identical in all three repositories (change one, copy to the other two). It only uses Foundation,
// so the main app, the keyboard extension and the Linux unit test (tools/test/colorthemes) all build it.
//
// Source of truth: ios_chinese_keyboard_theme_colors_v1.1.json (schema 1.1), themes "Rainbow" and
// "Aurora" only; a copy lives at tools/test/colorthemes/theme_colors_v1.1.json and the unit test checks
// every constant below against it, plus WCAG contrast >= 4.5:1 of each letter colour on letterKeyBackground.
//
// Colours are 0xRRGGBB; glowColor is 0xRRGGBBAA (alpha 00 = no glow).
// Stored style values (unchanged for existing users): 0 classic, 1 pink, 2 ocean, 3 custom, 4 rainbow, 5 aurora.
// Both colour themes follow the system light / dark appearance, like classic. A selected skin pack wins
// over them (no stacking): the keyboard then uses classic as the base colours.

/// One appearance (light or dark) of a colour theme. Field names match the JSON keys.
struct ColorThemeVariant: Equatable {
    let keyboardBackground: UInt32
    let letterKeyBackground: UInt32
    let functionKeyBackground: UInt32
    let pressedStateBackground: UInt32
    /// Letter colours for QWERTY columns 1...10, left to right (index 0 = column 1).
    let columnLetterColors: [UInt32]
    /// Small digits / symbols in the top-right corner of letter keys.
    let numberColor: UInt32
    /// Function key glyphs and text (shift, delete, 123, space label, symbol pages, candidate bar icons).
    let functionIconColor: UInt32
    /// Return key only (the theme accent).
    let returnKeyBackground: UInt32
    let returnIconColor: UInt32
    let candidateBarBackground: UInt32
    let candidateTextColor: UInt32
    /// Background behind the first (highlighted) candidate.
    let candidateSelectedHighlight: UInt32
    /// Input code shown above / beside the candidates.
    let codeTextColor: UInt32
    /// Long-press popup.
    let popupBackground: UInt32
    let selectedColor: UInt32
    /// Full-width / half-width corner labels in the long-press popup.
    let fullWidthLabelColor: UInt32
    let halfWidthLabelColor: UInt32
    /// Letter glow (0xRRGGBBAA); radius in design px. Alpha 0 or radius 0 = no glow.
    let glowColor: UInt32
    let glowRadiusPx: Int

    var hasGlow: Bool { glowColor & 0xFF != 0 && glowRadiusPx > 0 }
}

struct ColorThemePair: Equatable {
    let light: ColorThemeVariant
    let dark: ColorThemeVariant
    func variant(dark d: Bool) -> ColorThemeVariant { d ? dark : light }
}

enum ColorThemes {
    static let rainbowStyle = 4
    static let auroraStyle = 5

    /// Display order of the style list (stored values): classic, pink, ocean, rainbow, aurora, custom.
    static let styleOrder = [0, 1, 2, 4, 5, 3]
    /// Highest stored style value.
    static let maxStyle = 5

    /// Stored value -> valid value (unknown values fall back to 0 = classic).
    static func normalizedStyle(_ v: Int) -> Int { (0...maxStyle).contains(v) ? v : 0 }

    /// True for the colour themes (4, 5).
    static func isColorStyle(_ v: Int) -> Bool { v == rainbowStyle || v == auroraStyle }

    /// True when the style follows the system light / dark appearance (classic and the colour themes).
    static func followsSystem(_ v: Int) -> Bool { v == 0 || isColorStyle(v) }

    static func pair(style v: Int) -> ColorThemePair? {
        switch v {
        case rainbowStyle: return rainbow
        case auroraStyle: return aurora
        default: return nil
        }
    }

    static func variant(style v: Int, dark: Bool) -> ColorThemeVariant? { pair(style: v)?.variant(dark: dark) }

    /// 9-key layout: keys 2...9 (ABC ... WXYZ) take these 1-based full-keyboard columns.
    static let t9KeyColumnMap = [1, 2, 4, 5, 6, 7, 9, 10]

    /// 0-based column of a 9-key letter key (digit 2...9); nil for anything else.
    static func t9Column(digit: Int) -> Int? {
        guard digit >= 2, digit <= 9 else { return nil }
        return t9KeyColumnMap[digit - 2] - 1
    }

    /// 0-based column of a letter on the 26-key layout. Rows are aligned to the top row's columns:
    /// Q W E R T Y U I O P = 0...9, A S D F G H J K L = 0...8, Z X C V B N M = 1...7.
    static func letterColumn(_ c: Character) -> Int? {
        let lower = Character(c.lowercased())
        for (row, offset) in rows {
            if let i = row.firstIndex(of: lower) { return row.distance(from: row.startIndex, to: i) + offset }
        }
        return nil
    }
    private static let rows: [(String, Int)] = [("qwertyuiop", 0), ("asdfghjkl", 0), ("zxcvbnm", 1)]

    /// 0xRRGGBB -> (r, g, b) in 0...1.
    static func rgb(_ hex: UInt32) -> (r: Double, g: Double, b: Double) {
        (Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }

    /// WCAG 2.x relative luminance of 0xRRGGBB.
    static func luminance(_ hex: UInt32) -> Double {
        func ch(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let c = rgb(hex)
        return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b)
    }

    /// WCAG contrast ratio of two 0xRRGGBB colours (1...21).
    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// Rainbow (stored style value 4).
    static let rainbow = ColorThemePair(
        light: ColorThemeVariant(
            keyboardBackground: 0xE4E2EA,
            letterKeyBackground: 0xFFFFFF,
            functionKeyBackground: 0xCFCCD8,
            pressedStateBackground: 0xBDB9C8,
            columnLetterColors: [0xB4233B, 0xB94B1C, 0x946000, 0x477A16, 0x087A4B,
                                 0x087B80, 0x145FA8, 0x304FAF, 0x6243B5, 0x8138A8],
            numberColor: 0x626779,
            functionIconColor: 0x343847,
            returnKeyBackground: 0x6243B5,
            returnIconColor: 0xFFFFFF,
            candidateBarBackground: 0xFBFAFD,
            candidateTextColor: 0x242633,
            candidateSelectedHighlight: 0xE3E8F4,
            codeTextColor: 0x343847,
            popupBackground: 0xFFFFFF,
            selectedColor: 0xE6DEFF,
            fullWidthLabelColor: 0x6243B5,
            halfWidthLabelColor: 0x555B6C,
            glowColor: 0x00000000, glowRadiusPx: 0),
        dark: ColorThemeVariant(
            keyboardBackground: 0x11131D,
            letterKeyBackground: 0x202231,
            functionKeyBackground: 0x292B38,
            pressedStateBackground: 0x3A3D50,
            columnLetterColors: [0xFF777F, 0xFF9A63, 0xFFC15F, 0xC9E875, 0x65DFA7,
                                 0x55DDE0, 0x65BDF8, 0x789BFF, 0xA18BFF, 0xC18AFF],
            numberColor: 0xAEB4C8,
            functionIconColor: 0xD7DAE5,
            returnKeyBackground: 0x7C5CFA,
            returnIconColor: 0xFFFFFF,
            candidateBarBackground: 0x202231,
            candidateTextColor: 0xF4F5FA,
            candidateSelectedHighlight: 0x3A3D50,
            codeTextColor: 0xD7DAE5,
            popupBackground: 0x292B3B,
            selectedColor: 0x7C5CFA,
            fullWidthLabelColor: 0xFFFFFF,
            halfWidthLabelColor: 0xD7DAE5,
            glowColor: 0x00000000, glowRadiusPx: 0))

    /// Aurora (stored style value 5).
    static let aurora = ColorThemePair(
        light: ColorThemeVariant(
            keyboardBackground: 0xE3E7F1,
            letterKeyBackground: 0xFFFFFF,
            functionKeyBackground: 0xCBD1DF,
            pressedStateBackground: 0xB9C0D1,
            columnLetterColors: [0xA7472F, 0x98530F, 0x806000, 0x4D741B, 0x08734E,
                                 0x08717D, 0x175E9C, 0x3E56A5, 0x654AA8, 0x7B3FA0],
            numberColor: 0x656F89,
            functionIconColor: 0x374158,
            returnKeyBackground: 0x8055E8,
            returnIconColor: 0xFFFFFF,
            candidateBarBackground: 0xFFFFFF,
            candidateTextColor: 0x242B3B,
            candidateSelectedHighlight: 0xE7EAF7,
            codeTextColor: 0x374158,
            popupBackground: 0xFFFFFF,
            selectedColor: 0xE9E1FF,
            fullWidthLabelColor: 0x6248B2,
            halfWidthLabelColor: 0x505A70,
            glowColor: 0x00000000, glowRadiusPx: 0),
        dark: ColorThemeVariant(
            keyboardBackground: 0x081326,
            letterKeyBackground: 0x17243A,
            functionKeyBackground: 0x26334A,
            pressedStateBackground: 0x394963,
            columnLetterColors: [0xFFC1A7, 0xFFD39B, 0xFFE3A0, 0xD7E8A8, 0x8FE2C5,
                                 0x76DDEB, 0x83C9FF, 0x9AB8FF, 0xB3A0FF, 0xD1A0FF],
            numberColor: 0xD4DDF0,
            functionIconColor: 0xE8EDFA,
            returnKeyBackground: 0x8055E8,
            returnIconColor: 0xFFFFFF,
            candidateBarBackground: 0x18243A,
            candidateTextColor: 0xF6F7FC,
            candidateSelectedHighlight: 0x35435F,
            codeTextColor: 0xE8EDFA,
            popupBackground: 0x263550,
            selectedColor: 0x8055E8,
            fullWidthLabelColor: 0xFFFFFF,
            halfWidthLabelColor: 0xE8EDFA,
            glowColor: 0x69CFFFFF, glowRadiusPx: 4))
}
