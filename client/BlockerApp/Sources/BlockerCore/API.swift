import Foundation
#if canImport(Security) && canImport(CryptoKit)
import CryptoKit
import Security
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum BlockerAction: String {
    case acknowledge, resolve, poke
}

public struct APIError: LocalizedError {
    public let status: Int
    public let message: String
    public let retryAfter: Int?
    public var errorDescription: String? { message }
}

private final class ConnectionPolicy: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let pinnedHost: String?
    let fingerprint: String?

    init(pinnedHost: String?, fingerprint: String?) {
        self.pinnedHost = pinnedHost
        self.fingerprint = fingerprint
    }

    #if canImport(Security) && canImport(CryptoKit)
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard let fingerprint, let pinnedHost else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              space.host.lowercased() == pinnedHost, space.port == WorkspaceInvite.localPort,
              let trust = space.serverTrust,
              let cert = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        let hash = SHA256.hash(data: SecCertificateCopyData(cert) as Data)
        let actual = Data(hash).base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        // For this connection the invite pins the leaf certificate, rather than a public CA.
        guard actual == fingerprint else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
    #endif

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private final class Transport: @unchecked Sendable {
    let session: URLSession

    init(pinnedHost: String? = nil, fingerprint: String? = nil) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 10
        config.httpShouldSetCookies = false
        config.urlCache = nil
        session = URLSession(configuration: config,
                             delegate: ConnectionPolicy(pinnedHost: pinnedHost, fingerprint: fingerprint), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }
}

public struct API {
    private struct ErrorBody: Decodable { let error: String }
    private struct OK: Decodable { let ok: Bool }
    public static let defaultBase = "http://localhost:4317"
    private static let standard = Transport()
    private let transport: Transport
    private let base: URL
    private let token: String?

    public init(base: String, token: String? = nil, fingerprint: String? = nil) throws {
        guard let parts = URLComponents(string: base.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = parts.scheme?.lowercased(),
              let host = parts.host?.lowercased(),
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/",
              let port = parts.port, (1...65535).contains(port),
              (fingerprint == nil && scheme == "http" && ["localhost", "127.0.0.1"].contains(host))
                  || (fingerprint == nil && scheme == "https" && port == WorkspaceInvite.tailnetPort && WorkspaceInvite.isTailnetHost(host))
                  || (scheme == "https" && port == WorkspaceInvite.localPort && WorkspaceInvite.isLocalHost(host)
                      && fingerprint.map({ WorkspaceInvite.isBase64URL($0, length: 43) }) == true)
        else {
            throw APIError(status: 0, message: "Use a local server URL or paste the full workspace invite code.", retryAfter: nil)
        }
        var verified = URLComponents()
        verified.scheme = scheme
        verified.host = host
        verified.port = port
        guard let url = verified.url else { throw URLError(.badURL) }
        self.base = url
        self.token = token
        #if canImport(Security) && canImport(CryptoKit)
        transport = fingerprint.map { Transport(pinnedHost: host, fingerprint: $0) } ?? Self.standard
        #else
        guard fingerprint == nil else { throw URLError(.unsupportedURL) }
        transport = Self.standard
        #endif
    }

    public func create(workspace: String, name: String, timeZone: String) async throws -> SessionResponse {
        try await send("POST", "workspaces", [
            "workspaceName": workspace, "displayName": name, "timeZone": timeZone
        ])
    }

    public func join(name: String, code: String) async throws -> SessionResponse {
        try await send("POST", "join", ["displayName": name, "code": code])
    }

    public func snapshot() async throws -> Snapshot { try await send("GET", "snapshot") }
    public func report() async throws -> WeeklyReport { try await send("GET", "report") }
    public func rotateInvite() async throws -> Invite { try await send("POST", "invite", [:]) }
    public func setLocalSharing(_ enabled: Bool) async throws -> LocalShare {
        try await send(enabled ? "POST" : "DELETE", "lan", enabled ? [:] : nil)
    }

    public func revokeInvite() async throws { let _: OK = try await send("DELETE", "invite") }

    public func send(to recipient: UUID, description: String, url: String) async throws -> Blocker {
        try await send("POST", "blockers", [
            "recipientId": recipient.uuidString.lowercased(), "description": description, "url": url
        ])
    }

    @discardableResult
    public func act(_ action: BlockerAction, on id: UUID) async throws -> Blocker {
        try await send("POST", "blockers/\(id.uuidString.lowercased())/\(action.rawValue)", [:])
    }

    private func send<T: Decodable>(_ method: String, _ path: String, _ body: [String: String]? = nil) async throws -> T {
        var request = URLRequest(url: base.appendingPathComponent("api").appendingPathComponent(path))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await transport.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? decoder.decode(ErrorBody.self, from: data).error) ?? "The server returned an unexpected response."
            let retry = http.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0) }
            throw APIError(status: http.statusCode, message: message, retryAfter: retry)
        }
        return try decoder.decode(T.self, from: data)
    }
}
