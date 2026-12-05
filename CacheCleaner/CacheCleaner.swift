import SwiftUI
import Darwin
import ServiceManagement

// Caches that rebuild themselves. Paths are relative to the home folder; any path
// component may contain * wildcards. `app` (display name, bundle id) marks caches an
// app uses while it runs: when that app is open, the item starts unticked.
struct Target {
    let name: String
    let symbol: String
    let patterns: [String]
    var app: (name: String, bundle: String)? = nil
}

let chromeProfile = "Library/Application Support/Google/Chrome"

let targets: [Target] = [
    // Build tools & package managers
    Target(name: "Gradle build cache",   symbol: "hammer",        patterns: [".gradle/caches"]),
    Target(name: "Android build cache",  symbol: "iphone",        patterns: [".android/cache", "Library/Caches/Google/AndroidStudio*"]),
    Target(name: "pip cache",            symbol: "shippingbox",   patterns: ["Library/Caches/pip"]),
    Target(name: "npm cache",            symbol: "cube.box",      patterns: [".npm/_cacache"]),
    Target(name: "Yarn & pnpm cache",    symbol: "cube.box.fill", patterns: ["Library/Caches/Yarn", "Library/pnpm/store"]),
    Target(name: "Bun cache",            symbol: "cube",          patterns: [".bun/install/cache"]),
    Target(name: "uv cache",             symbol: "bolt",          patterns: [".cache/uv"]),
    Target(name: "Go build cache",       symbol: "chevron.left.forwardslash.chevron.right", patterns: ["Library/Caches/go-build"]),
    Target(name: "CocoaPods cache",      symbol: "leaf",          patterns: ["Library/Caches/CocoaPods"]),
    Target(name: "Homebrew downloads",   symbol: "mug",           patterns: ["Library/Caches/Homebrew"]),
    // Xcode
    Target(name: "Xcode DerivedData",    symbol: "swift",         patterns: ["Library/Developer/Xcode/DerivedData/*"]),
    Target(name: "Xcode caches",         symbol: "hammer.circle", patterns: ["Library/Caches/com.apple.dt.Xcode"]),
    Target(name: "Simulator caches",     symbol: "iphone.gen3",   patterns: ["Library/Developer/CoreSimulator/Caches/*"]),
    Target(name: "Old iOS device symbols", symbol: "cable.connector", patterns: ["Library/Developer/Xcode/iOS DeviceSupport/*"]),
    // Browsers
    Target(name: "Chrome cache",         symbol: "globe",
           patterns: ["Library/Caches/Google/Chrome/*",
                      "\(chromeProfile)/*/Code Cache", "\(chromeProfile)/*/GPUCache",
                      "\(chromeProfile)/*/Service Worker/CacheStorage",
                      "\(chromeProfile)/*/DawnGraphiteCache", "\(chromeProfile)/*/DawnWebGPUCache",
                      "\(chromeProfile)/GrShaderCache", "\(chromeProfile)/ShaderCache",
                      "\(chromeProfile)/GraphiteDawnCache",
                      "\(chromeProfile)/component_crx_cache", "\(chromeProfile)/extensions_crx_cache"],
           app: ("Chrome", "com.google.Chrome")),
    // Safari's caches need Full Disk Access for Cache Cleaner; skipped without it.
    Target(name: "Safari cache",         symbol: "safari",
           patterns: ["Library/Caches/com.apple.Safari", "Library/Containers/com.apple.Safari/Data/Library/Caches/*"],
           app: ("Safari", "com.apple.Safari")),
    // Firefox keeps only cache in ~/Library/Caches; bookmarks etc. live elsewhere.
    Target(name: "Firefox cache",        symbol: "flame",         patterns: ["Library/Caches/Firefox/Profiles/*"],
           app: ("Firefox", "org.mozilla.firefox")),
    // Apps
    Target(name: "VS Code caches",       symbol: "curlybraces",
           patterns: ["Library/Application Support/Code/Cache",
                      "Library/Application Support/Code/CachedData",
                      "Library/Application Support/Code/CachedExtensionVSIXs"],
           app: ("VS Code", "com.microsoft.VSCode")),
    Target(name: "Slack cache",          symbol: "number",
           patterns: ["Library/Application Support/Slack/Cache",
                      "Library/Application Support/Slack/Code Cache",
                      "Library/Application Support/Slack/GPUCache",
                      "Library/Application Support/Slack/Service Worker/CacheStorage"],
           app: ("Slack", "com.tinyspeck.slackmacgap")),
    // Streaming cache only; offline downloads live elsewhere and are kept.
    Target(name: "Spotify cache",        symbol: "music.note",    patterns: ["Library/Caches/com.spotify.client"],
           app: ("Spotify", "com.spotify.client")),
    Target(name: "Discord cache",        symbol: "bubble.left.and.bubble.right",
           patterns: ["Library/Application Support/discord/Cache",
                      "Library/Application Support/discord/Code Cache",
                      "Library/Application Support/discord/GPUCache"],
           app: ("Discord", "com.hnc.Discord")),
    Target(name: "Zoom cache",           symbol: "video",         patterns: ["Library/Caches/us.zoom.xos"],
           app: ("Zoom", "us.zoom.xos")),
    // App Store apps: only their Caches folder, never chat media. macOS asks the user
    // to allow access the first time; if refused, these are silently skipped.
    Target(name: "WhatsApp cache",       symbol: "phone.bubble",
           patterns: ["Library/Containers/net.whatsapp.WhatsApp/Data/Library/Caches/*"],
           app: ("WhatsApp", "net.whatsapp.WhatsApp")),
    Target(name: "Telegram cache",       symbol: "paperplane",
           patterns: ["Library/Containers/ru.keepcoder.Telegram/Data/Library/Caches/*"],
           app: ("Telegram", "ru.keepcoder.Telegram")),
]

