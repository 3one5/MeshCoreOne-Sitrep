import SwiftUI

/// Popover shown when a teammate's pin is tapped.
struct TeamMemberCalloutContent: View {
  let item: TeamMemberMapItem

  private static let width: CGFloat = 260

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        Image(systemName: "person.fill")
          .foregroundStyle(item.isStale(now: Date()) ? Color.gray : Color.blue)
        Text(item.name)
          .font(.headline)
      }
      Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
        GridRow {
          Text(L10n.Map.Team.Callout.updated).foregroundStyle(.secondary)
          Text(item.reportedAt, format: .relative(presentation: .named))
        }
        if let altitude = item.position.altitude {
          GridRow {
            Text(L10n.Map.Team.Callout.altitude).foregroundStyle(.secondary)
            Text(Measurement(value: Double(altitude), unit: UnitLength.meters)
              .formatted(.measurement(width: .abbreviated, usage: .general, numberFormatStyle: .number.precision(.fractionLength(0)))))
          }
        }
        if let speed = item.position.speed {
          GridRow {
            Text(L10n.Map.Team.Callout.speed).foregroundStyle(.secondary)
            Text(speedText(speed))
          }
        }
        GridRow {
          Text(L10n.Map.Team.Callout.location).foregroundStyle(.secondary)
          Text(String(format: "%.5f, %.5f", item.position.latitude, item.position.longitude))
            .monospaced()
            .textSelection(.enabled)
        }
      }
      .font(.subheadline)
    }
    .padding()
    .frame(width: Self.width, alignment: .leading)
  }

  private func speedText(_ metersPerSecond: Double) -> String {
    var text = Measurement(value: metersPerSecond, unit: UnitSpeed.metersPerSecond)
      .formatted(.measurement(width: .abbreviated, usage: .general, numberFormatStyle: .number.precision(.fractionLength(0))))
    if let course = item.position.course {
      text += " · \(course)°"
    }
    return text
  }
}
