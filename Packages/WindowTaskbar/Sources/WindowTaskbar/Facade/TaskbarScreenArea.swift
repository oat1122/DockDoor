import CoreGraphics

public struct TaskbarScreenArea: Equatable {
    public let displayID: CGDirectDisplayID
    /// The bar and the button beside it; empty while they are hidden.
    public let coveredFrames: [CGRect]
    public let reservedThickness: CGFloat

    static func reservedThickness(bottomGap: CGFloat, barHeight: CGFloat, clearance: CGFloat, autoHides: Bool) -> CGFloat {
        autoHides ? 0 : bottomGap + barHeight + clearance
    }
}
