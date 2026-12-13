import CoreLocation
import MC1Services
import SwiftUI

/// Builds an MCForm report (SitRepMapper format) from pickers instead of typing,
/// then sends it to the #sitrep channel through the chat's normal send path.
struct SitRepComposerSheet: View {
  @Environment(\.appState) private var appState
  @Environment(\.dismiss) private var dismiss

  /// Sends the encoded text. Returns false when it could not be queued.
  let onSend: @MainActor (String) async -> Bool

  @State private var formID = MCForm.mapPin.id
  @State private var answers: [String: Character] = [:]
  @State private var fieldValues: [String: String] = [:]
  @State private var grid = ""
  @State private var gridLength = 6
  @State private var isLocating = false
  @State private var isSending = false
  @State private var errorMessage: String?

  private static let gridLengths = [4, 6, 8]

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker(L10n.Chats.Sitrep.Composer.reportType, selection: $formID) {
            Text(L10n.Chats.Sitrep.Composer.typeMapPin).tag(MCForm.mapPin.id)
            Text(L10n.Chats.Sitrep.Composer.typeCheckIn).tag(MCForm.basicCheckIn.id)
          }
          .pickerStyle(.segmented)
          .listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets())
        }

        locationSection

        Section(L10n.Chats.Sitrep.Composer.detailsHeader) {
          ForEach(textFields) { field in
            TextField(field.title, text: fieldBinding(field))
              .textInputAutocapitalization(.characters)
              .autocorrectionDisabled()
          }
          ForEach(form.questions) { question in
            Picker(question.title, selection: answerBinding(question)) {
              ForEach(question.options) { option in
                Text(option.label).tag(option.code)
              }
            }
          }
        }

        Section {
          Text(encodedText)
            .font(.system(.body, design: .monospaced))
            .textSelection(.enabled)
        } header: {
          Text(L10n.Chats.Sitrep.Composer.previewHeader)
        } footer: {
          Text(L10n.Chats.Sitrep.Composer.previewFooter(encodedText.count.formatted(), SitRep.channelName))
        }
      }
      .navigationTitle(L10n.Chats.Sitrep.Composer.title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(L10n.Chats.Sitrep.Composer.cancel) { dismiss() }
            .disabled(isSending)
        }
        ToolbarItem(placement: .confirmationAction) {
          if isSending {
            ProgressView()
          } else {
            Button(L10n.Chats.Sitrep.Composer.send, action: send)
              .disabled(!canSend)
          }
        }
      }
      .errorAlert($errorMessage)
      .interactiveDismissDisabled(isSending)
      .onAppear(perform: prefill)
    }
  }

  // MARK: - Sections

  private var locationSection: some View {
    Section {
      HStack {
        TextField(L10n.Chats.Sitrep.Composer.locationGrid, text: $grid)
          .textInputAutocapitalization(.characters)
          .autocorrectionDisabled()
          .font(.system(.body, design: .monospaced))
          .onChange(of: grid) { _, newValue in
            let cleaned = String(newValue.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(10))
            if cleaned != newValue { grid = cleaned }
          }
        if isLocating {
          ProgressView()
        } else {
          Button(L10n.Chats.Sitrep.Composer.locationUseMyLocation, systemImage: "location.fill", action: locate)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
      }
      Picker(L10n.Chats.Sitrep.Composer.locationPrecisionTitle, selection: $gridLength) {
        Text(L10n.Chats.Sitrep.Composer.locationPrecision4).tag(4)
        Text(L10n.Chats.Sitrep.Composer.locationPrecision6).tag(6)
        Text(L10n.Chats.Sitrep.Composer.locationPrecision8).tag(8)
      }
      .onChange(of: gridLength) { _, newLength in
        // Shorten or re-derive the grid when precision changes.
        if grid.count > newLength, MaidenheadGrid(String(grid.prefix(newLength))) != nil {
          grid = String(grid.prefix(newLength))
        } else if let location = appState.locationService.currentLocation, grid.count < newLength {
          applyLocation(location)
        }
      }
    } header: {
      Text(L10n.Chats.Sitrep.Composer.locationHeader)
    } footer: {
      if !grid.isEmpty, parsedGrid == nil {
        Text(L10n.Chats.Sitrep.Composer.locationInvalid)
          .foregroundStyle(.orange)
      } else {
        Text(L10n.Chats.Sitrep.Composer.locationFooter)
      }
    }
  }

  // MARK: - Derived

  private var form: MCForm {
    MCForm.known(formID) ?? .mapPin
  }

  /// Fill-in fields shown as text boxes; the grid has its own section.
  private var textFields: [MCForm.Field] {
    form.fields.filter { $0.tag != "GR" }
  }

  private var parsedGrid: MaidenheadGrid? {
    MaidenheadGrid(grid)
  }

  private var report: SitRepReport {
    var fields: [String: String] = [:]
    for field in textFields {
      fields[field.tag] = SitRepReport.sanitizeFieldValue(fieldValues[field.tag] ?? "", maxLength: field.maxLength)
    }
    fields["GR"] = parsedGrid?.locator ?? grid
    return SitRepReport(
      formID: form.id,
      answers: form.questions.map { answers[answerKey(form, $0)] ?? $0.defaultCode },
      fields: fields,
      datecode: SitRepDatecode.encode(Date())
    )
  }

  private var encodedText: String {
    report.encoded()
  }

  private var canSend: Bool {
    !isSending && parsedGrid != nil && MaidenheadGrid.validLengths.subtracting([2]).contains(grid.count)
  }

  private func answerKey(_ form: MCForm, _ question: MCForm.Question) -> String {
    "\(form.id).\(question.id)"
  }

  private func answerBinding(_ question: MCForm.Question) -> Binding<Character> {
    let key = answerKey(form, question)
    return Binding(
      get: { answers[key] ?? question.defaultCode },
      set: { answers[key] = $0 }
    )
  }

  private func fieldBinding(_ field: MCForm.Field) -> Binding<String> {
    Binding(
      get: { fieldValues[field.tag] ?? "" },
      set: { newValue in
        let upper = newValue.uppercased()
        fieldValues[field.tag] = field.maxLength.map { String(upper.prefix($0)) } ?? upper
      }
    )
  }

  // MARK: - Actions

  private func prefill() {
    if fieldValues["ST"] == nil,
       let code = appState.regionSelection?.administrativeAreaCode,
       code.hasPrefix("US-") {
      fieldValues["ST"] = String(code.dropFirst(3))
    }
    if grid.isEmpty {
      if let location = appState.locationService.currentLocation {
        applyLocation(location)
      } else {
        locate()
      }
    }
  }

  private func locate() {
    guard !isLocating else { return }
    isLocating = true
    Task {
      defer { isLocating = false }
      do {
        let location = try await appState.locationService.requestCurrentLocation()
        applyLocation(location)
      } catch {
        if grid.isEmpty {
          errorMessage = L10n.Chats.Sitrep.Composer.locationFailed
        }
      }
    }
  }

  private func applyLocation(_ location: CLLocation) {
    grid = MaidenheadGrid.locator(
      latitude: location.coordinate.latitude,
      longitude: location.coordinate.longitude,
      length: gridLength
    )
  }

  private func send() {
    guard canSend else { return }
    let text = encodedText
    isSending = true
    Task {
      defer { isSending = false }
      if await onSend(text) {
        dismiss()
      } else {
        errorMessage = L10n.Chats.Sitrep.Composer.sendFailed
      }
    }
  }
}
