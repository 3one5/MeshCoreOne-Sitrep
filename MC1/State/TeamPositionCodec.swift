import Foundation

/// Compact text for a team position on the private team channel.
///
/// `P1 <lat> <lon>[ a<altitude m>][ c<course °>][ s<speed m/s>]`,
/// e.g. `P1 39.73912 -104.99021 a1609 c270 s1.2`
///
/// The sender is the MeshCore channel sender, so it isn't repeated in the text. Five decimal
/// places is about 1 m. The `1` is a format version: unknown fields are skipped, so later
/// versions can add some without older apps misreading them.
enum TeamPositionCodec {
  struct Position: Equatable {
    var latitude: Double
    var longitude: Double
    var altitude: Int?
    var course: Int?
    var speed: Double?
  }

  private static let tag = "P1"

  static func encode(_ position: Position) -> String {
    var parts = [tag, coordinate(position.latitude), coordinate(position.longitude)]
    if let altitude = position.altitude { parts.append("a\(altitude)") }
    if let course = position.course { parts.append("c\(course)") }
    if let speed = position.speed { parts.append("s" + String(format: "%.1f", speed)) }
    return parts.joined(separator: " ")
  }

  static func decode(_ text: String) -> Position? {
    let parts = text.trimmingCharacters(in: .whitespaces).split(separator: " ").map(String.init)
    guard parts.count >= 3, parts[0] == tag,
          let latitude = Double(parts[1]), let longitude = Double(parts[2]),
          (-90...90).contains(latitude), (-180...180).contains(longitude),
          !(latitude == 0 && longitude == 0) else { return nil }
    var position = Position(latitude: latitude, longitude: longitude)
    for part in parts.dropFirst(3) {
      guard let key = part.first else { continue }
      let value = String(part.dropFirst())
      switch key {
      case "a": position.altitude = Int(value)
      case "c": position.course = Int(value)
      case "s": position.speed = Double(value)
      default: break
      }
    }
    return position
  }

  private static func coordinate(_ value: Double) -> String {
    String(format: "%.5f", value)
  }
}
