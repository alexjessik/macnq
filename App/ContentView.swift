import SwiftUI
import UIKit
import Foundation
import UniformTypeIdentifiers
import PhotosUI

/// 主程序：设置（全屏，和键盘里同一套）、使用说明、试打框；键盘还没添加时首页先显示“添加键盘”引导。
/// 真正的输入法在“键盘扩展”（Keyboard 文件夹）里。
///
/// build-19（用户 2026-10-21）：
///  - 首页主要入口改成全屏「设置」（SharedSettings.swift 的分组，和键盘里的设置共用 App Group 设置）。
///  - 原来的「打开本程序的设置页」按钮：UIApplication.openSettingsURLString 打开的是系统设置里**念青五笔自己的那一页**，
///    那一页只放 App 自己声明的权限 / Settings.bundle 和（App Store 版）键盘开关；念青五笔没有 Settings.bundle、
///    不要完全访问，那一页几乎是空的；TrollStore 安装的 App 系统设置往往不给它建这一页，于是直接停在设置首页——
///    所以用户看到的是和念青五笔无关的系统设置。现在改成“添加键盘”引导，按钮只是“去系统设置”的辅助，路径写明。
///  - build-48（上架预审）：不再读系统偏好 AppleKeyboards 检测键盘是否已添加（不是公开约定的接口，隐私清单也说不清原因），
///    首页「添加键盘」引导改为常驻；设置页底部仍留一行「键盘未出现？查看添加方法」。
///  - build-48：首页加「隐私政策」「开源许可」（离线页面，AboutPages.swift）。
///  - 底部只留版本号（淡色小字），以前那段数据来源说明移到使用说明的“数据和许可”。
///  - build-53：底部版本号去掉；「关于」行（码表名 + 版本）在「开源许可」下面；设置页不再有「关于」组。
struct ContentView: View {
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.scenePhase) private var phase
    @State private var aboutTick = 0     // build-53：关于行（码表名）刷新

    var body: some View {
        // build-35：最低 iOS 15.0——NavigationStack 是 iOS 16 才有的，改用 NavigationView（.stack 样式，iPad 上也是单栏推入）
        NavigationView {
          // build-50（用户 2026-11-08 19:41）：试打框里用地球键从系统拼音 / English 切到念青五笔时，念青键盘比原键盘高，
          // SwiftUI 列表只在键盘第一次弹出时把输入框滚到键盘上方，键盘变高时不再滚，输入框被挡住（备忘录是 UITextView，会自己滚）。
          // 现在：试打框有焦点时，键盘大小每变一次（keyboardDidChangeFrame / keyboardDidShow），等列表按新键盘高度让出位置后，
          // 再把试打框滚到可见区底部。键盘扩展不改。
          ScrollViewReader { scroller in
            List {
                Section {
                    AddKeyboardSteps()
                } header: { Text("添加键盘") }
                // build-50（用户 2026-11-08 21:34）：试打框上移到「添加键盘」（打开系统设置）之下、「设置」之上——
                // 添加完键盘就地试打，位置靠上也不容易被键盘挡住
                Section("输入测试") {
                    TestField(text: $text, focused: $focused)
                        .id(Self.testFieldID)
                        #if DEBUG
                        // build-54 截图（模拟器 Debug 专用，正式包不含）：启动参数 -NQShotFocus YES 自动聚焦试打框，-NQShotText 预填文字
                        .onAppear {
                            let d = UserDefaults.standard
                            if let t = d.string(forKey: "NQShotText") { text = t }
                            // 1.0.1：-NQShotLandscape YES 转横屏（iPad 截图用，iOS 16+）
                            if d.bool(forKey: "NQShotLandscape"), #available(iOS 16.0, *),
                               let sc = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                                sc.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { e in
                                    try? "\(e)".write(toFile: "/tmp/nqgeo.txt", atomically: true, encoding: .utf8)
                                }
                            }
                            if d.bool(forKey: "NQShotFocus") {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { focused = true }
                            }
                            #if targetEnvironment(simulator)
                            // build-75 截图（tools/shots/shot_switch.py）：-NQShotSwitchBack 秒 → 到时把系统键盘切到下一个输入法（English → 念青），同地球键
                            let back = d.double(forKey: "NQShotSwitchBack")
                            if back > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + back) { ShotKeyboardSwitch.next() } }
                            // build-75：-NQShotEnsure YES → 3 秒时若系统键盘不是念青就先切回念青（上一个用例可能停在 English）
                            if d.bool(forKey: "NQShotEnsure") { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { ShotKeyboardSwitch.ensure() } }
                            // build-75：-NQShotHomeAt 秒 → 到时回主屏幕（UIApplication 私有 suspend，同按主屏键；只模拟器 Debug）
                            let homeAt = d.double(forKey: "NQShotHomeAt")
                            if homeAt > 0 {
                                DispatchQueue.main.asyncAfter(deadline: .now() + homeAt) {
                                    let sel = NSSelectorFromString("suspend")
                                    ShotKeyboardSwitch.note("回主屏 suspend \(UIApplication.shared.responds(to: sel))")
                                    if UIApplication.shared.responds(to: sel) { UIApplication.shared.perform(sel) }
                                }
                            }
                            #endif
                        }
                        #endif
                    if !text.isEmpty {
                        Button("清空") { text = "" }
                    }
                }
                Section {
                    NavigationLink { FullSettingsView() } label: {
                        // build-39（用户 2026-11-01）：「设置」下加小字，同使用说明「应用内设置」
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("设置")
                                Text("修改仅在键盘开启“允许完全访问”后同步到本输入法键盘；未开启时，请在输入法键盘内修改设置。")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                        } icon: { Image(systemName: "gearshape") }
                    }
                    NavigationLink { ImportDictView() } label: {
                        Label("导入词库", systemImage: "square.and.arrow.down")
                    }
                    NavigationLink { HelpView() } label: {
                        Label("使用说明", systemImage: "book")
                    }
                }
                Section {
                    NavigationLink { PrivacyPolicyView() } label: {
                        Label("隐私政策", systemImage: "hand.raised")
                    }
                    NavigationLink { LicensesView() } label: {
                        Label("开源许可", systemImage: "doc.plaintext")
                    }
                    #if !NQ_APPSTORE
                    NavigationLink { StartupLogView() } label: {        // 2026-12-06 诊断：键盘启动记录（2026-12-07：商店版 / TF 不显示）
                        Label("键盘启动记录", systemImage: "waveform.path.ecg")
                    }
                    #endif
                    // build-53（用户 2026-11-12）：设置页去掉「关于」组（使用说明首页已有），关于行（码表名 + 版本）移到这里；
                    // 底部淡色版本号去掉，首页到这一行为止。键盘里的设置页不变（仍有关于、使用说明）。
                    let _ = aboutTick
                    Label {
                        HStack {
                            Text("关于")
                            Spacer()
                            Text("\(NqEdition.name(NqPrefs.tableEdition)) \(AppVersion.short)").foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "info.circle") }
                }
            }
            .onAppear { aboutTick += 1 }        // build-53：从设置页回来时码表名跟着变
            .navigationTitle("念青五笔")
            .modifier(PadCompactSections())       // build-44：iPad 首页分组间距缩小（iPhone 不变）
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidChangeFrameNotification)) { _ in
                revealTestField(scroller)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                revealTestField(scroller)
            }
            // build-50（用户 2026-11-08 21:26，iPad）：系统弹键盘时只把光标所在那一行滚出来；打到第二、三行时光标往下走，
            // 列表不跟，光标被键盘挡住。文字一变就再把整个试打框滚到键盘上方（已经在那儿时不动），不加动画免得抖。
            .onChange(of: text) { _ in
                revealTestField(scroller, animated: false)
            }
          }
        }
        .navigationViewStyle(.stack)
        .onChange(of: phase) { p in
            if p == .active { SharedPrefs.shared.reload(); IdleCharsStore.reload(); PadBandStore.reload(); aboutTick += 1 }
        }
    }

    private static let testFieldID = "nq.testField"

    /// build-50：试打框有焦点时才滚；稍等一下让列表先按新键盘高度调好底部留白，再滚，否则还是按旧高度算。
    private func revealTestField(_ scroller: ScrollViewProxy, animated: Bool = true) {
        guard focused else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            guard focused else { return }
            if animated {
                withAnimation(.easeOut(duration: 0.2)) { scroller.scrollTo(Self.testFieldID, anchor: .bottom) }
            } else {
                scroller.scrollTo(Self.testFieldID, anchor: .bottom)
            }
        }
    }
}

