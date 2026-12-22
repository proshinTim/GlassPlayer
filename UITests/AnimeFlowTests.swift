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
        let moving = app.staticTexts.matching(NSPredicate(format: "label MATCHES '0:(0[5-9]|[1-5][0-9])'")).firstMatch
        XCTAssertTrue(moving.waitForExistence(timeout: 60), "видео не пошло")
        shoot("3-playing")

        app.buttons["Погасить экран"].tap()
        sleep(2)
        shoot("4-dimmed")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        XCTAssertTrue(app.buttons["Погасить экран"].waitForExistence(timeout: 5), "экран не вернулся")
    }

    private func shoot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
