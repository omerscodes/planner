import ActivityKit
import SwiftUI
import WidgetKit

struct PlannerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PlannerActivityAttributes.self) { context in
            PlannerLockView(revision: context.state.revision)
                .id(context.state.revision)
                .activityBackgroundTint(Color.black.opacity(0.45))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { _ in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    Text("Planner").font(.headline)
                }
            } compactLeading: {
                Image(systemName: "checklist")
            } compactTrailing: {
                EmptyView()
            } minimal: {
                Image(systemName: "checklist")
            }
        }
    }
}

/// Lock Screen Live Activities are capped near 160 pt tall, so a page holds 4 rows.
struct PlannerLockView: View {
    let revision: Double
    private let size = 4
    private let rowHeight: CGFloat = 22

    var body: some View {
        if let s = PlannerStorage.load() {
            content(s)
        } else {
            Text("Open Planner to get started")
                .font(.footnote)
                .foregroundStyle(.white)
                .padding()
        }
    }

    @ViewBuilder
    private func content(_ s: PState) -> some View {
        let page = s.clampedPage(size: size)
        let slice = s.pages(size: size)[page]

        VStack(spacing: 2) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color(red: 0.13, green: 0.18, blue: 0.32))
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                }
                .frame(width: 22, height: 22)
                Text(s.title).font(.system(size: 15, weight: .bold)).lineLimit(1)
                Spacer()
                Text("Now").font(.system(size: 12)).opacity(0.6)
            }
            .frame(height: 22)

            Rectangle().fill(Color.white.opacity(0.18)).frame(height: 0.5)

            VStack(spacing: 0) {
                ForEach(slice) { row in rowView(row) }
                Spacer(minLength: 0)
            }
            .frame(height: rowHeight * CGFloat(size))

            HStack(spacing: 26) {
                Spacer()
                pageButton(delta: -1, symbol: "chevron.left")
                pageButton(delta: 1, symbol: "chevron.right")
                Spacer()
            }
            .frame(height: 22)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func rowView(_ row: PRow) -> some View {
        switch row {
        case .header(_, let title, _):
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: rowHeight)
        case .task(let t):
            HStack(spacing: 8) {
                Button(intent: ToggleTaskLiveIntent(taskId: t.id)) {
                    ring(t.isDone)
                }
                .buttonStyle(.plain)
                Text(t.title)
                    .font(.system(size: 13))
                    .opacity(t.isDone ? 0.55 : 1)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .frame(height: rowHeight)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.white.opacity(0.12))
                    .frame(height: 0.5)
                    .padding(.leading, 26)
            }
        }
    }

    private func ring(_ done: Bool) -> some View {
        ZStack {
            if done {
                Circle().fill(Color.white)
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.black)
            } else {
                Circle().strokeBorder(Color.white.opacity(0.6), lineWidth: 1.3)
            }
        }
        .frame(width: 18, height: 18)
    }

    private func pageButton(delta: Int, symbol: String) -> some View {
        Button(intent: ChangePageLiveIntent(delta: delta, pageSize: size)) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .opacity(0.75)
                .frame(width: 32, height: 22)
        }
        .buttonStyle(.plain)
    }
}
