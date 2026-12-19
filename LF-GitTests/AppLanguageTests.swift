import Foundation
import Testing
@testable import LF_Git

@MainActor
@Suite("App language")
struct AppLanguageTests {
    /// An empty defaults domain of its own, removed when the test is done.
    private func withDomain(_ body: (UserDefaults, String) -> Void) throws {
        let domain = "lfgit.tests.language.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        body(defaults, domain)
    }

    @Test("with nothing stored the app follows the system")
    func defaultsToSystem() throws {
        try withDomain { defaults, domain in
            #expect(AppLanguage.stored(in: defaults, domain: domain) == .system)
        }
    }

    @Test("a chosen language reads back", arguments: AppLanguage.allCases)
    func roundTrip(language: AppLanguage) throws {
        try withDomain { defaults, domain in
            language.store(in: defaults)
            #expect(AppLanguage.stored(in: defaults, domain: domain) == language)
        }
    }

    @Test("going back to the system removes the override")
    func systemRemovesOverride() throws {
        try withDomain { defaults, domain in
            AppLanguage.indonesian.store(in: defaults)
            AppLanguage.system.store(in: defaults)
            #expect(defaults.persistentDomain(forName: domain)?[AppLanguage.defaultsKey] == nil)
        }
    }

    @Test("a region variant set in System Settings still counts, an unsupported language does not")
    func readsSystemSettingsValues() throws {
        try withDomain { defaults, domain in
            defaults.set(["id-ID", "en-US"], forKey: AppLanguage.defaultsKey)
            #expect(AppLanguage.stored(in: defaults, domain: domain) == .indonesian)
            defaults.set(["fr"], forKey: AppLanguage.defaultsKey)
            #expect(AppLanguage.stored(in: defaults, domain: domain) == .system)
        }
    }
}
