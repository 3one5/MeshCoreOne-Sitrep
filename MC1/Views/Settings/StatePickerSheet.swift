import MapKit
import MapLibre
import MC1Services
import SwiftUI

/// Lets the user download a whole state, province or territory as an offline map pack,
/// choosing the most detail that fits within the map provider's per-download limit.
struct StatePickerSheet: View {
  @Environment(\.appState) private var appState
  @Environment(\.dismiss) private var dismiss
  @State private var searchText = ""

  var body: some View {
    NavigationStack {
      List {
        if searchText.isEmpty, let suggested = suggestedSubdivision {
          Section(L10n.Settings.OfflineMaps.States.suggested) {
            StatePickerRow(subdivision: suggested, isDownloaded: isDownloaded(suggested))
          }
        }
        ForEach(orderedCountryCodes, id: \.self) { country in
          let subdivisions = filteredSubdivisions(for: country)
          if !subdivisions.isEmpty {
            Section(Locale.current.localizedString(forRegionCode: country) ?? country) {
              ForEach(subdivisions) { subdivision in
                StatePickerRow(subdivision: subdivision, isDownloaded: isDownloaded(subdivision))
              }
            }
          }
        }
      }
      .searchable(text: $searchText, prompt: L10n.Settings.OfflineMaps.States.searchPrompt)
      .navigationTitle(L10n.Settings.OfflineMaps.States.title)
      .navigationBarTitleDisplayMode(.inline)
      .navigationDestination(for: String.self) { subdivisionID in
        StateDownloadView(subdivisionID: subdivisionID) { dismiss() }
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(L10n.Settings.OfflineMaps.cancel) { dismiss() }
        }
      }
      .onAppear { appState.offlineMapService.activateIfNeeded() }
    }
  }

  /// The user's own state from their radio region settings, when we have a box for it.
  private var suggestedSubdivision: RegionalAreas.Subdivision? {
    guard let selection = appState.regionSelection,
          let code = selection.administrativeAreaCode else { return nil }
    return StateMapAreas.subdivisions(for: selection.countryCode).first { $0.id == code }
  }

  /// The user's country first, then the rest in catalog order.
  private var orderedCountryCodes: [String] {
    let codes = StateMapAreas.countryCodes
    guard let home = appState.regionSelection?.countryCode, codes.contains(home) else { return codes }
    return [home] + codes.filter { $0 != home }
  }

  private func filteredSubdivisions(for country: String) -> [RegionalAreas.Subdivision] {
    let all = StateMapAreas.subdivisions(for: country)
    let query = searchText.trimmingCharacters(in: .whitespaces)
    guard !query.isEmpty else { return all }
    return all.filter { subdivision in
      StateMapAreas.displayName(for: subdivision).localizedStandardContains(query)
        || subdivision.normalizedNames.contains(query.lowercased())
    }
  }

  private func isDownloaded(_ subdivision: RegionalAreas.Subdivision) -> Bool {
    let name = StateMapAreas.displayName(for: subdivision)
    return appState.offlineMapService.packs.contains { $0.name == name }
  }
}

// MARK: - Row

private struct StatePickerRow: View {
  let subdivision: RegionalAreas.Subdivision
  let isDownloaded: Bool

  var body: some View {
    NavigationLink(value: subdivision.id) {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text(StateMapAreas.displayName(for: subdivision))
          if let summary = bestDownloadSummary {
            Text(summary)
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        }
        Spacer()
        if isDownloaded {
          Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(.green)
            .accessibilityLabel(L10n.Settings.OfflineMaps.complete)
        }
      }
    }
  }

  private var bestDownloadSummary: String? {
    guard let bounds = StateMapAreas.box(for: subdivision.id)?.bounds,
          let zoom = OfflineMapDownloadPolicy.bestBaseMaximumZoom(in: bounds) else { return nil }
    let options = OfflineMapDownloadOptions(baseMaximumZoom: zoom, topographyMaximumZoom: nil)
    let bytes = OfflineMapDownloadPolicy.summary(in: bounds, options: options).estimatedBytes
    return L10n.Settings.OfflineMaps.States.rowSummary(
      OfflineMapDetail.label(forZoom: zoom),
      bytes.formatted(.byteCount(style: .file))
    )
  }
}

// MARK: - Confirm & Download

struct StateDownloadView: View {
  @Environment(\.appState) private var appState
  let subdivisionID: String
  let onDownloaded: () -> Void

  @State private var baseMaximumZoom: Int?
  @State private var isDownloading = false
  @State private var errorMessage: String?
  @State private var availableBytes: Int64?

  private static let largeDownloadThreshold: Int64 = 500_000_000
  private static let previewHeight: CGFloat = 220
  private static let previewPaddingMultiplier = 1.15

