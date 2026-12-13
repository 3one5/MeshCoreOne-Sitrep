//
//  TAKServer.swift
//  MeshCore Sitrep
//
//  The app-facing TAK server: a loopback-only mutual-TLS listener that iTAK, ATAK or WinTAK
//  connect to as if it were a regular TAK server. Its listener and fan-out logic follow
//  Meshtastic-Apple's TAKServerManager (GPL-3.0, created by niccellular), with the
//  Meshtastic radio bridge removed: the app supplies its own MeshCore bridge through
//  `send(_:)` and `onIncoming`.
//

import Foundation
import Network
import Observation
import OSLog

// MARK: - Public values

/// A team member's position, shown in TAK as a friendly ground unit.
public struct TAKPosition: Sendable, Equatable {
  public var uid: String
  public var callsign: String
  public var latitude: Double
  public var longitude: Double
  public var altitude: Double?
  public var remarks: String?
  /// When TAK greys the unit out if no newer position arrives.
  public var staleAfter: TimeInterval
  /// TAK team color, e.g. "Cyan", "Green".
  public var team: String

  public init(
    uid: String,
    callsign: String,
    latitude: Double,
    longitude: Double,
    altitude: Double? = nil,
    remarks: String? = nil,
    staleAfter: TimeInterval = 30 * 60,
    team: String = "Cyan"
  ) {
    self.uid = uid
    self.callsign = callsign
    self.latitude = latitude
    self.longitude = longitude
    self.altitude = altitude
    self.remarks = remarks
    self.staleAfter = staleAfter
    self.team = team
  }
}

/// A GeoChat message.
public struct TAKChatMessage: Sendable, Equatable {
  public var text: String
  public var senderUID: String
  public var senderCallsign: String
  /// "All Chat Rooms" for the group chat.
  public var chatroom: String

  public init(text: String, senderUID: String, senderCallsign: String, chatroom: String = "All Chat Rooms") {
    self.text = text
    self.senderUID = senderUID
    self.senderCallsign = senderCallsign
    self.chatroom = chatroom
  }
}

/// A map marker or point of interest.
public struct TAKMarker: Sendable, Equatable {
  public var uid: String
  public var name: String
  /// CoT type, e.g. `a-u-G` (unknown ground), `a-h-G` (hostile), `u-d-p` (point).
  public var type: String
  public var latitude: Double
  public var longitude: Double
  public var remarks: String?
  public var staleAfter: TimeInterval

  public init(
    uid: String,
    name: String,
    type: String = "u-d-p",
    latitude: Double,
    longitude: Double,
    remarks: String? = nil,
    staleAfter: TimeInterval = 24 * 60 * 60
  ) {
    self.uid = uid
    self.name = name
    self.type = type
    self.latitude = latitude
    self.longitude = longitude
    self.remarks = remarks
    self.staleAfter = staleAfter
  }
}

/// Something a TAK client sent to the server.
public enum TAKIncoming: Sendable, Equatable {
  /// The TAK user's own position (PLI).
  case position(TAKPosition)
  case chat(TAKChatMessage)
  case marker(TAKMarker)
}

/// A connected TAK client, for display.
public struct TAKClient: Sendable, Equatable, Identifiable {
  public let id: UUID
  public let name: String
  public let connectedAt: Date
}

public enum TAKServerError: LocalizedError, Sendable {
  case certificatesUnavailable(String)
  case noServerCertificate
  case tlsConfigurationFailed
  case dataPackageFailed

  public var errorDescription: String? {
    switch self {
    case let .certificatesUnavailable(reason): "The TAK certificates could not be created: \(reason)"
    case .noServerCertificate: "No TAK server certificate is available."
    case .tlsConfigurationFailed: "The secure connection for TAK could not be set up."
    case .dataPackageFailed: "The iTAK data package could not be created."
    }
  }
}

// MARK: - Server

@MainActor
@Observable
public final class TAKServer {
  /// TAK's standard TLS streaming port.
  public nonisolated static let port: UInt16 = 8089

