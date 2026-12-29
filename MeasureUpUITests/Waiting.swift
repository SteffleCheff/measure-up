import XCTest

/// How long a UI test waits for something to show up or go away. GitHub's macOS runners are much slower than a Mac.
let uiTimeout: TimeInterval = 20

extension XCUIElement {
    /// Waits for the element and for a still screen, then taps: a tap on a screen that is still fading or sliding in
    /// can get lost. A screen that never stops moving is tapped after about three seconds.
    @MainActor
    func tapWhenStill() {
        if !exists { _ = waitForExistence(timeout: uiTimeout) }
        waitUntilScreenIsStill()
        tap()
    }
}

/// Waits until two screenshots in a row are the same.
@MainActor
func waitUntilScreenIsStill() {
    var last = XCUIScreen.main.screenshot().pngRepresentation
    for _ in 0..<10 {
        Thread.sleep(forTimeInterval: 0.3)
        let now = XCUIScreen.main.screenshot().pngRepresentation
        if now == last { return }
        last = now
    }
}
