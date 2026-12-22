import XCTest

/// Полный путь зрителя на живом сервере: каталог → тайтл → серия играет → экран погашен.
final class AnimeFlowTests: XCTestCase {

    func testEpisodePlaysWithScreenDimmed() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        app.tabBars.buttons["Аниме"].tap()
        app.buttons["Популярное"].tap()
        let card = app.scrollViews.buttons["Тетрадь смерти"]
        XCTAssertTrue(card.waitForExistence(timeout: 40), "каталог не загрузился")
        shoot("1-catalogue")
        card.tap()

        let episode = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Серия 1'")).firstMatch
        XCTAssertTrue(episode.waitForExistence(timeout: 40), "серии не загрузились")
        shoot("2-details")
        episode.tap()

        // Позиция вида «0:07» появляется и растёт, только если видео действительно идёт.
        let moving = app.staticTexts.matching(NSPredicate(format: "label MATCHES '0:[3-5][0-9]'")).firstMatch
        XCTAssertTrue(moving.waitForExistence(timeout: 120), "видео не пошло")
        shoot("3-playing")
        // Одного растущего времени мало: оно идёт и при чёрной картинке.
        var bright = false
        for _ in 0..<15 where !bright {
            bright = try pictureIsVisible()
            if !bright { sleep(2) }
        }
        shoot("3b-picture")
        XCTAssertTrue(bright, "время идёт, но картинки нет")

        app.buttons["Погасить экран"].tap()
        sleep(2)
        shoot("4-dimmed")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        XCTAssertTrue(app.buttons["Погасить экран"].waitForExistence(timeout: 5), "экран не вернулся")
    }

    /// AniLibria идёт с другого сервера и по HLS, а не файлом, как AnimeVost.
    func testAniLibriaPlays() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        app.tabBars.buttons["Аниме"].tap()
        app.buttons["Популярное"].tap()
        let card = app.scrollViews.buttons["Тетрадь смерти"]
        XCTAssertTrue(card.waitForExistence(timeout: 40), "каталог не загрузился")
        card.tap()

        let picker = app.buttons["dub"]
        XCTAssertTrue(picker.waitForExistence(timeout: 40), "нет выбора озвучки")
        picker.tap()
        let dub = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'AniLibria'")).firstMatch
        XCTAssertTrue(dub.waitForExistence(timeout: 10), "нет озвучки AniLibria")
        dub.tap()

        let episode = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Серия 1'")).firstMatch
        XCTAssertTrue(episode.waitForExistence(timeout: 30), "серии не загрузились")
        sleep(2)
        episode.tap()

        let moving = app.staticTexts.matching(NSPredicate(format: "label MATCHES '0:[1-5][0-9]'")).firstMatch
        XCTAssertTrue(moving.waitForExistence(timeout: 120), "видео не пошло")
        shoot("a1-anilibria")
    }

    /// Озвучка из Kodik: список, серии и связь со встроенным плеером.
    /// Само видео не ждём: видеосерверы Kodik из-за границы могут не отвечать.
    func testKodikDubOpens() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        app.tabBars.buttons["Аниме"].tap()
        app.buttons["Популярное"].tap()
        let card = app.scrollViews.buttons["Тетрадь смерти"]
        XCTAssertTrue(card.waitForExistence(timeout: 40), "каталог не загрузился")
        card.tap()

        let picker = app.buttons["dub"]
        XCTAssertTrue(picker.waitForExistence(timeout: 40), "нет выбора озвучки")
        picker.tap()
        let dub = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'FumoDub'")).firstMatch
        XCTAssertTrue(dub.waitForExistence(timeout: 10), "нет озвучки из Kodik")
        shoot("k1-dubs")
        dub.tap()

        let episode = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Серия 1'")).firstMatch
        XCTAssertTrue(episode.waitForExistence(timeout: 30), "серии не загрузились")
        sleep(3)
        episode.tap()

        // Либо плеер отозвался и готовится к рекламе, либо серия уже идёт.
        let note = NSPredicate(format: "label BEGINSWITH 'Плеер Kodik открыт' OR label MATCHES '[0-9]+:[0-9][0-9]'")
        let answered = app.staticTexts.matching(note).firstMatch.waitForExistence(timeout: 60)
        shoot("k2-player")
        XCTAssertTrue(answered, "встроенный плеер не отозвался")
        sleep(45)
        shoot("k3-later")
    }

    /// Ищет заметно светлые точки там, где на «Пульте» находится кадр.
    private func pictureIsVisible() throws -> Bool {
        let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let area = CGRect(x: width * 0.15, y: height * 0.17, width: width * 0.7, height: height * 0.15)
        let frame = try XCTUnwrap(image.cropping(to: area))
        var pixels = [UInt8](repeating: 0, count: 32 * 32)
        let context = try XCTUnwrap(CGContext(
            data: &pixels, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 32,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        context.draw(frame, in: CGRect(x: 0, y: 0, width: 32, height: 32))
        context.flush()
        return pixels.filter { $0 > 40 }.count > 50
    }

    private func shoot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
