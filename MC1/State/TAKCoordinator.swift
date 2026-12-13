import CoreLocation
import Foundation
import MC1Services
import MC1TAK
import Observation
import OSLog

private let takLogger = Logger(subsystem: "com.mc1", category: "TAKCoordinator")

/// Runs the local TAK server for iTAK and bridges it to MeshCore.
///
/// - **iTAK channel** (private, chat): mirrors TAK group chat both ways as plain text.
/// - **iTAKdata channel** (private, data): this phone's position goes out as compact
///   `P1` lines and markers dropped in TAK as `M1` lines (see `TAKMeshCodec`); teammates'
///   lines come back as TAK team members and markers.
/// - MeshCore contacts that share a location in their adverts appear as team members.
/// - SitReps from SitRep channels appear as TAK markers, on this phone only.
@Observable
@MainActor
final class TAKCoordinator {
  static let shared = TAKCoordinator()

  /// Private channel for TAK group chat.
  static let chatChannelName = "iTAK"
  /// Private channel for positions and markers.
  static let dataChannelName = "iTAKdata"

  /// Contacts not heard from within this long are left out of TAK.
  static let contactWindow: TimeInterval = 24 * 60 * 60
  /// TAK greys a contact out this long after its last advert.
  static let contactStaleAfterAdvert: TimeInterval = 6 * 60 * 60
  /// A teammate's iTAKdata position greys out this long after it was sent.
  static let teamPositionStaleAfter: TimeInterval = 15 * 60
  /// Choices for how often this phone may send its position.
  static let positionIntervals: [TimeInterval] = [30, 60, 120, 300, 600]
  /// Choices for how far this phone must move before its position is sent again, in meters:
  /// round feet and miles where the phone uses US units, round meters elsewhere.
  static var movementOptions: [CLLocationDistance] {
    usesUSUnits
      ? [50, 100, 250, 500].map { $0 * 0.3048 } + [0.25, 0.5, 1].map { $0 * 1609.344 }
      : [10, 25, 50, 100, 250, 500, 1000]
  }
  static var defaultMovement: CLLocationDistance {
    usesUSUnits ? 100 * 0.3048 : 25
  }
  /// Choices for resending an unchanged position so teammates don't go grey; 0 means never.
  static let stationaryResendOptions: [TimeInterval] = [0, 10 * 60, 30 * 60, 60 * 60]
  static let defaultStationaryResend: TimeInterval = 10 * 60

  static var usesUSUnits: Bool {
    Locale.current.measurementSystem == .us
  }
  /// On start, iTAKdata messages this recent are replayed so teammates show up at once.
  static let dataBackfill: TimeInterval = 30 * 60
  /// SitReps without an expiration leave TAK after this long.
  static let sitRepDefaultStale: TimeInterval = 7 * 24 * 60 * 60

  private static let enabledKey = "takServerEnabled"
  private static let sharePositionKey = "takSharePosition"
  private static let positionIntervalKey = "takPositionInterval"
  private static let minimumMovementKey = "takMinimumMovement"
  private static let stationaryResendKey = "takStationaryResend"
  private static let groupChatroom = "All Chat Rooms"
  private static let channelFetchLimit = 100
  private static let sitRepFetchLimit = 500

  let server = TAKServer()
  private(set) var isEnabled: Bool
  var sharesPosition: Bool {
    didSet { defaults.set(sharesPosition, forKey: Self.sharePositionKey) }
  }
  var positionInterval: TimeInterval {
    didSet { defaults.set(positionInterval, forKey: Self.positionIntervalKey) }
  }
  /// Send a new position only after moving at least this far (meters).
  var minimumMovement: CLLocationDistance {
    didSet { defaults.set(minimumMovement, forKey: Self.minimumMovementKey) }
  }
  /// Resend an unchanged position this often; 0 means only send after moving.
  var stationaryResend: TimeInterval {
    didSet { defaults.set(stationaryResend, forKey: Self.stationaryResendKey) }
  }
  private(set) var lastPositionSentAt: Date?

