#if DEBUG
import AppKit
import SwiftUI

/// Render only the test app's view. No screen recording, desktop capture or sample fixtures.
@MainActor func checkPanels(_ monitor: Monitor) async {
    do {
        let folder = URL(filePath: FileManager.default.currentDirectoryPath).appending(path: ".build/panels")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fullHistory = CommandLine.arguments.contains("--full-history")
        try await Task.sleep(for: .seconds(fullHistory ? 64.0 : 4.5))
        guard let current = monitor.latest, current.cpu != nil, current.memoryUsed != nil, current.diskFree != nil
        else { throw CocoaError(.coderReadCorrupt) }
        print("Pressure", current.memoryPressure?.label ?? "—", "compressed", Readout.capacity(current.compressed, ram: true),
              "swap", Readout.capacity(current.swapUsed, ram: true), "samples", monitor.history.samples.count)
        for theme in [ColorScheme.light, .dark] {
            for section in Metric.allCases.map(Optional.some) + [nil] {
                monitor.showSettings = section == nil
                monitor.selected = section ?? .cpu
                let dashboard = Dashboard(monitor: monitor, openActivity: {}, quit: {})
                    .background(theme == .dark ? Color(white: 0.12) : Color(white: 0.95))
                    .environment(\.colorScheme, theme)
                let host = NSHostingView(rootView: dashboard)
                let size = host.fittingSize
                guard size.width == 372, (365...520).contains(size.height) else {
                    print("Invalid size", size)
                    throw CocoaError(.coderInvalidValue)
                }
                let renderer = ImageRenderer(content: dashboard)
                renderer.scale = 2
                renderer.proposedSize = ProposedViewSize(size)
                guard let image = renderer.cgImage,
                      let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
                else { throw CocoaError(.fileWriteUnknown) }
                let destination = folder.appending(path: "\(section?.rawValue ?? "settings")-\(theme == .dark ? "dark" : "light").png")
                try data.write(to: destination, options: .atomic)
                print("Rendered \(destination.lastPathComponent) \(size)")

            }
        }
        NSApp.terminate(nil)
    } catch {
        print("Panel check failed: \(error)")
        exit(1)
    }
}
#endif
