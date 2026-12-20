import Foundation
import Testing
import WegaHelperKit
@testable import MacUpdaterCore

@Suite("XPC admissions without a live helper")
struct XPCRefusalTests {
    typealias Client = PrivilegedHelperClient

    @Test(arguments: [Client.Status.requiresApproval, .notRegistered, .notFound, .unknown])
    func unapprovedRegistrationStopsEveryHandshake(_ status: Client.Status) async {
        let client = makeClient(status, trust: .trusted)
        for verb in WegaHelperVerb.allCases {
            do {
                try await client.performHandshake(for: verb)
                Issue.record("A disabled helper accepted \(verb)")
            } catch Client.HelperError.notEnabled {
                continue
            } catch {
                Issue.record("Expected a local refusal for \(verb), received \(error)")
            }
        }
    }

    @Test(arguments: [Client.Status.enabled, .requiresApproval])
    func untrustedBundleCannotStartTrashStaging(_ status: Client.Status) async {
        let client = makeClient(status, trust: .refused(.notInApplications))
        do {
            _ = try await client.stageApplicationBundleForTrash(
                at: URL(fileURLWithPath: "/fixture/Example.app"), expectedBundleID: "test.fixture"
            )
            Issue.record("Staging should have failed before the request")
        } catch let failure as Client.StagingFailure {
            #expect(!failure.requestSent)
            guard case Client.HelperError.bundleNotTrusted(.notInApplications) = failure.underlying else {
                Issue.record("Expected a bundle trust failure")
                return
            }
        } catch {
            Issue.record("Expected a staging refusal, received \(error)")
        }
    }

    @Test func aLatePositiveReplyCannotReverseAConnectionFailure() async {
        do {
            let _: Bool = try await awaitReplyWithDeadline(timeout: .seconds(2)) { done in
                done(.failure(Client.HelperError.connectionFailed))
                done(.success(true))
            }
            Issue.record("A late reply replaced a connection failure")
        } catch Client.HelperError.connectionFailed {
            return
        } catch {
            Issue.record("Expected connection failure, received \(error)")
        }
    }

    private func makeClient(_ status: Client.Status, trust: HelperBundleTrust) -> Client {
        Client(registration: .init(status: { status }, register: { Issue.record("Unexpected registration") },
                                   unregister: { Issue.record("Unexpected removal") }),
               evaluateBundleTrust: { trust }, machServiceName: "test.wega.unserved.\(UUID().uuidString)")
    }
}
