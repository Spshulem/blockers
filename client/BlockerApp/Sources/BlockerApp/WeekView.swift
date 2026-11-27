import BlockerCore
import SwiftUI

@MainActor
struct WeekView: View {
    @ObservedObject var model: AppModel
    let state: Snapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .top) {
                PageTitle(title: "This week", subtitle: "Last 7 days")
                Spacer()
                Button {
                    Task { await model.loadReport() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(nsColor: .labelColor))
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .blockerToolbarAction()
                .accessibilityLabel("Refresh weekly report")
                .help("Refresh weekly report")
                .disabled(model.reportLoading || model.connectionError != nil)
            }
            if let report = model.report {
                reportContent(report)
            } else if model.reportLoading {
                ProgressView("Loading report…").controlSize(.small)
            }
        }
        .task { await model.loadReport() }
    }

    @ViewBuilder
    private func reportContent(_ report: WeeklyReport) -> some View {
        let totals = report.totals
        HStack(alignment: .top, spacing: 8) {
            metric("You waited on others", value: duration(totals.waitingOnOthersSeconds),
                   icon: "arrow.up.right", tint: PanelStyle.accent)
            metric("Others waited on you", value: duration(totals.othersWaitedOnYouSeconds),
                   icon: "arrow.down.left", tint: PanelStyle.attention)
        }
        Text("Working time · weekdays 09:00–17:00 · \(report.timeZone)")
            .font(.caption).foregroundStyle(.secondary)
        Divider()
        VStack(alignment: .leading, spacing: 8) {
            SectionHeading("Time to acknowledge")
            Text("Average elapsed time, including time outside work hours.")
                .font(.caption).foregroundStyle(.secondary)
            stat("Requests you sent", value: average(totals.sentAckSeconds, count: totals.sentAckCount))
            stat("Requests you received", value: average(totals.receivedAckSeconds, count: totals.receivedAckCount))
        }
        Divider()
        SectionHeading("Source requests", count: report.sources.count)
        if report.sources.isEmpty {
            EmptyQueue(icon: "chart.bar", title: "No requests in this period",
                       detail: "Open and resolved blockers will contribute to your weekly report.")
        } else {
            ForEach(report.sources) { row in
                let item = row.blocker
                RequestRow(item: item, direction: "\(state.name(item.requesterId)) → \(state.name(item.recipientId))") {
                    EmptyView()
                }
                Text("\(duration(row.waitingSeconds)) work time  ·  Ack \(row.ackSeconds.map(duration) ?? "—")")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                Divider()
            }
        }
    }

    private func metric(_ title: String, value: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon).font(.caption.weight(.semibold)).foregroundStyle(tint).accessibilityHidden(true)
            Text(value).font(.system(size: 23, weight: .semibold)).tracking(-0.5).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(tint.opacity(0.075), in: RoundedRectangle(cornerRadius: PanelStyle.radius))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(value)")
    }

    private func stat(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).monospacedDigit().fontWeight(.medium)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }

    private func average(_ seconds: Double?, count: Int) -> String {
        guard let seconds, count > 0 else { return "—" }
        let label = count == 1 ? "request" : "requests"
        return "\(duration(seconds / Double(count))) · \(count) \(label)"
    }

    private func duration(_ seconds: Double) -> String {
        let value = Int(seconds.rounded())
        if value < 60 { return "\(value)s" }
        if value < 3600 { return "\(value / 60)m" }
        return "\(value / 3600)h \((value / 60) % 60)m"
    }
}
