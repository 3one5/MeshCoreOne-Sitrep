import Foundation
import MapLibre
@testable import MC1
import MC1Services
import Testing

struct StateMapAreasTests {
  @Test
  func `every US, Canadian and Australian subdivision has a download box`() {
    for country in StateMapAreas.countryCodes {
      for subdivision in RegionalAreas.subdivisions(for: country) {
        #expect(StateMapAreas.box(for: subdivision.id) != nil, "\(subdivision.id) has no box")
      }
    }
    #expect(StateMapAreas.boxes.count == 72)
  }

  @Test
  func `boxes are well formed and do not cross the antimeridian`() {
    for (code, box) in StateMapAreas.boxes {
      #expect(box.south < box.north, "\(code) south must be below north")
      #expect(box.west < box.east, "\(code) west must be left of east")
      #expect((-85...85).contains(box.south) && (-85...85).contains(box.north), "\(code) latitude out of range")
      #expect((-180...180).contains(box.west) && (-180...180).contains(box.east), "\(code) longitude out of range")
    }
  }

  @Test
  func `every area can be downloaded at regional detail or better`() {
    for (code, box) in StateMapAreas.boxes {
      let best = OfflineMapDownloadPolicy.bestBaseMaximumZoom(in: box.bounds)
      #expect((best ?? 0) >= 7, "\(code) best zoom \(String(describing: best)) is too coarse")
    }
  }

  @Test(arguments: [
    ("US-CO", 11),
    ("US-TX", 10),
    ("US-AK", 8),
    ("US-RI", 14),
    ("CA-NU", 7),
  ])
  func `best zoom is the highest level within the provider limit`(code: String, expected: Int) throws {
    let bounds = try #require(StateMapAreas.box(for: code)).bounds
    let best = try #require(OfflineMapDownloadPolicy.bestBaseMaximumZoom(in: bounds))
    #expect(best == expected)
    #expect(Self.summary(bounds, zoom: best).permitsDownload)
    if best < OfflineMapLayer.base.selectableMaximumZoom.upperBound {
      #expect(!Self.summary(bounds, zoom: best + 1).permitsDownload)
    }
  }

  @Test
  func `permitted zooms are contiguous from the lowest selectable level`() throws {
    let bounds = try #require(StateMapAreas.box(for: "US-CO")).bounds
    let zooms = OfflineMapDownloadPolicy.permittedBaseMaximumZooms(in: bounds)
    #expect(zooms == Array(OfflineMapLayer.base.selectableMaximumZoom.lowerBound...11))
  }

  private static func summary(_ bounds: MLNCoordinateBounds, zoom: Int) -> OfflineMapDownloadPolicy.Summary {
    OfflineMapDownloadPolicy.summary(
      in: bounds,
      options: OfflineMapDownloadOptions(baseMaximumZoom: zoom, topographyMaximumZoom: nil)
    )
  }
}
