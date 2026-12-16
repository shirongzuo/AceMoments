# AceMoments

一款在 iPhone 上本地运行的网球视频处理 App：导入最长 2 小时的比赛/训练视频，自动找出每一个击球回合，挑出最精彩的回合，并支持预览和保存。

所有分析都在设备上完成，不上传视频。

| 回合列表 | 收藏库 |
| --- | --- |
| ![回合列表](docs/screenshots/results.png) | ![收藏库](docs/screenshots/library.png) |

## 功能

- **导入视频**：从系统相册选择不超过 2 小时的视频（`PhotosPicker`）。对相册原视频优先用 `PHAsset` 直接取原始文件，大视频无需等待系统转码导出。
- **自动识别回合**：从音频中检测击球瞬态并聚类成一个个回合，附带每拍的击球次数、回合时长、画面强度和观众欢呼四项指标。
- **精彩度评分**：综合评分后自动选出前 30%（至少 1 个、最多 30 个）作为精彩回合，可在「全部回合 / 精彩回合」之间切换筛选。
- **预览**：点开任意回合，在原视频中循环播放该区间，并以进度条展示四项评分依据。
- **保存**：单个回合可「保存到相册」或「仅加入收藏库」；也可一键「保存全部精彩」批量导出。片段以 MP4 导出，收藏库中可回放与分享。

## 工作原理

1. **音频包络**：用 `AVAssetReader` 流式解码音轨（16 kHz 单声道 Float32），计算 10 ms 粒度的 RMS 包络。2 小时视频只占约 3 MB 内存。带多条音轨的视频优先选择 AAC / ALAC / PCM 等常规音轨。
2. **击球瞬态检测**：寻找短促的高瞬态尖峰——显著高于局部背景、快速起音、快速回落，并合并 120 ms 内的重复触发。
3. **回合聚类**：相邻击球间隔不超过 4 秒的归为一组；修剪首尾节奏明显偏离的离群点（如捡球、脚步噪声）；至少 3 拍且核心时长 3–90 秒才构成一个回合。每个回合向前后各留缓冲用于剪辑，且相邻回合的剪辑区间不重叠。
4. **精彩度评分**（0–100）：
   - 相持拍数 35%（20 拍封顶）
   - 回合时长 20%（30 秒封顶）
   - 画面强度 25%（均匀采样 6–24 帧计算灰度差分，同时用差分最大的一帧作为缩略图）
   - 观众欢呼 20%（回合结束后 0.3–2.8 秒的响度相对全片中位数）
5. **导出**：`AVAssetExportSession` 优先无损 passthrough，失败时退回高质量重编码，输出 MP4。

## 环境要求

- iOS 17.0 及以上
- Xcode 26 及以上（开发时使用 Xcode 27.2 验证）

## 运行

用 Xcode 打开 `AceMoments.xcodeproj`，选择任意 iPhone 模拟器或真机，⌘R 运行。

首次导入时需要允许访问相册（用于读取所选视频原文件），首次保存到相册时需要允许添加照片。

## 测试

```bash
xcodebuild -project AceMoments.xcodeproj -scheme AceMoments \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath build/DerivedData test
```

- **单元测试** `AceMomentsTests/DetectionTests.swift`（11 个）：瞬态检测、回合聚类、首尾噪声修剪、缓冲与不重叠、时长上限 2 小时、评分与精彩比例等。
- **UI 端到端测试** `AceMomentsUITests/AceMomentsUITests.swift`（1 个）：导入 → 分析 → 筛选 → 预览 → 保存到相册 → 收藏库。
  该测试需要一个真实的示例视频放在模拟器相册中：31 分 49 秒、1080p HEVC、带 AAC + 空间音频双音轨（仓库未包含该 2.2 GB 视频，需自行导入相册；如视频不同，请相应调整测试里的时长标签与期望回合数）。

## 项目结构

```
AceMoments/
├── AceMoments/
│   ├── AceMomentsApp.swift        # App 入口与根视图
│   ├── AppModel.swift             # 全局状态与流程编排（导入、分析、保存）
│   ├── Models.swift               # 数据模型（Rally、TennisProject、SavedClip 等）
│   ├── Services/
│   │   ├── AudioAnalyzer.swift    # 音频包络、击球检测、回合聚类
│   │   ├── MotionAnalyzer.swift   # 画面运动强度与缩略图采样
│   │   ├── HighlightScorer.swift  # 精彩度评分与精彩回合挑选
│   │   ├── ClipExporter.swift     # 片段裁剪导出
│   │   └── Store.swift            # 沙盒文件与相册存储
│   └── Views/                     # 首页、结果列表、预览、收藏库等界面
├── AceMomentsTests/               # 单元测试
└── AceMomentsUITests/             # UI 端到端测试
```

## 已知限制

- 回合识别依赖击球声，没有音轨的视频会提示无法分析；环境过于嘈杂或击球声不清晰时可能漏检。
- 网球为估算值（基于击球瞬态数量），不是逐帧视觉计数。
- 保存的片段为原视频对应区间，不包含额外转场或字幕。

## 许可证

本项目基于 [MIT License](LICENSE) 开源。
