import Foundation
import CoreGraphics

public enum WindowSnapAction: String, CaseIterable, Codable, Identifiable {
    // Halves
    case leftHalf
    case rightHalf
    case centerHalf
    case topHalf
    case bottomHalf

    // Quarters
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    // Thirds
    case leftThird
    case centerThird
    case rightThird
    case leftTwoThirds
    case centerTwoThirds
    case rightTwoThirds

    // Size & Restore
    case maximize
    case almostMaximize
    case maximizeHeight
    case makeLarger
    case makeSmaller
    case center
    case restore

    // Multi-Display
    case nextDisplay
    case previousDisplay

    public var id: String { rawValue }

    public var labelKey: String {
        switch self {
        case .leftHalf: return "win.left"
        case .rightHalf: return "win.right"
        case .centerHalf: return "win.center_half"
        case .topHalf: return "win.top"
        case .bottomHalf: return "win.bottom"
        case .topLeft: return "win.top_left"
        case .topRight: return "win.top_right"
        case .bottomLeft: return "win.bottom_left"
        case .bottomRight: return "win.bottom_right"
        case .leftThird: return "win.left_third"
        case .centerThird: return "win.center_third"
        case .rightThird: return "win.right_third"
        case .leftTwoThirds: return "win.left_two_thirds"
        case .centerTwoThirds: return "win.center_two_thirds"
        case .rightTwoThirds: return "win.right_two_thirds"
        case .maximize: return "win.maximize"
        case .almostMaximize: return "win.almost_maximize"
        case .maximizeHeight: return "win.max_height"
        case .makeLarger: return "win.make_larger"
        case .makeSmaller: return "win.make_smaller"
        case .center: return "win.center"
        case .restore: return "win.restore"
        case .nextDisplay: return "win.next_display"
        case .previousDisplay: return "win.prev_display"
        }
    }

    public var shortcutDisplay: String {
        switch self {
        case .leftHalf: return "⌥⌘←"
        case .rightHalf: return "⌥⌘→"
        case .topHalf: return "⌥⌘↑"
        case .bottomHalf: return "⌥⌘↓"
        case .topLeft: return "⌃⌘←"
        case .topRight: return "⌃⌘→"
        case .bottomLeft: return "⌃⇧⌘←"
        case .bottomRight: return "⌃⇧⌘→"
        case .maximize: return "⌥⌘F"
        case .maximizeHeight: return "⌃⌥⇧↑"
        case .makeLarger: return "⌃⌥⇧→"
        case .makeSmaller: return "⌃⌥⇧←"
        case .center: return "⌥⌘C"
        case .restore: return "⌃⌥⌫"
        case .nextDisplay: return "⌃⌥⌘→"
        case .previousDisplay: return "⌃⌥⌘←"
        case .centerHalf, .leftThird, .centerThird, .rightThird,
             .leftTwoThirds, .centerTwoThirds, .rightTwoThirds,
             .almostMaximize:
            return ""
        }
    }

    public var symbolName: String {
        switch self {
        case .leftHalf: return "rectangle.lefthalf.filled"
        case .rightHalf: return "rectangle.righthalf.filled"
        case .centerHalf: return "rectangle.center.inset.filled"
        case .topHalf: return "rectangle.tophalf.filled"
        case .bottomHalf: return "rectangle.bottomhalf.filled"
        case .topLeft: return "rectangle.inset.topleft.filled"
        case .topRight: return "rectangle.inset.topright.filled"
        case .bottomLeft: return "rectangle.inset.bottomleft.filled"
        case .bottomRight: return "rectangle.inset.bottomright.filled"
        case .leftThird: return "rectangle.split.3x1"
        case .centerThird: return "rectangle.split.3x1"
        case .rightThird: return "rectangle.split.3x1"
        case .leftTwoThirds: return "uiwindow.split.2x1"
        case .centerTwoThirds: return "rectangle.center.inset.filled"
        case .rightTwoThirds: return "uiwindow.split.2x1"
        case .maximize: return "rectangle.fill"
        case .almostMaximize: return "rectangle.inset.filled"
        case .maximizeHeight: return "arrow.up.and.down.square"
        case .makeLarger: return "plus.square"
        case .makeSmaller: return "minus.square"
        case .center: return "dot.square"
        case .restore: return "arrow.uturn.backward.square"
        case .nextDisplay: return "display.and.arrow.down"
        case .previousDisplay: return "display"
        }
    }
}

public struct KeyModifierMask: OptionSet, Equatable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let control = KeyModifierMask(rawValue: 1 << 0)
    public static let option  = KeyModifierMask(rawValue: 1 << 1)
    public static let shift   = KeyModifierMask(rawValue: 1 << 2)
    public static let command = KeyModifierMask(rawValue: 1 << 3)
}

