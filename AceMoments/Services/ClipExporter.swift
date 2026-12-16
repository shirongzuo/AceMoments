import Foundation
import AVFoundation

/// 按时间区间裁剪导出视频片段
enum ClipExporter {

    enum ExportError: LocalizedError {
        case cannotCreateSession
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .cannotCreateSession: return "无法创建导出会话"
            case .failed(let msg): return "导出失败：\(msg)"
            }
        }
    }

    /// 优先无损 passthrough；失败时退回高质量重编码。
    static func export(asset: AVAsset, start: Double, end: Double, to url: URL) async throws {
        let timeRange = CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600),
            end: CMTime(seconds: end, preferredTimescale: 600)
        )
        try? FileManager.default.removeItem(at: url)

        if let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) {
            session.outputURL = url
            session.outputFileType = .mp4
            session.timeRange = timeRange
            await session.export()
            if session.status == .completed { return }
        }

        try? FileManager.default.removeItem(at: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw ExportError.cannotCreateSession
        }
        session.outputURL = url
        session.outputFileType = .mp4
        session.timeRange = timeRange
        await session.export()
        guard session.status == .completed else {
            throw ExportError.failed(session.error?.localizedDescription ?? "未知错误")
        }
    }
}