/// build-44（用户 2026-11-01 22:13）：iPad 首页「设置」小字说明那组和下面「输入测试」之间空得太多（约四行字高）。
/// iOS 17 起用紧凑分组间距（listSectionSpacing(.compact)）；iOS 15 / 16 没有这个写法，只把分组标题的最小高度降为 0
/// （defaultMinListHeaderHeight，iOS 14 起有；不改其它排版）。iPhone 一律不变。
struct PadCompactSections: ViewModifier {
    func body(content: Content) -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            if #available(iOS 17.0, *) {
                content.listSectionSpacing(.compact)
            } else {
                content.environment(\.defaultMinListHeaderHeight, 0)
            }
        } else {
            content
        }
    }
}

/// build-35：试打框。iOS 16 起多行自动长高（TextField axis: .vertical，3～8 行）；iOS 15 没有这个写法，用单行 TextField。
struct TestField: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    var body: some View {
        if #available(iOS 16.0, *) {
            TextField("切换到念青五笔后在此输入", text: $text, axis: .vertical)
                .lineLimit(3...8)
                .focused(focused)
        } else {
            TextField("切换到念青五笔后在此输入", text: $text)
                .focused(focused)
        }
    }
}

/// build-35：iOS 15 没有 LabeledContent（iOS 16 起），用 HStack 排「名称 …… 值」
struct NqLabeled: View {
    let title: String
    let value: String
    init(_ title: String, value: String) { self.title = title; self.value = value }
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundColor(.secondary)
        }
    }
}

enum AppVersion {
    /// 「1.0」（build-52 r21d，用户 2026-11-12：只显示 CFBundleShortVersionString，不再带括号里的 build 号；以前「1.0.19 (19)」）
    static var short: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}

/// “添加键盘”引导：路径 + 是否需要完全访问 + 去系统设置的辅助按钮（build-48：不再显示是否已添加）
struct AddKeyboardSteps: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            step(1, "打开系统「设置」，依次进入：通用 › 键盘 › 键盘")
            step(2, "轻点「添加新键盘…」，在“第三方键盘”中选择「念青五笔」")
            step(3, "输入时轻点或长按地球键 🌐，切换到念青五笔")
            Text("日常输入无需开启“允许完全访问”。仅在需要使用导入词库或同步本应用中的设置时开启；念青五笔不联网，不收集任何输入内容。")
                .font(.footnote).foregroundStyle(.secondary)
            Button("打开系统设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Text("iOS 不允许应用直接跳转到键盘设置。此按钮打开系统「设置」中本应用的页面；若该页面显示“键盘”项，可在其中启用念青五笔，并选择是否开启“允许完全访问”。若未显示，请按上述路径手动进入。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func step(_ n: Int, _ s: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)").font(.subheadline.weight(.semibold)).frame(width: 22, height: 22)
                .background(Circle().fill(Color.accentColor.opacity(0.15)))
            Text(s)
        }
    }
}

struct AddKeyboardGuideView: View {
    var body: some View {
        List { Section { AddKeyboardSteps() } }
            .navigationTitle("添加键盘")
    }
}

/// build-19：全屏设置（分组 / 标题 / 脚注和键盘里的设置相同：NqSettingsLayout）。改动写进 App Group。
/// build-20：键盘只有打开“完全访问”时才读 App Group（念青五笔不要完全访问），所以这里的改动实际不同步到键盘，底部如实写明。
struct FullSettingsView: View {
    @State private var tick = 0          // 改了设置后刷新界面

