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

    /// Opens a new copy of the app and quits this one. Quitting asks about unsaved resolutions first,
    /// so the new copy is only opened once this one has agreed to quit.
    @MainActor
    static func relaunch() {
        let waitThenOpen = Process()
        waitThenOpen.executableURL = URL(fileURLWithPath: "/bin/sh")
        waitThenOpen.arguments = [
            "-c", "while kill -0 \"$0\" 2>/dev/null; do sleep 0.2; done; open \"$1\"",
            String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath,
        ]
        do {
            try waitThenOpen.run()
        } catch {
            NSAlert(error: error).runModal()
            return
        }
        NSApp.terminate(nil)
        // Still here: the quit was cancelled, so nothing should reopen later.
        waitThenOpen.terminate()
    }
}