enum Kind { case files, docker, oldSimulators }

struct CacheItem: Identifiable {
    let id = UUID()
    let name: String
    let symbol: String
    var kind: Kind = .files
    let paths: [String]
    let bytes: Int64
    var openApp: String? = nil      // set when the app using this cache is running
    var selected = true
}

func runningBundleIDs() -> Set<String> {
    Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
}

/// Runs a command; returns its output, or nil if it failed.
@discardableResult
func run(_ exe: String, _ args: [String]) -> String? {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return nil }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return p.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
}

// ---- Docker (Docker Desktop, OrbStack, Colima): unused images + build cache ----
let dockerPath = ["/usr/local/bin/docker", "/opt/homebrew/bin/docker",
                  "/Applications/OrbStack.app/Contents/MacOS/xbin/docker"]
    .first { FileManager.default.isExecutableFile(atPath: $0) }

func parseDockerSize(_ s: Substring) -> Int64 {
    let units: [String: Double] = ["B": 1, "kB": 1e3, "KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12]
    let num = s.prefix { "0123456789.".contains($0) }
    let unit = String(s.dropFirst(num.count))
    return Int64((Double(num) ?? 0) * (units[unit] ?? 0))
}

/// Space Docker could free from unused images and build cache. 0 if Docker isn't running.
func dockerReclaimable() -> Int64 {
    guard let d = dockerPath,
          let out = run(d, ["system", "df", "--format", "{{.Type}}\t{{.Reclaimable}}"]) else { return 0 }
    return out.split(separator: "\n").reduce(0) { sum, line in
        let cols = line.split(separator: "\t")
        guard cols.count == 2, cols[0] == "Images" || cols[0] == "Build Cache" else { return sum }
        return sum + parseDockerSize(cols[1].split(separator: " ").first ?? "")
    }
}

func dockerClean() {
    guard let d = dockerPath else { return }
    run(d, ["image", "prune", "-a", "-f"])     // images no container uses (re-pulled when needed)
    run(d, ["builder", "prune", "-a", "-f"])   // build cache
}

// ---- Xcode simulators whose iOS version is no longer installed ----
func unavailableSimulatorDirs() -> [String] {
    guard let out = run("/usr/bin/xcrun", ["simctl", "list", "devices", "unavailable", "-j"]),
          let json = try? JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any],
          let runtimes = json["devices"] as? [String: [[String: Any]]] else { return [] }
    return runtimes.values.flatMap { $0 }.compactMap { dev in
        guard let data = dev["dataPath"] as? String else { return nil }
        return (data as NSString).deletingLastPathComponent
    }
}
func expand(_ pattern: String) -> [String] {
    let full = (NSHomeDirectory() as NSString).appendingPathComponent(pattern)
    guard full.contains("*") else {
        return FileManager.default.fileExists(atPath: full) ? [full] : []
    }
    var g = glob_t()
    defer { globfree(&g) }
    guard glob(full, 0, nil, &g) == 0 else { return [] }
    return (0..<Int(g.gl_pathc)).compactMap { i in g.gl_pathv[i].map { String(cString: $0) } }
}

