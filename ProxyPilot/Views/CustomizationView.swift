import AppKit
import ProxyPilotCore
import SwiftUI

struct CustomizationView: View {
    @EnvironmentObject private var vm: AppViewModel

    private var liquidGlassAppearanceAvailable: Bool {
        if #available(macOS 26.0, *) {
            return true
        }
        return false
    }

    private var effectiveLiquidGlassEnabled: Bool {
        liquidGlassAppearanceAvailable && vm.liquidGlassEnabled
    }

    var body: some View {
        Form {
            appearanceSection
            DisclosureGroup("Provider list organization") { keysProvidersSection }
            homeDashboardSection
            menuBarSection
            resetViewsSection
        }
        .formStyle(.grouped)
    }

    private var appearanceSection: some View {
        Section("Appearance") {
            Picker("Theme", selection: Binding(
                get: { vm.appearancePreference },
                set: { vm.appearancePreference = $0 }
            )) {
                ForEach(AppAppearancePreference.allCases) { preference in
                    Text(preference.title).tag(preference)
                }
            }
            .pickerStyle(.segmented)

            Picker("App gradient", selection: Binding(
                get: { vm.activeGradientPreset },
                set: { vm.chooseGradientPreset($0) }
            )) {
                ForEach(ProxyPilotGradientPreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }
            .pickerStyle(.menu)
            RoundedRectangle(cornerRadius: 8)
                .fill(vm.activeGradientPreset.gradient)
                .frame(height: 28)
                .accessibilityLabel("\(vm.activeGradientPreset.title) gradient preview")
            Text("Updates window washes, decorative highlights and the Dock activity ring throughout ProxyPilot. Status colors keep their meaning.")
                .font(.caption).foregroundStyle(.secondary)
            if vm.seasonalGradientPreset != nil {
                Text("Holiday colors are on through January 6. Your usual choice, \(vm.gradientPreset.title), returns after that. Choose any gradient to switch now.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Toggle("Holiday decorations", isOn: $vm.holidayDecorationsEnabled)
                .toggleStyle(.switch)
            Text("Icicle lights, light snow and an occasional faint firework, from December 1 to January 6. Reduce Motion stops the animation and fireworks.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle(vm.liquidGlassPreferenceTitle, isOn: Binding(
                get: { effectiveLiquidGlassEnabled },
                set: { if liquidGlassAppearanceAvailable { vm.liquidGlassEnabled = $0 } }
            ))
            .toggleStyle(.switch)
            .disabled(!liquidGlassAppearanceAvailable)
            .help(liquidGlassAppearanceAvailable
                  ? vm.liquidGlassPreferenceDescription
                  : "Liquid Glass requires macOS 26 or later.")

            Text(vm.liquidGlassPreferenceDescription)
                .font(.caption)
                .foregroundStyle(.secondary)

            liquidGlassPreview

            if !liquidGlassAppearanceAvailable {
                Text("Liquid Glass requires macOS 26 or later. ProxyPilot will use its standard macOS appearance on this Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Toggle("Interactive Dock Tile", isOn: Binding(
                get: { vm.dockTileInteractiveEnabled },
                set: { vm.setDockTileInteractiveEnabled($0) }
            ))
            .toggleStyle(.switch)
            .help("Replaces the Dock icon with a live LED-style model marquee and activity ring while ProxyPilot is running. On by default.")

            Text("Shows the active model and request activity directly on the Dock icon instead of the plain app icon.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var liquidGlassPreview: some View {
        ViewThatFits {
            HStack {
                Text("Control strip preview")
                    .foregroundStyle(.secondary)

                Spacer()

                liquidGlassPreviewControls
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Control strip preview")
                    .foregroundStyle(.secondary)
                liquidGlassPreviewControls
            }
        }
    }

    private var liquidGlassPreviewControls: some View {
        GlassControlGroup(cornerRadius: 14, padding: 3) {
            HStack(spacing: 2) {
                Label("Start", systemImage: "play.fill")
                    .labelStyle(.titleAndIcon)
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)

                Rectangle()
                    .fill(Color(nsColor: .separatorColor).opacity(0.5))
                    .frame(width: 1, height: 20)
                    .padding(.horizontal, 2)

                Label("Refresh", systemImage: "arrow.triangle.2.circlepath")
                    .labelStyle(.titleAndIcon)
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .environment(\.proxypilotLiquidGlassEnabled, effectiveLiquidGlassEnabled)
    }

    private var windowToolbarSection: some View {
        Section("Window & Toolbar") {
            Picker("Default section", selection: Binding(
                get: { vm.defaultSettingsSection },
                set: { vm.defaultSettingsSection = $0 }
            )) {
                ForEach(SettingsSection.availableSidebarSections(
                    repoGPSRoutingEnabled: vm.repoGPSRoutingFeatureEnabled,
                    epiphyteInstalled: vm.epiphyteFeatureEnabled
                )) { section in
                    Text(section.title).tag(section)
                }
            }
            .pickerStyle(.menu)

            Toggle("Launch at Login", isOn: Binding(
                get: { vm.launchAtLogin },
                set: { _ in vm.toggleLaunchAtLogin() }
            ))
            .toggleStyle(.switch)
            .help("Automatically start ProxyPilot when you log in.")

            LabeledContent("Toolbar status") {
                Text("Hidden when stopped")
                    .foregroundStyle(.secondary)
            }

            Text("ProxyPilot hides the stopped status pill so the toolbar stays quiet. Running, background, recovery, and problem states still appear in the toolbar.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var homeDashboardSection: some View {
        Section("Home Dashboard") {
            Toggle("Xcode quick controls", isOn: Binding(
                get: { vm.visibleHomeDashboardSections.contains(.workflowControls) || vm.visibleHomeDashboardSections.contains(.xcodeAgentRouting) },
                set: {
                    vm.setHomeDashboardSection(.workflowControls, isVisible: $0)
                    vm.setHomeDashboardSection(.xcodeAgentRouting, isVisible: $0)
                }
            )).toggleStyle(.checkbox)
            ForEach(HomeDashboardSection.allCases.filter { $0 != .workflowControls && $0 != .xcodeAgentRouting }) { section in
                Toggle(isOn: Binding(
                    get: { vm.visibleHomeDashboardSections.contains(section) },
                    set: { vm.setHomeDashboardSection(section, isVisible: $0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(section.title)
                        Text(section.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.checkbox)
            }
        }
    }

    private var keysProvidersSection: some View {
        Section("Providers & Models") {
            Text("Choose which built-in providers appear in the Providers & Models browser and use the row controls to change their display order. This only changes the settings view; existing keys and provider routing settings are preserved.")
                .font(.caption)
                .foregroundStyle(.secondary)

            VStack(spacing: 0) {
                ForEach(vm.keysProviderOrder) { item in
                    keysProviderCustomizationRow(item)
                    if item != vm.keysProviderOrder.last {
                        Divider()
                            .padding(.leading, 28)
                    }
                }
            }
            .padding(.vertical, 4)

            Button("Reset provider list") {
                vm.resetKeysProvidersCustomization()
            }
            .buttonStyle(.link)
        }
    }

    private var menuBarSection: some View {
        Section("Menu Bar") {
            Toggle("Show ProxyPilot in the menu bar", isOn: Binding(
                get: { vm.showMenuBarExtra },
                set: { vm.showMenuBarExtra = $0 }
            ))
            .toggleStyle(.switch)

            VStack(alignment: .leading, spacing: 10) {
                ViewThatFits {
                    HStack {
                        Text("Menu bar content")
                            .font(.headline)
                        Spacer()
                        Button("Reset") {
                            vm.resetMenuBarCustomization()
                        }
                        .font(.caption)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Menu bar content")
                            .font(.headline)
                        Button("Reset") {
                            vm.resetMenuBarCustomization()
                        }
                        .font(.caption)
                    }
                }

                ForEach(menuBarCustomizationOrder) { section in
                    menuBarSectionRow(section)
                }

                Text("Open Settings and Quit stay fixed so the menu bar extra always has a recovery path.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .disabled(!vm.showMenuBarExtra)
        }
    }

    private func menuBarSectionRow(_ section: MenuBarSection) -> some View {
        HStack(spacing: 10) {
            Toggle(isOn: Binding(
                get: { vm.visibleMenuBarSections.contains(section) },
                set: { vm.setMenuBarSection(section, isVisible: $0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(section.title)
                    Text(section.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.checkbox)

            Spacer()

            Button {
                moveMenuBarSection(section, up: true)
            } label: {
                Image(systemName: "chevron.up")
            }
            .disabled(menuBarCustomizationOrder.first == section)
            .help("Move \(section.title) up")

            Button {
                moveMenuBarSection(section, up: false)
            } label: {
                Image(systemName: "chevron.down")
            }
            .disabled(menuBarCustomizationOrder.last == section)
            .help("Move \(section.title) down")
        }
    }

    private var menuBarCustomizationOrder: [MenuBarSection] {
        MenuBarSection.visibleOrder(
            from: vm.menuBarSectionOrder,
            excluding: vm.repoGPSRoutingFeatureEnabled ? [] : [.repoGPSRoute]
        )
    }

    private func moveMenuBarSection(_ section: MenuBarSection, up: Bool) {
        vm.menuBarSectionOrder = MenuBarSection.reordered(
            vm.menuBarSectionOrder,
            moving: section,
            up: up,
            excluding: vm.repoGPSRoutingFeatureEnabled ? [] : [.repoGPSRoute]
        )
    }

    private func keysProviderCustomizationRow(_ item: KeysProviderViewItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .help("Provider row")

            Toggle(isOn: Binding(
                get: { vm.visibleKeysProviders.contains(item) },
                set: { vm.setKeysProvider(item.provider, isVisible: $0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.title)
                        providerBadges(for: item.provider)
                    }
                    Text(item.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.checkbox)

            Spacer()

            Button {
                vm.moveKeysProvider(item.provider, up: true)
            } label: {
                Image(systemName: "chevron.up")
            }
            .disabled(vm.keysProviderOrder.first == item)
            .help("Move \(item.title) up")

            Button {
                vm.moveKeysProvider(item.provider, up: false)
            } label: {
                Image(systemName: "chevron.down")
            }
            .disabled(vm.keysProviderOrder.last == item)
            .help("Move \(item.title) down")
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func providerBadges(for provider: UpstreamProvider) -> some View {
        if provider == .qwen {
            providerBadge("New", foreground: .blue, background: .blue.opacity(0.14))
            providerBadge("Beta", foreground: .orange, background: .orange.opacity(0.16))
        } else if provider == .nineRouter {
            providerBadge("New", foreground: .blue, background: .blue.opacity(0.14))
        }
    }

    private func providerBadge(_ title: String, foreground: Color, background: Color) -> some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(background, in: Capsule())
            .foregroundStyle(foreground)
    }

    private var resetViewsSection: some View {
        Section {
            Button("Reset all views to default") {
                vm.resetAllViewCustomizations()
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
        }
    }
}

private extension Color {
    var proxyPilotHexString: String? {
        guard let color = NSColor(self).usingColorSpace(.deviceRGB) else { return nil }
        let red = Int(round(color.redComponent * 255))
        let green = Int(round(color.greenComponent * 255))
        let blue = Int(round(color.blueComponent * 255))
        return String(format: "#%02X%02X%02X", red, green, blue)
    }
}
