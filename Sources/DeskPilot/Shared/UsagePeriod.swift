import Foundation

enum UsagePeriod: String, CaseIterable {
  case day = "今天"
  case week = "本周"
  case year = "今年"
  case all = "累计"

  static var calendar: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = .current
    c.firstWeekday = 2
    return c
  }
  static func dayID(_ date: Date, _ calendar: Calendar = Self.calendar) -> Int {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return (parts.year ?? 0) * 10000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
  }
  func days(through date: Date) -> ClosedRange<Int> {
    let calendar = Self.calendar
    let today = Self.dayID(date, calendar)
    let first: Int
    switch self {
    case .day: first = today
    case .week:
      first = Self.dayID(calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date, calendar)
    case .year: first = today / 10000 * 10000 + 101
    case .all: first = 0
    }
    return first...today
  }
}
