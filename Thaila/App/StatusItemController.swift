import AppKit

final class StatusItemController {
    private let statusItem: NSStatusItem
    private let store: ShelfStore
    private let onToggle: () -> Void
    private let onShow: () -> Void
    private let onNewShelf: () -> Void
    private let onSaveCustomShelf: () -> Void
    private let onSelectCustomShelf: (UUID) -> Void
    private let onClearShelf: () -> Void
    private let onSettings: () -> Void
    private var retainedMenuTargets: [MenuActionTarget] = []

    init(
        store: ShelfStore,
        onToggle: @escaping () -> Void,
        onShow: @escaping () -> Void,
        onNewShelf: @escaping () -> Void,
        onSaveCustomShelf: @escaping () -> Void,
        onSelectCustomShelf: @escaping (UUID) -> Void,
        onClearShelf: @escaping () -> Void,
        onSettings: @escaping () -> Void
    ) {
        self.store = store
        self.onToggle = onToggle
        self.onShow = onShow
        self.onNewShelf = onNewShelf
        self.onSaveCustomShelf = onSaveCustomShelf
        self.onSelectCustomShelf = onSelectCustomShelf
        self.onClearShelf = onClearShelf
        self.onSettings = onSettings

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        if let button = item.button {
            let image: NSImage?
            if let statusIcon = NSImage(named: "StatusBarIcon") {
                statusIcon.size = NSSize(width: 18, height: 18)
                statusIcon.isTemplate = true
                statusIcon.accessibilityDescription = "Thaila"
                image = statusIcon
            } else {
                let fallback = NSImage(systemSymbolName: "tray.full.fill", accessibilityDescription: "Thaila")
                fallback?.isTemplate = true
                image = fallback
            }
            button.image = image
            button.toolTip = "Thaila — click to toggle the shelf (\(ThailaPreferences.hotKeyDisplay))"
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    func updateHotKeyDisplay(_ display: String) {
        statusItem.button?.toolTip = "Thaila — click to toggle the shelf (\(display))"
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showMenu()
        } else {
            onToggle()
        }
    }

    private func symbolImage(_ name: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        return image
    }

    private func showMenu() {
        retainedMenuTargets = []
        let menu = NSMenu()
        menu.autoenablesItems = false
        let show = NSMenuItem(title: "Show Shelf", action: #selector(showClicked), keyEquivalent: "")
        show.target = self
        show.setVisibleImage(symbolImage("macwindow"))
        menu.addItem(show)

        let newShelf = NSMenuItem(title: "New Temporary Shelf", action: #selector(newShelfClicked), keyEquivalent: "n")
        newShelf.target = self
        newShelf.setVisibleImage(symbolImage("plus.rectangle"))
        menu.addItem(newShelf)

        let saveCustom = NSMenuItem(title: "Save as Custom Shelf…", action: #selector(saveCustomShelfClicked), keyEquivalent: "")
        saveCustom.target = self
        saveCustom.setVisibleImage(symbolImage("tray.and.arrow.down"))
        saveCustom.isEnabled = !store.activeShelf.items.isEmpty
        menu.addItem(saveCustom)

        let savedShelves = store.customShelves
        if !savedShelves.isEmpty {
            let savedSubmenu = NSMenu(title: "Saved Shelves")
            for shelf in savedShelves {
                let target = MenuActionTarget { [weak self] in
                    self?.onSelectCustomShelf(shelf.id)
                }
                retainedMenuTargets.append(target)
                let item = NSMenuItem(
                    title: "\(shelf.name) (\(shelf.items.count))",
                    action: #selector(MenuActionTarget.invoke),
                    keyEquivalent: ""
                )
                item.target = target
                item.setVisibleImage(symbolImage("tray.full"))
                item.state = store.activeShelfID == shelf.id ? .on : .off
                savedSubmenu.addItem(item)
            }
            let savedItem = NSMenuItem(title: "Saved Shelves", action: nil, keyEquivalent: "")
            savedItem.setVisibleImage(symbolImage("books.vertical"))
            savedItem.submenu = savedSubmenu
            menu.addItem(savedItem)
        }

        let clear = NSMenuItem(title: "Clear Current Shelf", action: #selector(clearClicked), keyEquivalent: "")
        clear.target = self
        clear.setVisibleImage(symbolImage("trash"))
        clear.isEnabled = !store.activeShelf.items.isEmpty
        menu.addItem(clear)

        menu.addItem(.separator())

        let settings = NSMenuItem(title: "Settings…", action: #selector(settingsClicked), keyEquivalent: ",")
        settings.target = self
        settings.setVisibleImage(symbolImage("gearshape"))
        menu.addItem(settings)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit Thaila", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.setVisibleImage(symbolImage("power"))
        menu.addItem(quit)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func showClicked() { onShow() }
    @objc private func newShelfClicked() { onNewShelf() }
    @objc private func saveCustomShelfClicked() { onSaveCustomShelf() }
    @objc private func clearClicked() { onClearShelf() }
    @objc private func settingsClicked() { onSettings() }
}
