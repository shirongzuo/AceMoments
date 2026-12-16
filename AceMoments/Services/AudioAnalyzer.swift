import Foundation
import AVFoundation

/// 音频分析：提取能量包络 → 检测击球瞬态 → 聚类成回合
///
/// 原理：网球击球声是短促、高瞬态的宽带“啪”声（约 20–60ms），
/// 与持续的说话声、脚步声、环境噪声有明显不同的攻击/衰减形态。
/// 一个回合内相邻击球间隔通常在 0.7–3.5 秒，回合之间则有大得多的空隙。
enum AudioAnalyzer {

    // MARK: 参数

    static let sampleRate: Double = 16_000
    /// 包络窗口 10ms
    static let hop: Double = 0.01
    /// 同一回合内允许的最大击球间隔（秒）
    static let maxHitGap: Double = 4.0
    /// 构成回合的最少击球数
    static let minHits: Int = 3
    /// 回合最短核心时长（秒）
    static let minRallyDuration: Double = 3.0
    /// 回合最长核心时长（超过视为噪声段）
    static let maxRallyDuration: Double = 90.0
    /// 剪辑前导 / 收尾缓冲
    static let padBefore: Double = 1.5
    static let padAfter: Double = 2.5

    // MARK: - 包络

    struct Envelope {
        /// 每 10ms 一个 RMS 值
        var rms: [Float]
        var hop: Double
        var duration: Double

        func time(of index: Int) -> Double { Double(index) * hop }
        func index(at time: Double) -> Int { Int(time / hop) }
    }

    enum AnalysisError: LocalizedError {
        case noAudioTrack
        case readerFailed(String)
        case cancelled

        var errorDescription: String? {
            switch self {
            case .noAudioTrack:
                return "该视频没有音轨。AceMoments 需要通过击球声来识别回合，请选择带声音的视频。"
            case .readerFailed(let msg):
                return "无法读取视频音频：\(msg)"
            case .cancelled:
                return "分析已取消"
            }
        }
    }

    /// 流式读取音轨并计算 10ms RMS 包络。
    /// 2 小时视频只保留约 72 万个 Float（≈3MB），不会把整段音频载入内存。
    static func extractEnvelope(from asset: AVAsset,
                                progress: @escaping @Sendable (Double) -> Void) async throws -> Envelope {
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard !tracks.isEmpty else { throw AnalysisError.noAudioTrack }
        let track = await preferredAudioTrack(from: tracks)
        let duration = try await asset.load(.duration).seconds

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: true,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw AnalysisError.readerFailed(error.localizedDescription)
        }
        guard reader.canAdd(output) else {
            throw AnalysisError.readerFailed("输出格式不受支持")
        }
        reader.add(output)
        guard reader.startReading() else {
            throw AnalysisError.readerFailed(reader.error?.localizedDescription ?? "未知错误")
        }

        let windowSamples = Int(sampleRate * hop) // 160
        var rms: [Float] = []
        rms.reserveCapacity(Int(duration / hop) + 1024)

        var windowSum: Double = 0
        var windowCount = 0
        var totalSamples: Int64 = 0
        var lastProgressReport = Date.distantPast

        while reader.status == .reading {
            try Task.checkCancellation()
            guard let sample = output.copyNextSampleBuffer() else { break }
            defer { CMSampleBufferInvalidate(sample) }

            guard let blockBuffer = CMSampleBufferGetDataBuffer(sample) else { continue }
            var length = 0
            var totalLength = 0
            var dataPointer: UnsafeMutablePointer<Int8>?
            let status = CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0,
                                                     lengthAtOffsetOut: &length,
                                                     totalLengthOut: &totalLength,
                                                     dataPointerOut: &dataPointer)
            guard status == kCMBlockBufferNoErr, let ptr = dataPointer else { continue }

            let floatCount = totalLength / MemoryLayout<Float>.size
            ptr.withMemoryRebound(to: Float.self, capacity: floatCount) { floats in
                for i in 0..<floatCount {
                    let v = Double(floats[i])
                    windowSum += v * v
                    windowCount += 1
                    if windowCount >= windowSamples {
                        rms.append(Float((windowSum / Double(windowCount)).squareRoot()))
                        windowSum = 0
                        windowCount = 0
                    }
                }
            }
            totalSamples += Int64(CMSampleBufferGetNumSamples(sample))

