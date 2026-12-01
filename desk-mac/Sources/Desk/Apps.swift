import AppKit

/// The Mac's apps (the Applications folders), their icons, and launching them.
final class Apps {
    struct App { let id: String; let name: String; let url: URL; let icon: String }

    private(set) var list: [App] = []
    private var scannedAt = Date.distantPast
    private var bundles: [String: URL] = [:] // icon key → the app it's from
    private var pngs: [String: Data] = [:]

    private static let folders: [String] = [
        "/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
        NSHomeDirectory() + "/Applications",
    ]

    /// Rescans at most every 30 s (the phone asks each time the picker opens).
    func catalogue(rescan: Bool) -> [App] {
        if list.isEmpty || (rescan && Date().timeIntervalSince(scannedAt) > 30) { scan() }
        return list
    }

    func find(_ id: String) -> App? { catalogue(rescan: false).first { $0.id == id } }

    private func scan() {
        let fm = FileManager.default
        var seen = Set<String>()
        var found: [App] = []
        func add(_ url: URL) {
            let bundle = Bundle(url: url)
            let id = bundle?.bundleIdentifier ?? url.path
            guard seen.insert(id).inserted else { return }
            var name = fm.displayName(atPath: url.path)
            if name.hasSuffix(".app") { name.removeLast(4) }
            let key = Self.key(bundleId: bundle?.bundleIdentifier, path: url.path)
            bundles[key] = url
            found.append(App(id: id, name: name, url: url, icon: key))
        }
        for folder in Self.folders {
            guard let items = try? fm.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil) else { continue }
            for item in items {
                if item.pathExtension == "app" { add(item); continue }
                // One level down for suites kept in a folder of their own.
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: item.path, isDirectory: &isDir), isDir.boolValue,
                      let inner = try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil) else { continue }
                inner.filter { $0.pathExtension == "app" }.forEach(add)
            }
        }
        list = found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        scannedAt = Date()
    }

    static func key(bundleId: String?, path: String) -> String {
        if let bundleId { return "app:\(bundleId)" }
        return "path:\(path)"
    }

    /// The icon key for a running app's windows, remembering where its icon comes from.
    func key(for app: NSRunningApplication) -> String {
        let key = Self.key(bundleId: app.bundleIdentifier, path: app.bundleURL?.path ?? "")
        if bundles[key] == nil, let url = app.bundleURL { bundles[key] = url }
        return key
    }

    /// A 256 × 256 PNG of the icon, or nil for a key never handed out.
    func png(_ key: String) -> Data? {
        if let cached = pngs[key] { return cached }
        guard let url = bundles[key] else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        let side = 256
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        let png = rep.representation(using: .png, properties: [:])
        pngs[key] = png
        return png
    }

    func launch(_ app: App, done: @escaping (Bool) -> Void) {
        NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            DispatchQueue.main.async { done(error == nil) }
        }
    }
}
