import SwiftUI

struct ResultsView: View {
    let project: TennisProject
    @EnvironmentObject private var model: AppModel
    @State private var showHighlightsOnly = false
    @State private var playingRally: Rally?
    @State private var outcome: AppModel.SaveOutcome?

    private var rallies: [Rally] {
        showHighlightsOnly ? project.highlightRallies : project.rallies
    }

    var body: some View {
        VStack(spacing: 14) {
            statsCard
            if project.rallies.isEmpty {
                ScrollView {
                    EmptyStateView(
                        icon: "magnifyingglass",
                        title: "没有识别到击球回合",
                        message: "可能是视频环境太嘈杂、没有声音，\n或画面中不是连续的网球对拉。试试声音更清晰的视频。"
                    )
                }
            } else {
                filterPicker
                ScrollView {
                    rallyList
                        .padding(.bottom, 24)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .background(Theme.background)
        .navigationTitle(project.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if model.isSavingAll {
                    ProgressView()
                } else {
                    Button {
                        Task { outcome = await model.saveAllHighlights(in: project) }
                    } label: {
                        Label("保存全部精彩", systemImage: "square.and.arrow.down.on.square")
                    }
                    .disabled(project.highlightCount == 0)
                }
            }
        }
        .sheet(item: $playingRally) { rally in
            RallyPlayerView(project: project, rally: rally)
        }
        .saveOutcomeAlert($outcome)
    }

    private var statsCard: some View {
        HStack(spacing: 0) {
            StatChip(value: "\(project.rallies.count)", label: "击球回合")
            StatChip(value: "\(project.highlightCount)", label: "精彩回合", accent: Theme.opticYellow)
            StatChip(value: TimeFormat.long(project.duration), label: "视频时长")
        }
        .padding(.vertical, 14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }

    private var filterPicker: some View {
        HStack(spacing: 8) {
            FilterChip(title: "全部回合 (\(project.rallies.count))",
                       isSelected: !showHighlightsOnly) {
                showHighlightsOnly = false
            }
            FilterChip(title: "精彩回合 (\(project.highlightCount))",
                       isSelected: showHighlightsOnly) {
                showHighlightsOnly = true
            }
        }
    }

    private var rallyList: some View {
        LazyVStack(spacing: 10) {
            ForEach(Array(rallies.enumerated()), id: \.element.id) { index, rally in
                RallyRow(project: project, rally: rally, index: index) {
                    playingRally = rally
                }
            }
        }
    }
}

struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(isSelected ? Theme.courtGreen : Theme.card,
                            in: Capsule())
                .foregroundStyle(isSelected ? .black : .secondary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct RallyRow: View {
    let project: TennisProject
    let rally: Rally
    let index: Int
    let onPlay: () -> Void
    @EnvironmentObject private var model: AppModel
    @State private var outcome: AppModel.SaveOutcome?

    private var isSaved: Bool {
        model.clips.contains { $0.sourceRallyID == rally.id }
    }

    var body: some View {
        Button(action: onPlay) {
            HStack(spacing: 12) {
                RallyThumb(project: project, rally: rally)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text("回合 \(index + 1)")
                            .font(.subheadline.weight(.semibold))
                        if rally.isHighlight { HighlightBadge() }
                    }
                    Text(TimeFormat.range(rally.start, rally.end))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Label("\(rally.hitCount) 拍", systemImage: "figure.tennis")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        ScorePill(score: rally.score)
                    }
                }
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(Theme.courtGreen)
                    if model.exportingRallyID == rally.id {
                        ProgressView()
                            .controlSize(.small)
                    } else if isSaved {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(Theme.courtGreen)
                    } else {
                        Button {
                            Task { outcome = await model.saveRally(rally, in: project, toPhotos: true) }
                        } label: {
                            Image(systemName: "square.and.arrow.down")
                                .font(.system(size: 17))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(12)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(rally.isHighlight ? Theme.opticYellow.opacity(0.35) : .clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .saveOutcomeAlert($outcome)
    }
}