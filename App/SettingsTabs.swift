import SwiftUI
import UIKit

/// 2026-12-07（用户定，设置页改版）：主程序改成底部四个标签 输入 / 外观 / 词库 / 关于。
///   - 白色圆角卡片分组（insetGrouped），组名灰色小字，每组至多一句说明；
///   - 能用分段按钮的不用长列表；每行说明收进右边 ⓘ（点了弹出说明）；
///   - 只有「外观」页顶上有缩小的键盘预览（不能打字；往下滑收成窄条）；不放试打框（试打框只留在 Debug 截图用）。
///   - 「输入」页顶上是预设「默认 | 我的」（NqPreset）。
/// 键盘里的设置页（SettingsPages.swift）不变。
struct RootTabs: View {
    @Environment(\.scenePhase) private var phase
    @State private var tick = 0
    /// 2026-12-11 商店截图（Debug 启动参数 -NQShotTab 0～3 直接打开某一页；正式包里 UserDefaults 没这个值 = 0）
    @State private var tab = UserDefaults.standard.integer(forKey: "NQShotTab")

    var body: some View {
        TabView(selection: $tab) {
            NavigationView { InputTab(tick: $tick) }.navigationViewStyle(.stack)
                .tabItem { Label("输入", systemImage: "keyboard") }.tag(0)
            NavigationView { LookTab(tick: $tick) }.navigationViewStyle(.stack)
                .tabItem { Label("外观", systemImage: "paintpalette") }.tag(1)
            NavigationView { DictTab(tick: $tick) }.navigationViewStyle(.stack)
                .tabItem { Label("词库", systemImage: "books.vertical") }.tag(2)
            NavigationView { AboutTab(tick: $tick) }.navigationViewStyle(.stack)
                .tabItem { Label("关于", systemImage: "info.circle") }.tag(3)
        }
        #if DEBUG
        .onAppear {
            // 2026-12-11 商店截图：-NQShotScheme n 设拼音方案，-NQShotFuzzy 掩码 设模糊音（只模拟器截图用）
            let d = UserDefaults.standard
            if d.object(forKey: "NQShotScheme") != nil { NqPrefs.shuangpin = d.integer(forKey: "NQShotScheme"); tick += 1 }
            if d.object(forKey: "NQShotFuzzy") != nil { NqPrefs.fuzzy = d.integer(forKey: "NQShotFuzzy"); tick += 1 }
        }
        #endif
        .onChange(of: phase) { p in
            if p == .active { SharedPrefs.shared.reload(); IdleCharsStore.reload(); PadBandStore.reload(); tick += 1 }
        }
    }
}

/// ⓘ 弹出的说明
struct SettingInfo: Identifiable {
    let title: String
    let detail: String
    var id: String { title }
}

/// 一个开关行：名称 + ⓘ + 开关
struct OptionRow: View {
    let key: String
    @Binding var tick: Int
    @Binding var info: SettingInfo?

    var body: some View {
        let _ = tick
        if let o = NqOption.all.first(where: { $0.key == key }) {
            HStack(spacing: 8) {
                Text(o.title)
                Button { info = SettingInfo(title: o.title, detail: o.detail) } label: {
                    Image(systemName: "info.circle").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("说明")
                Spacer(minLength: 4)
                Toggle("", isOn: Binding(get: { o.isOn }, set: { SharedPrefs.shared.set($0, forKey: o.key); tick += 1 }))
                    .labelsHidden()
            }
        }
    }
}

/// 页底同步说明（每页一句）
/// 2026-12-10（用户）：震动反馈 关 / 轻 / 中 / 重（App Group 存储键 haptic，默认关；键盘要完全访问才震）
struct HapticPicker: View {
    @Binding var tick: Int
    var body: some View {
        Picker("震动反馈", selection: Binding(get: { NqPrefs.haptic }, set: { NqPrefs.haptic = $0; tick += 1 })) {
            ForEach(0..<NqPrefs.hapticNames.count, id: \.self) { Text(NqPrefs.hapticNames[$0]).tag($0) }
        }
        .pickerStyle(.segmented)
    }
}

/// 2026-12-10（用户）：上档显示——字母键角上的小字 不显示 / 默认 / 同深 / 更深（App Group 存储键 altStyle，默认「默认」）
struct AltStylePicker: View {
    @Binding var tick: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("上档显示")
            Picker("上档显示", selection: Binding(get: { NqPrefs.altStyle }, set: { NqPrefs.altStyle = $0; tick += 1 })) {
                ForEach(0..<NqPrefs.altStyleNames.count, id: \.self) { Text(NqPrefs.altStyleNames[$0]).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }
}

struct SyncNote: View {
    var body: some View {
        Text("这里改的设置需要键盘开启“允许完全访问”才会同步到键盘；未开启时请在键盘里修改：轻点候选栏左侧的「青」，再轻点齿轮。")
    }
}

// MARK: 输入

struct InputTab: View {
    @Binding var tick: Int
    @State private var info: SettingInfo?

