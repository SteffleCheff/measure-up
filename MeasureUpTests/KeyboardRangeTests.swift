import Testing
@testable import MeasureUp

struct KeyboardRangeTests {
    @Test func narrowStepGetsTenWhiteKeysFromC() {
        let range = PianoKeyboardView.compactRange(covering: [64, 65, 67])
        #expect(range == 60...76)
    }

    @Test func wideStepKeepsItsNotesAndEndsOnAWhiteKey() {
        let range = PianoKeyboardView.compactRange(covering: [50, 85])
        #expect(range == 48...86)
        #expect(PianoKeyboardView.compactRange(covering: [60, 82]) == 60...83)
    }
}
