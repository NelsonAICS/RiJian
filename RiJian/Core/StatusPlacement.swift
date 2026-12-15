import Foundation

/// Coordinates are in AppKit screen points. On a MacBook the status item window
/// can be a point taller than the unobscured area, so compare the horizontal span.
struct StatusPlacement {
    static let name = "RiJian.Menu"
    static var key: String { "NSStatusItem Preferred Position " + name }
    static let startingDistance = 315.0
    static let recoveryDistance = 235.0

    static func fits(_ item: CGRect, screen: CGRect, rightArea: CGRect?) -> Bool {
        guard item.width > 0, item.height > 0,
            screen.contains(CGPoint(x: item.midX, y: item.midY)),
            abs(item.maxY - screen.maxY) <= 4
        else { return false }
        let usable = rightArea.flatMap { $0.isEmpty ? nil : $0 } ?? screen
        return item.minX >= usable.minX && item.maxX <= usable.maxX
    }
}
