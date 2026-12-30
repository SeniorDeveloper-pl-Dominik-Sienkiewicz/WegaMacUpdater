import Testing
@testable import MacUpdaterCore

@Suite("Files a tool's Python can install without a build")
struct UVToolInterpreterTests {
    private func interpreter(_ architecture: MacVendorArchitecture? = .arm64) throws -> UVToolInterpreter {
        UVToolInterpreter(version: try #require(UVToolVersion("3.12.4")), architecture: architecture, macOS: 15)
    }

    @Test(arguments: [
        "x-1.0-py3-none-any.whl", "x-1.0-py2.py3-none-any.whl", "x-1.0-1-py312-none-any.whl",
        "x-1.0-py3-none-macosx_11_0_arm64.whl", "x-1.0-cp312-cp312-macosx_10_9_universal2.whl",
        "x-1.0-cp38-abi3-macosx_10_12_x86_64.macosx_11_0_arm64.whl", "x-1.0-cp312-none-any.whl",
    ])
    func aMatchingWheelCanBeUsed(file: String) throws {
        #expect(try interpreter().canUse(wheel: file))
    }

    @Test(arguments: [
        "x-1.0.tar.gz", "x-1.0-py2-none-any.whl", "x-1.0-py313-none-any.whl", "x-1.0-cp311-cp311-macosx_11_0_arm64.whl",
        "x-1.0-cp313-abi3-macosx_11_0_arm64.whl", "x-1.0-cp312-cp312t-macosx_11_0_arm64.whl",
        "x-1.0-py3-none-macosx_11_0_x86_64.whl", "x-1.0-py3-none-macosx_16_0_arm64.whl",
        "x-1.0-py3-none-macosx_12_3_arm64.whl", "x-1.0-py3-none-manylinux2014_aarch64.whl", "x-1.0-py3-none-win_arm64.whl",
        "x-py3-none-any.whl",
    ])
    func anyOtherFileCannot(file: String) throws {
        #expect(try !interpreter().canUse(wheel: file))
    }

    @Test func theArchitectureOfThePythonDecidesNotTheOneOfTheMac() throws {
        let intel = "x-1.0-py3-none-macosx_10_12_x86_64.whl"
        #expect(try interpreter(.intel64).canUse(wheel: intel))
        #expect(try !interpreter(.intel64).canUse(wheel: "x-1.0-py3-none-macosx_11_0_arm64.whl"))
        #expect(try !interpreter(nil).canUse(wheel: intel))
        #expect(try interpreter(nil).canUse(wheel: "x-1.0-py3-none-any.whl"))
    }

    @Test(arguments: [
        (nil, true), ("", true), (">=3.12.4", true), (">=3.12.5", false), (">=3.9, <3.13", true), ("<3.12", false),
        ("!=3.12.*", false), ("==3.12.*", true), ("~=3.9", true), ("~=3.11.2", false), (">3.12.4", false), ("===3.12.4", false),
        ("anything", false),
    ] as [(String?, Bool)])
    func theRequirementOnPythonIsKept(requirement: String?, isMet: Bool) throws {
        #expect(try interpreter().meets(requirement) == isMet)
    }
}
