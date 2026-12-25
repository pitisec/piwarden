import CoreGraphics

/// Lets hover pick a palette row only after the pointer really moved.
///
/// Rows slide under a resting pointer when the palette opens, when the results change and when the arrow keys
/// scroll the list. AppKit reports those as hovers, so the row under the cursor took the selection without the
/// mouse moving. The palette holds the gate at the pointer's position then; the first hover that comes from
/// somewhere else opens it until the next hold.
struct PointerGate {
    /// The pointer's position at the last hold, while no move has opened the gate.
    private var heldAt: CGPoint?

    /// Closes the gate at the pointer's current position.
    mutating func hold(at point: CGPoint) { heldAt = point }

    /// Whether a hover with the pointer at `point` may select. Opens the gate once the pointer moved a point or more.
    mutating func allows(at point: CGPoint) -> Bool {
        guard let heldAt else { return true }
        guard hypot(point.x - heldAt.x, point.y - heldAt.y) >= 1 else { return false }
        self.heldAt = nil
        return true
    }
}
