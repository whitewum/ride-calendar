import Foundation

struct Activity: Codable, Identifiable {
    let id: Int64
    let startDateLocal: String
    var startDate: Date? = nil
    let sportType: String
    let movingTime: Int
    let trainer: Bool?

    var isRide: Bool {
        ["Ride", "VirtualRide", "MountainBikeRide", "GravelRide", "EBikeRide", "EMountainBikeRide", "Velomobile", "Handcycle"].contains(sportType)
    }

    var isIndoorRide: Bool { sportType == "VirtualRide" || (isRide && trainer == true) }
    var dayKey: String { String(startDateLocal.prefix(10)) }

    enum CodingKeys: String, CodingKey {
        case id, trainer
        case startDateLocal = "start_date_local"
        case startDate = "start_date"
        case sportType = "sport_type"
        case movingTime = "moving_time"
    }
}

struct TrainingCalendar {
    let today: Date
    var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        return calendar
    }()

    var weekStart: Date { calendar.dateInterval(of: .weekOfYear, for: today)!.start }

    func weeks(limit: Int, oldestDay: String?) -> [Date] {
        var count = limit
        if count == 0 {
            guard let oldestDay, let date = date(for: oldestDay) else { return [weekStart] }
            let oldestWeek = calendar.dateInterval(of: .weekOfYear, for: date)!.start
            count = max(1, (calendar.dateComponents([.weekOfYear], from: oldestWeek, to: weekStart).weekOfYear ?? 0) + 1)
        }
        return (0..<count).map { calendar.date(byAdding: .weekOfYear, value: -$0, to: weekStart)! }
    }

    func days(in week: Date) -> [Date] {
        (0..<7).map { calendar.date(byAdding: .day, value: $0, to: week)! }
    }

    func historyCutoff(weeks: Int) -> Date? {
        guard weeks > 0 else { return nil }
        let firstWeek = calendar.date(byAdding: .weekOfYear, value: 1 - weeks, to: weekStart)!
        return calendar.date(byAdding: .day, value: -2, to: firstWeek)
    }

    private func date(for key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    func key(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    func thisWeek(_ activities: [Activity]) -> [Activity] {
        let firstDay = key(weekStart)
        let currentDay = key(today)
        return activities.filter { $0.dayKey >= firstDay && $0.dayKey <= currentDay }
    }

    func daysSinceLastRide(_ activities: [Activity]) -> Int? {
        guard let key = activities.filter({ $0.isRide && $0.dayKey <= key(today) }).map(\.dayKey).max() else {
            return nil
        }
        guard let date = date(for: key) else { return nil }
        return calendar.dateComponents([.day], from: date, to: calendar.startOfDay(for: today)).day
    }

    var demo: [Activity] {
        [(0, 23, "VirtualRide"), (0, 17, "VirtualRide"), (2, 40, "Ride"), (4, 24, "Run"), (7, 55, "VirtualRide"),
         (9, 30, "VirtualRide"), (13, 30, "Walk"), (15, 40, "Ride"), (19, 45, "VirtualRide"),
         (22, 35, "VirtualRide")].enumerated().map { index, entry in
            let (daysAgo, minutes, sport) = entry
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: today)!
            return Activity(id: Int64(index), startDateLocal: key(date), sportType: sport,
                            movingTime: minutes * 60, trainer: sport == "VirtualRide")
        }
    }
}
