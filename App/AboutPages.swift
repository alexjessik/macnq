import SwiftUI
import UIKit

/// build-48（上架预审）：主程序里的离线隐私政策页、开源许可全文页、示例词库。
/// 全部是程序里的固定文字，不联网、不打开网页。

/// 离线隐私政策（与 docs/appstore/隐私政策.md 同一内容，按 App 内显示改写；改政策时两处一起改）
struct PrivacyPolicyView: View {
    struct Part: Identifiable { let title: String; let lines: [String]; var id: String { title } }
    static let sections: [Part] = [
        Part(title: "概述", lines: [
            "念青五笔（包括主程序和“念青五笔”键盘）不收集任何信息，也不联网。",
        ]),
        Part(title: "一、不收集任何信息", lines: [
            "不收集、不保存到本机以外、不上传你输入的任何文字。",
            "不收集姓名、电话、邮箱、位置、通讯录、照片、设备标识符或任何其他个人信息。",
            "不包含广告，不包含任何第三方 SDK、统计或分析工具，不做任何跟踪。",
        ]),
        Part(title: "二、网络", lines: [
            "念青五笔主程序和键盘都不进行任何网络连接，没有服务器，也不提供任何互联网信息服务。",
        ]),
        Part(title: "三、“允许完全访问”（可选）", lines: [
            "日常打字不需要开启“允许完全访问”。仅在使用导入的词库，或让本应用中修改的设置同步到键盘时才需要开启。",
            "开启后，键盘只用它读取你在本应用中导入、保存在本机的词库和设置；不联网，不读取剪贴板，也不收集任何信息。",
        ]),
        Part(title: "四、保存在你设备上的数据", lines: [
            "为了记住你的输入习惯，以下内容只保存在你的设备上、本程序自己的存储空间内，不会离开你的设备：",
            "自造词和调整过的重码顺序；连续输入的词语搭配和拼音选词的先后（用于联想和排序）；常用语、最近使用的表情；各项设置；导入的词库。",
            "删除本程序即可一并删除以上全部数据。",
        ]),
        Part(title: "五、儿童", lines: [
            "本程序不收集任何人的信息，包括儿童。",
        ]),
        Part(title: "六、变更与联系", lines: [
            "如本政策有变更，会随应用更新一并更新本页。",
            "如有疑问，请发邮件至 support@nianqing.net。",
        ]),
    ]

    var body: some View {
        List {
            ForEach(Self.sections) { s in
                Section {
                    ForEach(s.lines, id: \.self) { t in
                        Text(HelpText.indent + t).font(.subheadline)
                    }
                } header: { Text(s.title) }
            }
        }
        .navigationTitle("隐私政策")
    }
}

