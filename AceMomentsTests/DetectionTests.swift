import XCTest
@testable import AceMoments

/// 检测算法单元测试：用合成包络验证击球检测、回合聚类、精彩度评分
final class DetectionTests: XCTestCase {

    private let hop = 0.01

    /// 构造包络：背景 0.01，指定时刻放 30ms 尖峰
    private func makeEnvelope(duration: Double, spikes: [Double],
                              spikeAmp: Float = 0.5, background: Float = 0.01) -> AudioAnalyzer.Envelope {
        let n = Int(duration / hop)
        var rms = [Float](repeating: background, count: n)
        for t in spikes {
            let i = Int(t / hop)
            guard i < n else { continue }
            rms[i] = spikeAmp
            if i + 1 < n { rms[i + 1] = spikeAmp * 0.5 }
            if i + 2 < n { rms[i + 2] = spikeAmp * 0.2 }
        }
        return AudioAnalyzer.Envelope(rms: rms, hop: hop, duration: duration)
    }

    // MARK: 击球检测

    func testDetectsIsolatedImpacts() {
        let spikes = [2.0, 3.1, 4.3, 10.0, 11.2]
        let env = makeEnvelope(duration: 15, spikes: spikes)
        let impacts = AudioAnalyzer.detectImpacts(in: env)
        XCTAssertEqual(impacts.count, spikes.count, "应检测到全部尖峰，实际 \(impacts)")
        for (detected, expected) in zip(impacts, spikes) {
            XCTAssertEqual(detected, expected, accuracy: 0.05)
        }
    }

    func testIgnoresSteadyLoudNoise() {
        // 持续大音量（如持续欢呼/风噪）不应被当作击球
        let n = Int(10.0 / hop)
        let rms = [Float](repeating: 0.3, count: n)
        let env = AudioAnalyzer.Envelope(rms: rms, hop: hop, duration: 10)
        XCTAssertTrue(AudioAnalyzer.detectImpacts(in: env).isEmpty)
    }

    func testIgnoresSlowSwell() {
        // 缓慢渐强的声音（欢呼起浪）没有快攻击，不应被检测
        let n = Int(10.0 / hop)
        var rms = [Float](repeating: 0.01, count: n)
        for i in 0..<n {
            let t = Double(i) * hop
            if t > 4 && t < 7 {
                rms[i] = 0.01 + Float((t - 4) / 3.0) * 0.4 // 3 秒渐强
            }
        }
        let env = AudioAnalyzer.Envelope(rms: rms, hop: hop, duration: 10)
        XCTAssertTrue(AudioAnalyzer.detectImpacts(in: env).isEmpty)
    }

    // MARK: 回合聚类

    func testClusterRallies() {
        // 两个回合 + 一个孤立噪声
        let impacts = [5.0, 6.1, 7.3, 8.2, 9.4,      // 回合 1：5 拍
                       15.0,                          // 孤立
                       20.0, 21.2, 22.1, 23.3, 24.2]  // 回合 2：5 拍
        let spans = AudioAnalyzer.clusterRallies(impacts: impacts)
        XCTAssertEqual(spans.count, 2)
        XCTAssertEqual(spans[0].hitTimes.count, 5)
        XCTAssertEqual(spans[1].hitTimes.count, 5)
        XCTAssertEqual(spans[0].coreStart, 5.0, accuracy: 0.001)
        XCTAssertEqual(spans[1].coreEnd, 24.2, accuracy: 0.001)
    }

    func testRejectsTooShortRallies() {
        // 只有 2 拍 / 核心时长不足 3 秒的都不算回合
        XCTAssertTrue(AudioAnalyzer.clusterRallies(impacts: [1.0, 2.0]).isEmpty)
        XCTAssertTrue(AudioAnalyzer.clusterRallies(impacts: [1.0, 2.0, 2.8]).isEmpty)
        XCTAssertEqual(AudioAnalyzer.clusterRallies(impacts: [1.0, 2.0, 4.5]).count, 1)
    }

