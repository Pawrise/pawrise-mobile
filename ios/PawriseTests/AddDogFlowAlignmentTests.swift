import Foundation
import Testing
@testable import Pawrise

/// Dépôt local en mémoire (mode mock).
final class MemoryDogRepository: DogRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [UUID: [Dog]] = [:]

    func loadDogs(ownerID: UUID) async throws -> [Dog] { lock.withLock { stored[ownerID] ?? [] } }
    func saveDogs(_ dogs: [Dog], ownerID: UUID) async throws { lock.withLock { stored[ownerID] = dogs } }
    func deleteDogs(ownerID: UUID) async throws { lock.withLock { stored[ownerID] = nil } }
}

@MainActor
@Suite("Ajout du chien : enregistré à la fin du récapitulatif, collier ensuite (comme Android)")
struct AddDogFlowAlignmentTests {
    private func filledModel() -> AddDogFlowModel {
        let model = AddDogFlowModel()
        model.name = "Rex"
        model.sex = .male
        while model.step != .summary { model.advance() }
        return model
    }

    @Test func continueOnSummarySavesTheProfileThenOpensTheCollar() async {
        let store = DogStore(repository: MemoryDogRepository())
        await store.load(for: .testUser)
        let model = filledModel()
        model.advance() // « Continuer » ne saute plus directement au collier
        #expect(model.phase == .profile)

        await model.completeProfile(using: store)
        #expect(model.isProfileSaved)
        #expect(model.phase == .collarIntro)
        // Retour depuis « Associer le collier » : le récapitulatif, comme dans la maquette.
        #expect(model.canGoBack)
        model.goBack()
        #expect(model.phase == .profile && model.step == .summary)
    }

    @Test func closingAfterTheProfileKeepsTheDogWithoutCollar() async {
        let store = DogStore(repository: MemoryDogRepository())
        await store.load(for: .testUser)
        let model = filledModel()
        #expect(await !model.keepWithoutCollar(in: store)) // profil pas encore enregistré
        await model.completeProfile(using: store)
        #expect(await model.keepWithoutCollar(in: store))
        #expect(store.dogs.map(\.name) == ["Rex"])
        #expect(store.dogs.first?.collar == nil)
    }

    @Test func resumingTheCollarUpdatesTheExistingDog() async throws {
        let repository = MemoryDogRepository()
        let store = DogStore(repository: repository)
        await store.load(for: .testUser)
        var dog = DogCatalog.nala
        dog.collar = nil
        try await store.add(dog)

        let model = AddDogFlowModel(resumingCollarFor: dog)
        #expect(model.phase == .collarIntro)
        #expect(!model.canGoBack) // pas de profil derrière : « Retour » ferme
        await model.activate(code: "PW-AB12CD", using: MockCollarService(latency: .zero), existingCodes: [])
        #expect(model.phase == .success)
        #expect(await model.save(to: store))
        #expect(store.dogs.count == 1)
        #expect(store.dogs.first?.collar?.code == "PW-AB12CD")
    }
}
