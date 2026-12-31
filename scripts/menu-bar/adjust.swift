import AppKit
import Darwin
import Foundation

let usage = """
Usage: just edit-menu-bar [--once] [--top RRGGBB] [--bottom RRGGBB] [--height PX]
No arguments: edit with the keyboard. Any value option or --once: apply and exit.
Omitted values use the machine preset. Quote hex colors that start with #.
--dry-run validates and generates in scratch without setting the wallpaper.
"""

func problem(_ message: String) -> NSError {
   NSError(domain: "MenuBarWallpaper", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
}

func run() throws {
   let args = CommandLine.arguments
   let source = URL(fileURLWithPath: args[1], isDirectory: true)
   let scratch = URL(fileURLWithPath: args[2], isDirectory: true)
   // Ro's preferred gradient on the 3456×2234 wallpaper canvas.
   let defaultTop = [55, 55, 55]
   let defaultBottom = [0, 0, 0]
   let defaultHeight = 90
   var top = defaultTop, bottom = defaultBottom
   var height = defaultHeight
   var once = false, dryRun = false

   func color(_ value: String) throws -> [Int] {
      let digits = value.hasPrefix("#") ? value.dropFirst() : value[...]
      guard digits.utf8.count == 6,
         digits.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }),
         let rgb = Int(digits, radix: 16) else {
         throw problem("Expected a six-digit RGB hex color, got '\(value)'.")
      }
      return [rgb >> 16, (rgb >> 8) & 255, rgb & 255]
   }

   var input = args.dropFirst(3).makeIterator()
   while let option = input.next() {
      switch option {
      case "--help", "-h": print(usage); return
      case "--once": once = true
      case "--dry-run": dryRun = true
      case "--top", "--bottom", "--height":
         guard let value = input.next(), !value.hasPrefix("--") else {
            throw problem("\(option) needs a value.")
         }
         once = true
         if option == "--top" { top = try color(value) }
         if option == "--bottom" { bottom = try color(value) }
         if option == "--height" {
            guard let pixels = Int(value), (0...2234).contains(pixels) else {
               throw problem("Expected a strip height from 0 to 2234 pixels, got '\(value)'.")
            }
            height = pixels
         }
      default: throw problem("Unknown argument '\(option)'. Run just edit-menu-bar --help.")
      }
   }

   let parent = FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Pictures/Wallpapers", isDirectory: true)
   let variants = parent.appendingPathComponent("Menu Bar Gray Shades", isDirectory: true)
   let desk = NSWorkspace.shared
   let isTTY = isatty(STDIN_FILENO) == 1
   guard once || dryRun || isTTY else {
      throw NSError(domain: "Run this in an interactive Terminal window.", code: 1)
   }

   var original = termios()
   var changedTerminal = false
   defer { if changedTerminal { _ = tcsetattr(STDIN_FILENO, TCSANOW, &original) } }
   if !once && isTTY {
      guard tcgetattr(STDIN_FILENO, &original) == 0 else {
         throw NSError(domain: "Could not read terminal keyboard settings.", code: 1)
      }
      var keys = original
      keys.c_lflag &= ~tcflag_t(ICANON | ECHO | ISIG)
      withUnsafeMutableBytes(of: &keys.c_cc) {
         $0[Int(VMIN)] = 1
         $0[Int(VTIME)] = 0
      }
      guard tcsetattr(STDIN_FILENO, TCSAFLUSH, &keys) == 0 else {
         throw NSError(domain: "Could not switch the terminal to single-key input.", code: 1)
      }
      changedTerminal = true
   }

   func hex(_ rgb: [Int]) -> String {
      String(format: "%02X%02X%02X", rgb[0], rgb[1], rgb[2])
   }

   let timestamp = DateFormatter()
   timestamp.locale = Locale(identifier: "en_US_POSIX")
   timestamp.timeZone = TimeZone(secondsFromGMT: 0)
   timestamp.dateFormat = "yyyyMMdd-HHmmss-SSS"
   let session = String(UUID().uuidString.prefix(8))
   var sequence = 0
   let wallpaperIndex = FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store/Index.plist")

   func cleanOldGenerated(keeping selected: Set<String>) {
      guard let bytes = try? Data(contentsOf: wallpaperIndex),
         let index = try? PropertyListSerialization.propertyList(from: bytes, options: [], format: nil),
         let candidates = try? FileManager.default.contentsOfDirectory(
            at: variants, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]) else { return }

      var inUse = Set<String>()
      func collect(_ value: Any) {
         if let str = value as? String, str.hasPrefix("file:"),
            let url = URL(string: str), url.isFileURL {
            inUse.insert(url.lastPathComponent)
         } else if let data = value as? Data,
            let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) {
            collect(plist)
         } else if let group = value as? [String: Any] {
            for elem in group.values { collect(elem) }
         } else if let list = value as? [Any] {
            for elem in list { collect(elem) }
         }
      }
      collect(index)
      // The GUI setter can return before WallpaperAgent persists the new choice.
      guard selected.isSubset(of: inUse) else { return }
      for screen in NSScreen.screens {
         if let url = desk.desktopImageURL(for: screen) { inUse.insert(url.lastPathComponent) }
      }
      let pattern = #"^(Gray Strip [0-9A-F]{6}(-[0-9A-F]{6})?( [0-9]+px)?|Menu Bar Gradient ([AB]|[0-9]{8}-[0-9]{6}-[0-9]{3}-[A-F0-9]{8}-[0-9]+))\.png$"#
      var failures = 0
      for url in candidates {
         let name = url.lastPathComponent
         guard !inUse.contains(name), name.range(of: pattern, options: .regularExpression) != nil,
            let props = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
            props.isRegularFile == true, props.isSymbolicLink != true else { continue }
         do { try FileManager.default.removeItem(at: url) }
         catch { failures += 1 }
      }
      if failures > 0 { print("Could not remove \(failures) old generated wallpaper file(s).") }
   }

   func apply(_ top: [Int], _ bottom: [Int], _ height: Int) throws {
      let topHex = hex(top), bottomHex = hex(bottom)
      func generate(width: Int, height canvasHeight: Int, current: URL? = nil) throws -> URL {
         let generated = scratch.appendingPathComponent("gradient.png")
         let p = Process()
         p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
         p.arguments = [source.appendingPathComponent("make.py").path, topHex, bottomHex,
            String(height), generated.path, String(width), String(canvasHeight)]
         try p.run()
         p.waitUntilExit()
         guard p.terminationStatus == 0 else { throw problem("Could not generate the wallpaper.") }
         // Reapplying the same PNG under a new name triggers a fresh WallpaperAgent
         // update. Compare the actual pixels' encoded image, including its size.
         if once, let current, current.deletingLastPathComponent() == variants,
            FileManager.default.contentsEqual(atPath: current.path, andPath: generated.path) {
            return current
         }
         sequence += 1
         let name = "Menu Bar Gradient \(timestamp.string(from: Date()))-\(session)-\(sequence).png"
         let file = (dryRun ? scratch : variants).appendingPathComponent(name)
         try Data(contentsOf: generated).write(to: file, options: .atomic)
         return file
      }

      print("Top #\(topHex)   Bottom #\(bottomHex)   strip \(height) px")
      if dryRun {
         let file = try generate(width: 3456, height: 2234)
         print("Dry run: \(file.lastPathComponent)")
         try FileManager.default.removeItem(at: file)
         fflush(stdout)
         return
      }

      let screens = NSScreen.screens
      guard !screens.isEmpty else {
         throw problem("No active displays visible. Run this in Terminal on the Mac.")
      }
      try FileManager.default.createDirectory(at: variants, withIntermediateDirectories: true)
      var files: [String: URL] = [:]
      var targets: [(screen: NSScreen, file: URL)] = []
      for screen in screens {
         // Match the display's backing aspect ratio so Fill doesn't crop the top strip.
         let bounds = screen.convertRectToBacking(screen.frame)
         let width = Int(bounds.width.rounded()), canvasHeight = Int(bounds.height.rounded())
         let size = "\(width)×\(canvasHeight)"
         let current = desk.desktopImageURL(for: screen)
         let file = try files[size] ?? generate(width: width, height: canvasHeight, current: current)
         files[size] = file
         if once && current == file {
            print("  \(screen.localizedName) (\(size)) already matches")
            continue
         }
         targets.append((screen, file))
         print("  \(screen.localizedName) (\(size)) [\(file.lastPathComponent)]")
      }

      if targets.isEmpty { return }
      var requested: [(screen: NSScreen, file: URL)] = []
      var failures: [String] = []
      for (screen, file) in targets {
         do {
            let options = desk.desktopImageOptions(for: screen) ?? [:]
            try desk.setDesktopImageURL(file, for: screen, options: options)
            requested.append((screen, file))
         } catch {
            failures.append("\(screen.localizedName): \(error.localizedDescription)")
         }
      }
      // Wait once for the whole batch. Readback can lag behind the setter.
      var pending = requested
      for _ in 0..<(once ? 150 : 5) where !pending.isEmpty {
         RunLoop.current.run(until: Date().addingTimeInterval(0.1))
         pending = requested.filter {
            desk.desktopImageURL(for: $0.screen)?.lastPathComponent != $0.file.lastPathComponent
         }
      }
      failures += pending.map { "\($0.screen.localizedName): wallpaper not yet confirmed" }
      if failures.isEmpty {
         cleanOldGenerated(keeping: Set(files.values.map(\.lastPathComponent)))
      } else {
         let message = failures.joined(separator: "; ") + ". Keeping old files for now."
         if once { throw problem(message) }
         print(message)
      }
      fflush(stdout)
   }

   func shift(_ rgb: inout [Int], _ by: Int, _ channel: Int? = nil) {
      for i in rgb.indices where channel == nil || i == channel {
         rgb[i] = min(255, max(0, rgb[i] + by))
      }
   }
   if !once {
      print("Top: F/R red −/+1  G/T green −/+1  H/Y blue −/+1  −/= all −/+13")
      print("Bottom: A/Q red −/+1  S/W green −/+1  D/E blue −/+1  ←/→ all −/+13")
      print("↑/↓ strip −/+5 px   0 reset   X keep and quit")
   }
   try apply(top, bottom, height)
   if once { return }
   var escape = 0
   while true {
      var key: UInt8 = 0
      if Darwin.read(STDIN_FILENO, &key, 1) != 1 { return }
      if key == 120 || key == 88 || key == 3 { return }
      if key == 27 { escape = 1; continue }
      if escape == 1 && (key == 91 || key == 79) { escape = 2; continue }
      if escape == 2 && (48...63).contains(key) { continue }
      if escape == 2 {
         switch key {
         case 65: height = max(0, height - 5)
         case 66: height = min(2234, height + 5)
         case 67: shift(&bottom, 13)
         case 68: shift(&bottom, -13)
         default: escape = 0; continue
         }
      } else if escape == 0 {
         switch key {
         case 97, 65: shift(&bottom, -1, 0)
         case 113, 81: shift(&bottom, 1, 0)
         case 115, 83: shift(&bottom, -1, 1)
         case 119, 87: shift(&bottom, 1, 1)
         case 100, 68: shift(&bottom, -1, 2)
         case 101, 69: shift(&bottom, 1, 2)
         case 102, 70: shift(&top, -1, 0)
         case 114, 82: shift(&top, 1, 0)
         case 103, 71: shift(&top, -1, 1)
         case 116, 84: shift(&top, 1, 1)
         case 104, 72: shift(&top, -1, 2)
         case 121, 89: shift(&top, 1, 2)
         case 45: shift(&top, -13)
         case 61, 43: shift(&top, 13)
         case 48: top = defaultTop; bottom = defaultBottom; height = defaultHeight
         default: continue
         }
      } else {
         escape = 0
         continue
      }
      escape = 0
      try apply(top, bottom, height)
   }
}

do { try run() }
catch { fputs("Stopped: \(error.localizedDescription)\n", stderr); exit(1) }
