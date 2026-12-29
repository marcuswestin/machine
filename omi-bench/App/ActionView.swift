import SwiftUI

struct ActionView: View {
    @ObservedObject var center: ActionCenter
    @State private var text = ""
    @State private var code = ""

    var body: some View {
        List {
            Section("Run an action") {
                TextField("Play a song, open an app, ask Dot or order food", text: $text, axis: .vertical)
                    .lineLimit(1...4)
                Button("Run", systemImage: "bolt.fill") {
                    center.submit(text)
                    text = ""
                }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || center.busy)
                Text("Tap the pendant once before, during or after the request.")
                    .font(.footnote).foregroundStyle(.secondary)
                if let issue = center.issue { Text(issue).foregroundStyle(.orange) }
            }
            if !center.choices.isEmpty {
                Section("Choose a Spotify track") {
                    ForEach(center.choices) { track in
                        Button(track.title + " · " + track.artist) { center.choose(track) }
                    }
                }
            }
            Section("History") {
                ForEach(center.history) { action in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(action.command?.label ?? "Pendant action").font(.headline)
                            Spacer()
                            Text(action.given, format: .dateTime.month().day().hour().minute().second())
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if !action.transcript.isEmpty { Text(action.transcript) }
                        Text([action.status.rawValue, action.target, action.detail].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(action.status == .failed ? Color.orange : .secondary)
                        if let link = action.link, action.status == .failed, action.target == "iPhone" {
                            Link("Open in Spotify", destination: link)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            Section("Home Mac") {
                if center.homeSecret == nil {
                    TextField("Private IP address or hostname", text: $center.homeHost)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Six-digit pairing code", text: $code).keyboardType(.numberPad)
                    Button(center.pairing ? "Pairing…" : "Pair home Mac") {
                        Task { await center.connectHome(code); code = "" }
                    }.disabled(center.pairing || center.homeHost.isEmpty || code.count != 6)
                } else {
                    LabeledContent("Paired", value: center.homeHost)
                    Button("Forget home Mac", role: .destructive) { center.forgetHome() }
                }
                HomeLocationView(location: center.location)
            }
            SpotifySettings(search: center.spotify)
        }.listStyle(.insetGrouped)
    }
}
