import Foundation

/// One place for strings that need a number. The catalog stores a plural rule
/// for English and a single form for Chinese.
enum L10n {
    static func items(_ count: Int) -> String {
        String(format: NSLocalizedString("%ld items", comment: ""), count)
    }
}