  var body: some View {
    Form {
      if let box {
        Section {
          preview(for: box)
        }

        Section {
          if permittedZooms.isEmpty {
            Text(L10n.Settings.OfflineMaps.Error.providerLimitExceeded)
              .foregroundStyle(.orange)
          } else {
            Picker(L10n.Settings.OfflineMaps.baseDetail, selection: zoomSelection) {
              ForEach(permittedZooms.reversed(), id: \.self) { zoom in
                Text(OfflineMapDetail.label(forZoom: zoom)).tag(zoom)
              }
            }
            if let summary {
              LabeledContent(
                L10n.Settings.OfflineMaps.States.estimatedSizeLabel,
                value: "~" + summary.estimatedBytes.formatted(.byteCount(style: .file))
              )
            }
          }
        } footer: {
          Text(L10n.Settings.OfflineMaps.States.detailFooter)
        }

        Section {
          Button(action: download) {
            HStack {
              Spacer()
              if isDownloading {
                ProgressView(L10n.Settings.OfflineMaps.startingDownload)
              } else {
                Text(L10n.Settings.OfflineMaps.States.downloadButton(name))
                  .bold()
              }
              Spacer()
            }
          }
          .disabled(!canDownload)
        } footer: {
          if let warning {
            Text(warning).foregroundStyle(.orange)
          }
        }
      }
    }
    .navigationTitle(name)
    .navigationBarTitleDisplayMode(.inline)
    .interactiveDismissDisabled(isDownloading)
    .navigationBarBackButtonHidden(isDownloading)
    .errorAlert($errorMessage)
    .onAppear {
      refreshAvailableBytes()
      if baseMaximumZoom == nil {
        baseMaximumZoom = permittedZooms.last
      }
    }
  }

  // MARK: Derived state

  private var subdivision: RegionalAreas.Subdivision? {
    StateMapAreas.countryCodes
      .lazy
      .flatMap { StateMapAreas.subdivisions(for: $0) }
      .first { $0.id == subdivisionID }
  }

  private var name: String {
    subdivision.map(StateMapAreas.displayName(for:)) ?? subdivisionID
  }

  private var box: StateMapAreas.Box? {
    StateMapAreas.box(for: subdivisionID)
  }

  private var permittedZooms: [Int] {
    guard let box else { return [] }
    return OfflineMapDownloadPolicy.permittedBaseMaximumZooms(in: box.bounds)
  }

  private var zoomSelection: Binding<Int> {
    Binding(
      get: { baseMaximumZoom ?? permittedZooms.last ?? OfflineMapLayer.base.defaultMaximumZoom },
      set: { baseMaximumZoom = $0 }
    )
  }

  private var options: OfflineMapDownloadOptions? {
    guard let zoom = baseMaximumZoom ?? permittedZooms.last else { return nil }
    return OfflineMapDownloadOptions(baseMaximumZoom: zoom, topographyMaximumZoom: nil)
  }

  private var summary: OfflineMapDownloadPolicy.Summary? {
    guard let box, let options else { return nil }
    return OfflineMapDownloadPolicy.summary(in: box.bounds, options: options)
  }

  private var exceedsAvailableSpace: Bool {
    guard let estimated = summary?.estimatedBytes, let availableBytes else { return false }
    return estimated > availableBytes
  }

  private var warning: String? {
    if !appState.offlineMapService.isNetworkAvailable { return L10n.Settings.OfflineMaps.noNetwork }
    if exceedsAvailableSpace { return L10n.Settings.OfflineMaps.States.storageRemediation }
    if let bytes = summary?.estimatedBytes, bytes > Self.largeDownloadThreshold {
      return L10n.Settings.OfflineMaps.largeTileWarning
    }
    return nil
  }

  private var canDownload: Bool {
    !isDownloading && summary?.permitsDownload == true && !exceedsAvailableSpace
      && appState.offlineMapService.isNetworkAvailable
  }

  // MARK: Preview

  private func preview(for box: StateMapAreas.Box) -> some View {
    let corners = [
      CLLocationCoordinate2D(latitude: box.south, longitude: box.west),
      CLLocationCoordinate2D(latitude: box.north, longitude: box.west),
      CLLocationCoordinate2D(latitude: box.north, longitude: box.east),
      CLLocationCoordinate2D(latitude: box.south, longitude: box.east),
    ]
    let outline = MapLine(
      id: "state-outline-\(subdivisionID)",
      coordinates: corners + [corners[0]],
      style: .messagePath,
      opacity: 1
    )
    return MC1MapView(
      points: [],
      lines: [outline],
      mapStyle: .standard,
      isOffline: !appState.offlineMapService.isNetworkAvailable,
      showLabels: false,
      showsUserLocation: false,
      isInteractive: false,
      showsScale: false,
      cameraRegion: .constant(corners.boundingRegion(paddingMultiplier: Self.previewPaddingMultiplier)),
      cameraRegionVersion: subdivisionID.hashValue,
      onPointTap: nil,
      onMapTap: nil,
      onCameraRegionChange: nil
    )
    .frame(height: Self.previewHeight)
    .listRowInsets(EdgeInsets())
    .accessibilityHidden(true)
  }

  // MARK: Actions

  private func refreshAvailableBytes() {
    let values = try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
    availableBytes = values?.volumeAvailableCapacityForImportantUsage
  }

  private func download() {
    guard canDownload, let box, let options else { return }
    refreshAvailableBytes()
    if exceedsAvailableSpace {
      errorMessage = L10n.Settings.OfflineMaps.States.storageRemediation
      return
    }
    isDownloading = true
    let service = appState.offlineMapService
    let name = name
    Task {
      defer { isDownloading = false }
      do {
        try await service.downloadRegion(name: name, bounds: box.bounds, options: options)
        onDownloaded()
      } catch {
        errorMessage = error.userFacingMessage
      }
    }
  }
}
