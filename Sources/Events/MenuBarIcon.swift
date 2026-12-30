import AppKit

/// A single tintable mark for the status item and its Settings preview.
@MainActor
enum MenuBarIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(CGColor(gray: 0, alpha: 1))

            // Borrow the three staggered entries from the app icon. The bullets
            // and bars occupy 16 by 14 points, centered in the status item.
            for (y, length): (CGFloat, CGFloat) in [(14.5, 11), (9, 7), (3.5, 9)] {
                context.addEllipse(in: CGRect(x: 1, y: y - 1.5, width: 3, height: 3))
                let bar = CGRect(x: 6, y: y - 1, width: length, height: 2)
                context.addPath(CGPath(roundedRect: bar, cornerWidth: 1, cornerHeight: 1, transform: nil))
            }
            context.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Events"
        return image
    }()
}
