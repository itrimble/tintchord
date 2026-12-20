import AppKit
import ChordKit

struct Monitor: Hashable, Identifiable {
    let id: String
    let name: String
    let letter: String
    let detail: String
    let builtin: Bool
    let writable: Bool

    static func key(for screen: NSScreen) -> String? {
        guard let number = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
        return QuartzDriver.identifier(number)
    }

    static func connected() -> [Monitor] {
        let screens = NSScreen.screens
        let keys = screens.compactMap(key(for:))
        let driver = QuartzDriver()
        return screens.enumerated().compactMap { index, screen in
            guard let key = key(for: screen),
                  let number = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
            let unique = keys.filter { $0 == key }.count == 1
            let writable = unique && (try? driver.read(key)) != nil
            let mirrored = CGDisplayIsInMirrorSet(number) != 0
            let info = "\(Int(screen.frame.width)) × \(Int(screen.frame.height))"
            return Monitor(id: unique ? key : "unidentified-\(index)", name: screen.localizedName,
                           letter: index < 26 ? String(UnicodeScalar(65 + index)!) : "\(index + 1)",
                           detail: mirrored ? "Mirrored" : (writable ? info : "Compare only"),
                           builtin: CGDisplayIsBuiltin(number) != 0, writable: writable)
        }
    }

    static let examples: [Monitor] = [
        Monitor(id: "sample-a", name: "Studio", letter: "A", detail: "2560 × 1440", builtin: false, writable: true),
        Monitor(id: "sample-b", name: "Wide monitor", letter: "B", detail: "1920 × 1080", builtin: false, writable: true),
        Monitor(id: "sample-c", name: "Desk display", letter: "C", detail: "1920 × 1080", builtin: false, writable: true),
        Monitor(id: "sample-d", name: "Prompter", letter: "D", detail: "1024 × 600", builtin: false, writable: true)
    ]
}

final class SampleDriver: DisplayDriver {
    private var values = [String: Curves]()
    func read(_ id: String) throws -> Curves { values[id] ?? .linear(256) }
    func write(_ table: Curves, to id: String) throws { values[id] = table }
}