    var body: some View {
        let _ = tick                        // 读一下，改了设置 tick += 1 时整页重算（开关显示新值）
        Form {
            // build-53（用户 2026-11-12）：主程序不列「关于」组（关于行在首页，使用说明首页已有）；键盘设置页照旧
            ForEach(Array(NqSettingsLayout.sections(pad: UIDevice.current.userInterfaceIdiom == .pad).filter { $0.title != "关于" }.enumerated()), id: \.offset) { _, sec in
                Section {
                    ForEach(Array(sec.rows.enumerated()), id: \.offset) { _, row in
                        // build-35：行前同色圆角图标
                        HStack(spacing: 12) {
                            SettingsIcon(name: NqSettingsLayout.icon(row), color: tintColor(sec.title))
                            rowView(row)
                        }
                    }
                } header: {
                    Text(sec.title).font(.footnote.weight(.semibold)).foregroundStyle(tintColor(sec.title))
                } footer: {
                    if let f = sec.footer { Text(f) }
                }
            }
            Section {
                NavigationLink("键盘未出现？查看添加方法") { AddKeyboardGuideView() }
                    .font(.footnote).foregroundStyle(.secondary)
            } footer: {
                Text("此处的设置仅在键盘开启“允许完全访问”后同步到本输入法键盘。未开启时，请在输入法键盘内修改设置：轻点候选栏左侧的「青」，再轻点齿轮图标。")
            }
        }
        .navigationTitle("设置")
        .onAppear { SharedPrefs.shared.reload(); tick += 1 }
    }

    private func tintColor(_ section: String) -> Color {
        let t = NqSettingsLayout.tint(section)
        return Color(red: t.r, green: t.g, blue: t.b)
    }

