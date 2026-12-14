import Foundation
import Testing
@testable import Pawrise

@Suite("Chat : prénom du propriétaire, remplacé sur le téléphone")
struct OwnerNamePlaceholderTests {
    @Test func replacesPlaceholderWithFirstName() {
        #expect(OwnerNamePlaceholder.fill("D'accord {prenom}, je comprends.", firstName: "Alex") == "D'accord Alex, je comprends.")
        #expect(OwnerNamePlaceholder.fill("Bonjour {Prénom} !", firstName: " Camille ") == "Bonjour Camille !")
        #expect(OwnerNamePlaceholder.fill("Rien à remplacer.", firstName: "Alex") == "Rien à remplacer.")
        // Un prénom n'est jamais lu comme un motif de remplacement.
        #expect(OwnerNamePlaceholder.fill("Merci {prenom}.", firstName: "$1 \\o/") == "Merci $1 \\o/.")
    }

    @Test(arguments: [
        ("D'accord {prenom}, je comprends votre inquiétude.", "D'accord, je comprends votre inquiétude."),
        ("Merci, {prenom}.", "Merci."),
        ("Bonjour {prenom} ! Nala va bien.", "Bonjour ! Nala va bien."),
        ("{prenom}, ne vous inquiétez pas.", "Ne vous inquiétez pas."),
        ("Nala va bien. {prenom}, gardez un œil sur elle.", "Nala va bien. Gardez un œil sur elle."),
        ("Bonjour { prenom }, ça va ?", "Bonjour, ça va ?"),
    ])
    func removesPlaceholderCleanlyWithoutFirstName(raw: String, clean: String) {
        #expect(OwnerNamePlaceholder.fill(raw, firstName: nil) == clean)
        #expect(OwnerNamePlaceholder.fill(raw, firstName: "  ") == clean)
    }

    @Test func placeholderSplitAcrossChunksIsNeverShown() {
        var stream = OwnerNamePlaceholder.Stream(firstName: "Alex")
        #expect(stream.append("D'accord {pre") == "D'accord ")
        #expect(stream.append("nom}, je ") == "D'accord Alex, je ")
        #expect(stream.append("comprends.") == "D'accord Alex, je comprends.")
        #expect(stream.finish() == "D'accord Alex, je comprends.")

        var anonymous = OwnerNamePlaceholder.Stream(firstName: nil)
        #expect(anonymous.append("D'accord {") == "D'accord ")
        #expect(anonymous.append("prenom") == "D'accord ")
        #expect(anonymous.append("}, je comprends.") == "D'accord, je comprends.")
        #expect(anonymous.finish() == "D'accord, je comprends.")
    }
}

@MainActor
@Suite("Chat : réponses avec l'emplacement {prenom}")
struct ChatOwnerNameTests {
    @Test func showsFirstNameButSendsOnlyThePlaceholder() async {
        let fake = FakeAssistant(script: [.success(.response(ChatViewModelTests.response("D'accord {prenom}, je regarde.")))])
        let chat = ChatViewModel(petRef: "p", service: fake, ownerFirstName: { "Alex" })
        chat.send("Il dort beaucoup")
        await chat.waitForCurrentTurn()
        #expect(chat.messages.last?.text == "D'accord Alex, je regarde.")

        chat.send("Merci")
        await chat.waitForCurrentTurn()
        let second = fake.requests[1]
        #expect(second.ownerNamePlaceholder)
        #expect(second.history.last == AssistantTurn(role: .assistant, content: "D'accord {prenom}, je regarde."))
        let body = String(decoding: (try? AssistantClient.encoder.encode(second)) ?? Data(), as: UTF8.self)
        #expect(body.contains(#""owner_name_placeholder":true"#))
        #expect(!body.contains("Alex"))
    }

    @Test func withoutFirstNameThePlaceholderIsRemoved() async {
        let fake = FakeAssistant(script: [.success(.response(ChatViewModelTests.response("D'accord {prenom}, je regarde.")))])
        let chat = ChatViewModel(petRef: "p", service: fake)
        chat.send("Il dort beaucoup")
        await chat.waitForCurrentTurn()
        #expect(chat.messages.last?.text == "D'accord, je regarde.")
    }
}
