import SwiftUI
import UIKit
import Foundation
import UniformTypeIdentifiers
import PhotosUI

/// 主程式：設定（全屏，和鍵盤裏同一套）、使用說明、試打框；鍵盤還沒添加時首頁先顯示“添加鍵盤”引導。
/// 真正的輸入法在“鍵盤擴展”（Keyboard 資料夾）裏。
///
/// build-19（用户 2026-10-21）：
///  - 首頁主要入口改成全屏「設定」（SharedSettings.swift 的分組，和鍵盤裏的設定共用 App Group 設定）。
///  - 原來的「打開本程式的設定頁」按鈕：UIApplication.openSettingsURLString 打開的是系統設定裏**念青五筆自己的那一頁**，
///    那一頁只放 App 自己聲明的權限 / Settings.bundle 和（App Store 版）鍵盤開關；念青五筆沒有 Settings.bundle、
///    不要完全訪問，那一頁幾乎是空的；TrollStore 安裝的 App 系統設定往往不給它建這一頁，於是直接停在設定首頁——
///    所以用户看到的是和念青五筆無關的系統設定。現在改成“添加鍵盤”引導，按鈕只是“去系統設定”的輔助，路徑寫明。
///  - build-48（上架預審）：不再讀系統偏好 AppleKeyboards 檢測鍵盤是否已添加（不是公開約定的接口，隱私清單也說不清原因），
///    首頁「添加鍵盤」引導改為常駐；設定頁底部仍留一行「鍵盤未出現？查看添加方法」。
///  - build-48：首頁加「隱私政策」「開源許可」（離線頁面，AboutPages.swift）。
///  - 底部只留版本號（淡色小字），以前那段數據來源說明移到使用說明的“數據和許可”。
///  - build-53：底部版本號去掉；「關於」行（碼表名 + 版本）在「開源許可」下面；設定頁不再有「關於」組。
struct ContentView: View {
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.scenePhase) private var phase
    @State private var aboutTick = 0     // build-53：關於行（碼表名）刷新
    @ObservedObject private var store = NqStore.shared     // 內購解鎖狀態

    var body: some View {
        // build-35：最低 iOS 15.0——NavigationStack 是 iOS 16 才有的，改用 NavigationView（.stack 樣式，iPad 上也是單欄推入）
        NavigationView {
          // build-50（用户 2026-11-08 19:41）：試打框裏用地球鍵從系統拼音 / English 切到念青五筆時，念青鍵盤比原鍵盤高，
          // SwiftUI 列表只在鍵盤第一次彈出時把輸入框滾到鍵盤上方，鍵盤變高時不再滾，輸入框被擋住（備忘錄是 UITextView，會自己滾）。
          // 現在：試打框有焦點時，鍵盤大小每變一次（keyboardDidChangeFrame / keyboardDidShow），等列表按新鍵盤高度讓出位置後，
          // 再把試打框滾到可見區底部。鍵盤擴展不改。
          ScrollViewReader { scroller in
            List {
                Section {
                    AddKeyboardSteps()
                } header: { Text("加入鍵盤") }
                // build-50（用户 2026-11-08 21:34）：試打框上移到「添加鍵盤」（打開系統設定）之下、「設定」之上——
                // 添加完鍵盤就地試打，位置靠上也不容易被鍵盤擋住
                Section("輸入測試") {
                    TestField(text: $text, focused: $focused)
                        .id(Self.testFieldID)
                        #if DEBUG
                        // build-54 截圖（模擬器 Debug 專用，正式包不含）：啟動參數 -NQShotFocus YES 自動聚焦試打框，-NQShotText 預填文字
                        .onAppear {
                            let d = UserDefaults.standard
                            if let t = d.string(forKey: "NQShotText") { text = t }
                            // 1.0.1：-NQShotLandscape YES 轉橫屏（iPad 截圖用，iOS 16+）
                            if d.bool(forKey: "NQShotLandscape"), #available(iOS 16.0, *),
                               let sc = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                                sc.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { e in
                                    try? "\(e)".write(toFile: "/tmp/nqgeo.txt", atomically: true, encoding: .utf8)
                                }
                            }
                            if d.bool(forKey: "NQShotFocus") {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { focused = true }
                            }
                        }
                        #endif
                    if !text.isEmpty {
                        Button("清空") { text = "" }
                    }
                }
                Section {
                    NavigationLink { FullSettingsView() } label: {
                        // build-39（用户 2026-11-01）：「設定」下加小字，同使用說明「應用內設定」
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("設定")
                                Text("修改僅在鍵盤開啟「允許完全取用」後同步到本輸入法鍵盤；未開啟時，請在輸入法鍵盤內修改設定。")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                        } icon: { Image(systemName: "gearshape") }
                    }
                    NavigationLink { ImportDictView() } label: {
                        Label("導入詞庫", systemImage: "square.and.arrow.down")
                    }
                    NavigationLink { HelpView() } label: {
                        Label("使用說明", systemImage: "book")
                    }
                    #if NQ_APPSTORE
                    // 內購「完整版」（App/Purchase.swift）：購買、恢復購買只在主程式
                    NavigationLink { UnlockView() } label: {
                        Label(store.unlocked ? "完整版（已解鎖）" : "完整版", systemImage: "star.circle")
                    }
                    #endif
                }
                Section {
                    NavigationLink { PrivacyPolicyView() } label: {
                        Label("隱私政策", systemImage: "hand.raised")
                    }
                    NavigationLink { LicensesView() } label: {
                        Label("開源許可與版權聲明", systemImage: "doc.plaintext")
                    }
                    #if !NQ_APPSTORE
                    NavigationLink { StartupLogView() } label: {        // 2026-12-06 診斷：鍵盤啟動記錄（2026-12-07：商店版 / TF 不顯示）
                        Label("鍵盤啟動記錄", systemImage: "waveform.path.ecg")
                    }
                    #endif
                    // build-53（用户 2026-11-12）：設定頁去掉「關於」組（使用說明首頁已有），關於行（碼表名 + 版本）移到這裏；
                    // 底部淡色版本號去掉，首頁到這一行為止。鍵盤裏的設定頁不變（仍有關於、使用說明）。
                    let _ = aboutTick
                    Label {
                        HStack {
                            Text("關於")
                            Spacer()
                            Text("念青輸入法 \(AppVersion.short)").foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "info.circle") }
                }
            }
            .onAppear { aboutTick += 1 }        // build-53：從設定頁回來時碼表名跟着變
            .navigationTitle("念青輸入法")
            .modifier(PadCompactSections())       // build-44：iPad 首頁分組間距縮小（iPhone 不變）
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidChangeFrameNotification)) { _ in
                revealTestField(scroller)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                revealTestField(scroller)
            }
            // build-50（用户 2026-11-08 21:26，iPad）：系統彈鍵盤時只把光標所在那一行滾出來；打到第二、三行時光標往下走，
            // 列表不跟，光標被鍵盤擋住。文字一變就再把整個試打框滾到鍵盤上方（已經在那兒時不動），不加動畫免得抖。
            .onChange(of: text) { _ in
                revealTestField(scroller, animated: false)
            }
          }
        }
        .navigationViewStyle(.stack)
        .onChange(of: phase) { p in
            if p == .active {
                SharedPrefs.shared.reload(); IdleCharsStore.reload(); PadBandStore.reload(); aboutTick += 1
                Task { await store.refresh() }     // 內購：回到前台時按現有權益重算（退款等）
            }
        }
    }

    private static let testFieldID = "nq.testField"

    /// build-50：試打框有焦點時才滾；稍等一下讓列表先按新鍵盤高度調好底部留白，再滾，否則還是按舊高度算。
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

