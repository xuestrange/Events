import Foundation

/// The only top-level window is the status item's popover. All calendar
/// actions share this size and present their content within its bounds.
enum PanelGeometry {
    static func monthSize(screen: CGRect) -> CGSize {
        CGSize(width: floor(min(994, screen.width - 56)), height: floor(min(722, screen.height - 52)))
    }

    static func editorSize(in month: CGSize) -> CGSize {
        CGSize(width: min(440, month.width - 40), height: min(564, month.height - 40))
    }
}
