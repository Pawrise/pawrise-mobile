import Foundation
import Testing
@testable import Pawrise

/// Mise en forme du téléphone frappe par frappe (`PhoneNumberField`) : aucun chiffre perdu, curseur au bon endroit.
@Suite("Inscription : téléphone mis en forme pendant la saisie")
struct PhoneInputTypingTests {
    /// Tape chaque caractère à la position du curseur, comme le clavier (et `typeText` de XCUITest).
    private func type(_ characters: String, into start: String = "") -> (text: String, cursor: Int) {
        var state = (text: start, cursor: (start as NSString).length)
        for character in characters {
            state = PhoneInput.edit(state.text, range: NSRange(location: state.cursor, length: 0), replacement: String(character))
        }
        return state
    }

    @Test func typingQuicklyKeepsEveryDigit() {
        #expect(type("0612345678").text == "06 12 34 56 78")
        #expect(type("+32470123456").text == "+32 470 12 34 56")
        let pasted = PhoneInput.edit("", range: NSRange(location: 0, length: 0), replacement: "0612345678")
        #expect(pasted.text == "06 12 34 56 78")
        #expect(pasted.cursor == 14)
    }

    @Test func deletingASpaceDeletesTheDigitBeforeIt() {
        // « 06 12| » puis effacer deux fois : « 06 1 » puis « 06 ».
        var state = type("0612")
        #expect(state.text == "06 12")
        state = PhoneInput.edit(state.text, range: NSRange(location: state.cursor - 1, length: 1), replacement: "")
        #expect(state.text.filter(\.isNumber) == "061")
        // Curseur juste après l'espace de « 06 1|2 » : effacer l'espace efface le « 6 ».
        let edited = PhoneInput.edit("06 12", range: NSRange(location: 2, length: 1), replacement: "")
        #expect(edited.text.filter(\.isNumber) == "012")
        #expect(edited.cursor <= (edited.text as NSString).length)
    }

    @Test func insertingInTheMiddleKeepsTheCursorAfterTheDigit() {
        let edited = PhoneInput.edit("06 12 34", range: NSRange(location: 3, length: 0), replacement: "9")
        #expect(edited.text.filter(\.isNumber) == "0691234")
        let prefix = (edited.text as NSString).substring(to: edited.cursor)
        #expect(prefix.filter(\.isNumber) == "069")
    }
}
