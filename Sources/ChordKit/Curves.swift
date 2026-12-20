import Foundation

public struct Curves: Equatable, Codable, Sendable {
    public let red: [Float]
    public let green: [Float]
    public let blue: [Float]

    public init(_ red: [Float], _ green: [Float], _ blue: [Float]) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public var valid: Bool {
        (2...65_536).contains(red.count) && red.count == green.count && red.count == blue.count
        && [red, green, blue].allSatisfy { channel in
            channel.allSatisfy { $0.isFinite && (0...1).contains($0) }
            && (channel.last ?? 0) > (channel.first ?? 0)
        }
    }

    public static func linear(_ count: Int) -> Curves {
        let n = min(65_536, max(2, count))
        let samples = (0..<n).map { Float($0) / Float(n - 1) }
        return Curves(samples, samples, samples)
    }

    public func adjusted(_ setting: Adjustment) throws -> Curves {
        guard valid, setting.valid else { throw DisplayError.invalid }
        if setting == .neutral { return self }
        // Preserve the original ColorSync transform. Map the input to each
        // channel through our adjustment before interpolating the saved ramp.
        func transform(_ base: [Float], _ scale: Double) -> [Float] {
            let last = base.count - 1
            return base.indices.map { index in
                let position = pow(Double(index) / Double(last), setting.exponent) * scale * Double(last)
                let left = Int(position)
                let fraction = Float(position - Double(left))
                return base[left] + (base[min(last, left + 1)] - base[left]) * fraction
            }
        }
        let gain = setting.channels
        return Curves(transform(red, gain.r), transform(green, gain.g), transform(blue, gain.b))
    }

    public func close(to other: Curves) -> Bool {
        for (lhs, rhs) in [(red, other.red), (green, other.green), (blue, other.blue)] {
            guard lhs.count == rhs.count,
                  zip(lhs, rhs).allSatisfy({ abs($0 - $1) <= 0.0012 }) else { return false }
        }
        return true
    }
}

public enum DisplayError: String, LocalizedError, Equatable {
    case expired = "The preview expired. Try the match again before keeping it."
    case unavailable = "A display disconnected or changed. Check the connection and refresh the display list."
    case unsupported = "macOS can’t read this display’s color controls. Try SDR or use the comparison cards with its physical controls."
    case invalid = "The display returned an unsupported color table or an adjustment is out of range."
    case rejected = "A display didn’t accept the preview. Check HDR and other color utilities, then try again."
    case conflict = "Another utility or macOS changed the colors. TintChord left those changes alone. Pause other color controls and try again."
    case journal = "TintChord couldn’t save a recovery copy. Check free space and try again."
    case recovery = "Some colors couldn’t be restored. Reconnect your monitors and retry. If needed, log out and back in."

    public var errorDescription: String? { rawValue }
}

public protocol DisplayDriver: AnyObject {
    func read(_ id: String) throws -> Curves
    func write(_ table: Curves, to id: String) throws
}

public struct CurveRecord: Codable, Equatable {
    let original: Curves
    let expected: Curves
    let prior: Curves?

    func owns(_ live: Curves) -> Bool {
        live.close(to: expected) || (prior.map { live.close(to: $0) } ?? false)
    }
}

/// A session owns only the displays it changed. All writes are transactional,
/// including replacing a kept match with a preview. Save intent before writing
/// so a subsequent launch can also recover an interrupted transaction.
public final class DisplaySession {
    public typealias Records = [String: CurveRecord]
    private let driver: DisplayDriver
    private let save: (Records) throws -> Void
    private var records: Records
    public var touched: Set<String> { Set(records.keys) }

    public init(driver: DisplayDriver, records: Records = [:],
                save: @escaping (Records) throws -> Void = { _ in }) {
        self.driver = driver
        self.records = records
        self.save = save
    }

    private func persist(_ next: Records) throws {
        do { try save(next) } catch { throw DisplayError.journal }
        records = next
    }

