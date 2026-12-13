import CoreLocation
import Foundation
import MC1Services
import Observation
import OSLog

private let teamLogger = Logger(subsystem: "com.mc1", category: "TeamTracker")

/// Shares this phone's position with the team over a private channel, and knows which channel
/// that is so the map can show teammates' positions.
///
/// Positions go out as compact `P1` lines (`TeamPositionCodec`) when the phone has moved far
/// enough, no more often than the chosen interval, plus an optional resend while not moving.
/// They never go into public adverts. While sharing, a background location session keeps the
/// app running with the phone in a pocket; iOS shows its location indicator.
@Observable
@MainActor
final class TeamTracker {
  static let shared = TeamTracker()

  /// Suggested name for a new team channel.
  static let defaultChannelName = "Team"
  /// A teammate fades on the map this long after their last position.
  nonisolated static let staleAfter: TimeInterval = 15 * 60
  /// A teammate leaves the map this long after their last position.
  nonisolated static let hideAfter: TimeInterval = 24 * 60 * 60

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
  /// Choices for resending an unchanged position so teammates don't fade; 0 means never.
  static let stationaryResendOptions: [TimeInterval] = [0, 10 * 60, 30 * 60, 60 * 60]
  static let defaultStationaryResend: TimeInterval = 10 * 60

  static var usesUSUnits: Bool {
    Locale.current.measurementSystem == .us
  }

  private static let channelNameKey = "teamChannelName"
  private static let sharePositionKey = "teamSharePosition"
  private static let positionIntervalKey = "teamPositionInterval"
  private static let minimumMovementKey = "teamMinimumMovement"
  private static let stationaryResendKey = "teamStationaryResend"
  /// Fixes less accurate than this aren't sent.
  private static let maximumAccuracy: CLLocationAccuracy = 200

  /// Name of the private channel used for team positions; nil when none is chosen.
  var channelName: String? {
    didSet {
      defaults.set(channelName, forKey: Self.channelNameKey)
      lastPositionSentAt = nil
      lastSentLocation = nil
      updateBackgroundSession()
    }
  }
  var sharesPosition: Bool {
    didSet {
      defaults.set(sharesPosition, forKey: Self.sharePositionKey)
      updateBackgroundSession()
    }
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
  @ObservationIgnored private var backgroundSession: CLBackgroundActivitySession?
  @ObservationIgnored private var locationTask: Task<Void, Never>?
  @ObservationIgnored private var lastSentLocation: CLLocation?

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    let storedName = defaults.string(forKey: Self.channelNameKey)
    channelName = (storedName?.isEmpty ?? true) ? nil : storedName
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

  /// Called once the app state is ready. Resumes sharing if it was on.
  func configure(appState: AppState) {
    self.appState = appState
    updateBackgroundSession()
  }

  /// Sharing is active when it's switched on and a team channel is chosen.
  var isSharing: Bool {
    sharesPosition && channelName != nil
  }

  func isTeamChannel(_ channel: ChannelDTO) -> Bool {
    guard let channelName else { return false }
    return channel.name.caseInsensitiveCompare(channelName) == .orderedSame
  }

  // MARK: - Sending

  private func updateBackgroundSession() {
    let shouldRun = isSharing && appState != nil
    if shouldRun {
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
          teamLogger.warning("Location updates ended: \(error.localizedDescription)")
        }
      }
    } else {
      locationTask?.cancel()
      locationTask = nil
      backgroundSession?.invalidate()
      backgroundSession = nil
    }
  }

  private func handleOwnLocation(_ location: CLLocation) async {
    guard isSharing, location.horizontalAccuracy >= 0, location.horizontalAccuracy <= Self.maximumAccuracy else {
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
    let text = TeamPositionCodec.encode(Self.codecPosition(from: location))
    lastPositionSentAt = now
    if await sendToTeamChannel(text) {
      lastSentLocation = location
    } else {
      lastPositionSentAt = nil
    }
  }

  private func sendToTeamChannel(_ text: String) async -> Bool {
    guard let appState,
          let queue = appState.services?.chatSendQueueService,
          let store = appState.offlineDataStore,
          let radioID = appState.currentRadioID,
          let channels = try? await store.fetchChannels(radioID: radioID),
          let channel = channels.first(where: { isTeamChannel($0) }) else { return false }
    do {
      _ = try await queue.enqueueChannelMessage(
        text: text,
        to: channel,
        localNodeName: appState.connectedDevice?.nodeName
      )
      return true
    } catch {
      teamLogger.warning("Could not queue a team position: \(error.localizedDescription)")
      return false
    }
  }

  // MARK: - Rules (static for tests)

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

  static func codecPosition(from location: CLLocation) -> TeamPositionCodec.Position {
    let isMoving = location.speed >= 0.5
    return TeamPositionCodec.Position(
      latitude: location.coordinate.latitude,
      longitude: location.coordinate.longitude,
      altitude: location.verticalAccuracy > 0 ? Int(location.altitude.rounded()) : nil,
      course: isMoving && location.course >= 0 ? Int(location.course.rounded()) % 360 : nil,
      speed: isMoving ? (location.speed * 10).rounded() / 10 : nil
    )
  }

  /// The option nearest `value`, so a choice made under other units still maps to a row.
  static func closest(to value: Double, in options: [Double]) -> Double {
    options.min { abs($0 - value) < abs($1 - value) } ?? value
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
}
