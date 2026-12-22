//
//  ChatPanelView.swift
//  PrincessAR
//
//  “和公主对话”面板。刻意做得很轻：一个记录区 + 三个快捷话术 + 一个输入框。
//  快捷话术是给 UI 测试用的稳定入口（XCUITest 里敲中文不可靠），也是真机上的省事入口。
//

import SwiftUI

struct ChatPanelView: View {

    @ObservedObject var viewModel: PrincessARViewModel
    @Binding var isPresented: Bool

    @State private var draft: String = ""
    @FocusState private var inputFocused: Bool

    private static let quickPrompts = ["你是谁？", "给我跳支舞", "讲个故事"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                transcript
                Divider()
                quickRow
                composer
            }
            .navigationTitle("和公主对话")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { isPresented = false }
                }
            }
        }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(viewModel.chat) { message in
                        bubble(for: message)
                            .id(message.id)
                    }
                    if viewModel.isResponding {
                        Text("公主正在想…")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("chatThinking")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .accessibilityIdentifier("chatLog")
            .onChange(of: viewModel.chat.count) { _, _ in
                guard let last = viewModel.chat.last else { return }
                withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
            }
        }
    }

    private func bubble(for message: ChatMessage) -> some View {
        HStack {
            if message.speaker == .user { Spacer(minLength: 40) }
            VStack(alignment: message.speaker == .user ? .trailing : .leading, spacing: 3) {
                Text(message.text)
                    .font(.system(size: 15))
                    .foregroundStyle(message.speaker == .user ? Color.white : Color.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(message.speaker == .user
                                ? AnyShapeStyle(Color.accentColor.opacity(0.9))
                                : AnyShapeStyle(.ultraThinMaterial),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                if let backend = message.backend {
                    Text(backend)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            if message.speaker == .princess { Spacer(minLength: 40) }
        }
        .accessibilityIdentifier(message.speaker == .user ? "chatUserBubble" : "chatPrincessBubble")
    }

    private var quickRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(Self.quickPrompts.enumerated()), id: \.offset) { index, prompt in
                    Button(prompt) {
                        send(prompt)
                    }
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.ultraThinMaterial, in: Capsule())
                    .accessibilityIdentifier("chatQuick\(index)")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField("和公主说点什么…", text: $draft)
                .textFieldStyle(.roundedBorder)
                .focused($inputFocused)
                .submitLabel(.send)
                .onSubmit { send(draft) }
                .accessibilityIdentifier("chatInput")
            Button {
                send(draft)
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 24))
            }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.isResponding)
            .accessibilityIdentifier("chatSend")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func send(_ text: String) {
        let outgoing = text
        draft = ""
        inputFocused = false
        Task { await viewModel.sendChat(outgoing) }
    }
}
