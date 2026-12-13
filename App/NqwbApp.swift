import SwiftUI

@main
struct NqwbApp: App {
    /// build-44：旧版（build-28～43）86 / 98 导入词库 → 一号 / 二号词库（文件已迁移就什么都不做）
    init() { ImportDict.migrateApp() }
    /// build-48（用户 2026-11-05 17:15）：“来自 App Store”校验（StoreKit AppTransaction，build-26 起只在 NQ_ORIGINCHECK 下编译、
    /// 从未启用）连同名称校验全部版本去掉；主程序不 import StoreKit。
    var body: some Scene {
        // 2026-12-07 设置页改版：底部四标签（SettingsTabs.swift）。截图脚本（Debug 启动参数 -NQShotFocus 等）仍用旧首页的试打框
        WindowGroup {
            #if DEBUG
            if UserDefaults.standard.object(forKey: "NQShotFocus") != nil || UserDefaults.standard.object(forKey: "NQShotText") != nil {
                ContentView()
            } else {
                RootTabs()
            }
            #else
            RootTabs()
            #endif
        }
    }
}
