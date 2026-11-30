import XCTest

@testable import IslandCore

final class AccessibilityHintTests: XCTestCase {
    func testShowsOnlyWhileDeepSeekIsWatchedInstalledAndUntrusted() {
        func title(_ trusted: Bool, _ watched: Bool, _ installed: Bool) -> String? {
            AccessibilityHint.menuTitle(
                trusted, [.init(name: "DeepSeek", watched: watched, installed: installed)])
        }
        XCTAssertEqual(
            title(false, true, true), "Allow Accessibility to open DeepSeek sessions…")
        XCTAssertNil(title(true, true, true))
        XCTAssertNil(title(false, false, true))
        XCTAssertNil(title(false, true, false))
    }

    func testNamesEveryWatchedAndInstalledAppThatNeedsIt() {
        let deepSeek = AccessibilityHint.App(name: "DeepSeek", watched: true, installed: true)
        let antigravity = AccessibilityHint.App(name: "Antigravity", watched: true, installed: true)
        let absent = AccessibilityHint.App(name: "Antigravity", watched: true, installed: false)

        XCTAssertEqual(
            AccessibilityHint.menuTitle(false, [deepSeek, antigravity]),
            "Allow Accessibility to open DeepSeek and Antigravity sessions…")
        XCTAssertEqual(
            AccessibilityHint.menuTitle(false, [deepSeek, absent]),
            "Allow Accessibility to open DeepSeek sessions…")
        XCTAssertNil(AccessibilityHint.menuTitle(true, [deepSeek, antigravity]))
        XCTAssertNil(AccessibilityHint.menuTitle(false, []))
    }

    func testOpensThePrivacyPane() {
        XCTAssertEqual(
            AccessibilityHint.settingsURL,
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }
}
