import Foundation

/// 2026-12-07（用户定）：候选栏计算器。打「23*4=」照常上屏，算出的结果只作候选，点了才补上「92」。
/// 只认光标前紧挨着「=」的一段算式：数字、小数点、+ - * / × ÷ ( ) %，全角 ＋－＊／（）％ 也认；
/// 至少要有一个运算符；算不出（除以 0、括号不配对、太长）就不出。
enum Calc {
    static let maxLen = 60

    /// 刚上屏的文字以「=」/「＝」结尾（只有这时才去算）
    static func endsWithEquals(_ s: String) -> Bool { s.last == "=" || s.last == "＝" }

    /// 2026-12-10（用户：一键一键打「23*4=」不出结果）：上屏「=」后拿哪段文字去算。
    /// cur = 上屏后马上读到的光标前文字（有的宿主 insertText 后还没更新 = 还是上屏前的样子，或读不到 nil）；
    /// pre = 上屏前读到的；emitted = 这次上屏的文字；tail = 键盘自己记的最近上屏（读不到光标前文字时兜底）。
    static func context(cur: String?, pre: String?, emitted: String, tail: String) -> String {
        if let c = cur, endsWithEquals(c) { return c }                 // 代理当场更新了
        if let p = pre, !p.isEmpty || cur != nil { return p + emitted } // 代理还没更新：上屏前 + 这次上屏
        return tail                                                    // 都读不到：用自己记的
    }

    /// 上屏后的结果候选：nil = 不出
    static func resultAfterCommit(cur: String?, pre: String?, emitted: String, tail: String) -> String? {
        guard endsWithEquals(emitted) else { return nil }
        return result(before: context(cur: cur, pre: pre, emitted: emitted, tail: tail))
    }

    /// before = 光标前的文字（含刚上屏的「=」或「＝」）。返回要补上的结果，nil = 不出
    static func result(before: String) -> String? {
        var s = Substring(before)
        guard let last = s.last, last == "=" || last == "＝" else { return nil }
        s = s.dropLast()
        var expr: [Character] = []
        for ch in s.reversed() {
            guard let c = normalize(ch) else { break }
            expr.insert(c, at: 0)
            if expr.count > maxLen { return nil }
        }
        while let f = expr.first, f == " " { expr.removeFirst() }
        guard expr.contains(where: { $0.isNumber }),
              expr.dropFirst().contains(where: { "+-*/%".contains($0) }) else { return nil }
        var p = Parser(chars: expr.filter { $0 != " " })
        guard let v = p.expr(), p.i == p.chars.count, v.isFinite else { return nil }
        return format(v)
    }

    /// 2026-12-10（用户 21:31）：不打「=」也出结果。光标前文字以 =/＝ 结尾时同 result；否则末尾一段算式要算得出、
    /// 末字是数字 / ) / %，且有真正的二元运算符（运算符前面是数字、) 或 %；开头的负号不算）。光杆数字、
    /// 日期 / 电话（只用同一种 - 或 / 连起来的三段及以上数字，如 2026-12-10、138-1234-5678、2026/12/10）不出。
    static func live(before: String) -> String? {
        if endsWithEquals(before) { return result(before: before) }
        var expr: [Character] = []
        for ch in before.reversed() {
            guard let c = normalize(ch) else { break }
            expr.insert(c, at: 0)
            if expr.count > maxLen { return nil }
        }
        let e = expr.filter { $0 != " " }
        guard let last = e.last, last.isNumber || last == ")" || last == "%" else { return nil }
        var ops: [Character] = []
        for (i, c) in e.enumerated() where i > 0 && "+-*/".contains(c) {
            let p = e[i - 1]
            if p.isNumber || p == ")" || p == "%" { ops.append(c) }
        }
        guard !ops.isEmpty else { return nil }
        if ops.count >= 2, let f = ops.first, f == "-" || f == "/", ops.allSatisfy({ $0 == f }), !e.contains("(") { return nil }
        // 原文是全角 ＝ 以外的情况交给 result（补一个 = 算）
        return result(before: String(e) + "=")
    }

    /// 点结果候选时上屏什么：光标前已经是 = / ＝ 就只补结果，否则补「=结果」
    static func insertion(result r: String, before: String) -> String { endsWithEquals(before) ? r : "=" + r }

    private static func normalize(_ ch: Character) -> Character? {
        switch ch {
        case "0"..."9", ".", "+", "-", "*", "/", "(", ")", "%", " ": return ch
        case "０"..."９":
            let v = ch.unicodeScalars.first!.value - 0xFF10
            return Character(String(v))
        case "×", "＊": return "*"
        case "÷", "／": return "/"
        case "＋": return "+"
        case "－", "−": return "-"
        case "（": return "("
        case "）": return ")"
        case "％": return "%"
        case "．": return "."
        default: return nil
        }
    }

    static func format(_ v: Double) -> String {
        if abs(v) < 1e15, v == v.rounded() { return String(Int64(v)) }
        var t = String(format: "%.10g", v)
        if t.contains("e") { return t }
        if t.contains(".") {
            while t.hasSuffix("0") { t.removeLast() }
            if t.hasSuffix(".") { t.removeLast() }
        }
        return t
    }

    /// 加减 < 乘除取余 < 一元正负 < 百分号 / 括号
    private struct Parser {
        let chars: [Character]
        var i = 0
        init(chars: [Character]) { self.chars = chars }
        mutating func peek() -> Character? { i < chars.count ? chars[i] : nil }
        mutating func expr() -> Double? {
            guard var v = term() else { return nil }
            while let c = peek(), c == "+" || c == "-" {
                i += 1
                guard let r = term() else { return nil }
                v = c == "+" ? v + r : v - r
            }
            return v
        }
        mutating func term() -> Double? {
            guard var v = unary() else { return nil }
            while let c = peek(), c == "*" || c == "/" {
                i += 1
                guard let r = unary() else { return nil }
                if c == "/" { if r == 0 { return nil }; v /= r } else { v *= r }
            }
            return v
        }
        mutating func unary() -> Double? {
            if let c = peek(), c == "-" || c == "+" {
                i += 1
                guard let v = unary() else { return nil }
                return c == "-" ? -v : v
            }
            return postfix()
        }
        mutating func postfix() -> Double? {
            guard var v = atom() else { return nil }
            while peek() == "%" { i += 1; v /= 100 }
            return v
        }
        mutating func atom() -> Double? {
            if peek() == "(" {
                i += 1
                guard let v = expr(), peek() == ")" else { return nil }
                i += 1
                return v
            }
            let start = i
            while let c = peek(), c.isNumber || c == "." { i += 1 }
            guard i > start else { return nil }
            let t = String(chars[start..<i])
            guard t.filter({ $0 == "." }).count <= 1, t != "." else { return nil }
            return Double(t)
        }
    }
}

/// 2026-12-10：键盘自己上屏过的文字的末尾（最多 limit 个字），给计算器在读不到光标前文字时兜底。
/// 上屏追加；退格去掉最后一个字；挪光标 / 宿主改了文字 / 键盘重新出现时清空或按读到的光标前文字重设。
struct CalcTail {
    static let limit = 80
    private(set) var text = ""
    mutating func append(_ s: String) {
        text += s
        if text.count > Self.limit { text = String(text.suffix(Self.limit)) }
    }
    mutating func backspace() { if !text.isEmpty { text.removeLast() } }
    mutating func reset() { text = "" }
    mutating func set(_ s: String) { text = String(s.suffix(Self.limit)) }
}
