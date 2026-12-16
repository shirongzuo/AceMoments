import SwiftUI
import AVKit

/// 回合预览：在原视频中循环播放该回合区间
struct RallyPlayerView: View {
    let project: TennisProject
    let rally: Rally
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var player: AVPlayer?
    @State private var boundaryObserver: Any?
    @State private var outcome: AppModel.SaveOutcome?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VideoPlayer(player: player)
                        .frame(height: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 14))

                    HStack(spacing: 8) {
                        if rally.isHighlight { HighlightBadge() }
                        ScorePill(score: rally.score)
                        Spacer()
                        Text(TimeFormat.range(rally.start, rally.end))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    VStack(spacing: 10) {
                        ScoreBar(label: "相持拍数", value: min(1, Double(rally.hitCount) / 20),
                                 detail: "\(rally.hitCount) 拍")
                        ScoreBar(label: "回合时长", value: min(1, rally.rallyDuration / 30),
                                 detail: TimeFormat.short(rally.rallyDuration))
                        ScoreBar(label: "画面强度", value: min(1, rally.motionScore / 0.15),
                                 detail: String(format: "%.0f%%", min(1, rally.motionScore / 0.15) * 100))
                        ScoreBar(label: "观众欢呼", value: rally.cheerScore,
                                 detail: String(format: "%.0f%%", rally.cheerScore * 100))
                    }
                    .padding(14)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))

                    VStack(spacing: 10) {
                        Button {
                            Task { outcome = await model.saveRally(rally, in: project, toPhotos: true) }
                        } label: {
                            Label("保存到相册", systemImage: "square.and.arrow.down")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.courtGreen)
                        .disabled(model.exportingRallyID != nil)

                        Button {
                            Task { outcome = await model.saveRally(rally, in: project, toPhotos: false) }
                        } label: {
                            Label("仅加入收藏库", systemImage: "bookmark")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.bordered)
                        .disabled(model.exportingRallyID != nil)

                        if model.exportingRallyID == rally.id {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("正在导出片段…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle(rally.isHighlight ? "精彩回合" : "回合预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .saveOutcomeAlert($outcome)
        .onAppear(perform: startPlayback)
        .onDisappear(perform: stopPlayback)
    }

    private func startPlayback() {
        let p = AVPlayer(url: Store.shared.videoURL(for: project))
        let start = CMTime(seconds: rally.start, preferredTimescale: 600)
        let end = CMTime(seconds: rally.end, preferredTimescale: 600)
        p.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero)
        boundaryObserver = p.addBoundaryTimeObserver(forTimes: [NSValue(time: end)], queue: .main) { [weak p] in
            p?.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero)
            p?.play()
        }
        p.play()
        player = p
    }

    private func stopPlayback() {
        if let observer = boundaryObserver {
            player?.removeTimeObserver(observer)
            boundaryObserver = nil
        }
        player?.pause()
        player = nil
    }
}

struct ScoreBar: View {
    let label: String
    let value: Double
    let detail: String

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.cardLight)
                    Capsule()
                        .fill(LinearGradient(colors: [Theme.courtGreen, Theme.opticYellow],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(4, geo.size.width * min(1, value)))
                }
            }
            .frame(height: 6)
            Text(detail)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
    }
}