import Foundation
import MC1Services
import OSLog

private let sitRepLogger = Logger(subsystem: "com.mc1", category: "SitRepChannel")

extension AppState {
  /// UserDefaults key recording that #sitrep was joined (or found) on this radio, so a
  /// user who later leaves the channel is not re-joined on every connect.
  static func sitRepAutoJoinKey(radioID: UUID) -> String {
    "sitrepAutoJoined.\(radioID.uuidString)"
  }

  /// Joins the public #sitrep hashtag channel in the first free slot, once per radio.
  /// Runs after the post-connect sync, when the channel list mirrors the radio.
  func ensureSitRepChannelJoined(services: ServiceContainer, device: DeviceDTO) async {
    let radioID = device.radioID
    let key = Self.sitRepAutoJoinKey(radioID: radioID)
    guard !defaults.bool(forKey: key) else { return }

    do {
      let channels = try await services.dataStore.fetchChannels(radioID: radioID)
      if channels.contains(where: { SitRep.isSitRepChannel(name: $0.name) }) {
        defaults.set(true, forKey: key)
        return
      }
      guard let slot = Self.firstFreeUserChannelSlot(
        used: Set(channels.map(\.index)),
        maxChannels: device.maxChannels
      ) else {
        // No room yet; try again on a later connect.
        sitRepLogger.info("No free channel slot for \(SitRep.channelName, privacy: .public)")
        return
      }
      // Hashtag channels derive their key from the full name, including "#".
      try await services.channelService.setChannel(
        radioID: radioID,
        index: slot,
        name: SitRep.channelName,
        passphrase: SitRep.channelName
      )
      defaults.set(true, forKey: key)
      sitRepLogger.info("Joined \(SitRep.channelName, privacy: .public) in slot \(slot)")
      refreshConversations()
    } catch {
      sitRepLogger.warning("Auto-join \(SitRep.channelName, privacy: .public) failed: \(error.localizedDescription)")
    }
  }

  /// Slot 0 is the Public channel; user channels use 1 ..< maxChannels.
  static func firstFreeUserChannelSlot(used: Set<UInt8>, maxChannels: UInt8) -> UInt8? {
    guard maxChannels > 1 else { return nil }
    return (1..<maxChannels).first { !used.contains($0) }
  }
}
