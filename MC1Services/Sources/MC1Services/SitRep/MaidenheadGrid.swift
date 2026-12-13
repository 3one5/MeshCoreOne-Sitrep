import Foundation

/// A Maidenhead grid locator (2, 4, 6, 8 or 10 characters), as used by JS8Call and SitRepMapper.
///
/// Pairs alternate between letters and digits: field (A–R), square (0–9),
/// subsquare (A–X), extended square (0–9), and a fifth pair (A–X).
public struct MaidenheadGrid: Sendable, Equatable, Hashable {
  /// Upper-cased locator, e.g. `DM79LQ`.
  public let locator: String
  public let south: Double
  public let west: Double
  public let north: Double
  public let east: Double

  public var centerLatitude: Double { (south + north) / 2 }
  public var centerLongitude: Double { (west + east) / 2 }

  /// Accepted locator lengths. SitRep forms require 4, 6, 8 or 10.
  public static let validLengths: Set<Int> = [2, 4, 6, 8, 10]

  // Width/height in degrees of one cell at each pair level.
  private static let lonSteps: [Double] = [20, 2, 2.0 / 24, 2.0 / 240, 2.0 / 5760]
  private static let latSteps: [Double] = [10, 1, 1.0 / 24, 1.0 / 240, 1.0 / 5760]
  private static let divisions = [18, 10, 24, 10, 24]

  public init?(_ string: String) {
    let chars = Array(string.trimmingCharacters(in: .whitespaces).uppercased())
    guard Self.validLengths.contains(chars.count) else { return nil }

    var west = -180.0
    var south = -90.0
    for pair in 0..<(chars.count / 2) {
      guard let lonIndex = Self.index(of: chars[pair * 2], pair: pair),
            let latIndex = Self.index(of: chars[pair * 2 + 1], pair: pair) else { return nil }
      west += Double(lonIndex) * Self.lonSteps[pair]
      south += Double(latIndex) * Self.latSteps[pair]
    }
    let last = chars.count / 2 - 1
    locator = String(chars)
    self.west = west
    self.south = south
    east = west + Self.lonSteps[last]
    north = south + Self.latSteps[last]
  }

  /// Locator of `length` characters (2–10, even) containing the coordinate.
  public static func locator(latitude: Double, longitude: Double, length: Int = 6) -> String {
    let pairs = max(1, min(5, length / 2))
    var lon = min(max(longitude, -180), 179.999_999) + 180
    var lat = min(max(latitude, -90), 89.999_999) + 90
    var result = ""
    for pair in 0..<pairs {
      let lonIndex = min(divisions[pair] - 1, Int(lon / lonSteps[pair]))
      let latIndex = min(divisions[pair] - 1, Int(lat / latSteps[pair]))
      lon -= Double(lonIndex) * lonSteps[pair]
      lat -= Double(latIndex) * latSteps[pair]
      result.append(symbol(lonIndex, pair: pair))
      result.append(symbol(latIndex, pair: pair))
    }
    return result
  }

  private static func isLetterPair(_ pair: Int) -> Bool {
    pair.isMultiple(of: 2)
  }

  private static func index(of char: Character, pair: Int) -> Int? {
    if isLetterPair(pair) {
      guard let ascii = char.asciiValue, ascii >= 65 else { return nil }
      let value = Int(ascii) - 65
      return value < divisions[pair] ? value : nil
    }
    guard let digit = char.wholeNumberValue, (0...9).contains(digit), char.isASCII else { return nil }
    return digit
  }

  private static func symbol(_ index: Int, pair: Int) -> Character {
    if isLetterPair(pair) {
      return Character(UnicodeScalar(UInt8(65 + index)))
    }
    return Character(String(index))
  }
}
