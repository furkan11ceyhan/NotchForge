import Foundation
import AppKit

public struct NotchGeometry: Equatable {
    public let screenFrame: CGRect
    public let windowFrame: CGRect
    public let notchWidth: CGFloat
    public let notchHeight: CGFloat
    public let hasPhysicalNotch: Bool
    public let topInset: CGFloat

    public static func resolve(
        mode: IslandScreenMode,
        widthOffset: CGFloat = 0,
        heightOffset: CGFloat = 0
    ) -> NotchGeometry {
        let screen = targetScreen(mode: mode)
        return resolve(for: screen, widthOffset: widthOffset, heightOffset: heightOffset)
    }

    public static func targetScreen(mode: IslandScreenMode) -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }

        switch mode {
        case .builtIn:
            if let notched = screens.first(where: { $0.safeAreaInsets.top > 0 }) {
                return notched
            }
            if let builtIn = screens.first(where: { isBuiltIn($0) }) {
                return builtIn
            }
            return screens.first
        case .active:
            let mouse = NSEvent.mouseLocation
            return screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main ?? screens.first
        case .primary:
            return screens.first
        }
    }

    public static func resolve(
        for screen: NSScreen?,
        widthOffset: CGFloat = 0,
        heightOffset: CGFloat = 0
    ) -> NotchGeometry {
        guard let screen = screen else {
            return NotchGeometry(
                screenFrame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                windowFrame: CGRect(x: 420, y: 600, width: 600, height: 300),
                notchWidth: 200,
                notchHeight: 32,
                hasPhysicalNotch: false,
                topInset: 6
            )
        }

        let frame = screen.frame
        let safeTop = screen.safeAreaInsets.top
        let hasNotch = safeTop > 0

        let rawWidth: CGFloat
        let rawHeight: CGFloat
        let topInset: CGFloat

        if hasNotch,
           let leftArea = screen.auxiliaryTopLeftArea,
           let rightArea = screen.auxiliaryTopRightArea,
           frame.width > leftArea.width + rightArea.width {
            rawWidth = max(160, frame.width - leftArea.width - rightArea.width)
            rawHeight = max(28, safeTop)
            topInset = 0
        } else if hasNotch {
            rawWidth = 192
            rawHeight = max(28, safeTop)
            topInset = 0
        } else {
            rawWidth = 196
            rawHeight = 30
            topInset = 6
        }

        let notchWidth = max(140, rawWidth + widthOffset)
        let notchHeight = max(24, rawHeight + heightOffset)

        // Transparent overlay panel large enough for the expanded Dynamic Island.
        let panelWidth: CGFloat = 580
        let panelHeight: CGFloat = 310
        let panelX = frame.midX - panelWidth / 2.0
        let panelY = frame.maxY - panelHeight

        return NotchGeometry(
            screenFrame: frame,
            windowFrame: CGRect(x: panelX, y: panelY, width: panelWidth, height: panelHeight),
            notchWidth: notchWidth,
            notchHeight: notchHeight,
            hasPhysicalNotch: hasNotch,
            topInset: topInset
        )
    }

    private static func isBuiltIn(_ screen: NSScreen) -> Bool {
        guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return false
        }
        return CGDisplayIsBuiltin(num.uint32Value) != 0
    }
}
