import Testing
@testable import MacUpdaterCore

@Suite("Command Line Tools checker")
struct CommandLineToolsCheckerTests {

    @Test("status returns installed when xcode-select -p exits with zero")
    func installedOnZeroExit() {
        #expect(CommandLineToolsChecker.status { 0 } == .installed)
    }

    @Test("status returns missing on non-zero exit or probe failure")
    func missingOnNonZeroOrNil() {
        #expect(CommandLineToolsChecker.status { 2 } == .missing)
        #expect(CommandLineToolsChecker.status { nil } == .missing)
    }
}