    @ViewBuilder private func rowView(_ row: NqSettingsLayout.Row) -> some View {
        switch row {
        case .option(let key):
            if let o = NqOption.all.first(where: { $0.key == key }) {
                Toggle(isOn: Binding(get: { o.isOn }, set: { SharedPrefs.shared.set($0, forKey: o.key); tick += 1 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(o.title)
                        Text(o.detail).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        case .layout:
            Picker("中文键盘布局", selection: Binding(get: { NqPrefs.t9 ? 1 : 0 }, set: { NqPrefs.t9 = $0 == 1; tick += 1 })) {
                Text("26 键").tag(0)
                Text("九宫格").tag(1)
            }
        case .skin:
            Picker("界面风格", selection: Binding(get: { ColorThemes.normalizedStyle(NqPrefs.skin) }, set: { NqPrefs.skin = $0; tick += 1 })) {
                ForEach(ColorThemes.styleOrder, id: \.self) { Text(NqSettingsLayout.skinNames[$0]).tag($0) }
            }
        case .skinPack:
            // 1.0.1 皮肤（无 / 内置皮肤）；存在共享存储，键盘下次出现时生效
            Picker("皮肤", selection: Binding(get: { SkinCatalog.index(of: NqPrefs.skinPack) }, set: { NqPrefs.skinPack = SkinCatalog.id(at: $0); tick += 1 })) {
                ForEach(0..<SkinCatalog.choiceNames.count, id: \.self) { Text(SkinCatalog.choiceNames[$0]).tag($0) }
            }
            // 2026-12-07 整图皮肤：选「我的照片」或内置整图皮肤时，下面是选照片、尺寸说明和两个滑块
            if PhotoSkin.isPhoto(NqPrefs.skinPack) { PhotoSkinSettings(tick: $tick) }
        case .customColor:
            VStack(alignment: .leading, spacing: 2) {
                Text("自定义颜色")
                Text("需对照键盘效果调整，请在键盘内设置：「青」› 齿轮 › 键盘与外观 › 自定义颜色。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        case .clicks:
            Toggle("按键声音", isOn: Binding(get: { NqPrefs.clicks }, set: { NqPrefs.clicks = $0; tick += 1 }))
        case .haptic:
            HapticPicker(tick: $tick)
        case .incognito:
            Toggle(isOn: Binding(get: { NqPrefs.incognito }, set: { NqPrefs.incognito = $0; tick += 1 })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("无痕模式")
                    Text(NqPrefs.incognitoDetail).font(.footnote).foregroundStyle(.secondary)
                }
            }
        case .altStyle:
            AltStylePicker(tick: $tick)          // 2026-12-10 上档显示
        case .atEmails:
            NavigationLink("@键短语") { AtEmailsSettingsView() }      // 2026-12-10
        case .punctKey:
            NavigationLink("自定义快捷标点键位") { PunctKeySettingsView() }
        case .idleChars:
            NavigationLink("默认候选字") { IdleCharsSettingsView() }
        case .padBand:
            NavigationLink("上排快捷键") { PadBandSettingsView() }       // build-44：只 iPad
        case .about:
            // build-35：码表选 98 时显示「念青五笔98」；build-51：上架版不显示版本特征词（用户 2026-11-10）
            VStack(alignment: .leading, spacing: 4) {
                Text("\(NqEdition.name(NqPrefs.tableEdition)) \(AppVersion.short)")
            }
        case .edition:
            // build-49：86五笔 / 98五笔 / 临时拼音，以及导入后的一号、二号词库（未导入的不出现）
            let avail = Set(ImportDict.slots.filter { ImportDict.exists($0) })
            // build-51：六段（加了新世纪、一号二号都导入）摆不下时不列新世纪（正选着时照列）；行宽按屏宽减 72（inset 分组边距 + 留白）
            let rowW = UIScreen.main.bounds.width - 72
            let tables = NqTable.shown(available: avail, selected: NqPrefs.selectedTable(available: avail),
                                       fits: { AppFitSegmentedControl.fits($0.map { NqTable.short($0) }, width: rowW) })
            // build-49：至少三段（86 / 98 / 临时拼音），最多五段，总在说明下面整行。用 TableSegments（UISegmentedControl）：
            // 词库名长、摆不下时自动缩小字号（≥ 0.6 倍）再截断（用户 18:54）；摆得下时同系统分段控件
            VStack(alignment: .leading, spacing: 8) {
                Text("码表")
                TableSegments(titles: tables.map { NqTable.short($0) },
                              index: Binding(get: { tables.firstIndex(of: NqPrefs.selectedTable(available: avail)) ?? 0 },
                                             set: { NqPrefs.selectTable(tables[max(0, min(tables.count - 1, $0))]); tick += 1 }))
                    .frame(maxWidth: .infinity)
            }
        case .help:
            NavigationLink("使用说明") { HelpView() }
        }
    }
}

#if DEBUG && targetEnvironment(simulator)
/// build-75 模拟器 Debug 专用（正式包不含）：宿主进程里模拟系统键盘的地球键（切到下一个输入法），结果写 /tmp/nqshot_switch.txt
enum ShotKeyboardSwitch {
    static func ident(_ o: Any?) -> String {
        guard let n = o as? NSObject, n.responds(to: NSSelectorFromString("identifier")) else { return "?" }
        return (n.value(forKey: "identifier") as? String) ?? "?"
    }
    static var log: [String] = []
    static func note(_ t: String) {
        log.append(t)
        try? log.joined(separator: "\n").write(toFile: "/tmp/nqshot_switch.txt", atomically: true, encoding: .utf8)
    }
    static func current() -> String {
        ident(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.windows.first?.textInputMode)
    }
    static func ensure() {
        let c = current()
        note("用例开始 现在 \(c)")
        if !c.hasSuffix(".keyboard") { next() }
    }
    /// 切回念青：依次试几种办法，每试一种 1 秒后看窗口的 textInputMode 变了没有，变成念青就停
    static func next() {
        let modes = UITextInputMode.activeInputModes.map { ident($0) }
        note("activeInputModes \(modes) 现在 \(current())")
        guard let target = modes.first(where: { $0.hasSuffix(".keyboard") }) else { note("找不到念青输入法"); return }
        let impl: NSObject? = {
            guard let cls = NSClassFromString("UIKeyboardImpl") as? NSObject.Type, cls.responds(to: NSSelectorFromString("activeInstance")) else { return nil }
            return cls.perform(NSSelectorFromString("activeInstance"))?.takeUnretainedValue() as? NSObject
        }()
        let ctl: NSObject? = {
            guard let cls = NSClassFromString("UIKeyboardInputModeController") as? NSObject.Type,
                  cls.responds(to: NSSelectorFromString("sharedInputModeController")) else { return nil }
            return cls.perform(NSSelectorFromString("sharedInputModeController"))?.takeUnretainedValue() as? NSObject
        }()
        var tries: [(String, () -> Bool)] = []
        tries.append(("UIKeyboardImpl setInputModeToNextInPreferredListWithExecutionContext: nil", {
            let sel = NSSelectorFromString("setInputModeToNextInPreferredListWithExecutionContext:")
            guard let impl, impl.responds(to: sel) else { return false }
            impl.perform(sel, with: nil); return true
        }))
        tries.append(("UIKeyboardImpl setInputMode:", {
            guard let impl, impl.responds(to: NSSelectorFromString("setInputMode:")) else { return false }
            impl.perform(NSSelectorFromString("setInputMode:"), with: target as NSString); return true
        }))
        tries.append(("Controller inputModeWithIdentifier:+setCurrentInputMode:", {
            guard let ctl, ctl.responds(to: NSSelectorFromString("inputModeWithIdentifier:")),
                  ctl.responds(to: NSSelectorFromString("setCurrentInputMode:")),
                  let m = ctl.perform(NSSelectorFromString("inputModeWithIdentifier:"), with: target as NSString)?.takeUnretainedValue() else { return false }
            ctl.perform(NSSelectorFromString("setCurrentInputMode:"), with: m); return true
        }))
        func attempt(_ k: Int) {
            guard k < tries.count else { note("全部办法都没切回，现在 \(current())"); return }
            note("试 \(tries[k].0)")
            let ran = tries[k].1()
            note(ran ? "  已调用" : "  不可用")
            DispatchQueue.main.asyncAfter(deadline: .now() + (ran ? 1.2 : 0.05)) {
                let c = current()
                note("  之后 \(c)")
                if c == target { note("完成：\(tries[k].0)") } else { attempt(k + 1) }
            }
        }
        attempt(0)
    }
}
#endif

/// build-19：使用说明（正文 = Keyboard/HelpText.swift，主程序也编译）
struct HelpView: View {
    var body: some View {
        List {
            ForEach(HelpText.sections, id: \.title) { s in
                Section {
                    ForEach(s.items, id: \.self) { it in
                        // build-28：“术语｜说明”——术语用强调色加粗单独一行，说明用正文 / 次要色
                        let p = HelpText.split(it)
                        VStack(alignment: .leading, spacing: 3) {
                            if let term = p.term {
                                Text(term).font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                            }
                            Text(p.body).font(.subheadline).foregroundStyle(p.term == nil ? Color.primary : Color.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                } header: {
                    Text(s.title).font(.footnote.weight(.semibold))
                }
            }
        }
        .navigationTitle("使用说明")
    }
}

/// build-19（第 4 条）：自定义快捷标点键位——系统 Form：点按 / 上划用 Picker，长按一排用可拖动排序的列表
/// （右上「编辑」后拖动 ≡、左滑删除），下面列出可以加进来的标点，默认选中用 Picker，最后“恢复默认”。
/// 存在 App Group 共享设置（PunctKeyStore）。build-20：没有完全访问的键盘不读 App Group，所以这里改的不同步到键盘。
struct PunctKeySettingsView: View {
    @State private var cfg = PunctKeyStore.load()
    private var unused: [String] { PunctKeyConfig.palette.filter { !cfg.long.contains($0) } }

    var body: some View {
        Form {
            Section {
                Picker("点按输出", selection: binding(\.tap)) {
                    ForEach(PunctKeyConfig.palette, id: \.self) { Text($0).tag($0) }
                }
                Picker("上划输出", selection: binding(\.up)) {
                    ForEach(PunctKeyConfig.palette, id: \.self) { Text($0).tag($0) }
                }
            } header: { Text("「，。」键（中文 26 键空格键右侧）") }
            Section {
                ForEach(cfg.long, id: \.self) { v in
                    HStack { Text(v); Spacer(); if v == cfg.longDefault { Text("默认").foregroundStyle(.secondary) } }
                }
                .onMove { from, to in cfg.long.move(fromOffsets: from, toOffset: to); save() }
                .onDelete { idx in
                    guard cfg.long.count - idx.count >= 1 else { return }
                    cfg.long.remove(atOffsets: idx); save()
                }
            } header: { Text("长按一排（\(cfg.long.count)/\(PunctKeyConfig.maxLong)）") } footer: {
                Text("轻点右上角“编辑”后拖动排序，向左轻扫可删除。")
            }
            if cfg.long.count < PunctKeyConfig.maxLong {
                Section("可以加入长按一排") {
                    ForEach(unused, id: \.self) { v in
                        Button { cfg.long.append(v); save() } label: {
                            HStack { Text(v).foregroundStyle(.primary); Spacer(); Image(systemName: "plus.circle") }
                        }
                    }
                }
            }
            Section {
                Picker("长按默认选中", selection: binding(\.longDefault)) {
                    ForEach(cfg.long, id: \.self) { Text($0).tag($0) }
                }
            }
            Section {
                Button("恢复默认") { cfg = .defaults; save() }
            } footer: {
                Text("默认：点按“，”，上划“？”，长按依次为 … ： @ / ！ ？ 、 ， 。（默认选中“。”）。此处的修改仅在键盘开启“允许完全访问”后生效；未开启时请在键盘内的设置中修改。")
            }
        }
        .navigationTitle("快捷标点键位")
        .toolbar { EditButton() }
    }

    private func binding(_ kp: WritableKeyPath<PunctKeyConfig, String>) -> Binding<String> {
        Binding(get: { cfg[keyPath: kp] }, set: { cfg[keyPath: kp] = $0; save() })
    }
    private func save() {
        cfg = cfg.normalized()
        PunctKeyStore.save(cfg)
    }
}

/// build-26：默认候选字（没打字、没联想时键盘候选栏显示的字）——同快捷标点键位的“长按一排”：
/// 已选的可拖动排序、左滑删除，下面列出可以加进来的字，最后“恢复默认”。存在 IdleCharsStore（App Group + 本机），
/// 没有完全访问的键盘不读 App Group，所以这里改的不同步到键盘。
struct IdleCharsSettingsView: View {
    @State private var chars = IdleCharsStore.load()
    private var unused: [String] { IdleChars.palette.filter { !chars.contains($0) } }

    var body: some View {
        Form {
            Section {
                ForEach(chars, id: \.self) { Text($0) }
                    .onMove { from, to in chars.move(fromOffsets: from, toOffset: to); save() }
                    .onDelete { idx in
                        guard chars.count - idx.count >= 1 else { return }
                        chars.remove(atOffsets: idx); save()
                    }
            } header: { Text("候选栏的字（\(chars.count)/\(IdleChars.count)）") } footer: {
                Text("未输入编码且无联想词时，候选栏显示这些字。已上屏过的字按使用频率排在前面，其余按此处顺序补足。轻点右上角“编辑”后拖动排序，向左轻扫可删除。")
            }
            if chars.count < IdleChars.count {
                Section("可以加入") {
                    ForEach(unused, id: \.self) { v in
                        Button { chars.append(v); save() } label: {
                            HStack { Text(v).foregroundStyle(.primary); Spacer(); Image(systemName: "plus.circle") }
                        }
                    }
                }
            }
            Section {
                Button("恢复默认") { chars = IdleChars.defaults; save() }
            } footer: {
                Text("默认：" + IdleChars.defaults.joined(separator: " ") + "。此处的修改仅在键盘开启“允许完全访问”后生效；未开启时请在键盘内的设置中修改。")
            }
        }
        .navigationTitle("默认候选字")
        .toolbar { EditButton() }
    }

    private func save() {
        IdleCharsStore.save(chars)
        chars = IdleCharsStore.load()
    }
}

/// build-44（用户 2026-11-01）：iPad 上排快捷键（候选栏上面一行左边那组），仿「默认候选字」/「快捷标点」：
/// 已选的按顺序（右上“编辑”后拖动排序、左滑删除），下面可加功能键、标点、常用字、英文字词，也可以自己写一格文字。
struct PadBandSettingsView: View {
    @State private var items = PadBandStore.load()
    @State private var custom = ""
    private var unused: [String] { PadBand.palette.filter { !items.contains($0) } }

    var body: some View {
        Form {
            Section {
                ForEach(items, id: \.self) { Text(PadBand.title($0)) }
                    .onMove { from, to in items.move(fromOffsets: from, toOffset: to); save() }
                    .onDelete { idx in
                        guard items.count - idx.count >= 1 else { return }
                        items.remove(atOffsets: idx); save()
                    }
            } header: { Text("上排快捷键（\(items.count)/\(PadBand.maxItems)）") } footer: {
                Text(HelpText.indent + "iPad 候选栏上面一行左边的按键，按此处顺序排列；宽度不够时从末尾去掉。英文状态下标点自动换成英文半角（、不显示，…… 显示为 ...），汉字和英文字词照常。轻点右上角“编辑”后拖动排序，向左轻扫可删除。")
            }
            if items.count < PadBand.maxItems {
                Section {
                    HStack {
                        TextField("自己写一格，如 .com 或 吗", text: $custom)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                        Button("加入") { add(custom) }
                            .disabled(custom.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: { Text("自定义文字") } footer: { Text("原样上屏，最长 \(PadBand.maxText) 个字符。") }
                Section("可以加入") {
                    ForEach(unused, id: \.self) { v in
                        Button { items.append(v); save() } label: {
                            HStack { Text(PadBand.title(v)).foregroundStyle(.primary); Spacer(); Image(systemName: "plus.circle") }
                        }
                    }
                }
            }
            Section {
                Button("恢复默认") { items = PadBand.defaults; save() }
            } footer: {
                Text("默认：表情 ？ ！ ： “” 、 ……。此处的修改仅在键盘开启“允许完全访问”后生效；未开启时请在键盘内的设置中修改。")
            }
        }
        .navigationTitle("上排快捷键")
        .toolbar { EditButton() }
    }

    private func add(_ s: String) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, items.count < PadBand.maxItems else { return }
        items.append(String(t.prefix(PadBand.maxText)))
        custom = ""
        save()
    }
    private func save() {
        PadBandStore.save(items)
        items = PadBandStore.load()
    }
}

/// build-28（用户 2026-10-24）：导入自定义词库。选 TXT → ImportDict 转换 → 写进 App Group 共享容器；
/// 键盘开启“允许完全访问”后读取（不开就只用内置码表）。不联网。
/// build-44：两个导入位置「一号词库」「二号词库」（不绑 86 / 98）；键盘设置「码表」里选用（build-49：86五笔、98五笔、临时拼音，以及导入后的一号、二号词库）。
struct ImportDictView: View {
    @State private var picking = false
    /// build-44：导入到哪个位置（默认 = 设置里正在用的词库；都没用时 = 第一个还空着的，都满了 = 一号）
    @State private var slot = ImportDictView.defaultSlot()
    @State private var info = ImportDict.info(ImportDictView.defaultSlot())
    @State private var message: String?
    @State private var busy = false
    @State private var confirmDelete = false
    @State private var confirmSample = false     // build-48：一号词库已有内容时，导入示例词库前先确认
    @State private var nameText = NqPrefs.slotName(ImportDictView.defaultSlot()) ?? ""   // build-49：词库名称输入框

    private static func defaultSlot() -> Int {
        let s = NqPrefs.tableSlot
        if NqTable.isSlot(s) && ImportDict.exists(s) { return s }       // build-49：3 = 临时拼音，不是导入位置
        return ImportDict.slots.first { !ImportDict.exists($0) } ?? 1
    }
    /// 段首空两格（用户 2026-11-01）
    private static let ind = HelpText.indent
    /// build-48：「导入示例词库」下的说明
    /// build-49：一号词库可改名，说明里用现在的名字
    private static var sampleNote: String {
        let n = SampleDict.words.count, name = NqTable.label(SampleDict.slot)
        return ImportDictView.ind + "导入 \(n) 个示例词（含古诗词和中英数字混合词）到\(name)，编码都是四个字母。在键盘开启“允许完全访问”、并在设置「码表」中选择「\(name)」后，输入 qqqw 即上屏“测试导入”，输入 jfyl 出“金风玉露一相逢，便胜却人间无数”，全部词条见「查看示例词库」。试用后可在「码表」中切回 86五笔、98五笔或新世纪五笔。"
    }

    var body: some View {
        Form {
            Section {
                // build-49：显示自定义名（默认「一号词库」「二号词库」），名字长时自动缩小字号再截断（TableSegments）
                TableSegments(titles: [NqTable.short(1), NqTable.short(2)],
                              index: Binding(get: { slot == 2 ? 1 : 0 }, set: { slot = $0 == 1 ? 2 : 1 }))
                    .frame(maxWidth: .infinity)
                    .onChange(of: slot) { s in info = ImportDict.info(s); nameText = NqPrefs.slotName(s) ?? "" }
            } footer: { Text(Self.ind + "一号词库与二号词库分开保存，各有自己的自造词和词序；导入后可改名，并在设置「码表」中选用（码表可选 86五笔、98五笔、新世纪五笔、临时拼音，以及导入后的一号、二号词库；未导入的不显示）。") }
            Section {
                if let i = info {
                    // build-49（用户 2026-11-07 18:45）：改名——去首尾空白，不限字数（防误输入上限 16 个字符，用户 18:54 定），空 = 恢复默认名；存 SharedPrefs slotName1 / slotName2
                    HStack {
                        Text("名称")
                        TextField(NqTable.defaultLabel(slot), text: $nameText)
                            .multilineTextAlignment(.trailing)
                            .submitLabel(.done)
                            .onChange(of: nameText) { t in
                                if t.count > NqPrefs.slotNameMax { nameText = String(t.prefix(NqPrefs.slotNameMax)); return }   // 超出即截断
                                NqPrefs.setSlotName(slot, t)
                            }
                            .onSubmit { nameText = NqPrefs.slotName(slot) ?? "" }
                    }
                    NqLabeled("已导入", value: "\(i.count) 条")
                    NqLabeled("导入时间", value: i.date.formatted(date: .abbreviated, time: .shortened))
                    NqLabeled("码长", value: i.header.mode == "legacy" ? "4" : "\(i.header.max)")
                    Text(ImportDict.describe(i.header)).font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("尚未导入词库").foregroundStyle(.secondary)
                }
            } header: { Text("\(NqTable.label(slot))") }

            Section {
                Button {
                    picking = true
                } label: {
                    Label(info == nil ? "选择 TXT 或 MB 文件导入" : "重新导入（替换\(NqTable.label(slot))）", systemImage: "doc.badge.plus")
                }
                .disabled(busy)
                if info != nil {
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Label("删除\(NqTable.label(slot))", systemImage: "trash")
                    }
                }
            } footer: {
                if busy { Text("正在转换…") }
            }

            // build-48（上架预审，用户 2026-11-07 定）：「导入示例词库」——不用另找文件就能试导入词库。
            // 23 个示例词（自写词、古诗词、中英数字混合词），全部四码；主测试码 qqqw 在内置 86、98 码表是空码（SampleDict，AboutPages.swift），导入到一号词库。
            Section {
                Button {
                    if ImportDict.exists(SampleDict.slot) { confirmSample = true } else { importSample() }
                } label: {
                    Label("导入示例词库", systemImage: "text.badge.plus")
                }
                .disabled(busy)
                .confirmationDialog("替换\(NqTable.label(SampleDict.slot))？", isPresented: $confirmSample, titleVisibility: .visible) {
                    Button("替换为示例词库", role: .destructive) { importSample() }
                } message: { Text("\(NqTable.label(SampleDict.slot))中已有导入的词库，导入示例词库会替换它。自造词不受影响。") }
                // build-49（用户 2026-11-07 18:38）：列出全部示例词（SampleDictView，AboutPages.swift）
                NavigationLink { SampleDictView() } label: {
                    Label("查看示例词库", systemImage: "list.bullet.rectangle")
                }
            } footer: {
                Text(Self.sampleNote)
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Self.ind + "每行一条，支持以下写法：")
                    // build-45（用户 2026-11-02 00:47）：改回 build-43 的四种写法（不要 五笔/拼音/双拼 左栏名称），编码改对（念青 = wyge），
                    // 两列排：左列宽 = 四行写法里最宽的一行（量出来，随动态字体变），“例：”纵向对齐
                    ImportFormatExamples(rows: [
                        ("词语⇥编码", "例：念青⇥wyge"),
                        ("编码⇥词语", "例：wyge⇥念青"),
                        ("词语编码", "例：念青wyge"),
                        ("编码 词1 词2…", "例：wyge 念青 仪表"),
                    ])
                }
                .font(.footnote)
                Text(Self.ind + "支持 TXT 及标准格式 MB 文件。TXT 的分隔符可为制表符或空格，词语与编码的先后均可；编码为 1～32 个小写字母。文件编码支持 UTF-8、UTF-16 和 GBK。以 # 开头的行视为注释。单次最多导入 \(ImportDict.maxEntries) 条。")
                    .font(.footnote).foregroundStyle(.secondary)
                Text(Self.ind + "码长：每个词库按自己的码长，取文件中最长的编码（MB 文件及带 [Description] 的标准码表格式 TXT 按其设定的码长）；输满码长且只有一个候选时自动上屏。86五笔、98五笔、新世纪五笔固定为四码。")
                    .font(.footnote).foregroundStyle(.secondary)
                Text(Self.ind + "造词：MB 文件及带 [Rule] 的标准码表格式 TXT 按其自带的取码规则；无规则的拼音类（变长编码）词库，造词编码为各字完整编码依次相连；无规则的定长词库不自动造词。")
                    .font(.footnote).foregroundStyle(.secondary)
            } header: { Text("文件格式") }

            Section {
                Text(Self.ind + "选用一号或二号词库时，导入的码表将替换内置码表，同码词按文件中的先后排列。四码词库仍以内置码表中未被导入的词语作为重码补词和空码猜词，与导入词重复的不再显示。")
                Text(Self.ind + "首次导入、更换或更新词库后，需在键盘开启“允许完全访问”，键盘才能读取：设置 › 通用 › 键盘 › 键盘 › 念青五笔 › 允许完全访问。键盘读取后会保存一份副本，之后关闭该选项仍可继续使用导入的词库。删除词库同样需开启该选项后才对键盘生效。导入的词不计入自造词，也不会写入自造词文件。")
                Text(Self.ind + "“允许完全访问”仅用于读取本应用导入的词库和设置。念青五笔不联网，不收集、不上传任何输入内容。")
            } header: { Text("说明") }
            .font(.footnote)
        }
        .navigationTitle("导入词库")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.plainText, .text, .utf8PlainText, .data]) { r in
            guard case .success(let url) = r else { return }
            busy = true
            DispatchQueue.global(qos: .userInitiated).async {
                let s = slot
                let msg = Self.importFile(url, slot: s)
                DispatchQueue.main.async { busy = false; message = msg; info = ImportDict.info(slot) }
            }
        }
        .alert("导入词库", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好") { message = nil }
        } message: { Text(message ?? "") }
        .confirmationDialog("删除\(NqTable.label(slot))？", isPresented: $confirmDelete, titleVisibility: .visible) {
            // build-49：删除时自定义名称一并清掉（恢复默认名）
            Button("删除", role: .destructive) { ImportDict.remove(slot); NqPrefs.setSlotName(slot, ""); nameText = ""; info = ImportDict.info(slot) }
        } message: { Text("删除后该词库不再出现在「码表」中；正在使用它时键盘改用 86五笔、98五笔或新世纪五笔。自造词不受影响。") }
    }

    /// build-48：导入示例词库（导入到一号词库，走和 TXT 文件相同的转换、保存）
    private func importSample() {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let msg = Self.importText(SampleDict.text, slot: SampleDict.slot)
            DispatchQueue.main.async {
                busy = false
                slot = SampleDict.slot
                info = ImportDict.info(SampleDict.slot)
                message = msg
            }
        }
    }

    /// 文件格式示例：左列名称、右列示例，四行对齐
    private static func importFile(_ url: URL, slot: Int) -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return "无法读取该文件。" }
        // build-35：Windows 的 .MB 码表（念青 MB / 微软标准 MB）先转成 TXT
        let text: String
        if let mb = ImportDict.mbText(data) {
            guard !mb.isEmpty else { return "无法读取该 MB 文件，文件可能已损坏。" }
            text = mb
        } else {
            guard let t = ImportDict.decode(data) else { return "无法识别文件编码，请另存为 UTF-8 或 UTF-16 后重试。" }
            text = t
        }
        return importText(text, slot: slot)
    }

    /// build-48：TXT 文字 → 词库（文件导入和示例词库共用）
    private static func importText(_ text: String, slot: Int) -> String {
        let r = ImportDict.parse(text)
        if r.entries.isEmpty { return "未找到可导入的词条。请确认每行为“词语 编码”或“编码 词语”格式。" }
        // build-44：垫底的内置码表 = 当前的五笔（86 / 98），重码补词、拼音等用它
        let host = NqPrefs.tableEdition
        if let err = ImportDict.save(r, slot: slot, host: host) { return err }
        var m = "已导入 \(r.entries.count) 条（\(NqTable.label(slot))）。"
        var h = ImportDict.Header()
        h.host = host; h.max = r.codeLength; h.mode = r.mode
        m += "\n" + ImportDict.describe(h) + "。"
        if r.duplicates > 0 { m += "\n重复的行 \(r.duplicates) 条已合并。" }
        if r.skipped > 0 { m += "\n无法识别的行 \(r.skipped) 条已跳过。" }
        if r.truncated { m += "\n超过 \(ImportDict.maxEntries) 条的部分未导入。" }
        m += "\n\n请确认键盘已开启“允许完全访问”，下次弹出键盘时生效。"
        if NqPrefs.tableSlot != slot { m += "\n在设置「码表」中选择「\(NqTable.label(slot))」后才会使用这份词库。" }
        return m
    }
}


/// build-35：设置行前的图标（仿系统设置：29×29 圆角方块 + 白色符号）
/// build-49（用户 2026-11-07 18:54）：分段控件（UISegmentedControl）。字摆不下时先缩小字号（最小 0.6 倍）再由系统截断；
/// 摆得下时保持系统默认字号。横向压缩阻力、拥抱优先级都调低，宽度跟随行宽（不按文字撑宽）。码表、「导入到」两处用。
struct TableSegments: UIViewRepresentable {
    let titles: [String]
    @Binding var index: Int

    func makeUIView(context: Context) -> AppFitSegmentedControl {
        let s = AppFitSegmentedControl()
        s.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        s.setContentHuggingPriority(.defaultLow, for: .horizontal)
        s.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        return s
    }
    func updateUIView(_ s: AppFitSegmentedControl, context: Context) {
        context.coordinator.parent = self
        let now = (0..<s.numberOfSegments).map { s.titleForSegment(at: $0) ?? "" }
        if now != titles {
            s.removeAllSegments()
            for (i, t) in titles.enumerated() { s.insertSegment(withTitle: t, at: i, animated: false) }
            s.setNeedsLayout()
        }
        if s.selectedSegmentIndex != index { s.selectedSegmentIndex = index }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator: NSObject {
        var parent: TableSegments
        init(_ p: TableSegments) { parent = p }
        @objc func changed(_ s: UISegmentedControl) { parent.index = s.selectedSegmentIndex }
    }
}

/// 同键盘 Panels.swift 的 FitSegmentedControl（两个 target 各一份）
final class AppFitSegmentedControl: UISegmentedControl {
    static let baseSize: CGFloat = 13
    static let minScale: CGFloat = 0.6
    /// build-51：这组标题在 width 宽的一行里摆不摆得下（最宽的标题按粗体、最小 0.6 倍字号算，同 fitTitles）
    static func fits(_ titles: [String], width: CGFloat) -> Bool {
        guard !titles.isEmpty, width > 0 else { return true }
        let per = width / CGFloat(titles.count) - 14
        let bold = UIFont.systemFont(ofSize: baseSize, weight: .semibold)
        let widest = titles.map { ($0 as NSString).size(withAttributes: [.font: bold]).width }.max() ?? 0
        return widest * minScale <= per
    }

    private var applied: CGFloat = 0          // 0 = 没改过（系统默认字号）

    override func layoutSubviews() {
        fitTitles()
        super.layoutSubviews()
    }

    private func fitTitles() {
        let n = numberOfSegments
        guard n > 0, bounds.width > 0 else { return }
        let per = bounds.width / CGFloat(n) - 14
        let bold = UIFont.systemFont(ofSize: Self.baseSize, weight: .semibold)
        var widest: CGFloat = 0
        for i in 0..<n {
            let t = (titleForSegment(at: i) ?? "") as NSString
            widest = max(widest, t.size(withAttributes: [.font: bold]).width)
        }
        let scale = widest > per && widest > 0 ? max(Self.minScale, per / widest) : 1
        let fs = (Self.baseSize * scale * 2).rounded(.down) / 2
        if applied == 0 && scale >= 1 { return }
        guard fs != applied else { return }
        applied = fs
        setTitleTextAttributes([.font: UIFont.systemFont(ofSize: fs)], for: .normal)
        setTitleTextAttributes([.font: UIFont.systemFont(ofSize: fs, weight: .semibold)], for: .selected)
    }
}

struct SettingsIcon: View {
    let name: String
    let color: Color
    var body: some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 29, height: 29)
            .background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

/// build-45：导入页「文件格式」示例，两列：左 = 写法，右 = “例：…”。左列宽取各行写法的最大实际宽度（PreferenceKey 量出），
/// 所以“例：”各行纵向对齐，中英文混排、动态字体变大都一样（iOS 15 可用，不用 Grid）。
struct ImportFormatExamples: View {
    let rows: [(String, String)]
    @State private var leftWidth: CGFloat = 0
    private struct LeftWidthKey: PreferenceKey {
        static let defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(rows.indices, id: \.self) { i in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(rows[i].0)
                        .fixedSize()
                        .background(GeometryReader { g in Color.clear.preference(key: LeftWidthKey.self, value: g.size.width) })
                        .frame(width: leftWidth > 0 ? leftWidth : nil, alignment: .leading)
                    Text(rows[i].1)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout.monospaced())
            }
        }
        .onPreferenceChange(LeftWidthKey.self) { leftWidth = $0 }
    }
}


/// 2026-12-07（用户定）：整图皮肤的设置——选照片（系统照片选择器，不要相册权限）、尺寸说明、键面不透明度、磨砂模糊。
/// 照片存进 App Group（PhotoSkin.save），键盘下次出现时读（要完全访问）
struct PhotoSkinSettings: View {
    @Binding var tick: Int
    @State private var picking = false
    @State private var failed = false
    @State private var alpha = PhotoSkin.keyAlpha
    @State private var blur = PhotoSkin.blur