    private func keys(_ title: String) -> [String] {
        (NqSettingsLayout.sections.first { $0.title == title }?.rows ?? []).compactMap {
            if case .option(let k) = $0 { return k } else { return nil }
        }
    }

    var body: some View {
        let _ = tick
        Form {
            Section {
                Picker("预设", selection: Binding(get: { NqPreset.isDefault ? 0 : 1 },
                                                set: { $0 == 0 ? NqPreset.useDefault() : NqPreset.useMine(); tick += 1 })) {
                    Text("默认").tag(0)
                    Text("我的").tag(1)
                }
                .pickerStyle(.segmented)
            } header: { Text("预设") } footer: {
                Text("切到「默认」前会先存下你现在的设置，随时切回「我的」。")
            }
            Section {
                Toggle(isOn: Binding(get: { NqPrefs.incognito }, set: { NqPrefs.incognito = $0; tick += 1 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("无痕模式")
                        Text(NqPrefs.incognitoDetail).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } header: { Text("隐私") }
            Section {
                ForEach(keys("输入"), id: \.self) { OptionRow(key: $0, tick: $tick, info: $info) }
                NavigationLink { AtEmailsSettingsView() } label: {      // 2026-12-10 @键短语
                    HStack { Text("@键短语"); Spacer(); Text(NqPrefs.atEmails.isEmpty ? "未设置" : "\(NqPrefs.atEmails.count) 个").foregroundStyle(.secondary) }
                }
            } header: { Text("输入") } footer: {
                Text("空格键上屏联想词默认关闭。")
            }
            Section {
                ForEach(keys("联想"), id: \.self) { OptionRow(key: $0, tick: $tick, info: $info) }
                NavigationLink("默认候选字") { IdleCharsSettingsView() }
            } header: { Text("联想") }
            Section {
                NavigationLink("自定义快捷标点键位") { PunctKeyPage() }
                if UIDevice.current.userInterfaceIdiom == .pad {
                    NavigationLink("上排快捷键") { PadBandSettingsView() }
                }
            } header: { Text("标点") } footer: { SyncNote() }
        }
        .navigationTitle("输入")
        .alert(item: $info) { i in Alert(title: Text(i.title), message: Text(i.detail)) }
        .onAppear { SharedPrefs.shared.reload(); tick += 1 }
    }
}

// MARK: 外观

private struct LookOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct LookTab: View {
    @Binding var tick: Int
    @State private var info: SettingInfo?
    @State private var collapsed = false
    @State private var scaleP = NqPrefs.keyScale(landscape: false)
    @State private var scaleL = NqPrefs.keyScale(landscape: true)

    var body: some View {
        let _ = tick
        VStack(spacing: 0) {
            KeyboardPreview(collapsed: collapsed, tick: tick)
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 6)
                .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { collapsed.toggle() } }
            Form {
                Section {
                    GeometryReader { g in
                        Color.clear.preference(key: LookOffsetKey.self, value: g.frame(in: .named("look")).minY)
                    }
                    .frame(height: 0)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    Picker("中文键盘布局", selection: Binding(get: { NqPrefs.t9 ? 1 : 0 }, set: { NqPrefs.t9 = $0 == 1; tick += 1 })) {
                        Text("26 键").tag(0)
                        Text("九宫格").tag(1)
                    }
                    .pickerStyle(.segmented)
                    OptionRow(key: "zhUpper", tick: $tick, info: $info)
                    OptionRow(key: "numRow", tick: $tick, info: $info)      // 2026-12-10 独立数字行
                    AltStylePicker(tick: $tick)                              // 2026-12-10 上档显示
                    OptionRow(key: "autoCap", tick: $tick, info: $info)
                    OptionRow(key: "apostrophe", tick: $tick, info: $info)
                } header: { Text("布局") }
                Section {
                    Picker("界面风格", selection: Binding(get: { ColorThemes.normalizedStyle(NqPrefs.skin) }, set: { NqPrefs.skin = $0; tick += 1 })) {
                        ForEach(ColorThemes.styleOrder, id: \.self) { Text(NqSettingsLayout.skinNames[$0]).tag($0) }
                    }
                    .pickerStyle(.menu)      // 2026-12-13：六种风格分段控件放不下，改菜单（同一个存值）
                    Picker("皮肤", selection: Binding(get: { SkinCatalog.index(of: NqPrefs.skinPack) }, set: { NqPrefs.skinPack = SkinCatalog.id(at: $0); tick += 1 })) {
                        ForEach(0..<SkinCatalog.choiceNames.count, id: \.self) { Text(SkinCatalog.choiceNames[$0]).tag($0) }
                    }
                    if PhotoSkin.isPhoto(NqPrefs.skinPack) { PhotoSkinSettings(tick: $tick) }
                    if NqPrefs.skin == 3 {
                        Text("自定义颜色需对照键盘效果调整，请在键盘里设置：「青」› 齿轮 › 键盘与外观 › 自定义颜色。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } header: { Text("风格与皮肤") } footer: {
                    Text("选了皮肤时皮肤优先，界面风格只影响没有皮肤的地方。")
                }
                Section {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("竖屏 \(Int((scaleP * 100).rounded()))%")
                        Slider(value: $scaleP, in: NqPrefs.keyScaleRange, step: 0.01, onEditingChanged: { e in
                            if !e { NqPrefs.setKeyScale(scaleP, landscape: false); tick += 1 }
                        })
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("横屏 \(Int((scaleL * 100).rounded()))%")
                        Slider(value: $scaleL, in: NqPrefs.keyScaleRange, step: 0.01, onEditingChanged: { e in
                            if !e { NqPrefs.setKeyScale(scaleL, landscape: true); tick += 1 }
                        })
                    }
                    if abs(scaleP - 1) > 0.001 || abs(scaleL - 1) > 0.001 {
                        Button("恢复 100%") {
                            scaleP = 1; scaleL = 1
                            NqPrefs.setKeyScale(1, landscape: false); NqPrefs.setKeyScale(1, landscape: true); tick += 1
                        }
                    }
                } header: { Text("键盘高度") } footer: {
                    Text("只改按键区的高度，候选栏不变；下次弹出键盘时生效。")
                }
                Section {
                    Toggle("按键声音", isOn: Binding(get: { NqPrefs.clicks }, set: { NqPrefs.clicks = $0; tick += 1 }))
                    HapticPicker(tick: $tick)
                } header: { Text("声音与震动") } footer: {
                    Text("按键声音还需要在系统“设置 › 声音与触感 › 键盘反馈”里打开声音。震动反馈需要在系统设置里给念青拼音打开“完全访问”，没开时不震。")
                }
                Section { EmptyView() } footer: { SyncNote() }
            }
            .coordinateSpace(name: "look")
            .onPreferenceChange(LookOffsetKey.self) { y in
                let c = y < -24
                if c != collapsed { withAnimation(.easeInOut(duration: 0.2)) { collapsed = c } }
            }
        }
        .background(Color(UIColor.systemGroupedBackground))
        .navigationTitle("外观")
        .navigationBarTitleDisplayMode(.inline)
        .alert(item: $info) { i in Alert(title: Text(i.title), message: Text(i.detail)) }
        .onAppear {
            SharedPrefs.shared.reload()
            scaleP = NqPrefs.keyScale(landscape: false); scaleL = NqPrefs.keyScale(landscape: true)
            tick += 1
        }
    }
}

/// 外观页顶上的键盘预览：按现在的皮肤 / 风格 / 布局 / 高度画一个缩小的键盘（不能打字）。collapsed = 只剩候选栏那一条
struct KeyboardPreview: View {
    let collapsed: Bool
    let tick: Int
    @Environment(\.colorScheme) private var scheme

    private var dark: Bool { scheme == .dark }

    var body: some View {
        let _ = tick
        let look = PreviewLook.current(dark: dark)
        let keysH: CGFloat = 150 * CGFloat(NqPrefs.keyScale(landscape: false))
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text("青").font(.system(size: 15, weight: .semibold)).foregroundColor(look.accent)
                ForEach(["念", "青", "拼音", "输入", "法"], id: \.self) { w in
                    Text(w).font(.system(size: 15)).foregroundColor(look.text)
                }
                Spacer()
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(look.photo == nil ? look.bar : Color.clear)
            if !collapsed {
                keysView(look).frame(height: keysH)
            }
        }
        .background(
            ZStack {
                look.background
                if let p = look.photo {
                    Image(uiImage: p).resizable().scaledToFill()
                    if dark && look.photoNeedsDim { Color.black.opacity(0.42) }
                }
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityLabel("键盘预览")
        .allowsHitTesting(true)
    }

    @ViewBuilder private func keysView(_ look: PreviewLook) -> some View {
        if NqPrefs.t9 {
            VStack(spacing: 6) {
                ForEach(0..<4, id: \.self) { r in
                    HStack(spacing: 6) {
                        ForEach(0..<4, id: \.self) { c in
                            key(r == 3 ? (c == 1 ? "空格" : "") : (c == 0 || c == 3 ? "" : "\(r * 3 + c + 1)"),
                                look, special: c == 0 || c == 3 || r == 3, accent: r == 3 && c == 3)
                        }
                    }
                }
            }
            .padding(6)
        } else {
            let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map { r -> [String] in
                let up = NqOption.all.first { $0.key == "zhUpper" }?.isOn ?? false
                return r.map { up ? String($0).uppercased() : String($0) }
            }
            VStack(spacing: 7) {
                ForEach(0..<3, id: \.self) { i in
                    HStack(spacing: 5) {
                        if i == 2 { key("⇧", look, special: true).frame(width: 34) }
                        if i == 1 { Spacer(minLength: 10) }
                        ForEach(rows[i], id: \.self) { key($0, look) }
                        if i == 1 { Spacer(minLength: 10) }
                        if i == 2 { key("⌫", look, special: true).frame(width: 34) }
                    }
                }
                HStack(spacing: 5) {
                    key("123", look, special: true).frame(width: 44)
                    key("中", look, special: true).frame(width: 34)
                    key("念青拼音", look)
                    key("，。", look).frame(width: 34)
                    key("发送", look, special: true, accent: true).frame(width: 54)
                }
            }
            .padding(.horizontal, 4).padding(.vertical, 6)
        }
    }

    private func key(_ t: String, _ look: PreviewLook, special: Bool = false, accent: Bool = false) -> some View {
        Text(t)
            .font(.system(size: t.count > 2 ? 10 : 14))
            .foregroundColor(accent ? .white : look.textColor(t))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(accent ? look.accent : (special ? look.special : look.key)))
    }
}

/// 预览用的颜色和图（主程序读不到键盘的 Theme / SkinStore，这里按同样的值近似）
struct PreviewLook {
    var background: Color
    var bar: Color
    var key: Color
    var special: Color
    var text: Color
    var accent: Color
    var letters: [Color]? = nil      // 2026-12-13 彩色主题：字母按列上色（ColorThemes.letterColumn）
    var photo: UIImage?
    /// 2026-12-13 键上字的颜色：彩色主题的字母用列色，其余 text
    func textColor(_ t: String) -> Color {
        if let c = letters, t.count == 1, let ch = t.first, let i = ColorThemes.letterColumn(ch) { return c[i] }
        return text
    }
    var photoNeedsDim = false

    private static func c(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r / 255, green: g / 255, blue: b / 255) }

    private static func classicLook(dark: Bool) -> PreviewLook {
        dark ? PreviewLook(background: c(32, 32, 32), bar: c(32, 32, 32), key: c(107, 107, 107), special: c(70, 70, 70), text: .white, accent: c(10, 132, 255))
             : PreviewLook(background: c(224, 225, 232), bar: c(224, 225, 232), key: .white, special: c(172, 177, 187), text: .black, accent: c(0, 122, 255))
    }

    static func current(dark: Bool) -> PreviewLook {
        var l: PreviewLook
        switch NqPrefs.skin {
        case ColorThemes.rainbowStyle, ColorThemes.auroraStyle:      // 2026-12-13 彩虹 / 极光幻彩：跟随系统深浅色，色值同键盘（ColorThemes.swift）
            let v = ColorThemes.variant(style: NqPrefs.skin, dark: dark) ?? ColorThemes.rainbow.light
            func h(_ x: UInt32) -> Color { let c = ColorThemes.rgb(x); return Color(red: c.r, green: c.g, blue: c.b) }
            l = PreviewLook(background: h(v.keyboardBackground), bar: h(v.candidateBarBackground), key: h(v.letterKeyBackground),
                            special: h(v.functionKeyBackground), text: h(v.functionIconColor), accent: h(v.returnKeyBackground),
                            letters: v.columnLetterColors.map(h))
        case 1: l = PreviewLook(background: c(255, 222, 234), bar: c(255, 222, 234), key: c(255, 244, 248), special: c(250, 196, 218), text: c(110, 62, 88), accent: c(236, 72, 140))
        case 2: l = PreviewLook(background: c(214, 238, 252), bar: c(214, 238, 252), key: c(240, 250, 255), special: c(176, 214, 240), text: c(18, 62, 104), accent: c(0, 112, 192))
        default:
            l = classicLook(dark: dark)
        }
        let id = SkinCatalog.normalized(NqPrefs.skinPack)
        guard !id.isEmpty else { return l }
        if ColorThemes.isColorStyle(NqPrefs.skin) { l = classicLook(dark: dark) }      // 2026-12-13：选了皮肤时皮肤优先，彩色主题不叠加（同键盘：以经典为底）
        if let r = image(id: id, dark: dark) {
            l.photo = r.0
            l.photoNeedsDim = r.1
            if PhotoSkin.isPhoto(id) {
                let a = PhotoSkin.keyAlpha
                l.key = dark ? Color(white: 0.16).opacity(a) : Color.white.opacity(a)
                l.special = dark ? Color(white: 0.30).opacity(min(0.95, a + 0.1)) : Color(white: 0.80).opacity(min(0.95, a + 0.1))
                l.text = dark ? .white : .black
            }
        }
        return l
    }

    /// 键盘扩展包（.appex）里的资源
    private static var extURL: URL? {
        guard let p = Bundle.main.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(at: p, includingPropertiesForKeys: nil) else { return nil }
        return items.first { $0.pathExtension == "appex" }
    }
    private static func ext(_ name: String) -> UIImage? {
        guard let u = extURL else { return nil }
        for e in ["jpg", "png"] {
            let f = u.appendingPathComponent(name + "." + e)
            if let i = UIImage(contentsOfFile: f.path) { return i }
        }
        return nil
    }
    /// (图, 深色要不要压暗)
    static func image(id: String, dark: Bool) -> (UIImage, Bool)? {
        if id == PhotoSkin.userId {
            guard let u = PhotoSkin.groupURL, let i = UIImage(contentsOfFile: u.path) else { return nil }
            return (i, true)
        }
        if PhotoSkin.isPhoto(id) {
            let suf = PhotoSkin.formSuffix ?? ""
            let v = dark ? "dark" : "light"
            if let i = ext("skin_\(id)_\(v)\(suf)") ?? ext("skin_\(id)_\(v)") { return (i, false) }
            if dark, let i = ext("skin_\(id)_light\(suf)") ?? ext("skin_\(id)_light") { return (i, true) }
            return nil
        }
        let v = dark ? "dark" : "light"
        if let i = ext("skin_\(id)_keyboardBg_\(v)") ?? ext("skin_\(id)_candBarBg_\(v)") { return (i, false) }
        return nil
    }
}

// MARK: 词库

struct DictTab: View {
    @Binding var tick: Int

