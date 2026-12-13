import Foundation

/// Shared wording for offline base-map detail levels, used by the area picker and the state picker.
enum OfflineMapDetail {
  private static let overviewMaximumZoom = 4
  private static let regionalMaximumZoom = 8
  private static let localMaximumZoom = 11

  /// Localized label such as "Local (zoom 11)".
  static func label(forZoom zoom: Int) -> String {
    let tier = switch zoom {
    case ...overviewMaximumZoom: L10n.Settings.OfflineMaps.Detail.overview
    case ...regionalMaximumZoom: L10n.Settings.OfflineMaps.Detail.regional
    case ...localMaximumZoom: L10n.Settings.OfflineMaps.Detail.local
    default: L10n.Settings.OfflineMaps.Detail.detailed
    }
    return L10n.Settings.OfflineMaps.Detail.value(tier, zoom.formatted())
  }
}
