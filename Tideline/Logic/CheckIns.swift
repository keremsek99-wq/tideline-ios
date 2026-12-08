import Foundation
import UserNotifications

/// One logged week: where the hours actually went, by task id.
struct CheckIn: Codable, Hashable, Identifiable {
    var weekStart: Date
    var hours: [String: Double]
    var id: Date { weekStart }

    /// Monday 00:00 of the week containing `date`, in the user's calendar time zone.
    static func weekStart(of date: Date = .now) -> Date {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        return calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date
    }
}

/// The optional Monday-morning nudge to log the week. Local only: no server, no push token.
enum WeeklyReminder {
    static let identifier = "weekly-checkin"
    private static let key = "weeklyReminder"

    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }

    /// Asks for permission if needed and schedules the reminder. Returns false if notifications are off.
    static func enable() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else {
            UserDefaults.standard.set(false, forKey: key)
            return false
        }
        let content = UNMutableNotificationContent()
        content.title = "Week check"
        content.body = "Where did your hours go? Log the week and see how your island moved."
        var when = DateComponents()
        when.weekday = 2
        when.hour = 9
        let request = UNNotificationRequest(
            identifier: identifier, content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: true)
        )
        do {
            try await center.add(request)
        } catch {
            return false
        }
        UserDefaults.standard.set(true, forKey: key)
        return true
    }

    static func disable() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
        UserDefaults.standard.set(false, forKey: key)
    }
}

/// A local reminder each morning at 9:00 that a new tide duel is up.
enum DuelReminder {
    static let identifier = "daily-duel"
    private static let key = "duelReminder"

    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }

    static func enable() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else {
            UserDefaults.standard.set(false, forKey: key)
            return false
        }
        let content = UNMutableNotificationContent()
        content.title = "Today's tide duel"
        content.body = "Five new rounds. Which tasks stay dry longer?"
        var when = DateComponents()
        when.hour = 9
        let request = UNNotificationRequest(
            identifier: identifier, content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: true)
        )
        do {
            try await center.add(request)
        } catch {
            return false
        }
        UserDefaults.standard.set(true, forKey: key)
        return true
    }

    static func disable() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
        UserDefaults.standard.set(false, forKey: key)
    }
}
