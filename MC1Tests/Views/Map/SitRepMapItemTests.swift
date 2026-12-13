import Foundation
@testable import MC1
@testable import MC1Services
import Testing

struct SitRepMapItemTests {
  private static let radioID = UUID()
  private static let now = Date(timeIntervalSince1970: 1_800_000_000)

  private static func message(
    _ text: String,
    from sender: String? = "KN4AM-1",
    ageHours: Double = 1,
    direction: MessageDirection = .incoming
  ) -> MessageDTO {
    let created = now.addingTimeInterval(-ageHours * 3600)
    return MessageDTO(
      id: UUID(), radioID: radioID, contactID: nil, channelIndex: 3,
      text: text, timestamp: UInt32(created.timeIntervalSince1970),
      createdAt: created,
      direction: direction, status: .delivered, textType: .plain, ackCode: nil,
      pathLength: 0, snr: nil, senderKeyPrefix: nil, senderNodeName: direction == .incoming ? sender : nil,
      isRead: true, replyToID: nil, roundTripTime: nil, heardRepeats: 0,
      retryAttempt: 0, maxRetryAttempts: 0
    )
  }

  @Test
  func `chat text and malformed reports are skipped`() {
    let items = SitRepMapItem.items(
      from: [
        Self.message("anyone on frequency?"),
        Self.message("F!309 999999 GR[DM79]"),
        Self.message("F!309 123422 DS[NO GRID]"),
        Self.message("F!309 123422 GR[DM]"),
      ],
      localNodeName: nil,
      now: Self.now
    )
    #expect(items.isEmpty)
  }

  @Test
  func `expired reports are dropped and lasting ones kept`() {
    let items = SitRepMapItem.items(
      from: [
        Self.message("F!309 123421 DS[OLD] GR[DM79]", ageHours: 30), // 24 h, expired
        Self.message("F!309 123422 DS[RECENT] GR[DM78]", ageHours: 30), // 48 h, current
        Self.message("F!309 153420 DS[FOREVER] GR[DM77]", ageHours: 2000), // never expires
      ],
      localNodeName: nil,
      now: Self.now
    )
    #expect(Set(items.map(\.mapLabel)) == ["RECENT", "FOREVER"])
  }

  @Test
  func `a station's newer report replaces its older one`() throws {
    let items = SitRepMapItem.items(
      from: [
        Self.message("F!104 100 GR[DM79]", ageHours: 5),
        Self.message("F!104 300 GR[DM79]", ageHours: 1),
        Self.message("F!104 100 GR[DM79]", from: "W0XYZ", ageHours: 2),
      ],
      localNodeName: nil,
      now: Self.now
    )
    #expect(items.count == 2)
    let mine = try #require(items.first { $0.senderName == "KN4AM-1" })
    #expect(mine.pinStyle == .sitrepCheckInRed)
  }

  @Test
  func `reports are labeled with the channel they arrived on`() throws {
    let item = try #require(SitRepMapItem.items(
      from: [Self.message("F!104 100 GR[DM79]")],
      channelNames: [3: "Team Ops"],
      localNodeName: nil,
      now: Self.now
    ).first)
    #expect(item.channelName == "Team Ops")
  }

  @Test
  func `outgoing reports use this radio's name and severity sets the pin`() throws {
    let item = try #require(SitRepMapItem.items(
      from: [Self.message("F!309 154422 DS[GRASS FIRE] GR[DM79MR]", direction: .outgoing)],
      localNodeName: "Base",
      now: Self.now
    ).first)
    #expect(item.senderName == "Base")
    #expect(item.pinStyle == .sitrepMajor)
    #expect(item.mapLabel == "GRASS FIRE")
    #expect(item.areaOutline.coordinates.count == 5)
    #expect(abs(item.coordinate.latitude - item.grid.centerLatitude) < 0.000_001)
  }
}
