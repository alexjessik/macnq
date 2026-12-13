import SwiftUI
import UIKit

/// 2026-12-07（用户定，同五筆的設定頁改版）：主程式改成底部四個標籤 輸入 / 外觀 / 詞庫 / 關於。
///   - 白色圓角卡片分組（insetGrouped），組名灰色小字，每組至多一句說明；
///   - 能用分段按鈕的不用長列表；每行說明收進右邊 ⓘ（點了彈出說明）；
///   - 只有「外觀」頁頂上有縮小的鍵盤預覽（不能打字；往下滑收成窄條）；不放試打框（試打框只留在 Debug 截圖用的舊首頁 ContentView）。
///   - 「輸入」頁頂上是設定組合「預設 | 我的」（NqPreset）。
///   - 內購：皮膚、導入詞庫仍是完整版功能（未解鎖時皮膚一行進購買頁；導入詞庫頁自己處理）；「完整版」入口在「關於」。
/// 鍵盤裏的設定頁（Panels.swift）同樣按這四個標籤分組。
struct RootTabs: View {
    @Environment(\.scenePhase) private var phase
    @State private var tick = 0
    @ObservedObject private var store = NqStore.shared     // 內購解鎖狀態

    var body: some View {
        TabView {
            NavigationView { InputTab(tick: $tick) }.navigationViewStyle(.stack)
                .tabItem { Label("輸入", systemImage: "keyboard") }
            NavigationView { LookTab(tick: $tick) }.navigationViewStyle(.stack)
                .tabItem { Label("外觀", systemImage: "paintpalette") }
            NavigationView { DictTab(tick: $tick) }.navigationViewStyle(.stack)
                .tabItem { Label("詞庫", systemImage: "books.vertical") }
            NavigationView { AboutTab(tick: $tick) }.navigationViewStyle(.stack)
                .tabItem { Label("關於", systemImage: "info.circle") }
        }
        .onChange(of: phase) { p in
            if p == .active {
                SharedPrefs.shared.reload(); IdleCharsStore.reload(); PadBandStore.reload(); tick += 1
                Task { await store.refresh() }     // 內購：回到前台時按現有權益重算（退款等）
            }
        }
    }
}

/// ⓘ 彈出的說明
struct SettingInfo: Identifiable {
    let title: String
    let detail: String
    var id: String { title }
}

/// 一個開關行：名稱 + ⓘ + 開關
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
                .accessibilityLabel("說明")
                Spacer(minLength: 4)
                Toggle("", isOn: Binding(get: { o.isOn }, set: { SharedPrefs.shared.set($0, forKey: o.key); tick += 1 }))
                    .labelsHidden()
            }
            .padding(.leading, key == "spaceSeg" ? 16 : 0)       // 2026-12-06：整句切分從屬於空格上屏
        }
    }
}

/// 頁底同步說明（每頁一句）
/// 2026-12-10（用户）：震動反饋 關 / 輕 / 中 / 重（App Group 存儲鍵 haptic，預設關；鍵盤要完全訪問才震）
struct HapticPicker: View {
    @Binding var tick: Int
    var body: some View {
        Picker("震動反饋", selection: Binding(get: { NqPrefs.haptic }, set: { NqPrefs.haptic = $0; tick += 1 })) {
            ForEach(0..<NqPrefs.hapticNames.count, id: \.self) { Text(NqPrefs.hapticNames[$0]).tag($0) }
        }
        .pickerStyle(.segmented)
    }
}

/// 2026-12-10（用户）：上檔顯示——字母鍵角上的小字 不顯示 / 預設 / 同深 / 更深（App Group 存儲鍵 altStyle，預設「預設」）
struct AltStylePicker: View {
    @Binding var tick: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("上檔顯示")
            Picker("上檔顯示", selection: Binding(get: { NqPrefs.altStyle }, set: { NqPrefs.altStyle = $0; tick += 1 })) {
                ForEach(0..<NqPrefs.altStyleNames.count, id: \.self) { Text(NqPrefs.altStyleNames[$0]).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }
}

struct SyncNote: View {
    var body: some View {
        Text("這裏改的設定需要鍵盤開啟「允許完全取用」才會同步到鍵盤；未開啟時請在鍵盤裏修改：輕點候選欄左側的「青」，再輕點齒輪。")
    }
}

/// 分組裏的一行（開關以外的行：簡繁轉換、預設候選字、快捷標點、上排快捷鍵）
struct SettingRowView: View {
    let row: NqSettingsLayout.Row
    @Binding var tick: Int
    @Binding var info: SettingInfo?

