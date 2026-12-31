import AppKit
import ServiceManagement
import SwiftUI

struct OnboardingView: View {
    @ObservedObject var shortcutStore: ShortcutStore
    var onOpenShortcuts: () -> Void
    var onComplete: () -> Void

    @State private var step = 0
    @State private var activationMode = ThailaPreferences.dropActivationMode
    @State private var visibilityMode = ThailaPreferences.panelVisibilityMode
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    private let totalSteps = 4

    var body: some View {
        VStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 32)
                .padding(.top, 28)
                .padding(.bottom, 16)

            Divider()

            footer
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
        }
        .frame(width: 560, height: 500)
        .animation(.snappy(duration: 0.22), value: step)
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case 0:
            welcomeStep
        case 1:
            activationStep
        case 2:
            visibilityStep
        default:
            readyStep
        }
    }

    // MARK: - Step 1: Welcome

    private var welcomeStep: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 86, height: 86)

            HStack(spacing: 8) {
                Text("Welcome to Thaila")
                    .font(.system(size: 26, weight: .bold))
                Text("BETA")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .glassEffect(.regular.tint(.accentColor), in: .capsule)
            }

            Text("A compact floating drop area for macOS. Collect files, links, text, and images while you move between apps.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            VStack(alignment: .leading, spacing: 12) {
                featureRow(
                    icon: "tray.and.arrow.down",
                    title: "Temporary by Default",
                    detail: "Dropped files stay handy for your current session and clear on restart unless saved as a custom shelf."
                )
                featureRow(
                    icon: "square.stack.3d.up",
                    title: "Group, Preview & Act",
                    detail: "Files group automatically by type with Quick Look, AirDrop, Mail, Move/Copy, and local share links."
                )
                featureRow(
                    icon: "keyboard",
                    title: "Global Shortcuts",
                    detail: "Summon, expand, or import from the clipboard from anywhere using customizable keyboard shortcuts."
                )
            }
            .padding(.top, 8)
            .frame(maxWidth: 440, alignment: .leading)

            Spacer(minLength: 0)
        }
    }

    // MARK: - Step 2: When to show drop area

    private var activationStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("When Should the Drop Area Appear?")
                    .font(.system(size: 20, weight: .bold))
                Text("Choose how you want to summon Thaila while dragging files. You can change this anytime in Settings.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            GlassEffectContainer(spacing: 10) {
                VStack(spacing: 10) {
                    ForEach(DropActivationMode.allCases) { mode in
                        optionCard(
                            icon: mode.systemImage,
                            title: mode.title,
                            subtitle: mode.subtitle,
                            isSelected: activationMode == mode
                        ) {
                            withAnimation(.snappy(duration: 0.2)) {
                                activationMode = mode
                            }
                            ThailaPreferences.dropActivationMode = mode
                            NotificationCenter.default.post(name: .thailaPreferencesChanged, object: nil)
                        }
                    }
                }
            }
            .padding(.top, 4)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Step 3: Visibility duration

    private var visibilityStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("How Long Should It Stay Visible?")
                    .font(.system(size: 20, weight: .bold))
                Text("Decide whether the floating drop area stays on top or hides automatically when you switch windows.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            GlassEffectContainer(spacing: 10) {
                VStack(spacing: 10) {
                    ForEach(PanelVisibilityMode.allCases) { mode in
                        optionCard(
                            icon: mode.systemImage,
                            title: mode.title,
                            subtitle: mode.subtitle,
                            isSelected: visibilityMode == mode
                        ) {
                            withAnimation(.snappy(duration: 0.2)) {
                                visibilityMode = mode
                            }
                            ThailaPreferences.panelVisibilityMode = mode
                            NotificationCenter.default.post(name: .thailaPreferencesChanged, object: nil)
                            NotificationCenter.default.post(name: .thailaVisibilityModeChanged, object: nil)
                        }
                    }
                }
            }
            .padding(.top, 4)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Step 4: Ready

    private var readyStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("You're All Set")
                    .font(.system(size: 22, weight: .bold))
                Text("Thaila lives quietly in your menu bar and is ready whenever you drag files or press your shortcut.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 12) {
                HStack {
                    Label("Toggle Drop Area", systemImage: "keyboard")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Text(shortcutStore.shortcut(for: .showOrHide)?.displayString ?? "Not Set")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    Button("Customize…") {
                        onOpenShortcuts()
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                }

                Divider()

                Toggle("Launch Thaila at login", isOn: $launchAtLogin)
                    .toggleStyle(.switch)
                    .onChange(of: launchAtLogin) { _, newValue in
                        updateLaunchAtLogin(newValue)
                    }

                if let loginError {
                    Label(loginError, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(16)
            .glassEffect(.regular, in: .rect(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 8) {
                Label("Tip: Hover the top-left corner of the drop area to close it, or press Escape.", systemImage: "lightbulb")
                Label("Tip: Open the top-right chevron menu after dropping files to share, sort, or save a custom shelf.", systemImage: "chevron.down.circle")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.top, 4)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Footer

    private var footer: some View {
        GlassEffectContainer(spacing: 12) {
            HStack {
                if step == 0 {
                    Button("Skip") {
                        finish()
                    }
                    .buttonStyle(.glass)
                } else {
                    Button("Back") {
                        withAnimation(.snappy(duration: 0.22)) {
                            step = max(0, step - 1)
                        }
                    }
                    .buttonStyle(.glass)
                }

                Spacer()

                HStack(spacing: 6) {
                    ForEach(0..<totalSteps, id: \.self) { index in
                        Circle()
                            .fill(index == step ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: 7, height: 7)
                    }
                }

                Spacer()

                if step < totalSteps - 1 {
                    Button("Continue") {
                        withAnimation(.snappy(duration: 0.22)) {
                            step = min(totalSteps - 1, step + 1)
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.glassProminent)
                } else {
                    Button("Get Started") {
                        finish()
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.glassProminent)
                }
            }
        }
    }

    // MARK: - Helpers

    private func featureRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func optionCard(
        icon: String,
        title: String,
        subtitle: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary.opacity(0.45))
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .glassEffect(
                isSelected ? .regular.tint(.accentColor).interactive() : .regular.interactive(),
                in: .rect(cornerRadius: 12)
            )
        }
        .buttonStyle(.plain)
    }

    private func finish() {
        ThailaPreferences.hasCompletedOnboarding = true
        onComplete()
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
