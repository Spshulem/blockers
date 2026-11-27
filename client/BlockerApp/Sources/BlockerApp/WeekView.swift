import BlockerCore
import SwiftUI

@MainActor
struct WeekView: View {
    @ObservedObject var model: AppModel
    let state: Snapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                SectionHeading("Last 7 days")
                Spacer()
                Button {
                    Task { await model.loadReport() }
                } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 14, height: 16)
                }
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
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
            GridRow {
                metric("You waited on others", value: duration(totals.waitingOnOthersSeconds))
                metric("Others waited on you", value: duration(totals.othersWaitedOnYouSeconds))
            }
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

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.title2.weight(.medium)).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