  public private(set) var isRunning = false
  public private(set) var clients: [TAKClient] = []
  public private(set) var lastError: String?
  /// A TAK client presented a certificate from an older data package; it needs the new one.
  public private(set) var clientNeedsNewDataPackage = false

  /// Called on the main actor for every position, chat or marker a TAK client sends.
  @ObservationIgnored public var onIncoming: (@MainActor (TAKIncoming) -> Void)?
  /// Called when a TAK client connects, so the app can send it the current picture.
  @ObservationIgnored public var onClientConnected: (@MainActor () -> Void)?

  @ObservationIgnored private var listener: NWListener?
  @ObservationIgnored private var connections: [ObjectIdentifier: TAKConnection] = [:]
  @ObservationIgnored private var connectionTasks: [ObjectIdentifier: Task<Void, Never>] = [:]
  @ObservationIgnored private var clientIDs: [ObjectIdentifier: UUID] = [:]
  @ObservationIgnored private let queue = DispatchQueue(label: "com.mc1.sitrep.tak.server")

  public init() {}

  // MARK: Lifecycle

  /// Starts listening on 127.0.0.1:8089. Certificates are created on first start.
  public func start() async throws {
    guard listener == nil else { return }

    let issued: TAKIssuedCertificates
    do {
      issued = try await Task.detached(priority: .userInitiated) {
        try TAKCertificateManager.shared.ensureIssuedCertificates()
      }.value
    } catch {
      let serverError = TAKServerError.certificatesUnavailable(error.localizedDescription)
      lastError = serverError.localizedDescription
      throw serverError
    }

    guard let identity = TAKCertificateManager.shared.getServerIdentity() else {
      lastError = TAKServerError.noServerCertificate.localizedDescription
      throw TAKServerError.noServerCertificate
    }
    guard let secIdentity = sec_identity_create(identity) else {
      lastError = TAKServerError.tlsConfigurationFailed.localizedDescription
      throw TAKServerError.tlsConfigurationFailed
    }

    let tlsOptions = NWProtocolTLS.Options()
    let security = tlsOptions.securityProtocolOptions
    sec_protocol_options_set_local_identity(security, secIdentity)
    sec_protocol_options_set_min_tls_protocol_version(security, .TLSv12)
    sec_protocol_options_set_peer_authentication_required(security, true)

    // Only the client certificate issued by this install may connect.
    let issuedClient = issued.clientCertificate
    sec_protocol_options_set_verify_block(security, { [weak self] _, secTrust, completion in
      let trust = sec_trust_copy_ref(secTrust).takeRetainedValue()
      let presented = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first
        .map { SecCertificateCopyData($0) as Data }
      let accepted = presented == issuedClient
      if !accepted {
        Logger.tak.warning("Rejected a TAK client whose certificate this install did not issue")
        Task { @MainActor in self?.clientNeedsNewDataPackage = true }
      }
      completion(accepted)
    }, queue)

    let tcpOptions = NWProtocolTCP.Options()
    tcpOptions.enableKeepalive = true
    tcpOptions.keepaliveIdle = 60

    let parameters = NWParameters(tls: tlsOptions, tcp: tcpOptions)
    parameters.allowLocalEndpointReuse = true
    // Loopback only: TAK apps on this phone can connect, nothing on the network can.
    parameters.requiredLocalEndpoint = NWEndpoint.hostPort(
      host: NWEndpoint.Host("127.0.0.1"),
      port: NWEndpoint.Port(rawValue: Self.port)!
    )

    let newListener: NWListener
    do {
      newListener = try NWListener(using: parameters)
    } catch {
      lastError = error.localizedDescription
      throw error
    }
    newListener.stateUpdateHandler = { [weak self] state in
      Task { @MainActor in self?.handleListenerState(state) }
    }
    newListener.newConnectionHandler = { [weak self] connection in
      Task { @MainActor in await self?.handleNewConnection(connection) }
    }
    listener = newListener
    newListener.start(queue: queue)
    Logger.tak.info("TAK server starting on 127.0.0.1:\(Self.port)")
  }

