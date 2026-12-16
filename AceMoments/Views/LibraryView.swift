import SwiftUI
import AVKit

struct LibraryView: View {
    @EnvironmentObject private var model: AppModel
    @State private var playingClip: SavedClip?

    var body: some View {
        NavigationStack {
            Group {
                if model.clips.isEmpty {
                    ScrollView {
                        EmptyStateView(
                            icon: "bookmark",
                            title: "收藏库是空的",
                            message: "在回合列表里点「保存到相册」或「仅加入收藏库」，\n精彩片段就会出现在这里。"
                        )
                        .padding(.top, 60)
                    }
                } else {
                    List {
                        ForEach(model.clips) { clip in
                            ClipRow(clip: clip) { playingClip = clip }
                                .listRowBackground(Theme.card)
                                .listRowSeparator(.hidden)
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                model.removeClip(model.clips[index])
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Theme.background)
            .navigationTitle("收藏库")
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(item: $playingClip) { clip in
            ClipPlayerView(clip: clip)
        }
    }
}

struct ClipRow: View {
    let clip: SavedClip
    let onPlay: () -> Void

    var body: some View {
        Button(action: onPlay) {
            HStack(spacing: 12) {
                ThumbnailView(url: Store.shared.clipThumbnailURL(for: clip))
                    .frame(width: 96, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        if clip.isHighlight { HighlightBadge() }
                        ScorePill(score: clip.score)
                        if clip.savedToPhotos {
                            Image(systemName: "photo.badge.checkmark")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.courtGreen)
                        }
                    }
                    Text(clip.title)
                        .font(.caption)
                        .lineLimit(2)
                        .foregroundStyle(.primary)
                    Text("\(TimeFormat.short(clip.duration)) · \(clip.createdAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(Theme.courtGreen)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}

struct ClipPlayerView: View {
    let clip: SavedClip
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                VideoPlayer(player: player)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(clip.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                        Text(TimeFormat.short(clip.duration))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    ShareLink(item: Store.shared.clipURL(for: clip)) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 18))
                    }
                }
                Spacer()
            }
            .padding(16)
            .background(Theme.background)
            .navigationTitle("片段播放")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .onAppear {
            let p = AVPlayer(url: Store.shared.clipURL(for: clip))
            p.play()
            player = p
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }
}