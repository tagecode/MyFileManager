import XCTest

final class QueueUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testPauseThenResumeDuringCopy() throws {
        let appURL = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Applications/MyFileManager.app")
        let app = XCUIApplication(url: appURL)
        app.launchEnvironment = [
            "APP_TRANSFER_DEMO_SRC": "/tmp/mfm-queue-demo/sample.bin",
            "APP_TRANSFER_DEMO_DST": "/tmp/mfm-queue-demo/dst",
            "APP_TRANSFER_DEMO_COUNT": "50"
        ]
        app.launch()

        let queueButton = app.buttons["transferQueueButton"]
        XCTAssertTrue(queueButton.waitForExistence(timeout: 10), "queue toolbar button")
        queueButton.click()

        let pause = app.buttons["pauseTransfers"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5), "pause button")
        pause.click()

        let resume = app.buttons["resumeTransfers"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5), "resume button after pause")
        resume.click()
    }
}
