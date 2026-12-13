import MC1Services
import MC1TAK
import Security
import SwiftUI

/// Settings → Maps → TAK (iTAK): run the local TAK server, export the iTAK data package,
/// and set up or share the team's private iTAK channel.
struct TAKSettingsView: View {
  @Environment(\.appState) private var appState
  @Environment(\.appTheme) private var theme

  @State private var itakChannel: ChannelDTO?
  @State private var isCreatingChannel = false
  @State private var isPreparingPackage = false
  @State private var sharedFile: SharedFile?
  @State private var errorMessage: String?

  private var coordinator: TAKCoordinator { TAKCoordinator.shared }
  private var server: TAKServer { coordinator.server }

  var body: some View {
    Form {
      serverSection
      dataPackageSection
      channelSection
    }
    .themedCanvas(theme)
    .navigationTitle(L10n.Settings.Tak.title)
    .errorAlert($errorMessage)
    .sheet(item: $sharedFile) { file in
      ActivityView(activityItems: [file.url])
    }
    .task(id: appState.conversationsVersion) {
      await loadChannel()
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

  @ViewBuilder
  private var channelSection: some View {
    Section {
      if let itakChannel {
        HStack {
          Spacer()
          VStack(spacing: 8) {
            if let image = QRCodeGenerator.generate(from: channelURI(itakChannel)) {
              Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: 180, height: 180)
                .accessibilityLabel(L10n.Settings.Tak.channelQRLabel)
            }
            Text(L10n.Settings.Tak.channelScanHint)
              .font(.caption)
              .foregroundStyle(.secondary)
              .multilineTextAlignment(.center)
          }
          Spacer()
        }
        ShareLink(item: channelURI(itakChannel)) {
          TintedLabel(L10n.Settings.Tak.shareChannel, systemImage: "person.2.badge.plus")
        }
      } else {
        Button(action: createChannel) {
          HStack {
            TintedLabel(L10n.Settings.Tak.createChannel, systemImage: "plus.circle")
            Spacer()
            if isCreatingChannel { ProgressView() }
          }
        }
        .disabled(isCreatingChannel || appState.connectedDevice == nil)
      }
    } header: {
      Text(L10n.Settings.Tak.channelHeader)
    } footer: {
      Text(itakChannel == nil ? L10n.Settings.Tak.createChannelFooter : L10n.Settings.Tak.channelFooter)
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

  private func loadChannel() async {
    guard let radioID = appState.currentRadioID,
          let channels = try? await appState.offlineDataStore?.fetchChannels(radioID: radioID) else {
      itakChannel = nil
      return
    }
    itakChannel = channels.first { $0.name.caseInsensitiveCompare(TAKCoordinator.channelName) == .orderedSame }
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

  private func createChannel() {
    guard let device = appState.connectedDevice,
          let channelService = appState.services?.channelService else {
      errorMessage = L10n.Chats.Chats.Error.noDeviceConnected
      return
    }
    isCreatingChannel = true
    Task {
      defer { isCreatingChannel = false }
      do {
        let channels = try await appState.services?.dataStore.fetchChannels(radioID: device.radioID) ?? []
        guard let slot = AppState.firstFreeUserChannelSlot(
          used: Set(channels.map(\.index)),
          maxChannels: device.maxChannels
        ) else {
          errorMessage = L10n.Settings.Tak.noFreeSlot
          return
        }
        try await channelService.setChannelWithSecret(
          radioID: device.radioID,
          index: slot,
          name: TAKCoordinator.channelName,
          secret: Self.randomSecret()
        )
        appState.refreshConversations()
        await loadChannel()
      } catch {
        errorMessage = error.userFacingMessage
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
