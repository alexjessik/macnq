import SwiftUI
import UIKit
#if NQ_APPSTORE
import StoreKit
#endif

/// 內購「完整版」（用户 2026-11-26 23:30 定）：一次性非消耗型商品，¥1（價格以 App Store Connect 設定為準，界面只顯示
/// StoreKit 返回的 displayPrice），解鎖全部付費功能；基本打字免費。
///   付費項：自訂碼表 / 詞庫導入（一號、二號詞庫）、皮膚、詞庫備份匯出、自訂常用語、自造詞。
///   商品 ID = 主程式 Bundle ID + ".fullunlock"（App Store 版 com.nianqing.cangjie.fullunlock）。
/// 官方 StoreKit 2 自寫（用户 2026-11-26 23:33 定，不用 StoreKitHelper——它要 iOS 17）：Product.products / purchase、
/// Transaction.currentEntitlements / updates、AppStore.sync（恢復購買），全部 iOS 15 起可用，最低版本仍 iOS 15.0。
/// 本地驗證：只認 StoreKit 已驗簽的交易（VerificationResult.verified），不建服務器，App 本身不加任何網絡代碼 / 權限；
/// 不用 AppTransaction（check.yml 檢查 App Store 版二進制裏沒有它）。
/// 購買界面只在主程式；結果寫進 App Group 標記（NqUnlock，SharedSettings.swift），鍵盤擴展只讀標記、不含 StoreKit。
/// 只有 App Store 版（NQ_APPSTORE）編入 StoreKit；TrollStore / 開發版沒有內購，NqUnlock 一律當已解鎖。
@MainActor
final class NqStore: ObservableObject {
    static let shared = NqStore()
    static let productID = (Bundle.main.bundleIdentifier ?? "com.nianqing.cangjie") + ".fullunlock"
    /// 付費功能（購買頁列出）
    static let features: [(title: String, detail: String)] = [
        ("自訂碼表 / 詞庫導入", "導入 TXT 或 MB 碼表到一號、二號詞庫並在鍵盤選用"),
        ("皮膚", "內置鍵盤皮膚"),
        ("詞庫備份匯出", "把導入的詞庫匯出為 TXT，可再導入還原"),
        ("自訂常用語", "在鍵盤常用語面板新建、編輯、刪除常用語"),
        ("自造詞", "在鍵盤「造詞」自造新詞"),
    ]

    @Published private(set) var unlocked = NqUnlock.isUnlocked
    @Published private(set) var price: String?
    @Published private(set) var busy = false
    @Published var message: String?

    #if NQ_APPSTORE
    private var product: Product?
    private var updates: Task<Void, Never>?

    /// 主程式啟動時調用一次：監聽交易變化（其他設備購買、家長批准、退款），並按現有權益更新標記
    func start() {
        guard updates == nil else { return }
        updates = Task.detached(priority: .background) {
            for await r in Transaction.updates {
                if case .verified(let t) = r { await t.finish() }
                await NqStore.shared.refresh()
            }
        }
        Task {
            await refresh()
            await loadProduct()
        }
    }

    /// 按 StoreKit 已驗簽的現有權益重算（退款 / 撤銷 = 不再出現在 currentEntitlements 或帶 revocationDate）
    func refresh() async {
        var on = false
        for await r in Transaction.currentEntitlements {
            if case .verified(let t) = r, t.productID == Self.productID, t.revocationDate == nil { on = true }
        }
        NqUnlock.set(on)
        unlocked = on
    }

    func loadProduct() async {
        guard product == nil else { return }
        if let p = try? await Product.products(for: [Self.productID]).first {
            product = p
            price = p.displayPrice
        }
    }

    func buy() async {
        if product == nil { await loadProduct() }
        guard let p = product else { message = "暫時未能取得商品資料，請檢查網絡後再試。"; return }
        busy = true
        defer { busy = false }
        do {
            switch try await p.purchase() {
            case .success(let v):
                if case .verified(let t) = v {
                    await t.finish()
                    await refresh()
                    message = unlocked ? "已解鎖完整版，多謝支援！" : "購買已完成，但未能確認解鎖，請稍後輕點「恢復購買」。"
                } else {
                    message = "購買未能通過驗證，請稍後輕點「恢復購買」。"
                }
            case .pending:
                message = "購買正等待批准（例如家長批准），批准後會自動解鎖。"
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = "購買未完成：\(error.localizedDescription)"
        }
    }

    /// 恢復購買：和 App Store 同步交易後重算
    func restore() async {
        busy = true
        defer { busy = false }
        do {
            try await AppStore.sync()
        } catch {
            if let e = error as? StoreKitError, case .userCancelled = e { return }
            message = "恢復購買未完成：\(error.localizedDescription)"
            return
        }
        await refresh()
        message = unlocked ? "已恢復完整版。" : "這個 Apple ID 沒有購買完整版的記錄。"
    }
    #else
    func start() {}
    func refresh() async {}
    func buy() async {}
    func restore() async {}
    #endif

    #if DEBUG && targetEnvironment(simulator)
    /// 內購審核截圖專用（模擬器 Debug，正式包不含）：購買頁顯示未解鎖狀態與價格文字（模擬器 Debug 版沒有 StoreKit）
    func debugShowLocked(price p: String) { unlocked = false; price = p }
    #endif
}

/// 購買頁「完整版」：付費功能清單、購買、恢復購買
struct UnlockView: View {
    @ObservedObject private var store = NqStore.shared

    var body: some View {
        Form {
            Section {
                ForEach(Array(NqStore.features.enumerated()), id: \.offset) { _, f in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.title)
                        Text(f.detail).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } header: { Text("完整版包括") } footer: {
                Text("基本打字（倉頡五代、倉頡三代、速成、注音、粵拼）、聯想、猜詞、簡繁轉換等全部免費。")
            }
            Section {
                if store.unlocked {
                    Label("已解鎖完整版", systemImage: "checkmark.seal.fill").foregroundColor(.green)
                } else {
                    Button {
                        Task { await store.buy() }
                    } label: {
                        HStack {
                            Text("解鎖完整版")
                            Spacer()
                            Text(store.price ?? "…").foregroundStyle(.secondary)
                        }
                    }
                    .disabled(store.busy)
                }
                Button("恢復購買") { Task { await store.restore() } }
                    .disabled(store.busy)
            } footer: {
                Text("一次購買，永久使用；同一 Apple ID 的其他裝置輕點「恢復購買」即可解鎖。付款由 Apple App Store 處理，本應用不接觸付款資料，也沒有伺服器。鍵盤開啟「允許完全取用」後即同步解鎖狀態。")
            }
        }
        .navigationTitle("完整版")
        .alert("完整版", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
            Button("好") { store.message = nil }
        } message: { Text(store.message ?? "") }
        .task { await store.loadProductIfNeeded() }
    }
}

extension NqStore {
    func loadProductIfNeeded() async {
        #if NQ_APPSTORE
        await loadProduct()
        #endif
    }
}

/// 付費功能未解鎖時的提示行（導入詞庫、皮膚等處用）
struct LockedFeatureRow: View {
    let feature: String
    var body: some View {
        NavigationLink { UnlockView() } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(feature)
                Text("完整版功能，輕點查看").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

/// 系統分享（匯出備份文件；iOS 15 沒有 ShareLink）
struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}
