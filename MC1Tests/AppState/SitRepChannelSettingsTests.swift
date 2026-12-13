import Foundation
@testable import MC1
@testable import MC1Services
import Testing

@MainActor
struct SitRepChannelSettingsTests {
  private let radioID = UUID()

  private func makeDefaults() -> UserDefaults {
    let suite = "SitRepChannelSettingsTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return defaults
  }

  private func channel(_ name: String, index: UInt8) -> ChannelDTO {
    ChannelDTO(
      id: UUID(), radioID: radioID, index: index, name: name,
      secret: Data(repeating: 0x11, count: 16), isEnabled: true,
      lastMessageDate: nil, unreadCount: 0
    )
  }

  @Test
  func `#sitrep is on and other channels are off by default`() {
    let settings = SitRepChannelSettings(defaults: makeDefaults())
    #expect(settings.isEnabled(channel("#sitrep", index: 2)))
    #expect(!settings.isEnabled(channel("Team Ops", index: 3)))
    #expect(!settings.isEnabled(channel("Public", index: 0)))
  }

  @Test
  func `choices persist and only differences from the default are stored`() {
    let defaults = makeDefaults()
    let settings = SitRepChannelSettings(defaults: defaults)
    let team = channel("Team Ops", index: 3)
    let sitrep = channel("#sitrep", index: 2)

    settings.setEnabled(true, for: team)
    settings.setEnabled(false, for: sitrep)
    #expect(settings.overrides.count == 2)

    let reloaded = SitRepChannelSettings(defaults: defaults)
    #expect(reloaded.isEnabled(team))
    #expect(!reloaded.isEnabled(sitrep))

    reloaded.setEnabled(true, for: sitrep)
    #expect(reloaded.overrides.count == 1)
  }

  @Test
  func `a different channel joined into the same slot starts from its own default`() {
    let settings = SitRepChannelSettings(defaults: makeDefaults())
    settings.setEnabled(true, for: channel("Team Ops", index: 3))
    #expect(!settings.isEnabled(channel("Family", index: 3)))
  }
}