    /// A preview can temporarily show the original colors of a previously
    /// adjusted display. Keep tracking that baseline until the user decides,
    /// so the next comparison or rollback cannot adopt a foreign adjustment.
    public func transition(to settings: [String: Adjustment], connected: Set<String>? = nil,
                           retainingOriginals: Bool = false) throws {
        let requested = settings.filter { $0.value != .neutral }
        let available = connected ?? touched.union(requested.keys)
        guard Set(requested.keys).isSubset(of: available) else { throw DisplayError.unavailable }
        let ids = touched.intersection(available).union(requested.keys).sorted()
        let old = records
        var planned = old.filter { !available.contains($0.key) }
        var before: [String: Curves] = [:]
        var completed = planned
        for id in ids {
            let live = try driver.read(id)
            guard live.valid else { throw DisplayError.invalid }
            if let existing = old[id], !existing.owns(live) { throw DisplayError.conflict }
            let original = old[id]?.original ?? live
            let adjusted = try original.adjusted(requested[id] ?? .neutral)
            planned[id] = CurveRecord(original: original, expected: adjusted, prior: live)
            before[id] = live
            if requested[id] != nil || retainingOriginals {
                completed[id] = CurveRecord(original: original, expected: adjusted, prior: nil)
            }
        }
        if ids.isEmpty { return }
        try persist(planned)
        var attempted = [String]()
        do {
            for id in ids {
                guard let next = planned[id], let previous = before[id] else { throw DisplayError.invalid }
                guard try driver.read(id).close(to: previous) else { throw DisplayError.conflict }
                if next.expected == previous { continue }
                attempted.append(id)
                try driver.write(next.expected, to: id)
                guard try driver.read(id).close(to: next.expected) else { throw DisplayError.rejected }
            }
            try persist(completed)
        } catch {
            var unsettled = old
            var failed = false
            for id in attempted.reversed() {
                do {
                    guard let target = before[id], let change = planned[id] else { continue }
                    let live = try driver.read(id)
                    if live.close(to: target) { continue }
                    guard change.owns(live) else { throw DisplayError.conflict }
                    try driver.write(target, to: id)
                    guard try driver.read(id).close(to: target) else { throw DisplayError.recovery }
                } catch {
                    unsettled[id] = planned[id]
                    failed = true
                }
            }
            try persist(unsettled)
            if failed { throw DisplayError.recovery }
            throw error
        }
    }

    /// Only the targets of the kept match remain under our control.
    /// Disconnected displays still need their recovery records.
    func endComparison(keeping targets: Set<String>, connected: Set<String>) throws {
        let remaining = records.filter { id, record in
            targets.contains(id) || !connected.contains(id) || record.original != record.expected
        }
        if remaining.count != records.count { try persist(remaining) }
    }

    /// Restore each reachable screen independently. A foreign change invalidates
    /// our record and must never be overwritten in an attempt to "reset" it.
    @discardableResult
    public func restore(connected: Set<String>) throws -> Set<String> {
        var pending = records
        var skipped = Set<String>()
        var failed = false
        for (id, record) in records where connected.contains(id) {
            do {
                let live = try driver.read(id)
                guard record.original.valid else { throw DisplayError.invalid }
                if !live.close(to: record.original) {
                    if record.owns(live) {
                        try driver.write(record.original, to: id)
                        guard try driver.read(id).close(to: record.original) else { throw DisplayError.recovery }
                    } else {
                        skipped.insert(id)
                    }
                }
                pending.removeValue(forKey: id)
            } catch { failed = true }
        }
        if records != pending { try persist(pending) }
        if failed { throw DisplayError.recovery }
        return skipped
    }

    public func stillOwnsChanges(connected: Set<String>? = nil) -> Bool {
        records.allSatisfy { id, record in
            if let connected, !connected.contains(id) { return true }
            guard let live = try? driver.read(id) else { return false }
            return record.owns(live)
        }
    }
}