    var body: some View {
        let _ = tick
        switch row {
        case .option(let key):
            // 整句切分只在空格上屏開着時顯示
            if key != "spaceSeg" || NqOption.all.first(where: { $0.key == "spaceCommit" })?.isOn == true {
                OptionRow(key: key, tick: $tick, info: $info)
            }
        case .conv:
            Picker("簡繁轉換", selection: Binding(get: { NqPrefs.conv }, set: { NqPrefs.conv = $0; tick += 1 })) {
                Text("不轉換").tag(0)
                Text("转为简体").tag(1)
                Text("轉為繁體").tag(2)
            }
        case .idleChars:
            NavigationLink("預設候選字") { IdleCharsSettingsView() }
        case .punctKey:
            NavigationLink("自定義快捷標點鍵位") { PunctKeyPage() }
        case .padBand:
            if UIDevice.current.userInterfaceIdiom == .pad {
                NavigationLink("上排快捷鍵") { PadBandSettingsView() }
            }
        default:
            EmptyView()
        }
    }
}

// MARK: 輸入

struct InputTab: View {
    @Binding var tick: Int
    @State private var info: SettingInfo?

    private func rows(_ title: String) -> [NqSettingsLayout.Row] {
        (NqSettingsLayout.sections(pad: UIDevice.current.userInterfaceIdiom == .pad).first { $0.title == title }?.rows ?? []).filter { $0 != .edition }
    }

