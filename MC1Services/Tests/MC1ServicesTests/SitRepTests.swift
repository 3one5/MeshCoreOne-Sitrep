import Foundation
@testable import MC1Services
import Testing

@Suite("Maidenhead grid")
struct MaidenheadGridTests {
  @Test(arguments: [
    (39.7392, -104.9903, 6, "DM79MR"), // Denver
    (39.7392, -104.9903, 4, "DM79"),
    (39.7392, -104.9903, 10, "DM79MR17DJ"),
    (-33.8688, 151.2093, 6, "QF56OD"), // Sydney
    (51.5072, -0.1276, 6, "IO91WM"), // London
  ])
  func `locator matches published grids`(lat: Double, lon: Double, length: Int, expected: String) {
    #expect(MaidenheadGrid.locator(latitude: lat, longitude: lon, length: length) == expected)
  }

  @Test
  func `four character square spans two by one degrees`() throws {
    let grid = try #require(MaidenheadGrid("dm79"))
    #expect(grid.locator == "DM79")
    #expect(grid.west == -106)
    #expect(grid.east == -104)
    #expect(grid.south == 39)
    #expect(grid.north == 40)
  }

  @Test(arguments: [
    (39.7392, -104.9903),
    (-33.8688, 151.2093),
    (64.8378, -147.7164),
  ])
  func `every length contains the point it was made from`(lat: Double, lon: Double) throws {
    for length in [2, 4, 6, 8, 10] {
      let grid = try #require(MaidenheadGrid(MaidenheadGrid.locator(latitude: lat, longitude: lon, length: length)))
      #expect(grid.south <= lat && lat < grid.north)
      #expect(grid.west <= lon && lon < grid.east)
    }
  }

  @Test(arguments: ["", "D", "DM7", "SM79", "DM7A", "DM79LZ", "DM79MR1", "DM79MRAA"])
  func `malformed locators are rejected`(locator: String) {
    #expect(MaidenheadGrid(locator) == nil)
  }
}

@Suite("SitRep datecode")
struct SitRepDatecodeTests {
  private static func utc(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
  }

  @Test
  func `encodes month day hour and two minute step`() {
    #expect(SitRepDatecode.encode(Self.utc(2026, 12, 12, 17, 30)) == "#LLRP")
    #expect(SitRepDatecode.encode(Self.utc(2026, 1, 31, 0, 58)) == "#A4A3")
    #expect(SitRepDatecode.encode(Self.utc(2026, 7, 4, 23, 1)) == "#GDXA")
  }

  @Test
  func `decodes to the most recent matching date`() {
    let sameDay = SitRepDatecode.decode("#LLRP", reference: Self.utc(2026, 12, 12, 18, 0))
    #expect(sameDay == Self.utc(2026, 12, 12, 17, 30))

    let acrossNewYear = SitRepDatecode.decode("#LLRP", reference: Self.utc(2027, 1, 5, 0, 0))
    #expect(acrossNewYear == Self.utc(2026, 12, 12, 17, 30))

    let slightClockSkew = SitRepDatecode.decode("LLRP", reference: Self.utc(2026, 12, 12, 17, 0))
    #expect(slightClockSkew == Self.utc(2026, 12, 12, 17, 30))
  }

  @Test(arguments: ["#MAAA", "#A5AA", "#AAYA", "#AAA4", "#AAA", "AAAAA"])
  func `invalid datecodes are rejected`(code: String) {
    #expect(!SitRepDatecode.isValid(code))
    #expect(SitRepDatecode.decode(code) == nil)
  }
}

