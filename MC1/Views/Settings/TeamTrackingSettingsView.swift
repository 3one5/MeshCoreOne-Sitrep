import MC1Services
import OSLog
import Security
import SwiftUI

private let teamSettingsLogger = Logger(subsystem: "com.mc1", category: "TeamTrackingSettings")

/// Settings → Team Tracking: choose or create the private team channel, share it, and control
/// how often this phone's position goes out on it.
struct TeamTrackingSettingsView: View {
  @Environment(\.appState) private var appState
  @Environment(\.appTheme) private var theme

  @State private var channels: [ChannelDTO] = []
  @State private var newChannelName = TeamTracker.defaultChannelName
  @State private var isCreating = false
  @State private var createProblem: String?

  private var tracker: TeamTracker { TeamTracker.shared }

  var body: some View {
    Form {
      channelSection
      if let channel = selectedChannel {
        shareSection(channel)
      }
      createSection
      positionSection
    }
    .themedCanvas(theme)
    .navigationTitle(L10n.Settings.Team.title)
    .task(id: appState.conversationsVersion) {
      await loadChannels()
    }
  }

  // MARK: - Sections

  private var channelSection: some View {
    Section {
      Picker(L10n.Settings.Team.channelPicker, selection: Binding(
        get: { selectedChannel?.name },
        set: { tracker.channelName = $0 }
      )) {
        Text(L10n.Settings.Team.channelNone).tag(String?.none)
        ForEach(channels) { channel in
          Text(channel.name).tag(String?.some(channel.name))
        }
        // Keep a chosen channel selectable while the radio's channel list loads.
        if let name = tracker.channelName, selectedChannel == nil {
          Text(name).tag(String?.some(name))
        }
      }
    } header: {
      Text(L10n.Settings.Team.channelHeader)
    } footer: {
      if let selectedChannel, !Self.isPrivate(selectedChannel) {
        Text(L10n.Settings.Team.openChannelWarning(selectedChannel.name))
          .foregroundStyle(.orange)
      } else {
        Text(L10n.Settings.Team.channelFooter)
      }
    }
    .themedRowBackground(theme)
  }

