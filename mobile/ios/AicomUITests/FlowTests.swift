import XCTest

/// Walks the app on the simulator against captured API answers (launch argument -ui-fixtures, Debug builds only)
/// and attaches a screenshot of every screen. The workflow exports them as the "ios-screenshots" artifact.
final class FlowTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(signedIn: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-fixtures"] + (signedIn ? ["-signed-in"] : [])
        app.launch()
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// Any element with this accessibility identifier (text fields with several lines are text views).
    private func id(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Any element whose label contains the text (list rows merge their texts into one label).
    private func label(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func waitFor(_ e: XCUIElement, _ timeout: TimeInterval = 15, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(e.waitForExistence(timeout: timeout), "\(e) did not appear", file: file, line: line)
    }

    /// Lists only create rows on screen: scroll until the element exists.
    private func scrollTo(_ e: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        var tries = 0
        while !e.exists && tries < 8 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(e.exists, "\(e) not found after scrolling", file: file, line: line)
    }

    private func back(_ app: XCUIApplication) {
        app.navigationBars.buttons.element(boundBy: 0).tap()
    }

    /// On a busy build machine the first tap can land while the screen still moves: tap again until the keyboard is there.
    private func type(_ e: XCUIElement, _ text: String) {
        waitFor(e)
        let focused = NSPredicate(format: "hasKeyboardFocus == true")
        for _ in 0..<4 {
            e.tap()
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: focused, object: e)], timeout: 5) == .completed { break }
        }
        e.typeText(text)
    }

    /// Types into the field the keyboard's Next key moved to: it must not need a tap, the keyboard may cover where it was.
    private func typeNext(_ e: XCUIElement, _ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: e)
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 15), .completed, "Next did not reach \(e)", file: file, line: line)
        e.typeText(text)
    }

    func test01_SignIn() {
        let app = launch(signedIn: false)
        // The server field is already filled from the last session (the fixtures' https://aicom.example).
        waitFor(id(app, "server"))
        shot(app, "01-sign-in")
        type(id(app, "email"), "owner@aicom.local\n")
        typeNext(id(app, "password"), "a long dev password\n")
        id(app, "signIn").tap()
        waitFor(app.tabBars.buttons["Stores"])
        waitFor(label(app, "Fold"))
        shot(app, "02-stores")
    }

    func test02_RequestAccess() {
        let app = launch(signedIn: false)
        waitFor(id(app, "server"))
        app.segmentedControls.buttons["Request access"].tap()
        type(id(app, "name"), "Dana Levi\n")
        typeNext(id(app, "requestEmail"), "dana@example.com\n")
        typeNext(id(app, "requestPassword"), "green kettles sing loudly\n")
        id(app, "requestAccess").tap()
        waitFor(label(app, "Request sent."))
        shot(app, "03-request-access")
    }

    func test03_StoreStages() {
        let app = launch(signedIn: true)

        // Products to review; research ran on the simulated supplier and says so.
        waitFor(label(app, "Fold"))
        label(app, "Fold").tap()
        waitFor(id(app, "approveProducts"))
        waitFor(label(app, "Simulated"))
        shot(app, "04-review-products")
        back(app)

        // A storefront waiting for approval, then its launch checks.
        waitFor(label(app, "Terra"))
        label(app, "Terra").tap()
        waitFor(id(app, "preview"))
        waitFor(id(app, "approveStorefront"))
        shot(app, "05-storefront")
        app.swipeUp()
        app.swipeUp()
        shot(app, "06-launch-checks")
        back(app)

        // The creation chat.
        waitFor(label(app, "Untitled store"))
        label(app, "Untitled store").tap()
        waitFor(id(app, "composer"))
        shot(app, "07-chat")
        back(app)

        // An approved store: its products, then the job behind it.
        waitFor(label(app, "Field Supply"))
        label(app, "Field Supply").tap()
        waitFor(id(app, "link-Products"))
        id(app, "link-Products").tap()
        waitFor(app.navigationBars["Products"])
        shot(app, "08-products")
        back(app)
        waitFor(id(app, "link-Job details"))
        id(app, "link-Job details").tap()
        waitFor(app.navigationBars["Job"])
        shot(app, "09-job")
    }

    func test04_ApprovalsAndOrders() {
        let app = launch(signedIn: true)
        app.tabBars.buttons["Approvals"].tap()
        waitFor(app.buttons["Approve purchase"])
        waitFor(app.buttons["Approve storefront"])
        shot(app, "10-approvals")

        app.tabBars.buttons["Orders"].tap()
        waitFor(label(app, "#1002"))
        shot(app, "11-orders")
        label(app, "#1002").tap()
        waitFor(id(app, "approvePurchase"))
        shot(app, "12-order-detail")
        id(app, "approvePurchase").tap()
        waitFor(app.navigationBars["Order #1002"])
    }

    func test05_InboxAndSettings() {
        let app = launch(signedIn: true)
        app.tabBars.buttons["Inbox"].tap()
        waitFor(label(app, "storefront is ready to preview"))
        shot(app, "13-inbox")

        app.tabBars.buttons["Settings"].tap()
        waitFor(label(app, "owner@aicom.local"))
        shot(app, "14-settings")
        scrollTo(label(app, "Checkout & payments"), in: app)
        shot(app, "15-capabilities")
        scrollTo(id(app, "signOut"), in: app)
        id(app, "signOut").tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Sign out", "signOut")).firstMatch
        waitFor(confirm)
        confirm.tap()
        waitFor(id(app, "server"))
    }
}