    func testTrimsTrailingAndLeadingNoise() {
        // 回合尾部 2.8s 后的孤立噪声不应被并入回合
        let spans = AudioAnalyzer.clusterRallies(impacts: [5.0, 6.0, 7.0, 8.0, 10.8])
        XCTAssertEqual(spans.count, 1)
        XCTAssertEqual(spans[0].hitTimes.count, 4)
        XCTAssertEqual(spans[0].coreEnd, 8.0, accuracy: 0.001)
        // 回合头部前的孤立噪声同理
        let spans2 = AudioAnalyzer.clusterRallies(impacts: [2.0, 5.0, 6.0, 7.0, 8.0])
        XCTAssertEqual(spans2.count, 1)
        XCTAssertEqual(spans2[0].hitTimes.count, 4)
        XCTAssertEqual(spans2[0].coreStart, 5.0, accuracy: 0.001)
    }

    func testMakeRalliesPaddingAndNoOverlap() {
        let impacts = [5.0, 6.0, 7.0, 8.0, 13.0, 14.0, 15.0, 16.0]
        let spans = AudioAnalyzer.clusterRallies(impacts: impacts)
        XCTAssertEqual(spans.count, 2)
        let env = makeEnvelope(duration: 30, spikes: impacts)
        let rallies = AudioAnalyzer.makeRallies(spans: spans, videoDuration: 30, envelope: env)
        XCTAssertEqual(rallies[0].start, 3.5, accuracy: 0.001)  // 5 - 1.5
        XCTAssertEqual(rallies[1].end, 18.5, accuracy: 0.001)   // 16 + 2.5
        XCTAssertLessThanOrEqual(rallies[0].end, rallies[1].start, "剪辑区间不应重叠")
    }

    // MARK: 精彩度评分

    func testScoringRanksLongRalliesHigher() {
        var short = Rally(start: 0, end: 8, coreStart: 1, coreEnd: 5, hitCount: 4, hitTimes: [])
        var long = Rally(start: 20, end: 45, coreStart: 21, coreEnd: 40, hitCount: 18, hitTimes: [])
        short.motionScore = 0.02
        long.motionScore = 0.08
        long.cheerScore = 0.8
        let scored = HighlightScorer.score([short, long])
        let s = scored.first { $0.id == short.id }!
        let l = scored.first { $0.id == long.id }!
        XCTAssertGreaterThan(l.score, s.score)
        XCTAssertTrue(l.isHighlight)
        XCTAssertFalse(s.isHighlight)
    }

    func testHighlightFraction() {
        let rallies = (0..<10).map { i in
            Rally(start: Double(i * 20), end: Double(i * 20 + 10),
                  coreStart: Double(i * 20), coreEnd: Double(i * 20 + 8),
                  hitCount: 4 + i, hitTimes: [])
        }
        let scored = HighlightScorer.score(rallies)
        XCTAssertEqual(scored.filter(\.isHighlight).count, 3) // 30%
        // 精彩的一定是分数最高的
        let highlightMin = scored.filter(\.isHighlight).map(\.score).min()!
        let normalMax = scored.filter { !$0.isHighlight }.map(\.score).max()!
        XCTAssertGreaterThanOrEqual(highlightMin, normalMax)
    }

    func testEmptyInput() {
        XCTAssertTrue(HighlightScorer.score([]).isEmpty)
        XCTAssertTrue(AudioAnalyzer.clusterRallies(impacts: []).isEmpty)
        XCTAssertTrue(AudioAnalyzer.detectImpacts(in: AudioAnalyzer.Envelope(rms: [], hop: hop, duration: 0)).isEmpty)
    }

    // MARK: 时长限制

    func testMaxDurationIsTwoHours() {
        XCTAssertEqual(AppModel.maxDuration, 7200)
    }
}