import Testing
import Foundation
@testable import Macuake

@MainActor
struct FavoritesTests {
    private func makeStore() -> (FavoritesStore, UserDefaults) {
        let suite = "macuake.tests.favorites.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (FavoritesStore(defaults: defaults), defaults)
    }

    @Test func addNormalizesAndDeduplicates() {
        let (store, _) = makeStore()
        store.add("file:///Users/test/src/")
        store.add("/Users/test/src")
        store.add("")
        #expect(store.directories == ["/Users/test/src"])
        #expect(store.contains("file:///Users/test/src"))
    }

    @Test func removeAndPersist() {
        let (store, defaults) = makeStore()
        store.add("/a")
        store.add("/b")
        store.remove("/a")
        #expect(store.directories == ["/b"])
        #expect(FavoritesStore(defaults: defaults).directories == ["/b"])
    }
}
