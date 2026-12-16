import Foundation
import AVFoundation
import CoreGraphics
import UIKit

/// 画面运动分析：在回合内均匀采样低分辨率帧，用相邻帧灰度差分估计对抗/移动强度，
/// 同时选出代表帧作为缩略图。
enum MotionAnalyzer {

    struct Result {
        /// 原始运动强度（帧间平均灰度差 / 255）
        var motion: Double
        /// 代表帧（320pt 宽左右）
        var thumbnail: CGImage?
    }

    static func analyze(asset: AVAsset, start: Double, end: Double) async throws -> Result {
        let duration = max(0.5, end - start)
        let frameCount = min(24, max(6, Int(duration / 0.7)))

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 320, height: 320)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 600)

        var times: [NSValue] = []
        for i in 0..<frameCount {
            let t = start + duration * (Double(i) + 0.5) / Double(frameCount)
            times.append(NSValue(time: CMTime(seconds: t, preferredTimescale: 600)))
        }

        // 收集帧（回调可能乱序，按请求时间排序）
        let frames: [(time: Double, image: CGImage)] = try await withCheckedThrowingContinuation { continuation in
            var collected: [(Double, CGImage)] = []
            var remaining = times.count
            var finished = false
            let lock = NSLock()

            generator.generateCGImagesAsynchronously(forTimes: times) { requested, image, _, result, error in
                lock.lock()
                defer { lock.unlock() }
                guard !finished else { return }
                if result == .cancelled {
                    finished = true
                    continuation.resume(throwing: CancellationError())
                    return
                }
                if let image {
                    collected.append((requested.seconds, image))
                }
                remaining -= 1
                if remaining == 0 {
                    finished = true
                    continuation.resume(returning: collected.sorted { $0.0 < $1.0 })
                }
            }
        }

        try Task.checkCancellation()
        guard frames.count >= 2 else {
            return Result(motion: 0, thumbnail: frames.first?.image)
        }

        // 缩小到 64x36 灰度图做差分
        let w = 64, h = 36
        var grays: [[UInt8]] = []
        grays.reserveCapacity(frames.count)
        for (_, image) in frames {
            grays.append(grayscale(image, width: w, height: h))
        }

        var diffs: [Double] = []
        for i in 1..<grays.count {
            var sum = 0
            for p in 0..<(w * h) {
                sum += abs(Int(grays[i][p]) - Int(grays[i - 1][p]))
            }
            diffs.append(Double(sum) / Double(w * h) / 255.0)
        }
        let motion = diffs.reduce(0, +) / Double(diffs.count)

        // 缩略图：取运动最激烈时刻附近的一帧（更有代表性），平局取中间帧
        var bestIndex = frames.count / 2
        if let maxDiff = diffs.max(), maxDiff > 0.001,
           let idx = diffs.firstIndex(of: maxDiff) {
            bestIndex = min(frames.count - 1, idx + 1)
        }
        return Result(motion: motion, thumbnail: frames[bestIndex].image)
    }

    private static func grayscale(_ image: CGImage, width: Int, height: Int) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: width * height)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        if let ctx = CGContext(data: &pixels, width: width, height: height,
                               bitsPerComponent: 8, bytesPerRow: width,
                               space: colorSpace,
                               bitmapInfo: CGImageAlphaInfo.none.rawValue) {
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return pixels
    }

    /// 把代表帧写成 JPEG 缩略图
    static func writeThumbnail(_ image: CGImage, to url: URL) throws {
        let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.75)
        try data?.write(to: url, options: .atomic)
    }
}