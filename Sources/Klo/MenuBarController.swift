import AppKit

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private unowned let manager: CaffeinateManager
    private var statusItem: NSStatusItem!
    private var menu: NSMenu!

    private var statusMenuItem: NSMenuItem!
    private var toggleMenuItem: NSMenuItem!
    private var durationItems: [NSMenuItem] = []
    private var optionItems: [NSMenuItem] = []
    private var displayTimer: Timer?
    private var iconTimer: Timer?

    private var animationTask: Task<Void, Never>?

    private enum IconState: Equatable { case on, counting, off }
    private var currentIconState: IconState = .off

    private var isDisplayIdle: Bool { manager.currentIdleTime() > 60 }

    init(caffeinateManager: CaffeinateManager) {
        self.manager = caffeinateManager
        super.init()
    }

    func setup() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu = NSMenu()
        menu.delegate = self
        buildMenu()
        statusItem.menu = menu

        currentIconState = desiredIconState()
        applyCurrentIconState()

        iconTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncIcon() }
        }

        manager.onStateChanged = { [weak self] in
            self?.syncIcon()
            self?.updateMenuItems()
        }
    }

    // MARK: - Icon state machine

    private func desiredIconState() -> IconState {
        guard manager.userEnabled && manager.isCaffeinating else { return .off }
        return isDisplayIdle ? .counting : .on
    }

    private func syncIcon() {
        let desired = desiredIconState()
        guard desired != currentIconState else { return }
        let previous = currentIconState
        currentIconState = desired
        switch (previous, desired) {
        case (.off, .on), (.off, .counting): animateTransition(turnOn: true)
        case (.on, .off), (.counting, .off): animateTransition(turnOn: false)
        default: applyCurrentIconState()
        }
    }

    private func applyCurrentIconState() {
        guard let button = statusItem.button else { return }
        let symbol: String
        switch currentIconState {
        case .on:       symbol = "lightbulb.fill"
        case .counting: symbol = "timer"
        case .off:      symbol = "lightbulb"
        }
        let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        img?.isTemplate = true
        button.image = img
    }

    private func flickerFrame(on: Bool) {
        guard let button = statusItem.button else { return }
        let img = NSImage(systemSymbolName: on ? "lightbulb.fill" : "lightbulb", accessibilityDescription: nil)
        img?.isTemplate = true
        button.image = img
    }

    private func animateTransition(turnOn: Bool) {
        animationTask?.cancel()
        animationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.applyCurrentIconState() } }
            if turnOn {
                let seq: [(Bool, UInt64)] = [(false,80),(true,80),(false,80),(true,80),(false,80),(true,160)]
                for (on, ms) in seq {
                    guard !Task.isCancelled else { return }
                    flickerFrame(on: on)
                    try? await Task.sleep(nanoseconds: ms * 1_000_000)
                }
            } else {
                let seq: [(Bool, UInt64)] = [(true,100),(false,70),(true,70),(false,0)]
                for (on, ms) in seq {
                    guard !Task.isCancelled else { return }
                    flickerFrame(on: on)
                    if ms > 0 { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
                }
            }
        }
    }

    // MARK: - Toggle pill image

    // Draws an iOS-style pill toggle: blue + knob-right when on, gray + knob-left when off.
    private static func makeToggleImage(on: Bool) -> NSImage {
        let w: CGFloat = 38, h: CGFloat = 22
        let img = NSImage(size: NSSize(width: w, height: h), flipped: false) { rect in
            // Pill track
            let track = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5),
                                     xRadius: h / 2, yRadius: h / 2)
            (on ? NSColor.controlAccentColor : NSColor(white: 0.55, alpha: 0.45)).setFill()
            track.fill()

            // White knob
            let pad: CGFloat = 2
            let d: CGFloat = h - pad * 2 - 1          // knob diameter
            let x: CGFloat = on ? w - d - pad - 0.5 : pad + 0.5
            NSColor.white.setFill()
            NSBezierPath(ovalIn: CGRect(x: x, y: pad + 0.5, width: d, height: d)).fill()
            return true
        }
        img.isTemplate = false
        return img
    }

    // Attributed title: label on the left, toggle pill right-aligned via a tab stop.
    private static func makeOptionTitle(_ label: String, on: Bool) -> NSAttributedString {
        let font = NSFont.menuFont(ofSize: 0)

        // Push content after the tab to the right edge of a ~220pt menu
        let style = NSMutableParagraphStyle()
        style.tabStops = [NSTextTab(textAlignment: .right, location: 220)]

        let result = NSMutableAttributedString(
            string: label + "\t",
            attributes: [.font: font, .paragraphStyle: style]
        )

        // Embed toggle as an inline text attachment
        let toggleImg = makeToggleImage(on: on)
        let attachment = NSTextAttachment()
        attachment.image = toggleImg
        // Vertically center relative to the text cap height
        let capH = font.capHeight
        let imgH = toggleImg.size.height
        attachment.bounds = CGRect(x: 0, y: (capH - imgH) / 2,
                                   width: toggleImg.size.width, height: imgH)

        let attachStr = NSMutableAttributedString(attachment: attachment)
        attachStr.addAttribute(.paragraphStyle, value: style,
                               range: NSRange(location: 0, length: attachStr.length))
        result.append(attachStr)
        return result
    }

    // MARK: - Menu

    private func buildMenu() {
        // Status line — no item.image; coloured text carries the indicator
        statusMenuItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        statusMenuItem.isEnabled = false
        refreshStatusMenuItem()
        menu.addItem(statusMenuItem)

        menu.addItem(.separator())

        // Caffeinate option toggles inline
        for flag in CaffeineFlag.allCases {
            let item = NSMenuItem(title: "", action: #selector(toggleFlagAction(_:)), keyEquivalent: "")
            item.representedObject = flag.rawValue
            item.target = self
            item.attributedTitle = Self.makeOptionTitle(flag.title, on: manager.isActive(flag))
            menu.addItem(item)
            optionItems.append(item)
        }

        menu.addItem(.separator())

        toggleMenuItem = NSMenuItem(title: toggleTitle(), action: #selector(toggleAction), keyEquivalent: "")
        toggleMenuItem.target = self
        menu.addItem(toggleMenuItem)

        let durationMenu = NSMenu()
        for (label, seconds) in CaffeinateManager.durations {
            let item = NSMenuItem(title: label, action: #selector(durationAction(_:)), keyEquivalent: "")
            item.representedObject = seconds as AnyObject
            item.target = self
            item.state = seconds == manager.idleThreshold ? .on : .off
            durationMenu.addItem(item)
            durationItems.append(item)
        }
        let durationItem = NSMenuItem(title: "Duration", action: nil, keyEquivalent: "")
        durationItem.submenu = durationMenu
        menu.addItem(durationItem)

        menu.addItem(.separator())

        let exitItem = NSMenuItem(title: "Exit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(exitItem)
    }

    private func updateMenuItems() {
        refreshStatusMenuItem()
        toggleMenuItem.title = toggleTitle()
        for item in durationItems {
            let s = item.representedObject as? TimeInterval ?? 0
            item.state = s == manager.idleThreshold ? .on : .off
        }
        for item in optionItems {
            guard let raw = item.representedObject as? String,
                  let flag = CaffeineFlag(rawValue: raw) else { continue }
            item.attributedTitle = Self.makeOptionTitle(flag.title, on: manager.isActive(flag))
        }
    }

    private func refreshStatusMenuItem() {
        let font = NSFont.menuFont(ofSize: 0)

        guard manager.userEnabled else {
            statusMenuItem.attributedTitle = NSAttributedString(string: "Status: Disabled",
                                                                attributes: [.font: font])
            return
        }
        guard manager.isCaffeinating else {
            statusMenuItem.attributedTitle = NSAttributedString(string: "Status: Paused",
                                                                attributes: [.font: font])
            return
        }

        let idle = manager.currentIdleTime()
        if idle > 60 {
            let remaining = max(0, manager.idleThreshold - idle)
            statusMenuItem.attributedTitle = NSAttributedString(
                string: "⏱  Turns off in \(formatDuration(remaining))",
                attributes: [.font: font]
            )
        } else {
            let str = NSMutableAttributedString(
                string: "●  ",
                attributes: [.foregroundColor: NSColor.systemGreen, .font: font]
            )
            str.append(NSAttributedString(string: "Keeping awake", attributes: [.font: font]))
            statusMenuItem.attributedTitle = str
        }
    }

    private func toggleTitle() -> String { manager.userEnabled ? "Disable" : "Enable" }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let h = Int(seconds) / 3600
        let m = (Int(seconds) % 3600) / 60
        let s = Int(seconds) % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    @objc private func toggleAction() { manager.toggle() }

    @objc private func toggleFlagAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let flag = CaffeineFlag(rawValue: raw) else { return }
        manager.toggle(flag: flag)
        sender.attributedTitle = Self.makeOptionTitle(flag.title, on: manager.isActive(flag))
    }

    @objc private func durationAction(_ sender: NSMenuItem) {
        guard let seconds = sender.representedObject as? TimeInterval else { return }
        manager.setDuration(seconds)
        for item in durationItems {
            let s = item.representedObject as? TimeInterval ?? 0
            item.state = s == manager.idleThreshold ? .on : .off
        }
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        updateMenuItems()
        displayTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshStatusMenuItem() }
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        displayTimer?.invalidate()
        displayTimer = nil
    }
}
