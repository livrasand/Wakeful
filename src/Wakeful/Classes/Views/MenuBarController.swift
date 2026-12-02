//
//  MenuBarController.swift
//  Wakeful
//
//  Created by Dominic Rodemer on 11.11.25.
//

import Cocoa
import Combine
import SwiftUI

@MainActor
class MenuBarController: NSObject {
    private var statusItem: NSStatusItem?
    private var viewModel: WakefulViewModel
    private var preferencesWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    override init() {
        self.viewModel = WakefulViewModel()
        super.init()
        self.setupMenuBar()
        self.setupObservers()

        // Ensure icon reflects the current state after full initialization
        // This is important because ViewModel.init() might activate if "activate at launch" is enabled
        self.updateIcon()
    }

    func cleanup() {
        self.viewModel.deactivate()
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
    }

    private func setupMenuBar() {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        guard let button = statusItem?.button else { return }

        // Set up button actions (icon will be set after observers are configured)
        button.action = #selector(self.statusItemClicked(_:))
        button.target = self
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        button.setAccessibilityLabel("Wakeful")
        button.setAccessibilityIdentifier("MenuBarController.statusItem.button")
    }

    private func setupObservers() {
        self.viewModel.$isActive
            .sink { [weak self] _ in
                guard let self else { return }
                DispatchQueue.main.async {
                    self.updateIcon()
                }
            }
            .store(in: &self.cancellables)

        self.viewModel.$showPreferences
            .sink { [weak self] show in
                if show {
                    self?.showPreferencesWindow()
                }
            }
            .store(in: &self.cancellables)
    }

    private func updateIcon() {
        guard let button = statusItem?.button else { return }

        let symbolName = self.viewModel.isActive ? "moon.stars.fill" : "moon"
        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
            image.isTemplate = true
            button.image = image
        }