/// build-44（用户 2026-11-01 22:13）：iPad 首頁「設定」小字說明那組和下面「輸入測試」之間空得太多（約四行字高）。
/// iOS 17 起用緊湊分組間距（listSectionSpacing(.compact)）；iOS 15 / 16 沒有這個寫法，只把分組標題的最小高度降為 0
/// （defaultMinListHeaderHeight，iOS 14 起有；不改其它排版）。iPhone 一律不變。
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

/// build-35：試打框。iOS 16 起多行自動長高（TextField axis: .vertical，3～8 行）；iOS 15 沒有這個寫法，用單行 TextField。
struct TestField: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    var body: some View {
        if #available(iOS 16.0, *) {
            TextField("切換到念青輸入法後在此輸入", text: $text, axis: .vertical)
                .lineLimit(3...8)
                .focused(focused)
        } else {
            TextField("切換到念青輸入法後在此輸入", text: $text)
                .focused(focused)
        }
    }
}

/// build-35：iOS 15 沒有 LabeledContent（iOS 16 起），用 HStack 排「名稱 …… 值」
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
    /// 「1.0」（build-52 r21d，用户 2026-11-12：只顯示 CFBundleShortVersionString，不再帶括號裏的 build 號；以前「1.0.19 (19)」）
    static var short: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}

/// “添加鍵盤”引導：路徑 + 是否需要完全訪問 + 去系統設定的輔助按鈕（build-48：不再顯示是否已添加）
struct AddKeyboardSteps: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            step(1, "打開系統「設定」，依次進入：一般 › 鍵盤 › 鍵盤")
            step(2, "輕點「新增鍵盤…」，在「第三方鍵盤」中選擇「念青輸入法」")
            step(3, "輸入時輕點或長按地球鍵 🌐，切換到念青輸入法")
            Text("日常輸入無需開啟「允許完全取用」。僅在需要使用導入詞庫或同步本應用中的設定時開啟；念青輸入法不聯網，不收集任何輸入內容。")
                .font(.footnote).foregroundStyle(.secondary)
            Button("打開系統設定") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Text("iOS 不允許應用直接跳轉到鍵盤設定。此按鈕打開系統「設定」中本應用的頁面；若該頁面顯示「鍵盤」項，可在其中啟用念青輸入法，並選擇是否開啟「允許完全取用」。若未顯示，請按上述路徑手動進入。")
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
            .navigationTitle("加入鍵盤")
    }
}

/// build-19：全屏設定（分組 / 標題 / 腳註和鍵盤裏的設定相同：NqSettingsLayout）。改動寫進 App Group。
/// build-20：鍵盤只有打開“完全訪問”時才讀 App Group（念青五筆不要完全訪問），所以這裏的改動實際不同步到鍵盤，底部如實寫明。
struct FullSettingsView: View {
    @State private var tick = 0          // 改了設定後刷新界面
    @ObservedObject private var store = NqStore.shared     // 內購：皮膚是完整版功能

