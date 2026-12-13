import AppKit
import Foundation
import Network
import Security

struct StravaError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct StravaSession: Codable {
    let clientID: String
    let clientSecret: String
    var token: StravaToken
    var athleteID: Int64?
}

struct StravaToken: Codable {
    let accessToken: String
    let refreshToken: String
    let expiresAt: Int
    let athlete: Athlete?

    struct Athlete: Codable {
        let id: Int64
    }

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresAt = "expires_at"
        case athlete
    }
}

enum SessionKeychain {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "local.ridecalendar.strava",
         kSecAttrAccount as String: "owner"]
    }

    static func load() throws -> StravaSession? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = result as? Data else { throw StravaError("无法读取钥匙串里的 Strava 授权。") }
        return try JSONDecoder().decode(StravaSession.self, from: data)
    }

    static func save(_ session: StravaSession) throws {
        let data = try JSONEncoder().encode(session)
        let attributes = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            try check(SecItemAdd(query.merging(attributes) { current, _ in current } as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw StravaError("钥匙串操作失败（\(status)）。") }
    }
}

enum StravaAPI {
    static func token(clientID: String, secret: String, parameters: [String: String]) async throws -> StravaToken {
        var body = URLComponents()
        body.queryItems = parameters.merging(["client_id": clientID, "client_secret": secret]) { current, _ in current }
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: URL(string: "https://www.strava.com/oauth/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data((body.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        return try await fetch(request, as: StravaToken.self)
    }

    static func athleteID(token: String) async throws -> Int64 {
        var request = URLRequest(url: URL(string: "https://www.strava.com/api/v3/athlete")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return try await fetch(request, as: StravaToken.Athlete.self).id
    }

    static func activities(token: String, after: Date?) async throws -> [Activity] {
        var all: [Activity] = []
        var page = 1
        while true {
            var url = URLComponents(string: "https://www.strava.com/api/v3/athlete/activities")!
            url.queryItems = [
                URLQueryItem(name: "per_page", value: "200"),
                URLQueryItem(name: "page", value: String(page))
            ]
            if let after {
                url.queryItems?.append(URLQueryItem(name: "after", value: String(Int(after.timeIntervalSince1970))))
            }
            var request = URLRequest(url: url.url!)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let batch = try await fetch(request, as: [Activity].self)
            all.append(contentsOf: batch)
            if batch.isEmpty {
                var seen: Set<Int64> = []
                return all.filter { seen.insert($0.id).inserted }
            }
            page += 1
        }
    }

    private struct APIError: Decodable {
        struct Detail: Decodable {
            let field: String?
        }
        let errors: [Detail]?
    }

    private static func fetch<T: Decodable>(_ original: URLRequest, as type: T.Type) async throws -> T {
        var request = original
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw StravaError("无法确认 Strava 的响应。") }
        guard (200..<300).contains(response.statusCode) else {
            switch response.statusCode {
            case 400, 401, 403:
                let fields = (try? JSONDecoder().decode(APIError.self, from: data).errors) ?? []
                if fields.contains(where: { $0.field == "client_secret" }) {
                    throw StravaError("Strava 拒绝了客户端密钥。请从「客户端密钥」一行重新复制。")
                }
                if fields.contains(where: { $0.field == "client_id" }) {
                    throw StravaError("Strava 拒绝了客户 ID。请核对它和客户端密钥来自同一个 API 应用。")
                }
                if fields.contains(where: { $0.field == "code" }) {
                    throw StravaError("Strava 授权码已过期或无效。请重新打开浏览器授权。")
                }
                let stage = request.url?.path == "/oauth/token" ? "授权换取令牌" : "读取活动"
                throw StravaError("Strava 在「\(stage)」时返回错误 \(response.statusCode)。")
            case 429: throw StravaError("Strava 请求次数达到上限，请稍后同步。")
            default: throw StravaError("Strava 请求失败（\(response.statusCode)）。")
            }
        }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(type, from: data)
        } catch {
            throw StravaError("无法读取 Strava 返回的数据。")
        }
    }
}

