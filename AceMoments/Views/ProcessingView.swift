import SwiftUI

struct ProcessingView: View {
    @EnvironmentObject private var model: AppModel
    @State private var bounce = false

    private var stage: AnalysisStage {
        if case .working(let s) = model.phase { return s }
        return .importing
    }

    var body: some View {
        VStack(spacing: 28) {
            Spacer()

            // 弹跳的网球
            ZStack {
                Circle()
                    .fill(Theme.courtGreen.opacity(0.15))
                    .frame(width: 140, height: 140)
                Image(systemName: "tennisball.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(Theme.opticYellow)
                    .offset(y: bounce ? -18 : 14)
                    .animation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true), value: bounce)
            }
            .onAppear { bounce = true }

            VStack(spacing: 8) {
                Text(stage.title)
                    .font(.title3.weight(.bold))
                Text(stage.detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            VStack(spacing: 8) {
                ProgressView(value: stage.progress)
                    .progressViewStyle(.linear)
                    .tint(Theme.courtGreen)
                Text("\(Int(stage.progress * 100))%")
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 40)

            Text("长视频分析需要几分钟，请保持 App 在前台")
                .font(.caption2)
                .foregroundStyle(.tertiary)

            Spacer()

            Button(role: .cancel) {
                model.cancelAnalysis()
            } label: {
                Text("取消分析")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.bordered)
            .padding(.horizontal, 40)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .interactiveDismissDisabled()
    }
}