  @ObservationIgnored private weak var appState: AppState?
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private var contactsTask: Task<Void, Never>?
  @ObservationIgnored private var backgroundSession: CLBackgroundActivitySession?
  @ObservationIgnored private var locationTask: Task<Void, Never>?
  @ObservationIgnored private var lastSentLocation: CLLocation?
  /// Newest message handled per channel name.
  @ObservationIgnored private var watermarks: [String: Date] = [:]
  @ObservationIgnored private var isRelaying = false
  @ObservationIgnored private var relayAgain = false
  /// Latest iTAKdata position per TAK uid, with when it was sent, for newly connected clients.
  @ObservationIgnored private var teamPositions: [String: (position: TAKPosition, sentAt: Date)] = [:]
  /// Chat text this app sent on TAK's behalf, so its echo isn't relayed back to TAK.
  @ObservationIgnored private var relayedChat: [String] = []
  /// Last M1 text sent per TAK marker uid, so unchanged markers aren't resent.
  @ObservationIgnored private var sentMarkers: [String: String] = [:]
  @ObservationIgnored private var sentSitReps: Set<UUID> = []

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    isEnabled = defaults.bool(forKey: Self.enabledKey)
    sharesPosition = defaults.object(forKey: Self.sharePositionKey) as? Bool ?? true
    let interval = defaults.double(forKey: Self.positionIntervalKey)
    positionInterval = Self.positionIntervals.contains(interval) ? interval : 60
    let storedMovement = defaults.double(forKey: Self.minimumMovementKey)
    minimumMovement = storedMovement > 0
      ? Self.closest(to: storedMovement, in: Self.movementOptions)
      : Self.defaultMovement
    let storedResend = defaults.object(forKey: Self.stationaryResendKey) as? Double
    stationaryResend = storedResend.flatMap { Self.stationaryResendOptions.contains($0) ? $0 : nil }
      ?? Self.defaultStationaryResend
  }

  /// The option nearest `value`, so a choice made under other units still maps to a row.
  static func closest(to value: Double, in options: [Double]) -> Double {
    options.min { abs($0 - value) < abs($1 - value) } ?? value
  }

  // MARK: - Lifecycle

  /// Called once the app state is ready. Starts the server if TAK was left on.
  func configure(appState: AppState) {
    self.appState = appState
    server.onClientConnected = { [weak self] in
      self?.sendSnapshot()
    }
    server.onIncoming = { [weak self] incoming in
      self?.handleFromTAK(incoming)
    }
    if isEnabled, !server.isRunning {
      Task { await startServer() }
    }
  }

  func setEnabled(_ enabled: Bool) async {
    isEnabled = enabled
    defaults.set(enabled, forKey: Self.enabledKey)
    if enabled {
      await startServer()
    } else {
      server.stop()
      keepRunningInBackground(false)
    }
  }

  /// The data package a TAK client imports to connect to this phone's server.
  func makeDataPackage() async throws -> URL {
    try await server.makeDataPackage(description: "MeshCore Sitrep")
  }

  /// Contacts changed: refresh TAK, coalescing bursts such as a contact sync.
  func contactsChanged() {
    guard server.isRunning, !server.clients.isEmpty else { return }
    contactsTask?.cancel()
    contactsTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(2))
      guard !Task.isCancelled else { return }
      await self?.sendContacts()
    }
  }

  /// New messages arrived: relay iTAK chat, iTAKdata and new SitReps to TAK.
  func messagesChanged() {
    guard server.isRunning else { return }
    Task { await relayFromMesh() }
  }

  private func startServer() async {
    do {
      try await server.start()
      let now = Date()
      // Replay recent team positions, but not old chat.
      watermarks[Self.dataChannelName] = watermarks[Self.dataChannelName] ?? now.addingTimeInterval(-Self.dataBackfill)
      watermarks[Self.chatChannelName] = watermarks[Self.chatChannelName] ?? now
      keepRunningInBackground(true)
      await relayFromMesh()
    } catch {
      takLogger.error("TAK server did not start: \(error.localizedDescription)")
    }
  }

  /// iOS suspends a backgrounded app, which would take the server, and iTAK's connection,
  /// down while the user looks at iTAK. A background location session keeps the app running;
  /// iOS shows its location indicator while it is active. Its updates also drive this phone's
  /// position on the iTAKdata channel.
  private func keepRunningInBackground(_ keepRunning: Bool) {
    if keepRunning {
      guard backgroundSession == nil else { return }
      backgroundSession = CLBackgroundActivitySession()
      locationTask = Task { [weak self] in
        do {
          for try await update in CLLocationUpdate.liveUpdates(.otherNavigation) {
            if Task.isCancelled { break }
            if let location = update.location {
              await self?.handleOwnLocation(location)
            }
          }
        } catch {
          takLogger.warning("Background location ended: \(error.localizedDescription)")
        }
      }
    } else {
      locationTask?.cancel()
      locationTask = nil
      backgroundSession?.invalidate()
      backgroundSession = nil
    }
  }

  // MARK: - TAK → mesh

  private func handleFromTAK(_ incoming: TAKIncoming) {
    switch incoming {
    case let .chat(chat):
      // Only group chat maps to the team channel.
      guard chat.chatroom == Self.groupChatroom else { return }
      Task { await sendChat(chat.text) }
    case let .marker(marker):
      // Markers this app put into TAK aren't sent back out.
      guard !marker.uid.hasPrefix("MeshCore-"), !marker.uid.hasPrefix("SitRep-") else { return }
      let text = TAKMeshCodec.encode(TAKMeshCodec.Marker(
        latitude: marker.latitude, longitude: marker.longitude, type: marker.type, name: marker.name
      ))
      guard sentMarkers[marker.uid] != text else { return }
      sentMarkers[marker.uid] = text
      Task { await send(text, toChannelNamed: Self.dataChannelName) }
    case .position:
      // This phone's own position goes out from its GPS (handleOwnLocation).
      break
    }
  }

  private func sendChat(_ text: String) async {
    let nodeName = appState?.connectedDevice?.nodeName ?? ""
    let maxBytes = ProtocolLimits.maxChannelMessageLength(nodeNameByteCount: nodeName.utf8.count)
    for chunk in TAKMeshCodec.chatChunks(text, maxBytes: maxBytes) {
      if await send(chunk, toChannelNamed: Self.chatChannelName) {
        relayedChat.append(chunk)
      }
    }
    if relayedChat.count > 50 { relayedChat.removeFirst(relayedChat.count - 50) }
  }

  private func handleOwnLocation(_ location: CLLocation) async {
    guard isEnabled, sharesPosition, location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 200 else {
      return
    }
    let now = Date()
    if let lastSent = lastPositionSentAt {
      let moved = lastSentLocation.map { location.distance(from: $0) } ?? .infinity
      guard Self.shouldSendPosition(
        elapsed: now.timeIntervalSince(lastSent),
        moved: moved,
        minimumInterval: positionInterval,
        minimumMovement: minimumMovement,
        stationaryResend: stationaryResend
      ) else { return }
    }
    let text = TAKMeshCodec.encode(Self.codecPosition(from: location))
    lastPositionSentAt = now
    if await send(text, toChannelNamed: Self.dataChannelName) {
      lastSentLocation = location
    } else {
      lastPositionSentAt = nil
    }
  }

  /// Whether a new fix should be sent, given time and distance since the last one sent.
  static func shouldSendPosition(
    elapsed: TimeInterval,
    moved: CLLocationDistance,
    minimumInterval: TimeInterval,
    minimumMovement: CLLocationDistance,
    stationaryResend: TimeInterval
  ) -> Bool {
    guard elapsed >= minimumInterval else { return false }
    if moved >= minimumMovement { return true }
    return stationaryResend > 0 && elapsed >= stationaryResend
  }

  /// Display text for a movement option, in the units it was chosen in.
  static func movementLabel(_ meters: CLLocationDistance) -> String {
    let style = Measurement<UnitLength>.FormatStyle(
      width: .abbreviated,
      usage: .asProvided,
      numberFormatStyle: .number.precision(.fractionLength(0...2))
    )
    if usesUSUnits {
      let feet = meters / 0.3048
      return feet < 1000
        ? Measurement(value: feet.rounded(), unit: UnitLength.feet).formatted(style)
        : Measurement(value: meters / 1609.344, unit: UnitLength.miles).formatted(style)
    }
    return meters < 1000
      ? Measurement(value: meters.rounded(), unit: UnitLength.meters).formatted(style)
      : Measurement(value: meters / 1000, unit: UnitLength.kilometers).formatted(style)
  }

  static func codecPosition(from location: CLLocation) -> TAKMeshCodec.Position {
    let isMoving = location.speed >= 0.5
    return TAKMeshCodec.Position(
      latitude: location.coordinate.latitude,
      longitude: location.coordinate.longitude,
      altitude: location.verticalAccuracy > 0 ? Int(location.altitude.rounded()) : nil,
      course: isMoving && location.course >= 0 ? Int(location.course.rounded()) % 360 : nil,
      speed: isMoving ? (location.speed * 10).rounded() / 10 : nil
    )
  }

  /// Queues `text` on the named channel. False when that channel or the radio isn't available.
  @discardableResult
  private func send(_ text: String, toChannelNamed name: String) async -> Bool {
    guard let appState,
          let queue = appState.services?.chatSendQueueService,
          let channel = await channel(named: name) else { return false }
    do {
      _ = try await queue.enqueueChannelMessage(
        text: text,
        to: channel,
        localNodeName: appState.connectedDevice?.nodeName
      )
      return true
    } catch {
      takLogger.warning("Could not queue a message on \(name, privacy: .public): \(error.localizedDescription)")
      return false
    }
  }

  private func channel(named name: String) async -> ChannelDTO? {
    guard let appState, let store = appState.offlineDataStore, let radioID = appState.currentRadioID,
          let channels = try? await store.fetchChannels(radioID: radioID) else { return nil }
    return channels.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
  }

  // MARK: - Mesh → TAK

  /// Everything a newly connected TAK client should see.
  private func sendSnapshot() {
    Task {
      await sendContacts()
      let now = Date()
      for (position, sentAt) in teamPositions.values {
        var current = position
        current.staleAfter = max(60, sentAt.addingTimeInterval(Self.teamPositionStaleAfter).timeIntervalSince(now))
        await server.send(current)
      }
      sentSitReps.removeAll()
      await sendSitReps()
    }
  }

  private func relayFromMesh() async {
    guard !isRelaying else {
      relayAgain = true
      return
    }
    isRelaying = true
    defer { isRelaying = false }
    repeat {
      relayAgain = false
      await relayChannels()
      await sendSitReps()
    } while relayAgain
  }

  private func relayChannels() async {
    guard let appState, let store = appState.offlineDataStore, let radioID = appState.currentRadioID,
          let channels = try? await store.fetchChannels(radioID: radioID) else { return }
    for name in [Self.chatChannelName, Self.dataChannelName] {
      guard let channel = channels.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }),
            let messages = try? await store.fetchMessages(
              radioID: radioID, channelIndex: channel.index, limit: Self.channelFetchLimit, offset: 0
            ) else { continue }
      let since = watermarks[name] ?? Date()
      let fresh = messages.filter { $0.createdAt > since }.sorted { $0.createdAt < $1.createdAt }
      if let newest = fresh.last?.createdAt { watermarks[name] = newest }
      for message in fresh {
        if name == Self.chatChannelName {
          await relayChat(message)
        } else {
          await relayData(message)
        }
      }
    }
  }

  private func relayChat(_ message: MessageDTO) async {
    let sender: String
    if message.direction == .outgoing {
      // Sent from iTAK through this app: iTAK already shows it.
      if let index = relayedChat.firstIndex(of: message.text) {
        relayedChat.remove(at: index)
        return
      }
      sender = appState?.connectedDevice?.nodeName ?? "Me"
    } else {
      sender = message.senderNodeName ?? "MeshCore"
    }
    await server.send(TAKChatMessage(
      text: message.text,
      senderUID: Self.uid(forSender: sender),
      senderCallsign: sender,
      chatroom: Self.groupChatroom
    ))
  }

  private func relayData(_ message: MessageDTO) async {
    // Our own lines: TAK already knows this phone's position and its markers.
    guard message.direction == .incoming else { return }
    let sender = message.senderNodeName ?? "MeshCore"
    let now = Date()
    if let position = Self.teamPosition(from: message.text, sender: sender, sentAt: message.createdAt, now: now) {
      teamPositions[position.uid] = (position, message.createdAt)
      await server.send(position)
    } else if let marker = Self.teamMarker(from: message.text, sender: sender) {
      await server.send(marker)
    }
  }

  static func teamPosition(from text: String, sender: String, sentAt: Date, now: Date) -> TAKPosition? {
    guard let decoded = TAKMeshCodec.decodePosition(text) else { return nil }
    let remarks = [
      "MeshCore iTAKdata",
      decoded.speed.map { String(format: "%.1f m/s", $0) },
      decoded.course.map { "\($0)°" },
    ].compactMap { $0 }.joined(separator: " · ")
    return TAKPosition(
      uid: uid(forSender: sender),
      callsign: sender,
      latitude: decoded.latitude,
      longitude: decoded.longitude,
      altitude: decoded.altitude.map(Double.init),
      remarks: remarks,
      staleAfter: max(60, sentAt.addingTimeInterval(teamPositionStaleAfter).timeIntervalSince(now))
    )
  }

  static func teamMarker(from text: String, sender: String) -> TAKMarker? {
    guard let decoded = TAKMeshCodec.decodeMarker(text) else { return nil }
    return TAKMarker(
      uid: "MeshCore-marker-" + stableHash(sender + "|" + text),
      name: decoded.name.isEmpty ? sender : decoded.name,
      type: decoded.type,
      latitude: decoded.latitude,
      longitude: decoded.longitude,
      remarks: "From \(sender) via MeshCore"
    )
  }

  private func sendContacts() async {
    guard let appState, let store = appState.offlineDataStore, let radioID = appState.currentRadioID else { return }
    do {
      let contacts = try await store.fetchContacts(radioID: radioID)
      for position in Self.positions(from: contacts, now: Date()) {
        await server.send(position)
      }
    } catch {
      takLogger.warning("Could not load contacts for TAK: \(error.localizedDescription)")
    }
  }

  private func sendSitReps() async {
    guard !server.clients.isEmpty,
          let appState, let store = appState.offlineDataStore, let radioID = appState.currentRadioID,
          let allChannels = try? await store.fetchChannels(radioID: radioID) else { return }
    let channels = allChannels.filter { SitRepChannelSettings.shared.isEnabled($0) }
    var messages: [MessageDTO] = []
    for channel in channels {
      if let batch = try? await store.fetchMessages(
        radioID: radioID, channelIndex: channel.index, limit: Self.sitRepFetchLimit, offset: 0
      ) {
        messages += batch
      }
    }
    let now = Date()
    let items = SitRepMapItem.items(
      from: messages,
      channelNames: Dictionary(channels.map { ($0.index, $0.name) }, uniquingKeysWith: { first, _ in first }),
      localNodeName: appState.connectedDevice?.nodeName,
      now: now
    )
    for item in items where !sentSitReps.contains(item.id) {
      sentSitReps.insert(item.id)
      await server.send(Self.marker(for: item, now: now))
    }
  }

  static func marker(for item: SitRepMapItem, now: Date) -> TAKMarker {
    var lines: [String] = []
    if let form = item.report.form {
      for (question, code) in zip(form.questions, item.report.answers) {
        if let option = question.option(for: code) { lines.append("\(question.title): \(option.label)") }
      }
    }
    lines.append("Grid: \(item.grid.locator)")
    if !item.senderName.isEmpty { lines.append("From: \(item.senderName)") }
    if !item.channelName.isEmpty { lines.append("Channel: \(item.channelName)") }
    if !item.report.comment.isEmpty { lines.append(item.report.comment) }
    let staleAfter = item.expiresAt.map { max(60, $0.timeIntervalSince(now)) } ?? sitRepDefaultStale
    return TAKMarker(
      uid: "SitRep-\(item.id.uuidString)",
      name: "SitRep: \(item.mapLabel)",
      type: "u-d-p",
      latitude: item.coordinate.latitude,
      longitude: item.coordinate.longitude,
      remarks: lines.joined(separator: "\n"),
      staleAfter: staleAfter
    )
  }

  // MARK: - Contacts

  /// TAK positions for companion contacts with a recent advert location.
  static func positions(from contacts: [ContactDTO], now: Date) -> [TAKPosition] {
    contacts.compactMap { contact in
      guard contact.type == .chat,
            !contact.isMyNode,
            !contact.isBlocked,
            contact.hasLocation else { return nil }
      let advertDate = Date(timeIntervalSince1970: TimeInterval(contact.lastAdvertTimestamp))
      guard now.timeIntervalSince(advertDate) <= contactWindow else { return nil }
      let staleAt = advertDate.addingTimeInterval(contactStaleAfterAdvert)
      return TAKPosition(
        uid: uid(for: contact),
        callsign: contact.displayName,
        latitude: contact.latitude,
        longitude: contact.longitude,
        remarks: "MeshCore contact",
        staleAfter: max(60, staleAt.timeIntervalSince(now))
      )
    }
  }

  // MARK: - Identity

  /// Stable TAK identity for a MeshCore node: its public-key prefix.
  static func uid(for contact: ContactDTO) -> String {
    "MeshCore-" + contact.publicKey.prefix(6).map { String(format: "%02x", $0) }.joined()
  }

  /// TAK identity for a channel sender, who is known only by name.
  static func uid(forSender name: String) -> String {
    "MeshCore-team-" + stableHash(name.lowercased())
  }

  /// FNV-1a, so identities stay the same across launches (unlike `hashValue`).
  static func stableHash(_ text: String) -> String {
    var hash: UInt64 = 0xCBF2_9CE4_8422_2325
    for byte in text.utf8 {
      hash ^= UInt64(byte)
      hash = hash &* 0x0000_0100_0000_01B3
    }
    return String(hash, radix: 16)
  }
}