/// 1-to-1 Rectangle keyboard shortcut matcher (macOS virtual keyCodes).
public enum RectangleShortcutMatcher {
    public static func match(keyCode: UInt16, modifiers: KeyModifierMask) -> WindowSnapAction? {
        switch modifiers {
        case [.option, .command]:
            switch keyCode {
            case 123: return .leftHalf       // ←
            case 124: return .rightHalf      // →
            case 126: return .topHalf        // ↑
            case 125: return .bottomHalf     // ↓
            case 3:   return .maximize       // F
            case 8:   return .center         // C
            default: return nil
            }
        case [.control, .command]:
            switch keyCode {
            case 123: return .topLeft        // ←
            case 124: return .topRight       // →
            default: return nil
            }
        case [.control, .shift, .command]:
            switch keyCode {
            case 123: return .bottomLeft     // ←
            case 124: return .bottomRight    // →
            default: return nil
            }
        case [.control, .option, .shift]:
            switch keyCode {
            case 126: return .maximizeHeight // ↑
            case 124: return .makeLarger     // →
            case 123: return .makeSmaller    // ←
            default: return nil
            }
        case [.control, .option]:
            switch keyCode {
            case 51:  return .restore        // Delete / Backspace
            default: return nil
            }
        case [.control, .option, .command]:
            switch keyCode {
            case 124: return .nextDisplay    // →
            case 123: return .previousDisplay // ←
            default: return nil
            }
        default:
            return nil
        }
    }
}

public enum WindowSnapCalculator {
    /// Calculates the target frame in AppKit coordinates (origin at bottom-left of primary screen).
    public static func appKitFrame(
        for action: WindowSnapAction,
        in visibleFrame: CGRect,
        currentFrame: CGRect? = nil,
        gap: CGFloat = 0
    ) -> CGRect {
        let inset = visibleFrame.insetBy(dx: gap, dy: gap)
        let x = inset.minX
        let y = inset.minY
        let w = inset.width
        let h = inset.height

        let halfW = floor(w / 2.0)
        let halfH = floor(h / 2.0)
        let thirdW = floor(w / 3.0)
        let twoThirdW = floor(w * 2.0 / 3.0)

        switch action {
        case .leftHalf:
            return CGRect(x: x, y: y, width: halfW, height: h)
        case .rightHalf:
            return CGRect(x: x + halfW, y: y, width: w - halfW, height: h)
        case .centerHalf:
            return CGRect(x: x + floor((w - halfW) / 2.0), y: y, width: halfW, height: h)
        case .topHalf:
            return CGRect(x: x, y: y + halfH, width: w, height: h - halfH)
        case .bottomHalf:
            return CGRect(x: x, y: y, width: w, height: halfH)
        case .topLeft:
            return CGRect(x: x, y: y + halfH, width: halfW, height: h - halfH)
        case .topRight:
            return CGRect(x: x + halfW, y: y + halfH, width: w - halfW, height: h - halfH)
        case .bottomLeft:
            return CGRect(x: x, y: y, width: halfW, height: halfH)
        case .bottomRight:
            return CGRect(x: x + halfW, y: y, width: w - halfW, height: halfH)
        case .leftThird:
            return CGRect(x: x, y: y, width: thirdW, height: h)
        case .centerThird:
            return CGRect(x: x + thirdW, y: y, width: thirdW, height: h)
        case .rightThird:
            return CGRect(x: x + thirdW * 2, y: y, width: w - thirdW * 2, height: h)
        case .leftTwoThirds:
            return CGRect(x: x, y: y, width: twoThirdW, height: h)
        case .centerTwoThirds:
            return CGRect(x: x + floor((w - twoThirdW) / 2.0), y: y, width: twoThirdW, height: h)
        case .rightTwoThirds:
            return CGRect(x: x + (w - twoThirdW), y: y, width: twoThirdW, height: h)
        case .maximize:
            return inset
        case .almostMaximize:
            let cw = floor(w * 0.90)
            let ch = floor(h * 0.90)
            return CGRect(x: x + floor((w - cw) / 2.0), y: y + floor((h - ch) / 2.0), width: cw, height: ch)
        case .maximizeHeight:
            let base = currentFrame ?? CGRect(x: x + floor((w - halfW) / 2.0), y: y, width: halfW, height: h)
            let cw = min(base.width, w)
            let cx = max(x, min(base.minX, x + w - cw))
            return CGRect(x: cx, y: y, width: cw, height: h)
        case .makeLarger:
            let base = currentFrame ?? inset.insetBy(dx: w * 0.14, dy: h * 0.11)
            let dw = floor(w * 0.08)
            let dh = floor(h * 0.08)
            let newW = min(w, base.width + dw)
            let newH = min(h, base.height + dh)
            let newX = max(x, min(base.midX - newW / 2.0, x + w - newW))
            let newY = max(y, min(base.midY - newH / 2.0, y + h - newH))
            return CGRect(x: floor(newX), y: floor(newY), width: newW, height: newH)
        case .makeSmaller:
            let base = currentFrame ?? inset
            let dw = floor(w * 0.08)
            let dh = floor(h * 0.08)
            let minW = min(320, w)
            let minH = min(240, h)
            let newW = max(minW, base.width - dw)
            let newH = max(minH, base.height - dh)
            let newX = max(x, min(base.midX - newW / 2.0, x + w - newW))
            let newY = max(y, min(base.midY - newH / 2.0, y + h - newH))
            return CGRect(x: floor(newX), y: floor(newY), width: newW, height: newH)
        case .center:
            let baseSize = currentFrame?.size ?? CGSize(width: floor(w * 0.72), height: floor(h * 0.78))
            let cw = min(w, baseSize.width)
            let ch = min(h, baseSize.height)
            return CGRect(x: x + floor((w - cw) / 2.0), y: y + floor((h - ch) / 2.0), width: cw, height: ch)
        case .restore, .nextDisplay, .previousDisplay:
            return currentFrame ?? inset
        }
    }

