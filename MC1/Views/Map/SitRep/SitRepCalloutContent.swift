import MC1Services
import SwiftUI

/// Popover shown when a SitRep pin is tapped: what was reported, where, by whom and when.
struct SitRepCalloutContent: View {
  let item: SitRepMapItem

  private static let width: CGFloat = 280

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        Circle()
          .fill(Color(uiColor: item.color))
          .frame(width: 10, height: 10)
        VStack(alignment: .leading, spacing: 2) {
          Text(title)
            .font(.headline)
          Text(item.report.form?.title ?? item.report.formID)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }

      Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
        ForEach(answerRows, id: \.title) { row in
          GridRow {
            Text(row.title).foregroundStyle(.secondary)
            Text(row.value)
          }
        }
        ForEach(fieldRows, id: \.title) { row in
          GridRow {
            Text(row.title).foregroundStyle(.secondary)
            Text(row.value)
          }
        }
        GridRow {
          Text(L10n.Map.Sitrep.Callout.grid).foregroundStyle(.secondary)
          Text(item.grid.locator).monospaced()
        }
        if !item.senderName.isEmpty {
          GridRow {
            Text(L10n.Map.Sitrep.Callout.from).foregroundStyle(.secondary)
            Text(item.senderName)
          }
        }
        if !item.channelName.isEmpty {
          GridRow {
            Text(L10n.Map.Sitrep.Callout.channel).foregroundStyle(.secondary)
            Text(item.channelName)
          }
        }
        GridRow {
          Text(L10n.Map.Sitrep.Callout.reported).foregroundStyle(.secondary)
          Text(item.reportedAt, format: .relative(presentation: .named))
        }
        GridRow {
          Text(L10n.Map.Sitrep.Callout.expires).foregroundStyle(.secondary)
          if let expiresAt = item.expiresAt {
            Text(expiresAt, format: .relative(presentation: .named))
          } else {
            Text(L10n.Map.Sitrep.Callout.never)
          }
        }
      }
      .font(.subheadline)

      if !item.report.comment.isEmpty {
        Text(item.report.comment)
          .font(.subheadline)
      }
    }
    .padding()
    .frame(width: Self.width, alignment: .leading)
  }

  private var title: String {
    if item.isCheckIn {
      return item.senderName.isEmpty ? (item.report.form?.title ?? item.report.formID) : item.senderName
    }
    return item.mapLabel
  }

  private struct Row {
    let title: String
    let value: String
  }

  private var answerRows: [Row] {
    guard let form = item.report.form else { return [] }
    return zip(form.questions, item.report.answers).compactMap { question, code in
      guard let option = question.option(for: code) else { return nil }
      return Row(title: question.title, value: option.label)
    }
  }

  /// Fill-in fields other than the grid, which has its own row.
  private var fieldRows: [Row] {
    guard let form = item.report.form else { return [] }
    return form.fields.compactMap { field in
      guard field.tag != "GR", let value = item.report.fields[field.tag], !value.isEmpty else { return nil }
      return Row(title: field.title, value: value)
    }
  }
}
