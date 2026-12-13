import Foundation
@testable import MC1
@testable import MC1Services
import Testing

struct TAKMeshCodecTests {
  @Test
  func `positions round trip with optional fields`() throws {
    let full = TAKMeshCodec.Position(latitude: 39.739123, longitude: -104.990212, altitude: 1609, course: 270, speed: 1.2)
    let text = TAKMeshCodec.encode(full)
    #expect(text == "P1 39.73912 -104.99021 a1609 c270 s1.2")
    let decoded = try #require(TAKMeshCodec.decodePosition(text))
    #expect(abs(decoded.latitude - 39.73912) < 0.000_001)
    #expect(decoded.altitude == 1609)
    #expect(decoded.course == 270)
    #expect(decoded.speed == 1.2)

    let minimal = try #require(TAKMeshCodec.decodePosition("P1 -33.86880 151.20930"))
    #expect(minimal.altitude == nil && minimal.course == nil && minimal.speed == nil)
  }

  @Test(arguments: ["hello", "P1 91 0", "P1 0 0", "P2 39.7 -104.9", "P1 abc -104.9", "M1 39.7 -104.9 a-h-G Tree"])
  func `non-position text is ignored`(text: String) {
    #expect(TAKMeshCodec.decodePosition(text) == nil)
  }

  @Test
  func `markers keep their type and multi-word names`() throws {
    let text = TAKMeshCodec.encode(TAKMeshCodec.Marker(
      latitude: 39.5, longitude: -105.1, type: "a-h-G", name: "Downed tree on road"
    ))
    #expect(text == "M1 39.50000 -105.10000 a-h-G Downed tree on road")
    let marker = try #require(TAKMeshCodec.decodeMarker(text))
    #expect(marker.type == "a-h-G")
    #expect(marker.name == "Downed tree on road")
    #expect(TAKMeshCodec.decodeMarker("P1 39.5 -105.1") == nil)
  }

  @Test
  func `newer position fields are skipped, not misread`() throws {
    let decoded = try #require(TAKMeshCodec.decodePosition("P1 39.73912 -104.99021 x99 a1609"))
    #expect(decoded.altitude == 1609)
  }

  @Test
  func `chat splits at spaces within the byte limit`() {
    let chunks = TAKMeshCodec.chatChunks("one two three four five", maxBytes: 9)
    #expect(chunks == ["one two", "three", "four five"])
    #expect(chunks.allSatisfy { $0.utf8.count <= 9 })

    let long = TAKMeshCodec.chatChunks("abcdefghijkl", maxBytes: 5)
    #expect(long == ["abcde", "fghij", "kl"])

    let emoji = TAKMeshCodec.chatChunks("🙂🙂🙂", maxBytes: 5)
    #expect(emoji.allSatisfy { $0.utf8.count <= 5 })
    #expect(emoji.joined() == "🙂🙂🙂")

    #expect(TAKMeshCodec.chatChunks("   ", maxBytes: 10).isEmpty)
  }

  @Test
  @MainActor
  func `team positions go stale fifteen minutes after sending`() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let position = try #require(TAKCoordinator.teamPosition(
      from: "P1 39.73912 -104.99021 a1609",
      sender: "Ranger",
      sentAt: now.addingTimeInterval(-300),
      now: now
    ))
    #expect(position.callsign == "Ranger")
    #expect(position.altitude == 1609)
    #expect(abs(position.staleAfter - 600) < 1)
    #expect(position.uid == TAKCoordinator.uid(forSender: "ranger"))
  }

  @Test
  @MainActor
  func `team markers get a stable uid`() throws {
    let text = "M1 39.50000 -105.10000 a-h-G Downed tree"
    let first = try #require(TAKCoordinator.teamMarker(from: text, sender: "Ranger"))
    let again = try #require(TAKCoordinator.teamMarker(from: text, sender: "Ranger"))
    #expect(first.uid == again.uid)
    #expect(first.name == "Downed tree")
    #expect(first.remarks == "From Ranger via MeshCore")
  }
}
