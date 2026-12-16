import Foundation
import CoreMedia

// MARK: - 回合

/// 一个被识别出的击球回合
struct Rally: Identifiable, Codable, Hashable {
    let id: UUID
    /// 剪辑起点（秒，含前导缓冲）
    var start: Double
    /// 剪辑终点（秒，含收尾缓冲）
    var end: Double
    /// 第一拍时间
    var coreStart: Double
    /// 最后一拍时间
    var coreEnd: Double
    /// 检测到的击球次数
    var hitCount: Int
    /// 每次击球的时间点
    var hitTimes: [Double]
    /// 画面运动强度（原始值，评分时归一化）
    var motionScore: Double
    /// 回合结束后观众欢呼强度 0...1
    var cheerScore: Double
    /// 综合精彩度 0...1
    var score: Double
    /// 是否被选为精彩回合
    var isHighlight: Bool
    /// 缩略图文件名
    var thumbnailName: String?

    var clipDuration: Double { end - start }
    var rallyDuration: Double { coreEnd - coreStart }

    init(id: UUID = UUID(), start: Double, end: Double, coreStart: Double, coreEnd: Double,
         hitCount: Int, hitTimes: [Double], motionScore: Double = 0, cheerScore: Double = 0,
         score: Double = 0, isHighlight: Bool = false, thumbnailName: String? = nil) {
        self.id = id
        self.start = start
        self.end = end
        self.coreStart = coreStart
        self.coreEnd = coreEnd
        self.hitCount = hitCount
        self.hitTimes = hitTimes
        self.motionScore = motionScore
        self.cheerScore = cheerScore
        self.score = score
        self.isHighlight = isHighlight
        self.thumbnailName = thumbnailName
    }
}

// MARK: - 项目

/// 一次导入 + 分析的完整项目
struct TennisProject: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var createdAt: Date
    /// Imports 目录下的视频文件名
    var videoFileName: String
    var duration: Double
    var rallies: [Rally]

    var highlightCount: Int { rallies.filter(\.isHighlight).count }
    var highlightRallies: [Rally] {
        rallies.filter(\.isHighlight).sorted { $0.score > $1.score }
    }

    init(id: UUID = UUID(), name: String, createdAt: Date = Date(),
         videoFileName: String, duration: Double, rallies: [Rally] = []) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.videoFileName = videoFileName
        self.duration = duration
        self.rallies = rallies
    }
}

// MARK: - 已保存的片段

struct SavedClip: Identifiable, Codable {
    let id: UUID
    var title: String
    var createdAt: Date
    /// Clips 目录下的文件名
    var fileName: String
    var duration: Double
    var thumbnailName: String?
    var score: Double
    var isHighlight: Bool
    var savedToPhotos: Bool
    /// 来源回合（用于标记已保存状态）
    var sourceRallyID: UUID?

    init(id: UUID = UUID(), title: String, createdAt: Date = Date(), fileName: String,
         duration: Double, thumbnailName: String? = nil, score: Double,
         isHighlight: Bool, savedToPhotos: Bool = false, sourceRallyID: UUID? = nil) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.fileName = fileName
        self.duration = duration
        self.thumbnailName = thumbnailName
        self.score = score
        self.isHighlight = isHighlight
        self.savedToPhotos = savedToPhotos
        self.sourceRallyID = sourceRallyID
    }
}

// MARK: - 分析阶段

enum AnalysisStage: Equatable {
    case importing
    case readingAudio(Double)
    case detectingRallies
    case analyzingMotion(done: Int, total: Int)
    case scoring
    case finishing

    var title: String {
        switch self {
        case .importing: return "正在导入视频"
        case .readingAudio: return "正在分析音频"
        case .detectingRallies: return "正在识别击球回合"
        case .analyzingMotion: return "正在评估画面精彩度"
        case .scoring: return "正在挑选精彩回合"
        case .finishing: return "即将完成"
        }
    }

    var detail: String {
        switch self {
        case .importing: return "把视频拷贝到 AceMoments，大文件可能需要一点时间"
        case .readingAudio: return "提取声音能量，寻找每一次击球的“啪”声"
        case .detectingRallies: return "按击球节奏把连续对拉聚成回合"
        case .analyzingMotion: return "逐回合采样画面，计算移动与对抗强度"
        case .scoring: return "综合拍数、时长、运动强度与欢呼声打分"
        case .finishing: return "生成缩略图并保存结果"
        }
    }

    /// 0...1 总进度
    var progress: Double {
        switch self {
        case .importing: return 0.02
        case .readingAudio(let p): return 0.05 + p * 0.45
        case .detectingRallies: return 0.52
        case .analyzingMotion(let done, let total):
            return 0.55 + (total > 0 ? Double(done) / Double(total) : 0) * 0.4
        case .scoring: return 0.96
        case .finishing: return 0.99
        }
    }
}

// MARK: - 工具

enum TimeFormat {
    /// 秒 → mm:ss
    static func short(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// 秒 → h:mm:ss
    static func long(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded()))
        if s >= 3600 {
            return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
        }
        return short(seconds)
    }

    static func range(_ start: Double, _ end: Double) -> String {
        "\(short(start)) – \(short(end))"
    }
}