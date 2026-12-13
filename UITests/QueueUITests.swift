import XCTest

final class QueueUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testCancelFirstJob() throws {
        let appURL = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Applications/MyFileManager.app")
        let app = XCUIApplication(url: appURL)
        app.launchEnvironment = [
            "APP_TRANSFER_DEMO_SRC": "/tmp/mfm-queue-demo/sample.bin",
            "APP_TRANSFER_DEMO_DST": "/tmp/mfm-queue-demo/dst",
            "APP_TRANSFER_DEMO_COUNT": "20",
            "MFM_THROTTLE_BYTES_PER_SECOND": "10000000"
        ]
        app.launch()
        let queueButton = app.buttons["transferQueueButton"]
        XCTAssertTrue(queueButton.waitForExistence(timeout: 10), "queue toolbar button")
        queueButton.click()

        let pause = app.buttons["pauseTransfers"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5), "pause button")
        pause.click()
        XCTAssertTrue(app.buttons["resumeTransfers"].waitForExistence(timeout: 5), "paused state")

        let cancel = app.buttons.matching(
            NSPredicate(format: "label == %@ OR label == %@", "Cancel", "取消")
        ).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "cancel button")
        let before = app.buttons.matching(
            NSPredicate(format: "label == %@ OR label == %@", "Cancel", "取消")
        ).count
        cancel.click()
        let deadline = Date().addingTimeInterval(5)
        var reduced = false
        while Date() < deadline {
            let remaining = app.buttons.matching(
                NSPredicate(format: "label == %@ OR label == %@", "Cancel", "取消")
            ).count
            if remaining < before { reduced = true; break }
            usleep(200_000)
        }
        XCTAssertTrue(reduced, "cancel button count drops")
    }

    func testPauseThenResumeDuringCopy() throws {
        let appURL = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Applications/MyFileManager.app")
        let app = XCUIApplication(url: appURL)
        app.launchEnvironment = [
            "APP_TRANSFER_DEMO_SRC": "/tmp/mfm-queue-demo/sample.bin",
            "APP_TRANSFER_DEMO_DST": "/tmp/mfm-queue-demo/dst",
            "APP_TRANSFER_DEMO_COUNT": "20",
            "MFM_THROTTLE_BYTES_PER_SECOND": "10000000"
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
