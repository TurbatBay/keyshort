import AppKit
import ApplicationServices
import CoreGraphics

private enum KeyCode: Int {
    case escape = 53
    case one = 18
    case two = 19
    case three = 20
}

private enum KeyButtonAction: Int {
    case escape
    case one
    case two
    case three
    case exclamation
    case atSign
    case numberSign

    var title: String {
        switch self {
        case .escape: return "Esc"
        case .one: return "1"
        case .two: return "2"
        case .three: return "3"
        case .exclamation: return "!"
        case .atSign: return "@"
        case .numberSign: return "#"
        }
    }

    var keyCode: KeyCode {
        switch self {
        case .escape: return .escape
        case .one, .exclamation: return .one
        case .two, .atSign: return .two
        case .three, .numberSign: return .three
        }
    }

    var flags: CGEventFlags {
        switch self {
        case .exclamation, .atSign, .numberSign:
            return .maskShift
        case .escape, .one, .two, .three:
            return []
        }
    }
}

private enum DockEdge: String {
    case left
    case right
    case top
    case bottom
}

private func clamped(_ value: CGFloat, min minValue: CGFloat, max maxValue: CGFloat) -> CGFloat {
    Swift.min(Swift.max(value, minValue), maxValue)
}

private final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class DragHandleView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        NSColor.separatorColor.withAlphaComponent(0.85).setFill()

        let dotSize: CGFloat = 3
        let gap: CGFloat = 4
        let totalHeight = dotSize * 3 + gap * 2
        let startX = (bounds.width - dotSize) / 2
        let startY = (bounds.height - totalHeight) / 2

        for index in 0..<3 {
            let y = startY + CGFloat(index) * (dotSize + gap)
            let rect = NSRect(x: startX, y: y, width: dotSize, height: dotSize)
            NSBezierPath(ovalIn: rect).fill()
        }
    }
}

private final class ResizeGripView: NSView {
    var onBeginResize: (() -> Void)?
    var onResize: ((CGFloat, CGFloat) -> Void)?
    var onEndResize: (() -> Void)?

    private var startScreenPoint: NSPoint?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func mouseDown(with event: NSEvent) {
        startScreenPoint = NSEvent.mouseLocation
        onBeginResize?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let startScreenPoint else {
            return
        }

        let currentPoint = NSEvent.mouseLocation
        onResize?(currentPoint.x - startScreenPoint.x, currentPoint.y - startScreenPoint.y)
    }

    override func mouseUp(with event: NSEvent) {
        startScreenPoint = nil
        onEndResize?()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let path = NSBezierPath()
        path.lineWidth = 1.4
        NSColor.separatorColor.withAlphaComponent(0.9).setStroke()

        for offset in stride(from: CGFloat(5), through: CGFloat(13), by: CGFloat(4)) {
            path.move(to: NSPoint(x: bounds.maxX - offset, y: 3))
            path.line(to: NSPoint(x: bounds.maxX - 3, y: offset))
        }

        path.stroke()
    }

}

private final class KeyButton: NSButton {
    private var trackingArea: NSTrackingArea?
    private var isHovering = false
    private var isFlashing = false

    var normalBackground = NSColor.controlBackgroundColor
    var hoverBackground = NSColor.selectedControlColor.withAlphaComponent(0.18)
    var pressedBackground = NSColor.selectedControlColor.withAlphaComponent(0.35)

