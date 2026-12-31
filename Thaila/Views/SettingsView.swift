import AppKit
import ServiceManagement
import SwiftUI

final class SettingsNavigation: ObservableObject {
    @Published var section: SettingsView.SettingsSection? = .general
}

extension Notification.Name {
    static let thailaPanelPositionChanged = Notification.Name("thailaPanelPositionChanged")
    static let thailaVisibilityModeChanged = Notification.Name("thailaVisibilityModeChanged")
    static let thailaPreferencesChanged = Notification.Name("thailaPreferencesChanged")
    static let thailaShowOnboarding = Notification.Name("thailaShowOnboarding")
    static let thailaHotKeysShouldSuspend = Notification.Name("thailaHotKeysShouldSuspend")
    static let thailaHotKeysShouldResume = Notification.Name("thailaHotKeysShouldResume")
}

struct SettingsView: View {
    enum SettingsSection: String, CaseIterable, Identifiable {
        case general
        case keyboardShortcuts
        case customize
        case data
        case about

        var id: String { rawValue }

        var title: String {
            switch self {
            case .general: return "General"
            case .keyboardShortcuts: return "Keyboard Shortcuts"
            case .customize: return "Floating Panel"
            case .data: return "Data"
            case .about: return "About"
            }
        }

        var systemImage: String {
            switch self {
            case .general: return "gearshape"
            case .keyboardShortcuts: return "keyboard"
            case .customize: return "macwindow"
            case .data: return "externaldrive"
            case .about: return "info.circle"
            }
        }
    }

