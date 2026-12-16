import Foundation
import Photos
import UIKit

/// 沙盒持久化：项目元数据、导入的视频、缩略图、导出的片段、收藏库
final class Store {
    static let shared = Store()

    let root: URL
    let importsDir: URL
    let projectsDir: URL
    let thumbsDir: URL
    let clipsDir: URL

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    init(root: URL? = nil) {
        let base = root ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.root = base
        importsDir = base.appendingPathComponent("Imports", isDirectory: true)
        projectsDir = base.appendingPathComponent("Projects", isDirectory: true)
        thumbsDir = base.appendingPathComponent("Thumbs", isDirectory: true)
        clipsDir = base.appendingPathComponent("Clips", isDirectory: true)
        for dir in [importsDir, projectsDir, thumbsDir, clipsDir] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    // MARK: 路径

    func videoURL(for project: TennisProject) -> URL {
        importsDir.appendingPathComponent(project.videoFileName)
    }

    func thumbnailURL(projectID: UUID, name: String) -> URL {
        thumbsDir.appendingPathComponent(projectID.uuidString, isDirectory: true)
            .appendingPathComponent(name)
    }

    func clipURL(for clip: SavedClip) -> URL {
        clipsDir.appendingPathComponent(clip.fileName)
    }

    func clipThumbnailURL(for clip: SavedClip) -> URL? {
        clip.thumbnailName.map { clipsDir.appendingPathComponent($0) }
    }

    // MARK: 项目

    func loadProjects() -> [TennisProject] {
        let files = (try? FileManager.default.contentsOfDirectory(at: projectsDir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(TennisProject.self, from: Data(contentsOf: $0)) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func saveProject(_ project: TennisProject) {
        let url = projectsDir.appendingPathComponent("\(project.id.uuidString).json")
        try? encoder.encode(project).write(to: url, options: .atomic)
    }

    func deleteProject(_ project: TennisProject) {
        let fm = FileManager.default
        try? fm.removeItem(at: projectsDir.appendingPathComponent("\(project.id.uuidString).json"))
        try? fm.removeItem(at: videoURL(for: project))
        try? fm.removeItem(at: thumbsDir.appendingPathComponent(project.id.uuidString, isDirectory: true))
    }

    func makeThumbnailDir(for projectID: UUID) -> URL {
        let dir = thumbsDir.appendingPathComponent(projectID.uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: 收藏库

    private var libraryURL: URL { root.appendingPathComponent("library.json") }

    func loadClips() -> [SavedClip] {
        guard let data = try? Data(contentsOf: libraryURL) else { return [] }
        return ((try? decoder.decode([SavedClip].self, from: data)) ?? [])
            .sorted { $0.createdAt > $1.createdAt }
    }

    func saveClips(_ clips: [SavedClip]) {
        try? encoder.encode(clips).write(to: libraryURL, options: .atomic)
    }

    func deleteClipFiles(_ clip: SavedClip) {
        try? FileManager.default.removeItem(at: clipURL(for: clip))
        if let thumb = clipThumbnailURL(for: clip) {
            try? FileManager.default.removeItem(at: thumb)
        }
    }

    // MARK: 保存到系统相册

    enum PhotoError: LocalizedError {
        case notAuthorized
        case saveFailed

        var errorDescription: String? {
            switch self {
            case .notAuthorized: return "没有相册写入权限，请在系统设置中允许 AceMoments 添加照片。"
            case .saveFailed: return "保存到相册失败，片段仍保留在收藏库中。"
            }
        }
    }

    static func saveVideoToPhotos(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw PhotoError.notAuthorized }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            } completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error ?? PhotoError.saveFailed)
                }
            }
        }
    }
}