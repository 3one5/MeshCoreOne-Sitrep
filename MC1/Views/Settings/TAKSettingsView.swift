import MC1Services
import MC1TAK
import Security
import OSLog
import SwiftUI

private let channelLogger = Logger(subsystem: "com.mc1", category: "TAKSettings")

/// Settings → TAK (iTAK): run the local TAK server, export the iTAK data package,
/// and set up or share the team's private iTAK channel.
struct TAKSettingsView: View {
  @Environment(\.appState) private var appState
  @Environment(\.appTheme) private var theme

  @State private var chatChannel: ChannelDTO?
  @State private var dataChannel: ChannelDTO?
  @State private var creatingChannel: String?
  /// Problem creating a channel, shown under that channel's button.
  @State private var channelErrors: [String: String] = [:]
  @State private var isPreparingPackage = false
  @State private var sharedFile: SharedFile?
  @State private var errorMessage: String?

  private var coordinator: TAKCoordinator { TAKCoordinator.shared }
  private var server: TAKServer { coordinator.server }

  var body: some View {
    Form {
      serverSection
      dataPackageSection
      channelSection(
        name: TAKCoordinator.chatChannelName,
        channel: chatChannel,
        header: L10n.Settings.Tak.channelHeader,
        createFooter: L10n.Settings.Tak.createChannelFooter
      )
      positionSection
      channelSection(
        name: TAKCoordinator.dataChannelName,
        channel: dataChannel,
        header: L10n.Settings.Tak.dataChannelHeader,
        createFooter: L10n.Settings.Tak.createDataChannelFooter
      )
    }
    .themedCanvas(theme)
    .navigationTitle(L10n.Settings.Tak.title)
    .errorAlert($errorMessage)
    .sheet(item: $sharedFile) { file in
      ActivityView(activityItems: [file.url])
    }
    .task(id: appState.conversationsVersion) {
      await loadChannels()
    }
  }

  // MARK: - Sections

  private var serverSection: some View {
    Section {
      Toggle(L10n.Settings.Tak.serverToggle, isOn: Binding(
        get: { coordinator.isEnabled },
        set: { enabled in Task { await coordinator.setEnabled(enabled) } }
      ))
      if coordinator.isEnabled {
        LabeledContent(L10n.Settings.Tak.statusLabel, value: statusText)
      }
      if let lastError = server.lastError {
        Text(lastError).foregroundStyle(.red)
      }
    } footer: {
      Text(L10n.Settings.Tak.serverFooter)
    }
    .themedRowBackground(theme)
  }

  private var dataPackageSection: some View {
    Section {
      Button(action: exportDataPackage) {
        HStack {
          TintedLabel(L10n.Settings.Tak.exportPackage, systemImage: "square.and.arrow.up")
          Spacer()
          if isPreparingPackage { ProgressView() }
        }
      }
      .disabled(isPreparingPackage)
      if server.clientNeedsNewDataPackage {
        Text(L10n.Settings.Tak.packageOutdated).foregroundStyle(.orange)
      }
    } header: {
      Text(L10n.Settings.Tak.packageHeader)
    } footer: {
      Text(L10n.Settings.Tak.packageFooter)
    }
    .themedRowBackground(theme)
  }

  private var positionSection: some View {
    Section {
      Toggle(L10n.Settings.Tak.sharePosition, isOn: Binding(
        get: { coordinator.sharesPosition },
        set: { coordinator.sharesPosition = $0 }
      ))
      Picker(L10n.Settings.Tak.positionInterval, selection: Binding(
        get: { coordinator.positionInterval },
        set: { coordinator.positionInterval = $0 }
      )) {
        ForEach(TAKCoordinator.positionIntervals, id: \.self) { interval in
          Text(Duration.seconds(interval).formatted(.units(allowed: [.minutes, .seconds], width: .wide)))
            .tag(interval)
        }
      }
      .disabled(!coordinator.sharesPosition)
      Picker(L10n.Settings.Tak.minimumMovement, selection: Binding(
        get: { coordinator.minimumMovement },
        set: { coordinator.minimumMovement = $0 }
      )) {
        ForEach(TAKCoordinator.movementOptions, id: \.self) { meters in
          Text(TAKCoordinator.movementLabel(meters)).tag(meters)
        }
      }
      .disabled(!coordinator.sharesPosition)
      Picker(L10n.Settings.Tak.stationaryResend, selection: Binding(
        get: { coordinator.stationaryResend },
        set: { coordinator.stationaryResend = $0 }
      )) {
        ForEach(TAKCoordinator.stationaryResendOptions, id: \.self) { interval in
          if interval == 0 {
            Text(L10n.Settings.Tak.stationaryResendNever).tag(interval)
          } else {
            Text(Duration.seconds(interval).formatted(.units(allowed: [.hours, .minutes], width: .wide)))
              .tag(interval)
          }
        }
      }
      .disabled(!coordinator.sharesPosition)
      if let sentAt = coordinator.lastPositionSentAt {
        LabeledContent(L10n.Settings.Tak.lastSent) {
          Text(sentAt, format: .relative(presentation: .named))
        }
      }
    } header: {
      Text(L10n.Settings.Tak.positionHeader)
    } footer: {
      Text(L10n.Settings.Tak.positionFooter)
    }
    .themedRowBackground(theme)
  }