    var body: some View {
        let _ = tick
        // 2026-12-13（用户）：加回一号 / 二号词库——导入了的出现在方案里（键盘「词库」里同一组选择，App Group 同步）
        let avail = Set(ImportDict.slots.filter { ImportDict.exists($0) })
        let choices = Array(0..<ShuangpinData.names.count) + ImportDict.slots.filter { avail.contains($0) }.map { NqPrefs.slotChoiceBase + $0 }
        Form {
            // 念青拼音（2026-12-10 用户定）：全拼 + 八种双拼，名字「全拼」「双拼-方案名」，默认全拼
            Section {
                Picker("拼音方案", selection: Binding(get: { NqPrefs.schemeChoice(available: avail) }, set: { NqPrefs.pickScheme($0); tick += 1 })) {
                    ForEach(choices, id: \.self) { v in
                        Text(v > NqPrefs.slotChoiceBase ? NqTable.label(v - NqPrefs.slotChoiceBase) : (v == 0 ? "全拼" : "双拼-" + ShuangpinData.names[v])).tag(v)
                    }
                }
                #if DEBUG
                .modifier(ShotInlinePicker())    // 2026-12-11 商店截图：-NQShotInline YES 时九种方案整列展开
                #endif
            } header: { Text("输入方案") } footer: {
                Text("全拼可以只打声母（简拼，如 bjdx = 北京大学），也可以连着打一整句，空格上屏第一个候选。双拼每两键一个字，最后单独一键算声母；选微软、搜狗、紫光双拼时，26 键第二行 L 右边多一个分号键（ing）。九宫格用全拼（不跟双拼；选一号 / 二号词库时按词库的编码）：1 键分词，左栏点音节可以定下这一段。键盘里点「青」›「加词」可以手动加词：读音可改（多音字），可设全拼、首字母或自定编码，打编码时排第一。自造词、手动加的词和调频只存在本机。")
            }
            // 2026-12-13（用户）：一号 / 二号自定义词库（同念青五笔的一号、二号词库）：导入 TXT / MB，选中时键盘按词库里的编码打字
            Section {
                NavigationLink { ImportDictView() } label: {
                    HStack {
                        Text("一号 / 二号词库")
                        Spacer()
                        Text(avail.isEmpty ? "未导入" : ImportDict.slots.filter { avail.contains($0) }.map { NqTable.label($0) }.joined(separator: "、"))
                            .foregroundStyle(.secondary)
                    }
                }
            } header: { Text("自定义词库") } footer: {
                Text("导入自己的编码词库（如其他形码、自定义拼音编码），导入后在上面「拼音方案」或键盘设置里选用；自造词、词序与拼音分开保存。需在键盘开启“允许完全访问”。")
            }
            // 2026-12-10（用户）：模糊音，默认全关；全拼、双拼、简拼、九宫格都管
            Section {
                ForEach(0..<NqPrefs.fuzzyPairs.count, id: \.self) { i in
                    Toggle(NqPrefs.fuzzyPairs[i], isOn: Binding(get: { NqPrefs.fuzzy & (1 << i) != 0 },
                                                               set: { NqPrefs.fuzzy = $0 ? (NqPrefs.fuzzy | (1 << i)) : (NqPrefs.fuzzy & ~(1 << i)); tick += 1 }))
                }
            } header: { Text("模糊音") } footer: {
                Text(NqPrefs.fuzzyNote)
            }
        }
        .navigationTitle("词库")
        .onAppear { SharedPrefs.shared.reload(); tick += 1 }
    }
}

#if DEBUG
/// 2026-12-11 商店截图（Debug 专用）：-NQShotInline YES → 拼音方案整列展开（.inline）
struct ShotInlinePicker: ViewModifier {
    func body(content: Content) -> some View {
        if UserDefaults.standard.bool(forKey: "NQShotInline") { content.pickerStyle(.inline) } else { content }
    }
}
#endif

// MARK: 关于

struct AboutTab: View {
    @Binding var tick: Int
    #if DEBUG
    @State private var text = ""
    @FocusState private var focused: Bool
    #endif

