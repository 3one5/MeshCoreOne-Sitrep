import CoreLocation
import MapLibre
import MC1Services

/// Bounding boxes for the state, province and territory download presets.
///
/// Keys are ISO 3166-2 codes matching `RegionalAreas` subdivision ids, so names and
/// localization come from the existing catalog. Boxes are derived from Natural Earth
/// 1:10m admin-1 boundaries (public domain), padded by 0.01° on each side. Remote
/// islands that would only inflate the download are excluded: Aleutians west of the
/// antimeridian (US-AK), the Northwestern Hawaiian Islands (US-HI), Lord Howe Island
/// (AU-NSW) and Macquarie Island (AU-TAS).
enum StateMapAreas {
  struct Box: Equatable {
    let south: Double
    let west: Double
    let north: Double
    let east: Double

    var bounds: MLNCoordinateBounds {
      MLNCoordinateBounds(
        sw: CLLocationCoordinate2D(latitude: south, longitude: west),
        ne: CLLocationCoordinate2D(latitude: north, longitude: east)
      )
    }
  }

  /// Countries offered in the state picker, in display order.
  static let countryCodes = ["US", "CA", "AU"]

  /// Subdivisions for a country that have a download box, sorted by localized name.
  static func subdivisions(for countryCode: String) -> [RegionalAreas.Subdivision] {
    RegionalAreas.subdivisions(for: countryCode).filter { boxes[$0.id] != nil }
  }

  static func box(for subdivisionID: String) -> Box? {
    boxes[subdivisionID]
  }

  static func displayName(for subdivision: RegionalAreas.Subdivision) -> String {
    RegionalAreas.subdivisionDisplayName(subdivision.id) ?? subdivision.englishName
  }

