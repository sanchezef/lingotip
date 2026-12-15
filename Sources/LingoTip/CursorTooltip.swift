import AppKit

func runTooltipProbe() -> Int32 {
    let tooltip = CursorTooltip()
    return runControlTHotKey(activationPolicy: .accessory, actionDescription: "show a sample tooltip") {
        tooltip.show(
            "The meeting starts at nine tomorrow morning. Please prepare a brief update on your tasks.",
            near: NSEvent.mouseLocation
        )
    }
}

final class CursorTooltip {
    private let label = NSTextField(wrappingLabelWithString: "")
    private let cursorPosition: () -> NSPoint
    private var panel: NSPanel?
    private var hostedView: NSView?
    private var cursorMonitor: Timer?

    init(cursorPosition: @escaping () -> NSPoint = { NSEvent.mouseLocation }) {
        self.cursorPosition = cursorPosition
    }

    deinit {
        cursorMonitor?.invalidate()
    }

    func show(_ text: String, near cursor: NSPoint, hosting view: NSView? = nil, onCursorMoved: (() -> Void)? = nil) {
        let keepHosting = view != nil && onCursorMoved == nil
        let pointerMoved = cursorPosition() != cursor
        guard !pointerMoved || keepHosting else {
            hide()
            onCursorMoved?()
            return
        }
        let screens = NSScreen.screens
        guard let screen = screens.first(where: { $0.frame.contains(cursor) }) ?? NSScreen.main else { return }
        let visibleFrame = screen.visibleFrame
        let horizontalPadding: CGFloat = 14
        let verticalPadding: CGFloat = 11
        let textWidthLimit = min(320, visibleFrame.width - 2 * horizontalPadding)
        let textHeightLimit = visibleFrame.height - 2 * verticalPadding
        guard textWidthLimit > 0, textHeightLimit > 0 else { return }

        cursorMonitor?.invalidate()
        // Build the view before measuring it so the text field uses the final font and wrapping.
        let panel = self.panel ?? makePanel()
        self.panel = panel
        label.stringValue = text
        let fittingSize = label.sizeThatFits(NSSize(width: textWidthLimit, height: textHeightLimit))
        let textWidth = min(ceil(fittingSize.width), textWidthLimit)
        let textHeight = min(ceil(fittingSize.height), textHeightLimit)
        let size = NSSize(width: textWidth + 2 * horizontalPadding, height: textHeight + 2 * verticalPadding)
        panel.setFrame(TooltipPlacement.frame(near: cursor, size: size, within: visibleFrame), display: false)
        label.frame = NSRect(x: horizontalPadding, y: verticalPadding, width: textWidth, height: textHeight)
        hostedView?.removeFromSuperview()
        hostedView = view
        if let view, let background = panel.contentView {
            view.frame = background.bounds
            background.addSubview(view, positioned: .below, relativeTo: label)
        }
        panel.alphaValue = pointerMoved ? 0 : 1
        panel.orderFrontRegardless()
        guard !pointerMoved else { return }

        let monitor = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self, self.cursorPosition() != cursor else { return }
            if keepHosting {
                // Keep the SwiftUI session mounted until the draft translation completes.
                self.cursorMonitor?.invalidate()
                self.cursorMonitor = nil
                self.panel?.alphaValue = 0
                return
            }
            self.hide()
            onCursorMoved?()
        }
        cursorMonitor = monitor
        RunLoop.main.add(monitor, forMode: .common)
    }

    func hide() {
        cursorMonitor?.invalidate()
        cursorMonitor = nil
        panel?.orderOut(nil)
        hostedView?.removeFromSuperview()
        hostedView = nil
    }

    private func makePanel() -> NSPanel {
        let panel = TooltipPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isExcludedFromWindowsMenu = true

        let background = NSVisualEffectView()
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        let cornerRadius: CGFloat = 11
        let maskSide = 2 * cornerRadius + 1
        let materialMask = NSImage(size: NSSize(width: maskSide, height: maskSide), flipped: false) { rect in
            NSColor.white.withAlphaComponent(0.90).setFill()
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        materialMask.capInsets = NSEdgeInsets(top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius)
        materialMask.resizingMode = .stretch
        background.maskImage = materialMask

        label.font = .systemFont(ofSize: 14)
        label.textColor = .labelColor
        label.isSelectable = false
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 0
        label.cell?.truncatesLastVisibleLine = true
        background.addSubview(label)
        panel.contentView = background
        return panel
    }
}

private final class TooltipPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

enum TooltipPlacement {
    static func frame(near cursor: NSPoint, size: NSSize, within visibleFrame: NSRect) -> NSRect {
        let gap: CGFloat = 12
        let width = min(size.width, visibleFrame.width)
        let height = min(size.height, visibleFrame.height)
        let right = cursor.x + gap
        let below = cursor.y - gap - height
        let x = right + width <= visibleFrame.maxX ? right : cursor.x - gap - width
        let y = below >= visibleFrame.minY ? below : cursor.y + gap

        return NSRect(
            x: min(max(x, visibleFrame.minX), visibleFrame.maxX - width),
            y: min(max(y, visibleFrame.minY), visibleFrame.maxY - height),
            width: width,
            height: height
        )
    }
}
