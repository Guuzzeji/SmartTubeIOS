import Testing

@testable import SmartTubeIOSCore

@Suite("AppGroup")
struct AppGroupTests {
    @Test("uses the entitlement's group unless AltStore re-signed the app")
    func resolvesGroup() {
        let base = "group.com.void.smarttube"
        #expect(AppGroup.resolve(infoDictionary: nil) == base)
        #expect(AppGroup.resolve(infoDictionary: ["ALTAppGroups": ["group.other.TEAM"]]) == base)
        #expect(
            AppGroup.resolve(infoDictionary: ["ALTAppGroups": ["group.other.TEAM", "\(base).TEAM"]]) == "\(base).TEAM")
    }
}
