import SwiftUI

@main
struct NqwbApp: App {
    // 2026-12-10 念青拼音：没有导入词库（去掉了五笔的导入词库迁移）
    /// build-48（用户 2026-11-05 17:15）：“来自 App Store”校验（StoreKit AppTransaction，build-26 起只在 NQ_ORIGINCHECK 下编译、
    /// 从未启用）连同名称校验全部版本去掉；主程序不 import StoreKit。
    var body: some Scene {
        // 2026-12-07 设置页改版：底部四标签（SettingsTabs.swift）。截图脚本（Debug 启动参数 -NQShotFocus 等）仍用旧首页的试打框
        WindowGroup {
            #if DEBUG
            // 2026-12-11 商店截图（模拟器 Debug 专用）：-NQShotChat YES = 仿聊天界面（键盘演示场景见 KeyboardViewController shotScene）
            if UserDefaults.standard.bool(forKey: "NQShotChat") {
                ShotChatView()
            } else if UserDefaults.standard.object(forKey: "NQShotFocus") != nil || UserDefaults.standard.object(forKey: "NQShotText") != nil {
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
