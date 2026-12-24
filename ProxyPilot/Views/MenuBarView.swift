import SwiftUI
import ProxyPilotCore

private struct SessionStatsView: View {
    @ObservedObject var state: LocalProxyState
    @ObservedObject var reportCard: SessionReportCard
    let external: Bool
    let upstreamProviderTitle: String
    let estimatedCostText: String?

    var body: some View {
        let count = external ? reportCard.totalRequests : state.sessionRequestCount
        let model = external ? (reportCard.requests.last?.model ?? "") : state.lastModelSeen
        if count > 0 {
            HStack(spacing: 4) {
                Text("\(count) req")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if reportCard.totalTokens > 0 {
                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(reportCard.totalTokensFormatted) tok")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let estimatedCostText {
                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(estimatedCostText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !model.isEmpty {
                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !external && !state.lastUpstreamModelUsed.isEmpty && state.lastUpstreamModelUsed != model {
                        Text("\(state.lastModelSeen) → \(state.lastUpstreamModelUsed)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        Text(model)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Text("via \(upstreamProviderTitle)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct MenuBarView: View {
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var updateService: SoftwareUpdateService
    @Environment(\.openWindow) private var openWindow
    /// Shared with Home and the Routing section via `AppViewModel`.
    ///
    /// This was a view-local `@StateObject` on the reasoning that two readers of
    /// the same `route.json` agree anyway. They do — but Home had no reader at
    /// all, so it had nothing to show for a CLI-owned route and fell back to the
    /// Xcode selection. One owner fixes that and removes the second source of
    /// truth in the same move.
    private var routeControl: RouteControlService { vm.routeControl }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(visibleOrderedSections.enumerated()), id: \.element) { index, section in
                if index > 0 {
                    Divider()
                }
                menuBarSection(section)
            }

            if !visibleOrderedSections.isEmpty {
                Divider()
            }

            Button("Settings…") {
                DashboardNavigation.openSettings(viewModel: vm, openWindow: openWindow)
            }
            .keyboardShortcut(",", modifiers: .command)
            .accessibilityLabel("Open ProxyPilot settings")

            Divider()

            Button("Quit ProxyPilot") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
            .accessibilityLabel("Quit ProxyPilot")
        }
        .onAppear {
            vm.importExternalSessionReportEvents()
        }
        .task {
            await vm.refreshRouteControlNow()
        }
    }

    private var visibleOrderedSections: [MenuBarSection] {
        vm.menuBarSectionOrder.filter {
            vm.visibleMenuBarSections.contains($0)
                && (vm.repoGPSRoutingFeatureEnabled || $0 != .repoGPSRoute)
        }
    }

    /// The RepoGPS route, settable from the third surface.
    ///
    /// Picking here goes through the same `proxypilot route set` the Routing
    /// settings section uses, so the CLI stays the single writer of
    /// `route.json` and its `route.lock` still serializes every switch. The
    /// label carries the restart because applying a route stops and respawns
    /// the daemon, ending any RepoGPS request in flight — a menu has nowhere
    /// good to put a confirmation, so the warning goes in the name.
    @ViewBuilder
    private var repoGPSRoutePicker: some View {
        switch routeControl.availability {
        case .missing:
            Text("RepoGPS route unavailable — ProxyPilot CLI not found")
        case .tooOld:
            Text("RepoGPS route unavailable — CLI predates route control")
        case .ready:
            Picker("RepoGPS Model (restarts proxy)", selection: Binding(
                get: { routeControl.status.model ?? "" },
                set: { newModel in
                    guard !newModel.isEmpty, newModel != routeControl.status.model else { return }
                    guard let provider = routeControl.status.provider
                        ?? (vm.hasSelectedProvider && !vm.hasActiveCustomProvider ? vm.upstreamProvider.rawValue : nil)
                    else { return }
                    guard RouteInterruptionConfirmation.confirm(route: "the RepoGPS proxy") else { return }
                    Task {
                        await routeControl.applyRoute(
                            provider: provider,
                            model: newModel,
                            port: routeControl.status.port
                        )
                    }
                }
            )) {
                if routeControl.status.model == nil {
                    Text("No route selected").tag("")
                }
                ForEach(repoGPSModelChoices, id: \.self) { model in
                    Text(model).tag(model)
                }
            }
            .disabled(routeControl.isApplying)

            // Starting is not switching. Nothing is serving the route, so
            // there is no request to interrupt and no confirmation; and it
            // cannot ride on the picker, which ignores re-picking the current
            // model. `route ensure` starts exactly what `route.json` records.
            if routeControl.status.needsStart {
                Button(routeControl.isApplying ? "Starting RepoGPS Proxy…" : "Start RepoGPS Proxy") {
                    Task { await routeControl.ensureRoute() }
                }
                .disabled(routeControl.isApplying)
                .accessibilityHint("Starts the selected RepoGPS route without changing it")
            }

            if let error = routeControl.lastError {
                Text(error)
            }
        }
    }

    /// Keeps the route's current model selectable even when the GUI has not
    /// discovered it, so opening the menu cannot silently retarget the route.
    private var repoGPSModelChoices: [String] {
        let selection = routeControl.status.provider.flatMap(UpstreamProvider.init(rawValue:)).map(UpstreamSelection.builtIn) ?? .none
        var choices = Array(Set(vm.browserModels(selection).map(\.id))
            .union(vm.modelFavorites.favorites(providerID: selection.id))).sorted()
        if let current = routeControl.status.model, !current.isEmpty, !choices.contains(current) {
            choices.insert(current, at: 0)
        }
        return choices
    }

    /// Each label names the route it acts on. "Start Proxy" read as though it
    /// could start RepoGPS; it only ever started the built-in Xcode proxy.
    @ViewBuilder
    private func quickActionButton(_ action: MenuBarProxyOwnership.Action) -> some View {
        Button(action.title) {
            ProxyControlActionRunner.run(action, vm: vm)
        }
        .accessibilityHint(Self.accessibilityHint(for: action))
    }

    private static func accessibilityHint(for action: MenuBarProxyOwnership.Action) -> String {
        switch action {
        case .startXcodeProxy: return "Starts ProxyPilot's built-in proxy for the Xcode route"
        case .stopXcodeProxy: return "Stops ProxyPilot's built-in proxy for the Xcode route"
        case .restartXcodeProxy, .restartExternalProxy: return "Applies the Xcode route and restarts the local proxy server"
        case .stopRepoGPSRoute: return "Stops the background proxy serving the RepoGPS route"
        case .stopExternalProxy: return "Stops the local proxy server"
        }
    }

    @ViewBuilder
    private func menuBarSection(_ section: MenuBarSection) -> some View {
        switch section {
        case .statusDetails:
            // Named for the route it serves: the probe alone cannot tell the
            // RepoGPS route daemon from any other proxy on the same port.
            let ownership = vm.menuBarProxyOwnership
            HStack(spacing: 6) {
                Circle()
                    .fill(vm.isRunning ? Color.green : Color.secondary)
                    .frame(width: 8, height: 8)
                Text(ownership.statusTitle)
                if let badge = AppBuildBadge.current {
                    Text(badge.text)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(badge.tint.opacity(0.15), in: Capsule())
                        .foregroundStyle(badge.tint)
                }
            }
            .accessibilityLabel(ownership.statusTitle)
        case .modelPicker:
            // Named for its route. An unqualified "Model" read as though it
            // governed everything the proxy serves, when it only ever set the
            // Xcode / Claude Agent route — RepoGPS has its own, below.
            FavoriteModelPicker()
        case .repoGPSRoute:
            repoGPSRoutePicker
        case .sessionStats:
            if vm.isRunning || vm.localProxyState.sessionRequestCount > 0 {
                SessionStatsView(
                    state: vm.localProxyState,
                    reportCard: vm.sessionReportCard,
                    external: vm.showsExternalSession,
                    // The serving provider, not the configured one. The model
                    // beside it has always been observed traffic, so pairing it
                    // with the GUI's Xcode provider produced a sentence whose
                    // two halves described different routes — correct only
                    // while both happened to point at the same provider.
                    upstreamProviderTitle: vm.sessionMenuProviderTitle,
                    estimatedCostText: vm.sessionMenuCostText
                )
            } else {
                Text("No session activity")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .quickActions:
            let actions = vm.menuBarProxyOwnership.actions(isStoppingCLIProxy: vm.isStoppingCLIProxy)
            if actions.isEmpty {
                Text(vm.statusText)
                    .foregroundStyle(.secondary)
            }
            ForEach(actions, id: \.self) { action in
                quickActionButton(action)
            }
        case .updates:
            Button("Check for Updates...") {
                updateService.checkForUpdates()
            }
            .disabled(!updateService.canCheckForUpdates)
            .accessibilityLabel("Check for software updates")
        }
    }
}
