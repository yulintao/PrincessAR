//
//  ShopSheetView.swift
//  PrincessAR
//
//  商店面板：列出四个内购商品、当前价格/已拥有状态，以及一句实话——
//  App Store Connect 里没有商品时，这里显示"价格待确认"，不是转圈。
//

import SwiftUI

struct ShopSheetView: View {
    @ObservedObject var center: PurchaseCenter
    @Binding var isPresented: Bool
    @State private var actionMessage: String = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(center.rows) { row in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(row.offer.displayName)
                                    .font(.system(size: 15, weight: .semibold))
                                Spacer()
                                Text(center.priceText(for: row))
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(row.owned ? .green : .secondary)
                            }
                            Text(row.offer.detail)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)

                            if row.owned {
                                Label("已拥有", systemImage: "checkmark.seal.fill")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.green)
                                    .accessibilityIdentifier("owned_\(row.id)")
                            } else {
                                Button {
                                    Task {
                                        actionMessage = await center.buy(row.id)
                                    }
                                } label: {
                                    Text("购买")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(!center.canBuy(row))
                                .accessibilityIdentifier("buy_\(row.id)")
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("内购")
                } footer: {
                    Text(center.statusText)
                        .accessibilityIdentifier("storeStatus")
                }

                if !actionMessage.isEmpty {
                    Section {
                        Text(actionMessage)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("storeActionMessage")
                    }
                }

                Section {
                    Button("恢复购买") {
                        Task { await center.restore() }
                    }
                    .disabled(center.isBusy)
                    .accessibilityIdentifier("restoreButton")
                    Text("App 本体免费；内购只影响扩展内容。当前版本里三套配色与全部动作都不需要购买。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("商店")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { isPresented = false }
                }
            }
            .task { await center.refresh() }
        }
    }
}