final class StravaCallback: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.ridecalendar.oauth")
    private let state = UUID().uuidString
    private var listener: NWListener?
    private var continuation: CheckedContinuation<String, Error>?

    func authorize(clientID: String) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                self.continuation = continuation
                do {
                    let parameters = NWParameters.tcp
                    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
                    let listener = try NWListener(using: parameters)
                    self.listener = listener
                    listener.stateUpdateHandler = { [weak self] status in
                        guard let self else { return }
                        switch status {
                        case .ready:
                            if let port = self.listener?.port { self.openBrowser(clientID: clientID, port: port) }
                        case .failed:
                            self.finish(.failure(StravaError("无法开启本地授权入口。")))
                        default: break
                        }
                    }
                    listener.newConnectionHandler = { [weak self] connection in
                        guard let self else { connection.cancel(); return }
                        connection.start(queue: self.queue)
                        self.receive(connection, buffer: Data())
                        self.queue.asyncAfter(deadline: .now() + 10) { connection.cancel() }
                    }
                    listener.start(queue: self.queue)
                    self.queue.asyncAfter(deadline: .now() + 180) { [weak self] in
                        self?.finish(.failure(StravaError("授权等待超时，可以重新连接。")))
                    }
                } catch {
                    self.finish(.failure(error))
                }
            }
        }
    }

    private func openBrowser(clientID: String, port: NWEndpoint.Port) {
        var url = URLComponents(string: "https://www.strava.com/oauth/authorize")!
        url.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: "http://127.0.0.1:\(port.rawValue)/callback"),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "activity:read_all"),
            URLQueryItem(name: "approval_prompt", value: "force"),
            URLQueryItem(name: "state", value: state)
        ]
        let destination = url.url!
        DispatchQueue.main.async {
            if !NSWorkspace.shared.open(destination) {
                self.queue.async { self.finish(.failure(StravaError("无法打开 Strava 授权网页。"))) }
            }
        }
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, complete, error in
            guard let self, error == nil else { connection.cancel(); return }
            var request = buffer
            if let data { request.append(data) }
            if let lineEnd = request.range(of: Data([13, 10])) {
                self.handle(connection, requestLine: String(decoding: request[..<lineEnd.lowerBound], as: UTF8.self))
            } else if complete || request.count >= 8192 {
                connection.cancel()
            } else {
                self.receive(connection, buffer: request)
            }
        }
    }

    private func handle(_ connection: NWConnection, requestLine: String) {
        let fields = requestLine.split(separator: " ")
        guard fields.count == 3, fields[0] == "GET",
              let url = URLComponents(string: String(fields[1])), url.path == "/callback",
              url.queryItems?.first(where: { $0.name == "state" })?.value == state else {
            respond(connection, status: "404 Not Found", message: "授权页面不存在。")
            return
        }
        let items = url.queryItems ?? []
        let scopes = items.first(where: { $0.name == "scope" })?.value?.split(separator: ",") ?? []
        if let code = items.first(where: { $0.name == "code" })?.value,
           scopes.contains(where: { $0 == "activity:read_all" || $0 == "activity:read" }) {
            respond(connection, status: "200 OK", message: "已收到 Strava 授权，请返回 Mac 上的骑行日历。")
            finish(.success(code))
        } else {
            respond(connection, status: "200 OK", message: "未获得活动读取权限，请返回骑行日历重新连接。")
            finish(.failure(StravaError("未获得 Strava 活动读取权限。")))
        }
    }

    private func respond(_ connection: NWConnection, status: String, message: String) {
        let body = Data("<!doctype html><meta charset=utf-8><title>骑行日历</title><p>\(message)</p>".utf8)
        let headers = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(headers.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }

    private func finish(_ result: Result<String, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        listener?.stateUpdateHandler = nil
        listener?.cancel()
        listener = nil
        continuation.resume(with: result)
    }
}
