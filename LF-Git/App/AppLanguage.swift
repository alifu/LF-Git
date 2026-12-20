import AppKit

/// The language the app is shown in. It is stored as the app's own `AppleLanguages` override, the same one
/// System Settings writes for a single app, and macOS reads it when the app starts.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case english = "en"
    case indonesian = "id"

    static let defaultsKey = "AppleLanguages"

    var id: String { rawValue }

    /// A language is named in itself, so it can be found whatever language the app is in now.
    var title: String {
        switch self {
        case .system: String(localized: "System default")
        case .english: "English"
        case .indonesian: "Bahasa Indonesia"
        }
    }

    /// Reads the app's own override only: the system-wide language list is not a choice made here.
    static func stored(
        in defaults: UserDefaults = .standard,
        domain: String = Bundle.main.bundleIdentifier ?? ""
    ) -> AppLanguage {
        let languages = defaults.persistentDomain(forName: domain)?[defaultsKey] as? [String]
        guard let code = languages?.first?.split(separator: "-").first else { return .system }
        return AppLanguage(rawValue: String(code)) ?? .system
    }

    func store(in defaults: UserDefaults = .standard) {
        if self == .system {
            defaults.removeObject(forKey: Self.defaultsKey)
        } else {
            defaults.set([rawValue], forKey: Self.defaultsKey)
        }
    }

    /// Set while quitting in order to reopen; the app delegate then opens the new copy.
    @MainActor static var isRelaunching = false

    /// Quits, and reopens once quitting is agreed (unsaved resolutions are asked about first).
    @MainActor
    static func relaunch() {
        isRelaunching = true
        NSApp.terminate(nil)
    }

    /// macOS starts the new copy itself, so it does not die with this process or with a debugger attached to it.
    @MainActor
    static func openNewCopy(then quit: @escaping @MainActor () -> Void) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            Task { @MainActor in
                if let error { NSAlert(error: error).runModal() }
                quit()
            }
        }
    }
}
