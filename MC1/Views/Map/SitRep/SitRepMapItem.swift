import CoreLocation
import MC1Services
import UIKit

/// A SitRep report from the #sitrep channel, ready to place on the map.
struct SitRepMapItem: Identifiable, Equatable {
  /// The channel message's id, so a tap can be traced back to the message.
  let id: UUID
  let report: SitRepReport
  let grid: MaidenheadGrid
  let senderName: String
  /// Channel the report arrived on, e.g. `#sitrep` or a private team channel.
  let channelName: String
  /// From the report's datecode when present, otherwise when the message arrived.
  let reportedAt: Date
  /// `nil` means the report does not expire.
  let expiresAt: Date?

  var coordinate: CLLocationCoordinate2D {
    CLLocationCoordinate2D(latitude: grid.centerLatitude, longitude: grid.centerLongitude)
  }

  var isCheckIn: Bool {
    report.formID == MCForm.basicCheckIn.id
  }

  /// Short label drawn under the pin.
  var mapLabel: String {
    if isCheckIn { return senderName }
    if let description = report.fields["DS"], !description.isEmpty { return description }
    return report.answer(to: "category")?.label ?? report.formID
  }

  var pinStyle: MapPoint.PinStyle {
    if isCheckIn {
      switch report.answer(to: "status")?.code {
      case "2": return .sitrepCheckInYellow
      case "3": return .sitrepCheckInRed
      default: return .sitrepCheckInGreen
      }
    }
    switch report.answer(to: "severity")?.code {
    case "1": return .sitrepMinor
    case "2": return .sitrepModerate
    case "3": return .sitrepSevere
    case "4": return .sitrepMajor
    default: return .sitrepUnknown
    }
  }

  /// Color for the pin and the grid-square outline.
  var color: UIColor {
    pinStyle.sitrepColor ?? .systemGray
  }

  /// Closed outline of the reported grid square.
  var areaOutline: MapLine {
    let corners = [
      CLLocationCoordinate2D(latitude: grid.south, longitude: grid.west),
      CLLocationCoordinate2D(latitude: grid.north, longitude: grid.west),
      CLLocationCoordinate2D(latitude: grid.north, longitude: grid.east),
      CLLocationCoordinate2D(latitude: grid.south, longitude: grid.east),
    ]
    return MapLine(
      id: "sitrep-area-\(id.uuidString)",
      coordinates: corners + [corners[0]],
      style: .sitrepArea,
      opacity: 0.9,
      color: color
    )
  }

  var mapPoint: MapPoint {
    MapPoint(
      id: id,
      coordinate: coordinate,
      pinStyle: pinStyle,
      label: mapLabel,
      isClusterable: false,
      hopIndex: nil,
      badgeText: nil
    )
  }

  // MARK: - Building from messages

  /// Parses channel messages into map items, newest first, dropping expired reports and
  /// reports superseded by a newer one from the same sender for the same thing.
  /// - Parameter localNodeName: Sender name for this radio's own outgoing messages.
  /// - Parameter channelNames: Channel names by slot, used to label where each report came from.
  static func items(
    from messages: [MessageDTO],
    channelNames: [UInt8: String] = [:],
    localNodeName: String?,
    now: Date
  ) -> [SitRepMapItem] {
    var seen: Set<String> = []
    var items: [SitRepMapItem] = []
    let newestFirst = messages.sorted { $0.createdAt > $1.createdAt }
    for message in newestFirst {
      let channelName = message.channelIndex.flatMap { channelNames[$0] } ?? ""
      guard let item = item(from: message, channelName: channelName, localNodeName: localNodeName, now: now)
      else { continue }
      guard seen.insert(item.supersedeKey).inserted else { continue }
      if let expiresAt = item.expiresAt, expiresAt <= now { continue }
      items.append(item)
    }
    return items
  }

  static func item(
    from message: MessageDTO,
    channelName: String = "",
    localNodeName: String?,
    now: Date
  ) -> SitRepMapItem? {
    guard let report = SitRepReport.parse(message.text),
          report.isValidForKnownForm,
          let grid = report.grid,
          grid.locator.count >= 4 else { return nil }
    let sender = message.direction == .outgoing
      ? (localNodeName ?? "")
      : (message.senderNodeName ?? "")
    let reportedAt = report.preparedDate(reference: message.createdAt) ?? message.createdAt
    return SitRepMapItem(
      id: message.id,
      report: report,
      grid: grid,
      senderName: sender,
      channelName: channelName,
      reportedAt: reportedAt,
      expiresAt: report.expirationDate(createdAt: reportedAt)
    )
  }

  /// A newer report with the same key replaces an older one on the map: one check-in per
  /// station, and one map pin per station, grid square and category.
  private var supersedeKey: String {
    if isCheckIn { return "\(report.formID)|\(senderName)" }
    let category = report.answer(to: "category")?.code.description ?? ""
    return "\(report.formID)|\(senderName)|\(grid.locator)|\(category)"
  }
}

extension MapPoint.PinStyle {
  /// Pin color for SitRep styles; nil for every other style.
  var sitrepColor: UIColor? {
    switch self {
    case .sitrepMinor: .systemYellow
    case .sitrepModerate: .systemOrange
    case .sitrepSevere: .systemRed
    case .sitrepMajor: .systemPurple
    case .sitrepUnknown: .systemGray
    case .sitrepCheckInGreen: .systemGreen
    case .sitrepCheckInYellow: .systemYellow
    case .sitrepCheckInRed: .systemRed
    default: nil
    }
  }
}