            let now = Date()
            if now.timeIntervalSince(lastProgressReport) > 0.25, duration > 0 {
                lastProgressReport = now
                let p = min(1, (Double(totalSamples) / sampleRate) / duration)
                progress(p)
            }
        }

        if reader.status == .failed {
            throw AnalysisError.readerFailed(reader.error?.localizedDescription ?? "读取中断")
        }
        if windowCount > 0 {
            rms.append(Float((windowSum / Double(windowCount)).squareRoot()))
        }
        progress(1)
        return Envelope(rms: rms, hop: hop, duration: duration)
    }

    /// 有些视频同时带普通 AAC 和空间音频 APAC 两条音轨：APAC 在模拟器上解码极慢，
    /// 解出的瞬态也与普通音轨略有差异，所以优先选 AAC/ALAC/PCM 等常规音轨。
    private static func preferredAudioTrack(from tracks: [AVAssetTrack]) async -> AVAssetTrack {
        var best = tracks[0]
        var bestRank = Int.max
        for track in tracks {
            let rank = await audioTrackRank(track)
            if rank < bestRank {
                bestRank = rank
                best = track
            }
        }
        return best
    }

    private static func audioTrackRank(_ track: AVAssetTrack) async -> Int {
        let formats = (try? await track.load(.formatDescriptions)) ?? []
        guard let format = formats.first else { return 10 }
        switch CMFormatDescriptionGetMediaSubType(format) {
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2,
             kAudioFormatMPEG4AAC_LD, kAudioFormatMPEG4AAC_ELD:
            return 0
        case kAudioFormatAppleLossless:
            return 1
        case kAudioFormatLinearPCM, kAudioFormatMPEGLayer3:
            return 2
        default:
            return 10
        }
    }

    // MARK: - 击球瞬态检测（纯函数，可单测）

    /// 在包络中寻找击球瞬态：局部尖峰 + 快攻击 + 快衰减 + 显著高于局部背景。
    static func detectImpacts(in envelope: Envelope) -> [Double] {
        let rms = envelope.rms
        let n = rms.count
        guard n > 20 else { return [] }

        let sorted = rms.sorted()
        let median = sorted[n / 2]
        let absoluteFloor = max(median * 4, 0.004)

        // 前缀和用于 O(1) 计算局部背景均值
        var prefix = [Double](repeating: 0, count: n + 1)
        for i in 0..<n { prefix[i + 1] = prefix[i] + Double(rms[i]) }
        func sum(_ a: Int, _ b: Int) -> Double { // [a, b)
            let lo = max(0, a), hi = min(n, b)
            return hi > lo ? prefix[hi] - prefix[lo] : 0
        }

        var candidates: [(time: Double, amp: Float)] = []
        let bgRadius = 50   // ±0.5s
        let exclRadius = 4  // 排除尖峰自身 ±40ms

        for i in 4..<n {
            let v = rms[i]
            guard v > absoluteFloor else { continue }

            // 局部背景（排除尖峰附近）
            let outer = sum(i - bgRadius, i + bgRadius + 1)
            let inner = sum(i - exclRadius, i + exclRadius + 1)
            let count = max(1, min(n, i + bgRadius + 1) - max(0, i - bgRadius)
                            - (min(n, i + exclRadius + 1) - max(0, i - exclRadius)))
            let background = (outer - inner) / Double(count)
            guard Double(v) > background * 5 else { continue }

            // 局部最大值（±40ms）
            var isPeak = true
            for j in max(0, i - exclRadius)...min(n - 1, i + exclRadius) where rms[j] > v {
                isPeak = false
                break
            }
            guard isPeak else { continue }

            // 快攻击：40ms 前能量显著更低
            guard v > rms[i - 4] * 2.5 else { continue }
            // 快衰减：50ms 后回落
            if i + 5 < n {
                guard rms[i + 5] < v * 0.85 else { continue }
            }

            candidates.append((envelope.time(of: i), v))
        }

        // 合并 120ms 内的重复检测（一次击球可能触发多个窗口）
        var merged: [(time: Double, amp: Float)] = []
        for c in candidates {
            if let last = merged.last, c.time - last.time < 0.12 {
                if c.amp > last.amp { merged[merged.count - 1] = c }
            } else {
                merged.append(c)
            }
        }
        return merged.map(\.time)
    }

    // MARK: - 回合聚类（纯函数，可单测）

    struct RallySpan {
        var coreStart: Double
        var coreEnd: Double
        var hitTimes: [Double]
    }

    static func clusterRallies(impacts: [Double]) -> [RallySpan] {
        guard !impacts.isEmpty else { return [] }
        let sorted = impacts.sorted()
        var groups: [[Double]] = [[sorted[0]]]
        for t in sorted.dropFirst() {
            if t - groups[groups.count - 1].last! <= maxHitGap {
                groups[groups.count - 1].append(t)
            } else {
                groups.append([t])
            }
        }
        return groups.compactMap { group in
            let trimmed = trimRhythmOutliers(group)
            guard let first = trimmed.first, let last = trimmed.last else { return nil }
            let core = last - first
            guard trimmed.count >= minHits,
                  core >= minRallyDuration,
                  core <= maxRallyDuration else { return nil }
            return RallySpan(coreStart: first, coreEnd: last, hitTimes: trimmed)
        }
    }

    /// 修剪首尾的节奏离群击球：
    /// 回合结束后偶尔混入的孤立噪声（捡球声、脚步等）与最后一拍的间隔
    /// 会明显大于回合自身的击球节奏，把这类首尾点剔除，避免回合被拉长。
    private static func trimRhythmOutliers(_ group: [Double]) -> [Double] {
        var g = group
        while g.count >= 3 {
            let gaps = zip(g.dropFirst(), g).map { $0 - $1 }
            let sortedGaps = gaps.sorted()
            let median = sortedGaps[sortedGaps.count / 2]
            let threshold = max(2.2, median * 2.0)
            if g.last! - g[g.count - 2] > threshold {
                g.removeLast()
                continue
            }
            if g[1] - g[0] > threshold {
                g.removeFirst()
                continue
            }
            break
        }
        return g
    }

    /// 把聚类结果转成带缓冲的 Rally，并保证相邻回合的剪辑区间不重叠。
    static func makeRallies(spans: [RallySpan], videoDuration: Double, envelope: Envelope) -> [Rally] {
        spans.enumerated().map { index, span in
            var start = max(0, span.coreStart - padBefore)
            var end = min(videoDuration, span.coreEnd + padAfter)
            if index > 0 {
                let prevEnd = min(videoDuration, spans[index - 1].coreEnd + padAfter)
                start = max(start, prevEnd)
            }
            if index < spans.count - 1 {
                let nextStart = max(0, spans[index + 1].coreStart - padBefore)
                end = min(end, nextStart)
            }
            if end <= start { end = min(videoDuration, start + 1) }
            let cheer = cheerLevel(in: envelope, after: span.coreEnd)
            return Rally(start: start, end: end,
                       coreStart: span.coreStart, coreEnd: span.coreEnd,
                       hitCount: span.hitTimes.count, hitTimes: span.hitTimes,
                       cheerScore: cheer)
        }
    }

    /// 回合结束后 0.3–2.8 秒的平均响度相对全片中位数的倍数 → 0...1 欢呼分
    static func cheerLevel(in envelope: Envelope, after endTime: Double) -> Double {
        let rms = envelope.rms
        guard !rms.isEmpty else { return 0 }
        let sorted = rms.sorted()
        let median = max(sorted[rms.count / 2], 0.0001)
        let a = max(0, envelope.index(at: endTime + 0.3))
        let b = min(rms.count, envelope.index(at: endTime + 2.8))
        guard b > a else { return 0 }
        var sum: Double = 0
        for i in a..<b { sum += Double(rms[i]) }
        let ratio = (sum / Double(b - a)) / Double(median)
        return min(1, max(0, (ratio - 1) / 5))
    }
}