@Suite("SitRep report")
struct SitRepReportTests {
  @Test
  func `parses a map pin report with fields and datecode`() throws {
    let report = try #require(SitRepReport.parse("F!309 123422 DS[BRIDGE OUT] GR[DM79LQ] #LLRP"))
    #expect(report.formID == "F!309")
    #expect(report.answers == Array("123422"))
    #expect(report.fields == ["DS": "BRIDGE OUT", "GR": "DM79LQ"])
    #expect(report.datecode == "#LLRP")
    #expect(report.comment.isEmpty)
    #expect(report.isValidForKnownForm)
    #expect(report.answer(to: "category")?.label == "Flood")
    #expect(report.answer(to: "severity")?.label == "Severe")
    #expect(report.grid?.locator == "DM79LQ")
  }

  @Test(arguments: [
    "KN4AM: F!104 100 ST[CO] GR[DM79] #LLRP",
    "@SITREP F!104 100 ST[CO] GR[DM79] #LLRP",
    "MSG f!104 100 st[co] gr[dm79] #llrp",
  ])
  func `ignores leading sender, group and MSG prefixes`(text: String) throws {
    let report = try #require(SitRepReport.parse(text))
    #expect(report.formID == "F!104")
    #expect(report.answers == Array("100"))
    #expect(report.fields["ST"]?.uppercased() == "CO")
    #expect(report.grid?.locator == "DM79")
    #expect(report.datecode == "#LLRP")
  }

  @Test(arguments: [
    "hello world",
    "F!309",
    "F!309 DS[ONLY A FIELD]",
    "XF!309 123422 GR[DM79]",
  ])
  func `non-reports are ignored`(text: String) {
    #expect(SitRepReport.parse(text) == nil)
  }

  @Test
  func `free comment and unknown forms survive parsing`() throws {
    let report = try #require(SitRepReport.parse("F!001 33Y BOB WAS HERE"))
    #expect(report.formID == "F!001")
    #expect(report.comment == "BOB WAS HERE")
    #expect(report.datecode == nil)
    #expect(!report.isValidForKnownForm)
  }

  @Test
  func `encoding round trips and orders fields by the form`() throws {
    let report = SitRepReport(
      formID: "F!309",
      answers: Array("153412"),
      fields: ["GR": "DM79MR", "DS": "Grass fire"],
      datecode: "#LLRP"
    )
    let text = report.encoded()
    #expect(text == "F!309 153412 DS[GRASS FIRE] GR[DM79MR] #LLRP")
    #expect(text.count <= 133)
    let parsed = try #require(SitRepReport.parse(text))
    #expect(parsed.answers == report.answers)
    #expect(parsed.fields["GR"] == "DM79MR")
  }

  @Test
  func `empty optional fields are left out`() {
    let report = SitRepReport(
      formID: "F!104",
      answers: Array("100"),
      fields: ["FM": "", "ST": "co", "GR": "DM79"],
      datecode: "#LLRP"
    )
    #expect(report.encoded() == "F!104 100 ST[CO] GR[DM79] #LLRP")
  }

  @Test
  func `sanitizing strips framing characters and limits length`() {
    #expect(SitRepReport.sanitizeFieldValue("Road [closed] — 5 mi", maxLength: 15) == "ROAD CLOSED  5 ")
    #expect(SitRepReport.sanitizeFieldValue("ok?", maxLength: nil) == "OK?")
  }

  @Test
  func `expiration follows the form`() throws {
    let created = Date(timeIntervalSince1970: 1_000_000)
    let pin = try #require(SitRepReport.parse("F!309 123433 GR[DM79]"))
    #expect(pin.expirationDate(createdAt: created) == created.addingTimeInterval(3 * 86400))

    let forever = try #require(SitRepReport.parse("F!309 123430 GR[DM79]"))
    #expect(forever.expirationDate(createdAt: created) == nil)

    let checkIn = try #require(SitRepReport.parse("F!104 100 GR[DM79]"))
    #expect(checkIn.expirationDate(createdAt: created) == created.addingTimeInterval(SitRep.checkInLifetime))
  }

  @Test
  func `channel name match is case insensitive`() {
    #expect(SitRep.isSitRepChannel(name: "#SitRep"))
    #expect(!SitRep.isSitRepChannel(name: "#sitreps"))
  }
}