/// 开源许可全文（MIT 等许可要求随软件附上版权声明和许可声明）
struct LicensesView: View {
    static let mit = """
Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
"""
    struct Item: Identifiable { let title: String; let use: String; let text: String; var id: String { title } }
    static let items: [Item] = [
        Item(title: "pinyin-data（mozillazg）", use: "拼音读音数据（修改后使用）", text:
         "The MIT License (MIT)\n\nCopyright (c) 2016 mozillazg\n\n" + mit),
        Item(title: "jieba 分词词典（Sun Junyi）", use: "空码猜词、重码补词的词语来源之一", text:
         "The MIT License (MIT)\n\nCopyright (c) 2013 Sun Junyi\n\n" + mit),
        Item(title: "THUOCL 清华大学开放中文词库（THUNLP）", use: "空码猜词、重码补词的词语来源之一", text:
         "MIT License\n\nCopyright (c) 2018 THUNLP\n\n" + mit),
        Item(title: "AGID（Kevin Atkinson）", use: "英文单词补全的词形变化", text:
         """
Copyright 2000 by Kevin Atkinson

Permission to use, copy, modify, distribute and sell this database, the associated scripts, the output created form the scripts and its documentation for any purpose is hereby granted without fee, provided that the above copyright notice appears in all copies and that both that copyright notice and this permission notice appear in supporting documentation. Kevin Atkinson makes no representations about the suitability of this array for any purpose. It is provided "as is" without express or implied warranty.

AGID uses the WordNet database:

WordNet 1.6 Copyright 1997 by Princeton University. All rights reserved.

Permission to use, copy, modify and distribute this software and database and its documentation for any purpose and without fee or royalty is hereby granted, provided that you agree to comply with the following copyright notice and statements, including the disclaimer, and that the same appear on ALL copies of the software, database and documentation, including modifications that you make for internal use or for distribution.

THIS SOFTWARE AND DATABASE IS PROVIDED "AS IS" AND PRINCETON UNIVERSITY MAKES NO REPRESENTATIONS OR WARRANTIES, EXPRESS OR IMPLIED. BY WAY OF EXAMPLE, BUT NOT LIMITATION, PRINCETON UNIVERSITY MAKES NO REPRESENTATIONS OR WARRANTIES OF MERCHANTABILITY OR FITNESS FOR ANY PARTICULAR PURPOSE OR THAT THE USE OF THE LICENSED SOFTWARE, DATABASE OR DOCUMENTATION WILL NOT INFRINGE ANY THIRD PARTY PATENTS, COPYRIGHTS, TRADEMARKS OR OTHER RIGHTS.

The name of Princeton University or Princeton may not be used in advertising or publicity pertaining to distribution of the software and/or database. Title to copyright in this software, database and any associated documentation shall at all times remain with Princeton University and LICENSEE agrees to preserve same.
"""),
        Item(title: "12dicts（Alan Beale）", use: "英文单词补全的词表", text: "12dicts by Alan Beale is in the public domain."),
        // 1.0.1：表情候选的中文关键词（Unicode CLDR 49，annotations / annotationsDerived 的 zh、zh_Hant；表情列表另取自 Unicode emoji-test.txt 14.0）
        Item(title: "Unicode CLDR 49（Unicode, Inc.）", use: "候选栏显示表情所用的中文表情名称与关键词；表情面板的表情列表（Unicode emoji-test.txt）", text:
         """
COPYRIGHT AND PERMISSION NOTICE

Copyright © 2001–2026 Unicode, Inc.

Unicode Technical Standard #35, Unicode Locale Data Markup Language
(LDML) made available in this repository is protected by copyright, and
permission must be obtained from Unicode, Inc. prior to any
reproduction, modification, or other use not permitted by the Unicode
Terms of Use <https://www.unicode.org/copyright.html>. Specifically, you
may make copies of this publication and may annotate and translate it
solely for personal or internal business purposes and not for public
distribution, provided that any such permitted copies and modifications
fully reproduce all copyright and other legal notices contained in the
original. You may not make copies of or modifications to this
publication for public distribution, or incorporate it in whole or in
part into any product or publication without the express written
permission of Unicode. Notwithstanding the foregoing, you may within
this repository provide comments and propose changes to this standard
and may make copies/forks solely for such purposes provided that you
reproduce this copyright notice and these terms of use in any such
copy/fork.

All other content in this repo is released under UNICODE LICENSE V3

NOTICE TO USER: Carefully read the following legal agreement. BY
DOWNLOADING, INSTALLING, COPYING OR OTHERWISE USING DATA FILES, AND/OR
SOFTWARE, YOU UNEQUIVOCALLY ACCEPT, AND AGREE TO BE BOUND BY, ALL OF THE
TERMS AND CONDITIONS OF THIS AGREEMENT. IF YOU DO NOT AGREE, DO NOT
DOWNLOAD, INSTALL, COPY, DISTRIBUTE OR USE THE DATA FILES OR SOFTWARE.

Permission is hereby granted, free of charge, to any person obtaining a
copy of data files and any associated documentation (the "Data Files") or
software and any associated documentation (the "Software") to deal in the
Data Files or Software without restriction, including without limitation
the rights to use, copy, modify, merge, publish, distribute, and/or sell
copies of the Data Files or Software, and to permit persons to whom the
Data Files or Software are furnished to do so, provided that either (a)
this copyright and permission notice appear with all copies of the Data
Files or Software, or (b) this copyright and permission notice appear in
associated Documentation.

THE DATA FILES AND SOFTWARE ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY
KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT OF
THIRD PARTY RIGHTS.

IN NO EVENT SHALL THE COPYRIGHT HOLDER OR HOLDERS INCLUDED IN THIS NOTICE
BE LIABLE FOR ANY CLAIM, OR ANY SPECIAL INDIRECT OR CONSEQUENTIAL DAMAGES,
OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS,
WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THE DATA
FILES OR SOFTWARE.

Except as contained in this notice, the name of a copyright holder shall
not be used in advertising or otherwise to promote the sale, use or other
dealings in these Data Files or Software without prior written
authorization of the copyright holder.

SPDX-License-Identifier: Unicode-3.0
"""),
    ]