    var body: some View {
        let _ = tick                        // 讀一下，改了設定 tick += 1 時整頁重算（開關顯示新值）
        Form {
            // build-53（用户 2026-11-12）：主程式不列「關於」組（關於行在首頁，使用說明首頁已有）；鍵盤設定頁照舊
            ForEach(Array(NqSettingsLayout.sections(pad: UIDevice.current.userInterfaceIdiom == .pad).filter { $0.title != "關於" }.enumerated()), id: \.offset) { _, sec in
                Section {
                    ForEach(Array(sec.rows.enumerated()), id: \.offset) { _, row in
                        // build-35：行前同色圓角圖標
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
                NavigationLink("鍵盤未出現？查看加入方法") { AddKeyboardGuideView() }
                    .font(.footnote).foregroundStyle(.secondary)
            } footer: {
                Text("此處的設定僅在鍵盤開啟「允許完全取用」後同步到本輸入法鍵盤。未開啟時，請在輸入法鍵盤內修改設定：輕點候選欄左側的「繁」，再輕點齒輪圖標。")
            }
        }
        .navigationTitle("設定")
        .onAppear { SharedPrefs.shared.reload(); tick += 1 }
    }

    private func tintColor(_ section: String) -> Color {
        let t = NqSettingsLayout.tint(section)
        return Color(red: t.r, green: t.g, blue: t.b)
    }

    @ViewBuilder private func rowView(_ row: NqSettingsLayout.Row) -> some View {
        switch row {
        case .option(let key):
            // 2026-12-06：整句切分從屬於空格上屏——空格上屏開着才顯示，縮進一格
            if let o = NqOption.all.first(where: { $0.key == key }),
               key != "spaceSeg" || NqOption.all.first(where: { $0.key == "spaceCommit" })?.isOn == true {
                Toggle(isOn: Binding(get: { o.isOn }, set: { SharedPrefs.shared.set($0, forKey: o.key); tick += 1 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(o.title)
                        Text(o.detail).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(.leading, key == "spaceSeg" ? 16 : 0)
            }
        case .conv:
            Picker("簡繁轉換", selection: Binding(get: { NqPrefs.conv }, set: { NqPrefs.conv = $0; tick += 1 })) {
                Text("不轉換").tag(0)
                Text("转为简体").tag(1)
                Text("轉為繁體").tag(2)
            }
        case .keyface:
            Picker("中文鍵面", selection: Binding(get: { NqPrefs.cjFace }, set: { NqPrefs.cjFace = $0; tick += 1 })) {
                Text("字根").tag(0)
                Text("大寫字母").tag(1)
                Text("小寫字母").tag(2)
            }
        case .layout:
            Picker("中文鍵盤佈局", selection: Binding(get: { NqPrefs.t9 ? 1 : 0 }, set: { NqPrefs.t9 = $0 == 1; tick += 1 })) {
                Text("26 鍵").tag(0)
                Text("九宮格").tag(1)
            }
        case .skin:
            Picker("界面風格", selection: Binding(get: { ColorThemes.normalizedStyle(NqPrefs.skin) }, set: { NqPrefs.skin = $0; tick += 1 })) {
                ForEach(ColorThemes.styleOrder, id: \.self) { Text(NqSettingsLayout.skinNames[$0]).tag($0) }
            }
        case .skinPack:
            // 1.0.1 皮膚（無 / 內置皮膚）；存在共享存儲，鍵盤下次出現時生效
            // 內購：皮膚是完整版功能，未解鎖時這一行進購買頁
            if !store.unlocked { LockedFeatureRow(feature: "皮膚") } else {
            Picker("皮膚", selection: Binding(get: { SkinCatalog.index(of: NqPrefs.skinPack) }, set: { NqPrefs.skinPack = SkinCatalog.id(at: $0); tick += 1 })) {
                ForEach(0..<SkinCatalog.choiceNames.count, id: \.self) { Text(SkinCatalog.choiceNames[$0]).tag($0) }
            }
            // 2026-12-07 整圖皮膚：選「我的照片」或內置整圖皮膚時，下面是選照片、尺寸說明和兩個滑塊
            if PhotoSkin.isPhoto(NqPrefs.skinPack) { PhotoSkinSettings(tick: $tick) }
            }
        case .customColor:
            VStack(alignment: .leading, spacing: 2) {
                Text("自定義顏色")
                Text("需對照鍵盤效果調整，請在鍵盤內設定：「繁」› 齒輪 › 鍵盤與外觀 › 自定義顏色。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        case .clicks:
            Toggle("按鍵聲音", isOn: Binding(get: { NqPrefs.clicks }, set: { NqPrefs.clicks = $0; tick += 1 }))
        case .incognito:
            Toggle(isOn: Binding(get: { NqPrefs.incognito }, set: { NqPrefs.incognito = $0; tick += 1 })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("無痕模式")
                    Text(NqPrefs.incognitoDetail).font(.footnote).foregroundStyle(.secondary)
                }
            }
        case .haptic:
            HapticPicker(tick: $tick)
        case .altStyle:
            AltStylePicker(tick: $tick)          // 2026-12-10 上檔顯示
        case .atEmails:
            NavigationLink("@鍵短語") { AtEmailsSettingsView() }      // 2026-12-10
        case .punctKey:
            NavigationLink("自定義快捷標點鍵位") { PunctKeySettingsView() }
        case .idleChars:
            NavigationLink("預設候選字") { IdleCharsSettingsView() }
        case .padBand:
            NavigationLink("上排快捷鍵") { PadBandSettingsView() }       // build-44：只 iPad
        case .about:
            // build-35：碼表選 98 時顯示「念青五筆98」；build-51：上架版不顯示版本特徵詞（用户 2026-11-10）
            VStack(alignment: .leading, spacing: 4) {
                Text("念青輸入法 \(AppVersion.short)")
            }
        case .edition:
            // build-49：86五筆 / 98五筆 / 臨時拼音，以及導入後的一號、二號詞庫（未導入的不出現）
            let avail = Set(ImportDict.slots.filter { ImportDict.exists($0) })
            // build-51：六段（加了新世紀、一號二號都導入）擺不下時不列新世紀（正選着時照列）；行寬按屏寬減 72（inset 分組邊距 + 留白）
            let rowW = UIScreen.main.bounds.width - 72
            let tables = NqTable.shown(available: avail, selected: NqPrefs.selectedTable(available: avail),
                                       fits: { AppFitSegmentedControl.fits($0.map { NqTable.short($0) }, width: rowW) })
            // build-49：至少三段（86 / 98 / 臨時拼音），最多五段，總在說明下面整行。用 TableSegments（UISegmentedControl）：
            // 詞庫名長、擺不下時自動縮小字號（≥ 0.6 倍）再截斷（用户 18:54）；擺得下時同系統分段控件
            VStack(alignment: .leading, spacing: 8) {
                Text("碼表")
                TableSegments(titles: tables.map { NqTable.short($0) },
                              index: Binding(get: { tables.firstIndex(of: NqPrefs.selectedTable(available: avail)) ?? 0 },
                                             set: { NqPrefs.selectTable(tables[max(0, min(tables.count - 1, $0))]); tick += 1 }))
                    .frame(maxWidth: .infinity)
            }
        case .help:
            NavigationLink("使用說明") { HelpView() }
        }
    }
}

/// build-19：使用說明（正文 = Keyboard/HelpText.swift，主程式也編譯）
struct HelpView: View {
    var body: some View {
        List {
            ForEach(HelpText.sections, id: \.title) { s in
                Section {
                    ForEach(s.items, id: \.self) { it in
                        // build-28：“術語｜說明”——術語用強調色加粗單獨一行，說明用正文 / 次要色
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
        .navigationTitle("使用說明")
    }
}

/// build-19（第 4 條）：自定義快捷標點鍵位——系統 Form：點按 / 上劃用 Picker，長按一排用可拖動排序的列表
/// （右上「編輯」後拖動 ≡、左滑刪除），下面列出可以加進來的標點，預設選中用 Picker，最後“恢復預設”。
/// 存在 App Group 共享設定（PunctKeyStore）。build-20：沒有完全訪問的鍵盤不讀 App Group，所以這裏改的不同步到鍵盤。
struct PunctKeySettingsView: View {
    @State private var cfg = PunctKeyStore.load()
    private var unused: [String] { PunctKeyConfig.palette.filter { !cfg.long.contains($0) } }

    var body: some View {
        Form {
            Section {
                Picker("點按輸出", selection: binding(\.tap)) {
                    ForEach(PunctKeyConfig.palette, id: \.self) { Text($0).tag($0) }
                }
                Picker("上劃輸出", selection: binding(\.up)) {
                    ForEach(PunctKeyConfig.palette, id: \.self) { Text($0).tag($0) }
                }
            } header: { Text("「，。」鍵（中文 26 鍵空格鍵右側）") }
            Section {
                ForEach(cfg.long, id: \.self) { v in
                    HStack { Text(v); Spacer(); if v == cfg.longDefault { Text("預設").foregroundStyle(.secondary) } }
                }
                .onMove { from, to in cfg.long.move(fromOffsets: from, toOffset: to); save() }
                .onDelete { idx in
                    guard cfg.long.count - idx.count >= 1 else { return }
                    cfg.long.remove(atOffsets: idx); save()
                }
            } header: { Text("長按一排（\(cfg.long.count)/\(PunctKeyConfig.maxLong)）") } footer: {
                Text("輕點右上角「編輯」後拖動排序，向左輕掃可刪除。")
            }
            if cfg.long.count < PunctKeyConfig.maxLong {
                Section("可以加入長按一排") {
                    ForEach(unused, id: \.self) { v in
                        Button { cfg.long.append(v); save() } label: {
                            HStack { Text(v).foregroundStyle(.primary); Spacer(); Image(systemName: "plus.circle") }
                        }
                    }
                }
            }
            Section {
                Picker("長按預設選中", selection: binding(\.longDefault)) {
                    ForEach(cfg.long, id: \.self) { Text($0).tag($0) }
                }
            }
            Section {
                Button("恢復預設") { cfg = .defaults; save() }
            } footer: {
                Text("預設：點按「，」，上劃「？」，長按依次為 … ： @ / ！ ？ 、 ， 。（預設選中「。」）。此處的修改僅在鍵盤開啟「允許完全取用」後生效；未開啟時請在鍵盤內的設定中修改。")
            }
        }
        .navigationTitle("快捷標點鍵位")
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

/// build-26：預設候選字（沒打字、沒聯想時鍵盤候選欄顯示的字）——同快捷標點鍵位的“長按一排”：
/// 已選的可拖動排序、左滑刪除，下面列出可以加進來的字，最後“恢復預設”。存在 IdleCharsStore（App Group + 本機），
/// 沒有完全訪問的鍵盤不讀 App Group，所以這裏改的不同步到鍵盤。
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
            } header: { Text("候選欄的字（\(chars.count)/\(IdleChars.count)）") } footer: {
                Text("未輸入編碼且無聯想詞時，候選欄顯示這些字。已上屏過的字按使用頻率排在前面，其餘按此處順序補足。輕點右上角「編輯」後拖動排序，向左輕掃可刪除。")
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
                Button("恢復預設") { chars = IdleChars.defaults; save() }
            } footer: {
                Text("預設：" + IdleChars.defaults.joined(separator: " ") + "。此處的修改僅在鍵盤開啟「允許完全取用」後生效；未開啟時請在鍵盤內的設定中修改。")
            }
        }
        .navigationTitle("預設候選字")
        .toolbar { EditButton() }
    }

    private func save() {
        IdleCharsStore.save(chars)
        chars = IdleCharsStore.load()
    }
}

/// build-44（用户 2026-11-01）：iPad 上排快捷鍵（候選欄上面一行左邊那組），仿「預設候選字」/「快捷標點」：
/// 已選的按順序（右上“編輯”後拖動排序、左滑刪除），下面可加功能鍵、標點、常用字、英文字詞，也可以自己寫一格文字。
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
            } header: { Text("上排快捷鍵（\(items.count)/\(PadBand.maxItems)）") } footer: {
                Text(HelpText.indent + "iPad 候選欄上面一行左邊的按鍵，按此處順序排列；寬度不夠時從末尾去掉。英文狀態下標點自動換成英文半角（、不顯示，…… 顯示為 ...），漢字和英文字詞照常。輕點右上角「編輯」後拖動排序，向左輕掃可刪除。")
            }
            if items.count < PadBand.maxItems {
                Section {
                    HStack {
                        TextField("自己寫一格，如 .com 或 嗎", text: $custom)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                        Button("加入") { add(custom) }
                            .disabled(custom.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: { Text("自定義文字") } footer: { Text("原樣上屏，最長 \(PadBand.maxText) 個字符。") }
                Section("可以加入") {
                    ForEach(unused, id: \.self) { v in
                        Button { items.append(v); save() } label: {
                            HStack { Text(PadBand.title(v)).foregroundStyle(.primary); Spacer(); Image(systemName: "plus.circle") }
                        }
                    }
                }
            }
            Section {
                Button("恢復預設") { items = PadBand.defaults; save() }
            } footer: {
                Text("預設：表情 ？ ！ ： “” 、 ……。此處的修改僅在鍵盤開啟「允許完全取用」後生效；未開啟時請在鍵盤內的設定中修改。")
            }
        }
        .navigationTitle("上排快捷鍵")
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

/// build-28（用户 2026-10-24）：導入自定義詞庫。選 TXT → ImportDict 轉換 → 寫進 App Group 共享容器；
/// 鍵盤開啟“允許完全訪問”後讀取（不開就只用內置碼表）。不聯網。
/// build-44：兩個導入位置「一號詞庫」「二號詞庫」（不綁 86 / 98）；鍵盤設定「碼表」裏選用（build-49：86五筆、98五筆、臨時拼音，以及導入後的一號、二號詞庫）。
struct ImportDictView: View {
    @State private var picking = false
    /// build-44：導入到哪個位置（預設 = 設定里正在用的詞庫；都沒用時 = 第一個還空着的，都滿了 = 一號）
    @State private var slot = ImportDictView.defaultSlot()
    @State private var info = ImportDict.info(ImportDictView.defaultSlot())
    @State private var message: String?
    @State private var busy = false
    @State private var confirmDelete = false
    @State private var confirmSample = false     // build-48：一號詞庫已有內容時，導入示例詞庫前先確認
    @State private var nameText = NqPrefs.slotName(ImportDictView.defaultSlot()) ?? ""   // build-49：詞庫名稱輸入框
    @ObservedObject private var store = NqStore.shared     // 內購：導入詞庫、詞庫備份匯出是完整版功能
    @State private var exportURL: URL?                     // 內購：詞庫備份匯出（臨時文件，經系統分享保存）

    private static func defaultSlot() -> Int {
        let s = NqPrefs.tableSlot
        if NqTable.isSlot(s) && ImportDict.exists(s) { return s }       // build-49：3 = 臨時拼音，不是導入位置
        return ImportDict.slots.first { !ImportDict.exists($0) } ?? 1
    }
    /// 段首空兩格（用户 2026-11-01）
    private static let ind = HelpText.indent
    /// build-48：「導入示例詞庫」下的說明
    /// build-49：一號詞庫可改名，說明裏用現在的名字
    private static var sampleNote: String {
        let n = SampleDict.words.count, name = NqTable.label(SampleDict.slot)
        return ImportDictView.ind + "導入 \(n) 個示例詞（含古詩詞和中英數字混合詞）到\(name)，編碼都是五個字母的倉頡碼。在鍵盤開啟「允許完全取用」、並在設定「碼表」中選擇「\(name)」後，輸入 qqqqa 即上屏「測試導入」，輸入 cimfk 出「金風玉露一相逢，便勝卻人間無數」，全部詞條見「查看示例詞庫」。試用後可在「碼表」中切回倉頡、倉頡三代或速成。"
    }

    var body: some View {
        if store.unlocked {
            unlockedBody
        } else {
            // 內購：未解鎖時只顯示說明和購買入口；已導入的詞庫文件保留，解鎖（或恢復購買）後照常使用
            Form {
                Section {
                    LockedFeatureRow(feature: "導入詞庫（自訂碼表）")
                } footer: {
                    Text(Self.ind + "導入詞庫、詞庫備份匯出屬完整版功能。可導入 TXT 或 MB 碼表到一號、二號詞庫，並在鍵盤「碼表」中選用。內置的倉頡五代、倉頡三代、速成、注音、粵拼免費使用。")
                }
            }
            .navigationTitle("導入詞庫")
        }
    }

    private var unlockedBody: some View {
        Form {
            Section {
                // build-49：顯示自定義名（預設「一號詞庫」「二號詞庫」），名字長時自動縮小字號再截斷（TableSegments）
                TableSegments(titles: [NqTable.short(1), NqTable.short(2)],
                              index: Binding(get: { slot == 2 ? 1 : 0 }, set: { slot = $0 == 1 ? 2 : 1 }))
                    .frame(maxWidth: .infinity)
                    .onChange(of: slot) { s in info = ImportDict.info(s); nameText = NqPrefs.slotName(s) ?? "" }
            } footer: { Text(Self.ind + "一號詞庫與二號詞庫分開保存，各有自己的自造詞和詞序；導入後可改名，並在設定「碼表」中選用（碼表可選倉頡、倉頡三代、速成、注音、粵拼，以及導入後的一號、二號詞庫；未導入的不顯示）。") }
            Section {
                if let i = info {
                    // build-49（用户 2026-11-07 18:45）：改名——去首尾空白，不限字數（防誤輸入上限 16 個字符，用户 18:54 定），空 = 恢復預設名；存 SharedPrefs slotName1 / slotName2
                    HStack {
                        Text("名稱")
                        TextField(NqTable.defaultLabel(slot), text: $nameText)
                            .multilineTextAlignment(.trailing)
                            .submitLabel(.done)
                            .onChange(of: nameText) { t in
                                if t.count > NqPrefs.slotNameMax { nameText = String(t.prefix(NqPrefs.slotNameMax)); return }   // 超出即截斷
                                NqPrefs.setSlotName(slot, t)
                            }
                            .onSubmit { nameText = NqPrefs.slotName(slot) ?? "" }
                    }
                    NqLabeled("已導入", value: "\(i.count) 條")
                    NqLabeled("導入時間", value: i.date.formatted(date: .abbreviated, time: .shortened))
                    NqLabeled("碼長", value: i.header.mode == "legacy" ? "4" : "\(i.header.max)")
                    Text(ImportDict.describe(i.header)).font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("尚未導入詞庫").foregroundStyle(.secondary)
                }
            } header: { Text("\(NqTable.label(slot))") }

            Section {
                Button {
                    picking = true
                } label: {
                    Label(info == nil ? "選擇 TXT 或 MB 檔案導入" : "重新導入（替換\(NqTable.label(slot))）", systemImage: "doc.badge.plus")
                }
                .disabled(busy)
                if info != nil {
                    // 內購：詞庫備份匯出——轉成可再導入的 UTF-8 TXT，經系統分享存到「檔案」等處
                    Button {
                        exportURL = Self.writeBackup(slot)
                        if exportURL == nil { message = "匯出失敗：無法讀取\(NqTable.label(slot))。" }
                    } label: {
                        Label("匯出備份（TXT）", systemImage: "square.and.arrow.up")
                    }
                    .disabled(busy)
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Label("刪除\(NqTable.label(slot))", systemImage: "trash")
                    }
                }
            } footer: {
                if busy { Text("正在轉換…") }
            }

            // build-48（上架預審，用户 2026-11-07 定）：「導入示例詞庫」——不用另找文件就能試導入詞庫。
            // 23 個示例詞（自寫詞、古詩詞、中英數字混合詞），全部五碼倉頡碼；都是內置倉頡碼表 NqCj5.MB 的空碼（SampleDict，AboutPages.swift），導入到一號詞庫。
            Section {
                Button {
                    if ImportDict.exists(SampleDict.slot) { confirmSample = true } else { importSample() }
                } label: {
                    Label("導入示例詞庫", systemImage: "text.badge.plus")
                }
                .disabled(busy)
                .confirmationDialog("替換\(NqTable.label(SampleDict.slot))？", isPresented: $confirmSample, titleVisibility: .visible) {
                    Button("替換為示例詞庫", role: .destructive) { importSample() }
                } message: { Text("\(NqTable.label(SampleDict.slot))中已有導入的詞庫，導入示例詞庫會替換它。自造詞不受影響。") }
                // build-49（用户 2026-11-07 18:38）：列出全部示例詞（SampleDictView，AboutPages.swift）
                NavigationLink { SampleDictView() } label: {
                    Label("查看示例詞庫", systemImage: "list.bullet.rectangle")
                }
            } footer: {
                Text(Self.sampleNote)
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Self.ind + "每行一條，支援以下寫法：")
                    // build-45（用户 2026-11-02 00:47）：改回 build-43 的四種寫法（不要 五筆/拼音/雙拼 左欄名稱），編碼改對（念青 = wyge），
                    // 兩列排：左列寬 = 四行寫法裏最寬的一行（量出來，隨動態字體變），“例：”縱向對齊
                    ImportFormatExamples(rows: [
                        ("詞語⇥編碼", "例：倉頡⇥orgrc"),
                        ("編碼⇥詞語", "例：orgrc⇥倉頡"),
                        ("詞語編碼", "例：倉頡orgrc"),
                        ("編碼 詞1 詞2…", "例：tdtpd 菜葉 茶葉"),
                    ])
                }
                .font(.footnote)
                Text(Self.ind + "支援 TXT 及標準格式 MB 檔案。TXT 的分隔符可為製表符或空格，詞語與編碼的先後均可；編碼為 1～32 個小寫字母。檔案編碼支援 UTF-8、UTF-16 和 GBK。以 # 開頭的行視為註釋。單次最多導入 \(ImportDict.maxEntries) 條。")
                    .font(.footnote).foregroundStyle(.secondary)
                Text(Self.ind + "碼長：每個詞庫按自己的碼長，取檔案中最長的編碼（MB 檔案及帶 [Description] 的標準碼表格式 TXT 按其設定的碼長）；輸滿碼長且只有一個候選時自動上屏。內置倉頡、倉頡三代為五碼，速成為兩碼；導入倉頡詞庫時碼長一般為 5。")
                    .font(.footnote).foregroundStyle(.secondary)
                Text(Self.ind + "造詞：MB 檔案及帶 [Rule] 的標準碼表格式 TXT 按其自帶的取碼規則；無規則的拼音類（變長編碼）詞庫，造詞編碼為各字完整編碼依次相連；無規則的定長詞庫不自動造詞。")
                    .font(.footnote).foregroundStyle(.secondary)
            } header: { Text("檔案格式") }

            Section {
                Text(Self.ind + "選用一號或二號詞庫時，導入的碼表將替換內置碼表，同碼詞按檔案中的先後排列。猜詞庫中與導入詞重複的詞不再作為猜詞顯示。")
                Text(Self.ind + "首次導入、更換或更新詞庫後，需在鍵盤開啟「允許完全取用」，鍵盤才能讀取：設定 › 一般 › 鍵盤 › 鍵盤 › 念青輸入法 › 允許完全取用。鍵盤讀取後會保存一份副本，之後關閉該選項仍可繼續使用導入的詞庫。刪除詞庫同樣需開啟該選項後才對鍵盤生效。導入的詞不計入自造詞，也不會寫入自造詞檔案。")
                Text(Self.ind + "「允許完全取用」僅用於讀取本應用導入的詞庫和設定（以及你自行開啟的剪貼板記錄 / 常用語「貼上」）。念青輸入法不聯網，不收集、不上傳任何輸入內容。")
            } header: { Text("說明") }
            .font(.footnote)
        }
        .navigationTitle("導入詞庫")
        .sheet(isPresented: Binding(get: { exportURL != nil }, set: { if !$0 { exportURL = nil } })) {
            if let u = exportURL { ActivitySheet(items: [u]) }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.plainText, .text, .utf8PlainText, .data]) { r in
            guard case .success(let url) = r else { return }
            busy = true
            DispatchQueue.global(qos: .userInitiated).async {
                let s = slot
                let msg = Self.importFile(url, slot: s)
                DispatchQueue.main.async { busy = false; message = msg; info = ImportDict.info(slot) }
            }
        }
        .alert("導入詞庫", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好") { message = nil }
        } message: { Text(message ?? "") }
        .confirmationDialog("刪除\(NqTable.label(slot))？", isPresented: $confirmDelete, titleVisibility: .visible) {
            // build-49：刪除時自定義名稱一併清掉（恢復預設名）
            Button("刪除", role: .destructive) { ImportDict.remove(slot); NqPrefs.setSlotName(slot, ""); nameText = ""; info = ImportDict.info(slot) }
        } message: { Text("刪除後該詞庫不再出現在「碼表」中；正在使用它時鍵盤改用內置的倉頡碼表。自造詞不受影響。") }
    }

    /// 內購：詞庫備份匯出——寫到臨時資料夾「<詞庫名>_備份_yyyyMMdd.txt」，返回文件地址（失敗 = nil）
    private static func writeBackup(_ slot: Int) -> URL? {
        guard let text = ImportDict.backupText(slot), let d = text.data(using: .utf8) else { return nil }
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd"
        let name = NqTable.label(slot).replacingOccurrences(of: "/", with: "_") + "_備份_" + f.string(from: Date()) + ".txt"
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do { try d.write(to: u, options: .atomic) } catch { return nil }
        return u
    }

    /// build-48：導入示例詞庫（導入到一號詞庫，走和 TXT 文件相同的轉換、保存）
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

    /// 文件格式示例：左列名稱、右列示例，四行對齊
    private static func importFile(_ url: URL, slot: Int) -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return "無法讀取該檔案。" }
        // build-35：Windows 的 .MB 碼表（念青 MB / 微軟標準 MB）先轉成 TXT
        let text: String
        if let mb = ImportDict.mbText(data) {
            guard !mb.isEmpty else { return "無法讀取該 MB 檔案，檔案可能已損壞。" }
            text = mb
        } else {
            guard let t = ImportDict.decode(data) else { return "無法識別檔案編碼，請另存為 UTF-8 或 UTF-16 後重試。" }
            text = t
        }
        return importText(text, slot: slot)
    }

    /// build-48：TXT 文字 → 詞庫（文件導入和示例詞庫共用）
    private static func importText(_ text: String, slot: Int) -> String {
        let r = ImportDict.parse(text)
        if r.entries.isEmpty { return "未找到可導入的詞條。請確認每行為「詞語 編碼」或「編碼 詞語」格式。" }
        // build-44：墊底的內置碼表 = 當前的五筆（86 / 98），重碼補詞、拼音等用它
        let host = NqPrefs.tableEdition
        if let err = ImportDict.save(r, slot: slot, host: host) { return err }
        var m = "已導入 \(r.entries.count) 條（\(NqTable.label(slot))）。"
        var h = ImportDict.Header()
        h.host = host; h.max = r.codeLength; h.mode = r.mode
        m += "\n" + ImportDict.describe(h) + "。"
        if r.duplicates > 0 { m += "\n重複的行 \(r.duplicates) 條已合併。" }
        if r.skipped > 0 { m += "\n無法識別的行 \(r.skipped) 條已跳過。" }
        if r.truncated { m += "\n超過 \(ImportDict.maxEntries) 條的部分未導入。" }
        m += "\n\n請確認鍵盤已開啟「允許完全取用」，下次彈出鍵盤時生效。"
        if NqPrefs.tableSlot != slot { m += "\n在設定「碼表」中選擇「\(NqTable.label(slot))」後才會使用這份詞庫。" }
        return m
    }
}


/// build-35：設定行前的圖標（仿系統設定：29×29 圓角方塊 + 白色符號）
/// build-49（用户 2026-11-07 18:54）：分段控件（UISegmentedControl）。字擺不下時先縮小字號（最小 0.6 倍）再由系統截斷；
/// 擺得下時保持系統預設字號。橫向壓縮阻力、擁抱優先級都調低，寬度跟隨行寬（不按文字撐寬）。碼表、「導入到」兩處用。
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

/// 同鍵盤 Panels.swift 的 FitSegmentedControl（兩個 target 各一份）
final class AppFitSegmentedControl: UISegmentedControl {
    static let baseSize: CGFloat = 13
    static let minScale: CGFloat = 0.6
    /// build-51：這組標題在 width 寬的一行裏擺不擺得下（最寬的標題按粗體、最小 0.6 倍字號算，同 fitTitles）
    static func fits(_ titles: [String], width: CGFloat) -> Bool {
        guard !titles.isEmpty, width > 0 else { return true }
        let per = width / CGFloat(titles.count) - 14
        let bold = UIFont.systemFont(ofSize: baseSize, weight: .semibold)
        let widest = titles.map { ($0 as NSString).size(withAttributes: [.font: bold]).width }.max() ?? 0
        return widest * minScale <= per
    }

    private var applied: CGFloat = 0          // 0 = 沒改過（系統預設字號）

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

/// build-45：導入頁「文件格式」示例，兩列：左 = 寫法，右 = “例：…”。左列寬取各行寫法的最大實際寬度（PreferenceKey 量出），
/// 所以“例：”各行縱向對齊，中英文混排、動態字體變大都一樣（iOS 15 可用，不用 Grid）。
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


/// 2026-12-07（用户定）：整圖皮膚的設定——選照片（系統照片選擇器，不要相簿權限）、尺寸說明、鍵面不透明度、磨砂模糊。
/// 照片存進 App Group（PhotoSkin.save），鍵盤下次出現時讀（要完全取用）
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
                    Button(PhotoSkin.hasUserPhoto ? "更換照片" : "選擇照片") { picking = true }
                    Spacer()
                    if PhotoSkin.hasUserPhoto {
                        Button("移除", role: .destructive) { PhotoSkin.removeUserPhoto(); tick += 1 }
                    }
                }
                .buttonStyle(.borderless)
                Text(PhotoSkin.sizeHint).font(.footnote).foregroundStyle(.secondary)
                Text("鍵盤需在系統設定裏開啟「允許完全取用」才能讀到照片。").font(.footnote).foregroundStyle(.secondary)
                if failed { Text("照片沒能保存，請換一張再試。").font(.footnote).foregroundStyle(.red) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("鍵面不透明度 \(Int((alpha * 100).rounded()))%")
                Slider(value: $alpha, in: 0.15...0.9, onEditingChanged: { _ in PhotoSkin.keyAlpha = alpha; tick += 1 })
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(blur < 0.01 ? "磨砂模糊 關" : "磨砂模糊 \(Int((blur * 100).rounded()))%")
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

/// 系統照片選擇器（PHPicker，iOS 14 起；不要相簿權限）。選一張，取消 = nil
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
