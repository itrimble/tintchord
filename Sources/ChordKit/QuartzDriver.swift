import ColorSync
import CoreGraphics
import Foundation

public final class QuartzDriver: DisplayDriver {
    public init() {}

    public static func identifier(_ screen: CGDirectDisplayID) -> String? {
        let uuid = CGDisplayCreateUUIDFromDisplayID(screen).takeRetainedValue()
        return CFUUIDCreateString(nil, uuid) as String
    }

    private func screen(for key: String) throws -> CGDirectDisplayID {
        var available = [CGDirectDisplayID](repeating: 0, count: 64)
        var count: UInt32 = 0
        let status = CGGetActiveDisplayList(UInt32(available.count), &available, &count)
        guard status == .success else { throw DisplayError.unavailable }
        let matches = available.prefix(Int(count)).filter { Self.identifier($0) == key }
        guard matches.count == 1, let screen = matches.first, CGDisplayIsInMirrorSet(screen) == 0
        else { throw DisplayError.unavailable }
        return screen
    }

    public func read(_ id: String) throws -> Curves {
        let display = try screen(for: id)
        let capacity = CGDisplayGammaTableCapacity(display)
        guard (2...65_536).contains(capacity) else { throw DisplayError.unsupported }
        var red = [Float](repeating: 0, count: Int(capacity)), green = red, blue = red
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(display, capacity, &red, &green, &blue, &count) == .success,
              count >= 2, count <= capacity else { throw DisplayError.unsupported }
        let n = Int(count)
        let result = Curves(Array(red.prefix(n)), Array(green.prefix(n)), Array(blue.prefix(n)))
        guard result.valid else { throw DisplayError.invalid }
        return result
    }

    public func write(_ table: Curves, to id: String) throws {
        let display = try screen(for: id)
        guard table.valid, Int(CGDisplayGammaTableCapacity(display)) >= table.red.count else {
            throw DisplayError.invalid
        }
        guard CGSetDisplayTransferByTable(display, UInt32(table.red.count), table.red, table.green, table.blue) == .success
        else { throw DisplayError.rejected }
    }
}