    /// Maps a window frame proportionally from one display's visibleFrame to another display's visibleFrame.
    public static func moveFrameBetweenDisplays(
        currentFrame: CGRect,
        fromVisible: CGRect,
        toVisible: CGRect
    ) -> CGRect {
        let srcW = max(1, fromVisible.width)
        let srcH = max(1, fromVisible.height)
        let relX = (currentFrame.minX - fromVisible.minX) / srcW
        let relY = (currentFrame.minY - fromVisible.minY) / srcH
        let relW = min(1.0, currentFrame.width / srcW)
        let relH = min(1.0, currentFrame.height / srcH)

        let newW = floor(toVisible.width * relW)
        let newH = floor(toVisible.height * relH)
        let rawX = toVisible.minX + floor(toVisible.width * relX)
        let rawY = toVisible.minY + floor(toVisible.height * relY)
        let clampedX = max(toVisible.minX, min(rawX, toVisible.maxX - newW))
        let clampedY = max(toVisible.minY, min(rawY, toVisible.maxY - newH))
        return CGRect(x: clampedX, y: clampedY, width: newW, height: newH)
    }

    /// Converts an AppKit bottom-left coordinate frame into Accessibility (AXUIElement) top-left coordinates.
    public static func axFrame(fromAppKit rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        let axY = primaryScreenHeight - rect.maxY
        return CGRect(x: rect.minX, y: axY, width: rect.width, height: rect.height)
    }

    /// Converts an Accessibility (AXUIElement) top-left coordinate frame into AppKit bottom-left coordinates.
    public static func appKitFrame(fromAX rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        let appKitY = primaryScreenHeight - rect.maxY
        return CGRect(x: rect.minX, y: appKitY, width: rect.width, height: rect.height)
    }

    /// Convenience helper combining snap geometry and AppKit->AX coordinate conversion.
    public static func axSnapFrame(
        for action: WindowSnapAction,
        visibleFrame: CGRect,
        primaryScreenHeight: CGFloat,
        currentFrame: CGRect? = nil,
        gap: CGFloat = 0
    ) -> CGRect {
        let target = appKitFrame(for: action, in: visibleFrame, currentFrame: currentFrame, gap: gap)
        return axFrame(fromAppKit: target, primaryScreenHeight: primaryScreenHeight)
    }

    /// Detects an edge snap zone from a cursor position in AppKit screen coordinates.
    public static func edgeSnapAction(for point: CGPoint, in screenFrame: CGRect, threshold: CGFloat = 18) -> WindowSnapAction? {
        let nearLeft = point.x <= screenFrame.minX + threshold
        let nearRight = point.x >= screenFrame.maxX - threshold
        let nearTop = point.y >= screenFrame.maxY - threshold
        let nearBottom = point.y <= screenFrame.minY + threshold

        if nearLeft && nearTop { return .topLeft }
        if nearRight && nearTop { return .topRight }
        if nearLeft && nearBottom { return .bottomLeft }
        if nearRight && nearBottom { return .bottomRight }
        if nearLeft { return .leftHalf }
        if nearRight { return .rightHalf }
        if nearTop { return .maximize }
        return nil
    }
}
