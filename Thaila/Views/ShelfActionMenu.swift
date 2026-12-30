import AppKit

extension NSMenuItem {
    /// Assigns the item's image and opts into explicit visibility on macOS 27+,
    /// where AppKit's `.automatic` policy otherwise hides menu item images.
    func setVisibleImage(_ image: NSImage?) {
        self.image = image
        if image != nil {
            if #available(macOS 27.0, *) {
                preferredImageVisibility = .visible
            }
        }
    }
}

final class ThailaActionMenu: NSMenu {
    var retainedTargets: [MenuActionTarget] = []

    override init(title: String) {
        super.init(title: title)
        autoenablesItems = false
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
        autoenablesItems = false
    }
}

final class MenuActionTarget: NSObject {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func invoke() {
        handler()
    }
}

/// Builds the native AppKit action menu shown from the circular chevron button.
/// Using an explicit `NSMenu` keeps the first click reliable in the
/// non-activating floating panel, supports dynamic submenus and icons, and lets
/// macOS constrain the menu to the available screen.
enum ShelfActionMenuBuilder {
    static func makeMenu(
        store: ShelfStore,
        onQuickLook: @escaping ([URL]) -> Void,
        onDockToEdge: @escaping () -> Void,
        onCustomize: @escaping () -> Void,
        onSettings: @escaping () -> Void
    ) -> ThailaActionMenu {
        let root = ThailaActionMenu(title: "Actions")
        let service = ShelfActionService.shared
        let items = store.actionItems
        let localFiles = items.compactMap(\.localFileURL)
        let quickLookURLs = items.compactMap(\.quickLookURL)
        let images = service.imageItems(in: items)

        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .regular)

        func symbolImage(_ name: String) -> NSImage? {
            let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(symbolConfig)
            image?.isTemplate = true
            return image
        }

        func resizedColorIcon(_ image: NSImage?) -> NSImage? {
            guard let image, image.size.width > 0, image.size.height > 0 else { return nil }
            let copy = image.copy() as? NSImage ?? image
            copy.isTemplate = false
            copy.size = NSSize(width: 16, height: 16)
            return copy
        }

        func appIcon(at path: String) -> NSImage? {
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            return resizedColorIcon(NSWorkspace.shared.icon(forFile: path))
        }

        func sharingServiceIcon(_ name: NSSharingService.Name, fallbackAppPath: String? = nil) -> NSImage? {
            if let img = resizedColorIcon(NSSharingService(named: name)?.image) {
                return img
            }
            if let fallbackAppPath, let img = appIcon(at: fallbackAppPath) {
                return img
            }
            return nil
        }

