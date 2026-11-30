import XCTest
@testable import BlockerCore

final class BlockerCoreTests: XCTestCase {
    func testWorkspaceInviteRoutesOnlyToATailscaleHTTPSHost() throws {
        let secret = "Abcd-efgh_1234567HIJKL"
        let host = "host.example-tail.ts.net"
        let invite = try XCTUnwrap(WorkspaceInvite(text: "  \(host.uppercased())#\(secret)\n"))
        XCTAssertEqual(invite.text, "\(host)#\(secret)")
        XCTAssertEqual(invite.code, secret)
        XCTAssertEqual(invite.serverURL, "https://\(host):8443")
        XCTAssertNoThrow(try API(base: XCTUnwrap(invite.serverURL)))
        XCTAssertNil(WorkspaceInvite(text: secret)?.serverURL)
        for input in ["evil.test", "\(host)@evil.test", "https://\(host)", "\(host):443",
                      "\(host)/a", "-host.example-tail.ts.net", "host..ts.net", "a.b.\(host)", "\(host)."] {
            XCTAssertNil(WorkspaceInvite(text: "\(input)#\(secret)"))
        }
        for url in ["http://\(host):8443", "https://\(host):443", "https://evil.test:8443",
                    "https://user@\(host):8443", "https://\(host):8443/path"] {
            XCTAssertThrowsError(try API(base: url))
        }
    }

