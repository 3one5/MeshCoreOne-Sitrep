import Foundation

/// A JS8Spotter MCForm: multiple-choice questions answered with one character each,
/// plus bracketed fill-in fields such as `GR[DM79]`.
///
/// Definitions mirror the SitRepNet form files (sitrepnet.com/mcforms/MCFnnn.txt,
/// by KN4AM). Option wording is kept in English to match the forms on the air.
public struct MCForm: Sendable, Equatable, Identifiable {
  public struct Option: Sendable, Equatable, Identifiable {
    public let code: Character
    public let label: String
    public var id: Character { code }
  }

  public struct Question: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let options: [Option]
    /// Code pre-selected in the composer (the form's `*` default where it has one).
    public let defaultCode: Character

    public func option(for code: Character) -> Option? {
      options.first { $0.code == code }
    }
  }

  public struct Field: Sendable, Equatable, Identifiable {
    /// Two-letter tag, e.g. `GR`.
    public let tag: String
    public let title: String
    public let maxLength: Int?
    public let isRequired: Bool
    public var id: String { tag }
  }

  /// Form number including the `F!` prefix, e.g. `F!309`.
  public let id: String
  public let title: String
  /// Fill-in fields in the order they are transmitted.
  public let fields: [Field]
  /// Questions in the order their answers are transmitted.
  public let questions: [Question]

  public func question(_ id: String) -> Question? {
    questions.first { $0.id == id }
  }

  public func answer(to questionID: String, in answers: [Character]) -> Option? {
    guard let index = questions.firstIndex(where: { $0.id == questionID }),
          answers.indices.contains(index) else { return nil }
    return questions[index].option(for: answers[index])
  }
}

// MARK: - Known forms

public extension MCForm {
  /// Forms the app can compose and map.
  static let all: [MCForm] = [mapPin, basicCheckIn]

  static func known(_ id: String) -> MCForm? {
    all.first { $0.id == id.uppercased() }
  }

  /// F!309 Map Pin Report: a situation or incident placed on a grid square.
  static let mapPin = MCForm(
    id: "F!309",
    title: "Map Pin Report",
    fields: [
      Field(tag: "DS", title: "Brief description", maxLength: 15, isRequired: false),
      Field(tag: "GR", title: "Grid square", maxLength: 10, isRequired: true),
    ],
    questions: [
      Question(id: "area", title: "Affected Area", options: [
        Option(code: "1", label: "This grid square"),
        Option(code: "2", label: "City or county"),
        Option(code: "3", label: "State"),
        Option(code: "4", label: "Region"),
      ], defaultCode: "1"),
      Question(id: "category", title: "Category", options: [
        Option(code: "1", label: "Severe weather"),
        Option(code: "2", label: "Flood"),
        Option(code: "3", label: "Earthquake"),
        Option(code: "4", label: "Tsunami"),
        Option(code: "5", label: "Fire"),
        Option(code: "6", label: "Civil disturbance"),
        Option(code: "7", label: "Terrorism"),
        Option(code: "8", label: "Power failure"),
        Option(code: "9", label: "Internet/cellphone outage"),
        Option(code: "A", label: "Water"),
        Option(code: "B", label: "Food"),
        Option(code: "C", label: "Fuel"),
        Option(code: "D", label: "Transportation/roads/bridges"),
        Option(code: "E", label: "Supply chain"),
        Option(code: "F", label: "Evacuation"),
        Option(code: "G", label: "Medical"),
        Option(code: "H", label: "Financial"),
        Option(code: "J", label: "Political"),
        Option(code: "K", label: "Foreign involvement"),
        Option(code: "L", label: "Other"),
      ], defaultCode: "L"),
      Question(id: "severity", title: "Severity", options: [
        Option(code: "1", label: "Minor/limited"),
        Option(code: "2", label: "Moderate"),
        Option(code: "3", label: "Severe"),
        Option(code: "4", label: "Major/catastrophic"),
        Option(code: "5", label: "Unknown or N/A"),
      ], defaultCode: "2"),
      Question(id: "timeframe", title: "Time Frame", options: [
        Option(code: "1", label: "General/unknown/not applicable"),
        Option(code: "2", label: "Anticipated within a week or month"),
        Option(code: "3", label: "Imminent (hours to days)"),
        Option(code: "4", label: "Currently happening/ongoing"),
        Option(code: "5", label: "Chronic"),
      ], defaultCode: "4"),
      Question(id: "status", title: "Current Status", options: [
        Option(code: "1", label: "New"),
        Option(code: "2", label: "Ongoing and deteriorating"),
        Option(code: "3", label: "Ongoing and improving"),
        Option(code: "4", label: "Resolved"),
        Option(code: "5", label: "Unknown"),
      ], defaultCode: "1"),
      Question(id: "expiration", title: "Report Expires", options: [
        Option(code: "0", label: "Never"),
        Option(code: "1", label: "24 hours"),
        Option(code: "2", label: "48 hours"),
        Option(code: "3", label: "3 days"),
        Option(code: "4", label: "1 week"),
        Option(code: "5", label: "2 weeks"),
      ], defaultCode: "2"),
    ]
  )

  /// F!104 @SITREP Basic Check-in: a station's overall status at its location.
  static let basicCheckIn = MCForm(
    id: "F!104",
    title: "Basic Check-in",
    fields: [
      Field(tag: "FM", title: "Other relevant reports", maxLength: 20, isRequired: false),
      Field(tag: "ST", title: "State (2-letter code)", maxLength: 2, isRequired: false),
      Field(tag: "GR", title: "Grid square", maxLength: 10, isRequired: true),
    ],
    questions: [
      Question(id: "status", title: "Current Status", options: [
        Option(code: "1", label: "Green: all normal, nothing to report"),
        Option(code: "2", label: "Yellow: under control, but degraded"),
        Option(code: "3", label: "Red: significant current problems"),
      ], defaultCode: "1"),
      Question(id: "situation", title: "Situation Report", options: [
        Option(code: "0", label: "Nothing significant to report"),
        Option(code: "E", label: "Situation report active (see F!304)"),
        Option(code: "P", label: "Power stability report active (see F!306)"),
      ], defaultCode: "0"),
      Question(id: "awareness", title: "Awareness/Alert Report", options: [
        Option(code: "0", label: "Nothing significant to report"),
        Option(code: "E", label: "Awareness/alert report active (see F!305)"),
      ], defaultCode: "0"),
    ]
  )
}

// MARK: - F!309 helpers

public extension MCForm {
  /// F!309 expiration answer → lifetime. `nil` means the report never expires.
  static func mapPinLifetime(forExpirationCode code: Character) -> TimeInterval? {
    let day: TimeInterval = 24 * 60 * 60
    switch code {
    case "1": return day
    case "2": return 2 * day
    case "3": return 3 * day
    case "4": return 7 * day
    case "5": return 14 * day
    default: return nil
    }
  }
}
