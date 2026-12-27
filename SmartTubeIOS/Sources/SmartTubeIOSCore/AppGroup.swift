import Foundation

/// The App Group shared by the app and the Share extension.
public enum AppGroup {
    /// AltStore re-signs the app with its own group identifiers and lists them under
    /// `ALTAppGroups` in each bundle's Info.plist. Other builds use the entitlement's group.
    public static let identifier = resolve(infoDictionary: Bundle.main.infoDictionary)

    static func resolve(infoDictionary: [String: Any]?) -> String {
        let base = "group.com.void.smarttube"
        let resigned = infoDictionary?["ALTAppGroups"] as? [String] ?? []
        return resigned.first { $0.hasPrefix(base) } ?? base
    }
}
