import Testing
import XCUIAutomation

@MainActor
struct AppleAppUITests {
    let app = XCUIApplication()

    init() {
        app.launch()
    }

    @Test func launchesAppAndDisplaysCoreNavigation() {
        // Dismiss onboarding if presented on first launch
        let skipButton = app.buttons["Pular"]
        if skipButton.waitForExistence(timeout: 3) {
            skipButton.tap()
        }

        #expect(app.navigationBars["Cérebro Local"].waitForExistence(timeout: 5))
        #expect(app.tabBars.buttons["Tarefas"].exists)
        #expect(app.tabBars.buttons["Agenda"].exists)
        #expect(app.tabBars.buttons["Ajustes"].exists)
    }
}
