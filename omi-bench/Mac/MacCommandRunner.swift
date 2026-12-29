import AppKit
import Foundation

extension MacWorker {
    private func receiptURL(_ id: UUID) -> URL {
        store.root.appendingPathComponent("action-receipts", isDirectory: true).appendingPathComponent(id.uuidString)
    }

    func outcome(_ id: UUID) -> MacCommand.Result {
        guard let data = try? Data(contentsOf: receiptURL(id)),
              let result = try? JSONDecoder().decode(MacCommand.Result.self, from: data) else {
            return .init(id: id, status: .unconfirmed, detail: "The Mac could not confirm the result.")
        }
        return result
    }

    func execute(_ command: MacCommand) async -> MacCommand.Result {
        let url = receiptURL(command.id)
        if FileManager.default.fileExists(atPath: url.path) { return outcome(command.id) }
        guard paired, command.current else {
            return .init(id: command.id, status: .failed, detail: "The request expired or the iPhone is unpaired.")
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Reserve the ID before leaving the main actor. A dropped reply or
            // a restart during execution must never repeat a side effect.
            let pending = MacCommand.Result(id: command.id, status: .unconfirmed, detail: "The Mac started the request.")
            try JSONEncoder().encode(pending).write(to: url, options: .withoutOverwriting)
        } catch {
            return .init(id: command.id, status: .failed, detail: "Could not save the action receipt.")
        }
        let result = await MacCommandRunner.run(command)
        do {
            try JSONEncoder().encode(result).write(to: url, options: .atomic)
        } catch {
            return outcome(command.id)
        }
        record("Action · " + result.status.rawValue)
        return result
    }
}

enum MacCommandRunner {
    static let apps = [
        "calendar": "com.apple.iCal", "notes": "com.apple.Notes", "reminders": "com.apple.reminders",
        "safari": "com.apple.Safari", "spotify": "com.spotify.client", "mail": "com.apple.mail",
        "messages": "com.apple.iChat", "music": "com.apple.Music", "finder": "com.apple.finder",
        "chrome": "com.google.Chrome", "google chrome": "com.google.Chrome", "maps": "com.apple.Maps"
    ]

    static func run(_ command: MacCommand) async -> MacCommand.Result {
        let id = command.id
        switch command.operation {
        case .openApp(let name):
            guard let bundle = apps[name.lowercased()] else {
                return .init(id: id, status: .failed, detail: "This app is outside the approved list.")
            }
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else {
                return .init(id: id, status: .failed, detail: "\(name) is unavailable on this Mac.")
            }
            do {
                let app = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
                guard app.bundleIdentifier == bundle else {
                    return .init(id: id, status: .unconfirmed, detail: "Could not verify the app that opened.")
                }
                return .init(id: id, status: .completed, detail: "Opened \(name) on this Mac.")
            } catch {
                return .init(id: id, status: .failed, detail: error.localizedDescription)
            }
        case .playTrack(let track):
            guard track.wholeMatch(of: #/[A-Za-z0-9]{22}/#) != nil else {
                return .init(id: id, status: .failed, detail: "Invalid Spotify track ID.")
            }
            guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") != nil else {
                return .init(id: id, status: .failed, detail: "Spotify is unavailable on this Mac.")
            }
            return await play(track, id: id)
        case .askDot, .prepareOrder:
            return await Dotmail.send(command)
        }
    }

    private static func play(_ track: String, id: UUID) async -> MacCommand.Result {
        let script = """
        on run argv
            set trackID to item 1 of argv
            tell application id "com.spotify.client"
                play track ("spotify:track:" & trackID)
                repeat 20 times
                    if player state is playing then
                        if id of current track is trackID then return "playing"
                    end if
                    delay 0.25
                end repeat
            end tell
            return "unconfirmed"
        end run
        """
        return await Task.detached {
            let process = Process()
            let output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script, track]
            process.standardOutput = output
            process.standardError = output
            do {
                try process.run()
                process.waitUntilExit()
                let result = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                if process.terminationStatus != 0 {
                    let reason = result.contains("-1743") ? "Allow Omi Bench to control Spotify in Automation settings." : "Spotify could not start the track."
                    return MacCommand.Result(id: id, status: .failed, detail: reason)
                }
                if result.trimmingCharacters(in: .whitespacesAndNewlines) == "playing" {
                    return MacCommand.Result(id: id, status: .completed, detail: "Playing on Spotify.")
                }
                return MacCommand.Result(id: id, status: .unconfirmed, detail: "Spotify did not confirm playback.")
            } catch {
                return MacCommand.Result(id: id, status: .failed, detail: error.localizedDescription)
            }
        }.value
    }
}