        func makeBadgeIcon(background: NSColor, symbolName: String, symbolTint: NSColor) -> NSImage {
            let size = NSSize(width: 16, height: 16)
            let image = NSImage(size: size, flipped: false) { rect in
                let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 3.8, yRadius: 3.8)
                background.setFill()
                path.fill()
                let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
                    .applying(.init(paletteColors: [symbolTint]))
                if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                    .withSymbolConfiguration(config) {
                    let symSize = symbol.size
                    let drawRect = NSRect(
                        x: (rect.width - symSize.width) / 2,
                        y: (rect.height - symSize.height) / 2,
                        width: symSize.width,
                        height: symSize.height
                    )
                    symbol.draw(in: drawRect)
                }
                return true
            }
            image.isTemplate = false
            return image
        }

        let finderIcon = appIcon(at: "/System/Library/CoreServices/Finder.app")
        let airDropIcon = sharingServiceIcon(.sendViaAirDrop)
            ?? makeBadgeIcon(background: NSColor(calibratedRed: 0.14, green: 0.52, blue: 0.99, alpha: 1), symbolName: "antenna.radiowaves.left.and.right", symbolTint: .white)
        let mailIcon = sharingServiceIcon(.composeEmail, fallbackAppPath: "/System/Applications/Mail.app")
        let messagesIcon = sharingServiceIcon(.composeMessage, fallbackAppPath: "/System/Applications/Messages.app")
        let photosIcon = sharingServiceIcon(.addToIPhoto, fallbackAppPath: "/System/Applications/Photos.app")
        let thailaLinkIcon = resizedColorIcon(NSApp.applicationIconImage)
            ?? makeBadgeIcon(background: .white, symbolName: "icloud.fill", symbolTint: NSColor(calibratedRed: 0.12, green: 0.25, blue: 0.45, alpha: 1))
        let iCloudIcon = sharingServiceIcon(.cloudSharing)
            ?? makeBadgeIcon(background: .white, symbolName: "icloud.fill", symbolTint: NSColor(calibratedRed: 0.22, green: 0.67, blue: 0.99, alpha: 1))

        func makeItem(
            _ title: String,
            _ symbolName: String?,
            _ enabled: Bool = true,
            iconImage: NSImage? = nil,
            state: NSControl.StateValue = .off,
            _ handler: @escaping () -> Void
        ) -> NSMenuItem {
            let target = MenuActionTarget(handler)
            root.retainedTargets.append(target)
            let item = NSMenuItem(title: title, action: #selector(MenuActionTarget.invoke), keyEquivalent: "")
            item.target = target
            item.isEnabled = enabled
            item.state = state
            if let colored = resizedColorIcon(iconImage) {
                item.setVisibleImage(colored)
            } else if let symbolName {
                item.setVisibleImage(symbolImage(symbolName))
            }
            return item
        }

        func makeSubmenu(
            _ title: String,
            _ symbolName: String?,
            _ children: [NSMenuItem],
            enabled: Bool = true,
            iconImage: NSImage? = nil
        ) -> NSMenuItem {
            let submenu = ThailaActionMenu(title: title)
            for child in children {
                submenu.addItem(child)
            }
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            if let colored = resizedColorIcon(iconImage) {
                item.setVisibleImage(colored)
            } else if let symbolName {
                item.setVisibleImage(symbolImage(symbolName))
            }
            item.isEnabled = enabled
            item.submenu = submenu
            return item
        }

        func buildActions(includeAllActions: Bool) -> [NSMenuItem] {
            var result: [NSMenuItem] = []

            // Open With / Show in Finder / Quick Look
            let applications = service.applications(for: items)
            let defaultAppURL = service.defaultApplication(for: items) ?? applications.first
            let openWithIcon = defaultAppURL.map { NSWorkspace.shared.icon(forFile: $0.path) }
            var openWithChildren: [NSMenuItem] = applications.prefix(20).map { appURL in
                let appIcon = NSWorkspace.shared.icon(forFile: appURL.path)
                return makeItem(appURL.deletingPathExtension().lastPathComponent, "app", true, iconImage: appIcon) {
                    service.open(items, withApplicationAt: appURL)
                }
            }
            if !applications.isEmpty {
                openWithChildren.append(.separator())
            }
            openWithChildren.append(makeItem("Other…", "app.badge") {
                service.openWithOther(items)
            })
            result.append(makeSubmenu("Open With", "arrow.up.forward.app", openWithChildren, enabled: !localFiles.isEmpty, iconImage: openWithIcon))

            result.append(makeItem("Show in Finder", "folder", !localFiles.isEmpty, iconImage: finderIcon) {
                service.showInFinder(items)
            })

            result.append(makeItem("Quick Look", "eye.fill", !quickLookURLs.isEmpty) {
                onQuickLook(quickLookURLs)
            })

            result.append(.separator())

            // Sharing
            result.append(makeItem("AirDrop", "antenna.radiowaves.left.and.right", service.canPerform(.sendViaAirDrop, items: items), iconImage: airDropIcon) {
                _ = service.perform(.sendViaAirDrop, items: items)
            })
            result.append(makeItem("Mail", "envelope", service.canPerform(.composeEmail, items: items), iconImage: mailIcon) {
                _ = service.perform(.composeEmail, items: items)
            })
            result.append(makeItem("Messages", "message", service.canPerform(.composeMessage, items: items), iconImage: messagesIcon) {
                _ = service.perform(.composeMessage, items: items)
            })
            result.append(makeItem("Add to Photos", "photo.on.rectangle", service.canAddToPhotos(items), iconImage: photosIcon) {
                _ = service.addToPhotos(items)
            })

            let additionalServices = service.moreServices(for: items)
            var moreChildren: [NSMenuItem]
            if additionalServices.isEmpty {
                moreChildren = [makeItem("No Additional Actions", "nosign", false) {}]
            } else {
                moreChildren = additionalServices.map { shareService in
                    makeItem(shareService.title, "square.and.arrow.up", true, iconImage: shareService.image) {
                        _ = service.perform(service: shareService, items: items)
                    }
                }
            }
            result.append(makeSubmenu("More", "ellipsis", moreChildren, enabled: !additionalServices.isEmpty))

            result.append(.separator())

            // Links
            result.append(makeItem("Copy Thaila Link…", "link", !items.isEmpty, iconImage: thailaLinkIcon) {
                service.copyThailaLink(for: items)
            })
            result.append(makeItem("Copy iCloud Link", "icloud.and.arrow.up", service.canShareViaICloud(items), iconImage: iCloudIcon) {
                _ = service.shareViaICloud(items)
            })

            result.append(.separator())

            // Clipboard, images, destinations & all actions
            let canAddFromClipboard = PasteboardReader.hasAddableContent(NSPasteboard.general)
            result.append(makeItem("Add From Clipboard", "doc.on.clipboard", canAddFromClipboard) {
                store.addFromPasteboard()
            })

            let copyImagesTitle: String
            switch images.count {
            case 0: copyImagesTitle = "Copy Images"
            case 1: copyImagesTitle = "Copy 1 Image"
            default: copyImagesTitle = "Copy \(images.count) Images"
            }
            result.append(makeItem(copyImagesTitle, "doc.on.doc", !images.isEmpty) {
                service.copyImages(items)
            })
            result.append(makeItem("Copy to…", "arrow.right.circle.fill", !localFiles.isEmpty) {
                if let folder = service.chooseDestinationFolder(title: "Copy To…", prompt: "Copy") {
                    service.copyItems(items, to: folder)
                }
            })
            result.append(makeItem("Move to…", "arrow.right.circle", !localFiles.isEmpty) {
                if let folder = service.chooseDestinationFolder(title: "Move To…", prompt: "Move") {
                    service.moveItems(items, to: folder, store: store)
                }
            })

            if includeAllActions {
                let allChildren = buildActions(includeAllActions: false)
                result.append(makeSubmenu("All Actions", "ellipsis", allChildren))
            }

            result.append(.separator())

            // Shelf controls & settings
            let sortChildren = ShelfSortOption.allCases.map { option in
                makeItem(
                    option.title,
                    option.systemImage,
                    true,
                    state: store.activeSortOption == option ? .on : .off
                ) {
                    store.sortActiveShelf(by: option)
                }
            }
            result.append(makeSubmenu("Sort By", "arrow.up.arrow.down", sortChildren, enabled: store.activeShelf.items.count > 1))

            result.append(makeItem("Clear Thaila", "delete.left", !store.activeShelf.items.isEmpty) {
                store.clearActive()
            })

            result.append(makeItem("Dock Thaila to Edge", "rectangle.lefthalf.inset.filled.arrow.left") {
                onDockToEdge()
            })

            var customizeChildren: [NSMenuItem] = [
                makeItem("Save as Custom Shelf…", "tray.and.arrow.down", !store.activeShelf.items.isEmpty) {
                    service.promptAndSaveCustomShelf(from: store)
                },
            ]
            let customShelves = store.customShelves
            if !customShelves.isEmpty {
                var savedChildren: [NSMenuItem] = customShelves.map { shelf in
                    makeItem(
                        "\(shelf.name) (\(shelf.items.count))",
                        "tray.full",
                        true,
                        state: store.activeShelfID == shelf.id ? .on : .off
                    ) {
                        store.selectShelf(shelf.id)
                    }
                }
                savedChildren.append(.separator())
                savedChildren.append(makeItem("New Temporary Shelf", "plus.rectangle") {
                    store.createShelf()
                })
                customizeChildren.append(makeSubmenu("Saved Shelves", "books.vertical", savedChildren))
            }
            customizeChildren.append(.separator())
            let currentPosition = ThailaPreferences.panelPosition
            let positionChildren = PanelPosition.allCases.map { position in
                makeItem(
                    position.title,
                    position.systemImage,
                    true,
                    state: currentPosition == position ? .on : .off
                ) {
                    ThailaPreferences.panelPosition = position
                    if !position.isDockedEdge {
                        ThailaPreferences.panelScreenID = nil
                    }
                    NotificationCenter.default.post(name: .thailaPanelPositionChanged, object: nil)
                }
            }
            customizeChildren.append(makeSubmenu("Screen Position", "macwindow", positionChildren))
            customizeChildren.append(.separator())
            customizeChildren.append(makeItem("Floating Panel Settings…", "slider.horizontal.3") {
                onCustomize()
            })
            result.append(makeSubmenu("Customize", "slider.horizontal.3", customizeChildren))

            result.append(makeItem("Settings…", "gearshape") {
                onSettings()
            })

            return result
        }

        for item in buildActions(includeAllActions: true) {
            root.addItem(item)
        }
        return root
    }
}
