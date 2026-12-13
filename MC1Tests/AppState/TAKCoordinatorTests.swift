import Foundation
@testable import MC1
@testable import MC1Services
import Testing

@MainActor
struct TAKCoordinatorTests {
  private static let now = Date(timeIntervalSince1970: 1_800_000_000)

  private static func contact(
    _ name: String,
    type: ContactType = .chat,
    latitude: Double = 39.74,
    longitude: Double = -104.99,
    advertHoursAgo: Double = 1,
    isBlocked: Bool = false
  ) -> ContactDTO {
    ContactDTO(
      id: UUID(), radioID: UUID(), publicKey: Data((0..<32).map { _ in UInt8.random(in: 0...255) }), name: name,
      typeRawValue: type.rawValue, flags: 0, outPathLength: 0, outPath: Data(),
      lastAdvertTimestamp: UInt32(now.addingTimeInterval(-advertHoursAgo * 3600).timeIntervalSince1970),
      latitude: latitude, longitude: longitude, lastModified: 0,
      lastHeardTimestamp: nil,
      nickname: nil, isBlocked: isBlocked, isMuted: false, isFavorite: false,
      lastMessageDate: nil, unreadCount: 0
    )
  }

  @Test
  func `only recent companion contacts with a location become TAK positions`() {
    let positions = TAKCoordinator.positions(from: [
      Self.contact("Ranger"),
      Self.contact("Hilltop", type: .repeater),
      Self.contact("No GPS", latitude: 0, longitude: 0),
      Self.contact("Old", advertHoursAgo: 30),
      Self.contact("Blocked", isBlocked: true),
    ], now: Self.now)
    #expect(positions.map(\.callsign) == ["Ranger"])
  }

  @Test
  func `positions go stale six hours after the advert`() throws {
    let position = try #require(TAKCoordinator.positions(from: [Self.contact("Ranger", advertHoursAgo: 1)], now: Self.now).first)
    #expect(abs(position.staleAfter - 5 * 3600) < 1)

    let older = try #require(TAKCoordinator.positions(from: [Self.contact("Ranger", advertHoursAgo: 10)], now: Self.now).first)
    #expect(older.staleAfter == 60)
  }

  @Test
  func `TAK uid comes from the public key and stays stable`() {
    let contact = Self.contact("Ranger")
    let uid = TAKCoordinator.uid(for: contact)
    #expect(uid.hasPrefix("MeshCore-"))
    #expect(uid.count == "MeshCore-".count + 12)
    #expect(uid == TAKCoordinator.uid(for: contact))
  }

  @Test
  func `positions are sent after moving far enough, no more often than the interval`() {
    func send(elapsed: TimeInterval, moved: Double, resend: TimeInterval = 600) -> Bool {
      TAKCoordinator.shouldSendPosition(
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
    #expect(TAKCoordinator.closest(to: 26, in: [10, 25, 50]) == 25)
    #expect(TAKCoordinator.closest(to: 30.48, in: [15.24, 30.48, 76.2]) == 30.48)
  }
}
