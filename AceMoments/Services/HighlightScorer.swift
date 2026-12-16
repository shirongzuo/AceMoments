import Foundation

/// 精彩度评分（纯函数，可单测）
///
/// 综合四个维度：
/// - 拍数（多拍相持更精彩）        权重 0.35
/// - 回合时长                      权重 0.20
/// - 画面运动强度（跑动/对抗）      权重 0.25
/// - 结束后的观众欢呼              权重 0.20
/// 取综合分最高的前 30%（至少 1 个）标记为精彩回合。
enum HighlightScorer {

    static let highlightFraction = 0.3
    static let maxHighlights = 30

    static func score(_ rallies: [Rally]) -> [Rally] {
        guard !rallies.isEmpty else { return [] }

        // 运动强度在全部回合间做 min-max 归一化
        let motions = rallies.map(\.motionScore)
        let minMotion = motions.min() ?? 0
        let maxMotion = motions.max() ?? 0
        let motionRange = maxMotion - minMotion

        var scored = rallies.map { rally -> Rally in
            var r = rally
            let hitsN = min(1, Double(r.hitCount) / 20.0)
            let durationN = min(1, r.rallyDuration / 30.0)
            let motionN = motionRange > 0.0001 ? (r.motionScore - minMotion) / motionRange : 0.5
            let cheerN = min(1, max(0, r.cheerScore))
            r.score = 0.35 * hitsN + 0.20 * durationN + 0.25 * motionN + 0.20 * cheerN
            r.isHighlight = false
            return r
        }

        let count = min(maxHighlights, max(1, Int((Double(scored.count) * highlightFraction).rounded(.up))))
        let topIDs = scored.sorted { $0.score > $1.score }.prefix(count).map(\.id)
        let topSet = Set(topIDs)
        for i in scored.indices where topSet.contains(scored[i].id) {
            scored[i].isHighlight = true
        }
        return scored
    }
}