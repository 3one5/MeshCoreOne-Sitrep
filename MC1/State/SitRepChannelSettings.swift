import Foundation
import MC1Services
import Observation

/// Which channels carry SitRep reports. A channel that carries them shows its reports on the
/// map and gets the SitRep composer button in its chat.
///
/// `#sitrep` is on unless the user turns it off; every other channel (private, hashtag or
/// Public) is off unless the user turns it on. Only differences from that default are stored.
@Observable
@MainActor
final class SitRepChannelSettings {
  static let shared = SitRepChannelSettings()

  private static let storageKey = "sitrepChannelOverrides"

  @ObservationIgnored private let defaults: UserDefaults

  /// Per-channel choices that differ from the default, keyed by `key(radioID:index:name:)`.
  private(set) var overrides: [String: Bool]

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    overrides = defaults.dictionary(forKey: Self.storageKey) as? [String: Bool] ?? [:]
  }

  func isEnabled(_ channel: ChannelDTO) -> Bool {
    overrides[Self.key(for: channel)] ?? Self.defaultEnabled(name: channel.name)
  }

  func setEnabled(_ enabled: Bool, for channel: ChannelDTO) {
    let key = Self.key(for: channel)
    if enabled == Self.defaultEnabled(name: channel.name) {
      overrides.removeValue(forKey: key)
    } else {
      overrides[key] = enabled
    }
    defaults.set(overrides, forKey: Self.storageKey)
  }

  static func defaultEnabled(name: String) -> Bool {
    SitRep.isSitRepChannel(name: name)
  }

  /// Radio, slot and name together, so a different channel later joined into the same
  /// slot starts from its own default instead of inheriting this one's choice.
  static func key(radioID: UUID, index: UInt8, name: String) -> String {
    "\(radioID.uuidString)|\(index)|\(name.lowercased())"
  }

  static func key(for channel: ChannelDTO) -> String {
    key(radioID: channel.radioID, index: channel.index, name: channel.name)
  }
}
