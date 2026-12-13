import Foundation

/// Compact text formats for TAK data on the private iTAKdata channel.
///
/// The sender is the MeshCore channel sender, so it isn't repeated in the text.
/// - Position: `P1 <lat> <lon>[ a<altitude m>][ c<course °>][ s<speed m/s>]`,
///   e.g. `P1 39.73912 -104.99021 a1609 c270 s1.2`
/// - Marker: `M1 <lat> <lon> <CoT type> <name>`, e.g. `M1 39.50000 -105.10000 a-h-G Downed tree`
///
/// Five decimal places is about 1 m. The `1` is a format version so later versions can
/// add fields without older apps misreading them.
enum TAKMeshCodec {
  struct Position: Equatable {
    var latitude: Double
    var longitude: Double
    var altitude: Int?
    var course: Int?
    var speed: Double?
  }

  struct Marker: Equatable {
    var latitude: Double
    var longitude: Double
    var type: String
    var name: String
  }

  private static let positionTag = "P1"
  private static let markerTag = "M1"
  private static let maxMarkerNameLength = 40

  // MARK: Position

  static func encode(_ position: Position) -> String {
    var parts = [positionTag, coordinate(position.latitude), coordinate(position.longitude)]
    if let altitude = position.altitude { parts.append("a\(altitude)") }
    if let course = position.course { parts.append("c\(course)") }
    if let speed = position.speed { parts.append("s" + String(format: "%.1f", speed)) }
    return parts.joined(separator: " ")
  }

  static func decodePosition(_ text: String) -> Position? {
    let parts = text.trimmingCharacters(in: .whitespaces).split(separator: " ").map(String.init)
    guard parts.count >= 3, parts[0] == positionTag,
          let latitude = Double(parts[1]), let longitude = Double(parts[2]),
          isValid(latitude: latitude, longitude: longitude) else { return nil }
    var position = Position(latitude: latitude, longitude: longitude)
    for part in parts.dropFirst(3) {
      guard let key = part.first else { continue }
      let value = String(part.dropFirst())
      switch key {
      case "a": position.altitude = Int(value)
      case "c": position.course = Int(value)
      case "s": position.speed = Double(value)
      default: break // fields from a newer version
      }
    }
    return position
  }

  // MARK: Marker

  static func encode(_ marker: Marker) -> String {
    let type = marker.type.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    let name = String(marker.name.replacingOccurrences(of: "\n", with: " ").prefix(maxMarkerNameLength))
    return [markerTag, coordinate(marker.latitude), coordinate(marker.longitude), type.isEmpty ? "u-d-p" : type, name]
      .joined(separator: " ")
      .trimmingCharacters(in: .whitespaces)
  }

  static func decodeMarker(_ text: String) -> Marker? {
    let parts = text.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 4).map(String.init)
    guard parts.count >= 4, parts[0] == markerTag,
          let latitude = Double(parts[1]), let longitude = Double(parts[2]),
          isValid(latitude: latitude, longitude: longitude) else { return nil }
    return Marker(latitude: latitude, longitude: longitude, type: parts[3], name: parts.count > 4 ? parts[4] : "")
  }

  // MARK: Chat

  /// Splits chat text into pieces of at most `maxBytes` UTF-8 bytes, breaking at spaces
  /// where possible. MeshCore channel messages are short, and long iTAK messages would
  /// otherwise be rejected.
  static func chatChunks(_ text: String, maxBytes: Int) -> [String] {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard maxBytes > 0, !trimmed.isEmpty else { return [] }
    var chunks: [String] = []
    var current = ""
    for word in trimmed.split(separator: " ", omittingEmptySubsequences: true).map(String.init) {
      let candidate = current.isEmpty ? word : current + " " + word
      if candidate.utf8.count <= maxBytes {
        current = candidate
        continue
      }
      if !current.isEmpty {
        chunks.append(current)
        current = ""
      }
      // A single word longer than the limit is cut by characters.
      var remainder = word
      while remainder.utf8.count > maxBytes {
        var piece = ""
        for character in remainder {
          if (piece + String(character)).utf8.count > maxBytes { break }
          piece.append(character)
        }
        // Never stall on a character wider than the limit.
        if piece.isEmpty, let first = remainder.first { piece = String(first) }
        chunks.append(piece)
        remainder = String(remainder.dropFirst(piece.count))
      }
      current = remainder
    }
    if !current.isEmpty { chunks.append(current) }
    return chunks
  }

  // MARK: Helpers

  private static func coordinate(_ value: Double) -> String {
    String(format: "%.5f", value)
  }

  private static func isValid(latitude: Double, longitude: Double) -> Bool {
    (-90...90).contains(latitude) && (-180...180).contains(longitude) && !(latitude == 0 && longitude == 0)
  }
}