  public func stop() {
    listener?.cancel()
    listener = nil
    connectionTasks.values.forEach { $0.cancel() }
    connectionTasks.removeAll()
    let open = Array(connections.values)
    connections.removeAll()
    clientIDs.removeAll()
    clients.removeAll()
    for connection in open {
      Task { await connection.disconnect() }
    }
    isRunning = false
    Logger.tak.info("TAK server stopped")
  }

  /// Issues new certificates. Every TAK client then needs a new data package.
  public func regenerateCertificates() async throws {
    let wasRunning = listener != nil
    stop()
    _ = try await Task.detached(priority: .userInitiated) {
      try TAKCertificateManager.shared.regenerateCertificates()
    }.value
    clientNeedsNewDataPackage = false
    if wasRunning { try await start() }
  }

  /// Builds the data package (server address, client certificate, trust store) that a TAK
  /// client imports to connect. Returns a .zip in the temporary directory.
  public func makeDataPackage(description: String) async throws -> URL {
    let url = await Task.detached(priority: .userInitiated) {
      TAKDataPackageGenerator.shared.generateDataPackage(port: Int(Self.port), description: description)
    }.value
    guard let url else { throw TAKServerError.dataPackageFailed }
    clientNeedsNewDataPackage = false
    return url
  }

  // MARK: Sending to TAK clients

  public func send(_ position: TAKPosition) async {
    var message = CoTMessage.pli(
      uid: position.uid,
      callsign: position.callsign,
      latitude: position.latitude,
      longitude: position.longitude,
      altitude: position.altitude ?? 9_999_999.0,
      team: position.team,
      staleMinutes: max(1, Int(position.staleAfter / 60)),
      remarks: position.remarks
    )
    // Mesh positions carry no battery, speed or course.
    message.status = nil
    message.track = nil
    message.how = "m-g"
    await broadcast(message)
  }

  public func send(_ chat: TAKChatMessage) async {
    await broadcast(Self.chatMessage(chat))
  }

  public func send(_ marker: TAKMarker) async {
    let now = Date()
    let message = CoTMessage(
      uid: marker.uid,
      type: marker.type,
      time: now,
      start: now,
      stale: now.addingTimeInterval(marker.staleAfter),
      how: "h-g-i-g-o",
      latitude: marker.latitude,
      longitude: marker.longitude,
      contact: CoTContact(callsign: marker.name),
      remarks: marker.remarks
    )
    await broadcast(message)
  }

  // MARK: Conversions (internal for tests)

  static func chatMessage(_ chat: TAKChatMessage) -> CoTMessage {
    var message = CoTMessage.chat(
      senderUid: chat.senderUID,
      senderCallsign: chat.senderCallsign,
      message: chat.text,
      chatroom: chat.chatroom
    )
    message.contact = CoTContact(callsign: chat.senderCallsign)
    return message
  }

  /// Classifies what a TAK client sent. Control messages and anything without a place return nil.
  static func incoming(from message: CoTMessage) -> TAKIncoming? {
    if message.type == "b-t-f", let chat = message.chat {
      let text = chat.message.isEmpty ? (message.remarks ?? "") : chat.message
      guard !text.isEmpty else { return nil }
      return .chat(TAKChatMessage(
        text: text,
        senderUID: message.uid,
        senderCallsign: chat.senderCallsign ?? message.contact?.callsign ?? "TAK",
        chatroom: chat.chatroom
      ))
    }
    if message.type.hasPrefix("t-") { return nil } // pings, protocol control
    if isDrawing(type: message.type) { return nil } // shapes keep only their center point here
    let hasPlace = message.latitude != 0 || message.longitude != 0
    guard hasPlace else { return nil }
    if message.type.lowercased().hasPrefix("a-f-g") {
      return .position(TAKPosition(
        uid: message.uid,
        callsign: message.contact?.callsign ?? message.uid,
        latitude: message.latitude,
        longitude: message.longitude,
        altitude: message.hae < 9_999_999 ? message.hae : nil,
        remarks: message.remarks,
        staleAfter: max(60, message.stale.timeIntervalSince(message.time)),
        team: message.group?.name ?? "Cyan"
      ))
    }
    return .marker(TAKMarker(
      uid: message.uid,
      name: message.contact?.callsign ?? message.uid,
      type: message.type,
      latitude: message.latitude,
      longitude: message.longitude,
      remarks: message.remarks,
      staleAfter: max(60, message.stale.timeIntervalSince(message.time))
    ))
  }

