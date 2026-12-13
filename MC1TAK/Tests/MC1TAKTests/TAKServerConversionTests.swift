import Foundation
@testable import MC1TAK
import Testing

@MainActor
struct TAKServerConversionTests {
  @Test
  func `group chat from iTAK becomes a chat message`() throws {
    let xml = """
    <event version="2.0" uid="GeoChat.ANDROID-1.All Chat Rooms.abc" type="b-t-f" how="h-g-i-g-o" \
    time="2026-12-13T08:00:00Z" start="2026-12-13T08:00:00Z" stale="2026-12-14T08:00:00Z">
    <point lat="0" lon="0" hae="9999999.0" ce="9999999.0" le="9999999.0"/>
    <detail><__chat chatroom="All Chat Rooms" id="All Chat Rooms" senderCallsign="RANGER"/>\
    <remarks source="BAO.F.ATAK.ANDROID-1" time="2026-12-13T08:00:00Z">Moving to checkpoint 2</remarks></detail>
    </event>
    """
    let message = try #require(CoTMessage.parse(from: xml))
    let incoming = try #require(TAKServer.incoming(from: message))
    guard case let .chat(chat) = incoming else {
      Issue.record("Expected chat, got \(incoming)")
      return
    }
    #expect(chat.text == "Moving to checkpoint 2")
    #expect(chat.senderCallsign == "RANGER")
    #expect(chat.chatroom == "All Chat Rooms")
  }

  @Test
  func `a friendly unit is the TAK user's position and other types are markers`() throws {
    let pli = CoTMessage.pli(uid: "ANDROID-1", callsign: "RANGER", latitude: 39.74, longitude: -104.99)
    guard case let .position(position) = try #require(TAKServer.incoming(from: pli)) else {
      Issue.record("Expected position")
      return
    }
    #expect(position.callsign == "RANGER")
    #expect(abs(position.latitude - 39.74) < 0.000_001)

    let marker = CoTMessage(
      uid: "marker-1", type: "a-h-G", latitude: 39.5, longitude: -105.1,
      contact: CoTContact(callsign: "Downed tree"), remarks: "Blocks road"
    )
    guard case let .marker(parsed) = try #require(TAKServer.incoming(from: marker)) else {
      Issue.record("Expected marker")
      return
    }
    #expect(parsed.name == "Downed tree")
    #expect(parsed.type == "a-h-G")
    #expect(parsed.remarks == "Blocks road")
  }

  @Test
  func `pings and placeless events are ignored`() {
    #expect(TAKServer.incoming(from: CoTMessage(uid: "ping", type: "t-x-c-t", latitude: 1, longitude: 1)) == nil)
    #expect(TAKServer.incoming(from: CoTMessage(uid: "x", type: "a-u-G")) == nil)
  }

  @Test(arguments: ["u-d-r", "u-d-c-c", "u-d-f", "u-rb-a", "b-m-r"])
  func `drawings and routes are not treated as markers`(type: String) {
    let shape = CoTMessage(uid: "shape-1", type: type, latitude: 39.5, longitude: -105.1)
    #expect(TAKServer.incoming(from: shape) == nil)
  }

  @Test
  func `a plain point is still a marker`() {
    let point = CoTMessage(uid: "pt-1", type: "u-d-p", latitude: 39.5, longitude: -105.1)
    #expect(TAKServer.incoming(from: point) != nil)
  }

  @Test
  func `outgoing chat carries sender and room`() throws {
    let chat = TAKChatMessage(text: "Copy that", senderUID: "MeshCore-ab12", senderCallsign: "Base")
    let xml = TAKServer.chatMessage(chat).toXML()
    #expect(xml.contains("type='b-t-f'"))
    #expect(xml.contains("Copy that"))
    #expect(xml.contains("Base"))
    let parsed = try #require(CoTMessage.parse(from: xml))
    #expect(parsed.chat?.message == "Copy that")
  }
}
