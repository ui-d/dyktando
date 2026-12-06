import Testing
@testable import DyktandoCore

@Suite struct ArchivePolicyTests {
    private func policy(enabled: Bool = true, offTheRecord: Bool = false, excluded: [String] = []) -> ArchivePolicy {
        ArchivePolicy(
            historyEnabled: enabled,
            offTheRecord: offTheRecord,
            excludedApps: excluded.map { ExcludedApp(bundleID: $0, name: $0) }
        )
    }

    @Test func archivesByDefault() {
        #expect(policy().shouldArchive(bundleID: "com.apple.mail"))
    }

    @Test func nothingIsArchivedWhenHistoryIsOff() {
        #expect(!policy(enabled: false).shouldArchive(bundleID: "com.apple.mail"))
    }

    @Test func nothingIsArchivedOffTheRecord() {
        #expect(!policy(offTheRecord: true).shouldArchive(bundleID: "com.apple.mail"))
    }

    @Test func excludedAppsAreSkippedIgnoringCase() {
        let policy = policy(excluded: ["com.1password.1password"])
        #expect(!policy.shouldArchive(bundleID: "com.1Password.1Password"))
        #expect(policy.shouldArchive(bundleID: "com.apple.mail"))
    }

    @Test func unknownAppIsArchived() {
        #expect(policy(excluded: ["com.1password.1password"]).shouldArchive(bundleID: nil))
    }

    @Test func defaultExclusionsCoverPasswordManagers() {
        let ids = ExcludedApp.defaults.map(\.bundleID)
        #expect(ids.contains("com.1password.1password"))
        #expect(ids.contains("com.apple.Passwords"))
        #expect(Set(ids).count == ids.count)
    }

    @Test func addingAndRemovingKeepsOneEntryPerApp() {
        let mail = ExcludedApp(bundleID: "com.apple.mail", name: "Mail")
        let once = ExcludedApp.adding(mail, to: [])
        let twice = ExcludedApp.adding(ExcludedApp(bundleID: "COM.APPLE.MAIL", name: "Mail"), to: once)
        #expect(twice == [mail])
        #expect(ExcludedApp.removing(mail, from: twice).isEmpty)
    }
}
