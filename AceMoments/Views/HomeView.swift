import SwiftUI
import PhotosUI

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    header
                    importCard
                    if model.projects.isEmpty {
                        EmptyStateView(
                            icon: "film.stack",
                            title: "还没有分析过的视频",
                            message: "导入一段网球比赛或训练视频（2 小时以内），\nAceMoments 会自动找出每个击球回合和精彩瞬间。"
                        )
                        .padding(.top, 24)
                    } else {
                        projectList
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Theme.background)
            .navigationTitle("AceMoments")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: TennisProject.self) { project in
                ResultsView(project: project)
            }
            .navigationDestination(item: $model.presentedProject) { project in
                ResultsView(project: project)
            }
        }
        .onChange(of: pickerItem) { _, newItem in
            if let newItem {
                model.importVideo(item: newItem)
                pickerItem = nil
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "tennisball.fill")
                .font(.system(size: 26))
                .foregroundStyle(Theme.opticYellow)
            VStack(alignment: .leading, spacing: 1) {
                Text("AceMoments")
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                Text("自动提取回合 · 挑出精彩瞬间")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.top, 8)
    }

    private var importCard: some View {
        // photoLibrary: .shared() 才会带上 itemIdentifier，供导入时直接定位相册原视频
        PhotosPicker(selection: $pickerItem, matching: .videos, photoLibrary: .shared()) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Theme.courtGreen.opacity(0.25))
                        .frame(width: 52, height: 52)
                    Image(systemName: "video.badge.plus")
                        .font(.system(size: 22))
                        .foregroundStyle(Theme.courtGreen)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("导入网球视频")
                        .font(.headline)
                    Text("从相册选择 · 支持最长 2 小时")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(Theme.courtGreen.opacity(0.35), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(model.isWorking)
    }

    private var projectList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("已分析的视频")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(model.projects) { project in
                NavigationLink(value: project) {
                    ProjectRow(project: project)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(role: .destructive) {
                        model.removeProject(project)
                    } label: {
                        Label("删除项目", systemImage: "trash")
                    }
                }
            }
        }
    }
}

struct ProjectRow: View {
    let project: TennisProject

    private var coverRally: Rally? {
        project.highlightRallies.first ?? project.rallies.first
    }

    var body: some View {
        HStack(spacing: 12) {
            if let rally = coverRally {
                RallyThumb(project: project, rally: rally, width: 88, height: 60)
            } else {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Theme.cardLight)
                    .frame(width: 88, height: 60)
                    .overlay(Image(systemName: "tennisball").foregroundStyle(.secondary))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(project.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(project.createdAt, style: .date)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Text("\(project.rallies.count) 回合")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if project.highlightCount > 0 {
                        HighlightBadge()
                        Text("×\(project.highlightCount)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.opticYellow)
                    }
                    Spacer()
                    Text(TimeFormat.long(project.duration))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }
}