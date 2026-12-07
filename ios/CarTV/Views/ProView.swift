import StoreKit
import SwiftUI

/// Paywall for CarTV Pro.
struct ProView: View {
    @EnvironmentObject private var pro: ProStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "crown.fill").font(.system(size: 44)).foregroundStyle(.yellow)
                        Text("CarTV Pro").font(.title.bold())
                        Text(pro.isPro ? "ご利用中です。ありがとうございます!" : "広告なしで、もっと快適に。")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                }

                Section("Pro でできること") {
                    Label("アプリ内の広告を非表示", systemImage: "rectangle.slash")
                    Label("ブラウザの広告ブロック", systemImage: "hand.raised")
                    Label("ポップアップ広告のブロック", systemImage: "macwindow.badge.plus")
                }

                if !pro.isPro {
                    Section {
                        if pro.products.isEmpty {
                            HStack { ProgressView(); Text("プランを読み込み中…").foregroundStyle(.secondary) }
                        }
                        ForEach(pro.products, id: \.id) { product in
                            Button {
                                Task { await pro.purchase(product) }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(product.displayName).font(.headline)
                                        if let period = product.subscription?.subscriptionPeriod {
                                            Text(periodText(period)).font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Text(product.displayPrice).font(.headline)
                                }
                            }
                            .disabled(pro.purchasing)
                        }
                    } footer: {
                        Text("サブスクリプションは期間終了の24時間前までに解約しない限り自動更新されます。解約は「設定」アプリ › Apple ID › サブスクリプションから行えます。")
                    }
                }

                Section {
                    Link("利用規約", destination: Legal.termsURL)
                    Link("プライバシーポリシー", destination: Legal.privacyURL)
                }

                Section {
                    Button { Task { await pro.redeemOfferCode() } } label: {
                        Label("コードを入力", systemImage: "ticket")
                    }
                } footer: {
                    Text("お持ちのオファーコードを入力すると、Pro を無料または割引価格で利用できます。")
                }

                Section {
                    Button("購入を復元") { Task { await pro.restore() } }
                    if pro.isPro {
                        Button("サブスクリプションを管理") {
                            Task {
                                if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                                    try? await AppStore.showManageSubscriptions(in: scene)
                                }
                            }
                        }
                    }
                }

                if let message = pro.errorMessage {
                    Section { Text(message).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("CarTV Pro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("閉じる") { dismiss() } } }
            .task { if pro.products.isEmpty { await pro.loadProducts() } }
        }
    }

    private func periodText(_ p: Product.SubscriptionPeriod) -> String {
        switch p.unit {
        case .day: return "\(p.value)日ごと"
        case .week: return "\(p.value)週間ごと"
        case .month: return p.value == 1 ? "毎月" : "\(p.value)か月ごと"
        case .year: return p.value == 1 ? "毎年" : "\(p.value)年ごと"
        @unknown default: return ""
        }
    }
}

enum Legal {
    static let privacyURL = URL(string: "https://toshitoshi-creator.github.io/cartv/privacy.html")!
    static let termsURL = URL(string: "https://toshitoshi-creator.github.io/cartv/terms.html")!
}
