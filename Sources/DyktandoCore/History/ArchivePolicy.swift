import Foundation

/// An app whose dictations are never archived.
public struct ExcludedApp: Equatable, Codable, Identifiable, Sendable {
    public let bundleID: String
    public let name: String

    public var id: String { bundleID.lowercased() }

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }

    /// Password managers: what is dictated there should not be kept.
    public static let defaults = [
        ExcludedApp(bundleID: "com.1password.1password", name: "1Password"),
        ExcludedApp(bundleID: "com.apple.Passwords", name: "Passwords"),
        ExcludedApp(bundleID: "com.apple.keychainaccess", name: "Keychain Access"),
        ExcludedApp(bundleID: "com.bitwarden.desktop", name: "Bitwarden"),
    ]

    public static func adding(_ app: ExcludedApp, to apps: [ExcludedApp]) -> [ExcludedApp] {
        apps.contains { $0.id == app.id } ? apps : apps + [app]
    }

    public static func removing(_ app: ExcludedApp, from apps: [ExcludedApp]) -> [ExcludedApp] {
        apps.filter { $0.id != app.id }
    }
}

/// Decides whether a dictation is written to the archive. Dictation itself always works.
public struct ArchivePolicy: Equatable, Sendable {
    public let historyEnabled: Bool
    public let offTheRecord: Bool
    public let excludedApps: [ExcludedApp]

    public init(historyEnabled: Bool, offTheRecord: Bool, excludedApps: [ExcludedApp]) {
        self.historyEnabled = historyEnabled
        self.offTheRecord = offTheRecord
        self.excludedApps = excludedApps
    }

    /// `bundleID` is the app the text was pasted into; nil when it is unknown.
    public func shouldArchive(bundleID: String?) -> Bool {
        guard historyEnabled, !offTheRecord else { return false }
        guard let id = bundleID?.lowercased() else { return true }
        return !excludedApps.contains { $0.id == id }
    }
}
