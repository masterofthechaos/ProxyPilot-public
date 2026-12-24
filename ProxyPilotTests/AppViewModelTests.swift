import XCTest
import Darwin
import SwiftUI
import ProxyPilotCore
@testable import ProxyPilot

@MainActor
final class AppViewModelTests: XCTestCase {
    func testGradientPresetPersistsAndResets() {
        let vm = AppViewModel(defaults: defaults)
        XCTAssertEqual(vm.gradientPreset, .violet)
        vm.gradientPreset = .sunset
        XCTAssertEqual(defaults.string(forKey: ProxyPilotGradientPreset.defaultsKey), "sunset")
        XCTAssertEqual(AppViewModel(defaults: defaults).gradientPreset, .sunset)
        XCTAssertEqual(ProxyPilotGradientPreset.allCases, [.violet, .sunset, .evergreen, .gilded])
        XCTAssertEqual(Set(ProxyPilotGradientPreset.allCases.map(\.hexColors)).count, 4)
        for preset in ProxyPilotGradientPreset.allCases {
            XCTAssertEqual(preset.hexColors.count, 3)
            XCTAssertTrue(preset.hexColors.allSatisfy { ProxyPilotAccentColor.normalizedHex($0) == $0 })
        }
        vm.gradientPreset = .gilded
        vm.resetAllViewCustomizations()
        XCTAssertEqual(vm.gradientPreset, .violet)
    }

    func testOnlyGildedPresetReplacesTheWindowBase() {
        XCTAssertEqual(ProxyPilotGradientPreset.gilded.baseHex(for: .dark), "#0A0A0A")
        XCTAssertEqual(ProxyPilotGradientPreset.gilded.baseHex(for: .light), "#FFFFFF")
        for preset in ProxyPilotGradientPreset.allCases where preset != .gilded {
            XCTAssertNil(preset.baseHex(for: .dark))
            XCTAssertNil(preset.baseHex(for: .light))
        }
    }

    func testLightModeBoostsDecorativeSaturationByThirtyPercent() {
        XCTAssertEqual(LightModeVibrance.saturation(0.5, for: .light), 0.65, accuracy: 0.0001)
        XCTAssertEqual(LightModeVibrance.saturation(0.9, for: .light), 1)
        XCTAssertEqual(LightModeVibrance.saturation(0.5, for: .dark), 0.5)
        let violet = Color(proxyPilotHex: "#B27DFB")
        XCTAssertEqual(violet.vibrant(for: .dark), violet)
        let before = NSColor(violet).usingColorSpace(.sRGB)!
        let after = NSColor(violet.vibrant(for: .light)).usingColorSpace(.sRGB)!
        XCTAssertEqual(after.saturationComponent, before.saturationComponent * 1.3, accuracy: 0.01)
        XCTAssertEqual(after.hueComponent, before.hueComponent, accuracy: 0.01)
    }

    func testHolidayDecorationsDefaultOnPersistAndReset() {
        let vm = AppViewModel(defaults: defaults)
        XCTAssertTrue(vm.holidayDecorationsEnabled)
        vm.holidayDecorationsEnabled = false
        XCTAssertFalse(AppViewModel(defaults: defaults).holidayDecorationsEnabled)
        vm.resetAllViewCustomizations()
        XCTAssertTrue(vm.holidayDecorationsEnabled)
    }

    func testAgentSetupDoesNotClaimVerificationWithoutRegistration() {
        let vm = AppViewModel(defaults: defaults)
        XCTAssertFalse(vm.proxyPilotAgentSetupVerified)
        XCTAssertEqual(vm.proxyPilotAgentSetupLabel, "Setup needed")
        XCTAssertEqual(vm.xcodeAgentLiveRouteText, "Model list not checked")
    }

    func testFreshProviderSelectionDoesNotPersistPlaceholder() {
        defaults.set(["old-openai-model"], forKey: ProviderManager.defaultModelsKey(for: .openAI))
        let manager = ProviderManager(defaults: defaults, proxyService: ProxyService())
        XCTAssertFalse(manager.hasSelectedBuiltInProvider)
        XCTAssertTrue(manager.savedDefaultModels.isEmpty)
        XCTAssertFalse(manager.hasUpstreamKey)
        XCTAssertNil(defaults.string(forKey: ProviderManager.upstreamProviderDefaultsKey))
        manager.upstreamProvider = .openRouter
        XCTAssertTrue(manager.hasSelectedBuiltInProvider)
        manager.clearProviderSelection()
        XCTAssertFalse(manager.hasSelectedBuiltInProvider)
        XCTAssertTrue(manager.savedDefaultModels.isEmpty)
        XCTAssertFalse(manager.hasUpstreamKey)
        XCTAssertNil(defaults.string(forKey: ProviderManager.upstreamProviderDefaultsKey))
        XCTAssertTrue(manager.upstreamAPIBaseURLString.isEmpty)
    }

    func testLegacyZAISelectionMigrationRequiresKeyOnlyOnce() {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        XCTAssertNil(ProviderManager.initialProviderSelection(defaults: defaults, hasZAIKey: { false }))
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        XCTAssertEqual(ProviderManager.initialProviderSelection(defaults: defaults, hasZAIKey: { false }), .zAI)
        defaults.removeObject(forKey: ProviderManager.noDefaultProviderMigrationKey)
        XCTAssertEqual(ProviderManager.initialProviderSelection(defaults: defaults, hasZAIKey: { true }), .zAI)
    }

    func testUnselectedProviderBlocksProxyAndNetworkActions() async {
        let vm = AppViewModel(defaults: defaults)
        XCTAssertFalse(vm.hasSelectedProvider)
        XCTAssertEqual(vm.selectedUpstreamSelection, .none)
        XCTAssertThrowsError(try vm.buildBuiltInProxyConfig())
        await vm.fetchUpstreamModels()
        XCTAssertFalse(vm.hasSelectedProvider)
    }

    func testIssue26ProvidersArriveOnceWithoutRestoringOtherHiddenProviders() {
        defaults.set(["openrouter"], forKey: AppViewModel.visibleKeysProvidersDefaultsKey)
        defaults.set(true, forKey: AppViewModel.didMigrateQwenVisibleProviderDefaultsKey)
        defaults.set(true, forKey: AppViewModel.didMigrateNineRouterVisibleProviderDefaultsKey)
        defaults.set(true, forKey: AppViewModel.didMigrateMetaVisibleProviderDefaultsKey)
        let migrated = AppViewModel.decodedVisibleKeysProviders(from: defaults, storedOrderRawValues: ["openrouter"])
        XCTAssertEqual(migrated, [.openRouter, .cerebras, .omlx])
        defaults.set(["openrouter"], forKey: AppViewModel.visibleKeysProvidersDefaultsKey)
        let hiddenAfterUpgrade = AppViewModel.decodedVisibleKeysProviders(from: defaults, storedOrderRawValues: ["openrouter"])
        XCTAssertEqual(hiddenAfterUpgrade, [.openRouter])
    }

    func testMetaBecomesVisibleOnceForCustomizedLegacyProviderLists() {
        defaults.set(["openrouter"], forKey: AppViewModel.visibleKeysProvidersDefaultsKey)
        defaults.set(true, forKey: AppViewModel.didMigrateQwenVisibleProviderDefaultsKey)
        defaults.set(true, forKey: AppViewModel.didMigrateNineRouterVisibleProviderDefaultsKey)
        // Even an earlier candidate may already have normalized the order.
        let order = KeysProviderViewItem.defaultOrder.map(\.rawValue)
        let visible = AppViewModel.decodedVisibleKeysProviders(from: defaults, storedOrderRawValues: order)
        XCTAssertEqual(visible, [.openRouter, .meta])
        XCTAssertTrue(defaults.bool(forKey: AppViewModel.didMigrateMetaVisibleProviderDefaultsKey))
        XCTAssertEqual(Set(defaults.stringArray(forKey: AppViewModel.visibleKeysProvidersDefaultsKey) ?? []), ["openrouter", "meta"])

        defaults.set(["openrouter"], forKey: AppViewModel.visibleKeysProvidersDefaultsKey)
        let hiddenAfterUpgrade = AppViewModel.decodedVisibleKeysProviders(from: defaults, storedOrderRawValues: order)
        XCTAssertEqual(hiddenAfterUpgrade, [.openRouter])
    }

    func testFreshInstallCanHideMetaWithoutMigrationRestoringIt() {
        let order = KeysProviderViewItem.defaultOrder.map(\.rawValue)
        let fresh = AppViewModel.decodedVisibleKeysProviders(from: defaults, storedOrderRawValues: nil)
        XCTAssertTrue(fresh.contains(.meta))
        XCTAssertTrue(defaults.bool(forKey: AppViewModel.didMigrateMetaVisibleProviderDefaultsKey))
        defaults.set(["openai"], forKey: AppViewModel.visibleKeysProvidersDefaultsKey)
        let customized = AppViewModel.decodedVisibleKeysProviders(from: defaults, storedOrderRawValues: order)
        XCTAssertFalse(customized.contains(.meta))
    }

    func testQuitCleanupKeepsMainActorResponsiveDuringBlockingKeyLookup() async {
        let started = expectation(description: "lookup started")
        let releasedBeforeTimeout = expectation(description: "main actor released lookup")
        let release = DispatchSemaphore(value: 0)
        let cleanup = Task { @MainActor in
            await AppViewModel.pruneInputOutputLogsForQuit {
                started.fulfill()
                if release.wait(timeout: .now() + 2) == .success {
                    releasedBeforeTimeout.fulfill()
                }
                return nil
            }
        }
        await fulfillment(of: [started], timeout: 1)
        // This continuation requires the main actor. A synchronous Keychain
        // lookup on it would time out before this signal could be delivered.
        release.signal()
        await cleanup.value
        await fulfillment(of: [releasedBeforeTimeout], timeout: 1)
    }

