//
//  DancePickerView.swift
//  PrincessAR
//
//  舞蹈清单：从 DanceCatalog 读取，新增舞蹈无需改这里。
//

import SwiftUI

public struct DancePickerView: View {

    @ObservedObject private var viewModel: PrincessARViewModel
    @Environment(\.dismiss) private var dismiss

    public init(viewModel: PrincessARViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        NavigationStack {
            List(viewModel.dances) { dance in
                Button {
                    viewModel.selectedDanceID = dance.id
                    dismiss()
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
                }
                .buttonStyle(.plain)
            }
            .navigationTitle("选择舞蹈")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}
