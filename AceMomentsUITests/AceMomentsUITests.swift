import XCTest

/// 端到端 UI 流程（示例视频 sample1.MOV，31 分 49 秒，1080p HEVC）：
/// 导入相册视频 → 自动分析 → 回合列表 → 筛选 → 预览 → 保存到相册 → 收藏库
final class AceMomentsUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// iOS 26 liquid glass 控件常被误判 not hittable，统一用坐标点击
    private func tapCenter(_ element: XCUIElement, timeout: TimeInterval = 10) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "元素应存在：\(element)")
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// 系统照片访问权限弹窗的“允许”按钮文案（模拟器语言为英文，真机中文）
    private static let allowLabels = ["Allow Full Access", "允许完全访问", "Allow", "允许", "允许访问"]

    /// 出现照片读取权限弹窗时点“允许完全访问”（绝不点 Don't Allow / 不允许）
    private func allowPhotoAccessIfPrompted(_ app: XCUIApplication, timeout: TimeInterval = 20) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allowed = NSPredicate(format: "label IN %@", Self.allowLabels)
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            for host in [springboard, app] {
                let button = host.buttons.matching(allowed).firstMatch
                if button.exists {
                    button.tap()
                    return
                }
            }
            usleep(400_000)
        }
    }

    func testImportAnalyzePreviewAndSave() throws {
        let app = XCUIApplication()
        app.launch()

        // 系统相册权限弹窗（保存到相册 / 读取所选视频）
        addUIInterruptionMonitor(withDescription: "照片权限") { alert in
            for title in Self.allowLabels + ["好", "OK"] {
                let button = alert.buttons[title]
                if button.exists {
                    button.tap()
                    return true
                }
            }
            return false
        }

        // 1. 导入
        let importLabel = app.staticTexts["导入网球视频"]
        XCTAssertTrue(importLabel.waitForExistence(timeout: 10))
        importLabel.tap()

        // 2. 在系统选择器里点 sample1.MOV（PHPicker 网格元素为 PXGGridLayout-Info，标签形如
        //    "Video, thirty-one minutes, forty-nine seconds, 11 November, 18:29"；
        //    选择器按 newest 排序，此前保存的片段会排在前面，故按时长定位示例视频；
        //    缩略图层级判定为 not hittable，用坐标点击）
        let gridItem = app.images.matching(NSPredicate(format: "identifier == 'PXGGridLayout-Info'")).firstMatch
        XCTAssertTrue(gridItem.waitForExistence(timeout: 30), "相册选择器应出现视频")
        let pickerItem = app.images.matching(NSPredicate(
            format: "identifier == 'PXGGridLayout-Info' AND label CONTAINS 'thirty-one minutes' AND label CONTAINS 'forty-nine seconds'")).firstMatch
        XCTAssertTrue(pickerItem.waitForExistence(timeout: 10), "相册选择器应出现 31 分 49 秒的 sample1.MOV")
        pickerItem.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        // 读取相册权限弹窗：App 优先用 PHAsset 取原视频，需要照片读取权限
        // （弹窗可能属于 SpringBoard，也可能属于 App 进程）
        allowPhotoAccessIfPrompted(app)

        // 3. 等待分析完成，进入回合列表（sample1.MOV 的常规 AAC 音轨应识别出 24 个回合，其中 8 个精彩回合）
        XCTAssertTrue(app.staticTexts["回合 1"].waitForExistence(timeout: 300),
                      "分析完成后应显示回合列表")
        XCTAssertTrue(app.buttons["取消分析"].waitForNonExistence(timeout: 60), "分析结束后进度页应关闭")
        XCTAssertTrue(app.staticTexts["击球回合"].exists)
        XCTAssertTrue(app.staticTexts["精彩回合"].exists)
        XCTAssertTrue(app.staticTexts["24"].exists, "sample1.MOV 应识别出 24 个回合")
        XCTAssertTrue(app.staticTexts["8"].exists, "应选出 8 个精彩回合")

        // 4. 精彩筛选：只剩 8 行精彩回合
        let highlightChip = app.buttons["精彩回合 (8)"]
        tapCenter(highlightChip)
        XCTAssertTrue(app.staticTexts["回合 1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["回合 9"].waitForNonExistence(timeout: 5),
                      "筛选后应只剩 8 个精彩回合")
        XCTAssertTrue(highlightChip.isSelected, "精彩筛选应处于选中态")
        let allChip = app.buttons["全部回合 (24)"]
        tapCenter(allChip)
        XCTAssertFalse(highlightChip.isSelected, "切回全部后精彩筛选应取消选中")

        // 5. 打开第一个回合预览并保存到相册
        app.staticTexts["回合 1"].tap()
        let saveButton = app.buttons["保存到相册"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 10))
        tapCenter(saveButton)

        // 权限弹窗由 interruption monitor 处理；随后应出现保存成功提示
        let okButton = app.alerts.buttons["好"]
        XCTAssertTrue(okButton.waitForExistence(timeout: 60), "应出现保存结果提示")
        okButton.tap()

        // 6. 关闭预览（弹窗不应把预览 sheet 挤掉），收藏库应出现该片段
        let doneButton = app.buttons["完成"]
        XCTAssertTrue(doneButton.waitForExistence(timeout: 10), "保存提示关闭后预览页应仍有关闭按钮")
        tapCenter(doneButton)
        tapCenter(app.tabBars.buttons["收藏库"])
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 15),
                      "收藏库应显示已保存的片段")
    }
}
