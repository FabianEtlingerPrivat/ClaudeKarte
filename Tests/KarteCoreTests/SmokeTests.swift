import Testing
@testable import KarteCore

@Test func defaultPortIsStable() {
    #expect(KarteInfo.defaultPort == 53210)
}