    private var isUser: Bool { NqPrefs.skinPack == PhotoSkin.userId }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if isUser {
                if let u = PhotoSkin.groupURL, PhotoSkin.hasUserPhoto, let img = UIImage(contentsOfFile: u.path) {
                    Image(uiImage: img).resizable().scaledToFill()
                        .frame(height: 96).frame(maxWidth: .infinity).clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .id(tick)
                }
                HStack {
                    Button(PhotoSkin.hasUserPhoto ? "更换照片" : "选择照片") { picking = true }
                    Spacer()
                    if PhotoSkin.hasUserPhoto {
                        Button("移除", role: .destructive) { PhotoSkin.removeUserPhoto(); tick += 1 }
                    }
                }
                .buttonStyle(.borderless)
                Text(PhotoSkin.sizeHint).font(.footnote).foregroundStyle(.secondary)
                Text("键盘需在系统设置里打开“允许完全访问”才能读到照片。").font(.footnote).foregroundStyle(.secondary)
                if failed { Text("照片没能保存，请换一张再试。").font(.footnote).foregroundStyle(.red) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("键面不透明度 \(Int((alpha * 100).rounded()))%")
                Slider(value: $alpha, in: 0.15...0.9, onEditingChanged: { _ in PhotoSkin.keyAlpha = alpha; tick += 1 })
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(blur < 0.01 ? "磨砂模糊 关" : "磨砂模糊 \(Int((blur * 100).rounded()))%")
                Slider(value: $blur, in: 0...1, onEditingChanged: { _ in PhotoSkin.blur = blur; tick += 1 })
            }
        }
        .padding(.vertical, 4)
        .sheet(isPresented: $picking) {
            PhotoPicker { img in
                picking = false
                guard let img else { return }
                failed = !PhotoSkin.save(img)
                tick += 1
            }
        }
    }
}

/// 系统照片选择器（PHPicker，iOS 14 起；不要相册权限）。选一张，取消 = nil
struct PhotoPicker: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var c = PHPickerConfiguration()
        c.filter = .images
        c.selectionLimit = 1
        let vc = PHPickerViewController(configuration: c)
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: PHPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done) }
    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let done: (UIImage?) -> Void
        init(_ d: @escaping (UIImage?) -> Void) { done = d }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard let p = results.first?.itemProvider, p.canLoadObject(ofClass: UIImage.self) else { done(nil); return }
            p.loadObject(ofClass: UIImage.self) { obj, _ in
                DispatchQueue.main.async { self.done(obj as? UIImage) }
            }
        }
    }
}
