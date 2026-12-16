import SwiftUI

// MARK: - 通用小组件

struct HighlightBadge: View {
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "star.fill")
                .font(.system(size: 9))
            Text("精彩")
                .font(.system(size: 11, weight: .bold))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Theme.opticYellow, in: Capsule())
        .foregroundStyle(.black)
    }
}

struct ScorePill: View {
    let score: Double

    var body: some View {
        Text("\(Int((score * 100).rounded()))")
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(scoreColor.opacity(0.18), in: Capsule())
            .foregroundStyle(scoreColor)
    }

    private var scoreColor: Color {
        score >= 0.6 ? Theme.opticYellow : (score >= 0.4 ? Theme.courtGreen : .secondary)
    }
}

/// 异步加载沙盒缩略图
struct ThumbnailView: View {
    let url: URL?
    var contentMode: SwiftUI.ContentMode = .fill

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                ZStack {
                    Theme.cardLight
                    Image(systemName: "tennisball")
                        .font(.system(size: 22))
                        .foregroundStyle(Theme.courtGreen.opacity(0.6))
                }
            }
        }
        .task(id: url) {
            guard let url else { return }
            image = await Task.detached(priority: .userInitiated) {
                UIImage(contentsOfFile: url.path)
            }.value
        }
    }
}

struct StatChip: View {
    let value: String
    let label: String
    var accent: Color = .white

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(accent)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 44))
                .foregroundStyle(Theme.courtGreen.opacity(0.7))
            Text(title)
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}

/// 回合缩略图（项目 + 回合）
struct RallyThumb: View {
    let project: TennisProject
    let rally: Rally
    var width: CGFloat = 96
    var height: CGFloat = 60

    var body: some View {
        ThumbnailView(url: rally.thumbnailName.map {
            Store.shared.thumbnailURL(projectID: project.id, name: $0)
        })
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .bottomTrailing) {
            Text(TimeFormat.short(rally.clipDuration))
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .monospacedDigit()
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 4))
                .padding(3)
        }
    }
}