    var body: some View {
        List {
            Section {
                Text(HelpText.indent + "念青五笔使用了以下第三方数据，按各自的许可附上原文。码表与程序本身不在这些许可范围内。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(Self.items) { it in
                Section {
                    Text(it.use).font(.footnote).foregroundStyle(.secondary)
                    Text(it.text).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                } header: { Text(it.title) }
            }
        }
        .navigationTitle("开源许可")
    }
}

/// 2026-12-06：「键盘启动记录」页（诊断用）——显示键盘写在 App Group 里的 nq_startlog.txt（StartupLog.swift），
/// 可复制、分享（发给开发者）、清空。记录只有键盘启动 / 出现 / 消失的时间、内存、高度，没有打过的字。
struct StartupLogView: View {
    /// build-81：不在 init 里同步读文件（@State 的初值表达式每次重建 View 都会跑）；进页后在后台读，主线程只拿结果
    @State private var text = ""
    /// 显示用的最后 300 行，一行一个 Text（List 懒加载）。build-80 以前是一整块 400 行的 Text + textSelection，
    /// 记录变长（心跳每 0.5 秒一行，文件到 96KB）后打开页面要排好几秒
    @State private var lines: [String] = []
    @State private var loading = true
    @State private var sharing = false
    @State private var copied = false
    /// build-79：极简键盘（诊断）开关，写 App Group（StartupLog.minimalKey），默认关
    @State private var minimal = StartupLog.minimalEnabled
    /// build-84：极简键盘高度对照
    @State private var hmode = StartupLog.minimalHeightMode
    var body: some View {
        List {
            Section {
                Toggle("极简键盘（诊断）", isOn: $minimal)
                    .onChange(of: minimal) { v in StartupLog.minimalEnabled = v }
                if minimal {
                    Picker("极简键盘高度", selection: $hmode) {
                        Text("固定约束").tag(0)
                        Text("不加约束").tag(1)
                        Text("自适应").tag(2)
                        Text("999 优先级").tag(3)
                    }
                    .onChange(of: hmode) { v in StartupLog.minimalHeightMode = v }
                }
            } footer: {
                Text("开启后，念青五笔弹出时只显示一块空白键盘和“切换键盘”按钮：不载入码表、词库、皮肤和学习记录，不读取输入框和剪贴板，只写启动记录。用来判断某个 App 里键盘卡住是不是键盘本身引起的。需开启“允许完全访问”才生效；关掉同一个 App 再打开输入框即可换成极简键盘。诊断完请关闭，恢复正常打字。")
            }
            Section {
                Text("记录键盘每次启动、出现、收起的时间、内存和高度，用来排查键盘卡住、弹不出来等问题。不含任何输入的文字。键盘需开启“允许完全访问”才会写到这里。")
                    .font(.footnote).foregroundStyle(.secondary)
                HStack {
                    Button("刷新") { copied = false; Task { await load() } }
                    Spacer()
                    Button(copied ? "已复制" : "复制全部") { UIPasteboard.general.string = text; copied = true }
                        .disabled(text.isEmpty)
                    Spacer()
                    Button("分享") { sharing = true }.disabled(text.isEmpty)
                    Spacer()
                    Button("清空", role: .destructive) { StartupLog.clear(); text = ""; lines = [] }
                }
                .buttonStyle(.borderless)
            }
            Section {
                if loading {
                    Text("正在读取…").foregroundStyle(.secondary)
                } else if text.isEmpty {
                    Text("还没有记录。请确认已开启“允许完全访问”，然后用一次键盘再回来刷新。").foregroundStyle(.secondary)
                } else {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                        Text(l).font(.system(.caption2, design: .monospaced))
                    }
                }
            } footer: {
                if !loading && !text.isEmpty { Text("只显示最后 300 行；「复制全部」「分享」是整份记录。") }
            }
        }
        .navigationTitle("键盘启动记录")
        .task { await load() }
        .sheet(isPresented: $sharing) { ActivitySheet(items: [text]) }
    }
    /// 后台读文件、切最后 300 行，回主线程一次性赋值
    private func load() async {
        let (t, ls) = await Task.detached(priority: .userInitiated) { () -> (String, [String]) in
            let t = StartupLog.read()
            return (t, t.split(separator: "\n", omittingEmptySubsequences: true).suffix(300).map(String.init))
        }.value
        await MainActor.run { text = t; lines = ls; loading = false }
    }
}

