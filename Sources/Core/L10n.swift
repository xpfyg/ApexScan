import Foundation

/// Lightweight zero-dependency i18n helper backed by native iOS `.lproj/Localizable.strings`
/// (English default + Simplified Chinese, Japanese, Korean, Spanish, French, German).
public enum L10n {
    public static func tr(_ key: String) -> String {
        NSLocalizedString(key, tableName: nil, bundle: .main, value: key, comment: "")
    }

    public static func fmt(_ key: String, _ args: CVarArg...) -> String {
        let format = tr(key)
        return String(format: format, locale: Locale.current, arguments: args)
    }
}
