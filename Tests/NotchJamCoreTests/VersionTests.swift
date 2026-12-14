import Testing
@testable import NotchJamCore

@Test func comparesVersions() {
    #expect(Version.isNewer("v1.3", than: "1.2"))
    #expect(Version.isNewer("1.10", than: "1.9"))
    #expect(Version.isNewer("2.0", than: "1.12.4"))
    #expect(Version.isNewer("1.2.1", than: "1.2"))
    #expect(!Version.isNewer("v1.2", than: "1.2"))
    #expect(!Version.isNewer("1.2", than: "1.2.0"))
    #expect(!Version.isNewer("1.1", than: "1.2"))
    #expect(!Version.isNewer("v2-beta", than: "1.2"))
}
