import AppKit
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = ShelfStore()
    private let shortcutStore = ShortcutStore()
    private var shelfController: ShelfWindowController!
    private var settingsController: SettingsWindowController?
    private var onboardingController: OnboardingWindowController?
    private var statusController: StatusItemController?
    private let hotKeyCenter = HotKeyCenter()
    private let shakeDetector = DragShakeDetector()
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        shelfController = ShelfWindowController(store: store)
        shelfController.onOpenSettings = { [weak self] section in
            self?.showSettings(section: section)
        }

        statusController = StatusItemController(
            store: store,
            onToggle: { [weak self] in self?.shelfController.toggle() },
            onShow: { [weak self] in self?.shelfController.show() },
            onNewShelf: { [weak self] in self?.createShelf() },
            onSaveCustomShelf: { [weak self] in
                guard let self else { return }
                ShelfActionService.shared.promptAndSaveCustomShelf(from: self.store)
            },
            onSelectCustomShelf: { [weak self] id in
                self?.store.selectShelf(id)
                self?.shelfController.show()
            },
            onClearShelf: { [weak self] in self?.store.clearActive() },
            onSettings: { [weak self] in self?.showSettings(section: .general) }
        )

        hotKeyCenter.onAction = { [weak self] action in
            self?.performShortcut(action)
        }
        shortcutStore.$shortcuts
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.applyShortcuts()
            }
            .store(in: &cancellables)

        NotificationCenter.default.addObserver(
            forName: .thailaHotKeysShouldSuspend,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.hotKeyCenter.unregisterAll()
        }
        NotificationCenter.default.addObserver(
            forName: .thailaHotKeysShouldResume,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.applyShortcuts()
        }

        NotificationCenter.default.addObserver(
            forName: .thailaPanelPositionChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.shelfController.applyPositionPreferenceIfVisible()
        }
        NotificationCenter.default.addObserver(
            forName: .thailaVisibilityModeChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.shelfController.applyVisibilityPreferenceIfNeeded()
        }
        NotificationCenter.default.addObserver(
            forName: .thailaShowOnboarding,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.showOnboarding()
        }

        shakeDetector.onShake = { [weak self] point in
            self?.showShelfForDrag(at: point)
        }
        shakeDetector.onDragEnded = { [weak self] in
            self?.shelfController.handleDragSessionEnded()
        }
        shakeDetector.shouldIgnorePoint = { [weak self] point in
            guard let self, let panel = self.shelfController.window else { return false }
            // Ignore wiggles while interacting inside the shelf itself.
            return panel.isVisible && panel.frame.contains(point)
        }
        shakeDetector.start()

        setupMainMenu()

        if !ThailaPreferences.hasCompletedOnboarding {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.showOnboarding()
            }
        } else if ThailaPreferences.showShelfOnLaunch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.shelfController.show()
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            UpdateChecker.shared.performAutomaticCheckIfNeeded()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.cleanupBeforeTermination()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        shelfController.show()
        return true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    private func menuIcon(_ name: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        return image
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // Thaila
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu(title: "Thaila")
        appItem.submenu = appMenu

        let about = NSMenuItem(title: "About Thaila", action: #selector(showAboutAction), keyEquivalent: "")
        about.target = self
        about.setVisibleImage(menuIcon("info.circle"))
        appMenu.addItem(about)

        let checkUpdates = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdatesAction), keyEquivalent: "")
        checkUpdates.target = self
        checkUpdates.setVisibleImage(menuIcon("arrow.triangle.2.circlepath"))
        appMenu.addItem(checkUpdates)
        appMenu.addItem(.separator())

        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettingsAction), keyEquivalent: ",")
        settings.target = self
        settings.setVisibleImage(menuIcon("gearshape"))
        appMenu.addItem(settings)
        appMenu.addItem(.separator())

        let hideShelf = NSMenuItem(title: "Hide Shelf", action: #selector(hideShelfAction), keyEquivalent: "h")
        hideShelf.target = self
        hideShelf.setVisibleImage(menuIcon("eye.slash"))
        appMenu.addItem(hideShelf)

        let quit = NSMenuItem(title: "Quit Thaila", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.setVisibleImage(menuIcon("power"))
        appMenu.addItem(quit)

        // File
        let fileItem = NSMenuItem()
        mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: "File")
        fileItem.submenu = fileMenu

        let newShelf = NSMenuItem(title: "New Temporary Shelf", action: #selector(newShelfAction), keyEquivalent: "n")
        newShelf.target = self
        newShelf.setVisibleImage(menuIcon("plus.rectangle"))
        fileMenu.addItem(newShelf)

        let closeShelf = NSMenuItem(title: "Close Shelf", action: #selector(hideShelfAction), keyEquivalent: "w")
        closeShelf.target = self
        closeShelf.setVisibleImage(menuIcon("xmark.circle"))
        fileMenu.addItem(closeShelf)

        // Edit
        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editItem.submenu = editMenu

        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())

        let addFromClipboard = NSMenuItem(title: "Add from Clipboard", action: #selector(addFromClipboardAction), keyEquivalent: "v")
        addFromClipboard.keyEquivalentModifierMask = [.command, .shift]
        addFromClipboard.target = self
        addFromClipboard.setVisibleImage(menuIcon("doc.on.clipboard"))
        editMenu.addItem(addFromClipboard)

        // View
        let viewItem = NSMenuItem()
        mainMenu.addItem(viewItem)
        let viewMenu = NSMenu(title: "View")
        viewItem.submenu = viewMenu

        let toggle = NSMenuItem(title: "Show / Hide Shelf", action: #selector(toggleShelfAction), keyEquivalent: "")
        toggle.target = self
        toggle.setVisibleImage(menuIcon("macwindow"))
        viewMenu.addItem(toggle)

        let expand = NSMenuItem(title: "Expand Collection", action: #selector(expandCollectionAction), keyEquivalent: "")
        expand.target = self
        expand.setVisibleImage(menuIcon("square.grid.2x2"))
        viewMenu.addItem(expand)

        NSApp.mainMenu = mainMenu
    }

    @objc private func showSettingsAction() {
        showSettings(section: .general)
    }

    @objc private func showAboutAction() {
        showSettings(section: .about)
    }

    @MainActor @objc private func checkForUpdatesAction() {
        showSettings(section: .general)
        UpdateChecker.shared.checkForUpdates(userInitiated: true)
    }

    @objc private func newShelfAction() {
        createShelf()
    }

    @objc private func hideShelfAction() {
        shelfController.closeByUser()
    }

    @objc private func toggleShelfAction() {
        shelfController.toggle()
    }

    @objc private func addFromClipboardAction() {
        store.addFromPasteboard()
        shelfController.show()
    }

    @objc private func expandCollectionAction() {
        store.expandCollection()
        shelfController.show()
    }

    private func createShelf() {
        store.createShelf()
        shelfController.show()
    }

    private func showShelfForDrag(at point: CGPoint) {
        if let panel = shelfController.window, panel.isVisible {
            panel.orderFrontRegardless()
            return
        }
        shelfController.showForDrag(at: point)
    }

    private func applyShortcuts() {
        let failures = hotKeyCenter.apply(shortcuts: shortcutStore.shortcuts)
        shortcutStore.registrationErrors = failures
        statusController?.updateHotKeyDisplay(
            shortcutStore.shortcut(for: .showOrHide)?.displayString ?? "Not Set"
        )
    }

    private func performShortcut(_ action: ThailaShortcutAction) {
        switch action {
        case .activate:
            shelfController.activate()
        case .openOrReveal:
            shelfController.show()
        case .showOrHide:
            shelfController.toggle()
        case .expandCollection:
            store.expandCollection()
            shelfController.show()
        case .addFromClipboard:
            store.addFromPasteboard()
            shelfController.show()
        case .openSettings:
            showSettings(section: .general)
        }
    }

    private func showSettings(section: SettingsView.SettingsSection) {
        if settingsController == nil {
            settingsController = SettingsWindowController(store: store, shortcutStore: shortcutStore)
        }
        settingsController?.present(section: section)
    }

    private func showOnboarding() {
        if onboardingController == nil {
            let controller = OnboardingWindowController(shortcutStore: shortcutStore)
            controller.onOpenShortcuts = { [weak self] in
                self?.showSettings(section: .keyboardShortcuts)
            }
            controller.onComplete = { [weak self] in
                self?.shelfController.show()
            }
            onboardingController = controller
        }
        onboardingController?.present()
    }
}
