import Foundation

/// JS8Spotter/SitRepMapper datecode: `#` plus four characters giving the UTC month, day,
/// hour and minute a form was prepared.
///
/// - Month: `A`–`L` = 1–12
/// - Day: `A`–`Z` = 1–26, `0`–`4` = 27–31
/// - Hour: `A`–`X` = 0–23
/// - Minute: two-minute steps, `A`–`Z` = 0–50, `0`–`4` = 52–58 (following the day pattern)
public enum SitRepDatecode {
  private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ01234")

  private static var utcCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
    return calendar
  }

  /// Encodes `date` as `#MDHM` in UTC.
  public static func encode(_ date: Date) -> String {
    let parts = utcCalendar.dateComponents([.month, .day, .hour, .minute], from: date)
    let month = (parts.month ?? 1) - 1
    let day = (parts.day ?? 1) - 1
    let hour = parts.hour ?? 0
    let minute = (parts.minute ?? 0) / 2
    return "#" + String([alphabet[month], alphabet[day], alphabet[hour], alphabet[minute]])
  }

  /// Decodes a datecode (with or without `#`) to the most recent matching UTC date that is
  /// not more than a day after `reference`. The year is not transmitted, so it is inferred.
  public static func decode(_ code: String, reference: Date = Date()) -> Date? {
    let chars = Array(code.uppercased().drop { $0 == "#" })
    guard chars.count == 4,
          let month = alphabet.firstIndex(of: chars[0]), month < 12,
          let day = alphabet.firstIndex(of: chars[1]), day < 31,
          let hour = alphabet.firstIndex(of: chars[2]), hour < 24,
          let minuteStep = alphabet.firstIndex(of: chars[3]), minuteStep < 30 else { return nil }

    let calendar = utcCalendar
    let referenceYear = calendar.component(.year, from: reference)
    let latestAllowed = reference.addingTimeInterval(24 * 60 * 60)
    for year in [referenceYear + 1, referenceYear, referenceYear - 1] {
      let components = DateComponents(
        year: year, month: month + 1, day: day + 1, hour: hour, minute: minuteStep * 2
      )
      guard let date = calendar.date(from: components),
            calendar.component(.day, from: date) == day + 1 else { continue }
      if date <= latestAllowed { return date }
    }
    return nil
  }

  /// True when `code` is a syntactically valid datecode (with or without `#`).
  public static func isValid(_ code: String) -> Bool {
    let chars = Array(code.uppercased().drop { $0 == "#" })
    guard chars.count == 4 else { return false }
    let limits = [12, 31, 24, 30]
    return zip(chars, limits).allSatisfy { char, limit in
      alphabet.firstIndex(of: char).map { $0 < limit } ?? false
    }
  }
}
