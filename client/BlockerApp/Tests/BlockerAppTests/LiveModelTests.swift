import BlockerCore
import Combine
import Foundation
import XCTest
@testable import BlockerApp

final class LiveModelTests: XCTestCase {
    @MainActor
    func testDesktopReminderDefaultsOnAndRetainsAnExplicitOptOut() throws {
        let suite = "local.blocker.qa." + UUID().uuidString
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let firstLaunch = AppModel(defaults: preferences) { nil }
        XCTAssertTrue(firstLaunch.showPill)
        firstLaunch.showPill = false

        let nextLaunch = AppModel(defaults: preferences) { nil }
        XCTAssertFalse(nextLaunch.showPill)
    }

    @MainActor
    func testDistinctIdentitiesSyncThroughTheNativeModel() async throws {
        guard let address = ProcessInfo.processInfo.environment["BLOCKER_TEST_URL"] else {
            throw XCTSkip("Run npm run verify:swift to start a disposable backend.")
        }
        let api = try API(base: address)
        let owner = try await api.create(workspace: "Native QA", name: "Alice", timeZone: "America/Los_Angeles")
        let member = try await api.join(name: "Bob", code: XCTUnwrap(owner.inviteCode))
        XCTAssertNotEqual(owner.userId, member.userId)
        let alice = try model(for: owner, address: address)
        let bob = try model(for: member, address: address)
        defer { alice.stopSync(); bob.stopSync() }
        alice.start()
        bob.start()
        try await until { alice.snapshot?.members.count == 2 && bob.snapshot?.viewerId == member.userId }

        let sent = await alice.send(to: member.userId, description: "Review release notes", url: "https://example.com/42")
        XCTAssertTrue(sent)
        let item = try XCTUnwrap(alice.snapshot?.outgoing.first)
        try await until { bob.snapshot?.incoming.first?.id == item.id }
        XCTAssertEqual(bob.snapshot?.incoming.first?.sourceURL?.host, "example.com")

        await bob.act(.acknowledge, on: item.id)
        let timestamp = try XCTUnwrap(bob.snapshot?.incoming.first?.acknowledgedAt)
        try await until { alice.snapshot?.outgoing.first?.acknowledgedAt == timestamp }

        await alice.act(.resolve, on: item.id)
        XCTAssertEqual(alice.snapshot?.outgoing.count, 0)
        try await until { bob.snapshot?.incoming.isEmpty == true && bob.snapshot?.recentResolved.first?.id == item.id }
        await bob.loadReport()
        XCTAssertEqual(bob.report?.sources.first?.blocker.id, item.id)

        var idleUpdates = 0
        let sink = bob.$snapshot.dropFirst().sink { _ in idleUpdates += 1 }
        defer { sink.cancel() }
        try await Task.sleep(nanoseconds: 2_500_000_000)
        XCTAssertEqual(idleUpdates, 0)
    }

    @MainActor
    private func model(for result: SessionResponse, address: String) throws -> AppModel {
        let preferences = try XCTUnwrap(UserDefaults(suiteName: "local.blocker.qa.\(result.userId)"))
        return AppModel(defaults: preferences) {
            Credentials(server: address, token: result.token, workspaceId: result.workspaceId, userId: result.userId)
        }
    }

    @MainActor
    private func until(_ matches: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(8)
        while !matches() {
            guard ContinuousClock.now < deadline else {
                throw SyncTimeout()
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    private struct SyncTimeout: LocalizedError {
        var errorDescription: String? { "The second client did not sync before the deadline." }
    }
}