        if self.viewModel.isActive {
            button.setAccessibilityValue(NSLocalizedString(
                "Active, sleep prevented",
                tableName: "Accessibility",
                comment: "Accessibility value announced when Wakeful is preventing sleep"
            ))
        } else {
            button.setAccessibilityValue(NSLocalizedString(
                "Inactive, sleep allowed",
                tableName: "Accessibility",
                comment: "Accessibility value announced when Wakeful is not preventing sleep"
            ))
        }
    }

    @objc
    private func statusItemClicked(_: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else { return }

        if event.type == .rightMouseUp || (event.type == .leftMouseUp && event.modifierFlags.contains(.control)) {
            self.showContextMenu()
        } else {
            self.viewModel.toggleActive()
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()

        // Status info (only show if active)
        if self.viewModel.isActive, let timeString = viewModel.formattedTimeRemaining() {
            let infoItem = NSMenuItem(title: timeString, action: nil, keyEquivalent: "")
            infoItem.isEnabled = false
            infoItem.setAccessibilityIdentifier("MenuBarController.statusMenuItem")
            menu.addItem(infoItem)
            menu.addItem(NSMenuItem.separator())
        }

        // Duration options in submenu
        let activateForItem = NSMenuItem(
            title: String(localized: "Activate for"),
            action: nil,
            keyEquivalent: ""
        )
        activateForItem.setAccessibilityIdentifier("MenuBarController.activateForMenuItem")
        let submenu = NSMenu()

        var durations: [(String, Int)] = [
            (String(localized: "Indefinitely"), 0),
            (String(localized: "5 minutes"), 5),
            (String(localized: "10 minutes"), 10),
            (String(localized: "15 minutes"), 15),
            (String(localized: "30 minutes"), 30),
            (String(localized: "1 hour"), 60),
            (String(localized: "2 hours"), 120),
            (String(localized: "5 hours"), 300),
        ]

        #if DEBUG
        durations.insert((String(localized: "1 minute"), 1), at: 1)
        #endif

        for (title, minutes) in durations {
            let item = NSMenuItem(
                title: title,
                action: #selector(activateWithDuration(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.tag = minutes
            item.setAccessibilityLabel(String(
                format: NSLocalizedString(
                    "Activate: %@",
                    tableName: "Accessibility",
                    comment: "Accessibility label for a duration menu item, %@ is the duration"
                ),
                title
            ))
            item.setAccessibilityIdentifier("MenuBarController.durationMenuItem.\(minutes)")
            submenu.addItem(item)
        }

        activateForItem.submenu = submenu
        menu.addItem(activateForItem)

        menu.addItem(NSMenuItem.separator())

        // Preferences
        let prefsItem = NSMenuItem(
            title: String(localized: "Preferences..."),
            action: #selector(showPreferences(_:)),
            keyEquivalent: ","
        )
        prefsItem.target = self
        prefsItem.setAccessibilityIdentifier("MenuBarController.preferencesMenuItem")
        menu.addItem(prefsItem)

        // About
        let aboutItem = NSMenuItem(
            title: String(localized: "About Wakeful"),
            action: #selector(showAbout(_:)),
            keyEquivalent: ""
        )
        aboutItem.target = self
        aboutItem.setAccessibilityIdentifier("MenuBarController.aboutMenuItem")
        menu.addItem(aboutItem)

        menu.addItem(NSMenuItem.separator())

        // Quit
        let quitItem = NSMenuItem(
            title: String(localized: "Quit"),
            action: #selector(quit(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = self
        quitItem.setAccessibilityIdentifier("MenuBarController.quitMenuItem")
        menu.addItem(quitItem)

        self.statusItem?.menu = menu
        self.statusItem?.button?.performClick(nil)
        self.statusItem?.menu = nil
    }

    @objc
    private func activateWithDuration(_ sender: NSMenuItem) {
        let minutes = sender.tag
        let seconds = minutes > 0 ? TimeInterval(minutes * 60) : 0
        self.viewModel.activate(withTimeout: seconds)
    }

    @objc
    private func showPreferences(_: Any?) {
        self.showPreferencesWindow()
    }

    private func showPreferencesWindow() {
        if self.preferencesWindow == nil {
            let contentView = PreferencesView(viewModel: viewModel)
            let hostingController = NSHostingController(rootView: contentView)

            let window = NSWindow(contentViewController: hostingController)
            window.title = String(localized: "Welcome to Wakeful")
            window.styleMask = [.titled, .closable]
            window.setContentSize(NSSize(width: 640, height: 420))
            window.center()
            window.isReleasedWhenClosed = false

            self.preferencesWindow = window
        }

        guard let window = self.preferencesWindow else { return }
        self.present(window)
    }

    @objc
    private func showAbout(_: Any?) {
        let credits =
            String(
                localized: "© 2006 Tomas Franzén\n© 2018 Michael Jones\n© 2022 Dominic Rodemer\n© 2026 livrasand\n\nSource code:\nhttps://github.com/livrasand/Wakeful"
            )

        let existingWindows = Set(NSApp.windows)
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: credits),
        ])

        // Elevate the freshly created about panel so it isn't hidden behind the
        // frontmost app while the (asynchronous) activation request is pending.
        if let aboutWindow = NSApp.windows.first(where: { !existingWindows.contains($0) }) {
            self.lift(aboutWindow)
        }
    }

    /// Menu bar (`.accessory`) apps are not active when a status-item action
    /// fires, so a newly opened window can appear *behind* the frontmost app and
    /// fail to become key (`canBecomeKeyWindow` returns NO on macOS 26+).
    /// Lift the window above other windows so it is visible immediately, then
    /// re-assert activation/key once the asynchronous activation request lands.
    private func present(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        self.lift(window)
        window.makeKeyAndOrderFront(nil)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if !window.isKeyWindow {
                NSApp.activate(ignoringOtherApps: true)
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    private func lift(_ window: NSWindow) {
        window.level = .floating
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            window.level = .normal
        }
    }

    @objc
    private func quit(_: Any?) {
        NSApp.terminate(nil)
    }
}
