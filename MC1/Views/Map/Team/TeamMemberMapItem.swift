import CoreLocation
import MC1Services

/// A teammate's latest position from the team channel, ready to place on the map.
struct TeamMemberMapItem: Identifiable, Equatable {
  /// The channel message the position came from.
  let id: UUID
  let name: String
  let position: TeamPositionCodec.Position
  let reportedAt: Date

  var coordinate: CLLocationCoordinate2D {
    CLLocationCoordinate2D(latitude: position.latitude, longitude: position.longitude)
  }

  func isStale(now: Date) -> Bool {
    now.timeIntervalSince(reportedAt) > TeamTracker.staleAfter
  }

  func mapPoint(now: Date) -> MapPoint {
    MapPoint(
      id: id,
      coordinate: coordinate,
      pinStyle: isStale(now: now) ? .teamMemberStale : .teamMember,
      label: name,
      isClusterable: false,
      hopIndex: nil,
      badgeText: nil
    )
  }

  /// Each teammate's newest position, newest first, leaving out this phone's own messages and
  /// positions older than `TeamTracker.hideAfter`.
  static func items(from messages: [MessageDTO], now: Date) -> [TeamMemberMapItem] {
    var seen: Set<String> = []
    var items: [TeamMemberMapItem] = []
    for message in messages.sorted(by: { $0.createdAt > $1.createdAt }) {
      guard message.direction == .incoming,
            let name = message.senderNodeName, !name.isEmpty,
            now.timeIntervalSince(message.createdAt) <= TeamTracker.hideAfter,
            let position = TeamPositionCodec.decode(message.text),
            seen.insert(name.lowercased()).inserted else { continue }
      items.append(TeamMemberMapItem(id: message.id, name: name, position: position, reportedAt: message.createdAt))
    }
    return items
  }
}
