import SwiftUI
import WidgetKit

struct PlannerEntry: TimelineEntry {
    let date: Date
    let state: PState?
}

struct PlannerProvider: TimelineProvider {
    func placeholder(in context: Context) -> PlannerEntry {
        PlannerEntry(date: .now, state: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (PlannerEntry) -> Void) {
        completion(PlannerEntry(date: .now, state: PlannerStorage.load() ?? .sample))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PlannerEntry>) -> Void) {
        let entry = PlannerEntry(date: .now, state: PlannerStorage.load())
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(3600))))
    }
}

struct PlannerWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: PlannerEntry

    private var size: Int { family == .systemLarge ? 10 : 4 }
    private var rowHeight: CGFloat { family == .systemLarge ? 26 : 24 }

    var body: some View {
        if let s = entry.state {
            content(s)
        } else {
            Text("Open Planner to get started")
                .font(.footnote)
                .foregroundStyle(Color.secondary)
        }
    }

    @ViewBuilder
    private func content(_ s: PState) -> some View {
        let count = s.pageCount(size: size)
        let page = s.clampedPage(size: size)
        let slice = s.pages(size: size)[page]

        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(s.title)
                    .font(.system(size: family == .systemLarge ? 24 : 18, weight: .bold))
                    .lineLimit(1)
                Spacer()
            }
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(slice) { row in rowView(row) }
                    Spacer(minLength: 0)
                }
                VStack(spacing: 6) {
                    pageButton(delta: -1, symbol: "chevron.up", enabled: page > 0)
                    Spacer(minLength: 0)
                    if family == .systemLarge {
                        indicator(count: count, page: page)
                        Spacer(minLength: 0)
                    }
                    pageButton(delta: 1, symbol: "chevron.down", enabled: page < count - 1)
                }
            }
        }
    }

    @ViewBuilder
    private func rowView(_ row: PRow) -> some View {
        switch row {
        case .header(_, let title, _):
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
        case .task(let t):
            HStack(spacing: 8) {
                Button(intent: ToggleTaskIntent(taskId: t.id)) {
                    checkCircle(t.isDone)
                }
                .buttonStyle(.plain)
                Text(t.title)
                    .font(.subheadline)
                    .strikethrough(t.isDone)
                    .foregroundStyle(t.isDone ? Color.secondary : Color.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .frame(height: rowHeight)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.primary.opacity(0.1))
                    .frame(height: 0.5)
                    .padding(.leading, 30)
            }
        }
    }

    private func checkCircle(_ done: Bool) -> some View {
        ZStack {
            if done {
                Circle().fill(Color.primary)
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color(.systemBackground))
            } else {
                Circle().strokeBorder(Color.secondary.opacity(0.6), lineWidth: 1.5)
            }
        }
        .frame(width: 22, height: 22)
    }

    private func pageButton(delta: Int, symbol: String, enabled: Bool) -> some View {
        Button(intent: ChangePageIntent(delta: delta, pageSize: size)) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }

    private func indicator(count: Int, page: Int) -> some View {
        let track: CGFloat = 60
        let thumb = track / CGFloat(count)
        return ZStack(alignment: .top) {
            Capsule().fill(Color.primary.opacity(0.1)).frame(width: 3, height: track)
            Capsule().fill(Color.secondary).frame(width: 3, height: thumb)
                .offset(y: thumb * CGFloat(page))
        }
        .frame(width: 3, height: track)
    }
}

struct PlannerWidget: Widget {
    let kind = "PlannerWidget" // must match HomeWidget.updateWidget(iOSName:)

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PlannerProvider()) { entry in
            PlannerWidgetView(entry: entry)
                .containerBackground(.regularMaterial, for: .widget)
        }
        .configurationDisplayName("Planner")
        .description("Check off tasks right from your Home Screen.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

@main
struct PlannerWidgetBundle: WidgetBundle {
    var body: some Widget {
        PlannerWidget()
        PlannerLiveActivity()
    }
}