  private func shareSection(_ channel: ChannelDTO) -> some View {
    Section {
      HStack {
        Spacer()
        VStack(spacing: 8) {
          if let image = QRCodeGenerator.generate(from: channelURI(channel)) {
            Image(uiImage: image)
              .interpolation(.none)
              .resizable()
              .scaledToFit()
              .frame(width: 180, height: 180)
              .accessibilityLabel(L10n.Settings.Team.qrLabel(channel.name))
          }
          Text(L10n.Settings.Team.scanHint(channel.name))
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        Spacer()
      }
      ShareLink(item: channelURI(channel)) {
        TintedLabel(L10n.Settings.Team.shareChannel(channel.name), systemImage: "person.2.badge.plus")
      }
    } header: {
      Text(L10n.Settings.Team.shareHeader)
    } footer: {
      Text(L10n.Settings.Team.shareFooter)
    }
    .themedRowBackground(theme)
  }

  private var createSection: some View {
    Section {
      TextField(L10n.Settings.Team.newChannelName, text: $newChannelName)
        .autocorrectionDisabled()
      Button(action: createChannel) {
        HStack {
          TintedLabel(L10n.Settings.Team.createChannel, systemImage: "plus.circle")
          Spacer()
          if isCreating { ProgressView() }
        }
        .contentShape(Rectangle())
      }
      .disabled(isCreating)
      if isCreating {
        Text(L10n.Settings.Team.creating)
          .font(.footnote)
          .foregroundStyle(.secondary)
      } else if let createProblem {
        Text(createProblem)
          .font(.footnote)
          .foregroundStyle(.red)
      }
    } header: {
      Text(L10n.Settings.Team.createHeader)
    } footer: {
      Text(L10n.Settings.Team.createFooter)
    }
    .themedRowBackground(theme)
  }

  private var positionSection: some View {
    Section {
      Toggle(L10n.Settings.Team.sharePosition, isOn: Binding(
        get: { tracker.sharesPosition },
        set: { tracker.sharesPosition = $0 }
      ))
      Group {
        Picker(L10n.Settings.Team.minimumMovement, selection: Binding(
          get: { tracker.minimumMovement },
          set: { tracker.minimumMovement = $0 }
        )) {
          ForEach(TeamTracker.movementOptions, id: \.self) { meters in
            Text(TeamTracker.movementLabel(meters)).tag(meters)
          }
        }
        Picker(L10n.Settings.Team.positionInterval, selection: Binding(
          get: { tracker.positionInterval },
          set: { tracker.positionInterval = $0 }
        )) {
          ForEach(TeamTracker.positionIntervals, id: \.self) { interval in
            Text(Duration.seconds(interval).formatted(.units(allowed: [.minutes, .seconds], width: .wide)))
              .tag(interval)
          }
        }
        Picker(L10n.Settings.Team.stationaryResend, selection: Binding(
          get: { tracker.stationaryResend },
          set: { tracker.stationaryResend = $0 }
        )) {
          ForEach(TeamTracker.stationaryResendOptions, id: \.self) { interval in
            if interval == 0 {
              Text(L10n.Settings.Team.stationaryResendNever).tag(interval)
            } else {
              Text(Duration.seconds(interval).formatted(.units(allowed: [.hours, .minutes], width: .wide)))
                .tag(interval)
            }
          }
        }
      }
      .disabled(!tracker.sharesPosition)
      if let sentAt = tracker.lastPositionSentAt {
        LabeledContent(L10n.Settings.Team.lastSent) {
          Text(sentAt, format: .relative(presentation: .named))
        }
      }
    } header: {
      Text(L10n.Settings.Team.positionHeader)
    } footer: {
      Text(tracker.channelName == nil ? L10n.Settings.Team.positionNeedsChannel : L10n.Settings.Team.positionFooter)
    }
    .themedRowBackground(theme)
  }

  // MARK: - Derived

  private var selectedChannel: ChannelDTO? {
    channels.first { tracker.isTeamChannel($0) }
  }

  private func channelURI(_ channel: ChannelDTO) -> String {
    ChannelService.exportChannelURI(name: channel.name, secret: channel.secret, floodScope: channel.floodScope)
  }

  /// Channels that only people with the key can read: not Public, not #hashtag channels,
  /// whose keys anyone can get. Others can still be chosen, with a warning.
  static func isPrivate(_ channel: ChannelDTO) -> Bool {
    !channel.isPublicChannel && channel.hasSecret && !channel.name.hasPrefix("#")
  }

  // MARK: - Actions

  private func loadChannels() async {
    guard let radioID = appState.currentRadioID,
          let channels = try? await appState.offlineDataStore?.fetchChannels(radioID: radioID) else {
      channels = []
      return
    }
    self.channels = channels.sorted { $0.index < $1.index }
  }

  private func createChannel() {
    createProblem = nil
    let name = newChannelName.trimmingCharacters(in: .whitespaces)
    guard !name.isEmpty, !name.hasPrefix("#") else {
      createProblem = L10n.Settings.Team.invalidName
      return
    }
    guard let device = appState.connectedDevice,
          let channelService = appState.services?.channelService else {
      createProblem = L10n.Chats.Chats.Error.noDeviceConnected
      return
    }
    isCreating = true
    Task {
      defer { isCreating = false }
      do {
        let channels = try await appState.services?.dataStore.fetchChannels(radioID: device.radioID) ?? []
        if channels.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
          createProblem = L10n.Settings.Team.nameTaken(name)
          return
        }
        guard let slot = AppState.firstFreeUserChannelSlot(
          used: Set(channels.map(\.index)),
          maxChannels: device.maxChannels
        ) else {
          createProblem = L10n.Settings.Team.noFreeSlot
          return
        }
        teamSettingsLogger.info("Creating team channel in slot \(slot)")
        try await channelService.setChannelWithSecret(
          radioID: device.radioID,
          index: slot,
          name: name,
          secret: Self.randomSecret()
        )
        tracker.channelName = name
        appState.refreshConversations()
        await loadChannels()
      } catch {
        teamSettingsLogger.error("Creating team channel failed: \(error.localizedDescription, privacy: .public)")
        createProblem = error.userFacingMessage
      }
    }
  }

  /// A new random 16-byte key, as private channels use.
  static func randomSecret() -> Data {
    var bytes = [UInt8](repeating: 0, count: 16)
    _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
    return Data(bytes)
  }
}