  /// Drawings and routes: rectangles, circles, freehand lines, range-and-bearing lines and
  /// routes. Their geometry isn't carried, so they aren't treated as point markers.
  static func isDrawing(type: String) -> Bool {
    let lower = type.lowercased()
    if lower == "u-d-p" { return false } // a plain point
    return lower.hasPrefix("u-d-") || lower.hasPrefix("u-rb") || lower.hasPrefix("u-r-b") || lower.hasPrefix("b-m-r")
  }

  // MARK: Listener and connections

  private func handleListenerState(_ state: NWListener.State) {
    switch state {
    case .ready:
      isRunning = true
      lastError = nil
      Logger.tak.info("TAK server listening on 127.0.0.1:\(Self.port)")
    case let .failed(error):
      isRunning = false
      lastError = error.localizedDescription
      Logger.tak.error("TAK server failed: \(error.localizedDescription)")
      stop()
    case .cancelled:
      isRunning = false
    case let .waiting(error):
      Logger.tak.warning("TAK server waiting: \(error.localizedDescription)")
    default:
      break
    }
  }

  private func handleNewConnection(_ nwConnection: NWConnection) async {
    let key = ObjectIdentifier(nwConnection)
    let connection = TAKConnection(connection: nwConnection)
    connections[key] = connection
    let events = await connection.start()
    connectionTasks[key] = Task { [weak self] in
      for await event in events {
        await self?.handle(event, from: key)
      }
      self?.remove(key)
    }
  }

  private func handle(_ event: TAKConnectionEvent, from key: ObjectIdentifier) async {
    switch event {
    case let .connected(info):
      let id = UUID()
      clientIDs[key] = id
      clients.append(TAKClient(id: id, name: info.displayName, connectedAt: info.connectedAt))
      clientNeedsNewDataPackage = false
      Logger.tak.info("TAK client connected: \(info.displayName)")
      onClientConnected?()
    case let .clientInfoUpdated(info):
      if let id = clientIDs[key], let index = clients.firstIndex(where: { $0.id == id }) {
        clients[index] = TAKClient(id: id, name: info.displayName, connectedAt: clients[index].connectedAt)
      }
    case let .message(message, _):
      if let incoming = Self.incoming(from: message) {
        onIncoming?(incoming)
      }
      // Let other TAK apps on this phone see it without a round trip through the mesh.
      if let raw = message.sourceEventXml {
        await broadcastRaw(raw, except: key)
      } else {
        await broadcast(message, except: key)
      }
    case .disconnected:
      remove(key)
    case let .error(error):
      Logger.tak.error("TAK client error: \(error.localizedDescription)")
    }
  }

  private func remove(_ key: ObjectIdentifier) {
    connectionTasks.removeValue(forKey: key)?.cancel()
    connections.removeValue(forKey: key)
    if let id = clientIDs.removeValue(forKey: key) {
      clients.removeAll { $0.id == id }
      Logger.tak.info("TAK client disconnected")
    }
  }

  private func broadcast(_ message: CoTMessage, except sender: ObjectIdentifier? = nil) async {
    for (key, connection) in Array(connections) where key != sender {
      do {
        try await connection.send(message)
      } catch {
        Logger.tak.error("Failed to send to TAK client: \(error.localizedDescription)")
        remove(key)
      }
    }
  }

  private func broadcastRaw(_ xml: String, except sender: ObjectIdentifier? = nil) async {
    for (key, connection) in Array(connections) where key != sender {
      do {
        try await connection.sendRawXML(xml)
      } catch {
        remove(key)
      }
    }
  }
}
