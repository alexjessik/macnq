import Foundation

/// 2026-12-13（用户）念青拼音加回「一号 / 二号词库」（自定义码表，同五笔 NqTable 一号、二号）。
/// 五笔版的导入词库要一个内置 .MB 垫底（Core/nqcore.c nq_open 读码表，再把导入的词整套替换进去，mb_replace_main）；
/// 念青拼音包里不带任何 .MB（cac8a22），所以这里在内存里拼一个最小的“空底”：
///   码长 4、码元 a～y、万能键 z、没有造词规则、没有字符集、只有一条占位词（a 啊，导入后被整套替换、看不到）。
/// 不含任何五笔数据。键盘选一号 / 二号词库时写到自己的文件夹（内容不变就不重写），交给 nq_open；
/// 导入文件头（[NQIMPORT] v=2 max / mode / rules）照常改码长、码元（z 出现在编码里就成码元）、造词规则——和五笔版一号 / 二号词库同一套 C 代码。
/// 只用 Foundation（单元测试 tools/test/slotbase：Swift 生成的字节 = tools/test/slotbase/gen.py，再用 C 引擎跑导入用例）。
enum SlotBase {
    static let fileName = "NqSlotBase.mb"

    static func data() -> Data {
        var d = Data()
        func u16(_ v: Int) { d.append(UInt8(v & 0xFF)); d.append(UInt8((v >> 8) & 0xFF)) }
        func u32(_ v: Int) { u16(v & 0xFFFF); u16((v >> 16) & 0xFFFF) }
        let nsec = 7
        let sec1 = 0x1C + nsec * 16, sec1Size = 0x16A
        let sec7 = sec1 + sec1Size
        let entry: [Int] = [1, 0x61, 1, 0x554A]          // 码 a → 啊（占位）
        // 文件头：签名 "95.0"（UTF-16LE），0x14 = 节数
        for c in "95.0".utf16 { u16(Int(c)) }
        while d.count < 0x14 { d.append(0) }
        u32(nsec)
        while d.count < 0x1C { d.append(0) }
        // 节表：id、偏移、大小、保留（2～6 节是空的）
        for id in 1...nsec {
            u32(id)
            u32(id == 1 ? sec1 : sec7)
            u32(id == 1 ? sec1Size : id == 7 ? entry.count * 2 : 0)
            u32(0)
        }
        // 第 1 节 MBDESC：名称（128 个 UTF-16）、码长、码元个数、码元、万能键、规则数
        let base = d.count
        for c in "NqSlotBase".utf16 { u16(Int(c)) }
        while d.count < base + 256 { d.append(0) }
        u16(4)
        let keys = Array("abcdefghijklmnopqrstuvwxy".utf16)
        u16(keys.count)
        for k in keys { u16(Int(k)) }
        while d.count < base + 358 { d.append(0) }
        u16(0x7A)                                        // 万能键 z
        u16(0)                                           // 没有造词规则
        // 第 7 节：词条
        for v in entry { u16(v) }
        return d
    }

    /// 写到 dir/NqSlotBase.mb（已有且内容一样就不写），返回路径
    static func write(to dir: URL) -> URL? {
        let u = dir.appendingPathComponent(fileName)
        let want = data()
        if let have = try? Data(contentsOf: u), have == want { return u }
        do { try want.write(to: u, options: .atomic) } catch { return nil }
        return u
    }
}

/// 2026-12-13（用户）念青拼音九宫格跟方案走：选一号 / 二号词库（C 码表引擎开着）时走码表九宫格——
/// 照五笔九宫格（Core/nqt9.c nq_t9w_*，Core 不改）：数字键 → 字母组展开成码表里有的编码、候选按码表与词序、左栏 = 可能的编码、编码栏 = 第一个编码；
/// 选回全拼 / 双拼仍走 nqpy（Core/nqpy.c）。五笔版（pinyinOnly = false）不经这里的判断，结果同原来。只用 Foundation（单元测试 tools/test/slotbase）。
enum SlotT9 {
    /// true = 九宫格走码表（念青拼音 + 选着一号 / 二号词库）
    static func usesTable(pinyinOnly: Bool, pinyinTable: Bool) -> Bool { pinyinOnly && !pinyinTable }
    /// 码表九宫格最多几位数字，再按数字先上屏第一个候选：五笔固定 4（原样）；念青拼音词库按词库码长，限 1～8（编码取回缓冲 8 位）
    static func maxDigits(pinyinOnly: Bool, maxCodes: Int) -> Int { pinyinOnly ? min(max(maxCodes, 1), 8) : 4 }
}
