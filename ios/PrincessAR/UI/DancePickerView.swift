//
//  DancePickerView.swift
//  PrincessAR
//
//  舞蹈清单：从 DanceCatalog 读取，新增舞蹈无需改这里。
//
//  踩过的坑：用 `List` + `Button(.plain)` 时，XCUITest 点行里的按钮点了没反应，
//  清单收不回去（ui-06/07/08 三张图字节完全相同）。这里改成 ScrollView + 自己画的行，
//  点整行就算点中，并且**显式**把 isPresented 置回 false，不依赖 sheet 内部的 dismiss()。
//

import SwiftUI

public struct DancePickerView: View {

    @ObservedObject private var viewModel: PrincessARViewModel
    @Binding private var isPresented: Bool

    public init(viewModel: PrincessARViewModel, isPresented: Binding<Bool>) {
        self.viewModel = viewModel
        self._isPresented = isPresented
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(viewModel.dances) { dance in
                        danceRow(dance)
                        Divider().padding(.leading, 16)
                    }
                }
            }
            .navigationTitle("选择舞蹈")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { isPresented = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func danceRow(_ dance: Dance) -> some View {
        Button {
            viewModel.selectedDanceID = dance.id
            isPresented = false
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(dance.title).font(.system(size: 15, weight: .semibold))
                    Text(String(format: "%.0f 秒%@", dance.duration,
                                dance.loops ? " · 循环" : ""))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if viewModel.selectedDanceID == dance.id {
                    Image(systemName: "checkmark.circle.fill")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle()) // 整行可点，不只是文字
        }
        .buttonStyle(.plain)
    }
}