func diskUsage(_ paths: [String]) -> Int64 {
    guard !paths.isEmpty else { return 0 }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/du")
    p.arguments = ["-sk"] + paths
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return 0 }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    let kb = String(decoding: data, as: UTF8.self)
        .split(separator: "\n")
        .compactMap { Int64($0.split(separator: "\t").first ?? "") }
        .reduce(0, +)
    return kb * 1024
}

func freeSpace() -> Int64 {
    let url = URL(fileURLWithPath: NSHomeDirectory())
    let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey])
    return Int64(v?.volumeAvailableCapacity ?? 0)
}

func fmt(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

@MainActor
final class Model: ObservableObject {
    @Published var items: [CacheItem] = []
    @Published var scanning = false
    @Published var cleaning = false
    @Published var freeBytes: Int64 = 0
    @Published var message: String?
    @Published var confirm = false
    @Published var openAtLogin = SMAppService.mainApp.status == .enabled

    var busy: Bool { scanning || cleaning }

    func setOpenAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            message = "Couldn't change login item"
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }
    var selectedBytes: Int64 { items.filter(\.selected).reduce(0) { $0 + $1.bytes } }
    var maxBytes: Int64 { max(items.map(\.bytes).max() ?? 1, 1) }
    var totalBytes: Int64 { items.reduce(0) { $0 + $1.bytes } }

    private var timer: Timer?

    init() {
        scan()
        // Rescan every 30 minutes so the menu bar size stays current.
        timer = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            Task { @MainActor in if let self, !self.busy { self.scan() } }
        }
    }

    func scan(clearMessage: Bool = true) {
        scanning = true
        confirm = false
        if clearMessage { message = nil }
        Task.detached {
            var found: [CacheItem] = []
            let running = runningBundleIDs()
            for t in targets {
                let paths = t.patterns.flatMap(expand)
                let bytes = diskUsage(paths)
                if bytes > 1_048_576 {
                    let open = t.app.flatMap { running.contains($0.bundle) ? $0.name : nil }
                    found.append(CacheItem(name: t.name, symbol: t.symbol, paths: paths, bytes: bytes,
                                           openApp: open, selected: open == nil))
                }
            }
            let sims = unavailableSimulatorDirs()
            let simBytes = diskUsage(sims)
            if simBytes > 1_048_576 {
                found.append(CacheItem(name: "Unavailable simulators", symbol: "iphone.slash",
                                       kind: .oldSimulators, paths: sims, bytes: simBytes))
            }
            let dockerBytes = dockerReclaimable()
            if dockerBytes > 1_048_576 {
                found.append(CacheItem(name: "Docker unused images", symbol: "shippingbox.circle",
                                       kind: .docker, paths: [], bytes: dockerBytes))
            }
            let result = found
            let free = freeSpace()
            await MainActor.run {
                withAnimation { self.items = result }
                self.freeBytes = free
                self.scanning = false
            }
        }
    }

    func clean() {
        let chosen = items.filter(\.selected)
        cleaning = true
        Task.detached {
            let before = freeSpace()
            let pkill = Process()
            pkill.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
            pkill.arguments = ["-f", "GradleDaemon"]
            try? pkill.run()
            pkill.waitUntilExit()
            for item in chosen {
                switch item.kind {
                case .files:
                    for path in item.paths { try? FileManager.default.removeItem(atPath: path) }
                case .docker:
                    dockerClean()
                case .oldSimulators:
                    run("/usr/bin/xcrun", ["simctl", "delete", "unavailable"])
                }
            }
            let freed = max(0, freeSpace() - before)
            await MainActor.run {
                self.cleaning = false
                self.message = "Freed \(fmt(freed))"
                self.scan(clearMessage: false)
            }
        }
    }
}

