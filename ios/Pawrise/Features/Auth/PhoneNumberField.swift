import SwiftUI
import UIKit

/// Saisie du téléphone mise en forme pendant la frappe (« 06 12 34 56 78 »).
///
/// Pourquoi UIKit : avec un `TextField` SwiftUI, la mise en forme ne peut se faire qu'après coup (`onChange`),
/// dans une seconde mise à jour qui réécrit le champ. Les chiffres tapés entre-temps étaient écrasés
/// (« 0612345678 » tapé vite donnait « 06 12 8 » ; CI iOS, test d'inscription). Un binding qui met en forme
/// dans son setter ne rafraîchit pas le champ. Ici, chaque frappe est mise en forme dans
/// `shouldChangeCharactersIn`, sur le texte réel du champ, avant la frappe suivante : rien ne se perd.
struct PhoneNumberField: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    let placeholder: String
    var onEndEditing: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.delegate = context.coordinator
        // Même rendu que les autres champs de l'inscription : Inter 17, Dynamic Type, couleur du texte.
        let base = UIFont(name: "Inter-Regular", size: 17) ?? .systemFont(ofSize: 17)
        field.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: base)
        field.adjustsFontForContentSizeCategory = true
        field.textColor = UIColor(Color.Pawrise.textPrimary)
        field.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: UIColor.placeholderText]
        )
        field.keyboardType = .phonePad
        field.textContentType = .telephoneNumber
        field.accessibilityHint = "Facultatif"
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.text = text
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        if field.text != text { field.text = text }
        if isFocused, !field.isFirstResponder {
            DispatchQueue.main.async { field.becomeFirstResponder() }
        } else if !isFocused, field.isFirstResponder {
            DispatchQueue.main.async { field.resignFirstResponder() }
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: PhoneNumberField

        init(_ parent: PhoneNumberField) {
            self.parent = parent
        }

        func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            let edit = PhoneInput.edit(field.text ?? "", range: range, replacement: string)
            field.text = edit.text
            if let position = field.position(from: field.beginningOfDocument, offset: edit.cursor) {
                field.selectedTextRange = field.textRange(from: position, to: position)
            }
            parent.text = edit.text
            return false
        }

        func textFieldDidBeginEditing(_ field: UITextField) {
            if !parent.isFocused { parent.isFocused = true }
        }

        func textFieldDidEndEditing(_ field: UITextField) {
            if parent.isFocused { parent.isFocused = false }
            parent.onEndEditing()
        }
    }
}

extension PhoneInput {
    /// Applique une frappe (`range` remplacé par `replacement`, en UTF-16 comme UIKit) puis met en forme.
    /// Renvoie le texte et la position du curseur (UTF-16), placée après le même nombre de chiffres qu'avant.
    /// Effacer un espace efface le chiffre qui le précède (sinon la mise en forme le remettrait).
    static func edit(_ current: String, range: NSRange, replacement: String) -> (text: String, cursor: Int) {
        let source = current as NSString
        var range = NSRange(location: min(range.location, source.length), length: range.length)
        range.length = min(range.length, source.length - range.location)
        let removed = source.substring(with: range)
        if replacement.isEmpty, !removed.isEmpty, !removed.contains(where: isSignificant), range.location > 0 {
            let before = source.substring(to: range.location)
            if let last = before.lastIndex(where: isSignificant) {
                let start = before.utf16.distance(from: before.startIndex, to: last)
                range = NSRange(location: start, length: range.location + range.length - start)
            }
        }
        let proposed = source.replacingCharacters(in: range, with: replacement)
        let cursorInProposed = range.location + (replacement as NSString).length
        let significantBefore = (proposed as NSString).substring(to: cursorInProposed).filter(isSignificant).count

        let formatted = formatWhileTyping(proposed)
        var seen = 0
        var cursor = 0
        if significantBefore > 0 {
            for character in formatted {
                cursor += character.utf16.count
                if isSignificant(character) {
                    seen += 1
                    if seen == significantBefore { break }
                }
            }
        }
        return (formatted, seen < significantBefore ? (formatted as NSString).length : cursor)
    }

    private static func isSignificant(_ character: Character) -> Bool {
        character.isNumber || character == "+"
    }
}
