import Foundation

/// Manages a single, short preview. The UI may close while this is running.
/// Never infer permission to keep a match from a timeout or app termination.
public final class Playback {
    public static let previewLength = 30.0
    private let session: DisplaySession
    private let save: (Profile) throws -> Void
    public private(set) var connected: Set<String>
    public private(set) var active: Profile?
    public private(set) var preview: Profile?
    private var deadline: TimeInterval?
    public private(set) var showingOriginal = false

    public init(session: DisplaySession, connected: Set<String>, save: @escaping (Profile) throws -> Void) {
        self.session = session
        self.connected = connected
        self.save = save
    }

    public var hasControl: Bool { active != nil || preview != nil }
    public var needsRecovery: Bool { !hasControl && !session.touched.isDisjoint(with: connected) }
    public var intact: Bool { session.stillOwnsChanges(connected: connected) }

    public func begin(_ profile: Profile, now: TimeInterval) throws {
        guard preview == nil, profile.matches(Array(connected)), !needsRecovery else { throw DisplayError.invalid }
        try session.transition(to: profile.adjustments, connected: connected, retainingOriginals: true)
        deadline = now + Self.previewLength
        preview = profile
    }

    public func remaining(at now: TimeInterval) -> Int {
        guard let deadline else { return 0 }
        return Int(max(0, min(Self.previewLength, ceil(deadline - now))))
    }

    public func compare() throws {
        guard let preview else { return }
        try session.transition(to: showingOriginal ? preview.adjustments : [:],
                               connected: connected, retainingOriginals: true)
        showingOriginal.toggle()
    }

    public func keep(now: TimeInterval) throws {
        guard let preview else { throw DisplayError.invalid }
        guard remaining(at: now) > 0 else {
            try cancel()
            throw DisplayError.expired
        }
        if showingOriginal { try compare() }
        guard intact else { throw DisplayError.conflict }
        do {
            try session.endComparison(keeping: Set(preview.adjustments.keys), connected: connected)
            try save(preview)
        } catch {
            try cancel()
            throw error
        }
        active = preview
        clearPreview()
    }

    public func expireIfNeeded(now: TimeInterval) throws {
        if preview != nil && remaining(at: now) == 0 { try cancel() }
    }

    public func cancel() throws {
        guard preview != nil else { return }
        do {
            try session.transition(to: active?.adjustments ?? [:], connected: connected)
            clearPreview()
        } catch {
            try stop(connected: connected)
            throw error
        }
    }

    public func resume(_ saved: Profile) throws {
        guard preview == nil, saved.matches(Array(connected)), !needsRecovery else { throw DisplayError.invalid }
        try session.transition(to: saved.adjustments, connected: connected)
        active = saved
    }

    public func stop(connected: Set<String>) throws {
        self.connected = connected
        clearPreview()
        active = nil
        let foreign = try session.restore(connected: connected)
        if !foreign.isEmpty { throw DisplayError.conflict }
    }

    private func clearPreview() {
        preview = nil
        showingOriginal = false
        deadline = nil
    }
}

public struct LocalFiles {
    public let folder: URL
    public init(folder: URL) { self.folder = folder }

    public func load<T: Decodable>(_ type: T.Type, file: String) throws -> T? {
        let url = folder.appendingPathComponent(file)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try PropertyListDecoder().decode(T.self, from: Data(contentsOf: url))
    }

    public func write<T: Encodable>(_ value: T, file: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let data = try PropertyListEncoder().encode(value)
        let destination = folder.appendingPathComponent(file)
        try data.write(to: destination, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
    }

    public func remove(_ file: String) throws {
        let destination = folder.appendingPathComponent(file)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
    }
}
