import Foundation
@testable import MC1
@testable import MC1Services
import Testing

struct TeamPositionCodecTests {
  @Test
  func `positions round trip with optional fields`() throws {
    let full = TeamPositionCodec.Position(latitude: 39.739123, longitude: -104.990212, altitude: 1609, course: 270, speed: 1.2)
    let text = TeamPositionCodec.encode(full)
    #expect(text == "P1 39.73912 -104.99021 a1609 c270 s1.2")
    let decoded = try #require(TeamPositionCodec.decode(text))
    #expect(abs(decoded.latitude - 39.73912) < 0.000_001)
    #expect(decoded.altitude == 1609)
    #expect(decoded.course == 270)
    #expect(decoded.speed == 1.2)

    let minimal = try #require(TeamPositionCodec.decode("P1 -33.86880 151.20930"))
    #expect(minimal.altitude == nil && minimal.course == nil && minimal.speed == nil)
  }

  @Test(arguments: ["hello", "P1 91 0", "P1 0 0", "P2 39.7 -104.9", "P1 abc -104.9", "F!104 100 GR[DM79]"])
  func `other text is ignored`(text: String) {
    #expect(TeamPositionCodec.decode(text) == nil)
  }

  @Test
  func `fields from a newer version are skipped`() throws {
    let decoded = try #require(TeamPositionCodec.decode("P1 39.73912 -104.99021 x99 a1609"))
    #expect(decoded.altitude == 1609)
  }
}

@MainActor
struct TeamTrackerTests {
  private func makeDefaults() -> UserDefaults {
    let suite = "TeamTrackerTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return defaults
  }

  @Test
  func `positions are sent after moving far enough, no more often than the interval`() {
    func send(elapsed: TimeInterval, moved: Double, resend: TimeInterval = 600) -> Bool {
      TeamTracker.shouldSendPosition(
        elapsed: elapsed, moved: moved, minimumInterval: 60, minimumMovement: 30, stationaryResend: resend
      )
    }
    #expect(!send(elapsed: 30, moved: 500)) // too soon
    #expect(send(elapsed: 61, moved: 31)) // moved enough
    #expect(!send(elapsed: 300, moved: 10)) // not far enough, not yet time to resend
    #expect(send(elapsed: 600, moved: 0)) // stationary resend
    #expect(!send(elapsed: 7200, moved: 0, resend: 0)) // movement only
  }

  @Test
  func `a stored distance snaps to the nearest offered option`() {
    #expect(TeamTracker.closest(to: 26, in: [10, 25, 50]) == 25)
    #expect(TeamTracker.closest(to: 30.48, in: [15.24, 30.48, 76.2]) == 30.48)
  }

  @Test
  func `settings persist and sharing needs a channel`() {
    let defaults = makeDefaults()
    let tracker = TeamTracker(defaults: defaults)
    #expect(tracker.channelName == nil)
    #expect(!tracker.isSharing)

    tracker.sharesPosition = false
    tracker.channelName = "Ops"
    tracker.stationaryResend = 0
    let reloaded = TeamTracker(defaults: defaults)
    #expect(reloaded.channelName == "Ops")
    #expect(!reloaded.sharesPosition)
    #expect(reloaded.stationaryResend == 0)
  }

  @Test
  func `team channel match ignores case`() {
    let tracker = TeamTracker(defaults: makeDefaults())
    tracker.channelName = "Ops"
    let channel = ChannelDTO(
      id: UUID(), radioID: UUID(), index: 2, name: "ops",
      secret: Data(repeating: 0x22, count: 16), isEnabled: true, lastMessageDate: nil, unreadCount: 0
    )
    #expect(tracker.isTeamChannel(channel))
  }

  @Test
  func `hashtag and public channels are not offered as team channels`() {
    func channel(_ name: String, index: UInt8) -> ChannelDTO {
      ChannelDTO(
        id: UUID(), radioID: UUID(), index: index, name: name,
        secret: Data(repeating: 0x33, count: 16), isEnabled: true, lastMessageDate: nil, unreadCount: 0
      )
    }
    #expect(TeamTrackingSettingsView.isPrivate(channel("Ops", index: 3)))
    #expect(!TeamTrackingSettingsView.isPrivate(channel("#sitrep", index: 2)))
  }
}

struct TeamMemberMapItemTests {
  private static let now = Date(timeIntervalSince1970: 1_800_000_000)

  private static func message(
    _ text: String,
    from sender: String? = "Ranger",
    minutesAgo: Double = 1,
    direction: MessageDirection = .incoming
  ) -> MessageDTO {
    let created = now.addingTimeInterval(-minutesAgo * 60)
    return MessageDTO(
      id: UUID(), radioID: UUID(), contactID: nil, channelIndex: 4,
      text: text, timestamp: UInt32(created.timeIntervalSince1970),
      createdAt: created,
      direction: direction, status: .delivered, textType: .plain, ackCode: nil,
      pathLength: 0, snr: nil, senderKeyPrefix: nil, senderNodeName: sender,
      isRead: true, replyToID: nil, roundTripTime: nil, heardRepeats: 0,
      retryAttempt: 0, maxRetryAttempts: 0
    )
  }

  @Test
  func `each teammate's newest position wins`() throws {
    let items = TeamMemberMapItem.items(from: [
      Self.message("P1 39.70000 -104.90000", minutesAgo: 30),
      Self.message("P1 39.71000 -104.91000", minutesAgo: 2),
      Self.message("P1 39.80000 -105.00000", from: "Base", minutesAgo: 5),
    ], now: Self.now)
    #expect(items.count == 2)
    let ranger = try #require(items.first { $0.name == "Ranger" })
    #expect(abs(ranger.position.latitude - 39.71) < 0.000_001)
  }

  @Test
  func `own, unnamed, chat and day-old messages are left out`() {
    let items = TeamMemberMapItem.items(from: [
      Self.message("P1 39.70000 -104.90000", direction: .outgoing),
      Self.message("P1 39.70000 -104.90000", from: nil),
      Self.message("on my way"),
      Self.message("P1 39.70000 -104.90000", from: "Old", minutesAgo: 25 * 60),
    ], now: Self.now)
    #expect(items.isEmpty)
  }

  @Test
  func `teammates fade after fifteen minutes`() throws {
    let fresh = try #require(TeamMemberMapItem.items(from: [Self.message("P1 39.7 -104.9", minutesAgo: 14)], now: Self.now).first)
    #expect(fresh.mapPoint(now: Self.now).pinStyle == .teamMember)
    let stale = try #require(TeamMemberMapItem.items(from: [Self.message("P1 39.7 -104.9", minutesAgo: 16)], now: Self.now).first)
    #expect(stale.mapPoint(now: Self.now).pinStyle == .teamMemberStale)
  }
}