    var body: some View {
        let _ = tick
        Form {
            Section {
                Picker("設定組合", selection: Binding(get: { NqPreset.isDefault ? 0 : 1 },
                                                set: { $0 == 0 ? NqPreset.useDefault() : NqPreset.useMine(); tick += 1 })) {
                    Text("預設").tag(0)
                    Text("我的").tag(1)
                }
                .pickerStyle(.segmented)
            } header: { Text("設定組合") } footer: {
                Text("切到「預設」前會先存下你現在的設定，隨時切回「我的」。")
            }
            Section {
                Toggle(isOn: Binding(get: { NqPrefs.incognito }, set: { NqPrefs.incognito = $0; tick += 1 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("無痕模式")
                        Text(NqPrefs.incognitoDetail).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } header: { Text("隱私") }
            Section {
                ForEach(Array(rows("輸入").enumerated()), id: \.offset) { _, r in SettingRowView(row: r, tick: $tick, info: $info) }
                NavigationLink { AtEmailsSettingsView() } label: {      // 2026-12-10 @鍵短語
                    HStack { Text("@鍵短語"); Spacer(); Text(NqPrefs.atEmails.isEmpty ? "未設定" : "\(NqPrefs.atEmails.count) 個").foregroundStyle(.secondary) }
                }
            } header: { Text("輸入") } footer: {
                Text("智能調頻、空格鍵上屏聯想詞預設關閉。")
            }
            Section {
                ForEach(Array(rows("猜詞與聯想").enumerated()), id: \.offset) { _, r in SettingRowView(row: r, tick: $tick, info: $info) }
            } header: { Text("猜詞與聯想") } footer: {
                Text("猜的詞不會自動存成自造詞。")
            }
            Section {
                ForEach(Array(rows("標點").enumerated()), id: \.offset) { _, r in SettingRowView(row: r, tick: $tick, info: $info) }
            } header: { Text("標點") } footer: { SyncNote() }
        }
        .navigationTitle("輸入")
        .alert(item: $info) { i in Alert(title: Text(i.title), message: Text(i.detail)) }
        .onAppear { SharedPrefs.shared.reload(); tick += 1 }
    }
}

// MARK: 外觀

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
    @ObservedObject private var store = NqStore.shared     // 內購：皮膚是完整版功能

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
                    Picker("中文鍵盤佈局", selection: Binding(get: { NqPrefs.t9 ? 1 : 0 }, set: { NqPrefs.t9 = $0 == 1; tick += 1 })) {
                        Text("26 鍵").tag(0)
                        Text("九宮格").tag(1)
                    }
                    .pickerStyle(.segmented)
                    Picker("中文鍵面", selection: Binding(get: { NqPrefs.cjFace }, set: { NqPrefs.cjFace = $0; tick += 1 })) {
                        Text("字根").tag(0)
                        Text("大寫字母").tag(1)
                        Text("小寫字母").tag(2)
                    }
                    .pickerStyle(.segmented)
                    OptionRow(key: "cjLatin", tick: $tick, info: $info)
                    OptionRow(key: "splitPunct", tick: $tick, info: $info)
                    OptionRow(key: "numRow", tick: $tick, info: $info)      // 2026-12-10 獨立數字行
                    AltStylePicker(tick: $tick)                              // 2026-12-10 上檔顯示
                    OptionRow(key: "autoCap", tick: $tick, info: $info)
                    OptionRow(key: "apostrophe", tick: $tick, info: $info)
                } header: { Text("佈局") }
                Section {
                    Picker("界面風格", selection: Binding(get: { ColorThemes.normalizedStyle(NqPrefs.skin) }, set: { NqPrefs.skin = $0; tick += 1 })) {
                        ForEach(ColorThemes.styleOrder, id: \.self) { Text(NqSettingsLayout.skinNames[$0]).tag($0) }
                    }
                    .pickerStyle(.menu)      // 2026-12-13：六種風格分段控件放不下，改菜單（同一個存值）
                    if !store.unlocked { LockedFeatureRow(feature: "皮膚") } else {
                        Picker("皮膚", selection: Binding(get: { SkinCatalog.index(of: NqPrefs.skinPack) }, set: { NqPrefs.skinPack = SkinCatalog.id(at: $0); tick += 1 })) {
                            ForEach(0..<SkinCatalog.choiceNames.count, id: \.self) { Text(SkinCatalog.choiceNames[$0]).tag($0) }
                        }
                        if PhotoSkin.isPhoto(NqPrefs.skinPack) { PhotoSkinSettings(tick: $tick) }
                    }
                    if NqPrefs.skin == 3 {
                        Text("自定義顏色需對照鍵盤效果調整，請在鍵盤內設定：「青」› 齒輪 › 外觀 › 自定義顏色。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } header: { Text("風格與皮膚") } footer: {
                    Text("選了皮膚時皮膚優先，界面風格隻影響沒有皮膚的地方。皮膚屬完整版功能。")
                }
                Section {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("豎屏 \(Int((scaleP * 100).rounded()))%")
                        Slider(value: $scaleP, in: NqPrefs.keyScaleRange, step: 0.01, onEditingChanged: { e in
                            if !e { NqPrefs.setKeyScale(scaleP, landscape: false); tick += 1 }
                        })
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("橫屏 \(Int((scaleL * 100).rounded()))%")
                        Slider(value: $scaleL, in: NqPrefs.keyScaleRange, step: 0.01, onEditingChanged: { e in
                            if !e { NqPrefs.setKeyScale(scaleL, landscape: true); tick += 1 }
                        })
                    }
                    if abs(scaleP - 1) > 0.001 || abs(scaleL - 1) > 0.001 {
                        Button("恢復 100%") {
                            scaleP = 1; scaleL = 1
                            NqPrefs.setKeyScale(1, landscape: false); NqPrefs.setKeyScale(1, landscape: true); tick += 1
                        }
                    }
                } header: { Text("鍵盤高度") } footer: {
                    Text("只改按鍵區的高度，候選欄不變；下次彈出鍵盤時生效。")
                }
                Section {
                    Toggle("按鍵聲音", isOn: Binding(get: { NqPrefs.clicks }, set: { NqPrefs.clicks = $0; tick += 1 }))
                    HapticPicker(tick: $tick)
                } header: { Text("聲音與震動") } footer: {
                    Text("按鍵聲音還需要在系統「設定 › 聲音與觸覺 › 鍵盤回饋」裏開啟聲音。震動反饋需要在系統設定裏為念青輸入法開啟「允許完全取用」，沒開時不震。")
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
        .navigationTitle("外觀")
        .navigationBarTitleDisplayMode(.inline)
        .alert(item: $info) { i in Alert(title: Text(i.title), message: Text(i.detail)) }
        .onAppear {
            SharedPrefs.shared.reload()
            scaleP = NqPrefs.keyScale(landscape: false); scaleL = NqPrefs.keyScale(landscape: true)
            tick += 1
        }
    }
}

/// 外觀頁頂上的鍵盤預覽：按現在的皮膚 / 風格 / 佈局 / 高度畫一個縮小的鍵盤（不能打字）。collapsed = 只剩候選欄那一條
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
                ForEach(["念", "青", "倉頡", "輸入", "法"], id: \.self) { w in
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
        .accessibilityLabel("鍵盤預覽")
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
            // 念青倉頡：中文鍵面 字根（預設）/ 大寫字母 / 小寫字母（NqPrefs.cjFace）
            let face = NqPrefs.cjFace
            let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map { r -> [String] in
                r.map { c in face == 0 ? (NqCj.radicals[String(c)] ?? String(c)) : (face == 1 ? String(c).uppercased() : String(c)) }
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
                    key(NqEdition.name(NqPrefs.tableEdition), look)
                    key("，。", look).frame(width: 34)
                    key("發送", look, special: true, accent: true).frame(width: 54)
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

/// 預覽用的顏色和圖（主程式讀不到鍵盤的 Theme / SkinStore，這裏按同樣的值近似）
struct PreviewLook {
    var background: Color
    var bar: Color
    var key: Color
    var special: Color
    var text: Color
    var accent: Color
    var letters: [Color]? = nil      // 2026-12-13 彩色主題：字母按列上色（ColorThemes.letterColumn）
    var photo: UIImage?
    /// 2026-12-13 鍵上字的顏色：彩色主題的字母用列色，其餘 text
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
        case ColorThemes.rainbowStyle, ColorThemes.auroraStyle:      // 2026-12-13 彩虹 / 極光幻彩：跟隨系統深淺色，色值同鍵盤（ColorThemes.swift）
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
        if ColorThemes.isColorStyle(NqPrefs.skin) { l = classicLook(dark: dark) }      // 2026-12-13：選了皮膚時皮膚優先，彩色主題不疊加（同鍵盤：以經典爲底）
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

    /// 鍵盤擴展包（.appex）裏的資源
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
    /// (圖, 深色要不要壓暗)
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

// MARK: 詞庫

struct DictTab: View {
    @Binding var tick: Int

    var body: some View {
        let _ = tick
        let avail = Set(ImportDict.slots.filter { ImportDict.exists($0) })
        let rowW = UIScreen.main.bounds.width - 72
        let tables = NqTable.shown(available: avail, selected: NqPrefs.selectedTable(available: avail),
                                   fits: { AppFitSegmentedControl.fits($0.map { NqTable.short($0) }, width: rowW) })
        Form {
            Section {
                TableSegments(titles: tables.map { NqTable.short($0) },
                              index: Binding(get: { tables.firstIndex(of: NqPrefs.selectedTable(available: avail)) ?? 0 },
                                             set: { NqPrefs.selectTable(tables[max(0, min(tables.count - 1, $0))]); tick += 1 }))
                    .frame(maxWidth: .infinity)
            } header: { Text("碼表") } footer: {
                Text("倉頡與速成的自造詞、詞序、導入詞庫各自分開保存。")
            }
            Section {
                NavigationLink { ImportDictView() } label: { Label("導入詞庫", systemImage: "square.and.arrow.down") }
            } header: { Text("導入") } footer: {
                Text("導入詞庫屬完整版功能；首次導入、更換或更新需鍵盤開啟「允許完全取用」。")
            }
        }
        .navigationTitle("詞庫")
        .onAppear { SharedPrefs.shared.reload(); tick += 1 }
    }
}

// MARK: 關於

struct AboutTab: View {
    @Binding var tick: Int
    @ObservedObject private var store = NqStore.shared
    #if DEBUG
    @State private var text = ""
    @FocusState private var focused: Bool
    #endif

    var body: some View {
        let _ = tick
        List {
            Section { AddKeyboardSteps() } header: { Text("加入鍵盤") }
            #if DEBUG
            Section("輸入測試（Debug）") { TestField(text: $text, focused: $focused) }
            #endif
            Section {
                NavigationLink { HelpView() } label: { Label("使用說明", systemImage: "book") }
                #if NQ_APPSTORE
                // 內購「完整版」（App/Purchase.swift）：購買、恢復購買只在主程式
                NavigationLink { UnlockView() } label: {
                    Label(store.unlocked ? "完整版（已解鎖）" : "完整版", systemImage: "star.circle")
                }
                #endif
                NavigationLink { PrivacyPolicyView() } label: { Label("隱私政策", systemImage: "hand.raised") }
                NavigationLink { LicensesView() } label: { Label("開源許可與版權聲明", systemImage: "doc.plaintext") }
                #if !NQ_APPSTORE
                NavigationLink { StartupLogView() } label: { Label("鍵盤啟動記錄", systemImage: "waveform.path.ecg") }   // 2026-12-06 診斷（同五筆；商店版 / TF 不顯示）
                #endif
            }
            Section {
                HStack {
                    Text("版本")
                    Spacer()
                    Text("念青輸入法 \(AppVersion.short)").foregroundStyle(.secondary)
                }
            } footer: {
                Text("念青輸入法不聯網，不收集任何輸入內容。")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("念青輸入法")
    }
}

// MARK: 快捷標點鍵位（2026-12-07 用户同意的新做法）

/// 頂上「中文 | 英文」切換；一排格子 = 點按、上劃、長按一排（每個符號一格，末尾「＋」）；選中一格，在下面按分類挑符號。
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
                Picker("鍵", selection: Binding(get: { english ? 1 : 0 }, set: { english = $0 == 1; cfg = PunctKeyStore.load(english: english); slot = .tap })) {
                    Text("中文「，。」鍵").tag(0)
                    Text("英文「,.」鍵").tag(1)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(english ? "全螢幕 iPhone 英文鍵盤空格右邊的鍵。" : "中文 26 鍵空格右邊的鍵；iPad 的 ，。、 三個鍵不受影響。")
            }
            Section {
                HStack(spacing: 10) {
                    tile(cfg.tap, caption: "點按", on: slot == .tap) { slot = .tap }
                    tile(cfg.up, caption: "上劃", on: slot == .up) { slot = .up }
                    Spacer()
                }
            } header: { Text("點按與上劃") }
            Section {
                LazyVGrid(columns: cols, spacing: 8) {
                    ForEach(Array(cfg.long.enumerated()), id: \.offset) { i, v in
                        tile(v, caption: v == cfg.longDefault ? "預設" : " ", on: slot == .long(i)) { slot = .long(i) }
                    }
                    if cfg.long.count < PunctKeyConfig.maxLong {
                        tile("＋", caption: "加一個", on: slot == .add) { slot = .add }
                    }
                }
                .padding(.vertical, 4)
                if case .long(let i) = slot, i < cfg.long.count {
                    HStack {
                        Button("設為預設") { cfg.longDefault = cfg.long[i]; save() }
                        Spacer()
                        Button { move(i, by: -1) } label: { Image(systemName: "arrow.left") }.disabled(i == 0)
                        Button { move(i, by: 1) } label: { Image(systemName: "arrow.right") }.disabled(i >= cfg.long.count - 1)
                        Spacer()
                        Button("刪除這個符號", role: .destructive) {
                            guard cfg.long.count > 1 else { return }
                            cfg.long.remove(at: i); slot = .add; save()
                        }
                        .disabled(cfg.long.count <= 1)
                    }
                    .buttonStyle(.borderless)
                }
            } header: { Text("長按一排（\(cfg.long.count)/\(PunctKeyConfig.maxLong)）") } footer: {
                Text("選中上面一格，再在下面挑一個符號替換它；選「＋」則加到末尾。")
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
            } header: { Text("挑選符號") }
            Section {
                Button("恢復預設") { cfg = english ? .englishDefaults : .defaults; slot = .tap; save() }
            } footer: { SyncNote() }
        }
        .navigationTitle("快捷標點鍵位")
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


// MARK: 2026-12-10 @鍵短語

/// 最多 5 個郵箱（有先後，可拖動排序、左滑刪除），存在 App Group（NqPrefs.atEmails，存時 AtPhrase.normalize 去空白 / 空 / 重複）。
/// 2026-12-13（用户 12:23）键盘里所有 @ 键长按 = 同一排（AtPhrase.barChoices：邮箱在前、＠ @ 最后，没设只有 ＠ @），原样上屏不记录；
/// 英文「.」、數字頁「%」等長按一排裏含 @ 的鍵不變（2026-12-11 用户：說明改成和實際一致）
struct AtEmailsSettingsView: View {
    @State private var list: [String] = NqPrefs.atEmails
    @Environment(\.editMode) private var editMode

    var body: some View {
        Form {
            Section {
                ForEach(list.indices, id: \.self) { i in
                    TextField("電郵 \(i + 1)", text: Binding(get: { i < list.count ? list[i] : "" },
                                                            set: { if i < list.count { list[i] = $0 } }),
                              onCommit: save)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                .onDelete { list.remove(atOffsets: $0); save() }
                .onMove { list.move(fromOffsets: $0, toOffset: $1); save() }
                if list.count < AtPhrase.maxCount {
                    Button("新增") { list.append("") }
                }
            } header: { Text("最多 \(AtPhrase.maxCount) 個，按順序排列") } footer: {
                Text("鍵盤裏所有 @ 鍵（中文候選欄 @、英文候選欄右邊的 @、符號頁和符號面板的 @）長按都彈出同一排：這些電郵在前（只設了一個也彈），全形＠、半形@ 在後；沒設時只有 ＠ @。滑到要的鬆手上屏，原樣輸入，不進聯想和記錄。「，。」、英文「.」、數字頁「%」等長按一排裏含 @ 的鍵不變。打着倉頡編碼時先上屏再輸入。鍵盤要開啟「允許完全取用」才能讀到這裏的設定。")
            }
        }
        .navigationTitle("@鍵短語")
        .toolbar { EditButton() }
        .onDisappear(perform: save)
    }

    private func save() {
        NqPrefs.atEmails = list
    }
}
