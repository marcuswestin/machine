import Charts
import SwiftUI

struct MacOverview: View {
    @ObservedObject var worker: MacWorker
    @Binding var page: MacWorkspace.Page

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !worker.paired {
                    HStack {
                        Label("Pair your iPhone", systemImage: "iphone.and.arrow.forward").font(.headline)
                        Text("Enter this code from the Mac screen on your iPhone.")
                            .foregroundStyle(MacTheme.muted)
                        Spacer()
                        Text(worker.pairingCode.prefix(3) + " " + worker.pairingCode.suffix(3))
                            .font(.title.monospacedDigit().bold()).foregroundStyle(MacTheme.teal)
                            .textSelection(.enabled)
                    }
                    .padding(18).macPanel()
                }
                if let error = worker.scanError {
                    HStack {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(MacTheme.orange)
                        Spacer()
                        Button("Choose folder") { page = .settings }
                    }
                }
                HStack(spacing: 14) {
                    metric("Waiting in iCloud", worker.lastChecked == nil ? "—" : worker.pending.formatted(),
                           "\(worker.processed.formatted()) processed this session", MacTheme.orange)
                    metric("Mac transcriptions", worker.totalProcessed.formatted(),
                           "\(worker.completions.filter { Date().timeIntervalSince($0.date) < 3600 }.count) in the last hour", MacTheme.teal)
                    let clips = worker.library.recordings
                    let completed = clips.filter { !$0.runs.isEmpty }.count
                    metric("Library coverage", clips.isEmpty ? "—" : (Double(completed) / Double(clips.count)).formatted(.percent.precision(.fractionLength(0))),
                           "\(completed.formatted()) of \(clips.count.formatted()) with results", MacTheme.teal)
                }
                HStack(alignment: .top, spacing: 18) {
                    VStack(spacing: 18) {
                        throughput
                        activity
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 18) {
                        pendant
                        nextUp
                    }
                    .frame(minWidth: 255, idealWidth: 350, maxWidth: 410)
                }
            }
            .padding(1)
        }
    }

    private func metric(_ title: String, _ value: String, _ detail: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).foregroundStyle(MacTheme.muted)
            Text(value).font(.system(size: 30, weight: .semibold)).monospacedDigit()
            Text(detail).foregroundStyle(color).font(.callout)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(18).macPanel()
    }

    private var throughput: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Throughput").font(.headline)
                Spacer()
                Text("Last 12 hours").font(.caption).foregroundStyle(MacTheme.muted)
            }
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let end = context.date
                let start = end.addingTimeInterval(-43200)
                let recent = worker.completions.filter { $0.date >= start && $0.date <= end }
                if recent.isEmpty {
                    Text("No completed jobs in the last 12 hours")
                        .foregroundStyle(MacTheme.muted).frame(maxWidth: .infinity, minHeight: 168)
                } else {
                    Chart(recent) { completion in
                        BarMark(x: .value("Hour", completion.date, unit: .hour), y: .value("Jobs", 1))
                            .foregroundStyle(by: .value("Source", completion.source))
                    }
                    .chartForegroundStyleScale(["iCloud": MacTheme.teal, "Wi-Fi": MacTheme.orange])
                    .chartXScale(domain: start...end)
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .hour, count: 2)) {
                            AxisValueLabel(format: .dateTime.hour(), anchor: .top)
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) {
                            AxisGridLine()
                            AxisValueLabel(anchor: .trailing)
                        }
                    }
                    .chartXScale(range: .plotDimension(padding: 10))
                    .frame(height: 168)
                }
            }
        }
        .padding(20).macPanel()
    }

    private var activity: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Recent activity").font(.headline)
                Spacer()
                Button("View full log", systemImage: "arrow.right") { page = .activity }
                    .buttonStyle(.plain).foregroundStyle(MacTheme.teal)
            }
            ForEach(worker.activities.suffix(3).reversed()) { entry in
                Divider()
                HStack {
                    Text(entry.date, format: .dateTime.hour().minute()).monospacedDigit()
                        .foregroundStyle(MacTheme.muted).frame(width: 76, alignment: .leading)
                    Circle().fill(entry.message.contains("failed") ? MacTheme.orange : MacTheme.teal)
                        .frame(width: 7, height: 7)
                    Text(entry.message).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(20).macPanel()
    }

    private var pendant: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Pendant").font(.headline)
                Spacer()
                if let status = worker.pendant {
                    Text(status.connected ? "Connected" : "Disconnected")
                        .foregroundStyle(status.connected ? MacTheme.teal : MacTheme.muted)
                }
            }
            if let status = worker.pendant, status.connected {
                if let charge = status.charge {
                    GeometryReader { proxy in
                        Capsule().fill(MacTheme.border)
                            .overlay(alignment: .leading) {
                                Capsule().fill(charge < 25 ? MacTheme.orange : MacTheme.teal)
                                    .frame(width: proxy.size.width * CGFloat(charge) / 100)
                            }
                    }
                    .frame(height: 8)
                    .accessibilityLabel("Pendant battery")
                    .accessibilityValue("\(charge)%")
                }
                HStack {
                    Text(status.charging == true ? "Charging" : "Battery")
                    Text(status.charge.map { "\($0)%" } ?? "—").bold()
                    Spacer()
                    Text("Free space")
                    Text(status.freePercent.map { "\($0)%" } ?? "—").bold()
                }.font(.callout)
                if let pending = status.pending {
                    Text("\(pending.formatted()) records awaiting import").foregroundStyle(MacTheme.muted)
                }
            } else {
                Text(worker.paired ? "Waiting for a status update from iPhone" : "Pair your iPhone to see pendant status")
                    .foregroundStyle(MacTheme.muted)
            }
        }
        .padding(20).macPanel()
    }

    private var nextUp: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Next up").font(.headline)
            if worker.modelStatus == "Download required" {
                Button("Install transcription model") { worker.installModel() }
            } else if let job = worker.nextJob {
                Label("Transcribe newest recording", systemImage: "waveform")
                Text("\(job.duration.formatted(.number.precision(.fractionLength(0)))) seconds · \(worker.pending) waiting")
                    .foregroundStyle(MacTheme.muted)
            } else {
                Label(worker.lastChecked == nil ? "Checking iCloud" : "No recordings queued", systemImage: "waveform")
            }
            Divider()
            let count = worker.library.groups.filter { $0.insights == nil && worker.analysisResults[$0.revision] == nil }.count
            Button { page = .conversations } label: {
                Label("\(count) groups awaiting analysis", systemImage: "bubble.left.and.bubble.right")
                    .foregroundStyle(MacTheme.teal)
            }.buttonStyle(.plain)
            if let status = worker.pendant, status.connected {
                Divider()
                Label(status.releaseEnabled ? "iPhone releases verified audio" : "Automatic release off", systemImage: "iphone")
            }
            if worker.library.unavailable > 0 {
                Text("\(worker.library.unavailable) items unavailable in iCloud").foregroundStyle(MacTheme.orange)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(20).macPanel()
    }
}