    var body: some View {
        let _ = tick
        List {
            Section { AddKeyboardSteps() } header: { Text("添加键盘") }
            #if DEBUG
            Section("输入测试（Debug）") { TestField(text: $text, focused: $focused) }
            #endif
            Section {
                NavigationLink { HelpView() } label: { Label("使用说明", systemImage: "book") }
                NavigationLink { PrivacyPolicyView() } label: { Label("隐私政策", systemImage: "hand.raised") }
                NavigationLink { LicensesView() } label: { Label("开源许可", systemImage: "doc.plaintext") }
                #if !NQ_APPSTORE
                NavigationLink { StartupLogView() } label: { Label("键盘启动记录", systemImage: "waveform.path.ecg") }
                #endif
            }
            Section {
                HStack {
                    Text("版本")
                    Spacer()
                    Text("\(NqApp.name) \(AppVersion.short)").foregroundStyle(.secondary)
                }
            } footer: {
                Text("念青拼音不联网，不收集任何输入内容。")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("念青拼音")
    }
}

// MARK: 快捷标点键位（2026-12-07 用户同意的新做法）

/// 顶上「中文 | 英文」切换；一排格子 = 点按、上划、长按一排（每个符号一格，末尾「＋」）；选中一格，在下面按分类挑符号。
struct PunctKeyPage: View {
    private enum Slot: Equatable { case tap, up, long(Int), add }
    @State private var english = false
    @State private var cfg = PunctKeyStore.load()
    @State private var slot: Slot = .tap
    @State private var cat = 0

    private let cols = [GridItem(.adaptive(minimum: 44), spacing: 8)]

    var body: some View {
        Form {
            Section {
                Picker("键", selection: Binding(get: { english ? 1 : 0 }, set: { english = $0 == 1; cfg = PunctKeyStore.load(english: english); slot = .tap })) {
                    Text("中文「，。」键").tag(0)
                    Text("英文「,.」键").tag(1)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(english ? "全面屏 iPhone 英文键盘空格右边的键。" : "中文 26 键空格右边的键；iPad 的 ，。、 三个键不受影响。")
            }
            Section {
                HStack(spacing: 10) {
                    tile(cfg.tap, caption: "点按", on: slot == .tap) { slot = .tap }
                    tile(cfg.up, caption: "上划", on: slot == .up) { slot = .up }
                    Spacer()
                }
            } header: { Text("点按与上划") }
            Section {
                LazyVGrid(columns: cols, spacing: 8) {
                    ForEach(Array(cfg.long.enumerated()), id: \.offset) { i, v in
                        tile(v, caption: v == cfg.longDefault ? "默认" : " ", on: slot == .long(i)) { slot = .long(i) }
                    }
                    if cfg.long.count < PunctKeyConfig.maxLong {
                        tile("＋", caption: "加一个", on: slot == .add) { slot = .add }
                    }
                }
                .padding(.vertical, 4)
                if case .long(let i) = slot, i < cfg.long.count {
                    HStack {
                        Button("设为默认") { cfg.longDefault = cfg.long[i]; save() }
                        Spacer()
                        Button { move(i, by: -1) } label: { Image(systemName: "arrow.left") }.disabled(i == 0)
                        Button { move(i, by: 1) } label: { Image(systemName: "arrow.right") }.disabled(i >= cfg.long.count - 1)
                        Spacer()
                        Button("删除这个符号", role: .destructive) {
                            guard cfg.long.count > 1 else { return }
                            cfg.long.remove(at: i); slot = .add; save()
                        }
                        .disabled(cfg.long.count <= 1)
                    }
                    .buttonStyle(.borderless)
                }
            } header: { Text("长按一排（\(cfg.long.count)/\(PunctKeyConfig.maxLong)）") } footer: {
                Text("选中上面一格，再在下面挑一个符号替换它；选「＋」则加到末尾。")
            }
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(0..<PunctKeyConfig.categories.count, id: \.self) { i in
                            Button { cat = i } label: {
                                Text(PunctKeyConfig.categories[i].name)
                                    .font(.subheadline.weight(cat == i ? .semibold : .regular))
                                    .padding(.horizontal, 14).padding(.vertical, 6)
                                    .foregroundColor(cat == i ? .white : .primary)
                                    .background(Capsule().fill(cat == i ? Color.accentColor : Color(UIColor.tertiarySystemFill)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                LazyVGrid(columns: cols, spacing: 8) {
                    ForEach(PunctKeyConfig.categories[cat].items, id: \.self) { v in
                        Button { pick(v) } label: {
                            Text(v).font(.system(size: 20))
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(UIColor.tertiarySystemFill)))
                                .foregroundColor(.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            } header: { Text("挑选符号") }
            Section {
                Button("恢复默认") { cfg = english ? .englishDefaults : .defaults; slot = .tap; save() }
            } footer: { SyncNote() }
        }
        .navigationTitle("快捷标点键位")
    }

    private func tile(_ t: String, caption: String, on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(spacing: 3) {
                Text(t).font(.system(size: 20))
                    .frame(width: 48, height: 40)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(UIColor.tertiarySystemFill)))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(on ? Color.accentColor : .clear, lineWidth: 2))
                Text(caption).font(.caption2).foregroundStyle(.secondary)
            }
            .foregroundColor(.primary)
        }
        .buttonStyle(.plain)
    }

    private func pick(_ v: String) {
        switch slot {
        case .tap: cfg.tap = v
        case .up: cfg.up = v
        case .long(let i):
            guard i < cfg.long.count else { return }
            if let j = cfg.long.firstIndex(of: v), j != i { cfg.long.swapAt(i, j) }
            else {
                if cfg.longDefault == cfg.long[i] { cfg.longDefault = v }
                cfg.long[i] = v
            }
        case .add:
            guard !cfg.long.contains(v), cfg.long.count < PunctKeyConfig.maxLong else { return }
            cfg.long.append(v)
        }
        save()
    }

    private func move(_ i: Int, by d: Int) {
        let j = i + d
        guard j >= 0, j < cfg.long.count else { return }
        cfg.long.swapAt(i, j)
        slot = .long(j)
        save()
    }

    private func save() {
        cfg = cfg.normalized(english: english)
        PunctKeyStore.save(cfg, english: english)
    }
}


// MARK: 2026-12-10 @键短语

/// 最多 5 个邮箱（有先后，可拖动排序、左滑删除），存在 App Group（NqPrefs.atEmails，存时 AtPhrase.normalize 去空白 / 空 / 重复）。
/// 2026-12-13（用户 12:23）键盘里所有 @ 键长按 = 同一排（AtPhrase.barChoices：邮箱在前、＠ @ 最后，没设只有 ＠ @），原样上屏不记录；
struct AtEmailsSettingsView: View {
    @State private var list: [String] = NqPrefs.atEmails
    @Environment(\.editMode) private var editMode

    var body: some View {
        Form {
            Section {
                ForEach(list.indices, id: \.self) { i in
                    TextField("邮箱 \(i + 1)", text: Binding(get: { i < list.count ? list[i] : "" },
                                                            set: { if i < list.count { list[i] = $0 } }),
                              onCommit: save)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                .onDelete { list.remove(atOffsets: $0); save() }
                .onMove { list.move(fromOffsets: $0, toOffset: $1); save() }
                if list.count < AtPhrase.maxCount {
                    Button("添加") { list.append("") }
                }
            } header: { Text("最多 \(AtPhrase.maxCount) 个，按顺序排列") } footer: {
                Text("键盘里所有 @ 键（中文候选栏 @、英文候选栏右边的 @、符号页和符号面板的 @）长按都弹出同一排：这些邮箱在前（只设了一个也弹），全角＠、半角@ 在后；没设时只有 ＠ @。滑到要的松手上屏，原样输入，不进联想和记录。「，。」、英文「.」、数字页「%」、字母键等长按一排不变。打着拼音时先上屏首选再输入。键盘要打开“允许完全访问”才能读到这里的设置。")
            }
        }
        .navigationTitle("@键短语")
        .toolbar { EditButton() }
        .onDisappear(perform: save)
    }

    private func save() {
        NqPrefs.atEmails = list
    }
}
