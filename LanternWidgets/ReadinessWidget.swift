import WidgetKit
import SwiftUI

struct ReadinessEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct ReadinessProvider: TimelineProvider {
    func placeholder(in context: Context) -> ReadinessEntry {
        ReadinessEntry(date: Date(), snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (ReadinessEntry) -> Void) {
        completion(ReadinessEntry(date: Date(), snapshot: context.isPreview ? .sample : (WidgetSnapshot.load() ?? .sample)))
    }

    /// The numbers only change when the app writes a new snapshot, except medication, which counts down.
    /// An entry every six hours keeps that honest for two days, then the widget asks again.
    func getTimeline(in context: Context, completion: @escaping (Timeline<ReadinessEntry>) -> Void) {
        let snapshot = WidgetSnapshot.load()
        let now = Date()
        let entries = (0..<8).map { ReadinessEntry(date: now.addingTimeInterval(Double($0) * 6 * 3600), snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct ReadinessWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.readinessKind, provider: ReadinessProvider()) { entry in
            ReadinessWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color.widgetBackground }
                .widgetURL(URL(string: "lantern://home"))
        }
        .configurationDisplayName("Days covered")
        .description("How many days of food, water and medication your household has, and this week's step.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

struct ReadinessWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ReadinessEntry

    var body: some View {
        if let s = entry.snapshot, s.hasPeople {
            switch family {
            case .systemMedium: medium(s)
            case .accessoryRectangular: rectangular(s)
            case .accessoryInline: Text(s.headline(at: entry.date))
            case .accessoryCircular: circular(s)
            default: small(s)
            }
        } else {
            empty
        }
    }

    // MARK: Home Screen

    private func small(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(s.isCovered(at: entry.date) ? "Covered" : "Days covered")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(s.lines(at: entry.date)) { line in
                BarRow(line: line, fraction: s.fraction(line), compact: true)
            }
            Spacer(minLength: 0)
            Text("Goal: \(s.targetDays) days").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The rows get a little more than half: "Medication" and its days need the room, the step wraps.
    private func medium(_ s: WidgetSnapshot) -> some View {
        GeometryReader { geo in
            let gap: CGFloat = 14
            HStack(alignment: .top, spacing: gap) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Days covered").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(s.lines(at: entry.date)) { line in
                        BarRow(line: line, fraction: s.fraction(line), compact: false)
                    }
                    Spacer(minLength: 0)
                }
                .frame(width: max(0, (geo.size.width - gap) * 0.57), alignment: .leading)

                VStack(alignment: .leading, spacing: 6) {
                    Text("This week").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    if let step = s.stepTitle {
                        Image(systemName: s.stepSymbol ?? "checklist").font(.title3).foregroundStyle(Color.widgetInk)
                        Text(step).font(.subheadline.weight(.semibold)).lineLimit(3).minimumScaleFactor(0.85)
                    } else {
                        Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(Color.widgetMoss)
                        Text("Nothing to do. You are covered for \(s.targetDays) days.").font(.subheadline).lineLimit(3).minimumScaleFactor(0.85)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "house.fill").font(.title3).foregroundStyle(Color.widgetInk)
            Text("Open Lantern and add yourself").font(.subheadline.weight(.semibold))
            Text("Your days of food and water show here.").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Lock Screen

    private func rectangular(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(s.lines(at: entry.date).map { "\($0.title) \(WidgetSnapshot.shortDays($0.days))" }.joined(separator: " · "))
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(s.stepTitle ?? s.headline(at: entry.date))
                .font(.caption)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func circular(_ s: WidgetSnapshot) -> some View {
        let weakest = s.weakest(at: entry.date)
        return Gauge(value: weakest.map(s.fraction) ?? 0) {
            Image(systemName: weakest?.symbol ?? "house.fill")
        } currentValueLabel: {
            Text(weakest.map { WidgetSnapshot.shortDays($0.days) } ?? "0d")
        }
        .gaugeStyle(.accessoryCircular)
        .accessibilityLabel(s.headline(at: entry.date))
    }
}

/// "Water  4.0 days" over a thin amber bar.
struct BarRow: View {
    let line: WidgetSnapshot.Line
    let fraction: Double
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: line.symbol).font(.caption2).foregroundStyle(.secondary).frame(width: 14)
                // The number never gives way. No scale factor on the name: beside a spacer it shrinks
                // short names like Food even when there is room.
                Text(line.title).font(compact ? .caption : .footnote).lineLimit(1).allowsTightening(true)
                Spacer(minLength: 2)
                Text(compact ? WidgetSnapshot.shortDays(line.days) : WidgetSnapshot.daysText(line.days))
                    .font((compact ? Font.caption : Font.footnote).weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .layoutPriority(1)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.18))
                    Capsule().fill(Color.widgetGlow).frame(width: max(4, geo.size.width * fraction))
                }
            }
            .frame(height: 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(line.title), \(WidgetSnapshot.daysText(line.days))")
    }
}
