import AppKit
import Foundation

@MainActor
final class RideStore: ObservableObject {
    @Published private(set) var activities: [Activity] = []
    @Published private(set) var lastSync: Date?
    @Published private(set) var connected = false
    @Published private(set) var busy = false
    @Published private(set) var loadingHistory = false
    @Published private(set) var historyWeeks = UserDefaults.standard.object(forKey: "historyWeeks") as? Int ?? 12
    static let historyOptions = [(4, "最近 4 周"), (12, "最近 12 周"), (26, "最近 26 周"), (52, "最近 52 周"), (0, "全部历史")]
    var historyLabel: String { Self.historyOptions.first(where: { $0.0 == historyWeeks })?.1 ?? "训练历史" }
    @Published private(set) var error: String?
    @Published private(set) var now = Date()
    @Published var rideGoal = UserDefaults.standard.object(forKey: "rideGoal") as? Int ?? 3 {
        didSet { UserDefaults.standard.set(rideGoal, forKey: "rideGoal") }
    }

    private var session: StravaSession?
    private var cachedHistoryWeeks: Int?
    private var cachedHistorySync: Date?
    private var queuedHistorySync = false
    private let cacheURL = URL.applicationSupportDirectory
        .appending(path: "RideCalendar", directoryHint: .isDirectory)
        .appending(path: "activity-cache.json")
    var trainingLogURL: URL {
        if let athleteID = session?.athleteID ?? session?.token.athlete?.id {
            return URL(string: "https://www.strava.com/athletes/\(athleteID)/training/log")!
        }
        return URL(string: "https://www.strava.com/athlete/training/log")!
    }

    private struct Cache: Codable {
        let athleteClientID: String
        let activities: [Activity]
        let lastSync: Date
        let historyWeeks: Int?
        let historySync: Date?
    }

    func restore() {
        do {
            session = try SessionKeychain.load()
            connected = session != nil
            if let session, let data = try? Data(contentsOf: cacheURL),
               let cache = try? JSONDecoder().decode(Cache.self, from: data),
               cache.athleteClientID == session.clientID {
                activities = cache.activities
                lastSync = cache.lastSync
                cachedHistoryWeeks = cache.historyWeeks
                cachedHistorySync = cache.historySync
            }
        } catch {
            self.error = error.localizedDescription
        }
        tick()
    }

    func tick() {
        now = Date()
        let due = lastSync.map { now.timeIntervalSince($0) >= 3600 } ?? true
        let readyToRetry = lastAttempt.map { now.timeIntervalSince($0) >= 900 } ?? true
        if connected && (due || needsHistory) && readyToRetry {
            Task { await sync() }
        }
    }

    func setHistoryWeeks(_ weeks: Int) {
        guard Self.historyOptions.contains(where: { $0.0 == weeks }), historyWeeks != weeks else { return }
        historyWeeks = weeks
        UserDefaults.standard.set(weeks, forKey: "historyWeeks")
        guard connected, needsHistory else { return }
        if busy {
            queuedHistorySync = true
        } else {
            Task { await sync() }
        }
    }

    private var needsHistory: Bool {
        guard let cachedHistoryWeeks else { return true }
        return cachedHistoryWeeks != 0 && (historyWeeks == 0 || cachedHistoryWeeks < historyWeeks)
    }

    func connect(clientID: String, clientSecret: String) async {
        guard !busy else { return }
        let clientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let clientSecret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let identifier = Int64(clientID), identifier > 0 else {
            error = "客户 ID 应是 Strava API 设置中显示的数字。"
            return
        }
        guard !clientSecret.isEmpty, !clientSecret.contains("*") else {
            error = "请在 Strava 的「客户端密钥」一行点「显示」，再复制真实密钥。"
            return
        }
        busy = true
        error = nil
        do {
            let callback = StravaCallback()
            let code = try await callback.authorize(clientID: clientID)
            let token = try await StravaAPI.token(clientID: clientID, secret: clientSecret,
                                                parameters: ["code": code, "grant_type": "authorization_code"])
            let authorized = StravaSession(clientID: clientID, clientSecret: clientSecret, token: token,
                                           athleteID: token.athlete?.id)
            try SessionKeychain.save(authorized)
            session = authorized
            connected = true
        } catch {
            self.error = error.localizedDescription
        }
        busy = false
        if error == nil { await sync() }
    }

    private var lastAttempt: Date?
    func sync(forceHistory: Bool = false) async {
        guard !busy, var session else { return }
        busy = true
        error = nil
        lastAttempt = Date()
        let renewHistory = forceHistory || needsHistory || cachedHistorySync.map { Date().timeIntervalSince($0) >= 7 * 86400 } != false
        let requestedWeeks = needsHistory ? historyWeeks : (cachedHistoryWeeks ?? historyWeeks)
        loadingHistory = renewHistory
        defer {
            busy = false
            loadingHistory = false
            if queuedHistorySync {
                queuedHistorySync = false
                if needsHistory { Task { await sync() } }
            }
        }
        do {
            if Date().timeIntervalSince1970 + 120 >= Double(session.token.expiresAt) {
                if session.athleteID == nil {
                    session.athleteID = session.token.athlete?.id
                }
                session.token = try await StravaAPI.token(clientID: session.clientID, secret: session.clientSecret,
                                                        parameters: ["refresh_token": session.token.refreshToken, "grant_type": "refresh_token"])
                self.session = session
                try SessionKeychain.save(session)
            }
            if session.athleteID == nil {
                session.athleteID = try? await StravaAPI.athleteID(token: session.token.accessToken)
                if session.athleteID != nil {
                    self.session = session
                    try SessionKeychain.save(session)
                }
            }
            let training = TrainingCalendar(today: Date())
            let recent = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) - 35 * 86400)
            let cutoff = renewHistory ? training.historyCutoff(weeks: requestedWeeks) : recent
            let incoming = try await StravaAPI.activities(token: session.token.accessToken, after: cutoff)
            let incomingIDs = Set(incoming.map(\.id))
            let retained = renewHistory ? [] : activities.filter { activity in
                guard !incomingIDs.contains(activity.id) else { return false }
                return activity.startDate.map { $0 <= recent } ?? (activity.dayKey < training.key(recent))
            }
            let cache = Cache(athleteClientID: session.clientID, activities: retained + incoming, lastSync: Date(),
                              historyWeeks: requestedWeeks, historySync: renewHistory ? Date() : cachedHistorySync)
            try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(cache).write(to: cacheURL, options: .atomic)
            activities = cache.activities
            lastSync = cache.lastSync
            cachedHistoryWeeks = cache.historyWeeks
            cachedHistorySync = cache.historySync
            now = cache.lastSync
        } catch {
            self.error = error.localizedDescription
        }
    }

    func disconnect() {
        guard !busy else { return }
        do {
            try SessionKeychain.remove()
            session = nil
            connected = false
            lastSync = nil
            cachedHistoryWeeks = nil
            cachedHistorySync = nil
            activities = []
            error = nil
            if FileManager.default.fileExists(atPath: cacheURL.path) {
                try FileManager.default.removeItem(at: cacheURL)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