    func testQuitCleanupAwaitsRemovalOfUntilQuitRecords() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = InputOutputLogStore(url: directory.appendingPathComponent("records.enc"), encryptionKey: Data(repeating: 0x41, count: 32))
        try await store.append(InputOutputLogRecord(timestamp: Date(), source: "gui", path: "/v1/messages", model: "test", provider: "test", wasStreaming: false, statusCode: 200, retentionExpiresAt: nil, deleteOnQuit: true, input: .utf8("synthetic"), output: nil))
        let recorder = InputOutputLoggingRecorder(source: "gui", logStore: store)
        await AppViewModel.pruneInputOutputLogsForQuit { recorder }
        let remaining = try await store.readRecords()
        XCTAssertTrue(remaining.isEmpty)
    }

    private var defaults: UserDefaults!
    private var suiteName: String!

    private var analyticsPromptAvailableInTestHost: Bool {
        let isAlpha = AppBuildBadge.isAlphaBundle(Bundle.main.bundleIdentifier)
        let apiKey = Bundle.main.object(forInfoDictionaryKey: "POSTHOG_API_KEY") as? String
        return !isAlpha && !(apiKey?.isEmpty ?? true)
    }

    override func setUp() {
        super.setUp()
        suiteName = "AppViewModelTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        setenv("PROXYPILOT_KEYCHAIN_SERVICE", "proxypilot.tests.\(suiteName!)", 1)
        setenv("PROXYPILOT_LEGACY_KEYCHAIN_SERVICE", "proxypilot.tests.legacy.\(suiteName!)", 1)
    }

    override func tearDown() {
        if let suiteName {
            UserDefaults().removePersistentDomain(forName: suiteName)
        }
        unsetenv("PROXYPILOT_KEYCHAIN_SERVICE")
        unsetenv("PROXYPILOT_LEGACY_KEYCHAIN_SERVICE")
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testChecklistRejectsProxyURLWithoutHTTPScheme() {
        let vm = AppViewModel(defaults: defaults)
        vm.proxyURLString = "127.0.0.1:4000"
        XCTAssertFalse(vm.checklistIsProxyURLValid)
    }

    func testStartProxyOutOfRangePortReturnsE004() async {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(true, forKey: ProviderManager.noDefaultProviderMigrationKey)
        let vm = AppViewModel(defaults: defaults)
        vm.proxyURLString = "http://127.0.0.1:99999"

        await vm.startProxy()

        XCTAssertEqual(vm.activeIssue?.code, .invalidPortRange)
        XCTAssertTrue(vm.activeIssue?.actions.contains(.resetProxyURL) == true)
    }

    func testInvalidUpstreamBaseProvidesResetAction() async {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(true, forKey: ProviderManager.noDefaultProviderMigrationKey)
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamAPIBaseURLString = "not-a-valid-upstream-url"

        await vm.fetchUpstreamModels()

        XCTAssertEqual(vm.activeIssue?.code, .invalidProxyURL)
        XCTAssertTrue(vm.activeIssue?.actions.contains(.resetUpstreamURL) == true)
    }

    func testResetUpstreamURLRemovesOverrideAndKeepsEffectiveDefault() {
        let vm = AppViewModel(defaults: defaults)
        vm.selectBuiltInUpstreamProvider(.openAI)
        let key = "proxypilot.upstreamAPIBaseURL.\(UpstreamProvider.openAI.rawValue)"
        vm.upstreamAPIBaseURLString = "https://example.com/v1"
        XCTAssertEqual(defaults.string(forKey: key), "https://example.com/v1")

        vm.resetUpstreamAPIBaseURL()

        XCTAssertNil(defaults.object(forKey: key))
        XCTAssertEqual(vm.upstreamAPIBaseURLString, UpstreamProvider.openAI.defaultAPIBaseURL)

        let relaunched = AppViewModel(defaults: defaults)
        XCTAssertEqual(relaunched.upstreamProvider, .openAI)
        XCTAssertEqual(relaunched.upstreamAPIBaseURLString, UpstreamProvider.openAI.defaultAPIBaseURL)
    }

    func testLiquidGlassAppearanceDefaultsOn() {
        let vm = AppViewModel(defaults: defaults)

        XCTAssertTrue(vm.liquidGlassEnabled)
    }

    func testLiquidGlassAppearancePreferencePersists() {
        var vm: AppViewModel? = AppViewModel(defaults: defaults)
        vm?.liquidGlassEnabled = false
        vm = nil

        let relaunched = AppViewModel(defaults: defaults)

        XCTAssertFalse(relaunched.liquidGlassEnabled)
    }

    func testDockTileInteractiveDefaultsOn() {
        let vm = AppViewModel(defaults: defaults)

        XCTAssertTrue(vm.dockTileInteractiveEnabled)
    }

    func testDockTileInteractivePreferencePersists() {
        var vm: AppViewModel? = AppViewModel(defaults: defaults)
        vm?.setDockTileInteractiveEnabled(false)
        vm = nil

        let relaunched = AppViewModel(defaults: defaults)

        XCTAssertFalse(relaunched.dockTileInteractiveEnabled)
    }

    func testSetDockTileInteractiveEnabledFiresPostHogEventOnlyOnEnableTransition() {
        defaults.set(false, forKey: "proxypilot.dockTileInteractiveEnabled")
        var capturedEvents: [(name: String, properties: [String: String])] = []
        let telemetryService = TelemetryService(
            defaults: defaults,
            baseDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true),
            postHogDeliveryEnabled: false,
            protectedInternalMarkerURL: nil,
            remoteCaptureHook: { name, properties in
                capturedEvents.append((name: name, properties: properties))
            }
        )
        let vm = AppViewModel(defaults: defaults, telemetryService: telemetryService)
        vm.telemetryOptIn = true

        vm.setDockTileInteractiveEnabled(true)
        XCTAssertEqual(capturedEvents.filter { $0.name == "dock_tile_interactive_enabled" }.count, 1)

        // Re-enabling while already on, and disabling, must not fire the event again.
        vm.setDockTileInteractiveEnabled(true)
        vm.setDockTileInteractiveEnabled(false)
        XCTAssertEqual(capturedEvents.filter { $0.name == "dock_tile_interactive_enabled" }.count, 1)
    }

    func testDockTileInteractiveEnabledLoadedFromDefaultsDoesNotFireTelemetry() {
        defaults.set(true, forKey: "proxypilot.dockTileInteractiveEnabled")
        var capturedEvents: [(name: String, properties: [String: String])] = []
        let telemetryService = TelemetryService(
            defaults: defaults,
            baseDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true),
            postHogDeliveryEnabled: false,
            protectedInternalMarkerURL: nil,
            remoteCaptureHook: { name, properties in
                capturedEvents.append((name: name, properties: properties))
            }
        )
        let vm = AppViewModel(defaults: defaults, telemetryService: telemetryService)
        vm.telemetryOptIn = true

        XCTAssertTrue(vm.dockTileInteractiveEnabled)
        XCTAssertFalse(capturedEvents.contains { $0.name == "dock_tile_interactive_enabled" })
    }

    func testResetToFreshInstallResetsDockTileInteractivePreference() async {
        let vm = AppViewModel(defaults: defaults)
        vm.setDockTileInteractiveEnabled(false)

        await vm.resetToFreshInstall()

        XCTAssertTrue(vm.dockTileInteractiveEnabled)
    }

    func testPromptCachingModeDefaultsToAutoAndPersists() {
        var vm: AppViewModel? = AppViewModel(defaults: defaults)

        XCTAssertEqual(vm?.promptCachingMode, .computeCacheHints)
        XCTAssertEqual(vm?.promptCachingConfiguration.mode, .computeCacheHints)
        XCTAssertTrue(vm?.promptCachingConfiguration.canonicalizeJSONForCache == true)

        vm?.promptCachingMode = .observeOnly
        vm = nil

        let relaunched = AppViewModel(defaults: defaults)

        XCTAssertEqual(relaunched.promptCachingMode, .observeOnly)
        XCTAssertEqual(relaunched.promptCachingConfiguration.mode, .observeOnly)
        XCTAssertFalse(relaunched.promptCachingConfiguration.canonicalizeJSONForCache)
    }

    func testContextCompactionDefaultsOffAndPersists() {
        var vm: AppViewModel? = AppViewModel(defaults: defaults)

        XCTAssertFalse(vm?.contextCompactionEnabled ?? true)
        XCTAssertFalse(vm?.contextCompactionConfiguration.isEnabled ?? true)

        vm?.contextCompactionEnabled = true
        vm = nil

        // The preference persists so an early opt-in survives the feature
        // gate opening later; the *effective* configuration is asserted in
        // testContextCompactionConfigurationIsFeatureGated.
        let relaunched = AppViewModel(defaults: defaults)
        XCTAssertTrue(relaunched.contextCompactionEnabled)
    }

    func testContextCompactionConfigurationIsFeatureGated() throws {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(true, forKey: ProviderManager.noDefaultProviderMigrationKey)
        // Ruleset v2 (2026-07-14 Xcode-wall capture) opens the MVP feature
        // gate, so the effective configuration follows the user preference.
        XCTAssertTrue(ContextCompactionFeatureGate.isAvailable)

        let vm = AppViewModel(defaults: defaults)
        vm.proxyURLString = "http://127.0.0.1:4000"

        vm.contextCompactionEnabled = true
        XCTAssertTrue(vm.contextCompactionConfiguration.isEnabled)
        XCTAssertTrue(try vm.buildBuiltInProxyConfig().contextCompaction.isEnabled)

        vm.contextCompactionEnabled = false
        XCTAssertFalse(vm.contextCompactionConfiguration.isEnabled)
        XCTAssertFalse(try vm.buildBuiltInProxyConfig().contextCompaction.isEnabled)
    }

    func testAgentModeDefaultsToClaudeAndPersistsProxyPilotSelection() {
        var vm: AppViewModel? = AppViewModel(defaults: defaults)

        XCTAssertEqual(vm?.selectedAgentMode, .claudeAgent)
        vm?.selectedAgentMode = .proxyPilotAgent
        vm = nil

        let relaunched = AppViewModel(defaults: defaults)
        XCTAssertEqual(relaunched.selectedAgentMode, .proxyPilotAgent)
    }

    func testAgentModelSelectionIsSharedAcrossBothAgentModes() {
        // Parity pin: there is no separate ProxyPilot-Agent model state. Both modes are
        // routed by the same effectiveXcodeAgentModel, so a model chosen in one mode
        // must survive a switch to the other. If this ever diverges, the two cards need
        // separate pickers rather than the shared one they render today.
        let vm = AppViewModel(defaults: defaults)
        vm.selectedAgentMode = .claudeAgent
        vm.selectedXcodeAgentModel = "google/gemini-3.5-flash"

        vm.selectedAgentMode = .proxyPilotAgent
        XCTAssertEqual(vm.selectedXcodeAgentModel, "google/gemini-3.5-flash")
        XCTAssertEqual(vm.effectiveXcodeAgentModel, "google/gemini-3.5-flash")

        vm.selectedXcodeAgentModel = "anthropic/claude-opus-5"
        vm.selectedAgentMode = .claudeAgent
        XCTAssertEqual(vm.selectedXcodeAgentModel, "anthropic/claude-opus-5")
    }

    func testAgentRouteScopeNoteWarnsAboutLaunchTimeHintOnlyInProxyPilotAgentMode() {
        // OpenCode uses the active-route alias in the same Xcode conversation.
        // The compatibility path retains its own explanation of route changes.
        let vm = AppViewModel(defaults: defaults)

        vm.selectedAgentMode = .claudeAgent
        XCTAssertFalse(vm.xcodeAgentRouteScopeNote.contains("same Xcode conversation"))

        vm.selectedAgentMode = .proxyPilotAgent
        if vm.showsAgentModeChoice {
            XCTAssertTrue(vm.xcodeAgentRouteScopeNote.contains("same Xcode conversation"))
        } else {
            // No qualifying Xcode on this host: the mode choice is hidden, so the note
            // correctly stays on the Claude wording regardless of the stored selection.
            XCTAssertFalse(vm.xcodeAgentRouteScopeNote.contains("same Xcode conversation"))
        }
    }

    func testAgentRuntimeRefreshReportsNotInstalledForEmptyManagedRoot() async {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("proxypilot-agent-vm-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let runtime = AgentRuntimeManager(
            layout: ManagedAgentRuntimeLayout(
                root: root.appendingPathComponent("runtime"),
                configDirectory: root.appendingPathComponent("claude-config")
            )
        )
        let registration = ACPRegistrationManager(
            acpDirectoryURL: root.appendingPathComponent("registrations"),
            executablePath: root.appendingPathComponent("bin/proxypilot-agent").path
        )
        let vm = AppViewModel(
            defaults: defaults,
            agentRuntimeManager: runtime,
            agentRegistrationManager: registration
        )

        await vm.refreshProxyPilotAgentState()

        XCTAssertEqual(vm.agentRuntimeStatus, .notInstalled)
        XCTAssertEqual(vm.proxyPilotAgentStatusText, "Not installed")
    }

    func testBuiltInProxyConfigCarriesPromptCachingMode() throws {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(true, forKey: ProviderManager.noDefaultProviderMigrationKey)
        let vm = AppViewModel(defaults: defaults)
        vm.promptCachingMode = .off

        let config = try vm.buildBuiltInProxyConfig()

        XCTAssertEqual(config.promptCaching.mode, .off)
        XCTAssertFalse(config.promptCaching.recordsProviderCacheTelemetry)
    }

    func testLocalProvidersDescribeAutomaticBillingMetadataRemoval() {
        let vm = AppViewModel(defaults: defaults)
        vm.promptCachingMode = .computeCacheHints

        for provider in [UpstreamProvider.ollama, .lmStudio, .rapidMLX] {
            vm.upstreamProvider = provider
            XCTAssertTrue(vm.promptCachingProviderStatusText.contains("removes volatile Claude billing metadata"))
        }
    }

    func testLocalModelChecksNeverReadCredentials() async throws {
        for provider in [UpstreamProvider.ollama, .lmStudio, .rapidMLX] {
            let server = NIOProxyServer()
            let port = try await server.start(config: ProxyConfiguration(
                port: 0, upstreamProvider: provider, allowedModels: ["local-fixture"], requiresAuth: false
            ))
            var credentialReads = 0
            let vm = AppViewModel(defaults: defaults, localCredentialResolver: {
                credentialReads += 1
                throw CocoaError(.userCancelled)
            })
            vm.selectBuiltInUpstreamProvider(provider)
            vm.useBuiltInProxy = true
            vm.requireLocalAuth = false
            vm.proxyURLString = "http://127.0.0.1:\(port)"
            vm.isRunning = true
            await vm.testModels()
            XCTAssertTrue(vm.modelsJSON.contains("local-fixture"))
            vm.isRunning = true
            await vm.refreshXcodeVisibleModels()
            XCTAssertTrue(vm.xcodeVisibleModelsSnapshot.modelIDs.contains("local-fixture"))
            XCTAssertEqual(credentialReads, 0, provider.rawValue)
            try await server.stop()
        }
    }

    func testLocalXcodeConfigurationDoesNotReadDeniedCredential() throws {
        for provider in [UpstreamProvider.ollama, .lmStudio, .rapidMLX] {
            var credentialReads = 0
            let vm = AppViewModel(defaults: defaults, localCredentialResolver: {
                credentialReads += 1
                throw CocoaError(.userCancelled)
            })
            vm.selectBuiltInUpstreamProvider(provider)
            vm.useBuiltInProxy = true
            vm.requireLocalAuth = false
            let config = try vm.buildBuiltInProxyConfig()
            XCTAssertFalse(config.requiresAuthForProtectedRoutes)
            let data = try vm.xcodeAgentSettingsData()
            let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let env = try XCTUnwrap(root["env"] as? [String: String])
            XCTAssertEqual(env["ANTHROPIC_AUTH_TOKEN"], "proxypilot-local-noauth")
            XCTAssertTrue(vm.diyInstallCommands.contains("proxypilot-local-noauth"))
            XCTAssertEqual(credentialReads, 0, provider.rawValue)
        }
    }

    func testLocalXcodeConfigurationHonorsExplicitAuthentication() throws {
        for provider in [UpstreamProvider.ollama, .lmStudio, .rapidMLX] {
            var credentialReads = 0
            let vm = AppViewModel(defaults: defaults, localCredentialResolver: {
                credentialReads += 1
                throw CocoaError(.userCancelled)
            })
            vm.selectBuiltInUpstreamProvider(provider)
            vm.requireLocalAuth = true
            XCTAssertThrowsError(try vm.xcodeAgentSettingsData())
            XCTAssertThrowsError(try vm.buildBuiltInProxyConfig())
            XCTAssertEqual(credentialReads, 2)
        }
    }

    func testCredentialBackedXcodeConfigurationStillRequiresCredential() throws {
        try KeychainService.set("upstream-fixture", forKey: .openRouterAPIKey)
        defer { try? KeychainService.delete(key: .openRouterAPIKey) }
        var credentialReads = 0
        let vm = AppViewModel(defaults: defaults, localCredentialResolver: {
            credentialReads += 1
            throw CocoaError(.userCancelled)
        })
        vm.selectBuiltInUpstreamProvider(.openRouter)
        vm.requireLocalAuth = false
        XCTAssertThrowsError(try vm.xcodeAgentSettingsData())
        XCTAssertThrowsError(try vm.buildBuiltInProxyConfig())
        XCTAssertFalse(vm.diyInstallCommands.contains("proxypilot-local-noauth"))
        XCTAssertEqual(credentialReads, 3)
    }

    func testBuiltInProxyConfigAutomaticallyProtectsStoredUpstreamKey() throws {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(true, forKey: ProviderManager.noDefaultProviderMigrationKey)
        try KeychainService.set("sk-test", forKey: .zaiAPIKey)
        let vm = AppViewModel(defaults: defaults)
        vm.requireLocalAuth = false

        let config = try vm.buildBuiltInProxyConfig()

        XCTAssertEqual(config.upstreamAPIKey, "sk-test")
        XCTAssertTrue(config.requiresAuth)
        XCTAssertTrue(config.requiresAuthForProtectedRoutes)
        XCTAssertTrue(config.masterKey.hasPrefix(LocalProxyCredential.generatedPrefix))
        XCTAssertEqual(KeychainService.get(key: .litellmMasterKey), config.masterKey)
    }

    func testBuiltInProxyConfigUsesExistingLocalCredentialForStoredUpstreamKey() throws {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(true, forKey: ProviderManager.noDefaultProviderMigrationKey)
        try KeychainService.set("sk-test", forKey: .zaiAPIKey)
        try KeychainService.set("local-secret", forKey: .litellmMasterKey)
        let vm = AppViewModel(defaults: defaults)
        vm.requireLocalAuth = false

        let config = try vm.buildBuiltInProxyConfig()

        XCTAssertEqual(config.upstreamAPIKey, "sk-test")
        XCTAssertTrue(config.requiresAuth)
        XCTAssertEqual(config.masterKey, "local-secret")
        XCTAssertTrue(config.requiresAuthForProtectedRoutes)
        XCTAssertTrue(config.denyRequestsWhenAllowlistEmpty)
    }

    func testBuiltInProxyConfigGeneratesCredentialWhenLocalAuthEnabled() throws {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(true, forKey: ProviderManager.noDefaultProviderMigrationKey)
        try KeychainService.set("sk-test", forKey: .zaiAPIKey)
        let vm = AppViewModel(defaults: defaults)
        vm.requireLocalAuth = true

        let config = try vm.buildBuiltInProxyConfig()

        XCTAssertTrue(config.requiresAuthForProtectedRoutes)
        XCTAssertTrue(config.masterKey.hasPrefix(LocalProxyCredential.generatedPrefix))
    }

    func testBuiltInProxyConfigDoesNotAllowAllFetchedModelsWhenSelectionIsEmpty() throws {
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamProvider = .ollama
        vm.upstreamModels = [
            UpstreamModel(id: "cheap-allowed", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
            UpstreamModel(id: "expensive-policy-disallowed", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
        ]
        vm.selectedUpstreamModels = []
        vm.selectedXcodeAgentModel = ""

        let config = try vm.buildBuiltInProxyConfig()

        XCTAssertTrue(config.allowedModels.isEmpty)
    }

    func testBuiltInProxyConfigUsesOnlySelectedAndSavedDefaultsWithFetchedModels() throws {
        defaults.set(["saved-default"], forKey: ProviderManager.defaultModelsKey(for: .ollama))
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamProvider = .ollama
        vm.upstreamModels = [
            UpstreamModel(id: "selected-live", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
            UpstreamModel(id: "unselected-live", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
            UpstreamModel(id: "saved-default", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
        ]
        vm.selectedUpstreamModels = ["selected-live"]
        vm.selectedXcodeAgentModel = "unselected-live"

        let config = try vm.buildBuiltInProxyConfig()

        XCTAssertEqual(config.allowedModels, ["saved-default", "selected-live"])
    }

    func testInputOutputLoggingDefaultsOffWithDefaultRetention() {
        let vm = AppViewModel(defaults: defaults)

        XCTAssertFalse(vm.inputOutputLoggingEnabled)
        XCTAssertFalse(vm.inputOutputLoggingRecordInputs)
        XCTAssertFalse(vm.inputOutputLoggingRecordOutputs)
        XCTAssertFalse(vm.inputOutputLoggingCLIEnabled)
        XCTAssertEqual(vm.inputOutputLoggingRetention, .twentyFourHoursDefault)
        XCTAssertFalse(vm.inputOutputLoggingExternalStorageEnabled)
    }

    func testInputOutputLoggingPreferencesPersistAcrossRelaunch() {
        var vm: AppViewModel? = AppViewModel(defaults: defaults)
        vm?.confirmInputOutputLoggingEnabled()
        vm?.setInputOutputRecordInputs(false)
        vm?.inputOutputLoggingCLIEnabled = true
        vm?.inputOutputLoggingRetention = .sixHours
        vm?.inputOutputLoggingExternalStoragePath = "/Volumes/External/ProxyPilotLogs"
        vm?.inputOutputLoggingExternalStorageEnabled = true
        vm = nil

        let relaunched = AppViewModel(defaults: defaults)

        XCTAssertTrue(relaunched.inputOutputLoggingEnabled)
        XCTAssertFalse(relaunched.inputOutputLoggingRecordInputs)
        XCTAssertTrue(relaunched.inputOutputLoggingRecordOutputs)
        XCTAssertTrue(relaunched.inputOutputLoggingCLIEnabled)
        XCTAssertEqual(relaunched.inputOutputLoggingRetention, .sixHours)
        XCTAssertTrue(relaunched.inputOutputLoggingExternalStorageEnabled)
        XCTAssertEqual(relaunched.inputOutputLoggingExternalStoragePath, "/Volumes/External/ProxyPilotLogs")
    }

    func testSetInputOutputLoggingExternalStorageEnabledRequiresPathFirst() {
        let vm = AppViewModel(defaults: defaults)
        vm.confirmInputOutputLoggingEnabled()

        vm.setInputOutputLoggingExternalStorageEnabled(true)
        XCTAssertFalse(vm.inputOutputLoggingExternalStorageEnabled, "Enabling without a chosen folder should be a no-op")

        vm.inputOutputLoggingExternalStoragePath = "/Volumes/External/ProxyPilotLogs"
        vm.setInputOutputLoggingExternalStorageEnabled(true)
        XCTAssertTrue(vm.inputOutputLoggingExternalStorageEnabled)

        vm.setInputOutputLoggingExternalStorageEnabled(false)
        XCTAssertFalse(vm.inputOutputLoggingExternalStorageEnabled)
        XCTAssertEqual(vm.inputOutputLoggingExternalStoragePath, "/Volumes/External/ProxyPilotLogs", "Disabling should not forget the chosen folder")
    }

    func testInputOutputLoggingExternalStorageReachabilityReflectsDirectoryExistence() throws {
        let vm = AppViewModel(defaults: defaults)
        vm.confirmInputOutputLoggingEnabled()

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        vm.inputOutputLoggingExternalStoragePath = directory.path
        vm.setInputOutputLoggingExternalStorageEnabled(true)
        XCTAssertTrue(vm.isInputOutputLoggingExternalStorageReachable)

        try FileManager.default.removeItem(at: directory)
        XCTAssertFalse(vm.isInputOutputLoggingExternalStorageReachable)
    }

    func testInputOutputLoggingWritesSharedCorePreferencesWhenStoreProvided() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = InputOutputLoggingPreferencesStore(
            url: directory.appendingPathComponent("settings.json")
        )
        let vm = AppViewModel(
            defaults: defaults,
            inputOutputLoggingPreferencesStore: store
        )

        vm.confirmInputOutputLoggingEnabled()
        vm.inputOutputLoggingCLIEnabled = true
        vm.inputOutputLoggingRetention = .sixHours

        let preferences = try store.load()
        XCTAssertTrue(preferences.enabled)
        XCTAssertTrue(preferences.recordInputs)
        XCTAssertTrue(preferences.recordOutputs)
        XCTAssertTrue(preferences.cliEnabled)
        XCTAssertEqual(preferences.retention, .sixHours)
    }

    func testInputOutputLoggingDisablesWhenInputsAndOutputsAreOff() {
        let vm = AppViewModel(defaults: defaults)

        vm.confirmInputOutputLoggingEnabled()
        vm.setInputOutputRecordInputs(false)
        vm.setInputOutputRecordOutputs(false)

        XCTAssertFalse(vm.inputOutputLoggingEnabled)
        XCTAssertFalse(vm.inputOutputLoggingCLIEnabled)
        XCTAssertFalse(vm.inputOutputLoggingExternalStorageEnabled)
    }

    func testRefreshSessionHistoryLoadsAllTimeUsage() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let reportURL = directory.appendingPathComponent("session-report.jsonl")
        try SessionReportStore.append(
            SessionReportEvent(
                source: "gui",
                sessionID: "session-a",
                record: RequestRecord(
                    timestamp: Date(timeIntervalSince1970: 100),
                    model: "gpt-4o",
                    promptTokens: 10,
                    completionTokens: 5,
                    durationSeconds: 1.0,
                    path: "/v1/chat/completions",
                    wasStreaming: false
                )
            ),
            to: reportURL
        )
        try SessionReportStore.append(
            SessionReportEvent(
                source: "cli",
                sessionID: "session-b",
                record: RequestRecord(
                    timestamp: Date(timeIntervalSince1970: 200),
                    model: "claude-3.5",
                    promptTokens: 20,
                    completionTokens: 10,
                    durationSeconds: 2.0,
                    path: "/v1/messages",
                    wasStreaming: true
                )
            ),
            to: reportURL
        )

        let vm = AppViewModel(defaults: defaults, sessionReportURL: reportURL)
        await vm.refreshSessionHistory()

        XCTAssertEqual(vm.sessionHistorySessions.count, 2)
        XCTAssertEqual(vm.allTimeUsage.requestCount, 2)
        XCTAssertEqual(vm.allTimeUsage.sessionCount, 2)
        XCTAssertEqual(vm.allTimeUsage.totalTokens, 45)
        XCTAssertEqual(vm.allTimeUsage.sourceShares.map(\.source), ["cli", "gui"])
    }

    func testCustomizationDefaultsPreserveCurrentExperience() {
        let vm = AppViewModel(defaults: defaults)

        XCTAssertEqual(vm.appearancePreference, .system)
        XCTAssertEqual(vm.proxyPilotAccentHex, ProxyPilotAccentColor.defaultHex)
        XCTAssertTrue(vm.showMenuBarExtra)
        XCTAssertEqual(vm.menuBarSectionOrder, MenuBarSection.defaultOrder)
        XCTAssertEqual(vm.visibleMenuBarSections, Set(MenuBarSection.defaultOrder))
        XCTAssertEqual(vm.visibleHomeDashboardSections, Set(HomeDashboardSection.allCases))
        XCTAssertEqual(vm.defaultSettingsSection, .home)
        XCTAssertEqual(vm.keysProviderOrder, KeysProviderViewItem.defaultOrder)
        XCTAssertEqual(vm.visibleKeysProviders, Set(KeysProviderViewItem.defaultOrder))
    }

    func testRunInBackgroundDefaultsToFalse() {
        let vm = AppViewModel(defaults: defaults)

        XCTAssertFalse(vm.runInBackground)
    }

    func testRunInBackgroundPreferencePersists() {
        var vm: AppViewModel? = AppViewModel(defaults: defaults)
        vm?.runInBackground = true
        vm = nil

        let relaunched = AppViewModel(defaults: defaults)

        XCTAssertTrue(relaunched.runInBackground)
    }

    func testEnablingRunInBackgroundForcesMenuBarExtraOn() {
        let vm = AppViewModel(defaults: defaults)
        vm.showMenuBarExtra = false
        vm.runInBackground = true

        XCTAssertTrue(vm.showMenuBarExtra)
        XCTAssertTrue(vm.runInBackground)
    }

    func testDisablingMenuBarExtraWhileRunningInBackgroundKeepsItEnabled() {
        let vm = AppViewModel(defaults: defaults)
        vm.runInBackground = true
        vm.showMenuBarExtra = false

        XCTAssertTrue(vm.runInBackground)
        XCTAssertTrue(vm.showMenuBarExtra)
        XCTAssertEqual(defaults.object(forKey: AppViewModel.showMenuBarExtraDefaultsKey) as? Bool, true)
    }

    func testBackgroundModeRestoresMenuBarExtraDuringInitialization() {
        defaults.set(true, forKey: "proxypilot.runInBackground")
        defaults.set(false, forKey: AppViewModel.showMenuBarExtraDefaultsKey)

        let vm = AppViewModel(defaults: defaults)

        XCTAssertTrue(vm.runInBackground)
        XCTAssertTrue(vm.showMenuBarExtra)
        XCTAssertEqual(defaults.object(forKey: AppViewModel.showMenuBarExtraDefaultsKey) as? Bool, true)
    }

    func testToolbarStatusHidesPlainStoppedStateOnly() {
        let vm = AppViewModel(defaults: defaults)

        vm.statusText = AppViewModel.statusText(for: .stopped)
        XCTAssertFalse(vm.shouldShowToolbarStatus)

        vm.statusText = AppViewModel.statusText(for: .runningExternal)
        XCTAssertTrue(vm.shouldShowToolbarStatus)

        vm.statusText = AppViewModel.statusText(for: .portOccupied(statusCode: 401))
        XCTAssertTrue(vm.shouldShowToolbarStatus)
    }

    func testRepoGPSRoutingUsesExistingInstallationFlag() {
        let vm = AppViewModel(defaults: defaults)

        XCTAssertEqual(vm.repoGPSRoutingFeatureEnabled, RepoGPSRoutingFeatureFlag.current)
        XCTAssertEqual(
            SettingsSection.availableSidebarSections(
                repoGPSRoutingEnabled: vm.repoGPSRoutingFeatureEnabled
            ).contains(.harnesses), vm.repoGPSRoutingFeatureEnabled
        )
    }

    func testCustomizationPreferencesPersistAcrossRelaunch() {
        var vm: AppViewModel? = AppViewModel(defaults: defaults)
        vm?.appearancePreference = .dark
        vm?.proxyPilotAccentHex = "#FF2D55"
        vm?.showMenuBarExtra = false
        vm?.menuBarSectionOrder = [.quickActions, .statusDetails, .updates, .modelPicker, .sessionStats]
        vm?.visibleMenuBarSections = [.statusDetails, .quickActions]
        vm?.visibleHomeDashboardSections = [.sessionSummary, .sessionReportCard]
        vm?.defaultSettingsSection = .customization
        vm?.keysProviderOrder = [.openAI, .zAI, .openRouter, .xAI, .chutes, .groq, .google, .deepSeek, .mistral, .miniMax, .miniMaxCN, .qwen, .nineRouter, .ollama, .lmStudio]
        vm?.visibleKeysProviders = [.openAI, .zAI]
        vm = nil

        let relaunched = AppViewModel(defaults: defaults)

        XCTAssertEqual(relaunched.appearancePreference, .dark)
        XCTAssertEqual(relaunched.proxyPilotAccentHex, "#FF2D55")
        XCTAssertFalse(relaunched.showMenuBarExtra)
        // The stored order predates `.repoGPSRoute`, so normalization appends
        // it rather than dropping a section the user has never seen.
        XCTAssertEqual(relaunched.menuBarSectionOrder, [.quickActions, .statusDetails, .updates, .modelPicker, .sessionStats, .repoGPSRoute])
        // Assigning `menuBarSectionOrder` above persisted its normalized form,
        // which already names every section — so nothing here reads as new and
        // the user's hidden sections stay hidden.
        XCTAssertEqual(relaunched.visibleMenuBarSections, [.statusDetails, .quickActions])
        XCTAssertEqual(relaunched.visibleHomeDashboardSections, [.sessionSummary, .sessionReportCard])
        XCTAssertEqual(relaunched.defaultSettingsSection, .customization)
        XCTAssertEqual(relaunched.keysProviderOrder.first, .openAI)
        XCTAssertEqual(relaunched.keysProviderOrder.dropFirst().first, .zAI)
        XCTAssertEqual(relaunched.visibleKeysProviders, [.openAI, .zAI])
    }

    func testCustomizationResetRestoresDefaults() async {
        let vm = AppViewModel(defaults: defaults)
        vm.appearancePreference = .dark
        vm.proxyPilotAccentHex = "#FF2D55"
        vm.showMenuBarExtra = false
        vm.menuBarSectionOrder = [.quickActions, .statusDetails, .updates, .modelPicker, .sessionStats]
        vm.visibleMenuBarSections = [.statusDetails, .quickActions]
        vm.visibleHomeDashboardSections = [.sessionSummary]
        vm.defaultSettingsSection = .customization
        vm.keysProviderOrder = [.openAI, .zAI, .openRouter, .xAI, .chutes, .groq, .google, .deepSeek, .mistral, .miniMax, .miniMaxCN, .qwen, .nineRouter, .ollama, .lmStudio]
        vm.visibleKeysProviders = [.openAI]

        await vm.resetToFreshInstall()

        XCTAssertEqual(vm.appearancePreference, .system)
        XCTAssertEqual(vm.proxyPilotAccentHex, ProxyPilotAccentColor.defaultHex)
        XCTAssertTrue(vm.showMenuBarExtra)
        XCTAssertEqual(vm.menuBarSectionOrder, MenuBarSection.defaultOrder)
        XCTAssertEqual(vm.visibleMenuBarSections, Set(MenuBarSection.defaultOrder))
        XCTAssertEqual(vm.visibleHomeDashboardSections, Set(HomeDashboardSection.allCases))
        XCTAssertEqual(vm.defaultSettingsSection, .home)
        XCTAssertEqual(vm.keysProviderOrder, KeysProviderViewItem.defaultOrder)
        XCTAssertEqual(vm.visibleKeysProviders, Set(KeysProviderViewItem.defaultOrder))
        XCTAssertTrue(defaults.bool(forKey: AppViewModel.didMigrateMetaVisibleProviderDefaultsKey))
        vm.setKeysProvider(.meta, isVisible: false)
        let afterResetCustomization = AppViewModel.decodedVisibleKeysProviders(
            from: defaults, storedOrderRawValues: vm.keysProviderOrder.map(\.rawValue)
        )
        XCTAssertFalse(afterResetCustomization.contains(.meta))
    }

    /// The real upgrade path: preferences written by a build that predates
    /// `.repoGPSRoute`. The new section must arrive visible, or the RepoGPS
    /// route control is invisible to exactly the users who customized their
    /// menu bar — and it is one of the three surfaces that route is meant to
    /// be settable from.
    func testSectionAddedAfterPreferencesWereWrittenArrivesVisible() {
        let legacySections: [MenuBarSection] = [.statusDetails, .modelPicker, .sessionStats, .quickActions, .updates]
        defaults.set(
            legacySections.map(\.rawValue),
            forKey: AppViewModel.menuBarSectionOrderDefaultsKey
        )
        defaults.set(
            [MenuBarSection.statusDetails.rawValue, MenuBarSection.modelPicker.rawValue].map { $0 },
            forKey: AppViewModel.visibleMenuBarSectionsDefaultsKey
        )

        let vm = AppViewModel(defaults: defaults)

        XCTAssertTrue(vm.visibleMenuBarSections.contains(.repoGPSRoute))
        // Sections the user hid in the old build stay hidden.
        XCTAssertFalse(vm.visibleMenuBarSections.contains(.sessionStats))
        XCTAssertFalse(vm.visibleMenuBarSections.contains(.quickActions))
        XCTAssertTrue(vm.visibleMenuBarSections.contains(.statusDetails))
        XCTAssertTrue(vm.menuBarSectionOrder.contains(.repoGPSRoute))
    }

    /// A section the user deliberately hid must stay hidden across a version
    /// that adds new sections — the "new sections arrive visible" rule keys off
    /// absence from the stored *order*, not absence from the visible list.
    func testDeliberatelyHiddenSectionsStayHiddenWhenNewSectionsAppear() {
        defaults.set(
            MenuBarSection.allCases.map(\.rawValue),
            forKey: AppViewModel.menuBarSectionOrderDefaultsKey
        )
        defaults.set(
            [MenuBarSection.quickActions.rawValue],
            forKey: AppViewModel.visibleMenuBarSectionsDefaultsKey
        )

        let vm = AppViewModel(defaults: defaults)

        // Every section is present in the stored order, so nothing is new and
        // nothing is force-shown.
        XCTAssertEqual(vm.visibleMenuBarSections, [.quickActions])
        XCTAssertFalse(vm.visibleMenuBarSections.contains(.repoGPSRoute))
    }

    func testMenuBarCustomizationNormalizesStoredUnknownMissingAndDuplicateSections() {
        defaults.set(
            [
                MenuBarSection.quickActions.rawValue,
                "unknown",
                MenuBarSection.quickActions.rawValue,
                MenuBarSection.statusDetails.rawValue
            ],
            forKey: AppViewModel.menuBarSectionOrderDefaultsKey
        )
        defaults.set(
            [
                MenuBarSection.quickActions.rawValue,
                "unknown",
                MenuBarSection.quickActions.rawValue
            ],
            forKey: AppViewModel.visibleMenuBarSectionsDefaultsKey
        )

        let vm = AppViewModel(defaults: defaults)

        // Unknown entries dropped, duplicates collapsed, and every section the
        // stored order omits — including the newly added `.repoGPSRoute` —
        // restored in `defaultOrder` position.
        XCTAssertEqual(vm.menuBarSectionOrder, [.quickActions, .statusDetails, .modelPicker, .repoGPSRoute, .sessionStats, .updates])
        // The stored order names only `quickActions` and `statusDetails`, so
        // every other section reads as postdating these preferences and comes
        // back visible. `statusDetails` remains hidden: it is in the stored
        // order but not the stored visible list, which is a real hide.
        XCTAssertEqual(
            vm.visibleMenuBarSections,
            [.quickActions, .modelPicker, .repoGPSRoute, .sessionStats, .updates]
        )
    }

    func testKeysProviderCustomizationNormalizesStoredUnknownMissingAndDuplicateProviders() {
        defaults.set(
            [
                KeysProviderViewItem.openAI.rawValue,
                "unknown",
                KeysProviderViewItem.openAI.rawValue,
                "github-copilot"
            ],
            forKey: AppViewModel.keysProviderOrderDefaultsKey
        )
        defaults.set(
            [
                KeysProviderViewItem.openAI.rawValue,
                "unknown",
                KeysProviderViewItem.openAI.rawValue
            ],
            forKey: AppViewModel.visibleKeysProvidersDefaultsKey
        )

        let vm = AppViewModel(defaults: defaults)

        XCTAssertEqual(vm.keysProviderOrder.first, .openAI)
        XCTAssertFalse(vm.keysProviderOrder.map(\.rawValue).contains("github-copilot"))
        XCTAssertEqual(vm.keysProviderOrder.count, KeysProviderViewItem.defaultOrder.count)
        XCTAssertEqual(vm.visibleKeysProviders, [.openAI, .qwen, .nineRouter, .meta, .cerebras, .omlx])
    }

    func testKeysProviderCustomizationMigratesQwenIntoLegacyVisibleProvidersOnce() {
        defaults.set(
            [
                KeysProviderViewItem.openAI.rawValue,
                "github-copilot",
                KeysProviderViewItem.zAI.rawValue
            ],
            forKey: AppViewModel.keysProviderOrderDefaultsKey
        )
        defaults.set(
            [
                KeysProviderViewItem.openAI.rawValue
            ],
            forKey: AppViewModel.visibleKeysProvidersDefaultsKey
        )

        let vm = AppViewModel(defaults: defaults)

        XCTAssertTrue(vm.keysProviderOrder.contains(.qwen))
        XCTAssertTrue(vm.visibleKeysProviders.contains(.qwen))
        XCTAssertTrue(vm.visibleKeysProviders.contains(.openAI))
        XCTAssertFalse(vm.visibleKeysProviders.contains(.zAI))
        XCTAssertTrue(defaults.bool(forKey: AppViewModel.didMigrateQwenVisibleProviderDefaultsKey))
        XCTAssertTrue(defaults.stringArray(forKey: AppViewModel.visibleKeysProvidersDefaultsKey)?.contains(KeysProviderViewItem.qwen.rawValue) == true)
    }

    func testQwenVisibilityMigrationPersistsTheVisibleArrayBeforeItsMarker() {
        defaults.set(
            [KeysProviderViewItem.openAI.rawValue],
            forKey: AppViewModel.visibleKeysProvidersDefaultsKey
        )

        let visible = AppViewModel.decodedVisibleKeysProviders(
            from: defaults,
            storedOrderRawValues: [KeysProviderViewItem.openAI.rawValue]
        )

        XCTAssertTrue(visible.contains(.qwen))
        XCTAssertTrue(defaults.stringArray(forKey: AppViewModel.visibleKeysProvidersDefaultsKey)?.contains(KeysProviderViewItem.qwen.rawValue) == true)
        XCTAssertTrue(defaults.bool(forKey: AppViewModel.didMigrateQwenVisibleProviderDefaultsKey))
    }

    func testKeysProviderCustomizationMigrates9RouterIntoLegacyVisibleProvidersOnce() {
        defaults.set(
            [
                KeysProviderViewItem.openAI.rawValue,
                "github-copilot",
                KeysProviderViewItem.qwen.rawValue
            ],
            forKey: AppViewModel.keysProviderOrderDefaultsKey
        )
        defaults.set(
            [
                KeysProviderViewItem.openAI.rawValue
            ],
            forKey: AppViewModel.visibleKeysProvidersDefaultsKey
        )
        defaults.set(true, forKey: AppViewModel.didMigrateQwenVisibleProviderDefaultsKey)

        let vm = AppViewModel(defaults: defaults)

        XCTAssertTrue(vm.keysProviderOrder.contains(.nineRouter))
        XCTAssertTrue(vm.visibleKeysProviders.contains(.nineRouter))
        XCTAssertTrue(vm.visibleKeysProviders.contains(.openAI))
        XCTAssertFalse(vm.visibleKeysProviders.map(\.rawValue).contains("github-copilot"))
        XCTAssertTrue(defaults.bool(forKey: AppViewModel.didMigrateNineRouterVisibleProviderDefaultsKey))
    }

    func testKeysProviderCustomizationMigratesQwenIntoLegacyVisibilityOnlyCustomization() {
        defaults.set(
            [
                KeysProviderViewItem.openAI.rawValue
            ],
            forKey: AppViewModel.visibleKeysProvidersDefaultsKey
        )

        let vm = AppViewModel(defaults: defaults)

        XCTAssertTrue(vm.keysProviderOrder.contains(.qwen))
        XCTAssertEqual(vm.visibleKeysProviders, [.openAI, .qwen, .nineRouter, .meta, .cerebras, .omlx])
        XCTAssertTrue(defaults.bool(forKey: AppViewModel.didMigrateQwenVisibleProviderDefaultsKey))
    }

    func testKeysProviderCustomizationRespectsQwenHiddenAfterMigration() {
        defaults.set(
            [
                KeysProviderViewItem.openAI.rawValue,
                KeysProviderViewItem.qwen.rawValue,
                "github-copilot"
            ],
            forKey: AppViewModel.keysProviderOrderDefaultsKey
        )
        defaults.set(
            [
                KeysProviderViewItem.openAI.rawValue
            ],
            forKey: AppViewModel.visibleKeysProvidersDefaultsKey
        )
        defaults.set(true, forKey: AppViewModel.didMigrateQwenVisibleProviderDefaultsKey)
        defaults.set(true, forKey: AppViewModel.didMigrateNineRouterVisibleProviderDefaultsKey)

        let vm = AppViewModel(defaults: defaults)

        XCTAssertTrue(vm.keysProviderOrder.contains(.qwen))
        XCTAssertFalse(vm.visibleKeysProviders.contains(.qwen))
        XCTAssertEqual(vm.visibleKeysProviders, [.openAI, .meta, .cerebras, .omlx])
    }

    func testKeysProviderCustomizationRespectsQwenHiddenAfterVisibilityOnlyMigration() {
        defaults.set(
            [
                KeysProviderViewItem.openAI.rawValue
            ],
            forKey: AppViewModel.visibleKeysProvidersDefaultsKey
        )
        defaults.set(true, forKey: AppViewModel.didMigrateQwenVisibleProviderDefaultsKey)
        defaults.set(true, forKey: AppViewModel.didMigrateNineRouterVisibleProviderDefaultsKey)

        let vm = AppViewModel(defaults: defaults)

        XCTAssertTrue(vm.keysProviderOrder.contains(.qwen))
        XCTAssertFalse(vm.visibleKeysProviders.contains(.qwen))
        XCTAssertEqual(vm.visibleKeysProviders, [.openAI, .meta, .cerebras, .omlx])
    }


    func testMoveKeysProviderReordersRowsWithBounds() {
        let vm = AppViewModel(defaults: defaults)

        vm.moveKeysProvider(.qwen, up: true)

        guard let qwenIndex = vm.keysProviderOrder.firstIndex(of: .qwen),
              let miniMaxCNIndex = vm.keysProviderOrder.firstIndex(of: .miniMaxCN) else {
            XCTFail("Expected Qwen and MiniMax CN in provider customization order")
            return
        }
        XCTAssertLessThan(qwenIndex, miniMaxCNIndex)

        let first = vm.keysProviderOrder.first
        if let firstProvider = first?.provider {
            vm.moveKeysProvider(firstProvider, up: true)
        }
        XCTAssertEqual(vm.keysProviderOrder.first, first)
    }

    func testQwenUsesInternationalModelStudioAPIKeyPageURLByDefault() throws {
        let url = try XCTUnwrap(UpstreamProvider.qwen.apiKeyPageURL)

        XCTAssertEqual(url.absoluteString, "https://modelstudio.console.alibabacloud.com/?tab=api#/api-key")
    }

    func testQwenAPIKeyPageURLFollowsSelectedEndpointRegion() throws {
        let vm = AppViewModel(defaults: defaults)

        XCTAssertEqual(
            vm.apiKeyPageURL(for: .qwen)?.absoluteString,
            "https://modelstudio.console.alibabacloud.com/?tab=api#/api-key"
        )
        XCTAssertEqual(
            vm.apiKeyRegionHint(for: .qwen),
            "International DashScope endpoint selected. Use an Alibaba Cloud Model Studio key from Singapore or another matching non-China region."
        )

        defaults.set(
            "https://dashscope.aliyuncs.com/compatible-mode/v1",
            forKey: "proxypilot.upstreamAPIBaseURL.\(UpstreamProvider.qwen.rawValue)"
        )

        XCTAssertEqual(
            vm.apiKeyPageURL(for: .qwen)?.absoluteString,
            "https://dashscope.console.aliyun.com/apiKey"
        )
        XCTAssertEqual(
            vm.apiKeyRegionHint(for: .qwen),
            "China (Beijing) DashScope endpoint selected. Use a China-region Model Studio API key."
        )
    }

    func testResetAllViewCustomizationsRestoresViewDefaultsWithoutNuclearReset() {
        let vm = AppViewModel(defaults: defaults)
        vm.appearancePreference = .dark
        vm.proxyPilotAccentHex = "#FF2D55"
        vm.liquidGlassEnabled = false
        vm.dockTileInteractiveEnabled = false
        vm.showMenuBarExtra = false
        vm.menuBarSectionOrder = [.quickActions, .statusDetails, .updates, .modelPicker, .sessionStats]
        vm.visibleMenuBarSections = [.statusDetails]
        vm.visibleHomeDashboardSections = [.sessionSummary]
        vm.defaultSettingsSection = .customization
        vm.keysProviderOrder = [.openAI, .zAI, .openRouter, .xAI, .chutes, .groq, .google, .deepSeek, .mistral, .miniMax, .miniMaxCN, .qwen, .nineRouter, .ollama, .lmStudio]
        vm.visibleKeysProviders = [.openAI]

        vm.resetAllViewCustomizations()

        XCTAssertEqual(vm.appearancePreference, .system)
        XCTAssertEqual(vm.proxyPilotAccentHex, ProxyPilotAccentColor.defaultHex)
        XCTAssertTrue(vm.liquidGlassEnabled)
        XCTAssertTrue(vm.dockTileInteractiveEnabled)
        XCTAssertTrue(vm.showMenuBarExtra)
        XCTAssertEqual(vm.menuBarSectionOrder, MenuBarSection.defaultOrder)
        XCTAssertEqual(vm.visibleMenuBarSections, Set(MenuBarSection.defaultOrder))
        XCTAssertEqual(vm.visibleHomeDashboardSections, Set(HomeDashboardSection.allCases))
        XCTAssertEqual(vm.defaultSettingsSection, .home)
        XCTAssertEqual(vm.keysProviderOrder, KeysProviderViewItem.defaultOrder)
        XCTAssertEqual(vm.visibleKeysProviders, Set(KeysProviderViewItem.defaultOrder))
    }

    func testLocalProviderFetchFailureDoesNotOfferAPIKeyAction() async {
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamProvider = .lmStudio
        vm.upstreamAPIBaseURLString = "http://127.0.0.1:59999/v1"

        await vm.fetchUpstreamModels()

        XCTAssertEqual(vm.activeIssue?.title, "Upstream Model Fetch Failed")
        XCTAssertTrue(vm.activeIssue?.message.contains("LM Studio") == true)
        XCTAssertTrue(vm.activeIssue?.message.contains("http://127.0.0.1:59999/v1/models") == true)
        XCTAssertFalse(vm.activeIssue?.actions.contains(.openUpstreamKeyEditor) == true)
        XCTAssertTrue(vm.activeIssue?.actions.contains(.resetUpstreamURL) == true)
    }

    func testSyncProxyModelsFromLocalSelectionUsesBuiltInRestartPath() async {
        let vm = AppViewModel(defaults: defaults)
        vm.proxyURLString = "http://127.0.0.1:41017"
        vm.upstreamProvider = .ollama
        vm.upstreamModels = [
            UpstreamModel(id: "qwen2.5-coder:0.5b", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil)
        ]
        vm.selectedUpstreamModels = ["qwen2.5-coder:0.5b"]

        await vm.syncProxyModelsFromSelection()

        XCTAssertNil(vm.activeIssue)
        XCTAssertTrue(vm.isRunning)
        await vm.stopProxy()
    }

    func testStoredOpenRouterModelIsUsedWithoutLiveFetch() {
        defaults.set(
            UpstreamProvider.openRouter.rawValue,
            forKey: "proxypilot.upstreamProvider"
        )
        defaults.set(
            "qwen/qwen-2.5-coder-32b-instruct",
            forKey: "proxypilot.xcodeAgentModel.openrouter"
        )

        let vm = AppViewModel(defaults: defaults)

        XCTAssertEqual(vm.upstreamProvider, .openRouter)
        XCTAssertEqual(vm.effectiveXcodeAgentModel, "qwen/qwen-2.5-coder-32b-instruct")
        XCTAssertTrue(vm.xcodeAgentModelCandidates.contains("qwen/qwen-2.5-coder-32b-instruct"))
        XCTAssertTrue(vm.proxySyncModelCandidates.contains("qwen/qwen-2.5-coder-32b-instruct"))
        XCTAssertTrue(vm.canSyncProxyModels)
    }

    func testXcodeAgentModelSelectionIsStoredPerProvider() {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(true, forKey: ProviderManager.noDefaultProviderMigrationKey)
        let vm = AppViewModel(defaults: defaults)
        vm.selectedXcodeAgentModel = "glm-4.7"

        vm.upstreamProvider = .openRouter
        vm.selectedXcodeAgentModel = "qwen/qwen-2.5-coder-32b-instruct"

        vm.upstreamProvider = .zAI
        XCTAssertEqual(vm.selectedXcodeAgentModel, "glm-4.7")

        vm.upstreamProvider = .openRouter
        XCTAssertEqual(vm.selectedXcodeAgentModel, "qwen/qwen-2.5-coder-32b-instruct")
    }

    func testLocalProviderWithoutModelsDoesNotInheritLegacyCloudAgentModel() {
        defaults.set("glm-5.1", forKey: ProviderManager.xcodeAgentModelLegacyDefaultsKey)
        let vm = AppViewModel(defaults: defaults)

        vm.upstreamProvider = .lmStudio

        XCTAssertTrue(vm.xcodeAgentModelCandidates.isEmpty)
        XCTAssertEqual(vm.effectiveXcodeAgentModel, "")
    }

    func testHomeAgentModelBadgeUsesActiveRunningModelWhenSelectionChanges() {
        let vm = AppViewModel(defaults: defaults)
        vm.selectedXcodeAgentModel = "glm-5.1"
        vm.localProxyState.isRunning = true
        vm.localProxyState.activeXcodeAgentModel = "glm-4.5"

        XCTAssertTrue(vm.hasPendingXcodeAgentModelChange)
        XCTAssertEqual(vm.homeAgentModelBadgeTitle, "glm-4.5")
        XCTAssertTrue(vm.homeAgentModelBadgeHelpText.contains("glm-5.1"))
        XCTAssertTrue(vm.xcodeAgentRoutingSummaryText.contains("Live route still uses glm-4.5"))
        XCTAssertEqual(vm.xcodeAgentSelectedModelText, "glm-5.1")
        XCTAssertEqual(vm.xcodeAgentPendingModelText, "glm-5.1")
        XCTAssertEqual(vm.xcodeAgentAppliedModelText, "glm-4.5")
    }

    func testPendingXcodeRouteChangeTracksModelAndProviderOnlyWhileRunning() {
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamProvider = .lmStudio
        vm.selectedXcodeAgentModel = "model-a"
        vm.localProxyState.isRunning = true
        vm.localProxyState.activeXcodeAgentModel = "model-a"
        vm.localProxyState.activeProviderIdentifier = "lmstudio"
        XCTAssertFalse(vm.hasPendingXcodeRouteChange, "the running route matches the selection")

        vm.localProxyState.activeXcodeAgentModel = "model-b"
        XCTAssertTrue(vm.hasPendingXcodeRouteChange, "a different model is pending")

        vm.localProxyState.activeXcodeAgentModel = "model-a"
        vm.localProxyState.activeProviderIdentifier = "ollama"
        XCTAssertTrue(vm.hasPendingXcodeRouteChange, "a different provider is pending even with the same model name")

        vm.localProxyState.isRunning = false
        XCTAssertFalse(vm.hasPendingXcodeRouteChange, "nothing is pending while stopped")
    }

    func testHomeAgentModelBadgeUsesSelectedModelWhenStopped() {
        let vm = AppViewModel(defaults: defaults)
        vm.selectedXcodeAgentModel = "glm-5.1"
        vm.localProxyState.isRunning = false
        vm.localProxyState.activeXcodeAgentModel = "glm-4.5"

        XCTAssertFalse(vm.hasPendingXcodeAgentModelChange)
        XCTAssertEqual(vm.homeAgentModelBadgeTitle, "glm-5.1")
        XCTAssertEqual(vm.xcodeAgentAppliedModelText, "Not applied until proxy start")
        XCTAssertTrue(vm.xcodeAgentRoutingSummaryText.contains("will apply the next time ProxyPilot starts or restarts"))
    }

    func testXcodeAgentLiveProofTextShowsLastRequestModelStatusAndTime() {
        let vm = AppViewModel(defaults: defaults)
        vm.localProxyState.lastXcodeAgentRequestModel = "qwen2.5-coder:0.5b"
        vm.localProxyState.lastXcodeAgentRequestStatus = 200
        vm.localProxyState.lastXcodeAgentRequestAt = Date(timeIntervalSince1970: 1_778_544_228)

        XCTAssertTrue(vm.xcodeAgentLiveProofText.contains("qwen2.5-coder:0.5b"))
        XCTAssertTrue(vm.xcodeAgentLiveProofText.contains("200 OK"))
        XCTAssertTrue(vm.xcodeAgentLiveProofText.contains("Last Xcode Agent request"))
    }

    func testXcodeAgentLiveProofTextHasEmptyState() {
        let vm = AppViewModel(defaults: defaults)

        XCTAssertEqual(vm.xcodeAgentLiveProofText, "No Xcode Agent request observed in this ProxyPilot session yet.")
    }

    func testContextualTerminologyHelpExplainsDenseTerms() {
        let vm = AppViewModel(defaults: defaults)

        XCTAssertTrue(vm.contextualTerminologyHelpText.contains("Proxy:"))
        XCTAssertTrue(vm.contextualTerminologyHelpText.contains("Upstream:"))
        XCTAssertTrue(vm.contextualTerminologyHelpText.contains("OpenAI-compatible:"))
        XCTAssertTrue(vm.contextualTerminologyHelpText.contains("/v1/models:"))
        XCTAssertTrue(vm.contextualTerminologyHelpText.contains("Anthropic translator mode:"))
    }

    func testXcodeVisibleModelsUsesPendingSettingsWhenProxyStopped() async {
        let vm = AppViewModel(defaults: defaults)
        vm.selectedUpstreamModels = ["model-b", "model-a"]
        vm.selectedXcodeAgentModel = "model-c"
        vm.localProxyState.isRunning = false

        await vm.refreshXcodeVisibleModels()

        XCTAssertEqual(vm.xcodeVisibleModelsSnapshot.source, .pendingSettings)
        XCTAssertEqual(vm.xcodeVisibleModelsSnapshot.modelIDs, ["model-a", "model-b", "model-c"])
        XCTAssertFalse(vm.xcodeVisibleModelsSnapshot.reflectsRunningProxy)
        XCTAssertTrue(vm.xcodeVisibleModelsStatusText.contains("Proxy is not running"))
    }

    func testProxyRuntimeStatusCopyDistinguishesOnlyExternalCLI() {
        XCTAssertEqual(AppViewModel.statusText(for: .runningInApp), "Running")
        XCTAssertEqual(AppViewModel.statusText(for: .runningExternal), "Running in background")
        XCTAssertEqual(AppViewModel.statusText(for: .stopped), "Stopped")
        XCTAssertEqual(AppViewModel.statusText(for: .portOccupied(statusCode: 418)), "Port occupied by another service (HTTP 418)")
    }

    func testToolbarProxyStatusDistinguishesGUICLIAndRepoGPSOwnership() {
        XCTAssertEqual(
            AppViewModel.toolbarProxyStatus(for: .runningInApp, repoGPSActive: false),
            .init(kind: .gui, compactText: "Running", fullText: "Proxy running in app")
        )
        XCTAssertEqual(
            AppViewModel.toolbarProxyStatus(for: .runningExternal, repoGPSActive: false),
            .init(kind: .cli, compactText: "Running", fullText: "Proxy running in background")
        )
        XCTAssertEqual(
            AppViewModel.toolbarProxyStatus(for: .runningExternal, repoGPSActive: true),
            .init(kind: .repoGPS, compactText: "RepoGPS", fullText: "RepoGPS in flight")
        )
        XCTAssertEqual(
            AppViewModel.toolbarProxyStatus(
                for: .runningExternal,
                repoGPSActive: false,
                repoGPSLeasePresent: true
            ),
            .init(kind: .cli, compactText: "Running", fullText: "Proxy running in background")
        )
    }

    func testToolbarProxyStatusCoversStoppedAndConflictStates() {
        XCTAssertEqual(
            AppViewModel.toolbarProxyStatus(for: .stopped, repoGPSActive: false),
            .init(kind: .stopped, compactText: "Stopped", fullText: "Stopped")
        )
        XCTAssertEqual(
            AppViewModel.toolbarProxyStatus(for: .portOccupied(statusCode: 418), repoGPSActive: false),
            .init(kind: .issue, compactText: "Conflict", fullText: "Port occupied by another service (HTTP 418)")
        )
    }

    func testExternalCLIProxyScopesXcodeRouteAsInactive() {
        let vm = AppViewModel(defaults: defaults)

        vm.applyProxyRuntimeStatus(.runningExternal)

        XCTAssertEqual(vm.xcodeAgentAppliedModelText, "Not verified — proxy is running in background")
    }

    func testExternalCLIProxyCanBeStoppedFromGUI() {
        XCTAssertTrue(AppViewModel.canStopProxy(for: .runningExternal))
        XCTAssertTrue(AppViewModel.canStopProxy(for: .runningInApp))
        XCTAssertFalse(AppViewModel.canStopProxy(for: .runningExternal, isStoppingCLIProxy: true))
        XCTAssertFalse(AppViewModel.canStopProxy(for: .stopped))
    }

    func testStartRecoversAfterPortConflictWithoutRelaunch() async throws {
        let occupied = socket(AF_INET, SOCK_STREAM, 0)
        XCTAssertGreaterThanOrEqual(occupied, 0)
        var isOpen = true
        defer { if isOpen { close(occupied) } }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = INADDR_ANY
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(occupied, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        XCTAssertEqual(bound, 0)
        XCTAssertEqual(listen(occupied, 1), 0)
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(occupied, $0, &length)
            }
        }
        let port = UInt16(bigEndian: address.sin_port)
        let vm = AppViewModel(defaults: defaults)
        vm.proxyURLString = "http://127.0.0.1:\(port)"
        vm.upstreamProvider = .ollama
        vm.selectedXcodeAgentModel = "test-model"
        await vm.startProxy()
        XCTAssertEqual(vm.activeIssue?.code, .portInUse)
        // The occupying socket belongs to the test host (this app), so E005 should say so.
        XCTAssertTrue(
            vm.activeIssue?.message.contains("PID \(getpid())") ?? false,
            "E005 message should name the owning PID: \(vm.activeIssue?.message ?? "nil")"
        )
        close(occupied)
        isOpen = false
        await vm.startProxy()
        XCTAssertNil(vm.activeIssue)
        XCTAssertTrue(vm.isRunning)
        await vm.stopProxy()
    }

    func testRestartDoesNotReplaceBackgroundProxyWhenStopFails() async {
        var stops = 0
        let vm = AppViewModel(
            defaults: defaults,
            cliExecutableResolver: { URL(fileURLWithPath: "/test/proxypilot") },
            cliStopRunner: { _, _ in
                stops += 1
                return AppViewModel.CLIUpdateExecutionResult(
                    terminationStatus: 1, stdout: "", stderr: "Cannot stop owned process"
                )
            }
        )
        vm.applyProxyRuntimeStatus(.runningExternal)
        XCTAssertTrue(vm.canRestartProxy)
        await vm.restartProxy()
        XCTAssertEqual(stops, 1)
        XCTAssertEqual(vm.proxyRuntimeStatus, .runningExternal)
        XCTAssertEqual(vm.statusText, "Running in background")
    }

    func testStopProxyRunsInstalledCLIWhenExternalProxyIsRunning() async {
        let cliURL = URL(fileURLWithPath: "/usr/local/bin/proxypilot")
        var requestedPort: UInt16?
        var requestedURL: URL?
        let vm = AppViewModel(
            defaults: defaults,
            cliExecutableResolver: { cliURL },
            cliStopRunner: { executableURL, port in
                requestedURL = executableURL
                requestedPort = port
                return AppViewModel.CLIUpdateExecutionResult(
                    terminationStatus: 0,
                    stdout: #"{"ok":true,"data":{"status":"stopped_discovered","pid":1234}}"#,
                    stderr: ""
                )
            }
        )
        vm.proxyURLString = "http://127.0.0.1:45123"
        vm.applyProxyRuntimeStatus(.runningExternal)

        await vm.stopProxy()

        XCTAssertEqual(requestedURL, cliURL)
        XCTAssertEqual(requestedPort, 45123)
        XCTAssertEqual(vm.proxyRuntimeStatus, .stopped)
        XCTAssertEqual(vm.statusText, "Stopped")
        XCTAssertFalse(vm.isStoppingCLIProxy)
    }

    func testPreflightUsesAutomaticCredentialWhenUpstreamCredentialStored() {
        let preflight = PreflightService()
        let context = PreflightContext(
            proxyURLString: "http://127.0.0.1:4000",
            useBuiltInProxy: true,
            requireLocalAuth: false,
            upstreamProvider: .zAI,
            upstreamAPIBaseURLString: "https://api.z.ai/api/coding/paas/v4",
            fallbackUpstreamBaseURLString: "https://api.z.ai/api/coding/paas/v4",
            hasMasterKey: false,
            hasUpstreamKey: true
        )

        let results = preflight.run(context: context)
        let masterKeyCheck = results.first { $0.id == "master_key" }

        XCTAssertEqual(masterKeyCheck?.status, .info)
        XCTAssertEqual(masterKeyCheck?.fixAction, PreflightFixAction.none)
        XCTAssertEqual(
            masterKeyCheck?.detail,
            "ProxyPilot will create an automatic local client credential when the proxy starts."
        )
    }

    func testPreflightLocalProviderDoesNotRequireAPIKey() {
        let preflight = PreflightService()
        let context = PreflightContext(
            proxyURLString: "http://127.0.0.1:4000",
            useBuiltInProxy: true,
            requireLocalAuth: false,
            upstreamProvider: .ollama,
            upstreamAPIBaseURLString: "http://localhost:11434/v1",
            fallbackUpstreamBaseURLString: "http://localhost:11434/v1",
            hasMasterKey: false,
            hasUpstreamKey: false
        )

        let results = preflight.run(context: context)
        let keyCheck = results.first { $0.id == "upstream_key" }
        let reachability = results.first { $0.id == "local_provider_reachability" }

        XCTAssertEqual(keyCheck?.status, .info)
        XCTAssertEqual(keyCheck?.fixAction, PreflightFixAction.none)
        XCTAssertNotNil(reachability)
        XCTAssertTrue(reachability?.detail.contains("Ollama") == true)
    }

    func testPreflight9RouterShowsReachabilityHintWithoutRequiredKey() {
        let preflight = PreflightService()
        let context = PreflightContext(
            proxyURLString: "http://127.0.0.1:4000",
            useBuiltInProxy: true,
            requireLocalAuth: false,
            upstreamProvider: .nineRouter,
            upstreamAPIBaseURLString: "http://127.0.0.1:59999/v1",
            fallbackUpstreamBaseURLString: "http://localhost:20128/v1",
            hasMasterKey: false,
            hasUpstreamKey: false
        )

        let results = preflight.run(context: context)
        let keyCheck = results.first { $0.id == "upstream_key" }
        let reachability = results.first { $0.id == "local_provider_reachability" }

        XCTAssertEqual(keyCheck?.status, .info)
        XCTAssertEqual(keyCheck?.fixAction, PreflightFixAction.none)
        XCTAssertEqual(reachability?.status, .warning)
        XCTAssertTrue(reachability?.detail.contains("9Router is not listening") == true)
    }

    // MARK: - Saved Default Models

    func testSavedDefaultModelsEmptyOnFirstLaunch() {
        let vm = AppViewModel(defaults: defaults)
        XCTAssertTrue(vm.savedDefaultModels.isEmpty)
        XCTAssertFalse(vm.hasSavedDefaultModels)
    }

    func testSaveSelectedModelsAsDefaults() {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(true, forKey: ProviderManager.noDefaultProviderMigrationKey)
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamModels = [
            UpstreamModel(id: "model-c", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
            UpstreamModel(id: "model-a", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
        ]
        vm.selectedUpstreamModels = ["model-a", "model-c"]

        vm.saveSelectedModelsAsDefaults()

        let saved = defaults.stringArray(forKey: "proxypilot.defaultModels.zai") ?? []
        XCTAssertEqual(saved, ["model-a", "model-c"])
        XCTAssertTrue(vm.hasSavedDefaultModels)
    }

    func testSavedDefaultModelsLoadPerProvider() {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(true, forKey: ProviderManager.noDefaultProviderMigrationKey)
        defaults.set(["glm-5"], forKey: "proxypilot.defaultModels.zai")
        defaults.set(["grok-3"], forKey: "proxypilot.defaultModels.xai")

        let vm = AppViewModel(defaults: defaults)
        XCTAssertEqual(vm.savedDefaultModels, ["glm-5"])

        vm.upstreamProvider = .xAI
        XCTAssertEqual(vm.savedDefaultModels, ["grok-3"])
    }

    func testSelectAllAndClearSelection() {
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamModels = [
            UpstreamModel(id: "a", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
            UpstreamModel(id: "b", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
            UpstreamModel(id: "c", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
        ]
        vm.selectedUpstreamModels = []

        vm.selectAllUpstreamModels()
        XCTAssertEqual(vm.selectedUpstreamModels, ["a", "b", "c"])

        vm.clearUpstreamModelSelection()
        XCTAssertTrue(vm.selectedUpstreamModels.isEmpty)
    }

    func testFetchedModelsKeepSavedDefaultsPinnedAndVisible() {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(true, forKey: ProviderManager.noDefaultProviderMigrationKey)
        defaults.set(["default-live", "default-missing"], forKey: ProviderManager.defaultModelsKey(for: .zAI))
        let manager = makeProviderManager()

        manager.applyFetchedUpstreamModels([
            UpstreamModel(id: "default-live", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
            UpstreamModel(id: "live-extra", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
        ])

        XCTAssertTrue(manager.isDefaultModel("default-live"))
        XCTAssertTrue(manager.isDefaultModel("default-missing"))
        XCTAssertTrue(manager.isModelSelected("default-live"))
        XCTAssertTrue(manager.isModelSelected("default-missing"))
        XCTAssertTrue(manager.modelSelectionRows.contains { $0.id == "default-missing" && !$0.isLive && $0.isDefault })
    }

    func testDefaultRowsCannotBeDeselected() {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(true, forKey: ProviderManager.noDefaultProviderMigrationKey)
        defaults.set(["pinned-model"], forKey: ProviderManager.defaultModelsKey(for: .zAI))
        let manager = makeProviderManager()
        manager.applyFetchedUpstreamModels([
            UpstreamModel(id: "pinned-model", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
        ])

        manager.setModelSelected("pinned-model", isSelected: false)

        XCTAssertTrue(manager.isModelSelected("pinned-model"))
        XCTAssertTrue(manager.selectedUpstreamModels.contains("pinned-model"))
    }

    func testClearSelectionKeepsDefaultModels() {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(true, forKey: ProviderManager.noDefaultProviderMigrationKey)
        defaults.set(["pinned-model"], forKey: ProviderManager.defaultModelsKey(for: .zAI))
        let manager = makeProviderManager()
        manager.applyFetchedUpstreamModels([
            UpstreamModel(id: "pinned-model", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
            UpstreamModel(id: "optional-model", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
        ])
        manager.setModelSelected("optional-model", isSelected: true)

        manager.clearUpstreamModelSelection()

        XCTAssertTrue(manager.isModelSelected("pinned-model"))
        XCTAssertFalse(manager.isModelSelected("optional-model"))
        XCTAssertEqual(manager.selectedUpstreamModels, ["pinned-model"])
    }

    func testLocalProviderAutoSelectsAllFetchedModelsOnFetch() {
        let manager = makeProviderManager()
        manager.upstreamProvider = .ollama

        manager.applyFetchedUpstreamModels([
            UpstreamModel(id: "llama3:8b", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
            UpstreamModel(id: "qwen2.5-coder:7b", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
        ])

        XCTAssertTrue(manager.isModelSelected("llama3:8b"))
        XCTAssertTrue(manager.isModelSelected("qwen2.5-coder:7b"))
        XCTAssertEqual(manager.selectedUpstreamModels, ["llama3:8b", "qwen2.5-coder:7b"])
    }

    func testCloudProviderDoesNotAutoSelectFetchedModels() {
        let manager = makeProviderManager()
        // defaults to .zAI — cloud provider, requiresAPIKey=true, isLocal=false

        manager.applyFetchedUpstreamModels([
            UpstreamModel(id: "expensive-cloud-a", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
            UpstreamModel(id: "expensive-cloud-b", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
        ])

        XCTAssertTrue(manager.selectedUpstreamModels.isEmpty)
    }

    func testSaveDefaultsPromotesSelectedVisibleModels() {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(true, forKey: ProviderManager.noDefaultProviderMigrationKey)
        defaults.set(["existing-default"], forKey: ProviderManager.defaultModelsKey(for: .zAI))
        let manager = makeProviderManager()
        manager.applyFetchedUpstreamModels([
            UpstreamModel(id: "existing-default", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
            UpstreamModel(id: "new-default", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
        ])
        manager.setModelSelected("new-default", isSelected: true)

        manager.saveSelectedModelsAsDefaults()

        XCTAssertEqual(defaults.stringArray(forKey: ProviderManager.defaultModelsKey(for: .zAI)), ["existing-default", "new-default"])
        XCTAssertTrue(manager.isDefaultModel("new-default"))
    }

    func testRemoveDefaultModelExplicitlyUnpinsAndDeselects() {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(true, forKey: ProviderManager.noDefaultProviderMigrationKey)
        defaults.set(["pinned-model"], forKey: ProviderManager.defaultModelsKey(for: .zAI))
        let manager = makeProviderManager()
        manager.applyFetchedUpstreamModels([
            UpstreamModel(id: "pinned-model", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
        ])

        manager.removeDefaultModel("pinned-model")

        XCTAssertFalse(manager.isDefaultModel("pinned-model"))
        XCTAssertFalse(manager.isModelSelected("pinned-model"))
        XCTAssertEqual(defaults.stringArray(forKey: ProviderManager.defaultModelsKey(for: .zAI)), [])
    }

    func testDefaultModelPinsAreProviderScoped() {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(true, forKey: ProviderManager.noDefaultProviderMigrationKey)
        defaults.set(["zai-default"], forKey: ProviderManager.defaultModelsKey(for: .zAI))
        defaults.set(["openrouter-default"], forKey: ProviderManager.defaultModelsKey(for: .openRouter))
        let manager = makeProviderManager()

        XCTAssertTrue(manager.isDefaultModel("zai-default"))
        XCTAssertFalse(manager.isDefaultModel("openrouter-default"))

        manager.upstreamProvider = .openRouter

        XCTAssertFalse(manager.isDefaultModel("zai-default"))
        XCTAssertTrue(manager.isDefaultModel("openrouter-default"))
    }

    func testLegacyExactoPreferenceDoesNotFilterOrRewriteCatalog() {
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamProvider = .openRouter
        vm.upstreamModels = [
            UpstreamModel(id: "anthropic/claude-opus-4", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil, supportedParameters: ["tools"]),
            UpstreamModel(id: "meta/llama-3", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
            UpstreamModel(id: "google/gemini-3.1-pro:exacto", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
        ]
        vm.exactoFilterEnabled = true

        XCTAssertEqual(vm.filteredUpstreamModels.count, 3)
        XCTAssertEqual(vm.filteredUpstreamModels.map(\.id), [
            "anthropic/claude-opus-4", "meta/llama-3",
            "google/gemini-3.1-pro:exacto"
        ])
    }

    func testExactoFilterDisabledShowsAllModels() {
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamProvider = .openRouter
        vm.upstreamModels = [
            UpstreamModel(id: "anthropic/claude-opus-4:exacto", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
            UpstreamModel(id: "anthropic/claude-opus-4", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
        ]
        vm.exactoFilterEnabled = false

        XCTAssertEqual(vm.filteredUpstreamModels.count, 2)
    }

    func testExactoFilterIgnoredForNonOpenRouterProviders() {
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamProvider = .zAI
        vm.upstreamModels = [
            UpstreamModel(id: "model-a", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
            UpstreamModel(id: "model-b", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
        ]
        vm.exactoFilterEnabled = true

        XCTAssertEqual(vm.filteredUpstreamModels.count, 2)
    }

    func testSelectAllIgnoresRetiredExactoFilter() {
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamProvider = .openRouter
        vm.upstreamModels = [
            UpstreamModel(id: "anthropic/claude-opus-4", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil, supportedParameters: ["tools"]),
            UpstreamModel(id: "meta/llama-3", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
        ]
        vm.exactoFilterEnabled = true
        vm.selectedUpstreamModels = []

        vm.selectAllUpstreamModels()
        XCTAssertEqual(vm.selectedUpstreamModels, ["anthropic/claude-opus-4", "meta/llama-3"])
        XCTAssertEqual(vm.effectiveXcodeAgentModel, "anthropic/claude-opus-4")
    }

    func testExactoFilterPersistence() {
        defaults.set(false, forKey: "proxypilot.openrouter.exactoFilter")
        let vm = AppViewModel(defaults: defaults)
        XCTAssertFalse(vm.exactoFilterEnabled)
    }

    func testProxySyncFallsBackToSavedDefaults() {
        defaults.set("zai", forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(true, forKey: ProviderManager.noDefaultProviderMigrationKey)
        defaults.set(["saved-model-1", "saved-model-2"], forKey: "proxypilot.defaultModels.zai")
        let vm = AppViewModel(defaults: defaults)

        XCTAssertTrue(vm.proxySyncModelCandidates.contains("saved-model-1"))
        XCTAssertTrue(vm.proxySyncModelCandidates.contains("saved-model-2"))
    }

    func testProxySyncPreservesSelectedVirtualExactoIdentity() {
        defaults.set(UpstreamProvider.openRouter.rawValue, forKey: ProviderManager.upstreamProviderDefaultsKey)
        let vm = AppViewModel(defaults: defaults)
        vm.exactoFilterEnabled = true
        vm.upstreamModels = [
            UpstreamModel(
                id: "anthropic/claude:foo",
                contextLength: nil,
                promptPricePer1M: nil,
                completionPricePer1M: nil,
                supportedParameters: ["tools"]
            )
        ]
        vm.selectedUpstreamModels = ["anthropic/claude:foo:exacto"]

        XCTAssertEqual(vm.proxySyncModelCandidates, ["anthropic/claude:foo:exacto"])
        XCTAssertTrue(vm.canSyncProxyModels)
    }

    func testProxySyncKeepsDefaultsWhilePreservingVirtualExactoSelection() {
        defaults.set(UpstreamProvider.openRouter.rawValue, forKey: ProviderManager.upstreamProviderDefaultsKey)
        defaults.set(
            ["saved-default"],
            forKey: ProviderManager.defaultModelsKey(for: .openRouter)
        )
        let vm = AppViewModel(defaults: defaults)
        vm.exactoFilterEnabled = true
        vm.upstreamModels = [
            UpstreamModel(
                id: "anthropic/claude:foo",
                contextLength: nil,
                promptPricePer1M: nil,
                completionPricePer1M: nil,
                supportedParameters: ["tools"]
            )
        ]
        vm.selectedUpstreamModels = ["anthropic/claude:foo:exacto", "saved-default"]

        XCTAssertEqual(
            Set(vm.proxySyncModelCandidates),
            ["anthropic/claude:foo:exacto", "saved-default"]
        )
        XCTAssertFalse(vm.proxySyncModelCandidates.contains("anthropic/claude:foo"))
    }

    func testProxySyncPreservesExplicitExactoCatalogIdentity() {
        defaults.set(UpstreamProvider.openRouter.rawValue, forKey: ProviderManager.upstreamProviderDefaultsKey)
        let vm = AppViewModel(defaults: defaults)
        vm.exactoFilterEnabled = true
        vm.upstreamModels = [
            UpstreamModel(
                id: "openai/gpt:exacto",
                contextLength: nil,
                promptPricePer1M: nil,
                completionPricePer1M: nil,
                supportedParameters: ["tools"]
            )
        ]
        vm.selectedUpstreamModels = ["openai/gpt:exacto"]

        XCTAssertEqual(vm.proxySyncModelCandidates, ["openai/gpt:exacto"])
    }

    func testCanSyncFalseWithNoModelsConfigured() {
        let vm = AppViewModel(defaults: defaults)
        vm.selectedXcodeAgentModel = ""
        XCTAssertFalse(vm.canSyncProxyModels)
    }

    func testNoGenericGPTFallbackWithoutSavedOrProviderFallbackModels() {
        let vm = AppViewModel(defaults: defaults)

        XCTAssertFalse(vm.hasSelectedProvider)
        XCTAssertEqual(vm.effectiveXcodeAgentModel, "")
        XCTAssertTrue(vm.xcodeAgentModelCandidates.isEmpty)
        XCTAssertFalse(vm.canSyncProxyModels)
    }

    func testMiniMaxFallsBackToKnownProviderModelsWithoutLiveFetch() {
        defaults.set(
            UpstreamProvider.miniMax.rawValue,
            forKey: "proxypilot.upstreamProvider"
        )

        let vm = AppViewModel(defaults: defaults)

        XCTAssertEqual(vm.upstreamProvider, .miniMax)
        XCTAssertEqual(vm.effectiveXcodeAgentModel, "MiniMax-M2.7")
        XCTAssertTrue(vm.xcodeAgentModelCandidates.contains("MiniMax-M2.7"))
        XCTAssertTrue(vm.proxySyncModelCandidates.contains("MiniMax-M2.7"))
        XCTAssertTrue(vm.canSyncProxyModels)
    }

    func testMiniMaxCNFallsBackToKnownProviderModelsWithoutLiveFetch() {
        defaults.set(
            UpstreamProvider.miniMaxCN.rawValue,
            forKey: "proxypilot.upstreamProvider"
        )

        let vm = AppViewModel(defaults: defaults)

        XCTAssertEqual(vm.upstreamProvider, .miniMaxCN)
        XCTAssertEqual(vm.effectiveXcodeAgentModel, "MiniMax-M2.7")
        XCTAssertTrue(vm.xcodeAgentModelCandidates.contains("MiniMax-M2.7"))
        XCTAssertTrue(vm.proxySyncModelCandidates.contains("MiniMax-M2.7"))
        XCTAssertTrue(vm.canSyncProxyModels)
    }

    func testRetiredProviderStoredSelectionRequiresChoice() {
        defaults.set("github-copilot", forKey: ProviderManager.upstreamProviderDefaultsKey)

        let vm = AppViewModel(defaults: defaults)

        XCTAssertFalse(vm.hasSelectedProvider)
        XCTAssertNil(defaults.string(forKey: ProviderManager.upstreamProviderDefaultsKey))
    }

    // MARK: - MiniMax Routing Mode (v1.4.16)

    func testMiniMaxRoutingModeDefaultsToStandard() {
        let vm = AppViewModel(defaults: defaults)
        XCTAssertEqual(vm.miniMaxRoutingMode, .standard)
    }

    func testMiniMaxRoutingModePersistsAcrossInit() {
        defaults.set(
            MiniMaxRoutingMode.anthropicPassthrough.rawValue,
            forKey: ProviderManager.miniMaxRoutingModeDefaultsKey
        )
        let vm = AppViewModel(defaults: defaults)
        XCTAssertEqual(vm.miniMaxRoutingMode, .anthropicPassthrough)
    }

    // MARK: - Analytics Opt-In Prompt (v1.4.19)

    func testAnalyticsPromptShowsOnFirstLaunchAfterOnboarding() {
        // Simulate completed onboarding so the prompt isn't suppressed
        defaults.set(true, forKey: "proxypilot.didCompleteOnboarding")
        let vm = AppViewModel(defaults: defaults)
        XCTAssertFalse(vm.showOnboardingWizard)
        vm.maybeShowAnalyticsPrompt()
        XCTAssertEqual(vm.showAnalyticsPrompt, analyticsPromptAvailableInTestHost)
    }

    func testAnalyticsPromptDoesNotRepeatForSameVersion() {
        let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        defaults.set(currentVersion, forKey: "proxypilot.analyticsPromptShownVersion")
        let vm = AppViewModel(defaults: defaults)
        vm.maybeShowAnalyticsPrompt()
        XCTAssertFalse(vm.showAnalyticsPrompt)
    }

    func testOnboardingTelemetryChoiceSuppressesFollowUpAnalyticsPrompt() {
        let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        var vm: AppViewModel? = AppViewModel(defaults: defaults)
        XCTAssertTrue(vm?.showOnboardingWizard == true)

        vm?.telemetryOptIn = true
        vm?.finishOnboarding(force: true)
        XCTAssertEqual(defaults.string(forKey: "proxypilot.analyticsPromptShownVersion"), currentVersion)
        vm = nil

        let relaunched = AppViewModel(defaults: defaults)
        XCTAssertFalse(relaunched.showOnboardingWizard)
        relaunched.maybeShowAnalyticsPrompt()
        XCTAssertFalse(relaunched.showAnalyticsPrompt)
    }

    func testOnboardingTelemetryOptOutAllowsFollowUpAnalyticsPrompt() {
        var vm: AppViewModel? = AppViewModel(defaults: defaults)
        XCTAssertTrue(vm?.showOnboardingWizard == true)

        vm?.telemetryOptIn = false
        vm?.finishOnboarding(force: true)
        XCTAssertNil(defaults.string(forKey: "proxypilot.analyticsPromptShownVersion"))
        vm = nil

        let relaunched = AppViewModel(defaults: defaults)
        XCTAssertFalse(relaunched.showOnboardingWizard)
        relaunched.maybeShowAnalyticsPrompt()
        XCTAssertEqual(relaunched.showAnalyticsPrompt, analyticsPromptAvailableInTestHost)
    }

    func testAnalyticsPromptOptInSetsFlag() {
        let vm = AppViewModel(defaults: defaults)
        XCTAssertFalse(vm.telemetryOptIn)
        vm.dismissAnalyticsPrompt(optIn: true)
        XCTAssertTrue(vm.telemetryOptIn)
        XCTAssertFalse(vm.showAnalyticsPrompt)
        XCTAssertNotNil(defaults.string(forKey: "proxypilot.analyticsPromptShownVersion"))
    }

    func testAnalyticsPromptOptOutLeavesDisabled() {
        let vm = AppViewModel(defaults: defaults)
        vm.dismissAnalyticsPrompt(optIn: false)
        XCTAssertFalse(vm.telemetryOptIn)
        XCTAssertFalse(vm.showAnalyticsPrompt)
        XCTAssertNotNil(defaults.string(forKey: "proxypilot.analyticsPromptShownVersion"))
    }

    func testAnalyticsPromptSuppressedDuringOnboarding() {
        // Onboarding not completed → showOnboardingWizard = true → suppress analytics prompt
        let vm = AppViewModel(defaults: defaults)
        XCTAssertTrue(vm.showOnboardingWizard) // fresh defaults, onboarding not done
        vm.maybeShowAnalyticsPrompt()
        XCTAssertFalse(vm.showAnalyticsPrompt)
    }

    func testAppOpenedHealthHeartbeatIsSentWithoutAnalyticsOptIn() {
        var capturedEvents: [(name: String, properties: [String: String])] = []
        var attemptedPostHogRequests = 0
        let telemetryService = TelemetryService(
            defaults: defaults,
            baseDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true),
            postHogDeliveryEnabled: false,
            protectedInternalMarkerURL: nil,
            remoteCaptureHook: { name, properties in
                capturedEvents.append((name: name, properties: properties))
            },
            postHogRequestHook: { _ in
                attemptedPostHogRequests += 1
            }
        )

        _ = AppViewModel(defaults: defaults, telemetryService: telemetryService)

        XCTAssertEqual(capturedEvents.count, 1)
        XCTAssertEqual(capturedEvents[0].name, "app_opened")
        XCTAssertEqual(Set(capturedEvents[0].properties.keys), ["app_version", "build_number"])
        XCTAssertNotNil(capturedEvents[0].properties["app_version"])
        XCTAssertNotNil(capturedEvents[0].properties["build_number"])
        XCTAssertEqual(attemptedPostHogRequests, 0)
    }

    func testAppOpenedHealthHeartbeatMarksMicahInternalInstallWhenConfigured() {
        defaults.set(true, forKey: "proxypilot.telemetry.isMicah")
        var capturedEvents: [(name: String, properties: [String: String])] = []
        var attemptedPostHogRequests = 0
        let telemetryService = TelemetryService(
            defaults: defaults,
            baseDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true),
            postHogDeliveryEnabled: false,
            protectedInternalMarkerURL: nil,
            remoteCaptureHook: { name, properties in
                capturedEvents.append((name: name, properties: properties))
            },
            postHogRequestHook: { _ in
                attemptedPostHogRequests += 1
            }
        )

        _ = AppViewModel(defaults: defaults, telemetryService: telemetryService)

        XCTAssertEqual(capturedEvents.count, 1)
        XCTAssertEqual(capturedEvents[0].name, "app_opened")
        XCTAssertEqual(capturedEvents[0].properties["is_micah"], "true")
        XCTAssertNotNil(capturedEvents[0].properties["app_version"])
        XCTAssertNotNil(capturedEvents[0].properties["build_number"])
        XCTAssertEqual(attemptedPostHogRequests, 0)
    }

    func testAppOpenedHealthHeartbeatMarksMicahInternalInstallFromProtectedMarker() throws {
        let baseDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let markerURL = baseDirectory.appendingPathComponent("internal-telemetry-marker")
        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        try "is_micah=true\n".write(to: markerURL, atomically: true, encoding: .utf8)

        var capturedEvents: [(name: String, properties: [String: String])] = []
        let telemetryService = TelemetryService(
            defaults: defaults,
            baseDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true),
            postHogDeliveryEnabled: false,
            protectedInternalMarkerURL: markerURL,
            remoteCaptureHook: { name, properties in
                capturedEvents.append((name: name, properties: properties))
            }
        )

        _ = AppViewModel(defaults: defaults, telemetryService: telemetryService)

        XCTAssertEqual(capturedEvents.count, 1)
        XCTAssertEqual(capturedEvents[0].name, "app_opened")
        XCTAssertEqual(capturedEvents[0].properties["is_micah"], "true")
    }

    func testAppOpenedHealthHeartbeatBuildsPostHogCaptureRequestWhenStableKeyIsBundled() throws {
        var capturedRequests: [URLRequest] = []
        let telemetryService = TelemetryService(
            defaults: defaults,
            baseDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true),
            postHogDeliveryEnabled: true,
            protectedInternalMarkerURL: nil,
            postHogAPIKeyProvider: { "test-posthog-key" },
            postHogRequestHook: { request in
                capturedRequests.append(request)
            }
        )

        telemetryService.trackCoreHealthAppOpen(appVersion: "1.8.1", buildNumber: "103")

        let request = try XCTUnwrap(capturedRequests.first)
        XCTAssertEqual(capturedRequests.count, 1)
        XCTAssertEqual(request.url?.absoluteString, "https://us.i.posthog.com/capture/")
        XCTAssertEqual(request.httpMethod, "POST")

        let bodyData = try XCTUnwrap(request.httpBody)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        XCTAssertEqual(body["event"] as? String, "app_opened")
        XCTAssertNotNil(body["distinct_id"])
        XCTAssertNotNil(body["timestamp"])
        XCTAssertNotNil(body["api_key"])

        let properties = try XCTUnwrap(body["properties"] as? [String: String])
        XCTAssertEqual(properties, [
            "app_version": "1.8.1",
            "build_number": "103"
        ])
    }

    func testInternalTelemetrySuppressesAllDeliveryAndSurvivesReset() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let marker = base.appendingPathComponent("internal-telemetry-marker")
        var requests: [URLRequest] = []
        let telemetry = TelemetryService(
            defaults: defaults,
            baseDirectory: base,
            postHogDeliveryEnabled: true,
            protectedInternalMarkerURL: marker,
            postHogAPIKeyProvider: { "test-posthog-key" },
            postHogRequestHook: { requests.append($0) }
        )
        func captureBoth() {
            telemetry.trackCoreHealthAppOpen(appVersion: "1.16.2", buildNumber: "145")
            telemetry.track(name: "onboarding_started", telemetryOptIn: true)
            telemetry.track(name: "proxy_start_failed", payload: ["code": "E001"], telemetryOptIn: true)
        }

        // An unmarked public install still sends health and opted-in analytics.
        captureBoth()
        XCTAssertEqual(requests.count, 3)
        let originalID = telemetry.installID
        requests.removeAll()

        // The legacy preference blocks every delivery kind too.
        defaults.set(true, forKey: "proxypilot.telemetry.isMicah")
        captureBoth()
        XCTAssertTrue(requests.isEmpty)
        defaults.removeObject(forKey: "proxypilot.telemetry.isMicah")

        // The protected marker takes effect in an already-running service.
        try "is_micah=true\n".write(to: marker, atomically: true, encoding: .utf8)
        captureBoth()
        XCTAssertTrue(requests.isEmpty)
        telemetry.resetForFreshInstall()
        XCTAssertNotEqual(originalID, telemetry.installID)
        captureBoth()
        XCTAssertTrue(requests.isEmpty)

        let log = base.appendingPathComponent("ProxyPilotTelemetry/events.ndjson")
        let events = try String(contentsOf: log, encoding: .utf8).split(separator: "\n")
            .map { try JSONDecoder().decode(TelemetryEvent.self, from: Data($0.utf8)) }
        XCTAssertEqual(events.map(\.name), ["app_opened", "onboarding_started", "proxy_start_failed"])

        // Recreated preferences simulate AppCleaner without touching the protected marker.
        let suite = "internal-telemetry-test-" + UUID().uuidString
        let freshDefaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { freshDefaults.removePersistentDomain(forName: suite) }
        let relaunched = TelemetryService(
            defaults: freshDefaults,
            baseDirectory: base,
            postHogDeliveryEnabled: true,
            protectedInternalMarkerURL: marker,
            postHogAPIKeyProvider: { "test-posthog-key" },
            postHogRequestHook: { requests.append($0) }
        )
        XCTAssertNotEqual(telemetry.installID, relaunched.installID)
        relaunched.trackCoreHealthAppOpen(appVersion: "1.16.2", buildNumber: "145")
        relaunched.track(name: "onboarding_started", telemetryOptIn: true)
        XCTAssertTrue(requests.isEmpty)

        // Malformed markers must not silently disable public telemetry.
        try "is_micah=false\n".write(to: marker, atomically: true, encoding: .utf8)
        captureBoth()
        XCTAssertEqual(requests.count, 3)
    }

    func testPreflightFailureTelemetryPayloadIncludesActionableContextOnly() {
        let checks = [
            PreflightCheckResult(
                id: "upstream_key",
                title: "Upstream API Key",
                detail: "Missing upstream API key in Keychain.",
                status: .fail,
                fixAction: .openUpstreamKeyEditor
            ),
            PreflightCheckResult(
                id: "port_available",
                title: "Proxy Port Availability",
                detail: "Port 4000 is already in use.",
                status: .fail,
                fixAction: .usePort4001
            ),
            PreflightCheckResult(
                id: "local_provider_reachability",
                title: "Ollama Server Reachability",
                detail: "Ollama is not listening.",
                status: .warning,
                fixAction: .none
            )
        ]

        let payload = AppViewModel.telemetryPayloadForPreflightFailure(
            checks: checks,
            useBuiltInProxy: true,
            requireLocalAuth: false,
            upstreamProvider: .zAI
        )

        XCTAssertEqual(payload["failure_count"], "2")
        XCTAssertEqual(payload["warning_count"], "1")
        XCTAssertEqual(payload["failure_ids"], "port_available,upstream_key")
        XCTAssertEqual(payload["warning_ids"], "local_provider_reachability")
        XCTAssertEqual(payload["fix_actions"], "openUpstreamKeyEditor,usePort4001")
        XCTAssertEqual(payload["mode"], "builtin")
        XCTAssertEqual(payload["provider_class"], "cloud")
        XCTAssertEqual(payload["local_auth_required"], "false")
        XCTAssertEqual(payload["upstream_key_required"], "true")
        XCTAssertNil(payload["proxy_url"])
        XCTAssertNil(payload["upstream_url"])
        XCTAssertNil(payload["provider"])
        XCTAssertNil(payload["model"])
        XCTAssertNil(payload["prompt"])
        XCTAssertNil(payload["output"])
        XCTAssertNil(payload["system_info"])
    }

    func testProxyStartFailureTelemetryPayloadIncludesIssueAndPreflightCodesOnly() {
        let issue = AppIssue(
            code: .generic,
            title: "Failed to Start Proxy",
            message: "The local proxy could not start.",
            actions: [.retryStart, .runPreflight, .exportDiagnostics]
        )
        let checks = [
            PreflightCheckResult(
                id: "upstream_base",
                title: "Upstream API Base URL",
                detail: "Invalid upstream base URL.",
                status: .fail,
                fixAction: .resetUpstreamURL
            ),
            PreflightCheckResult(
                id: "master_key",
                title: "Local Proxy Password",
                detail: "Optional in built-in mode when local auth is disabled.",
                status: .info,
                fixAction: .none
            )
        ]

        let payload = AppViewModel.telemetryPayloadForProxyStartFailure(
            issue: issue,
            useBuiltInProxy: false,
            preflightResults: checks
        )

        XCTAssertEqual(payload["code"], "E999")
        XCTAssertEqual(payload["mode"], "builtin")
        XCTAssertEqual(payload["issue_actions"], "exportDiagnostics,retryStart,runPreflight")
        XCTAssertEqual(payload["preflight_failure_count"], "1")
        XCTAssertEqual(payload["preflight_failure_ids"], "upstream_base")
        XCTAssertNil(payload["issue_title"])
        XCTAssertNil(payload["issue_message"])
        XCTAssertNil(payload["upstream_url"])
        XCTAssertNil(payload["proxy_url"])
        XCTAssertNil(payload["prompt"])
        XCTAssertNil(payload["output"])
        XCTAssertNil(payload["system_info"])
    }

    func testStableBuildUsesBundledPostHogKeyWhenPresentAndAlphaBuildsAreRuntimeBlocked() throws {
        let apiKey = hostAppBundle.object(forInfoDictionaryKey: "POSTHOG_API_KEY") as? String
        let bundleIdentifier = hostAppBundle.bundleIdentifier

        if AppBuildBadge.isAlphaBundle(bundleIdentifier) {
            XCTAssertFalse(TelemetryService.defaultPostHogDeliveryEnabled(
                bundleIdentifier: bundleIdentifier,
                environment: [:]
            ))
        } else {
            try XCTSkipIf(apiKey?.isEmpty ?? true, "PostHog key restoration is owned by the paired v1.8.1 telemetry session.")
            XCTAssertFalse(apiKey?.isEmpty ?? true)
            XCTAssertTrue(TelemetryService.defaultPostHogDeliveryEnabled(
                bundleIdentifier: bundleIdentifier,
                environment: [:]
            ))
        }
    }

    func testDefaultPostHogDeliveryIsDisabledForXCTestAndAlphaRuntime() {
        let stableID = "com.example.ProxyPilot"
        let alphaID = "com.example.ProxyPilot-alpha"
        XCTAssertFalse(TelemetryService.defaultPostHogDeliveryEnabled(
            bundleIdentifier: stableID,
            environment: ["XCTestConfigurationFilePath": "/tmp/test.xctestconfiguration"]
        ))
        XCTAssertFalse(TelemetryService.defaultPostHogDeliveryEnabled(
            bundleIdentifier: alphaID,
            environment: [:]
        ))
        XCTAssertTrue(TelemetryService.defaultPostHogDeliveryEnabled(
            bundleIdentifier: stableID,
            environment: [:]
        ))
    }

    func testLaunchBackgroundWorkIsDisabledForXCTest() {
        XCTAssertFalse(AppViewModel.shouldRunLaunchBackgroundWork(
            environment: ["XCTestConfigurationFilePath": "/tmp/test.xctestconfiguration"]
        ))
        XCTAssertTrue(AppViewModel.shouldRunLaunchBackgroundWork(environment: [:]))
    }

    func testProviderModelLookupTracksFetchedModelsByExactAndCaseInsensitiveID() {
        let vm = AppViewModel(defaults: defaults)
        vm.providerManager.applyFetchedUpstreamModels([
            UpstreamModel(
                id: "Example/Model",
                contextLength: 128_000,
                promptPricePer1M: nil,
                completionPricePer1M: nil
            )
        ])

        XCTAssertEqual(vm.providerManager.upstreamModel(for: "Example/Model")?.contextLength, 128_000)
        XCTAssertEqual(vm.providerManager.upstreamModel(for: "example/model")?.id, "Example/Model")
        XCTAssertEqual(vm.providerManager.upstreamModel(for: "example/model:exacto")?.id, "Example/Model:exacto")
    }

    private var hostAppBundle: Bundle {
        guard let testHost = ProcessInfo.processInfo.environment["TEST_HOST"] else {
            var candidate = Bundle.main.bundleURL
            while candidate.path != "/" {
                if candidate.pathExtension == "app", let bundle = Bundle(url: candidate) {
                    return bundle
                }
                candidate.deleteLastPathComponent()
            }
            return Bundle(for: AppViewModel.self)
        }
        return Bundle(path: testHost) ?? Bundle.main
    }

    // MARK: - Custom Providers (v1.4.18)

    func testAddCustomProviderAppearsInList() {
        let vm = AppViewModel(defaults: defaults)
        XCTAssertTrue(vm.customProviders.isEmpty)
        vm.addCustomProvider(name: "Together", apiBaseURL: "https://api.together.xyz/v1", apiKey: "sk-test")
        XCTAssertEqual(vm.customProviders.count, 1)
        XCTAssertEqual(vm.customProviders.first?.name, "Together")
    }

    func testDeleteCustomProviderRemovesIt() {
        let vm = AppViewModel(defaults: defaults)
        vm.addCustomProvider(name: "TestProvider", apiBaseURL: "https://example.com/v1", apiKey: "sk-test")
        XCTAssertEqual(vm.customProviders.count, 1)
        let provider = vm.customProviders.first!
        vm.deleteCustomProvider(provider)
        XCTAssertTrue(vm.customProviders.isEmpty)
    }

    func testActivateCustomProviderBuildsConfigWithCustomEndpointAndKey() throws {
        try KeychainService.set("local-secret", forKey: .litellmMasterKey)
        let vm = AppViewModel(defaults: defaults)
        vm.addCustomProvider(name: "Together", apiBaseURL: "https://api.together.xyz/v1", apiKey: "sk-custom")
        let provider = try XCTUnwrap(vm.customProviders.first)

        vm.activateCustomProvider(provider)

        let config = try vm.buildBuiltInProxyConfig()

        XCTAssertEqual(vm.selectedUpstreamSelection, .custom(provider.id))
        XCTAssertEqual(vm.upstreamProviderDisplayTitle, "Together")
        XCTAssertEqual(config.upstreamProvider, .openAI)
        XCTAssertEqual(config.upstreamAPIBase.absoluteString, "https://api.together.xyz/v1")
        XCTAssertEqual(config.upstreamAPIKey, "sk-custom")
        XCTAssertNil(config.inputOutputLogger)
    }

    func testCustomProviderModelStateDoesNotReuseOpenAIState() throws {
        let vm = AppViewModel(defaults: defaults)
        vm.selectBuiltInUpstreamProvider(.openAI)
        vm.upstreamModels = [
            UpstreamModel(id: "gpt-4.1", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil)
        ]
        vm.selectedUpstreamModels = ["gpt-4.1"]
        vm.selectedXcodeAgentModel = "gpt-4.1"
        vm.saveSelectedModelsAsDefaults()

        vm.addCustomProvider(name: "Together", apiBaseURL: "https://api.together.xyz/v1", apiKey: "sk-custom")
        let provider = try XCTUnwrap(vm.customProviders.first)
        vm.activateCustomProvider(provider)
        vm.upstreamModels = [
            UpstreamModel(id: "together/custom-model", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil)
        ]
        vm.selectedUpstreamModels = ["together/custom-model"]
        vm.selectedXcodeAgentModel = "together/custom-model"
        vm.saveSelectedModelsAsDefaults()

        XCTAssertEqual(vm.xcodeAgentModelCandidates, ["together/custom-model"])
        XCTAssertEqual(vm.modelSelectionRows.map(\.id), ["together/custom-model"])

        vm.selectBuiltInUpstreamProvider(.openAI)

        XCTAssertEqual(vm.selectedUpstreamSelection, .builtIn(.openAI))
        XCTAssertEqual(vm.xcodeAgentModelCandidates, ["gpt-4.1"])
        XCTAssertEqual(vm.modelSelectionRows.map(\.id), ["gpt-4.1"])
        XCTAssertFalse(vm.modelSelectionRows.map(\.id).contains("together/custom-model"))
    }

    func testCustomProviderEndpointEditingDoesNotOverwriteBuiltInOpenAIBaseURL() throws {
        let vm = AppViewModel(defaults: defaults)
        vm.selectBuiltInUpstreamProvider(.openAI)
        vm.upstreamAPIBaseURLString = "https://api.openai.com/v1"

        vm.addCustomProvider(name: "Fireworks", apiBaseURL: "https://api.fireworks.ai/inference/v1", apiKey: "sk-custom")
        let provider = try XCTUnwrap(vm.customProviders.first)
        vm.activateCustomProvider(provider)
        vm.upstreamAPIBaseURLString = "https://api.fireworks.ai/inference/v1/custom"

        vm.selectBuiltInUpstreamProvider(.openAI)

        XCTAssertEqual(vm.upstreamAPIBaseURLString, "https://api.openai.com/v1")

        let updatedProvider = try XCTUnwrap(vm.customProviders.first)
        vm.activateCustomProvider(updatedProvider)

        XCTAssertEqual(vm.upstreamAPIBaseURLString, "https://api.fireworks.ai/inference/v1/custom")
    }

    func testCustomProviderProxyConfigUsesObserveOnlyPromptCaching() throws {
        try KeychainService.set("local-secret", forKey: .litellmMasterKey)
        let vm = AppViewModel(defaults: defaults)
        vm.promptCachingMode = .computeCacheHints
        vm.addCustomProvider(name: "Together", apiBaseURL: "https://api.together.xyz/v1", apiKey: "sk-custom")
        let provider = try XCTUnwrap(vm.customProviders.first)
        vm.activateCustomProvider(provider)

        let config = try vm.buildBuiltInProxyConfig()

        XCTAssertEqual(config.upstreamProvider, .openAI)
        XCTAssertEqual(config.promptCaching.mode, .observeOnly)
        XCTAssertFalse(config.promptCaching.canonicalizeJSONForCache)
        XCTAssertTrue(config.promptCaching.recordsProviderCacheTelemetry)
    }

    func testCustomProviderClearSelectionKeepsSavedDefaultsAllowedOnly() throws {
        let vm = AppViewModel(defaults: defaults)
        vm.addCustomProvider(name: "Together", apiBaseURL: "https://api.together.xyz/v1", apiKey: "")
        let provider = try XCTUnwrap(vm.customProviders.first)
        vm.activateCustomProvider(provider)
        vm.upstreamModels = [
            UpstreamModel(id: "safe-default", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
            UpstreamModel(id: "expensive-unselected", contextLength: nil, promptPricePer1M: nil, completionPricePer1M: nil),
        ]
        vm.selectedUpstreamModels = ["safe-default"]
        vm.selectedXcodeAgentModel = "safe-default"
        vm.saveSelectedModelsAsDefaults()
        vm.setModelSelected("expensive-unselected", isSelected: true)

        vm.clearUpstreamModelSelection()
        let config = try vm.buildBuiltInProxyConfig()

        XCTAssertTrue(vm.isModelSelected("safe-default"))
        XCTAssertFalse(vm.isModelSelected("expensive-unselected"))
        XCTAssertTrue(vm.selectedUpstreamModels.isEmpty)
        XCTAssertEqual(config.allowedModels, ["safe-default"])
    }

    func testActiveCustomProviderPersistsAcrossRelaunch() throws {
        var vm: AppViewModel? = AppViewModel(defaults: defaults)
        vm?.addCustomProvider(name: "Together", apiBaseURL: "https://api.together.xyz/v1", apiKey: "sk-custom")
        let provider = try XCTUnwrap(vm?.customProviders.first)
        vm?.activateCustomProvider(provider)
        vm = nil

        let relaunched = AppViewModel(defaults: defaults)

        XCTAssertEqual(relaunched.selectedUpstreamSelection, .custom(provider.id))
        XCTAssertEqual(relaunched.activeCustomProvider?.id, provider.id)
        XCTAssertEqual(relaunched.upstreamProviderDisplayTitle, "Together")
        XCTAssertEqual(relaunched.upstreamAPIBaseURLString, "https://api.together.xyz/v1")
        XCTAssertTrue(relaunched.hasUpstreamKey)
    }

    func testCustomProviderKeychainAccountFormat() {
        let provider = CustomProvider(name: "Test", apiBaseURL: "https://example.com/v1")
        XCTAssertTrue(provider.keychainAccountName.hasPrefix("CUSTOM_"))
        XCTAssertTrue(provider.keychainAccountName.count > 10)
    }

    // MARK: - API Key Page URL

    func testCloudProvidersHaveAPIKeyPageURL() {
        let cloudProviders: [UpstreamProvider] = [.zAI, .openRouter, .openAI, .xAI, .chutes, .groq, .google, .deepSeek, .mistral, .miniMax, .miniMaxCN, .qwen]
        for provider in cloudProviders {
            XCTAssertNotNil(provider.apiKeyPageURL, "\(provider.title) should have an API key page URL")
        }
    }

    func testLocalProvidersHaveNoAPIKeyPageURL() {
        XCTAssertNil(UpstreamProvider.ollama.apiKeyPageURL)
        XCTAssertNil(UpstreamProvider.lmStudio.apiKeyPageURL)
    }

    func test9RouterProviderUsesProjectURLWithOptionalKeychainKey() {
        XCTAssertEqual(UpstreamProvider.nineRouter.defaultAPIBaseURL, "http://localhost:20128/v1")
        XCTAssertEqual(UpstreamProvider.nineRouter.apiKeyPageURL?.absoluteString, "https://9router.com")
        XCTAssertEqual(UpstreamProvider.nineRouter.keychainKey, .nineRouterAPIKey)
        XCTAssertFalse(UpstreamProvider.nineRouter.requiresAPIKey)
    }

    func testAllCloudProvidersHaveKeychainKeys() {
        let cloudProviders: [UpstreamProvider] = [.zAI, .openRouter, .openAI, .xAI, .chutes, .groq, .google, .deepSeek, .mistral, .miniMax, .miniMaxCN, .qwen]
        for provider in cloudProviders {
            XCTAssertNotNil(provider.keychainKey, "\(provider.title) should have a keychain key")
            XCTAssertTrue(provider.requiresAPIKey, "\(provider.title) should require API key")
            XCTAssertNotNil(provider.apiKeyPageURL, "\(provider.title) should have API key page URL")
        }
    }

    func testGoogleProviderUsesExpectedDefaults() {
        XCTAssertEqual(UpstreamProvider.google.defaultAPIBaseURL, "https://generativelanguage.googleapis.com/v1beta/openai")
        XCTAssertEqual(UpstreamProvider.google.chatCompletionsPath, "/chat/completions")
        XCTAssertEqual(UpstreamProvider.openAI.chatCompletionsPath, "/chat/completions")
        XCTAssertEqual(UpstreamProvider.google.keychainKey, .googleAPIKey)
    }

    func testFeedbackDraftURLUsesCanonicalRecipientAndIncludesContext() throws {
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamProvider = .google
        vm.upstreamAPIBaseURLString = "https://generativelanguage.googleapis.com/v1beta/openai"

        let url = try XCTUnwrap(vm.feedbackDraftURL())
        XCTAssertEqual(url.scheme, "mailto")
        XCTAssertEqual(url.path, "micah@micah.chat")

        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let queryItems = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })

        XCTAssertTrue(queryItems["subject"]?.contains("ProxyPilot Feedback") == true)
        XCTAssertTrue(queryItems["body"]?.contains("Upstream provider: Google (Gemini)") == true)
        XCTAssertTrue(queryItems["body"]?.contains("A technical support summary has been copied to the clipboard") == true)
    }

    func testPublicSupportLinksUsePublicRepository() {
        let vm = AppViewModel(defaults: defaults)

        XCTAssertEqual(
            vm.publicRepositoryURL.absoluteString,
            "https://github.com/masterofthechaos/ProxyPilot-public"
        )
        XCTAssertEqual(
            vm.readmeURL.absoluteString,
            "https://github.com/masterofthechaos/ProxyPilot-public/blob/main/README.md"
        )
    }

    func testDiagnosticCollectorLinkOpensItsDownloadPage() {
        let vm = AppViewModel(defaults: defaults)

        // The page, not a versioned DMG: the link must survive collector updates.
        XCTAssertEqual(
            vm.diagnosticCollectorURL.absoluteString,
            "https://micah.chat/proxypilot/edc-util"
        )
        XCTAssertFalse(vm.diagnosticCollectorURL.pathExtension == "dmg")
    }

    func testLocalProvidersDontRequireKeys() {
        let localProviders: [UpstreamProvider] = [.ollama, .lmStudio, .rapidMLX, .nineRouter]
        for provider in localProviders {
            XCTAssertFalse(provider.requiresAPIKey, "\(provider.title) should not require API key")
        }
        XCTAssertNil(UpstreamProvider.ollama.keychainKey)
        XCTAssertNil(UpstreamProvider.lmStudio.keychainKey)
        XCTAssertNil(UpstreamProvider.rapidMLX.keychainKey)
        XCTAssertEqual(UpstreamProvider.nineRouter.keychainKey, .nineRouterAPIKey)
    }

    // MARK: - Per-Provider Key Management

    func testProviderKeyDraftsAreIndependent() {
        let vm = AppViewModel(defaults: defaults)
        vm.providerKeyDrafts[.openRouter] = "sk-or-test"
        vm.providerKeyDrafts[.openAI] = "sk-openai-test"
        XCTAssertEqual(vm.providerKeyDrafts[.openRouter], "sk-or-test")
        XCTAssertEqual(vm.providerKeyDrafts[.openAI], "sk-openai-test")
        XCTAssertNil(vm.providerKeyDrafts[.zAI])
    }

    func testProviderKeyEditingStatesAreIndependent() {
        let vm = AppViewModel(defaults: defaults)
        vm.providerKeyEditing[.openRouter] = true
        XCTAssertEqual(vm.providerKeyEditing[.openRouter], true)
        XCTAssertNil(vm.providerKeyEditing[.openAI])
    }

    func testSavingProviderKeyVerifiesInstalledCLIVisibility() async {
        let stdout = #"{"ok":true,"data":{"provider":"zai","status":"stored","stored":true,"backend":"keychain"}}"#
        let vm = AppViewModel(
            defaults: defaults,
            cliExecutableResolver: { URL(fileURLWithPath: "/usr/local/bin/proxypilot") },
            cliAuthStatusRunner: { executable, provider in
                XCTAssertEqual(executable.path, "/usr/local/bin/proxypilot")
                XCTAssertEqual(provider, .zAI)
                return AppViewModel.CLIUpdateExecutionResult(
                    terminationStatus: 0,
                    stdout: stdout,
                    stderr: ""
                )
            }
        )

        vm.providerKeyDrafts[.zAI] = "test-zai-key-with-valid-length"
        vm.saveKey(for: .zAI)

        await vm.verifyProviderKeyCLIVisibility(for: .zAI)

        XCTAssertEqual(vm.providerCLIAuthStatuses[.zAI], .visible)
    }

    func testSavingShortZAIProviderKeyIsRejected() {
        let vm = AppViewModel(defaults: defaults)

        vm.providerKeyDrafts[.zAI] = "short-zai-key"
        vm.saveKey(for: .zAI)

        XCTAssertEqual(vm.providerKeyDrafts[.zAI], "short-zai-key")
        XCTAssertEqual(vm.activeIssue?.code, .missingUpstreamKey)
        XCTAssertTrue(vm.activeIssue?.message.contains("at least 20 characters") == true)
    }

    func testSavingProviderKeyRecordsCLIVisibilityMismatch() async {
        let stdout = #"{"ok":true,"data":{"provider":"zai","status":"not_set","stored":false,"backend":"keychain+file-fallback"}}"#
        let vm = AppViewModel(
            defaults: defaults,
            cliExecutableResolver: { URL(fileURLWithPath: "/usr/local/bin/proxypilot") },
            cliAuthStatusRunner: { _, _ in
                AppViewModel.CLIUpdateExecutionResult(
                    terminationStatus: 0,
                    stdout: stdout,
                    stderr: ""
                )
            }
        )

        vm.providerKeyDrafts[.zAI] = "test-zai-key-with-valid-length"
        vm.saveKey(for: .zAI)

        await vm.verifyProviderKeyCLIVisibility(for: .zAI)

        guard case .notVisible(let message) = vm.providerCLIAuthStatuses[.zAI] else {
            XCTFail("Expected CLI visibility mismatch")
            return
        }
        XCTAssertTrue(message.contains("not_set"))
    }

    func testActiveLeaseSelectsOnlyItsRepoGPSSessionEvenBeforeFirstRequest() {
        let id = UUID()
        let record = RequestRecord(model: "other", promptTokens: 100, completionTokens: 10,
            durationSeconds: 5, path: "/v1/chat/completions", wasStreaming: true)
        let other = SessionReportEvent(source: "cli", sessionID: id.uuidString, record: record)
        let scope = AppViewModel.ExternalSession.select(from: [other], activeRepoGPS: id)
        XCTAssertNotEqual(scope, AppViewModel.ExternalSession(other))
        XCTAssertEqual(scope, AppViewModel.ExternalSession(source: "repogps", id: id.uuidString.lowercased()))
        XCTAssertEqual(AppViewModel.ExternalSession.select(from: [], activeRepoGPS: id), scope)
        XCTAssertEqual(AppViewModel.ExternalSession.select(from: [other], activeRepoGPS: nil),
                       AppViewModel.ExternalSession(other))
    }

    func testHomeFollowsOneSessionAcrossJournalRefreshes() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("session-report.jsonl")
        let vm = AppViewModel(defaults: defaults, sessionReportURL: url)
        func append(_ source: String, _ id: String, _ time: Double, _ tokens: Int) throws {
            try SessionReportStore.append(.init(source: source, sessionID: id, record: .init(
                timestamp: Date(timeIntervalSince1970: time), model: id, providerReportedCostUSD: 0.01,
                promptTokens: tokens, completionTokens: 2, promptCacheHitTokens: tokens - 1, promptCacheMissTokens: 1,
                durationSeconds: time, path: "/v1/chat/completions", wasStreaming: true)), to: url)
        }
        try append("xcode-agent", "old", 1, 100000)
        await (try XCTUnwrap(vm.importExternalSessionReportEvents())).value
        XCTAssertEqual(vm.sessionReportCard.totalTokens, 100002)
        try append("repogps", "current", 2, 20)
        await (try XCTUnwrap(vm.importExternalSessionReportEvents())).value
        XCTAssertEqual(vm.sessionReportCard.completedRequests, 1)
        XCTAssertEqual(vm.sessionReportCard.totalTokens, 22)
        XCTAssertEqual(vm.sessionReportCard.totalPromptCacheHitTokens, 19)
        XCTAssertEqual(vm.sessionLatencySummary?.p95, 2)
        XCTAssertEqual(vm.sessionEstimatedCostUSD, 0.01)
        XCTAssertEqual(vm.sessionCostMetricLabel, "Reported Cost")
        try append("repogps", "other", 3, 50)
        await (try XCTUnwrap(vm.importExternalSessionReportEvents())).value
        XCTAssertEqual(vm.sessionReportCard.totalTokens, 52)
        try append("repogps", "current", 4, 30)
        await (try XCTUnwrap(vm.importExternalSessionReportEvents())).value
        XCTAssertEqual(vm.sessionReportCard.totalTokens, 54)
        XCTAssertEqual(vm.sessionReportCard.completedRequests, 2)
        XCTAssertEqual(vm.sessionReportCard.requests.map(\.model), ["current", "current"])
        vm.resetSessionStats()
        await (try XCTUnwrap(vm.importExternalSessionReportEvents())).value
        XCTAssertEqual(vm.sessionReportCard.totalRequests, 0)
        XCTAssertEqual(try SessionReportStore.readEvents(from: url).count, 4)
    }

    func testAttributedLiveRecordIsNotCountedAgainByJournalImporter() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let reportURL = directory.appendingPathComponent("session-report.jsonl")
        let vm = AppViewModel(defaults: defaults, sessionReportURL: reportURL)
        let event = SessionReportEvent(source: "repogps", sessionID: "logical", record: RequestRecord(
            model: "returned", promptTokens: 80, completionTokens: 20, durationSeconds: 1,
            path: "/v1/chat/completions", wasStreaming: false))
        vm.sessionReportCard.record(event)
        try SessionReportStore.append(event, to: reportURL)
        let task = vm.importExternalSessionReportEvents()
        XCTAssertNotNil(task)
        await task?.value
        XCTAssertEqual(vm.sessionReportCard.totalRequests, 1)
        XCTAssertEqual(vm.sessionReportCard.totalPromptTokens, 80)
    }

    func testArchiveOnlyAdditionTriggersJournalImportWithoutActiveFileChange() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let reportURL = directory.appendingPathComponent("session-report.jsonl")
        let first = SessionReportEvent(source: "repogps", sessionID: "logical", record: RequestRecord(
            timestamp: Date(timeIntervalSince1970: 100), model: "first", promptTokens: 10, completionTokens: 2,
            durationSeconds: 1, path: "/v1/chat/completions", wasStreaming: false))
        try SessionReportStore.append(first, to: reportURL)
        let vm = AppViewModel(defaults: defaults, sessionReportURL: reportURL)
        await vm.importExternalSessionReportEvents()?.value
        XCTAssertEqual(vm.sessionReportCard.totalRequests, 1)
        let before = try Data(contentsOf: reportURL)
        let second = SessionReportEvent(source: "repogps", sessionID: "logical", record: RequestRecord(
            timestamp: Date(timeIntervalSince1970: 101), model: "second", promptTokens: 20, completionTokens: 2,
            durationSeconds: 1, path: "/v1/chat/completions", wasStreaming: false))
        let archive = reportURL.deletingPathExtension().appendingPathExtension("archive.fixture.jsonl")
        try SessionReportStore.append(second, to: archive)
        let task = vm.importExternalSessionReportEvents()
        XCTAssertNotNil(task, "New immutable archive must invalidate the active-journal-only fingerprint")
        await task?.value
        XCTAssertEqual(vm.sessionReportCard.totalRequests, 2)
        XCTAssertEqual(try Data(contentsOf: reportURL), before)
    }

    func testImportsCLISessionReportEventsIntoSessionReportCard() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let reportURL = directory.appendingPathComponent("session-report.jsonl")
        try SessionReportStore.append(
            SessionReportEvent(
                source: "cli",
                sessionID: "cli-session",
                record: RequestRecord(
                    timestamp: Date(timeIntervalSince1970: 1_714_000_000),
                    model: "glm-5",
                    promptTokens: 80,
                    completionTokens: 20,
                    durationSeconds: 0.75,
                    path: "/v1/messages",
                    wasStreaming: true
                )
            ),
            to: reportURL
        )

        let vm = AppViewModel(defaults: defaults, sessionReportURL: reportURL)
        let task = vm.importExternalSessionReportEvents()
        XCTAssertNotNil(task)
        await task?.value

        XCTAssertEqual(vm.sessionReportCard.totalRequests, 1)
        XCTAssertEqual(vm.localProxyState.sessionRequestCount, 1)
        XCTAssertEqual(vm.sessionReportCard.totalPromptTokens, 80)
        XCTAssertEqual(vm.sessionReportCard.totalCompletionTokens, 20)
        XCTAssertEqual(vm.sessionReportCard.requests.first?.model, "glm-5")
        XCTAssertEqual(vm.sessionReportCard.requests.first?.path, "/v1/messages")
        XCTAssertEqual(vm.sessionReportCard.requests.first?.wasStreaming, true)
    }

    func testJournalImportPreservesPendingAndFailedLocalRequests() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let reportURL = directory.appendingPathComponent("session-report.jsonl")
        let vm = AppViewModel(defaults: defaults, sessionReportURL: reportURL)
        let state = vm.localProxyState
        let failed = UUID()
        let pending = UUID()
        state.beginRequest(id: failed, modelName: "failed-local")
        XCTAssertTrue(state.failRequest(id: failed))
        let failureDate = state.lastFailureAt
        state.beginRequest(id: pending, modelName: "pending-local")

        let event = SessionReportEvent(source: "cli", sessionID: "external", record: RequestRecord(
            model: "external", promptTokens: 80, completionTokens: 20, durationSeconds: 1,
            path: "/v1/chat/completions", wasStreaming: false))
        try SessionReportStore.append(event, to: reportURL)
        let task = vm.importExternalSessionReportEvents()
        XCTAssertNotNil(task)
        await task?.value

        XCTAssertEqual(vm.sessionReportCard.totalRequests, 1)
        XCTAssertEqual(state.sessionRequestCount, 3)
        XCTAssertEqual(state.pendingRequestCount, 1)
        XCTAssertEqual(state.failedRequestCount, 1)
        XCTAssertEqual(state.lastFailureAt, failureDate)
        XCTAssertEqual(state.activeModels, ["pending-local"])
        XCTAssertEqual(state.lastModelSeen, "pending-local")
        XCTAssertTrue(state.completeRequest(id: pending))
    }

    func testDoesNotImportOlderCLISessionWhenNewerGUISessionExists() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let reportURL = directory.appendingPathComponent("session-report.jsonl")
        try SessionReportStore.append(
            SessionReportEvent(
                source: "cli",
                sessionID: "older-cli-session",
                record: RequestRecord(
                    timestamp: Date(timeIntervalSince1970: 1_714_000_000),
                    model: "glm-5",
                    promptTokens: 4_500_000,
                    completionTokens: 40_000,
                    durationSeconds: 120,
                    path: "/v1/messages",
                    wasStreaming: true
                )
            ),
            to: reportURL
        )
        try SessionReportStore.append(
            SessionReportEvent(
                source: "gui",
                sessionID: "newer-gui-session",
                record: RequestRecord(
                    timestamp: Date(timeIntervalSince1970: 1_714_000_100),
                    model: "google/gemini-3.1-pro-preview:exacto",
                    promptTokens: 236,
                    completionTokens: 96,
                    durationSeconds: 2.95,
                    path: "/v1/messages",
                    wasStreaming: true
                )
            ),
            to: reportURL
        )
        let vm = AppViewModel(defaults: defaults, sessionReportURL: reportURL)
        let importTask = vm.importExternalSessionReportEvents()
        // Pin the Task's existence: `await importTask?.value` is a silent no-op
        // if the import ever returns nil early, which would re-vacate this test
        // without failing it.
        XCTAssertNotNil(importTask, "Import must return a Task for this test to observe the dedup guard")
        await importTask?.value

        XCTAssertEqual(vm.sessionReportCard.totalRequests, 0)
        XCTAssertTrue(vm.sessionReportCard.requests.isEmpty)
    }

    func testHasKeyForProviderReturnsFalseWhenNoKeyStored() {
        let vm = AppViewModel(defaults: defaults)
        XCTAssertFalse(vm.hasKey(for: .openRouter))
    }

    func testPreflightGeneratesCredentialWhenBuiltInAuthEnabled() {
        let preflight = PreflightService()
        let context = PreflightContext(
            proxyURLString: "http://127.0.0.1:4000",
            useBuiltInProxy: true,
            requireLocalAuth: true,
            upstreamProvider: .zAI,
            upstreamAPIBaseURLString: "https://api.z.ai/api/coding/paas/v4",
            fallbackUpstreamBaseURLString: "https://api.z.ai/api/coding/paas/v4",
            hasMasterKey: false,
            hasUpstreamKey: true
        )

        let results = preflight.run(context: context)
        let masterKeyCheck = results.first { $0.id == "master_key" }

        XCTAssertEqual(masterKeyCheck?.status, .info)
        XCTAssertEqual(masterKeyCheck?.fixAction, .some(.none))
    }

    func testAgentConfigInstalledHydratesFromStateProviderOnInit() {
        let vm = AppViewModel(defaults: defaults, xcodeAgentConfigStateProvider: { true })
        XCTAssertTrue(vm.agentConfigInstalled)
    }

    func testRefreshAgentConfigInstallationStateReconcilesRuntimeChanges() {
        var installed = false
        let vm = AppViewModel(defaults: defaults, xcodeAgentConfigStateProvider: { installed })
        XCTAssertFalse(vm.agentConfigInstalled)

        installed = true
        vm.refreshAgentConfigInstallationState()

        XCTAssertTrue(vm.agentConfigInstalled)
        XCTAssertTrue(vm.shouldPromptBeforeQuit())
    }

    func testUpdateCLIToolShowsMissingCLIErrorWhenBinaryCannotBeResolved() async {
        let vm = AppViewModel(defaults: defaults, cliExecutableResolver: { nil })

        await vm.updateCLITool()

        XCTAssertTrue(vm.cliUpdateStatusIsError)
        XCTAssertFalse(vm.cliUpdateStatusText.isEmpty)
        XCTAssertFalse(vm.isUpdatingCLITool)
    }

    func testUpdateCLIToolParsesSuccessfulJSONResponse() async {
        let stdout = #"{"ok":true,"data":{"status":"updated","from":"1.2.0","to":"1.2.1","path":"/usr/local/bin/proxypilot"}}"#
        let vm = AppViewModel(
            defaults: defaults,
            cliExecutableResolver: { URL(fileURLWithPath: "/usr/local/bin/proxypilot") },
            cliUpdateRunner: { _ in
                AppViewModel.CLIUpdateExecutionResult(
                    terminationStatus: 0,
                    stdout: stdout,
                    stderr: ""
                )
            }
        )

        await vm.updateCLITool()

        XCTAssertFalse(vm.cliUpdateStatusIsError)
        XCTAssertTrue(vm.cliUpdateStatusText.contains("v1.2.0"))
        XCTAssertTrue(vm.cliUpdateStatusText.contains("v1.2.1"))
        XCTAssertFalse(vm.isUpdatingCLITool)
    }

    func testUpdateCLIToolParsesErrorJSONResponse() async {
        let stdout = #"{"ok":false,"error":{"code":"E022","message":"Install directory is not writable","suggestion":"Run with sudo or choose a writable --install-path."}}"#
        let vm = AppViewModel(
            defaults: defaults,
            cliExecutableResolver: { URL(fileURLWithPath: "/usr/local/bin/proxypilot") },
            cliUpdateRunner: { _ in
                AppViewModel.CLIUpdateExecutionResult(
                    terminationStatus: 1,
                    stdout: stdout,
                    stderr: ""
                )
            }
        )

        await vm.updateCLITool()

        XCTAssertTrue(vm.cliUpdateStatusIsError)
        XCTAssertTrue(vm.cliUpdateStatusText.contains("E022"))
        XCTAssertTrue(vm.cliUpdateStatusText.contains("Install directory is not writable"))
        XCTAssertFalse(vm.isUpdatingCLITool)
    }

    func testSessionEstimatedCostUsesModelPricing() throws {
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamModels = [
            UpstreamModel(id: "model-a", contextLength: nil, promptPricePer1M: 2.0, completionPricePer1M: 6.0)
        ]
        vm.sessionReportCard.record(.init(
            timestamp: Date(),
            model: "model-a",
            promptTokens: 1_000,
            completionTokens: 500,
            durationSeconds: 0.2,
            path: "/v1/chat/completions",
            wasStreaming: false
        ))

        let cost = try XCTUnwrap(vm.sessionEstimatedCostUSD)
        XCTAssertEqual(cost, 0.005, accuracy: 0.000001)
        XCTAssertEqual(vm.sessionPricedRequestCount, 1)
    }

    func testSessionEstimatedCostAppliesLongPromptPricingPerRequest() throws {
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamModels = [
            UpstreamModel(id: "model-a", contextLength: nil, promptPricePer1M: 1.0, completionPricePer1M: 0,
                          longPromptPricing: [.init(minimumPromptTokens: 100_000, promptPricePer1M: 5.0)])
        ]
        // Two requests under the threshold must not add up to a long prompt.
        for tokens in [60_000, 60_000, 200_000] {
            vm.sessionReportCard.record(.init(
                timestamp: Date(),
                model: "model-a",
                promptTokens: tokens,
                completionTokens: 0,
                durationSeconds: 0.2,
                path: "/v1/chat/completions",
                wasStreaming: false
            ))
        }

        XCTAssertEqual(try XCTUnwrap(vm.sessionEstimatedCostUSD), 0.06 + 0.06 + 1.0, accuracy: 0.000001)
    }

    func testSessionEstimatedCostUsesDeepSeekKnownPricingWithExplicitCacheSplit() throws {
        defaults.set(UpstreamProvider.deepSeek.rawValue, forKey: ProviderManager.upstreamProviderDefaultsKey)
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamModels = [
            .idOnly("deepseek-v4-flash")
        ]
        vm.sessionReportCard.record(.init(
            timestamp: Date(),
            model: "deepseek-v4-flash",
            promptTokens: 1_000_000,
            completionTokens: 1_000_000,
            promptCacheHitTokens: 250_000,
            promptCacheMissTokens: 750_000,
            durationSeconds: 0.2,
            path: "/v1/messages",
            wasStreaming: false
        ))

        let cost = try XCTUnwrap(vm.sessionEstimatedCostUSD)
        XCTAssertEqual(cost, 0.3857, accuracy: 0.000001)
        XCTAssertEqual(vm.sessionPricedRequestCount, 1)
    }

    func testSessionCostCopyDescribesCalculatedProviderPricing() {
        defaults.set(UpstreamProvider.deepSeek.rawValue, forKey: ProviderManager.upstreamProviderDefaultsKey)
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamModels = [
            .idOnly("deepseek-v4-flash")
        ]
        vm.sessionReportCard.record(.init(
            timestamp: Date(),
            model: "deepseek-v4-flash",
            promptTokens: 1_000,
            completionTokens: 500,
            promptCacheHitTokens: 100,
            promptCacheMissTokens: 900,
            durationSeconds: 0.2,
            path: "/v1/messages",
            wasStreaming: false
        ))

        XCTAssertEqual(vm.sessionCostMetricLabel, "Calculated Cost")
        XCTAssertEqual(vm.sessionRequestCostLabel, "Calculated Cost")
        XCTAssertTrue(vm.sessionMenuCostText?.hasPrefix("calc ") == true)
        XCTAssertTrue(vm.sessionCostCoverageText.contains("Calculated from response token usage and model pricing"))
        XCTAssertTrue(vm.sessionCostCoverageText.contains("Check your API account dashboard"))
    }

    func testSessionCostCopyDescribesOpenRouterEstimate() {
        defaults.set(UpstreamProvider.openRouter.rawValue, forKey: ProviderManager.upstreamProviderDefaultsKey)
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamModels = [
            UpstreamModel(id: "openrouter/test-model", contextLength: nil, promptPricePer1M: 2.0, completionPricePer1M: 6.0)
        ]
        vm.sessionReportCard.record(.init(
            timestamp: Date(),
            model: "openrouter/test-model",
            promptTokens: 1_000,
            completionTokens: 500,
            durationSeconds: 0.2,
            path: "/v1/chat/completions",
            wasStreaming: false
        ))

        XCTAssertEqual(vm.sessionCostMetricLabel, "OpenRouter Est.")
        XCTAssertEqual(vm.sessionRequestCostLabel, "OpenRouter Estimate")
        XCTAssertTrue(vm.sessionMenuCostText?.hasPrefix("OR est ") == true)
        XCTAssertTrue(vm.sessionCostCoverageText.contains("OpenRouter estimate extrapolated from response token usage and catalog pricing"))
        XCTAssertTrue(vm.sessionCostCoverageText.contains("Check your API account dashboard"))
    }

    func testSessionEstimatedCostFallsBackToStandardDeepSeekPricingWhenCacheSplitMissing() throws {
        // DeepSeek publishes cache hit/miss pricing, but session records from
        // /v1/messages don't carry a hit/miss split. Per f02b513, we fall back
        // to standard prompt/completion pricing rather than dropping the request
        // from the priced cost roll-up.
        defaults.set(UpstreamProvider.deepSeek.rawValue, forKey: ProviderManager.upstreamProviderDefaultsKey)
        let vm = AppViewModel(defaults: defaults)
        vm.sessionReportCard.record(.init(
            timestamp: Date(),
            model: "deepseek-v4-flash",
            promptTokens: 1_000_000,
            completionTokens: 1_000_000,
            durationSeconds: 0.2,
            path: "/v1/messages",
            wasStreaming: false
        ))

        let cost = try XCTUnwrap(vm.sessionEstimatedCostUSD)
        XCTAssertEqual(cost, 0.42, accuracy: 0.000001)
        XCTAssertEqual(vm.sessionPricedRequestCount, 1)
    }

    func testSessionEstimatedCostUsesCachedFetchedPricingAfterRelaunch() throws {
        defaults.set(UpstreamProvider.openRouter.rawValue, forKey: ProviderManager.upstreamProviderDefaultsKey)

        var firstLaunch: AppViewModel? = AppViewModel(defaults: defaults)
        firstLaunch?.providerManager.applyFetchedUpstreamModels([
            UpstreamModel(
                id: "google/gemini-3.1-pro-preview",
                contextLength: 1_000_000,
                promptPricePer1M: 2.0,
                completionPricePer1M: 8.0,
                supportedParameters: ["tools"]
            )
        ])
        firstLaunch = nil

        let relaunched = AppViewModel(defaults: defaults)
        relaunched.sessionReportCard.record(.init(
            timestamp: Date(),
            model: "google/gemini-3.1-pro-preview",
            promptTokens: 1_000,
            completionTokens: 500,
            durationSeconds: 0.2,
            path: "/v1/messages",
            wasStreaming: true
        ))

        let cost = try XCTUnwrap(relaunched.sessionEstimatedCostUSD)
        XCTAssertEqual(cost, 0.006, accuracy: 0.000001)
        XCTAssertEqual(relaunched.sessionPricedRequestCount, 1)
    }

    func testEstimatedRequestCostUsesSessionAverageTokens() throws {
        let vm = AppViewModel(defaults: defaults)
        vm.sessionReportCard.record(.init(
            timestamp: Date(),
            model: "m",
            promptTokens: 1_000,
            completionTokens: 500,
            durationSeconds: 0.2,
            path: "/v1/chat/completions",
            wasStreaming: false
        ))
        vm.sessionReportCard.record(.init(
            timestamp: Date(),
            model: "m",
            promptTokens: 3_000,
            completionTokens: 1_500,
            durationSeconds: 0.4,
            path: "/v1/chat/completions",
            wasStreaming: false
        ))

        let model = UpstreamModel(id: "priced", contextLength: nil, promptPricePer1M: 1.0, completionPricePer1M: 2.0)
        let estimate = try XCTUnwrap(vm.estimatedRequestCostUSD(for: model))
        XCTAssertEqual(estimate, 0.004, accuracy: 0.000001)
    }

    func testSessionRequestsCSVIncludesHeaderAndRows() {
        let vm = AppViewModel(defaults: defaults)
        vm.upstreamModels = [
            UpstreamModel(id: "model-a", contextLength: nil, promptPricePer1M: 1.0, completionPricePer1M: 1.0)
        ]
        vm.sessionReportCard.record(.init(
            timestamp: Date(timeIntervalSince1970: 0),
            model: "model-a",
            promptTokens: 100,
            completionTokens: 200,
            promptCacheHitTokens: 40,
            promptCacheMissTokens: 60,
            promptCacheWriteTokens: 10,
            durationSeconds: 0.123,
            path: "/v1/chat/completions",
            wasStreaming: true
        ))

        let csv = vm.sessionRequestsCSV()
        XCTAssertTrue(csv.contains("timestamp,model,path,streaming,prompt_tokens,completion_tokens,total_tokens,prompt_cache_hit_tokens,prompt_cache_miss_tokens,prompt_cache_write_tokens"))
        XCTAssertTrue(csv.contains("model-a"))
        XCTAssertTrue(csv.contains("/v1/chat/completions"))
        XCTAssertTrue(csv.contains(",40,60,10,"))
        XCTAssertTrue(csv.contains("0.000300"))
    }

    func testSessionRequestsCSVNeutralizesFormulaLeadingCellsWithoutChangingOrdinaryCells() {
        let vm = AppViewModel(defaults: defaults)
        let dangerousValues = ["=SUM(1,2)", "+1+1", "-1+1", "@sum", "\tvalue", "\rvalue", "\nvalue"]

        for value in dangerousValues {
            vm.sessionReportCard.record(.init(
                timestamp: Date(timeIntervalSince1970: 0),
                model: value,
                promptTokens: 0,
                completionTokens: 0,
                durationSeconds: 0,
                path: "ordinary-path",
                wasStreaming: false
            ))
        }
        vm.sessionReportCard.record(.init(
            timestamp: Date(timeIntervalSince1970: 0),
            model: "ordinary-model",
            promptTokens: 0,
            completionTokens: 0,
            durationSeconds: 0,
            path: "ordinary-path",
            wasStreaming: false
        ))

        let csv = vm.sessionRequestsCSV()

        XCTAssertTrue(csv.contains("\"'=SUM(1,2)\""))
        XCTAssertTrue(csv.contains("'+1+1"))
        XCTAssertTrue(csv.contains("'-1+1"))
        XCTAssertTrue(csv.contains("'@sum"))
        XCTAssertTrue(csv.contains("'\tvalue"))
        XCTAssertTrue(csv.contains("\"'\rvalue\""))
        XCTAssertTrue(csv.contains("\"'\nvalue\""))
        XCTAssertTrue(csv.contains("ordinary-model,ordinary-path"))
        XCTAssertFalse(csv.contains("'ordinary-model"))
    }

    func testSessionRequestsCSVIsEmptyWhenNoRequestsExist() {
        let vm = AppViewModel(defaults: defaults)

        XCTAssertEqual(vm.sessionRequestsCSV(), "")
    }

    func testTinyCacheHitReportsObservationWithoutEffectivenessClaim() {
        let vm = AppViewModel(defaults: defaults)
        vm.sessionReportCard.record(.init(
            timestamp: Date(timeIntervalSince1970: 0), model: "fixture",
            promptTokens: 1_000_000, completionTokens: 1,
            promptCacheHitTokens: 1, promptCacheMissTokens: 999_999,
            durationSeconds: 0, path: "/v1/chat/completions", wasStreaming: false
        ))
        XCTAssertEqual(vm.promptCachingHomeStatusTitle, "Cache hits observed")
        XCTAssertEqual(vm.sessionReportCard.cacheHitRate, 0.000001)
    }

    func testSessionCacheTelemetryRemainsVisibleWhenCachingIsOff() {
        let vm = AppViewModel(defaults: defaults)
        vm.promptCachingMode = .off
        vm.sessionReportCard.record(.init(
            timestamp: Date(timeIntervalSince1970: 0),
            model: "model-a",
            promptTokens: 100,
            completionTokens: 200,
            promptCacheHitTokens: nil,
            promptCacheMissTokens: nil,
            promptCacheWriteTokens: 100,
            durationSeconds: 0.123,
            path: "/v1/chat/completions",
            wasStreaming: true
        ))

        XCTAssertEqual(vm.promptCachingHomeStatusTitle, "Cache reported")
        XCTAssertEqual(vm.sessionCacheMetricLabel, "Cache Reported")
        XCTAssertEqual(vm.sessionCacheMetricValue, "100 written")
        XCTAssertTrue(vm.sessionCacheTelemetryText.contains("Provider reported"))
        XCTAssertTrue(vm.sessionCacheTelemetryText.contains("100 written"))
        XCTAssertTrue(vm.sessionCacheTelemetryText.contains("Caching is off for future requests"))
    }

    func testSessionRequestJSONIncludesCacheTelemetryFields() throws {
        let vm = AppViewModel(defaults: defaults)
        let record = SessionReportCard.RequestRecord(
            timestamp: Date(timeIntervalSince1970: 0),
            model: "model-a",
            promptTokens: 100,
            completionTokens: 200,
            promptCacheHitTokens: 40,
            promptCacheMissTokens: 60,
            promptCacheWriteTokens: 10,
            durationSeconds: 0.123,
            path: "/v1/chat/completions",
            wasStreaming: true
        )

        let data = Data(vm.sessionRequestJSON(record).utf8)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(payload["prompt_cache_hit_tokens"] as? Int, 40)
        XCTAssertEqual(payload["prompt_cache_miss_tokens"] as? Int, 60)
        XCTAssertEqual(payload["prompt_cache_write_tokens"] as? Int, 10)
    }

    func testBuildBadgeIsHiddenForStableBundle() {
        XCTAssertNil(AppBuildBadge.descriptor(bundleIdentifier: "com.example.ProxyPilot"))
    }

    func testAlphaBuildBadgeUsesAlphaPinkCopy() {
        let descriptor = AppBuildBadge.descriptor(bundleIdentifier: "com.example.ProxyPilot-alpha")

        XCTAssertEqual(descriptor?.text, "Alpha")
        XCTAssertEqual(descriptor?.tintName, "pink")
    }

    func testAlphaBuildDisplayNameNamesAlphaBuild() {
        XCTAssertEqual(
            AppBuildBadge.appDisplayName(bundleIdentifier: "com.example.ProxyPilot-alpha"),
            "ProxyPilot Alpha"
        )
        XCTAssertEqual(
            AppBuildBadge.appDisplayName(bundleIdentifier: "com.example.ProxyPilot"),
            "ProxyPilot"
        )
    }

    func testAppBuildBadgeIsAlphaBundleRecognizesSuffix() {
        XCTAssertTrue(AppBuildBadge.isAlphaBundle("com.example.ProxyPilot-alpha"))
        XCTAssertTrue(AppBuildBadge.isAlphaBundle("com.acme.cool.ProxyPilot-alpha"))
        XCTAssertFalse(AppBuildBadge.isAlphaBundle("com.example.ProxyPilot"))
        XCTAssertFalse(AppBuildBadge.isAlphaBundle("com.example.ProxyPilot-alpha-extra"))
        XCTAssertFalse(AppBuildBadge.isAlphaBundle(nil))
    }

    func testSparkleChannelsStayStableByDefault() {
        XCTAssertEqual(SoftwareUpdateChannelPolicy.allowedChannels(isAlphaBuild: false), [])
    }

    func testSparkleChannelsIncludeAlphaOnlyForAlphaBuilds() {
        XCTAssertEqual(SoftwareUpdateChannelPolicy.allowedChannels(isAlphaBuild: true), ["alpha"])
    }

    func testAlphaRequiredFailureEventsBypassOptionalAnalytics() {
        XCTAssertFalse(TelemetryService.shouldSendRemoteEvent(
            name: "proxy_started",
            telemetryOptIn: false,
            isAlphaBuild: true
        ))
        XCTAssertTrue(TelemetryService.shouldSendRemoteEvent(
            name: "proxy_start_failed",
            telemetryOptIn: false,
            isAlphaBuild: true
        ))
    }

    func testProviderEndpointFailureTelemetryCapturesQwenNewBetaWithoutProviderNameOrURL() {
        let issue = AppIssue(
            code: .upstreamUnauthorized,
            title: "Upstream Authorization Failed",
            message: "Qwen returned HTTP 401 from https://dashscope.console.aliyun.com",
            actions: [.openUpstreamKeyEditor]
        )

        let payload = AppViewModel.telemetryPayloadForProviderEndpointFailure(
            provider: .qwen,
            operation: .modelFetch,
            issue: issue,
            usesDefaultEndpoint: true
        )

        XCTAssertEqual(payload["operation"], "modelFetch")
        XCTAssertEqual(payload["code"], AppIssue.Code.upstreamUnauthorized.rawValue)
        XCTAssertEqual(payload["provider_class"], "cloud")
        XCTAssertEqual(payload["provider_release_stage"], "new_beta")
        XCTAssertEqual(payload["default_endpoint"], "true")
        XCTAssertFalse(payload.values.contains { $0.localizedCaseInsensitiveContains("qwen") })
        XCTAssertFalse(payload.values.contains { $0.localizedCaseInsensitiveContains("dashscope") })
    }

    func testProviderEndpointFailureTelemetryClassifiesExistingPreviewProviders() {
        let payload = AppViewModel.telemetryPayloadForProviderEndpointFailure(
            provider: .miniMax,
            operation: .keyTest,
            issue: nil,
            usesDefaultEndpoint: false
        )

        XCTAssertEqual(payload["operation"], "keyTest")
        XCTAssertEqual(payload["provider_release_stage"], "beta")
        XCTAssertEqual(payload["default_endpoint"], "false")
        XCTAssertNil(payload["code"])
    }

    func testGitHubBugReportURLPrefillsIssueContext() throws {
        let url = try XCTUnwrap(AppViewModel.gitHubBugReportURL(
            appVersion: "1.7.27",
            buildNumber: "98",
            statusText: "Proxy Stopped",
            activeIssueCode: "E003"
        ))
        let text = url.absoluteString.removingPercentEncoding ?? url.absoluteString

        XCTAssertTrue(text.hasPrefix("https://github.com/masterofthechaos/ProxyPilot-public/issues/new?"))
        XCTAssertTrue(text.contains("ProxyPilot bug report"))
        XCTAssertTrue(text.contains("App version: 1.7.27 (98)"))
        XCTAssertTrue(text.contains("Proxy status: Proxy Stopped"))
        XCTAssertTrue(text.contains("Issue code: E003"))
    }

    func testAnalyticsPayloadAllowlistRejectsSensitiveAndModelFields() {
        let payload = TelemetryService.sanitizedPayload([
            "provider_identifier": "openrouter",
            "client_surface": "repogps",
            "status_class": "5xx",
            "prompt": "secret prompt",
            "output": "secret output",
            "model": "vendor/private-model-slug",
            "model_slug": "vendor/private-model-slug",
            "url": "https://private.example/path",
            "raw_error": "credential leaked"
        ], for: "proxy_request_failed")

        XCTAssertEqual(payload["provider_identifier"], "openrouter")
        XCTAssertEqual(payload["client_surface"], "repogps")
        XCTAssertEqual(payload["status_class"], "5xx")
        XCTAssertNil(payload["prompt"])
        XCTAssertNil(payload["output"])
        XCTAssertNil(payload["model"])
        XCTAssertNil(payload["model_slug"])
        XCTAssertNil(payload["url"])
        XCTAssertNil(payload["raw_error"])
    }

    func testSessionSummaryIncludesProviderButNeverSpecificModelSlug() throws {
        let forbiddenModel = "vendor/private-model-slug"
        let sessionID = UUID().uuidString
        let records = [
            RequestRecord(
                timestamp: Date(timeIntervalSince1970: 100),
                model: forbiddenModel,
                promptTokens: 1_200,
                completionTokens: 300,
                promptCacheHitTokens: 800,
                promptCacheMissTokens: 200,
                promptCacheWriteTokens: 100,
                durationSeconds: 1.4,
                path: "/v1/messages",
                wasStreaming: true,
                providerIdentifier: "openrouter",
                promptCachingMode: "computeCacheHints",
                contextCompactionEnabled: true,
                translationMode: "hardened"
            ),
            RequestRecord(
                timestamp: Date(timeIntervalSince1970: 104),
                model: forbiddenModel,
                promptTokens: 50,
                completionTokens: 25,
                durationSeconds: 4.2,
                path: "/v1/chat/completions",
                wasStreaming: false,
                providerIdentifier: "openrouter",
                promptCachingMode: "computeCacheHints",
                contextCompactionEnabled: true,
                translationMode: "hardened"
            )
        ]
        let events = records.map { SessionReportEvent(source: "repogps", sessionID: sessionID, record: $0) }

        let payload = try XCTUnwrap(TelemetryService.sessionSummaryPayloads(from: events).first)
        XCTAssertEqual(payload["provider_identifiers"], "openrouter")
        XCTAssertEqual(payload["client_surface"], "repogps")
        XCTAssertEqual(payload["request_count"], "2")
        XCTAssertEqual(payload["path_categories"], "anthropic_messages,chat_completions")
        XCTAssertFalse(payload.keys.contains { $0.localizedCaseInsensitiveContains("model") })
        XCTAssertFalse(payload.values.contains(forbiddenModel))
    }

    func testSessionSummaryNormalizesUnrecognizedProviderIdentifiers() throws {
        let forbiddenValue = "vendor/private-model-slug"
        let event = SessionReportEvent(source: "gui", sessionID: UUID().uuidString, record: RequestRecord(
            model: "another-private-model",
            promptTokens: 1,
            completionTokens: 1,
            durationSeconds: 1,
            path: "/v1/messages",
            wasStreaming: false,
            providerIdentifier: forbiddenValue
        ))

        let payload = try XCTUnwrap(TelemetryService.sessionSummaryPayloads(from: [event]).first)
        XCTAssertEqual(payload["provider_identifiers"], "other")
        XCTAssertFalse(payload.values.contains(forbiddenValue))
    }

    func testSessionAnalyticsAreProspectiveDeduplicatedAndOptInOnly() {
        var captured: [(String, [String: String])] = []
        let telemetry = TelemetryService(
            defaults: defaults,
            baseDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            postHogDeliveryEnabled: false,
            protectedInternalMarkerURL: nil,
            remoteCaptureHook: { captured.append(($0, $1)) }
        )
        let sessionID = UUID().uuidString
        func event(_ timestamp: TimeInterval) -> SessionReportEvent {
            SessionReportEvent(source: "cli", sessionID: sessionID, record: RequestRecord(
                timestamp: Date(timeIntervalSince1970: timestamp),
                model: "must-never-leave-device",
                promptTokens: 10,
                completionTokens: 5,
                durationSeconds: 1,
                path: "/v1/chat/completions",
                wasStreaming: false,
                providerIdentifier: "qwen"
            ))
        }
        let historical = event(100)
        let future = event(200)

        telemetry.trackSessionReportEvents([historical], telemetryOptIn: false)
        XCTAssertTrue(captured.isEmpty)

        telemetry.trackSessionReportEvents([historical], telemetryOptIn: true)
        XCTAssertTrue(captured.isEmpty, "First opted-in observation establishes a prospective baseline")

        telemetry.trackSessionReportEvents([historical, future], telemetryOptIn: true)
        XCTAssertEqual(captured.map(\.0), ["first_proxied_inference_succeeded", "proxy_session_summary"])
        XCTAssertEqual(captured[0].1["provider_identifier"], "qwen")
        XCTAssertEqual(captured[1].1["provider_identifiers"], "qwen")

        telemetry.trackSessionReportEvents([historical, future], telemetryOptIn: true)
        XCTAssertEqual(captured.count, 2, "Already summarized events must not be resent")
    }

    func testFreshInstallOptionalAnalyticsStillDefaultsOff() {
        XCTAssertNil(defaults.object(forKey: "proxypilot.telemetryOptIn"))
        let vm = AppViewModel(defaults: defaults)
        XCTAssertFalse(vm.telemetryOptIn)
    }

    func testTelemetryDisclosureMatchesExpandedContract() {
        let vm = AppViewModel(defaults: defaults)
        let disclosure = vm.alwaysOnTelemetryDisclosureText
        if !AppBuildBadge.isAlphaBundle(Bundle.main.bundleIdentifier) {
            XCTAssertTrue(disclosure.contains("provider usage"))
            XCTAssertTrue(disclosure.contains("specific model names are never sent"))
            XCTAssertTrue(disclosure.contains("Prompts, completions"))
        }
    }

    func testFeatureModeTelemetryFiresOnlyForPostInitializationChanges() {
        var captured: [(String, [String: String])] = []
        let telemetry = TelemetryService(
            defaults: defaults,
            baseDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            postHogDeliveryEnabled: false,
            protectedInternalMarkerURL: nil,
            remoteCaptureHook: { captured.append(($0, $1)) }
        )
        let vm = AppViewModel(defaults: defaults, telemetryService: telemetry)
        vm.telemetryOptIn = true
        captured.removeAll()

        vm.promptCachingMode = .observeOnly
        vm.anthropicTranslatorFallbackEnabled = true

        let featureEvents = captured.filter { $0.0 == "feature_used" }.map(\.1)
        XCTAssertEqual(featureEvents.count, 2)
        XCTAssertTrue(featureEvents.contains { $0["feature"] == "prompt_caching" && $0["mode"] == "observeOnly" })
        XCTAssertTrue(featureEvents.contains { $0["feature"] == "anthropic_translation" && $0["mode"] == "legacy_fallback" })
    }

    private func makeProviderManager() -> ProviderManager {
        ProviderManager(defaults: defaults, proxyService: ProxyService())
    }

    // MARK: - Coding Harness Tour

    private var harnessPresentedKey: String { "proxypilot.harnessOnboarding.presentedVersion" }
    private var harnessCompletedKey: String { "proxypilot.harnessOnboarding.completedVersion" }
    private var bundleVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    /// Guards the launch sheet chain: macOS silently drops a sheet when two are
    /// presented from the same view, so at most one flag may ever be true.
    private func assertAtMostOneSheetPresented(
        _ vm: AppViewModel,
        line: UInt = #line
    ) {
        let presented = [
            vm.showOnboardingWizard,
            vm.showKeychainAccessPrimer,
            vm.showAnalyticsPrompt,
            vm.showHarnessOnboarding
        ].filter { $0 }.count
        XCTAssertLessThanOrEqual(presented, 1, "More than one launch sheet presented", line: line)
    }

    func testHarnessOnboardingDoesNotInterruptFirstOpen() {
        defaults.set(true, forKey: "proxypilot.didCompleteOnboarding")
        defaults.set(bundleVersion, forKey: "proxypilot.analyticsPromptShownVersion")
        let vm = AppViewModel(defaults: defaults)

        vm.maybeShowHarnessOnboarding()

        XCTAssertFalse(vm.showHarnessOnboarding)
        XCTAssertNil(defaults.string(forKey: harnessPresentedKey))
        assertAtMostOneSheetPresented(vm)
    }

    func testHarnessOnboardingDoesNotAutoShowASecondTime() {
        defaults.set(true, forKey: "proxypilot.didCompleteOnboarding")
        defaults.set(bundleVersion, forKey: harnessPresentedKey)
        let vm = AppViewModel(defaults: defaults)

        vm.maybeShowHarnessOnboarding()

        XCTAssertFalse(vm.showHarnessOnboarding)
    }

    /// Presence-gated, not version-equality-gated: a later release must not re-present it.
    func testHarnessOnboardingDoesNotReappearOnALaterVersion() {
        defaults.set(true, forKey: "proxypilot.didCompleteOnboarding")
        defaults.set("0.0.1-ancient", forKey: harnessPresentedKey)
        let vm = AppViewModel(defaults: defaults)

        vm.maybeShowHarnessOnboarding()

        XCTAssertFalse(vm.showHarnessOnboarding)
    }

    func testHarnessOnboardingSkipDoesNotPromoteTerminalFeatures() {
        defaults.set(true, forKey: "proxypilot.didCompleteOnboarding")
        let vm = AppViewModel(defaults: defaults)
        vm.maybeShowHarnessOnboarding()

        vm.finishHarnessOnboarding(completed: false)

        XCTAssertFalse(vm.showHarnessOnboarding)
        XCTAssertFalse(vm.harnessOnboardingBadgeVisible)
        XCTAssertNil(defaults.string(forKey: harnessCompletedKey))
    }

    func testHarnessOnboardingCompletionClearsBadge() {
        defaults.set(true, forKey: "proxypilot.didCompleteOnboarding")
        let vm = AppViewModel(defaults: defaults)
        vm.maybeShowHarnessOnboarding()

        vm.finishHarnessOnboarding(completed: true)

        XCTAssertFalse(vm.showHarnessOnboarding)
        XCTAssertFalse(vm.harnessOnboardingBadgeVisible)
        XCTAssertEqual(defaults.string(forKey: harnessCompletedKey), bundleVersion)
    }

    func testHarnessBadgeStaysHiddenAfterRelaunchOnceCompleted() {
        defaults.set(bundleVersion, forKey: harnessCompletedKey)

        let relaunched = AppViewModel(defaults: defaults)

        XCTAssertFalse(relaunched.harnessOnboardingBadgeVisible)
    }

    func testHarnessBadgeHiddenEvenWithoutCompletingOptionalTour() {
        defaults.set(bundleVersion, forKey: harnessPresentedKey)

        let relaunched = AppViewModel(defaults: defaults)

        XCTAssertFalse(relaunched.harnessOnboardingBadgeVisible)
    }

    /// Manual re-entry is always available, even after the tour was completed.
    func testOpenHarnessOnboardingIgnoresPersistedKeys() {
        defaults.set(true, forKey: "proxypilot.didCompleteOnboarding")
        defaults.set(bundleVersion, forKey: harnessPresentedKey)
        defaults.set(bundleVersion, forKey: harnessCompletedKey)
        let vm = AppViewModel(defaults: defaults)

        vm.openHarnessOnboarding(surface: "harnesses_tab")

        XCTAssertTrue(vm.showHarnessOnboarding)
    }

    func testHarnessOnboardingSuppressedDuringWelcomeWizard() {
        let vm = AppViewModel(defaults: defaults)
        XCTAssertTrue(vm.showOnboardingWizard)

        vm.maybeShowHarnessOnboarding()

        XCTAssertFalse(vm.showHarnessOnboarding)
        XCTAssertNil(defaults.string(forKey: harnessPresentedKey))
        assertAtMostOneSheetPresented(vm)
    }

    func testHarnessOnboardingSuppressedWhileAnalyticsPromptIsUp() throws {
        try XCTSkipUnless(analyticsPromptAvailableInTestHost)
        defaults.set(true, forKey: "proxypilot.didCompleteOnboarding")
        let vm = AppViewModel(defaults: defaults)
        vm.maybeShowAnalyticsPrompt()
        XCTAssertTrue(vm.showAnalyticsPrompt)

        vm.maybeShowHarnessOnboarding()

        XCTAssertFalse(vm.showHarnessOnboarding)
        assertAtMostOneSheetPresented(vm)
    }

    /// Micah's ordering requirement: the tour follows the analytics decision, so an
    /// opted-in user has the tour itself attributed.
    func testHarnessOnboardingFollowsAnalyticsPromptDismissal() throws {
        try XCTSkipUnless(analyticsPromptAvailableInTestHost)
        defaults.set(true, forKey: "proxypilot.didCompleteOnboarding")
        let vm = AppViewModel(defaults: defaults)
        vm.maybeShowAnalyticsPrompt()
        vm.maybeShowHarnessOnboarding()
        XCTAssertFalse(vm.showHarnessOnboarding)

        vm.dismissAnalyticsPrompt(optIn: true)

        XCTAssertFalse(vm.showAnalyticsPrompt)
        XCTAssertFalse(vm.showHarnessOnboarding)
        assertAtMostOneSheetPresented(vm)
    }

    /// Mirrors ContentView's sheet binding, which routes any dismissal — Escape or a
    /// click outside included — through the view model rather than setting the flag.
    /// Calling the method directly would pass even if the binding bypassed it.
    private func dismissKeychainPrimerThroughSheetBinding(_ vm: AppViewModel) {
        let binding = Binding(
            get: { vm.showKeychainAccessPrimer },
            set: { newValue in
                if !newValue && vm.showKeychainAccessPrimer {
                    vm.dismissKeychainAccessPrimer()
                } else {
                    vm.showKeychainAccessPrimer = newValue
                }
            }
        )
        binding.wrappedValue = false
    }

    func testHarnessOnboardingFollowsKeychainPrimerSheetDismissal() {
        defaults.set(true, forKey: "proxypilot.didCompleteOnboarding")
        defaults.set(bundleVersion, forKey: "proxypilot.analyticsPromptShownVersion")
        let vm = AppViewModel(defaults: defaults)
        vm.showKeychainAccessPrimer = true
        vm.maybeShowHarnessOnboarding()
        XCTAssertFalse(vm.showHarnessOnboarding)

        dismissKeychainPrimerThroughSheetBinding(vm)

        XCTAssertFalse(vm.showKeychainAccessPrimer)
        XCTAssertFalse(vm.showHarnessOnboarding)
        assertAtMostOneSheetPresented(vm)
    }

    /// The Keychain primer had no dismissal chain point before this flow existed;
    /// without one the tour never appears for anyone with an authorized stored key.
    func testHarnessOnboardingFollowsKeychainPrimerDismissal() {
        defaults.set(true, forKey: "proxypilot.didCompleteOnboarding")
        defaults.set(bundleVersion, forKey: "proxypilot.analyticsPromptShownVersion")
        let vm = AppViewModel(defaults: defaults)
        vm.showKeychainAccessPrimer = true
        vm.maybeShowHarnessOnboarding()
        XCTAssertFalse(vm.showHarnessOnboarding)

        vm.dismissKeychainAccessPrimer()

        XCTAssertFalse(vm.showHarnessOnboarding)
        assertAtMostOneSheetPresented(vm)
    }

    /// Manual re-entry must not let a later `maybeShowAnalyticsPrompt()` double-present.
    func testAnalyticsPromptSuppressedWhileHarnessTourIsUp() {
        defaults.set(true, forKey: "proxypilot.didCompleteOnboarding")
        let vm = AppViewModel(defaults: defaults)
        vm.openHarnessOnboarding(surface: "harnesses_tab")
        XCTAssertTrue(vm.showHarnessOnboarding)

        vm.maybeShowAnalyticsPrompt()

        XCTAssertFalse(vm.showAnalyticsPrompt)
        assertAtMostOneSheetPresented(vm)
    }

    func testResetToFreshInstallClearsHarnessOnboardingState() async {
        defaults.set(bundleVersion, forKey: harnessPresentedKey)
        defaults.set(bundleVersion, forKey: harnessCompletedKey)
        let vm = AppViewModel(defaults: defaults)
        XCTAssertFalse(vm.harnessOnboardingBadgeVisible)

        await vm.resetToFreshInstall()

        XCTAssertNil(defaults.string(forKey: harnessPresentedKey))
        XCTAssertNil(defaults.string(forKey: harnessCompletedKey))
        XCTAssertFalse(vm.harnessOnboardingBadgeVisible)
        XCTAssertFalse(vm.showHarnessOnboarding)
    }
}
