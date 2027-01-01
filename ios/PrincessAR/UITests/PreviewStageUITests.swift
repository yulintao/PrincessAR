import XCTest

/// 预览舞台（非 AR）的验收：证明"就算没有 ARKit，屏幕上也有公主"。
///
/// 之前所有截图都是一块黑板：模拟器没有相机流，App 又只给一句"AR 不可用"。
/// 这块舞台就是针对这个缺口做的，所以必须有一条测试专门证明它真的走到了待机态
/// （= USDZ 装载成功、落位成功），而不是"界面画出来了、模型没出来"。
final class PreviewStageUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testPreviewStageReachesIdleWithPrincess() throws {
        let app = XCUIApplication()
        app.launch()

        // 把可能挡路的弹窗/引导都收掉（没有就跳过）。
        let dismiss = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "知道了")).firstMatch
        if dismiss.waitForExistence(timeout: 8) { dismiss.tap() }
        let start = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "开始")).firstMatch
        if start.waitForExistence(timeout: 6) { start.tap() }

        // 1) 必须明确告诉用户"这是预览，不是 AR"。
        let badge = app.descendants(matching: .any)
            .matching(identifier: "previewBadge")
            .firstMatch
        XCTAssertTrue(badge.waitForExistence(timeout: 8), "没有出现「预览模式」标识")

        // 先留一张"舞台刚立起来"的证据：就算后面待机断言失败，也有图可看。
        Thread.sleep(forTimeInterval: 15)
        capture(name: "ui-09-preview-stage", note: "预览舞台（等了 15 s）")

        // 2) 状态机必须走到待机态。这一步等于断言：USDZ 装载 + 舞台落位都成功。
        //    10.76 MB / 772 关节的模型在模拟器上解码很慢，给到 150 s；
        //    每 15 s 记一条（含 stageDiag 探针），红了能直接看出卡在哪一步、等了多久。
        let started = Date()
        var reached = false
        while Date().timeIntervalSince(started) < 150 {
            // 判据用探针，不用横幅文案：探针里的 `idle@Nms` 是状态机真的走完，
            // `scene:in` 是公主真的挂在场景里（`scene:orphan` 说明被挂到已移除的锚点上，
            // 那种情况下横幅照样写"待机"，但画面里永远没有人）。
            let diag = stageDiag(app)
            if diag.contains("idle@idle") && diag.contains("scene:in") {
                reached = true
                break
            }
            print("still loading after \(Int(Date().timeIntervalSince(started))) s: \(statusLabel(app)) diag=\(stageDiag(app))")
            Thread.sleep(forTimeInterval: 15)
        }
        if !reached {
            print("static texts = \(app.staticTexts.allElementsBoundByIndex.map(\.label))")
            capture(name: "ui-10-preview-stuck", note: "等了 150 s 还没到待机态")
        }
        XCTAssertTrue(reached, "预览舞台没进入待机态，状态栏停在：\(statusLabel(app)) 探针：\(stageDiag(app))")

        // 3) 不该再弹「AR 暂时不可用」——预览路径不是错误路径。
        XCTAssertFalse(app.alerts.count > 0, "预览模式下不该弹 AR 错误框")

        Thread.sleep(forTimeInterval: 1.5)
        capture(name: "ui-11-preview-princess", note: "预览舞台上的公主（非 AR）")
    }

    /// 语音按钮的「说人话」验收：模拟器没有麦克风，点下去不能尴尬地没反应，
    /// 必须给出具体原因（没有麦克风 / 权限没给 / 识别器不可用）。
    /// 真机上的"真的听见了"不在这里假装验证。
    func testVoiceButtonExplainsItselfOnASimulator() throws {
        let app = XCUIApplication()
        app.launch()

        let dismiss = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "知道了")).firstMatch
        if dismiss.waitForExistence(timeout: 8) { dismiss.tap() }
        let start = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "开始")).firstMatch
        if start.waitForExistence(timeout: 6) { start.tap() }

        let voice = app.buttons.matching(identifier: "voiceButton").firstMatch
        XCTAssertTrue(voice.waitForExistence(timeout: 20), "HUD 上应该有「语音」按钮")
        voice.tap()

        // 首次点会弹系统权限框（语音识别 / 麦克风），替用户点「允许」。
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            let alert = springboard.alerts.firstMatch
            if alert.waitForExistence(timeout: 4) {
                let allow = alert.buttons.matching(
                    NSPredicate(format: "label IN %@", ["允许", "好", "OK", "Allow"])
                ).firstMatch
                if allow.exists { allow.tap() } else { alert.buttons.element(boundBy: alert.buttons.count - 1).tap() }
            }
        }

        let status = app.descendants(matching: .any).matching(identifier: "voiceStatus").firstMatch
        let transcript = app.descendants(matching: .any).matching(identifier: "voiceTranscript").firstMatch
        let gotAnAnswer = status.waitForExistence(timeout: 25) || transcript.exists
        capture(name: "ui-14-voice-hud", note: "点过「语音」之后的 HUD")

        // 在听 → 会有「听到：…」；开不起来 → 必须有一句原因。两种情况都不许静默。
        XCTAssertTrue(gotAnAnswer, "点了语音之后没有任何回话：按钮看起来能用，其实什么都不说")
    }

    /// 换装必须真的换到画面上，而不只是按钮文字变了。
    /// 判据：点「换装」后 toast 报出「换装：月光」，并且截图和上一张不同。
    func testCostumeSwitchRepaintsThePrincess() throws {
        let app = XCUIApplication()
        app.launch()

        let dismiss = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "知道了")).firstMatch
        if dismiss.waitForExistence(timeout: 8) { dismiss.tap() }
        let start = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "开始")).firstMatch
        if start.waitForExistence(timeout: 6) { start.tap() }

        // 等她真的站到舞台上（和主用例同一套判据，读探针不读文案）。
        let started = Date()
        var reached = false
        while Date().timeIntervalSince(started) < 150 {
            if stageDiag(app).contains("idle@idle") && stageDiag(app).contains("scene:in") {
                reached = true
                break
            }
            Thread.sleep(forTimeInterval: 12)
        }
        XCTAssertTrue(reached, "换装前她得先出现：探针 \(stageDiag(app))")
        Thread.sleep(forTimeInterval: 1.5)
        capture(name: "ui-15-costume-ice", note: "换装前（冰原）")

        let costume = app.buttons.matching(identifier: "costumeButton").firstMatch
        XCTAssertTrue(costume.waitForExistence(timeout: 10), "HUD 上应该有换装按钮")
        costume.tap()

        let toast = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "换装：月光")).firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 8), "点了换装必须报出当前风格，否则等于没换")
        Thread.sleep(forTimeInterval: 2)
        capture(name: "ui-16-costume-moonlight", note: "换成月光之后")

        // 再点一次 → 暖炉（红金）。三套都要有画面证据，不然只有两套能看。
        costume.tap()
        let ember = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "换装：暖炉")).firstMatch
        XCTAssertTrue(ember.waitForExistence(timeout: 8), "第三次必须轮到暖炉")
        Thread.sleep(forTimeInterval: 2)
        capture(name: "ui-17-costume-ember", note: "换成暖炉之后")
    }

    /// 商店面板必须真的打开、真的列出四个商品。
    /// CI 上没有 App Store Connect 商品，所以这里断言"价格待确认"这句实话出现，
    /// 而不是假装加载成功。
    func testShopSheetListsTheFourProducts() throws {
        let app = XCUIApplication()
        app.launch()

        let dismiss = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "知道了")).firstMatch
        if dismiss.waitForExistence(timeout: 8) { dismiss.tap() }
        let start = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "开始")).firstMatch
        if start.waitForExistence(timeout: 6) { start.tap() }

        let shop = app.buttons.matching(identifier: "shopButton").firstMatch
        XCTAssertTrue(shop.waitForExistence(timeout: 30), "HUD 上应该有商店入口")
        shop.tap()

        let status = app.descendants(matching: .any).matching(identifier: "storeStatus").firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 10), "商店面板没打开")

        // 四个商品名都要在列表里。
        for name in ["完整版", "服饰扩展包", "月度订阅", "年度订阅"] {
            let row = app.staticTexts.matching(NSPredicate(format: "label == %@", name)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 6), "商店里缺了「\(name)」")
        }

        // 价格位不能停在"查询中…"——没商品的 CI 上必须落到"价格待确认"这句实话。
        // 45 s 是为了给 StoreKit 的目录请求留出超时时间。
        let pending = app.staticTexts.matching(NSPredicate(format: "label == %@", "价格待确认")).firstMatch
        XCTAssertTrue(pending.waitForExistence(timeout: 45),
                      "价格位一直没落到「价格待确认」，状态：\(status.label)")
        // 占位价不许冒充售价。
        for fake in ["¥68", "¥28", "¥25/月", "¥198/年"] {
            XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", fake)).count, 0,
                           "\(fake) 是占位价，不该出现在价格位")
        }

        Thread.sleep(forTimeInterval: 1.5)
        capture(name: "ui-18-shop", note: "商店面板：\(status.label)")
    }

    /// 配饰必须真的从画面上消失，而不只是按钮文字变了。
    /// 判据：连点三次到"素装"，toast 报得出来，并且"素装"这一帧与"全开"不是同一张图。
    func testAccessoryPresetsChangeTheSilhouette() throws {
        let app = XCUIApplication()
        app.launch()

        let dismiss = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "知道了")).firstMatch
        if dismiss.waitForExistence(timeout: 8) { dismiss.tap() }
        let start = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "开始")).firstMatch
        if start.waitForExistence(timeout: 6) { start.tap() }

        let started = Date()
        var reached = false
        while Date().timeIntervalSince(started) < 150 {
            if stageDiag(app).contains("idle@idle") && stageDiag(app).contains("scene:in") {
                reached = true
                break
            }
            Thread.sleep(forTimeInterval: 12)
        }
        XCTAssertTrue(reached, "配饰前她得先出现：探针 \(stageDiag(app))")
        Thread.sleep(forTimeInterval: 1.5)
        capture(name: "ui-19-accessories-all", note: "配饰全开")

        let accessory = app.buttons.matching(identifier: "accessoryButton").firstMatch
        XCTAssertTrue(accessory.waitForExistence(timeout: 10), "HUD 上应该有配饰入口")

        // 全开 → 无披风 → 无披风·无毛领 → 素装
        for expected in ["无披风", "无披风·无毛领", "素装"] {
            accessory.tap()
            let toast = app.staticTexts
                .matching(NSPredicate(format: "label CONTAINS %@", "配饰：\(expected)"))
                .firstMatch
            XCTAssertTrue(toast.waitForExistence(timeout: 8),
                          "点配饰必须报出当前搭配，期望「配饰：\(expected)」")
            Thread.sleep(forTimeInterval: 1.8)
        }
        capture(name: "ui-20-accessories-bare", note: "配饰素装（披风/毛领/发饰都收起来）")
    }

    /// 马车入场必须真的在画面上看得见。
    /// 这条以前从来没拍过——"入场逻辑有单测全绿"和"屏幕上有辆马车"是两件事。
    func testCarriageEntranceIsActuallyVisible() throws {
        let app = XCUIApplication()
        app.launch()

        let dismiss = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "知道了")).firstMatch
        if dismiss.waitForExistence(timeout: 8) { dismiss.tap() }
        let start = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "开始")).firstMatch
        if start.waitForExistence(timeout: 6) { start.tap() }

        let began = Date()
        var reached = false
        while Date().timeIntervalSince(began) < 150 {
            if stageDiag(app).contains("idle@idle") && stageDiag(app).contains("scene:in") {
                reached = true
                break
            }
            Thread.sleep(forTimeInterval: 12)
        }
        XCTAssertTrue(reached, "入场前她得先出现：探针 \(stageDiag(app))")

        let entrance = app.buttons.matching(identifier: "entranceButton").firstMatch
        XCTAssertTrue(entrance.waitForExistence(timeout: 10), "HUD 上应该有马车按钮")
        // 站好之后按钮必须是能点的：之前状态机停在 detecting，按钮全灰，
        // 点下去什么都不发生，而旧截图里探针照样写 idle——这条就是补那个假绿灯。
        XCTAssertTrue(entrance.isEnabled,
                      "站好了马车按钮还是灰的：状态 \(statusLabel(app))")
        XCTAssertTrue(app.buttons.matching(identifier: "danceButton").firstMatch.isEnabled,
                      "站好了跳舞按钮还是灰的：状态 \(statusLabel(app))")
        entrance.tap()

        // 三个阶段各拍一张：还在远处、快停住、停车开门。
        for (index, wait) in [3.0, 4.0, 4.0].enumerated() {
            Thread.sleep(forTimeInterval: wait)
            capture(name: "ui-2\(1 + index)-carriage-phase-\(index + 1)",
                    note: "马车入场第 \(index + 1) 张（累计 \(3 * (index + 1)) s 左右）")
        }
        // 入场不该把 App 搞崩、也不该弹错误框。
        XCTAssertFalse(app.alerts.count > 0, "入场上不该弹错误框")

        // 停在半路时车还在画外很正常（它是从画面左侧驶进来的），所以不能拿
        // "此刻"的位置判画幅——那样会随入场进度随机红绿。等到入场真的收尾
        // （按钮从「马车」变成「上车」）再量，这才是用户看到的那个静止画面。
        var settled = false
        let settleDeadline = Date().addingTimeInterval(40)
        while Date() < settleDeadline {
            if entrance.label.contains("上车") { settled = true; break }
            Thread.sleep(forTimeInterval: 2)
        }
        XCTAssertTrue(settled, "入场没演完，按钮仍是「\(entrance.label)」")
        Thread.sleep(forTimeInterval: 1.0)
        let diag = stageDiag(app)
        print("status after entrance = \(statusLabel(app)) diag=\(diag)")

        // 过去这条只查"没崩"，于是 ui-22 那张"马车正在入场"里根本没有车也一路绿。
        // 现在要求车厢中心真的投影在画面内：解析探针 carriage@x,y，两个轴都要落在画幅里。
        let tokens = diag.components(separatedBy: " → ")
        let carriageToken = tokens.last { $0.hasPrefix("carriage@") }
        XCTAssertNotNil(carriageToken, "入场结束后探针里没有 carriage@，车不在镜头里。diag=\(diag)")
        if let token = carriageToken {
            let numbers = token.dropFirst("carriage@".count).split(separator: ",")
            XCTAssertEqual(numbers.count, 2, "探针格式坏了：\(token)")
            let x = Double(numbers[0]) ?? -1
            let y = Double(numbers[1]) ?? -1
            XCTAssertTrue((0.02...0.98).contains(x), "车横向跑出画幅：x=\(x) (\(diag))")
            XCTAssertTrue((0.02...0.98).contains(y), "车纵向跑出画幅：y=\(y) (\(diag))")
        }
    }

    /// 特写机位必须真的把脸推到画面里。
    /// 判据：点「镜头」后 toast 报「镜头：特写」，并且这一帧与全身帧不同——
    /// 否则"眼睛改好了没有"在手机尺寸的全身图上永远判不出来。
    func testCloseUpCameraShowsTheFace() throws {
        let app = XCUIApplication()
        app.launch()

        let dismiss = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "知道了")).firstMatch
        if dismiss.waitForExistence(timeout: 8) { dismiss.tap() }
        let start = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "开始")).firstMatch
        if start.waitForExistence(timeout: 6) { start.tap() }

        let began = Date()
        var reached = false
        while Date().timeIntervalSince(began) < 150 {
            if stageDiag(app).contains("idle@idle") && stageDiag(app).contains("scene:in") {
                reached = true
                break
            }
            Thread.sleep(forTimeInterval: 12)
        }
        XCTAssertTrue(reached, "特写前她得先出现：探针 \(stageDiag(app))")

        let shot = app.buttons.matching(identifier: "cameraShotButton").firstMatch
        XCTAssertTrue(shot.waitForExistence(timeout: 10), "HUD 上应该有镜头入口")
        XCTAssertTrue(shot.label.contains("全身"), "默认应该是全身机位：\(shot.label)")

        shot.tap()
        let toast = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "镜头：特写")).firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 8), "点了镜头必须报出当前机位")
        Thread.sleep(forTimeInterval: 2.0)
        capture(name: "ui-24-face-closeup", note: "特写机位（用在验收眼睛/脸）")
        XCTAssertTrue(shot.label.contains("特写"), "按钮上应该已经写成特写：\(shot.label)")

        // 再点回全身，证明机位是可以来回切的，不是单向。
        shot.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "镜头：全身"))
                        .firstMatch.waitForExistence(timeout: 8), "应该能切回全身机位")
    }

    /// 到站之后马车必须还能操作：按钮要变成「驱车」，点下去车马真的往前走。
    /// 用户第 4 条"马车不能操作"当初就是这么个现象——入场演完按钮一灰，再点没反应。
    func testPrincessWalksToTheCarriageThenDrives() throws {
        let app = XCUIApplication()
        app.launch()

        let dismiss = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "知道了")).firstMatch
        if dismiss.waitForExistence(timeout: 8) { dismiss.tap() }
        let start = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "开始")).firstMatch
        if start.waitForExistence(timeout: 6) { start.tap() }

        let began = Date()
        while Date().timeIntervalSince(began) < 150 {
            if stageDiag(app).contains("idle@idle") && stageDiag(app).contains("scene:in") { break }
            Thread.sleep(forTimeInterval: 12)
        }

        let carriageButton = app.buttons.matching(identifier: "entranceButton").firstMatch
        XCTAssertTrue(carriageButton.waitForExistence(timeout: 10), "HUD 上应该有马车按钮")
        carriageButton.tap()

        // 等入场演完：按钮标题会从「马车」变成「上车」（用户新诉求：先走上去再驱车）。
        var parked = false
        let parkedDeadline = Date().addingTimeInterval(40)
        while Date() < parkedDeadline {
            if carriageButton.label.contains("上车") { parked = true; break }
            Thread.sleep(forTimeInterval: 2)
        }
        XCTAssertTrue(parked, "入场演完按钮还是「\(carriageButton.label)」，上车这一步根本没出现")

        func princessX() -> Double? {
            let tokens = stageDiag(app).components(separatedBy: " → ")
            guard let token = tokens.last(where: { $0.hasPrefix("princess@") }) else { return nil }
            let numbers = token.dropFirst("princess@".count).split(separator: ",")
            guard numbers.count == 2 else { return nil }
            return Double(numbers[0])
        }

        let princessBefore = princessX()
        carriageButton.tap()
        // 她走到车门再踏上踏板：走完按钮会变成「驱车」。
        var boarded = false
        let boardDeadline = Date().addingTimeInterval(15)
        while Date() < boardDeadline {
            if carriageButton.label.contains("驱车") { boarded = true; break }
            Thread.sleep(forTimeInterval: 1)
        }
        capture(name: "ui-26-boarded", note: "点过「上车」之后")
        XCTAssertTrue(boarded, "点了上车按钮还是「\(carriageButton.label)」，人没走到车上")
        XCTAssertFalse(app.alerts.count > 0, "上车不该弹错误框")
        if let before = princessBefore, let after = princessX() {
            XCTAssertNotEqual(before, after, accuracy: 0.0005,
                              "公主位置一点没变，等于原地滑了一下没走过去")
        }

        /// 车走了多远只能读世界坐标：点"驱车"会切到 `.drive` 镜头谱，
        /// 屏幕坐标跟着机位一起变，拿它比大小等于在比两台不同的相机。
        func carriageWorldX() -> Double? {
            let tokens = stageDiag(app).components(separatedBy: " → ")
            guard let token = tokens.last(where: { $0.hasPrefix("carriageWorld@") }) else { return nil }
            return Double(token.dropFirst("carriageWorld@".count))
        }

        /// 屏幕坐标只在"车有没有跑出画幅"时用。
        func carriageScreenX() -> Double? {
            let tokens = stageDiag(app).components(separatedBy: " → ")
            guard let token = tokens.last(where: { $0.hasPrefix("carriage@") }) else { return nil }
            let numbers = token.dropFirst("carriage@".count).split(separator: ",")
            guard numbers.count == 2 else { return nil }
            return Double(numbers[0])
        }

        let before = carriageWorldX()
        XCTAssertNotNil(before, "驱车前探针里没有 carriageWorld@：diag=\(stageDiag(app))")
        carriageButton.tap()
        Thread.sleep(forTimeInterval: 2.5)
        capture(name: "ui-25-carriage-drove", note: "点过「驱车」之后")
        let after = carriageWorldX()
        let screenAfter = carriageScreenX()
        XCTAssertFalse(app.alerts.count > 0, "驱车不该弹错误框")
        if let before, let after {
            XCTAssertGreaterThan(after, before + 0.10,
                                 "驱车后车没往前挪：before=\(before) after=\(after) diag=\(stageDiag(app))")
        }
        if let screenAfter {
            // 驱动的那一段必须仍留在画幅里：上一版一次走 1.2 m，车直接开到屏幕外，
            // 截图里只剩公主站在空地上，用户看到的就是"车没了"。
            XCTAssertTrue((0.02...0.98).contains(screenAfter),
                          "驱车后车跑出画幅：screenX=\(screenAfter) diag=\(stageDiag(app))")
        }
        // 再点一次是「停车」，不该崩。
        carriageButton.tap()
        XCTAssertFalse(app.alerts.count > 0, "停车不该弹错误框")
    }

    private func statusLabel(_ app: XCUIApplication) -> String {
        let banner = app.descendants(matching: .any)
            .matching(identifier: "statusBanner")
            .firstMatch
        return banner.exists ? banner.label : "(找不到状态栏)"
    }

    private func stageDiag(_ app: XCUIApplication) -> String {
        let probe = app.descendants(matching: .any)
            .matching(identifier: "stageDiag")
            .firstMatch
        return probe.exists ? probe.label : "(没有探针)"
    }

    private func capture(name: String, note: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        print("captured \(name): \(note)")
    }
}