struct Row: View {
    @Binding var item: CacheItem
    let maxBytes: Int64

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: $item.selected).toggleStyle(.checkbox).labelsHidden()
            Image(systemName: item.symbol)
                .font(.title3)
                .frame(width: 28)
                .foregroundStyle(item.selected ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(item.name).fontWeight(.medium)
                    Spacer()
                    Text(fmt(item.bytes)).monospacedDigit().foregroundStyle(.secondary)
                }
                if let app = item.openApp {
                    Label("\(app) is open — quit it first", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary)
                        Capsule()
                            .fill(item.selected ? AnyShapeStyle(Color.accentColor.gradient)
                                                : AnyShapeStyle(Color.secondary.opacity(0.35)))
                            .frame(width: max(6, g.size.width * CGFloat(item.bytes) / CGFloat(maxBytes)))
                    }
                }
                .frame(height: 6)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(.background.secondary))
        .contentShape(Rectangle())
        .onTapGesture { item.selected.toggle() }
    }
}

struct ContentView: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: [.teal, .indigo],
                                                    startPoint: .topLeading, endPoint: .bottomTrailing))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Cache Cleaner").font(.headline)
                    Text("\(fmt(model.freeBytes)) free on disk")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { model.scan() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .disabled(model.busy)
                    .help("Scan again")
                Menu {
                    Toggle("Open at Login", isOn: Binding(
                        get: { model.openAtLogin },
                        set: { model.setOpenAtLogin($0) }))
                    Divider()
                    Button("Quit Cache Cleaner") { NSApp.terminate(nil) }
                        .keyboardShortcut("q")
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .padding(14)

            Divider()

            // List
            Group {
                if model.scanning && model.items.isEmpty {
                    ProgressView("Scanning caches…")
                        .controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if model.items.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 36)).foregroundStyle(.green)
                        Text("All clean").font(.headline)
                        Text("No caches bigger than 1 MB right now.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach($model.items) { $item in
                                Row(item: $item, maxBytes: model.maxBytes)
                            }
                        }
                        .padding(12)
                    }
                    .disabled(model.busy)
                }
            }

            Divider()

            // Footer — Clean asks for confirmation inline (sheets are unreliable in menu bar panels)
            HStack(spacing: 10) {
                if model.confirm {
                    Text("Clear \(fmt(model.selectedBytes))?").font(.callout.bold())
                    Spacer()
                    Button("Cancel") { model.confirm = false }
                        .keyboardShortcut(.cancelAction)
                    Button("Clean", role: .destructive) {
                        model.confirm = false
                        model.clean()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .keyboardShortcut(.defaultAction)
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Selected").font(.caption2).foregroundStyle(.secondary)
                        Text(fmt(model.selectedBytes)).font(.headline.monospacedDigit())
                    }
                    if let message = model.message {
                        Label(message, systemImage: "checkmark.circle.fill")
                            .font(.callout)
                            .foregroundStyle(.green)
                    }
                    Spacer()
                    Button { model.confirm = true } label: {
                        Group {
                            if model.cleaning { ProgressView().controlSize(.small) }
                            else { Text("Clean") }
                        }
                        .frame(minWidth: 64)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.selectedBytes == 0 || model.busy)
                }
            }
            .padding(14)
        }
        .frame(width: 380, height: 440)
        .onAppear { if !model.busy { model.scan() } }
    }
}

@main
struct CacheCleanerApp: App {
    @StateObject private var model = Model()

    var body: some Scene {
        MenuBarExtra {
            ContentView(model: model)
        } label: {
            if model.totalBytes > 0 {
                Image(systemName: "sparkles")
                Text(fmt(model.totalBytes))
            } else {
                Image(systemName: "sparkles")
            }
        }
        .menuBarExtraStyle(.window)
    }
}