  static let boxes: [String: Box] = [
    "AU-ACT": .init(south: -35.930, west: 148.759, north: -35.130, east: 149.414),
    "AU-NSW": .init(south: -37.520, west: 140.990, north: -28.139, east: 153.641),
    "AU-NT": .init(south: -26.010, west: 128.990, north: -10.958, east: 138.010),
    "AU-QLD": .init(south: -29.181, west: 137.990, north: -9.230, east: 153.559),
    "AU-SA": .init(south: -38.081, west: 128.990, north: -25.990, east: 141.010),
    "AU-TAS": .init(south: -43.651, west: 143.827, north: -39.561, east: 148.495),
    "AU-VIC": .init(south: -39.155, west: 140.957, north: -33.976, east: 149.982),
    "AU-WA": .init(south: -35.148, west: 112.909, north: -13.714, east: 129.010),
    "CA-AB": .init(south: 48.983, west: -120.011, north: 60.010, east: -109.989),
    "CA-BC": .init(south: 48.296, west: -139.070, north: 60.010, east: -114.027),
    "CA-MB": .init(south: 48.983, west: -102.012, north: 60.010, east: -88.937),
    "CA-NB": .init(south: 44.593, west: -69.074, north: 48.085, east: -63.761),
    "CA-NL": .init(south: 46.608, west: -67.818, north: 60.383, east: -52.607),
    "CA-NS": .init(south: 43.412, west: -66.338, north: 47.045, east: -59.679),
    "CA-NT": .init(south: 59.990, west: -136.455, north: 78.776, east: -101.977),
    "CA-NU": .init(south: 51.909, west: -120.691, north: 83.127, east: -61.075),
    "CA-ON": .init(south: 41.659, west: -95.171, north: 56.871, east: -74.336),
    "CA-PE": .init(south: 45.941, west: -64.427, north: 47.077, east: -61.967),
    "CA-QC": .init(south: 44.988, west: -79.776, north: 62.604, east: -57.090),
    "CA-SK": .init(south: 48.983, west: -110.010, north: 60.010, east: -101.354),
    "CA-YT": .init(south: 59.990, west: -141.016, north: 69.664, east: -123.809),
    "US-AK": .init(south: 51.205, west: -179.154, north: 71.423, east: -129.979),
    "US-AL": .init(south: 30.214, west: -88.496, north: 35.020, east: -84.888),
    "US-AR": .init(south: 33.001, west: -94.628, north: 36.510, east: -89.657),
    "US-AZ": .init(south: 31.317, west: -114.832, north: 37.013, east: -109.037),
    "US-CA": .init(south: 32.522, west: -124.419, north: 42.010, east: -114.109),
    "US-CO": .init(south: 36.990, west: -109.057, north: 41.010, east: -102.030),
    "US-CT": .init(south: 40.991, west: -73.733, north: 42.065, east: -71.786),
    "US-DC": .init(south: 38.793, west: -77.130, north: 39.006, east: -76.899),
    "US-DE": .init(south: 38.443, west: -75.799, north: 39.849, east: -75.034),
    "US-FL": .init(south: 24.533, west: -87.637, north: 31.010, east: -80.022),
    "US-GA": .init(south: 30.353, west: -85.616, north: 35.010, east: -80.826),
    "US-HI": .init(south: 18.896, west: -160.258, north: 22.245, east: -154.804),
    "US-IA": .init(south: 40.370, west: -96.648, north: 43.511, east: -90.130),
    "US-ID": .init(south: 41.990, west: -117.225, north: 49.003, east: -111.040),
    "US-IL": .init(south: 36.968, west: -91.529, north: 42.522, east: -87.009),
    "US-IN": .init(south: 37.772, west: -88.122, north: 41.770, east: -84.774),
    "US-KS": .init(south: 36.990, west: -102.061, north: 40.010, east: -94.600),
    "US-KY": .init(south: 36.489, west: -89.588, north: 39.156, east: -81.955),
    "US-LA": .init(south: 28.918, west: -94.053, north: 33.024, east: -88.801),
    "US-MA": .init(south: 41.229, west: -73.517, north: 42.897, east: -69.915),
    "US-MD": .init(south: 37.921, west: -79.498, north: 39.732, east: -75.034),
    "US-ME": .init(south: 43.074, west: -71.095, north: 47.470, east: -66.967),
    "US-MI": .init(south: 41.687, west: -90.423, north: 48.315, east: -82.135),
    "US-MN": .init(south: 43.490, west: -97.239, north: 49.379, east: -89.489),
    "US-MO": .init(south: 35.976, west: -95.783, north: 40.629, east: -89.109),
    "US-MS": .init(south: 30.172, west: -91.667, north: 35.010, east: -88.078),
    "US-MT": .init(south: 44.367, west: -116.059, north: 49.003, east: -104.029),
    "US-NC": .init(south: 33.838, west: -84.335, north: 36.620, east: -75.442),
    "US-ND": .init(south: 45.932, west: -104.058, north: 49.003, east: -96.546),
    "US-NE": .init(south: 39.990, west: -104.064, north: 43.010, east: -95.307),
    "US-NH": .init(south: 42.691, west: -72.566, north: 45.314, east: -70.694),
    "US-NJ": .init(south: 38.914, west: -75.568, north: 41.366, east: -73.897),
    "US-NM": .init(south: 31.317, west: -109.057, north: 37.010, east: -102.990),
    "US-NV": .init(south: 34.994, west: -120.011, north: 42.010, east: -114.030),
    "US-NY": .init(south: 40.489, west: -79.773, north: 45.020, east: -71.847),
    "US-OH": .init(south: 38.396, west: -84.834, north: 42.334, east: -80.510),
    "US-OK": .init(south: 33.637, west: -103.011, north: 37.010, east: -94.429),
    "US-OR": .init(south: 41.990, west: -124.577, north: 46.266, east: -116.445),
    "US-PA": .init(south: 39.711, west: -80.530, north: 42.548, east: -74.689),
    "US-RI": .init(south: 41.136, west: -71.888, north: 42.026, east: -71.112),
    "US-SC": .init(south: 32.022, west: -83.365, north: 35.228, east: -78.563),
    "US-SD": .init(south: 42.508, west: -104.067, north: 45.952, east: -96.444),
    "US-TN": .init(south: 34.974, west: -90.323, north: 36.700, east: -81.649),
    "US-TX": .init(south: 25.834, west: -106.672, north: 36.510, east: -93.505),
    "US-UT": .init(south: 36.990, west: -114.053, north: 42.010, east: -109.036),
    "US-VA": .init(south: 36.530, west: -83.677, north: 39.461, east: -75.233),
    "US-VT": .init(south: 42.719, west: -73.449, north: 45.024, east: -71.496),
    "US-WA": .init(south: 45.556, west: -124.745, north: 49.003, east: -116.869),
    "US-WI": .init(south: 42.482, west: -92.912, north: 47.318, east: -86.241),
    "US-WV": .init(south: 37.195, west: -82.647, north: 40.657, east: -77.725),
    "US-WY": .init(south: 40.990, west: -111.061, north: 45.010, east: -104.042),
  ]
}
