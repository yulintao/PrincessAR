//
//  OnboardingOverlay.swift
//  PrincessAR
//
//  首次启动的三条手势说明。刻意不做动画演示视频（那会变成"预渲染代替 AR"），
//  只写清楚手上该怎么动。
//

import SwiftUI

struct OnboardingOverlay: View {
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 18, weight: .semibold))
                    Text("公主 AR 怎么玩")
                        .font(.system(size: 20, weight: .semibold))
                }

                ForEach(OnboardingTips.steps) { step in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: step.systemImage)
                            .font(.system(size: 16, weight: .medium))
                            .frame(width: 28, height: 28)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(step.title).font(.system(size: 15, weight: .semibold))
                            Text(step.detail)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                Button(action: onDismiss) {
                    Text("开始")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.white)
                }
                .accessibilityIdentifier("onboardingStart")
            }
            .padding(22)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            .padding(.horizontal, 24)
        }
        .accessibilityIdentifier("onboardingOverlay")
    }
}
