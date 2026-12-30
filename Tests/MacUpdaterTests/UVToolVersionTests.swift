import Testing
@testable import MacUpdaterCore

@Suite("Version of a Python package")
struct UVToolVersionTests {
    @Test func versionsFollowTheOrderOfPython() throws {
        let ascending = [
            "1.0.dev1", "1.0a1.dev2", "1.0a1", "1.0b2", "1.0rc1", "1.0", "1.0.post1.dev1", "1.0.post1", "1.0.1", "1.2", "1.10",
            "2024.1.5", "1!0.1",
        ].map { UVToolVersion($0) }
        for (lower, higher) in zip(ascending, ascending.dropFirst()) {
            #expect(try #require(lower) < #require(higher))
        }
        #expect(UVToolVersion("0.0.0.1").map { $0 < UVToolVersion("0.0.0.2")! } == true)
    }

    @Test(arguments: [
        ("1.0", "1.0.0"), ("v1.0-RC.1", "1.0rc1"), ("1.0-1", "1.0.post1"), ("2024.01.05", "2024.1.5"), ("1.0alpha", "1.0a0"),
    ])
    func differentSpellingsAreOneVersion(one: String, other: String) {
        #expect(UVToolVersion(one) == UVToolVersion(other))
        #expect(UVToolVersion(one) != nil)
    }

    @Test func aSpellingIsNormalisedForDisplay() {
        #expect(UVToolVersion("2024.01.05")?.text == "2024.1.5")
        #expect(UVToolVersion("1.0-RC.1")?.text == "1.0rc1")
    }

    @Test(arguments: ["", "latest", "1.0+cpu", "1.x", "1..0", "https://example.com/1.0", "99999999999999999999999"])
    func whatIsNoPublicVersionIsNotRead(text: String) {
        #expect(UVToolVersion(text) == nil)
    }

    @Test(arguments: [("1.0", true), ("1.0.post2", true), ("1.0rc1", false), ("1.0.dev3", false), ("1.0.post1.dev1", false)])
    func onlyAFinishedVersionIsStable(text: String, isStable: Bool) {
        #expect(UVToolVersion(text)?.isStable == isStable)
    }
}
