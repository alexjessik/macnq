import SwiftUI
import UIKit
import Foundation
import PhotosUI
import UniformTypeIdentifiers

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
                            Text("\(NqApp.name) \(AppVersion.short)").foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "info.circle") }
                }
            }
            .onAppear { aboutTick += 1 }        // build-53：从设置页回来时码表名跟着变
            .navigationTitle("念青拼音")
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
            TextField("切换到念青拼音后在此输入", text: $text, axis: .vertical)
                .lineLimit(3...8)
                .focused(focused)
        } else {
            TextField("切换到念青拼音后在此输入", text: $text)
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
            step(2, "轻点「添加新键盘…」，在“第三方键盘”中选择「念青拼音」")
            step(3, "输入时轻点或长按地球键 🌐，切换到念青拼音")
            Text("日常输入无需开启“允许完全访问”。仅在需要同步本应用中的设置，或使用剪贴板记录、键盘里的「粘贴」、照片皮肤、震动反馈时开启；念青拼音不联网，不收集任何输入内容。")
                .font(.footnote).foregroundStyle(.secondary)
            Button("打开系统设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Text("iOS 不允许应用直接跳转到键盘设置。此按钮打开系统「设置」中本应用的页面；若该页面显示“键盘”项，可在其中启用念青拼音，并选择是否开启“允许完全访问”。若未显示，请按上述路径手动进入。")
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
            VStack(alignment: .leading, spacing: 4) {
                Text("\(NqApp.name) \(AppVersion.short)")
            }
        case .fuzzy:
            // 2026-12-13：主程序的模糊音在「词库」页（DictTab）；全屏设置的分组里没有这一行
            EmptyView()
        case .edition:
            // 念青拼音：全拼 + 八种双拼（2026-12-10 起没有五笔码表 / 导入词库）
            Picker("拼音方案", selection: Binding(get: { NqPrefs.shuangpin }, set: { NqPrefs.shuangpin = $0; tick += 1 })) {
                ForEach(0..<ShuangpinData.names.count, id: \.self) { Text($0 == 0 ? "全拼" : "双拼-" + ShuangpinData.names[$0]).tag($0) }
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

/// build-35：设置行前的同色圆角图标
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

#if DEBUG
/// 2026-12-11 商店截图（模拟器 Debug 专用，正式包不含）：-NQShotChat YES → 仿聊天界面：几条气泡 + 底部输入框自动聚焦。
/// -NQShotText 预填输入框，-NQShotBubbles 用 | 隔开的气泡（单数 = 对方，双数 = 自己）。键盘里的演示由键盘读 /tmp/nqshot_scene.txt（tools/shots/shot_store.py）
struct ShotChatView: View {
    @State private var text = UserDefaults.standard.string(forKey: "NQShotText") ?? ""
    @FocusState private var focused: Bool
    private let bubbles: [String] = (UserDefaults.standard.string(forKey: "NQShotBubbles") ?? "周末有空吗？|有空，你说").components(separatedBy: "|")
    var body: some View {
        VStack(spacing: 0) {
            Text(UserDefaults.standard.string(forKey: "NQShotTitle") ?? "小林")
                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
            Divider()
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(Array(bubbles.enumerated()), id: \.offset) { i, b in
                        HStack {
                            if i % 2 == 1 { Spacer(minLength: 60) }
                            Text(b).padding(.horizontal, 14).padding(.vertical, 9)
                                .background(i % 2 == 1 ? Color.green.opacity(0.75) : Color(UIColor.secondarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                            if i % 2 == 0 { Spacer(minLength: 60) }
                        }
                    }
                }.padding()
            }
            Divider()
            HStack {
                TestField(text: $text, focused: $focused)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(Color(UIColor.systemBackground)).clipShape(RoundedRectangle(cornerRadius: 8))
                Text("发送").foregroundColor(.green).padding(.leading, 6)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(Color(UIColor.secondarySystemBackground))
        }
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { focused = true } }
    }
}
#endif

/// 2026-12-13（用户）念青拼音加回「一号 / 二号词库」（自定义码表，照念青五笔 build-44 的导入页；不带示例词库）：
/// 选 TXT 或 MB → ImportDict 转换 → 写进 App Group 共享容器；键盘开启“允许完全访问”后复制一份到自己的文件夹，
/// 选中时键盘用 C 引擎（nqcore，空底 SlotBase + 导入的词）打字，选回全拼 / 双拼走拼音引擎。自造词、词序存在 NqwbSlot1 / NqwbSlot2。
struct ImportDictView: View {
    @State private var picking = false
    @State private var slot = ImportDictView.defaultSlot()
    @State private var info = ImportDict.info(ImportDictView.defaultSlot())
    @State private var message: String?
    @State private var busy = false
    @State private var confirmDelete = false
    @State private var nameText = NqPrefs.slotName(ImportDictView.defaultSlot()) ?? ""

    private static func defaultSlot() -> Int {
        let s = NqPrefs.tableSlot
        if NqTable.isSlot(s) && ImportDict.exists(s) { return s }
        return ImportDict.slots.first { !ImportDict.exists($0) } ?? 1
    }
    private static let ind = HelpText.indent

    var body: some View {
        Form {
            Section {
                Picker("位置", selection: $slot) {
                    Text(NqTable.label(1)).tag(1)
                    Text(NqTable.label(2)).tag(2)
                }
                .pickerStyle(.segmented)
                .onChange(of: slot) { s in info = ImportDict.info(s); nameText = NqPrefs.slotName(s) ?? "" }
            } footer: { Text(Self.ind + "一号词库与二号词库分开保存，各有自己的自造词和词序；导入后可改名，并在「词库」›「拼音方案」或键盘设置「词库」中选用。") }
            Section {
                if let i = info {
                    HStack {
                        Text("名称")
                        TextField(NqTable.defaultLabel(slot), text: $nameText)
                            .multilineTextAlignment(.trailing)
                            .submitLabel(.done)
                            .onChange(of: nameText) { t in
                                if t.count > NqPrefs.slotNameMax { nameText = String(t.prefix(NqPrefs.slotNameMax)); return }
                                NqPrefs.setSlotName(slot, t)
                            }
                            .onSubmit { nameText = NqPrefs.slotName(slot) ?? "" }
                    }
                    NqLabeled("已导入", value: "\(i.count) 条")
                    NqLabeled("导入时间", value: i.date.formatted(date: .abbreviated, time: .shortened))
                    NqLabeled("码长", value: "\(i.header.max)")
                    Text(ImportDict.describe(i.header)).font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("尚未导入").foregroundStyle(.secondary)
                }
            } header: { Text(NqTable.label(slot)) }
            Section {
                Button { picking = true } label: {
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
            Section {
                Text(Self.ind + "每行一条：词语⇥编码、编码⇥词语、词语编码、编码 词1 词2… 都可以（例：念青⇥nq）。分隔符可为制表符或空格，词语与编码的先后均可；编码为 1～32 个小写字母。文件编码可为 UTF-8、UTF-16 或 GBK。也支持标准格式的 MB 文件。")
                Text(Self.ind + "码长取文件中最长的编码（MB 文件及带 [Description] 的标准格式 TXT 按其设定）；输满码长且只有一个候选时自动上屏。造词：MB 文件及带 [Rule] 的 TXT 按其自带的取码规则；无规则的变长编码词库，造词编码为各字完整编码相连；无规则的定长词库不自动造词。")
                Text(Self.ind + "选用一号或二号词库时，键盘按导入的词打字（同码按文件中的先后）；选回全拼或双拼即回到拼音。九宫格也按词库的编码打（数字键对应字母，左栏点编码可定下）。")
                Text(Self.ind + "首次导入、更换或更新后，需在键盘开启“允许完全访问”，键盘才能读取；关闭后键盘继续使用已读取的副本。念青拼音不联网，不收集、不上传任何输入内容。")
            } header: { Text("说明") }
            .font(.footnote)
        }
        .navigationTitle("一号 / 二号词库")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.plainText, .text, .utf8PlainText, .data]) { r in
            guard case .success(let url) = r else { return }
            busy = true
            let s = slot
            DispatchQueue.global(qos: .userInitiated).async {
                let msg = Self.importFile(url, slot: s)
                DispatchQueue.main.async { busy = false; message = msg; info = ImportDict.info(slot) }
            }
        }
        .alert("导入", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好") { message = nil }
        } message: { Text(message ?? "") }
        .confirmationDialog("删除\(NqTable.label(slot))？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                ImportDict.remove(slot); NqPrefs.setSlotName(slot, "")
                if NqPrefs.tableSlot == slot { NqPrefs.tableSlot = 0 }      // 正在用它：回到拼音
                nameText = ""; info = ImportDict.info(slot)
            }
        } message: { Text("删除后不再出现在「拼音方案」中；正在使用它时键盘回到全拼或双拼。自造词不受影响。") }
    }

    private static func importFile(_ url: URL, slot: Int) -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return "无法读取该文件。" }
        let text: String
        if let mb = ImportDict.mbText(data) {
            guard !mb.isEmpty else { return "无法读取该 MB 文件，文件可能已损坏。" }
            text = mb
        } else {
            guard let t = ImportDict.decode(data) else { return "无法识别文件编码，请另存为 UTF-8 或 UTF-16 后重试。" }
            text = t
        }
        let r = ImportDict.parse(text)
        if r.entries.isEmpty { return "未找到可导入的词条。请确认每行为“词语 编码”或“编码 词语”格式。" }
        if let err = ImportDict.save(r, slot: slot, host: 86) { return err }     // host：念青拼音没有内置五笔，键盘用空底（SlotBase），这个值不用
        var m = "已导入 \(r.entries.count) 条（\(NqTable.label(slot))）。"
        var h = ImportDict.Header()
        h.max = r.codeLength; h.mode = r.mode
        m += "\n" + ImportDict.describe(h) + "。"
        if r.duplicates > 0 { m += "\n重复的行 \(r.duplicates) 条已合并。" }
        if r.skipped > 0 { m += "\n无法识别的行 \(r.skipped) 条已跳过。" }
        if r.truncated { m += "\n超过 \(ImportDict.maxEntries) 条的部分未导入。" }
        m += "\n\n请确认键盘已开启“允许完全访问”，下次弹出键盘时生效。"
        if NqPrefs.tableSlot != slot { m += "\n在「拼音方案」中选择「\(NqTable.label(slot))」后才会使用。" }
        return m
    }
}