    func testLocalNetworkRejectsTheWrongCertificateAndSyncsWithTheInvite() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["BLOCKER_TEST_LAN"] == "1", let base = environment["BLOCKER_TEST_URL"] else {
            throw XCTSkip("Run npm run verify:swift -- --lan on a Mac connected to a private network.")
        }
        let loopback = try API(base: base)
        let owner = try await loopback.create(workspace: "Local network QA", name: "Owner", timeZone: "UTC")
        let host = try API(base: base, token: owner.token)
        let sharing = try await host.setLocalSharing(true)
        let code = try XCTUnwrap(owner.inviteCode)
        let address = try XCTUnwrap(sharing.address)
        let invite = try XCTUnwrap(WorkspaceInvite(code: code, localAddress: address))
        let parsed = try XCTUnwrap(WorkspaceInvite(text: invite.text))
        let endpoint = try XCTUnwrap(parsed.serverURL)
        let fingerprint = try XCTUnwrap(parsed.fingerprint)
        let wrong = (fingerprint.hasPrefix("A") ? "B" : "A") + fingerprint.dropFirst()
        let untrusted = try API(base: endpoint, fingerprint: wrong)
        do {
            _ = try await untrusted.join(name: "Incorrect pin", code: code)
            XCTFail("The wrong pin must be rejected before the join is sent.")
        } catch is URLError {}
        let guestAPI = try API(base: endpoint, fingerprint: fingerprint)
        let guest = try await guestAPI.join(name: "Guest", code: parsed.code)
        XCTAssertNotEqual(guest.userId, owner.userId)
        XCTAssertEqual(guest.workspaceId, owner.workspaceId)
        let client = try API(base: endpoint, token: guest.token, fingerprint: fingerprint)
        let sent = try await host.send(to: guest.userId, description: "Review local-network setup", url: "")
        let arrival = try await client.snapshot()
        XCTAssertEqual(arrival.incoming.first?.id, sent.id)
        let reply = try await client.act(.acknowledge, on: sent.id)
        XCTAssertNotNil(reply.acknowledgedAt)
        let acknowledged = try await host.snapshot()
        XCTAssertEqual(acknowledged.outgoing.first?.acknowledgedAt, reply.acknowledgedAt)
        _ = try await host.act(.resolve, on: sent.id)
        let closed = try await client.snapshot()
        XCTAssertTrue(closed.incoming.isEmpty)
        _ = try await host.setLocalSharing(false)
    }

    func testHourlyReminderRespectsWorkspaceHoursAndQuietHoursAcrossMidnight() throws {
        func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
        let zone = TimeZone(identifier: "America/Los_Angeles")!
        let request = Blocker(
            id: UUID(), requesterId: UUID(), recipientId: UUID(), description: "Need a review",
            url: nil, createdAt: date("2026-11-12T20:00:00Z"),
            acknowledgedAt: nil, resolvedAt: nil, lastPokedAt: nil
        )
        let second = Blocker(
            id: UUID(), requesterId: UUID(), recipientId: request.recipientId, description: "Need an estimate",
            url: nil, createdAt: date("2026-11-12T20:01:00Z"),
            acknowledgedAt: nil, resolvedAt: nil, lastPokedAt: nil
        )
        let quiet = QuietHours(start: 18, end: 10)
        var state = AlertLedger()
        func consume(_ text: String, quietZone: TimeZone = zone) -> [Alert] {
            state.consume([request, second], now: date(text), workZone: zone, quietZone: quietZone, quiet: quiet)
        }
        XCTAssertEqual(consume("2026-11-12T20:01:00Z"), [.newRequest(request), .newRequest(second)])
        XCTAssertEqual(consume("2026-11-12T20:59:00Z"), [])
        XCTAssertEqual(consume("2026-11-12T21:00:00Z"), [.hourly(count: 2)])
        let restored = try JSONDecoder().decode(AlertLedger.self, from: JSONEncoder().encode(state))
        state = restored
        XCTAssertEqual(consume("2026-11-12T21:20:00Z"), [])
        XCTAssertEqual(consume("2026-11-12T22:00:00Z"), [.hourly(count: 2)])
        XCTAssertEqual(consume("2026-11-13T01:00:00Z"), []) // 17:00 in the workspace
        XCTAssertEqual(consume("2026-11-13T17:00:00Z"), []) // 09:00; still quiet
        XCTAssertEqual(consume("2026-11-13T18:00:00Z"), [.hourly(count: 2)])
        XCTAssertEqual(consume("2026-11-13T19:00:00Z", quietZone: TimeZone(identifier: "Asia/Tokyo")!), [])
        XCTAssertEqual(consume("2026-11-14T19:00:00Z"), []) // Saturday
    }

    func testSwiftClientsAgainstRunningServer() async throws {
        guard let base = ProcessInfo.processInfo.environment["BLOCKER_TEST_URL"] else {
            throw XCTSkip("Set BLOCKER_TEST_URL to a disposable Blocker server.")
        }
        let api = try API(base: base)
        let alice = try await api.create(workspace: "Release", name: "Alice", timeZone: "America/Chicago")
        let code = try XCTUnwrap(alice.inviteCode)
        let bob = try await api.join(name: "Bob", code: code)
        XCTAssertNotEqual(alice.userId, bob.userId)
        let bobby = try await api.join(name: "Bobby Chen", code: code)
        let nora = try await api.join(name: "Nóra Reyes", code: code)
        let a = try API(base: base, token: alice.token)
        let b = try API(base: base, token: bob.token)
        let roster = try await a.snapshot().members
        func search(_ query: String) -> RecipientSearch {
            RecipientSearch(members: roster, viewerID: alice.userId, query: query, locale: Locale(identifier: "en_US"))
        }
        XCTAssertFalse(search("").matches.contains { $0.id == alice.userId })
        XCTAssertEqual(search("bo").matches.map(\.id), [bob.userId, bobby.userId])
        XCTAssertNil(search("bo").unambiguousMatch)
        XCTAssertEqual(search("bob").unambiguousMatch?.id, bob.userId)
        XCTAssertEqual(search("re nOr").unambiguousMatch?.id, nora.userId)
        XCTAssertTrue(search("nobody").matches.isEmpty)
        let link = "https://example.test/issues/11"
        let item = try await a.send(to: bob.userId, description: "Need approval", url: link)
        let incoming = try await b.snapshot()
        XCTAssertEqual(incoming.open.first?.id, item.id)
        XCTAssertEqual(incoming.open.first?.url, link)
        let destination = NotificationDestination(
            workspaceID: bob.workspaceId, recipientID: bob.userId, blockerID: item.id
        )
        XCTAssertEqual(NotificationDestination(userInfo: destination.userInfo), destination)
        XCTAssertEqual(destination.blocker(in: incoming)?.id, item.id)
        XCTAssertEqual(AttentionSummary(snapshot: incoming)?.destination, destination)
        let otherMember = try API(base: base, token: nora.token)
        let otherSnapshot = try await otherMember.snapshot()
        XCTAssertTrue(otherSnapshot.open.contains { $0.id == item.id })
        XCTAssertNil(destination.blocker(in: otherSnapshot))
        XCTAssertNil(AttentionSummary(snapshot: otherSnapshot))
        let wrongWorkspace = NotificationDestination(workspaceID: UUID(), recipientID: bob.userId, blockerID: item.id)
        XCTAssertNil(wrongWorkspace.blocker(in: incoming))
        let summary = NotificationDestination(workspaceID: bob.workspaceId, recipientID: bob.userId)
        XCTAssertEqual(NotificationDestination(userInfo: summary.userInfo), summary)
        XCTAssertNil(summary.blocker(in: incoming))
        var malformed: [String: Any] = destination.userInfo
        malformed["id"] = "not-a-uuid"
        XCTAssertNil(NotificationDestination(userInfo: malformed))
        var alerts = AlertLedger()
        func consume(_ state: Snapshot) -> [Alert] {
            alerts.consume(state.incoming, now: Date(), workZone: .gmt, quietZone: .gmt,
                           quiet: QuietHours(start: 0, end: 0))
        }
        XCTAssertEqual(consume(incoming), [.newRequest(item)])
        XCTAssertEqual(consume(incoming), [])
        try await a.act(.poke, on: item.id)
        let poked = try await b.snapshot()
        XCTAssertEqual(consume(poked), [.poke(try XCTUnwrap(poked.incoming.first))])
        let acknowledgement = try await b.act(.acknowledge, on: item.id)
        var localInbox = poked
        localInbox.apply(acknowledgement)
        XCTAssertNotNil(localInbox.incoming.first?.acknowledgedAt)
        XCTAssertNil(AttentionSummary(snapshot: localInbox))
        localInbox.apply(try XCTUnwrap(poked.open.first))
        XCTAssertEqual(localInbox.incoming.first?.acknowledgedAt, acknowledgement.acknowledgedAt)
        let sent = try await a.snapshot()
        XCTAssertNotNil(sent.open.first?.acknowledgedAt)
        let resolution = try await a.act(.resolve, on: item.id)
        var localOutbox = sent
        localOutbox.apply(resolution)
        localOutbox.apply(acknowledgement)
        XCTAssertTrue(localOutbox.outgoing.isEmpty)
        XCTAssertEqual(localOutbox.recentResolved.first?.resolvedAt, resolution.resolvedAt)
        let resolved = try await b.snapshot()
        XCTAssertEqual(resolved.open.count, 0)
        XCTAssertEqual(resolved.recentResolved.first?.id, item.id)
        XCTAssertNotNil(destination.blocker(in: resolved)?.resolvedAt)
        let report = try await a.report()
        XCTAssertEqual(report.sources.first?.blocker.id, item.id)
        XCTAssertEqual(report.totals.sentAckCount, 1)

        let first = try await a.send(to: bob.userId, description: "Need a review", url: "")
        let second = try await otherMember.send(to: bob.userId, description: "Need an estimate", url: "")
        let queued = try await b.snapshot()
        XCTAssertEqual(AttentionSummary(snapshot: queued)?.count, 2)
        XCTAssertEqual(AttentionSummary(snapshot: queued)?.destination, summary)
        try await a.act(.resolve, on: first.id)
        let remaining = try await b.snapshot()
        XCTAssertEqual(AttentionSummary(snapshot: remaining)?.destination.blockerID, second.id)
        try await otherMember.act(.resolve, on: second.id)
        let clear = try await b.snapshot()
        XCTAssertNil(AttentionSummary(snapshot: clear))
    }
}
