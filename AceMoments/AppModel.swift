import Foundation
import SwiftUI
import PhotosUI
import Photos
import AVFoundation
import UniformTypeIdentifiers
import CoreTransferable

/// 以文件形式接收相册视频（避免把大视频读进内存）
struct ImportedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            try Self.copyToImports(received.file)
        }
        FileRepresentation(contentType: .mpeg4Movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            try Self.copyToImports(received.file)
        }
    }

    private static func copyToImports(_ source: URL) throws -> ImportedMovie {
        let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension
        let dest = Store.shared.importsDir
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(ext)
        try FileManager.default.copyItem(at: source, to: dest)
        return ImportedMovie(url: dest)
    }
}

/// 全局状态与流程编排
@MainActor
final class AppModel: ObservableObject {

    enum Phase: Equatable {
        case idle
        case working(AnalysisStage)
    }

    @Published var phase: Phase = .idle
    @Published var projects: [TennisProject] = []
    @Published var clips: [SavedClip] = []
    @Published var errorMessage: String?
    @Published var presentedProject: TennisProject?
    @Published var exportingRallyID: UUID?
    @Published var isSavingAll = false

    let store: Store
    private var analysisTask: Task<Void, Never>?

    /// 最长支持 2 小时
    static let maxDuration: Double = 2 * 60 * 60

    init(store: Store = .shared) {
        self.store = store
        projects = store.loadProjects()
        clips = store.loadClips()
    }

    var isWorking: Bool {
        if case .working = phase { return true }
        return false
    }

    // MARK: - 导入 + 分析

