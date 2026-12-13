import CoreLocation
import Foundation
import MC1Services
import MC1TAK
import Observation
import OSLog

private let takLogger = Logger(subsystem: "com.mc1", category: "TAKCoordinator")

/// Runs the local TAK server for iTAK and bridges MeshCore to it.
///
/// Stage 1: MeshCore companion contacts that share a location appear in TAK as team members.
/// What TAK clients send is received but not yet relayed to the mesh.
@Observable
@MainActor
final class TAKCoordinator {
  static let shared = TAKCoordinator()

  /// Name of the private channel the team uses for iTAK traffic.
  static let channelName = "iTAK"

  /// Contacts not heard from within this long are left out of TAK.
  static let contactWindow: TimeInterval = 24 * 60 * 60
  /// TAK greys a contact out this long after its last advert.
  static let contactStaleAfterAdvert: TimeInterval = 6 * 60 * 60

  private static let enabledKey = "takServerEnabled"

  let server = TAKServer()
  private(set) var isEnabled: Bool

  @ObservationIgnored private weak var appState: AppState?
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private var contactsTask: Task<Void, Never>?
  @ObservationIgnored private var backgroundSession: CLBackgroundActivitySession?
  @ObservationIgnored private var locationTask: Task<Void, Never>?

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    isEnabled = defaults.bool(forKey: Self.enabledKey)
  }

  /// Called once the app state is ready. Starts the server if TAK was left on.
  func configure(appState: AppState) {
    self.appState = appState
    server.onClientConnected = { [weak self] in
      self?.sendContacts()
    }
    server.onIncoming = { incoming in
      // Stage 2 relays chat and markers to the iTAK channel.
      takLogger.debug("TAK client sent \(String(describing: incoming), privacy: .private)")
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
      self?.sendContacts()
    }
  }

  private func startServer() async {
    do {
      try await server.start()
      keepRunningInBackground(true)
    } catch {
      takLogger.error("TAK server did not start: \(error.localizedDescription)")
    }
  }

  /// iOS suspends a backgrounded app, which would take the server, and iTAK's connection,
  /// down while the user looks at iTAK. A background location session keeps the app running;
  /// iOS shows its location indicator while it is active.
  private func keepRunningInBackground(_ keepRunning: Bool) {
    if keepRunning {
      guard backgroundSession == nil else { return }
      backgroundSession = CLBackgroundActivitySession()
      locationTask = Task {
        do {
          for try await _ in CLLocationUpdate.liveUpdates(.otherNavigation) {
            if Task.isCancelled { break }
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

  private func sendContacts() {
    guard let appState, let dataStore = appState.offlineDataStore, let radioID = appState.currentRadioID else {
      return
    }
    Task {
      do {
        let contacts = try await dataStore.fetchContacts(radioID: radioID)
        for position in Self.positions(from: contacts, now: Date()) {
          await server.send(position)
        }
      } catch {
        takLogger.warning("Could not load contacts for TAK: \(error.localizedDescription)")
      }
    }
  }

  // MARK: - Conversion

  /// TAK positions for companion contacts with a recent location.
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

  /// Stable TAK identity for a MeshCore node: its public-key prefix.
  static func uid(for contact: ContactDTO) -> String {
    "MeshCore-" + contact.publicKey.prefix(6).map { String(format: "%02x", $0) }.joined()
  }
}