  private func channelSection(name: String, channel: ChannelDTO?, header: String, createFooter: String) -> some View {
    Section {
      if let channel {
        HStack {
          Spacer()
          VStack(spacing: 8) {
            if let image = QRCodeGenerator.generate(from: channelURI(channel)) {
              Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: 180, height: 180)
                .accessibilityLabel(L10n.Settings.Tak.channelQRLabel(name))
            }
            Text(L10n.Settings.Tak.channelScanHint(name))
              .font(.caption)
              .foregroundStyle(.secondary)
              .multilineTextAlignment(.center)
          }
          Spacer()
        }
        ShareLink(item: channelURI(channel)) {
          TintedLabel(L10n.Settings.Tak.shareChannel(name), systemImage: "person.2.badge.plus")
        }
      } else {
        Button {
          createChannel(named: name)
        } label: {
          HStack {
            TintedLabel(L10n.Settings.Tak.createChannel(name), systemImage: "plus.circle")
            Spacer()
            if creatingChannel == name { ProgressView() }
          }
          .contentShape(Rectangle())
        }
        .disabled(creatingChannel != nil)
        if creatingChannel == name {
          Text(L10n.Settings.Tak.creatingChannel)
            .font(.footnote)
            .foregroundStyle(.secondary)
        } else if let problem = channelErrors[name] {
          Text(problem)
            .font(.footnote)
            .foregroundStyle(.red)
        }
      }
    } header: {
      Text(header)
    } footer: {
      Text(channel == nil ? createFooter : L10n.Settings.Tak.channelFooter)
    }
    .themedRowBackground(theme)
  }

  // MARK: - Derived

  private var statusText: String {
    guard server.isRunning else { return L10n.Settings.Tak.statusStarting }
    return server.clients.isEmpty
      ? L10n.Settings.Tak.statusWaiting
      : L10n.Settings.Tak.statusConnected(server.clients.count.formatted())
  }

  private func channelURI(_ channel: ChannelDTO) -> String {
    ChannelService.exportChannelURI(name: channel.name, secret: channel.secret, floodScope: channel.floodScope)
  }

  // MARK: - Actions

  private func loadChannels() async {
    guard let radioID = appState.currentRadioID,
          let channels = try? await appState.offlineDataStore?.fetchChannels(radioID: radioID) else {
      chatChannel = nil
      dataChannel = nil
      return
    }
    func named(_ name: String) -> ChannelDTO? {
      channels.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
    chatChannel = named(TAKCoordinator.chatChannelName)
    dataChannel = named(TAKCoordinator.dataChannelName)
  }

  private func exportDataPackage() {
    isPreparingPackage = true
    Task {
      defer { isPreparingPackage = false }
      do {
        sharedFile = SharedFile(url: try await coordinator.makeDataPackage())
      } catch {
        errorMessage = error.localizedDescription
      }
    }
  }

  private func createChannel(named name: String) {
    channelErrors[name] = nil
    channelLogger.info("Create \(name, privacy: .public) channel tapped")
    guard let device = appState.connectedDevice,
          let channelService = appState.services?.channelService else {
      channelLogger.warning("No connected radio for creating \(name, privacy: .public)")
      channelErrors[name] = L10n.Chats.Chats.Error.noDeviceConnected
      return
    }
    creatingChannel = name
    Task {
      defer { creatingChannel = nil }
      do {
        let channels = try await appState.services?.dataStore.fetchChannels(radioID: device.radioID) ?? []
        if channels.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
          channelLogger.info("\(name, privacy: .public) channel already exists")
          await loadChannels()
          return
        }
        guard let slot = AppState.firstFreeUserChannelSlot(
          used: Set(channels.map(\.index)),
          maxChannels: device.maxChannels
        ) else {
          channelLogger.warning("No free slot for \(name, privacy: .public): \(channels.count) of \(device.maxChannels) used")
          channelErrors[name] = L10n.Settings.Tak.noFreeSlot
          return
        }
        channelLogger.info("Creating \(name, privacy: .public) in slot \(slot)")
        try await channelService.setChannelWithSecret(
          radioID: device.radioID,
          index: slot,
          name: name,
          secret: Self.randomSecret()
        )
        channelLogger.info("Created \(name, privacy: .public) in slot \(slot)")
        appState.refreshConversations()
        await loadChannels()
      } catch {
        channelLogger.error("Creating \(name, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
        channelErrors[name] = error.userFacingMessage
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

private struct SharedFile: Identifiable {
  let url: URL
  var id: URL { url }
}
