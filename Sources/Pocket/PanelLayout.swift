import CoreGraphics

enum PanelLayout {
    /// The revealed menu bar may temporarily cover a display's visible frame.
    /// An unpositioned status button at launch can also have a zero frame.
    static func origin(size: CGSize, screen: CGRect, visible: CGRect, button: CGRect?) -> CGPoint {
        let anchor = button.flatMap { rect in
            !rect.isEmpty && rect.intersects(screen) && rect.midY > screen.midY ? rect : nil
        }
        let right = visible.maxX - size.width - 8
        let x = anchor.map { $0.midX - size.width / 2 } ?? right
        let top = min(visible.maxY, anchor?.minY ?? visible.maxY)
        return CGPoint(x: max(visible.minX + 8, min(x, right)).rounded(),
                       y: max(visible.minY, top - size.height - 6).rounded())
    }

    /// Use the actual camera-side area, including fractional point offsets.
    /// With no camera cutout, centre on the menu bar instead.
    struct Notch {
        let foot: CGPoint
        let size: CGFloat
        let baseline: CGFloat = 2

        init(screen: CGRect, visible: CGRect, rightArea: CGRect?, menuHeight: CGFloat) {
            let barHeight = max(screen.maxY - visible.maxY, menuHeight, 20)
            let strip = rightArea ?? CGRect(x: screen.minX, y: screen.maxY - barHeight,
                                            width: screen.width, height: barHeight)
            size = max(16, min(32, strip.height - 4))
            let x = rightArea == nil ? screen.midX : strip.minX + size / 2 + 5
            foot = CGPoint(x: x, y: strip.midY - size / 2)
        }
    }
}