    override var isHighlighted: Bool {
        didSet { updateAppearance() }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let trackingArea {
            removeTrackingArea(trackingArea)
        }

        let options: NSTrackingArea.Options = [.activeAlways, .mouseEnteredAndExited, .inVisibleRect]
        let area = NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil)
        trackingArea = area
        addTrackingArea(area)
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
        updateAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
        updateAppearance()
    }

    func flash() {
        isFlashing = true
        updateAppearance()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.isFlashing = false
            self?.updateAppearance()
        }
    }

    private func configure() {
        isBordered = false
        bezelStyle = .regularSquare
        setButtonType(.momentaryChange)
        focusRingType = .none
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.65).cgColor
        layer?.masksToBounds = true
        updateAppearance()
    }

    private func updateAppearance() {
        let background: NSColor
        if isHighlighted || isFlashing {
            background = pressedBackground
        } else if isHovering {
            background = hoverBackground
        } else {
            background = normalBackground
        }

        layer?.backgroundColor = background.cgColor
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private static let defaultExpandedSize = NSSize(width: 418, height: 58)
    private static let collapsedSize = NSSize(width: 86, height: 46)
    private static let minExpandedSize = NSSize(width: 360, height: 50)
    private static let maxExpandedSize = NSSize(width: 760, height: 92)
    private static let fallbackVisibleFrame = NSRect(x: 0, y: 0, width: 1200, height: 800)

    private var panel: FloatingPanel?
    private var lastTargetApplication: NSRunningApplication?
    private var rootView: NSVisualEffectView?
    private var expandedStack: NSStackView?
    private var collapsedButton: KeyButton?
    private var resizeGrip: ResizeGripView?
    private var handleHeightConstraint: NSLayoutConstraint?
    private var keyButtonHeightConstraints: [NSLayoutConstraint] = []
    private var collapseMenuItem: NSMenuItem?
    private var dockMenuItem: NSMenuItem?
    private var expandedSize: NSSize
    private var isCollapsed: Bool
    private var isDocked: Bool
    private var dockEdge: DockEdge?
    private var isApplyingFrameChange = false
    private var isResizing = false
    private var resizeStartFrame: NSRect?
    private var dockSnapWorkItem: DispatchWorkItem?

    override init() {
        let defaults = UserDefaults.standard

        if defaults.object(forKey: "panelExpandedWidth") != nil,
           defaults.object(forKey: "panelExpandedHeight") != nil {
            expandedSize = NSSize(
                width: clamped(
                    CGFloat(defaults.double(forKey: "panelExpandedWidth")),
                    min: AppDelegate.minExpandedSize.width,
                    max: AppDelegate.maxExpandedSize.width
                ),
                height: clamped(
                    CGFloat(defaults.double(forKey: "panelExpandedHeight")),
                    min: AppDelegate.minExpandedSize.height,
                    max: AppDelegate.maxExpandedSize.height
                )
            )
        } else {
            expandedSize = AppDelegate.defaultExpandedSize
        }

        isCollapsed = defaults.bool(forKey: "panelIsCollapsed")
        isDocked = defaults.bool(forKey: "panelIsDocked")

        if let rawEdge = defaults.string(forKey: "panelDockEdge") {
            dockEdge = DockEdge(rawValue: rawEdge)
        }

        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        rememberFrontmostApplication()
        observeApplicationActivation()
        makePanel()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func windowDidMove(_ notification: Notification) {
        persistOrigin()

        guard isDocked, !isApplyingFrameChange, !isResizing else {
            return
        }

        scheduleDockSnap()
    }

    func menuWillOpen(_ menu: NSMenu) {
        collapseMenuItem?.title = isCollapsed ? "Expand" : "Collapse"
        dockMenuItem?.state = isDocked ? .on : .off
    }

    @objc private func sendKeyFromButton(_ sender: KeyButton) {
        guard let action = KeyButtonAction(rawValue: sender.tag) else { return }

        guard accessibilityIsTrusted(prompt: false) else {
            requestAccessibilityPermission()
            return
        }

        sender.flash()

        let target = lastTargetApplication
        target?.activate(options: [.activateIgnoringOtherApps])

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            self.postKey(action.keyCode, flags: action.flags, target: target)
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func toggleCollapse() {
        setCollapsed(!isCollapsed, animated: true)
    }

    @objc private func toggleDocking() {
        isDocked.toggle()
        UserDefaults.standard.set(isDocked, forKey: "panelIsDocked")

        if isDocked {
            dockToNearestEdge(animated: true)
        } else {
            dockSnapWorkItem?.cancel()
        }
    }

    @objc private func snapToNearestEdge() {
        isDocked = true
        UserDefaults.standard.set(true, forKey: "panelIsDocked")
        dockToNearestEdge(animated: true)
    }

    @objc private func resetSize() {
        expandedSize = AppDelegate.defaultExpandedSize
        persistExpandedSize()

        if !isCollapsed {
            setPanelSize(expandedSize, animated: true)
        }
    }

    @objc private func showPermissionStatus() {
        let trusted = accessibilityIsTrusted(prompt: false)

        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = trusted ? "KeyShort has Accessibility permission" : "KeyShort needs Accessibility permission"
        alert.informativeText = trusted
            ? "macOS says KeyShort is allowed to send key presses."
            : "Open Accessibility settings and enable KeyShort. If it is already enabled, remove the old KeyShort row with the minus button, reopen this app, then enable it again."
        alert.alertStyle = trusted ? .informational : .warning
        alert.addButton(withTitle: trusted ? "OK" : "Open Settings")
        if !trusted {
            alert.addButton(withTitle: "Later")
        }

        let response = alert.runModal()
        if !trusted && response == .alertFirstButtonReturn {
            requestAccessibilityPermission()
            openAccessibilitySettings()
        }
    }

    @objc private func activeApplicationDidChange(_ notification: Notification) {
        rememberFrontmostApplication()
    }

    private func makePanel() {
        let initialFrame = initialFrame()
        let panel = FloatingPanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.delegate = self
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isMovableByWindowBackground = true

        let root = NSVisualEffectView(frame: NSRect(origin: .zero, size: initialFrame.size))
        root.autoresizingMask = [.width, .height]
        root.material = .hudWindow
        root.blendingMode = .behindWindow
        root.state = .active
        root.wantsLayer = true
        root.layer?.cornerRadius = 8
        root.layer?.borderWidth = 1
        root.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.5).cgColor
        root.layer?.masksToBounds = true
        let contextMenu = makeContextMenu()
        root.menu = contextMenu
        rootView = root

        let stack = NSStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.distribution = .fill
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)

        let handle = DragHandleView()
        handle.translatesAutoresizingMaskIntoConstraints = false
        handle.menu = contextMenu
        stack.addArrangedSubview(handle)
        let handleHeightConstraint = handle.heightAnchor.constraint(equalToConstant: controlHeight(for: initialFrame.size))
        self.handleHeightConstraint = handleHeightConstraint
        NSLayoutConstraint.activate([
            handle.widthAnchor.constraint(equalToConstant: 16),
            handleHeightConstraint
        ])

        let buttonStack = NSStackView()
        buttonStack.translatesAutoresizingMaskIntoConstraints = false
        buttonStack.orientation = .horizontal
        buttonStack.alignment = .centerY
        buttonStack.distribution = .fillEqually
        buttonStack.spacing = 8
        buttonStack.setHuggingPriority(.defaultLow, for: .horizontal)
        buttonStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        stack.addArrangedSubview(buttonStack)

        addButton(.escape, to: buttonStack, menu: contextMenu)
        addButton(.one, to: buttonStack, menu: contextMenu)
        addButton(.two, to: buttonStack, menu: contextMenu)
        addButton(.three, to: buttonStack, menu: contextMenu)
        addButton(.exclamation, to: buttonStack, menu: contextMenu)
        addButton(.atSign, to: buttonStack, menu: contextMenu)
        addButton(.numberSign, to: buttonStack, menu: contextMenu)

        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])
        expandedStack = stack

        let collapsedButton = KeyButton()
        collapsedButton.translatesAutoresizingMaskIntoConstraints = false
        collapsedButton.title = "123"
        collapsedButton.target = self
        collapsedButton.action = #selector(toggleCollapse)
        collapsedButton.menu = contextMenu
        collapsedButton.font = NSFont.monospacedSystemFont(ofSize: 16, weight: .bold)
        collapsedButton.normalBackground = NSColor.windowBackgroundColor.withAlphaComponent(0.86)
        collapsedButton.hoverBackground = NSColor.systemTeal.withAlphaComponent(0.22)
        collapsedButton.pressedBackground = NSColor.systemGreen.withAlphaComponent(0.35)
        root.addSubview(collapsedButton)
        NSLayoutConstraint.activate([
            collapsedButton.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 7),
            collapsedButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -7),
            collapsedButton.topAnchor.constraint(equalTo: root.topAnchor, constant: 7),
            collapsedButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -7)
        ])
        self.collapsedButton = collapsedButton

        let resizeGrip = ResizeGripView()
        resizeGrip.translatesAutoresizingMaskIntoConstraints = false
        resizeGrip.menu = contextMenu
        resizeGrip.onBeginResize = { [weak self] in
            self?.isResizing = true
            self?.resizeStartFrame = self?.panel?.frame
        }
        resizeGrip.onResize = { [weak self] deltaX, deltaY in
            self?.resizePanelBy(deltaX: deltaX, deltaY: deltaY)
        }
        resizeGrip.onEndResize = { [weak self] in
            self?.isResizing = false
            self?.resizeStartFrame = nil
            if self?.isDocked == true {
                self?.applyDockingToCurrentEdge(animated: false)
            }
        }
        root.addSubview(resizeGrip)
        NSLayoutConstraint.activate([
            resizeGrip.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -2),
            resizeGrip.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -2),
            resizeGrip.widthAnchor.constraint(equalToConstant: 18),
            resizeGrip.heightAnchor.constraint(equalToConstant: 18)
        ])
        self.resizeGrip = resizeGrip

        panel.contentView = root
        applyCollapsedVisibility()
        panel.orderFrontRegardless()
        self.panel = panel

        if isDocked {
            applyDockingToCurrentEdge(animated: false)
        }
    }

    private func addButton(_ action: KeyButtonAction, to stack: NSStackView, menu: NSMenu) {
        let button = KeyButton()
        button.translatesAutoresizingMaskIntoConstraints = false
        button.title = action.title
        button.tag = action.rawValue
        button.target = self
        button.action = #selector(sendKeyFromButton(_:))
        button.menu = menu
        button.normalBackground = NSColor.windowBackgroundColor.withAlphaComponent(0.82)
        button.hoverBackground = NSColor.systemTeal.withAlphaComponent(0.22)
        button.pressedBackground = NSColor.systemGreen.withAlphaComponent(0.35)
        button.font = NSFont.monospacedSystemFont(ofSize: 16, weight: .semibold)
        button.contentTintColor = .labelColor

        stack.addArrangedSubview(button)
        let heightConstraint = button.heightAnchor.constraint(equalToConstant: controlHeight(for: currentPanelSize()))
        keyButtonHeightConstraints.append(heightConstraint)
        NSLayoutConstraint.activate([heightConstraint])
    }

    private func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self

        let collapseItem = NSMenuItem(title: "Collapse", action: #selector(toggleCollapse), keyEquivalent: "")
        collapseItem.target = self
        menu.addItem(collapseItem)
        collapseMenuItem = collapseItem

        let dockItem = NSMenuItem(title: "Dock to Edge", action: #selector(toggleDocking), keyEquivalent: "")
        dockItem.target = self
        menu.addItem(dockItem)
        dockMenuItem = dockItem

        let snapItem = NSMenuItem(title: "Snap to Nearest Edge", action: #selector(snapToNearestEdge), keyEquivalent: "")
        snapItem.target = self
        menu.addItem(snapItem)

        let resetSizeItem = NSMenuItem(title: "Reset Size", action: #selector(resetSize), keyEquivalent: "")
        resetSizeItem.target = self
        menu.addItem(resetSizeItem)
        menu.addItem(.separator())

        let permissionItem = NSMenuItem(title: "Check Permission", action: #selector(showPermissionStatus), keyEquivalent: "")
        permissionItem.target = self
        menu.addItem(permissionItem)
        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit KeyShort", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        return menu
    }

    private func initialFrame() -> NSRect {
        let screenFrame = NSScreen.main?.visibleFrame ?? AppDelegate.fallbackVisibleFrame
        let size = currentPanelSize()

        let defaults = UserDefaults.standard
        let hasSavedOrigin = defaults.object(forKey: "panelOriginX") != nil &&
            defaults.object(forKey: "panelOriginY") != nil

        if hasSavedOrigin {
            let savedX = CGFloat(defaults.double(forKey: "panelOriginX"))
            let savedY = CGFloat(defaults.double(forKey: "panelOriginY"))
            let savedFrame = NSRect(origin: NSPoint(x: savedX, y: savedY), size: size)
            if screenFrame.insetBy(dx: -80, dy: -80).intersects(savedFrame) {
                return savedFrame
            }
        }

        let origin = NSPoint(
            x: screenFrame.maxX - size.width - 28,
            y: screenFrame.maxY - size.height - 72
        )
        return NSRect(origin: origin, size: size)
    }

    private func currentPanelSize() -> NSSize {
        isCollapsed ? AppDelegate.collapsedSize : expandedSize
    }

    private func controlHeight(for size: NSSize) -> CGFloat {
        clamped(size.height - 16, min: 34, max: 64)
    }

    private func applyCollapsedVisibility() {
        expandedStack?.isHidden = isCollapsed
        collapsedButton?.isHidden = !isCollapsed
        resizeGrip?.isHidden = isCollapsed
    }

    private func setCollapsed(_ collapsed: Bool, animated: Bool) {
        isCollapsed = collapsed
        UserDefaults.standard.set(collapsed, forKey: "panelIsCollapsed")
        applyCollapsedVisibility()
        setPanelSize(currentPanelSize(), animated: animated)
    }

    private func setPanelSize(_ size: NSSize, animated: Bool) {
        guard let panel else { return }

        updateControlHeights(for: size)

        let frame = adjustedFrame(from: panel.frame, to: size)
        setPanelFrame(frame, animated: animated)

        if !isCollapsed {
            expandedSize = size
            persistExpandedSize()
        }
    }

    private func resizePanelBy(deltaX: CGFloat, deltaY: CGFloat) {
        guard let panel, !isCollapsed else { return }

        let oldFrame = resizeStartFrame ?? panel.frame
        let newSize = NSSize(
            width: clamped(
                oldFrame.width + deltaX,
                min: AppDelegate.minExpandedSize.width,
                max: AppDelegate.maxExpandedSize.width
            ),
            height: clamped(
                oldFrame.height - deltaY,
                min: AppDelegate.minExpandedSize.height,
                max: AppDelegate.maxExpandedSize.height
            )
        )

        var frame = NSRect(origin: oldFrame.origin, size: newSize)
        let visibleFrame = visibleFrame(for: oldFrame)

        if isDocked, let edge = dockEdge {
            switch edge {
            case .left:
                frame.origin.x = visibleFrame.minX
                frame.origin.y = oldFrame.maxY - newSize.height
            case .right:
                frame.origin.x = visibleFrame.maxX - newSize.width
                frame.origin.y = oldFrame.maxY - newSize.height
            case .top:
                frame.origin.x = oldFrame.minX
                frame.origin.y = visibleFrame.maxY - newSize.height
            case .bottom:
                frame.origin.x = oldFrame.minX
                frame.origin.y = visibleFrame.minY
            }
        } else {
            frame.origin.y = oldFrame.maxY - newSize.height
        }

        frame = clampedFrame(frame, in: visibleFrame)
        updateControlHeights(for: newSize)
        setPanelFrame(frame, animated: false)

        expandedSize = newSize
        persistExpandedSize()
    }

    private func adjustedFrame(from frame: NSRect, to size: NSSize) -> NSRect {
        var nextFrame = frame
        nextFrame.size = size

        if isDocked {
            let edge = dockEdge ?? nearestDockEdge(for: frame)
            dockEdge = edge
            return dockedFrame(nextFrame, to: edge)
        }

        nextFrame.origin.y = frame.maxY - size.height
        return clampedFrame(nextFrame, in: visibleFrame(for: frame))
    }

    private func updateControlHeights(for size: NSSize) {
        let height = controlHeight(for: size)
        handleHeightConstraint?.constant = height
        keyButtonHeightConstraints.forEach { $0.constant = height }
    }

    private func scheduleDockSnap() {
        dockSnapWorkItem?.cancel()

        let item = DispatchWorkItem { [weak self] in
            self?.dockToNearestEdge(animated: true)
        }
        dockSnapWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: item)
    }

    private func dockToNearestEdge(animated: Bool) {
        guard let panel else { return }

        let edge = nearestDockEdge(for: panel.frame)
        dockEdge = edge
        persistDockPreferences()
        setPanelFrame(dockedFrame(panel.frame, to: edge), animated: animated)
    }

    private func applyDockingToCurrentEdge(animated: Bool) {
        guard let panel else { return }

        let edge = dockEdge ?? nearestDockEdge(for: panel.frame)
        dockEdge = edge
        persistDockPreferences()
        setPanelFrame(dockedFrame(panel.frame, to: edge), animated: animated)
    }

    private func nearestDockEdge(for frame: NSRect) -> DockEdge {
        let visibleFrame = visibleFrame(for: frame)
        let distances: [(DockEdge, CGFloat)] = [
            (.left, abs(frame.minX - visibleFrame.minX)),
            (.right, abs(visibleFrame.maxX - frame.maxX)),
            (.top, abs(visibleFrame.maxY - frame.maxY)),
            (.bottom, abs(frame.minY - visibleFrame.minY))
        ]

        return distances.min { $0.1 < $1.1 }?.0 ?? .right
    }

    private func dockedFrame(_ frame: NSRect, to edge: DockEdge) -> NSRect {
        let visibleFrame = visibleFrame(for: frame)
        var nextFrame = frame

        switch edge {
        case .left:
            nextFrame.origin.x = visibleFrame.minX
            nextFrame.origin.y = clamped(frame.midY - frame.height / 2, min: visibleFrame.minY, max: visibleFrame.maxY - frame.height)
        case .right:
            nextFrame.origin.x = visibleFrame.maxX - frame.width
            nextFrame.origin.y = clamped(frame.midY - frame.height / 2, min: visibleFrame.minY, max: visibleFrame.maxY - frame.height)
        case .top:
            nextFrame.origin.x = clamped(frame.midX - frame.width / 2, min: visibleFrame.minX, max: visibleFrame.maxX - frame.width)
            nextFrame.origin.y = visibleFrame.maxY - frame.height
        case .bottom:
            nextFrame.origin.x = clamped(frame.midX - frame.width / 2, min: visibleFrame.minX, max: visibleFrame.maxX - frame.width)
            nextFrame.origin.y = visibleFrame.minY
        }

        return clampedFrame(nextFrame, in: visibleFrame)
    }

    private func clampedFrame(_ frame: NSRect, in visibleFrame: NSRect) -> NSRect {
        var nextFrame = frame
        nextFrame.size.width = Swift.min(nextFrame.width, visibleFrame.width)
        nextFrame.size.height = Swift.min(nextFrame.height, visibleFrame.height)
        nextFrame.origin.x = clamped(nextFrame.origin.x, min: visibleFrame.minX, max: visibleFrame.maxX - nextFrame.width)
        nextFrame.origin.y = clamped(nextFrame.origin.y, min: visibleFrame.minY, max: visibleFrame.maxY - nextFrame.height)
        return nextFrame
    }

    private func visibleFrame(for frame: NSRect) -> NSRect {
        screen(for: frame)?.visibleFrame ?? NSScreen.main?.visibleFrame ?? AppDelegate.fallbackVisibleFrame
    }

    private func screen(for frame: NSRect) -> NSScreen? {
        NSScreen.screens.max { first, second in
            intersectionArea(first.visibleFrame, frame) < intersectionArea(second.visibleFrame, frame)
        } ?? NSScreen.main
    }

    private func intersectionArea(_ first: NSRect, _ second: NSRect) -> CGFloat {
        let intersection = first.intersection(second)
        guard !intersection.isNull else { return 0 }
        return intersection.width * intersection.height
    }

    private func setPanelFrame(_ frame: NSRect, animated: Bool) {
        guard let panel else { return }

        isApplyingFrameChange = true
        panel.setFrame(frame, display: true, animate: animated)
        isApplyingFrameChange = false
        persistOrigin()
    }

    private func persistOrigin() {
        guard let frame = panel?.frame else { return }

        let defaults = UserDefaults.standard
        defaults.set(frame.origin.x, forKey: "panelOriginX")
        defaults.set(frame.origin.y, forKey: "panelOriginY")
    }

    private func persistExpandedSize() {
        let defaults = UserDefaults.standard
        defaults.set(expandedSize.width, forKey: "panelExpandedWidth")
        defaults.set(expandedSize.height, forKey: "panelExpandedHeight")
    }

    private func persistDockPreferences() {
        let defaults = UserDefaults.standard
        defaults.set(isDocked, forKey: "panelIsDocked")

        if let dockEdge {
            defaults.set(dockEdge.rawValue, forKey: "panelDockEdge")
        } else {
            defaults.removeObject(forKey: "panelDockEdge")
        }
    }

    private func rememberFrontmostApplication() {
        guard let frontmost = NSWorkspace.shared.frontmostApplication else { return }

        if frontmost.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastTargetApplication = frontmost
        }
    }

    private func observeApplicationActivation() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeApplicationDidChange(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
    }

    private func postKey(_ keyCode: KeyCode, flags: CGEventFlags, target: NSRunningApplication?) {
        let source = CGEventSource(stateID: .hidSystemState)
        source?.localEventsSuppressionInterval = 0

        let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode.rawValue), keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode.rawValue), keyDown: false)

        down?.flags = flags
        up?.flags = flags

        if let target, !target.isTerminated {
            down?.postToPid(target.processIdentifier)
            up?.postToPid(target.processIdentifier)
        } else {
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        }
    }

    private func accessibilityIsTrusted(prompt: Bool) -> Bool {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    private func requestAccessibilityPermission() {
        _ = accessibilityIsTrusted(prompt: true)
    }

    private func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }

        NSWorkspace.shared.open(url)
    }
}

private let app = NSApplication.shared
private let delegate = AppDelegate()
app.delegate = delegate
app.run()
