/// Text a server sent (titles, names) before it is shown: one line, no control or direction-changing
/// characters that could disguise it, and not endlessly long.
public enum ServerText {
    public static let limit = 200

    public static func clean(_ text: String) -> String {
        let scalars = text.unicodeScalars.filter { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: false
            default: true
            }
        }
        return String(String(String.UnicodeScalarView(scalars)).prefix(limit))
    }
}
