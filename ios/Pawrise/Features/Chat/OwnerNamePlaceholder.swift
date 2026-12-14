import Foundation

/// Prénom du propriétaire dans les réponses de l'assistant (minimisation des données).
///
/// Le prénom ne quitte pas le téléphone : l'assistant et son LLM n'écrivent que l'emplacement `{prenom}`
/// (requête `owner_name_placeholder: true`), remplacé ici juste avant l'affichage. Le texte brut, avec
/// l'emplacement, reste celui renvoyé dans l'historique. Sans prénom connu, l'emplacement est retiré avec
/// la virgule et l'espace qui l'entourent (« D'accord {prenom}, … » → « D'accord, … »), mêmes règles que
/// pawrise-assistant (`components/owner_name.py`) et l'app Android.
enum OwnerNamePlaceholder {
    static let token = "{prenom}"

    /// Variantes qu'un LLM peut produire : casse, accent, espaces dans les accolades.
    private static let variants = regex(#"\{\s*pr[eé]nom\s*\}"#, caseInsensitive: true)
    private static let announcedByComma = regex(#"\s*,\s*\{prenom\}(?=\s*(?:[,.!?;:…)]|$))"#)
    private static let sentenceStart = regex(#"(^|[.!?…]\s+)\{prenom\}\s*,?\s*(\S)"#)
    private static let remaining = regex(#"[ \t]*\{prenom\}"#)

    /// Texte à afficher : l'emplacement remplacé par le prénom, ou retiré proprement sans prénom.
    static func fill(_ text: String, firstName: String?) -> String {
        let name = firstName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty else { return remove(text) }
        return replace(variants, in: text, with: NSRegularExpression.escapedTemplate(for: name))
    }

    /// Retire l'emplacement et la ponctuation qui ne servait qu'à lui.
    static func remove(_ text: String) -> String {
        var text = replace(variants, in: text, with: NSRegularExpression.escapedTemplate(for: token))
        guard text.contains(token) else { return text }
        text = replace(announcedByComma, in: text, with: "")
        // En tête de phrase : « {prenom}, ne vous… » → « Ne vous… ».
        let range = NSRange(text.startIndex..., in: text)
        for match in sentenceStart.matches(in: text, range: range).reversed() {
            guard let whole = Range(match.range, in: text),
                  let before = Range(match.range(at: 1), in: text),
                  let next = Range(match.range(at: 2), in: text) else { continue }
            text.replaceSubrange(whole, with: text[before] + text[next].uppercased())
        }
        text = replace(remaining, in: text, with: "")
        text = replace(regex(#"[ \t]{2,}"#), in: text, with: " ")
        text = replace(regex(#"[ \t]+([,.])"#), in: text, with: "$1")
        text = replace(regex(#",[ \t]*,"#), in: text, with: ",")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Texte reçu par morceaux (flux de jetons) : un emplacement coupé entre deux morceaux (« {pre » puis
    /// « nom} ») n'est jamais affiché tel quel, il attend le morceau suivant.
    struct Stream {
        let firstName: String?
        private(set) var raw = ""

        init(firstName: String?) {
            self.firstName = firstName
        }

        /// Ajoute un morceau et renvoie tout le texte affichable à ce stade.
        mutating func append(_ chunk: String) -> String {
            raw += chunk
            var safe = Substring(raw)
            if let open = raw.lastIndex(of: "{"), !raw[open...].contains("}") {
                safe = raw[..<open]
            }
            return OwnerNamePlaceholder.fill(String(safe), firstName: firstName)
        }

        /// Fin du flux : le texte complet, morceau en attente compris.
        func finish() -> String {
            OwnerNamePlaceholder.fill(raw, firstName: firstName)
        }
    }

    // MARK: Expressions

    private static func regex(_ pattern: String, caseInsensitive: Bool = false) -> NSRegularExpression {
        // Motifs constants, vérifiés par les tests : une erreur ici est une erreur de programmation.
        try! NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : [])
    }

    private static func replace(_ expression: NSRegularExpression, in text: String, with template: String) -> String {
        expression.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }
}
