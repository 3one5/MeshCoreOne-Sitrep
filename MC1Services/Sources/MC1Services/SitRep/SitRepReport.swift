import Foundation

/// Shared settings for SitRep traffic on MeshCore.
public enum SitRep {
  /// Public hashtag channel the app joins and reads reports from. Anyone who knows the
  /// name can derive its key (sha256("#sitrep")[0..<16]).
  public static let channelName = "#sitrep"

  /// How long an F!104 check-in stays on the map. The form has no expiration question.
  public static let checkInLifetime: TimeInterval = 48 * 60 * 60

  public static func isSitRepChannel(name: String) -> Bool {
    name.caseInsensitiveCompare(channelName) == .orderedSame
  }
}

/// One MCForm report as sent over the air, e.g.
/// `F!309 123422 DS[BRIDGE OUT] GR[DM79LQ] #LLRP`.
///
/// Layout (per the JS8Spotter manual): form ID, a space, one answer character per question,
/// then fill-in fields as `XX[value]`, any free comment, and a `#` datecode in UTC.
public struct SitRepReport: Sendable, Equatable {
  /// Form number including `F!`, upper-cased.
  public let formID: String
  /// One character per question, in form order.
  public let answers: [Character]
  /// Fill-in values by two-letter tag, e.g. `["GR": "DM79LQ"]`.
  public let fields: [String: String]
  /// Text that is neither a field nor the datecode.
  public let comment: String
  /// Datecode including `#`, if present and valid.
  public let datecode: String?

  public init(formID: String, answers: [Character], fields: [String: String], comment: String = "", datecode: String?) {
    self.formID = formID.uppercased()
    self.answers = answers
    self.fields = fields
    self.comment = comment
    self.datecode = datecode
  }

  public var form: MCForm? {
    MCForm.known(formID)
  }

  public var grid: MaidenheadGrid? {
    fields["GR"].flatMap(MaidenheadGrid.init)
  }

  /// True when the answers match a known form's questions and codes.
  public var isValidForKnownForm: Bool {
    guard let form, answers.count == form.questions.count else { return false }
    return zip(form.questions, answers).allSatisfy { $0.option(for: $1) != nil }
  }

  public func answer(to questionID: String) -> MCForm.Option? {
    form?.answer(to: questionID, in: answers)
  }

  /// When the report was prepared, from its datecode.
  public func preparedDate(reference: Date = Date()) -> Date? {
    datecode.flatMap { SitRepDatecode.decode($0, reference: reference) }
  }

  /// When the report should leave the map. `nil` means never.
  /// - Parameter createdAt: Datecode time if available, otherwise when it was received.
  public func expirationDate(createdAt: Date) -> Date? {
    switch formID {
    case MCForm.mapPin.id:
      guard let code = answer(to: "expiration")?.code else { return nil }
      return MCForm.mapPinLifetime(forExpirationCode: code).map { createdAt.addingTimeInterval($0) }
    case MCForm.basicCheckIn.id:
      return createdAt.addingTimeInterval(SitRep.checkInLifetime)
    default:
      return nil
    }
  }

  // MARK: - Encoding

  /// Over-the-air text. Fields are written in the form's order; empty fields are omitted.
  public func encoded() -> String {
    var parts = ["\(formID) \(String(answers))"]
    let order = form?.fields.map(\.tag) ?? fields.keys.sorted()
    for tag in order {
      guard let value = fields[tag]?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { continue }
      parts.append("\(tag)[\(Self.sanitizeFieldValue(value))]")
    }
    if !comment.isEmpty { parts.append(comment) }
    if let datecode { parts.append(datecode) }
    return parts.joined(separator: " ")
  }

  /// Upper-cases and strips characters that would break the `XX[...]` framing or that
  /// JS8Call cannot carry, so a report can be relayed to HF unchanged.
  public static func sanitizeFieldValue(_ value: String, maxLength: Int? = nil) -> String {
    let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .,/-+?!@&'():=")
    var cleaned = String(value.uppercased().filter { allowed.contains($0) })
    if let maxLength, cleaned.count > maxLength {
      cleaned = String(cleaned.prefix(maxLength))
    }
    return cleaned
  }

  // MARK: - Parsing

  /// Parses the first MCForm in `text`. Leading text such as a sender name, `@SITREP`
  /// or `MSG` is ignored. Returns nil when no well-formed `F!nnn answers` is present.
  public static func parse(_ text: String) -> SitRepReport? {
    let chars = Array(text)
    guard let start = formStart(in: chars) else { return nil }

    var index = start + 2
    let formNumber = String(chars[index..<index + 3]).uppercased()
    index += 3

    // At least one space, then the answer characters.
    guard index < chars.count, chars[index] == " " else { return nil }
    while index < chars.count, chars[index] == " " { index += 1 }
    var answers: [Character] = []
    while index < chars.count, chars[index].isASCII, chars[index].isLetter || chars[index].isNumber {
      answers.append(Character(chars[index].uppercased()))
      index += 1
    }
    // An answer run directly followed by "[" is a field tag, not answers.
    if index < chars.count, chars[index] == "[" { return nil }
    guard !answers.isEmpty else { return nil }

    let remainder = String(chars[index...])
    let (fields, afterFields) = extractFields(from: remainder)
    let (datecode, comment) = extractDatecode(from: afterFields)
    return SitRepReport(
      formID: "F!" + formNumber,
      answers: answers,
      fields: fields,
      comment: comment,
      datecode: datecode
    )
  }

  /// Index of `F!` followed by three alphanumerics, at the start or after a space or colon.
  private static func formStart(in chars: [Character]) -> Int? {
    guard chars.count >= 5 else { return nil }
    for index in 0...(chars.count - 5) {
      guard chars[index].uppercased() == "F", chars[index + 1] == "!" else { continue }
      if index > 0, !(chars[index - 1] == " " || chars[index - 1] == ":") { continue }
      let number = chars[(index + 2)...(index + 4)]
      if number.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) { return index }
    }
    return nil
  }

  /// Pulls every `XX[value]` out of `text`, returning the fields and the leftover text.
  private static func extractFields(from text: String) -> ([String: String], String) {
    var fields: [String: String] = [:]
    var leftover = ""
    var chars = Array(text)[...]
    while let open = chars.firstIndex(of: "[") {
      let tagStart = open - 2
      let isTag = tagStart >= chars.startIndex
        && chars[tagStart..<open].allSatisfy { $0.isASCII && $0.isLetter }
        && (tagStart == chars.startIndex || chars[tagStart - 1] == " ")
      guard isTag, let close = chars[open...].firstIndex(of: "]") else {
        leftover += String(chars[...open])
        chars = chars[(open + 1)...]
        continue
      }
      leftover += String(chars[..<tagStart])
      let tag = String(chars[tagStart..<open]).uppercased()
      let value = String(chars[(open + 1)..<close]).trimmingCharacters(in: .whitespaces)
      if fields[tag] == nil { fields[tag] = value }
      chars = chars[(close + 1)...]
    }
    leftover += String(chars)
    return (fields, leftover)
  }

  /// Finds the last valid `#XXXX` token; the rest is the comment.
  private static func extractDatecode(from text: String) -> (String?, String) {
    var tokens = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
    if let index = tokens.lastIndex(where: { $0.hasPrefix("#") && SitRepDatecode.isValid($0) }) {
      let code = tokens.remove(at: index).uppercased()
      return (code, tokens.joined(separator: " "))
    }
    return (nil, tokens.joined(separator: " "))
  }
}