/// iOS 15 没有 ShareLink：用系统分享面板
struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// build-49（用户 2026-11-07 18:38）：「查看示例词库」页——列出 SampleDict.words 全部词条（左列词、右列编码，编码等宽字体右对齐），可滚动。
/// 只读，不改词库内容。放在 enum SampleDict 前面：tools/test/sample/extract.py 从 enum SampleDict 取到文件末尾（只能是 Foundation 代码）。
struct SampleDictView: View {
    var body: some View {
        List {
            Section {
                ForEach(Array(SampleDict.words.enumerated()), id: \.offset) { _, w in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(w.0)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(w.1)
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                // 一号词库可改名（build-49）：用现在的名字；默认 = “导入到一号词库，在「码表」中选择「一号词库」并开启“允许完全访问”后可用。”
                let n = NqTable.label(SampleDict.slot)
                Text("导入到\(n)，在「码表」中选择「\(n)」并开启“允许完全访问”后可用。")
                    .textCase(nil)
            } footer: {
                Text("共 \(SampleDict.words.count) 条，编码均为四个小写字母。")
            }
        }
        .navigationTitle("示例词库")
    }
}

/// 示例词库（用户 2026-11-07 定，17:22 扩充为 23 条：自写词、古诗词、中英数字混合词；全部四个小写字母编码，仍是“四码词库”）。
/// 主测试码 qqqw～qqqt 在内置 86、98 码表都是空码（qqqq 是“金”，所以从 qqqw 起）；其余编码可与内置码表重码。
/// 按普通 TXT 导入同一条路（ImportDict.parse / save），导入到一号词库。
enum SampleDict {
    static let slot = 1
    static let text = """
# 念青五笔示例词库（导入到一号词库；在设置「码表」中选择「一号词库」后可用）
测试导入\tqqqw
念青示例\tqqqe
示例词库\tqqqr
导入成功\tqqqt
但愿人长久，千里共婵娟\tdrcj
海上生明月，天涯共此时\thssm
举杯邀明月，对影成三人\tjbym
金风玉露一相逢，便胜却人间无数\tjfyl
两情若是久长时，又岂在朝朝暮暮\tlqrs
有朋自远方来，不亦乐乎\typzy
晚来天欲雪，能饮一杯无\twlty
绿蚁新醅酒，红泥小火炉\tlyxp
明月几时有，把酒问青天\tmyjs
春花秋月何时了\tchqy
人生得意须尽欢\trsdy
劝君更尽一杯酒\tqjgj
海内存知己，天涯若比邻\thncz
念青五笔iOS版\tnqwb
卡拉OK\tklok
AI绘画\taihh
3D打印\tsddy
5G网络\twgwl
WiFi密码\twfmm
"""
    static let words = [
        ("测试导入", "qqqw"),
        ("念青示例", "qqqe"),
        ("示例词库", "qqqr"),
        ("导入成功", "qqqt"),
        ("但愿人长久，千里共婵娟", "drcj"),
        ("海上生明月，天涯共此时", "hssm"),
        ("举杯邀明月，对影成三人", "jbym"),
        ("金风玉露一相逢，便胜却人间无数", "jfyl"),
        ("两情若是久长时，又岂在朝朝暮暮", "lqrs"),
        ("有朋自远方来，不亦乐乎", "ypzy"),
        ("晚来天欲雪，能饮一杯无", "wlty"),
        ("绿蚁新醅酒，红泥小火炉", "lyxp"),
        ("明月几时有，把酒问青天", "myjs"),
        ("春花秋月何时了", "chqy"),
        ("人生得意须尽欢", "rsdy"),
        ("劝君更尽一杯酒", "qjgj"),
        ("海内存知己，天涯若比邻", "hncz"),
        ("念青五笔iOS版", "nqwb"),
        ("卡拉OK", "klok"),
        ("AI绘画", "aihh"),
        ("3D打印", "sddy"),
        ("5G网络", "wgwl"),
        ("WiFi密码", "wfmm")
    ]
}