    func importVideo(item: PhotosPickerItem) {
        guard !isWorking else { return }
        phase = .working(.importing)
        analysisTask = Task { [weak self] in
            guard let self else { return }
            do {
                let project = try await self.importToSandbox(item: item)
                try await self.analyze(project: project)
            } catch is CancellationError {
                self.phase = .idle
            } catch {
                self.phase = .idle
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func cancelAnalysis() {
        analysisTask?.cancel()
    }

    private func importToSandbox(item: PhotosPickerItem) async throws -> TennisProject {
        // 优先通过 PHAsset 直接取相册里的原始视频文件（大视频无需等系统导出副本）；
        // 取不到时退回系统文件传输：系统把视频落成临时文件，
        // 在 importing 闭包里立刻拷贝进沙盒。2 小时的大视频也不会撑爆内存。
        let movedURL = try await copySelectedVideo(item: item)
        try Task.checkCancellation()

        let asset = AVURLAsset(url: movedURL)
        let duration = try await asset.load(.duration).seconds
        guard duration > 0 else {
            try? FileManager.default.removeItem(at: movedURL)
            throw ImportError.unreadable
        }
        guard duration <= Self.maxDuration else {
            try? FileManager.default.removeItem(at: movedURL)
            throw ImportError.tooLong(duration)
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "M月d日 HH:mm"
        let project = TennisProject(
            name: "网球视频 · \(formatter.string(from: Date()))",
            videoFileName: movedURL.lastPathComponent,
            duration: duration
        )
        store.saveProject(project)
        projects.insert(project, at: 0)
        return project
    }

    /// 把所选视频转存进 App 沙盒，返回沙盒内文件 URL。
    ///
    /// PhotosPickerItem 的文件传输会让系统先导出一份副本，几分钟长的大视频在导出阶段
    /// 可能非常慢甚至不返回，所以优先用 PHAsset 直接取相册里的原始视频文件。
    private func copySelectedVideo(item: PhotosPickerItem) async throws -> URL {
        if let localID = item.itemIdentifier, let source = await originalVideoURL(for: localID) {
            let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension
            let dest = store.importsDir
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(ext)
            if (try? FileManager.default.copyItem(at: source, to: dest)) != nil {
                return dest
            }
            try? FileManager.default.removeItem(at: dest)
            // 相册目录不允许直接拷贝时：无损 passthrough 导出一份到沙盒
            if let session = AVAssetExportSession(asset: AVURLAsset(url: source),
                                                  presetName: AVAssetExportPresetPassthrough) {
                let out = store.importsDir.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
                session.outputURL = out
                session.outputFileType = .mov
                await session.export()
                if session.status == .completed { return out }
                try? FileManager.default.removeItem(at: out)
            }
        }
        guard let movie = try await item.loadTransferable(type: ImportedMovie.self) else {
            throw ImportError.unreadable
        }
        return movie.url
    }

    /// 相册原始视频文件地址（读取权限被拒绝或受限看不到该视频时返回 nil）
    private func originalVideoURL(for localIdentifier: String) async -> URL? {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else { return nil }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject else {
            return nil
        }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.version = .current
        let avAsset: AVAsset? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { avAsset, _, _ in
                continuation.resume(returning: avAsset)
            }
        }
        guard let urlAsset = avAsset as? AVURLAsset, urlAsset.url.isFileURL else { return nil }
        return urlAsset.url
    }

    private func analyze(project: TennisProject) async throws {
        var project = project
        let asset = AVURLAsset(url: store.videoURL(for: project))

        do {
            // 1. 音频包络
            phase = .working(.readingAudio(0))
            let envelope = try await AudioAnalyzer.extractEnvelope(from: asset) { [weak self] p in
                Task { @MainActor in
                    self?.phase = .working(.readingAudio(p))
                }
            }
            try Task.checkCancellation()

            // 2. 击球检测 + 回合聚类
            phase = .working(.detectingRallies)
            let impacts = AudioAnalyzer.detectImpacts(in: envelope)
            let spans = AudioAnalyzer.clusterRallies(impacts: impacts)
            var rallies = AudioAnalyzer.makeRallies(spans: spans, videoDuration: project.duration, envelope: envelope)
            try Task.checkCancellation()

            // 3. 画面运动分析 + 缩略图
            let thumbDir = store.makeThumbnailDir(for: project.id)
            for i in rallies.indices {
                try Task.checkCancellation()
                phase = .working(.analyzingMotion(done: i, total: rallies.count))
                let r = rallies[i]
                if let result = try? await MotionAnalyzer.analyze(asset: asset, start: r.start, end: r.end) {
                    rallies[i].motionScore = result.motion
                    if let thumb = result.thumbnail {
                        let name = "\(r.id.uuidString).jpg"
                        let url = thumbDir.appendingPathComponent(name)
                        try? MotionAnalyzer.writeThumbnail(thumb, to: url)
                        rallies[i].thumbnailName = name
                    }
                }
            }
            try Task.checkCancellation()

            // 4. 精彩度评分
            phase = .working(.scoring)
            rallies = HighlightScorer.score(rallies)

            phase = .working(.finishing)
            project.rallies = rallies
            store.saveProject(project)
            if let idx = projects.firstIndex(where: { $0.id == project.id }) {
                projects[idx] = project
            }
            phase = .idle
            presentedProject = project
        } catch {
            // 失败/取消时清理导入的文件与项目
            removeProject(project)
            throw error
        }
    }

    // MARK: - 导出与保存

    /// 一次保存操作的结果。由调用方在自己的视图层级弹窗展示，
    /// 而不是走根视图的全局弹窗——否则在预览 sheet 里保存时，
    /// 根视图弹窗会把正在展示的 sheet 挤掉。
    struct SaveOutcome: Equatable {
        var notice: String?
        var error: String?
    }

    /// 导出单个回合并加入收藏库；toPhotos 为 true 时同时写入系统相册
    @discardableResult
    func saveRally(_ rally: Rally, in project: TennisProject, toPhotos: Bool) async -> SaveOutcome {
        guard exportingRallyID == nil else { return SaveOutcome() }
        exportingRallyID = rally.id
        defer { exportingRallyID = nil }

        do {
            let clip = try await exportClip(rally: rally, project: project)
            if toPhotos {
                do {
                    try await Store.saveVideoToPhotos(store.clipURL(for: clip))
                    if let idx = clips.firstIndex(where: { $0.id == clip.id }) {
                        clips[idx].savedToPhotos = true
                        store.saveClips(clips)
                    }
                    return SaveOutcome(notice: "已保存到相册和收藏库")
                } catch {
                    return SaveOutcome(error: error.localizedDescription)
                }
            } else {
                return SaveOutcome(notice: "已加入收藏库")
            }
        } catch {
            return SaveOutcome(error: error.localizedDescription)
        }
    }

    /// 一键保存全部精彩回合到相册 + 收藏库
    @discardableResult
    func saveAllHighlights(in project: TennisProject) async -> SaveOutcome {
        guard !isSavingAll else { return SaveOutcome() }
        isSavingAll = true
        defer { isSavingAll = false }

        let highlights = project.highlightRallies
        guard !highlights.isEmpty else { return SaveOutcome() }
        var savedCount = 0
        var photoOK = true
        var failure: String?
        for rally in highlights {
            do {
                let clip = try await exportClip(rally: rally, project: project)
                do {
                    try await Store.saveVideoToPhotos(store.clipURL(for: clip))
                    if let idx = clips.firstIndex(where: { $0.id == clip.id }) {
                        clips[idx].savedToPhotos = true
                    }
                } catch {
                    photoOK = false
                }
                savedCount += 1
            } catch {
                failure = error.localizedDescription
                break
            }
        }
        store.saveClips(clips)
        if let failure {
            return SaveOutcome(error: "已导出 \(savedCount) 个精彩回合，其余失败：\(failure)")
        }
        if photoOK {
            return SaveOutcome(notice: "已将 \(savedCount) 个精彩回合保存到相册和收藏库")
        }
        return SaveOutcome(notice: "已导出 \(savedCount) 个精彩回合到收藏库（相册写入未完全成功）")
    }

    private func exportClip(rally: Rally, project: TennisProject) async throws -> SavedClip {
        let clipID = UUID()
        let fileName = "\(clipID.uuidString).mp4"
        let url = store.clipsDir.appendingPathComponent(fileName)
        let asset = AVURLAsset(url: store.videoURL(for: project))
        try await ClipExporter.export(asset: asset, start: rally.start, end: rally.end, to: url)

        // 复制缩略图
        var thumbName: String?
        if let name = rally.thumbnailName {
            let src = store.thumbnailURL(projectID: project.id, name: name)
            let destName = "\(clipID.uuidString).jpg"
            if (try? FileManager.default.copyItem(at: src, to: store.clipsDir.appendingPathComponent(destName))) != nil {
                thumbName = destName
            }
        }

        let clip = SavedClip(
            id: clipID,
            title: "\(project.name) · \(TimeFormat.range(rally.start, rally.end))",
            fileName: fileName,
            duration: rally.clipDuration,
            thumbnailName: thumbName,
            score: rally.score,
            isHighlight: rally.isHighlight,
            sourceRallyID: rally.id
        )
        clips.insert(clip, at: 0)
        store.saveClips(clips)
        return clip
    }

    // MARK: - 删除

    func removeProject(_ project: TennisProject) {
        store.deleteProject(project)
        projects.removeAll { $0.id == project.id }
        if presentedProject?.id == project.id { presentedProject = nil }
    }

    func removeClip(_ clip: SavedClip) {
        store.deleteClipFiles(clip)
        clips.removeAll { $0.id == clip.id }
        store.saveClips(clips)
    }

    // MARK: - 错误

    enum ImportError: LocalizedError {
        case unreadable
        case tooLong(Double)

        var errorDescription: String? {
            switch self {
            case .unreadable:
                return "无法读取所选视频，请换一个试试。"
            case .tooLong(let d):
                return String(format: "视频时长 %@，超过 2 小时上限。请先截取较短的片段再导入。",
                              TimeFormat.long(d))
            }
        }
    }
}