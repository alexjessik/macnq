import SwiftUI

@main
struct NqwbApp: App {
    /// build-44：舊版（build-28～43）86 / 98 導入詞庫 → 一號 / 二號詞庫（文件已遷移就什麼都不做）
    init() { ImportDict.migrateApp() }
    /// build-48（用户 2026-11-05 17:15）：“來自 App Store”校驗（StoreKit AppTransaction，build-26 起只在 NQ_ORIGINCHECK 下編譯、
    /// 從未啟用）連同名稱校驗全部版本去掉。
    /// 繁體輸入法（用户 2026-11-26 23:30 / 23:33）：App Store 版（NQ_APPSTORE）主程式 import StoreKit，只用於內購「完整版」
    /// （App/Purchase.swift，StoreKit 2：Product / Transaction / AppStore.sync，仍不用 AppTransaction）；TrollStore 版不編入 StoreKit。
    /// 鍵盤擴展任何版本都不 import StoreKit。
    var body: some Scene {
        // 2026-12-07 設定頁改版（同五筆）：底部四標籤（SettingsTabs.swift）。截圖腳本（Debug 啟動參數 -NQShotFocus / -NQShotText）仍用舊首頁的試打框
        WindowGroup {
            #if DEBUG && targetEnvironment(simulator)
            // 內購審核截圖（tools/shots/shot.py，模擬器 Debug 專用，正式包不含）：-NQShotUnlock YES 直接打開「完整版」購買頁（未解鎖樣子），
            // -NQShotPrice 給價格文字（預設 ¥1.00）
            if UserDefaults.standard.bool(forKey: "NQShotUnlock") {
                NavigationView { UnlockView() }
                    .navigationViewStyle(.stack)
                    .onAppear { Task { @MainActor in NqStore.shared.debugShowLocked(price: UserDefaults.standard.string(forKey: "NQShotPrice") ?? "¥1.00") } }
            } else if UserDefaults.standard.object(forKey: "NQShotFocus") != nil || UserDefaults.standard.object(forKey: "NQShotText") != nil {
                ContentView()
                    .task { await NqStore.shared.start() }
            } else {
                RootTabs()
                    .task { await NqStore.shared.start() }
            }
            #else
            RootTabs()
                .task { await NqStore.shared.start() }     // 監聽交易、按現有權益更新解鎖標記（TrollStore 版為空操作）
            #endif
        }
    }
}