    @ObservedObject var store: ShelfStore
    @ObservedObject var shortcutStore: ShortcutStore
    @ObservedObject var navigation: SettingsNavigation
    @ObservedObject private var updateChecker = UpdateChecker.shared

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var showOnLaunch = ThailaPreferences.showShelfOnLaunch
    @State private var autoCheckForUpdates = ThailaPreferences.automaticallyCheckForUpdates
    @State private var copiedBrewCommand = false
    @State private var activationMode = ThailaPreferences.dropActivationMode
    @State private var visibilityMode = ThailaPreferences.panelVisibilityMode
    @State private var clearOnClose = ThailaPreferences.clearFilesOnClose
    @State private var panelPosition = ThailaPreferences.panelPosition
    @State private var confirmClear = false
    @State private var storageError: String?

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(selection: $navigation.section) {
                Section("Thaila Activation") {
                    Label(SettingsSection.general.title, systemImage: SettingsSection.general.systemImage)
                        .tag(SettingsSection.general)
                    Label(SettingsSection.keyboardShortcuts.title, systemImage: SettingsSection.keyboardShortcuts.systemImage)
                        .tag(SettingsSection.keyboardShortcuts)
                }
                Section("Customize") {
                    Label(SettingsSection.customize.title, systemImage: SettingsSection.customize.systemImage)
                        .tag(SettingsSection.customize)
                }
                Section {
                    Label(SettingsSection.data.title, systemImage: SettingsSection.data.systemImage)
                        .tag(SettingsSection.data)
                    Label(SettingsSection.about.title, systemImage: SettingsSection.about.systemImage)
                        .tag(SettingsSection.about)
                }
            }
            .listStyle(.sidebar)
            .frame(minWidth: 190, maxWidth: 250)
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 250)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            detail
                .navigationTitle(activeSection.title)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 760, minHeight: 480)
        .alert("Clear all shelves?", isPresented: $confirmClear) {
            Button("Cancel", role: .cancel) {}
            Button("Clear All", role: .destructive) {
                store.clearAll()
            }
        } message: {
            Text("This removes every shelf and item from Thaila. Files on disk are not deleted.")
        }
    }

    private var activeSection: SettingsSection {
        navigation.section ?? .general
    }

    @ViewBuilder
    private var detail: some View {
        switch activeSection {
        case .general:
            generalForm
        case .keyboardShortcuts:
            ShortcutEditorView(shortcutStore: shortcutStore)
        case .customize:
            customizeForm
        case .data:
            dataForm
        case .about:
            aboutView
        }
    }

    private var generalForm: some View {
        Form {
            Section("Startup") {
                Toggle("Launch Thaila at login", isOn: $launchAtLogin)
                    .toggleStyle(.switch)
                    .onChange(of: launchAtLogin) { _, newValue in
                        updateLaunchAtLogin(newValue)
                    }
                Toggle("Show drop area when Thaila launches", isOn: $showOnLaunch)
                    .toggleStyle(.switch)
                    .onChange(of: showOnLaunch) { _, newValue in
                        ThailaPreferences.showShelfOnLaunch = newValue
                    }
                Button("Show Welcome Guide…") {
                    NotificationCenter.default.post(name: .thailaShowOnboarding, object: nil)
                }
            }
            if let loginError {
                Section {
                    Label(loginError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.callout)
                }
            }
            Section {
                Picker("Show Drop Area", selection: $activationMode) {
                    ForEach(DropActivationMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.systemImage)
                            .tag(mode)
                    }
                }
                .onChange(of: activationMode) { _, newValue in
                    guard ThailaPreferences.dropActivationMode != newValue else { return }
                    ThailaPreferences.dropActivationMode = newValue
                }

                Picker("Keep Drop Area Visible", selection: $visibilityMode) {
                    ForEach(PanelVisibilityMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.systemImage)
                            .tag(mode)
                    }
                }
                .onChange(of: visibilityMode) { _, newValue in
                    guard ThailaPreferences.panelVisibilityMode != newValue else { return }
                    ThailaPreferences.panelVisibilityMode = newValue
                    NotificationCenter.default.post(name: .thailaVisibilityModeChanged, object: nil)
                }

                Toggle("Clear all files when closing drop area", isOn: $clearOnClose)
                    .toggleStyle(.switch)
                    .onChange(of: clearOnClose) { _, newValue in
                        guard ThailaPreferences.clearFilesOnClose != newValue else { return }
                        ThailaPreferences.clearFilesOnClose = newValue
                    }
            } header: {
                Text("Drop Area Behavior")
            } footer: {
                Text("\(activationMode.subtitle) \(visibilityMode.subtitle)\(clearOnClose ? " Temporary files are cleared automatically when you close the drop area (saved custom shelves are kept)." : "")")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Keyboard Shortcuts") {
                    Text(shortcutStore.shortcut(for: .showOrHide)?.displayString ?? "Not Set")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                Button("Customize Keyboard Shortcuts…") {
                    navigation.section = .keyboardShortcuts
                }
            } header: {
                Text("Activation")
            } footer: {
                Text("Full shortcut customization lives under Thaila Activation → Keyboard Shortcuts.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            updatesSection
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: .thailaPreferencesChanged)) { _ in
            let latestActivation = ThailaPreferences.dropActivationMode
            if activationMode != latestActivation {
                activationMode = latestActivation
            }
            let latestVisibility = ThailaPreferences.panelVisibilityMode
            if visibilityMode != latestVisibility {
                visibilityMode = latestVisibility
            }
            let latestClear = ThailaPreferences.clearFilesOnClose
            if clearOnClose != latestClear {
                clearOnClose = latestClear
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private var customizeForm: some View {
        Form {
            Section {
                Picker("Screen Position", selection: $panelPosition) {
                    ForEach(PanelPosition.allCases) { position in
                        Label(position.title, systemImage: position.systemImage)
                            .tag(position)
                    }
                }
                .onChange(of: panelPosition) { _, newValue in
                    guard ThailaPreferences.panelPosition != newValue else { return }
                    ThailaPreferences.panelPosition = newValue
                    if !newValue.isDockedEdge {
                        ThailaPreferences.panelScreenID = nil
                    }
                    NotificationCenter.default.post(name: .thailaPanelPositionChanged, object: nil)
                }
                .onReceive(NotificationCenter.default.publisher(for: .thailaPanelPositionChanged)) { _ in
                    let latest = ThailaPreferences.panelPosition
                    if panelPosition != latest {
                        panelPosition = latest
                    }
                }
                LabeledContent("Default Size") {
                    Text("196 × 196 pt (392 × 392 px)")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Floating Panel")
            } footer: {
                Text("Choose where the floating panel appears when Thaila is activated. “Near Pointer” places it beside the cursor on the active screen. “Dock Thaila to Edge” in the panel’s action menu snaps it to the nearest edge of the current screen and updates this setting. The panel keeps square proportions when resized.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var dataForm: some View {
        Form {
            Section("Storage") {
                LabeledContent("Location") {
                    Text((store.dataDirectoryURL.path as NSString).abbreviatingWithTildeInPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                LabeledContent("Saved Custom Shelves") {
                    let count = store.customShelves.count
                    Text("\(count) shelf\(count == 1 ? "" : "s") · \(totalSavedItemCount) item\(totalSavedItemCount == 1 ? "" : "s")")
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    Button("Choose Folder…", systemImage: "folder.badge.gearshape") {
                        chooseDataDirectory()
                    }
                    Button("Reveal in Finder", systemImage: "folder") {
                        NSWorkspace.shared.activateFileViewerSelecting([store.dataDirectoryURL])
                    }
                    if AppPaths.isUsingCustomDirectory {
                        Button("Reset to Default") {
                            resetDataDirectory()
                        }
                    }
                }
                if let storageError {
                    Label(storageError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.callout)
                }
            }
            if !store.customShelves.isEmpty {
                Section("Saved Custom Shelves") {
                    ForEach(store.customShelves) { shelf in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(shelf.name)
                                    .font(.system(size: 13, weight: .medium))
                                Text("\(shelf.items.count) item\(shelf.items.count == 1 ? "" : "s")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Delete", role: .destructive) {
                                store.deleteCustomShelf(shelf.id)
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
            Section {
                Button("Clear All Shelves…", role: .destructive) {
                    confirmClear = true
                }
            } footer: {
                Text("Regular dropped files are temporary and are not saved when Thaila quits. Only shelves you explicitly save via “Save as Custom Shelf…” are persisted. Your original files on disk are never deleted.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private static let repositoryURL = URL(string: "https://github.com/sahilverma-dev/thaila")!

    private var aboutView: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 104, height: 104)
                .padding(.top, 24)
            HStack(spacing: 8) {
                Text("Thaila")
                    .font(.system(size: 28, weight: .bold))
                Text("BETA")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .glassEffect(.regular.tint(.accentColor), in: .capsule)
            }
            Text("Version \(appVersion) · Beta")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text("An open-source Dropover alternative for macOS.\nKeep anything you drag, copy or collect on a compact floating shelf.")
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 380)
                .padding(.top, 4)

            HStack(spacing: 10) {
                Link(destination: Self.repositoryURL) {
                    Label("github.com/sahilverma-dev/thaila", systemImage: "arrow.up.right.square")
                        .font(.callout.weight(.medium))
                }
                .buttonStyle(.glass)

                Button {
                    updateChecker.checkForUpdates(userInitiated: true)
                } label: {
                    Label(updateChecker.isChecking ? "Checking…" : "Check for Updates", systemImage: "arrow.triangle.2.circlepath")
                        .font(.callout.weight(.medium))
                }
                .buttonStyle(.glass)
                .disabled(updateChecker.isChecking)
            }
            .padding(.top, 6)

            if case .updateAvailable(let release) = updateChecker.status {
                Button("Download v\(release.version)") {
                    updateChecker.openDownload(for: release)
                }
                .buttonStyle(.glassProminent)
            } else if case .upToDate = updateChecker.status {
                Text("Thaila is up to date.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if case .noReleasesPublished = updateChecker.status {
                Text("No GitHub releases published yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if case .failed(let message) = updateChecker.status {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            Text("This release is currently in beta. Feedback and bug reports are welcome on GitHub.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            Spacer()
            Text("MIT License · © 2026 Sahil Verma")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
    }

    private var updatesSection: some View {
        Section {
            Toggle("Automatically check for updates", isOn: $autoCheckForUpdates)
                .toggleStyle(.switch)
                .onChange(of: autoCheckForUpdates) { _, newValue in
                    ThailaPreferences.automaticallyCheckForUpdates = newValue
                }

            LabeledContent("Current Version") {
                Text(appVersion)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Button {
                    updateChecker.checkForUpdates(userInitiated: true)
                } label: {
                    if updateChecker.isChecking {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Checking…")
                        }
                    } else {
                        Text("Check for Updates")
                    }
                }
                .disabled(updateChecker.isChecking)

                Spacer()

                updateStatusView
            }

            if case .updateAvailable(let release) = updateChecker.status {
                HStack(spacing: 10) {
                    Button("Download v\(release.version)") {
                        updateChecker.openDownload(for: release)
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Release Notes") {
                        updateChecker.openReleaseNotes(for: release)
                    }

                    Button(copiedBrewCommand ? "Copied!" : "Copy brew upgrade") {
                        updateChecker.copyBrewUpgradeCommand()
                        copiedBrewCommand = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            copiedBrewCommand = false
                        }
                    }
                }
            }
        } header: {
            Text("Software Updates")
        } footer: {
            Text("Checks GitHub Releases for newer versions of Thaila. If installed via Homebrew, you can also run `brew upgrade --cask thaila`.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var updateStatusView: some View {
        switch updateChecker.status {
        case .idle:
            EmptyView()
        case .checking:
            Text("Checking GitHub Releases…")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .upToDate(let date):
            Text("Up to date · Checked \(date.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .updateAvailable(let release):
            Label("Version \(release.version) available", systemImage: "arrow.down.circle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.accentColor)
        case .noReleasesPublished:
            Text("No releases published yet")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .lineLimit(2)
        }
    }

    private var totalSavedItemCount: Int {
        store.customShelves.reduce(0) { $0 + $1.items.count }
    }

    private var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    private func chooseDataDirectory() {
        let panel = NSOpenPanel()
        panel.title = "Choose Data Storage Folder"
        panel.message = "Thaila will save custom shelves and pasted images in this folder."
        panel.prompt = "Use Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = store.dataDirectoryURL
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try store.changeDataDirectory(to: url)
            storageError = nil
        } catch {
            storageError = "Could not change storage folder: \(error.localizedDescription)"
        }
    }

    private func resetDataDirectory() {
        do {
            try store.changeDataDirectory(to: nil)
            storageError = nil
        } catch {
            storageError = "Could not reset storage folder: \(error.localizedDescription)"
        }
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = "Could not update login item: \(error.localizedDescription)"
        }
    }
}
