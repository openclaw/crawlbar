import CrawlBarCore
import Foundation

extension CrawlBarSettingsModel {
    func refreshAll() {
        self.loadRecentResultsAsync()
        self.refreshTask?.cancel()
        let generation = UUID()
        self.refreshGeneration = generation
        self.isRefreshing = true
        let appsForStatus = self.apps
        let registry = self.registry
        let statusService = self.statusService
        self.refreshTask = Task.detached {
            let installations = (try? registry.installations(includeDisabled: true)) ?? []
            let appConfigsByID = Dictionary(uniqueKeysWithValues: appsForStatus.map { ($0.id, $0) })
            let statusInstallations = CrawlBarCrawlerClassifier.statusInstallations(
                installations,
                appConfigsByID: appConfigsByID)
            await MainActor.run {
                guard self.refreshGeneration == generation else { return }
                let installationsByID = Dictionary(uniqueKeysWithValues: installations.map { ($0.id, $0) })
                self.installations = installationsByID
                self.apps = Self.sortedAppConfigs(self.apps, installationsByID: installationsByID)
            }
            await statusService.refresh(statusInstallations, registry: registry) { updates in
                guard self.refreshGeneration == generation else { return }
                self.statuses.merge(updates) { _, latest in latest }
                CrawlBarStateBroadcast.statusesDidChange(updates)
            }
            await MainActor.run {
                guard self.refreshGeneration == generation else { return }
                self.isRefreshing = false
                self.refreshTask = nil
            }
        }
    }

    func runAction(_ action: String, appID: CrawlAppID) {
        guard let installation = self.installations[appID], self.runningActions[appID] == nil else { return }
        let config = self.apps.first { $0.id == appID } ?? CrawlBarAppConfig(id: appID)
        self.runningActions[appID] = action
        self.actionMessages[appID] = "Running \(Self.actionTitle(action))..."
        let runner = self.runner
        let statusService = self.statusService
        let logStore = self.logStore
        let registry = self.registry
        Task.detached {
            let actionConfigValues = registry.executionConfigValues(for: installation, runner: runner)
            let nativePublicationGuard = registry.nativePublicationGuard(for: installation, configValues: actionConfigValues, runner: runner)
            let message: String
            var actionError: CrawlAppStatus?
            var generation: UInt64?
            do {
                CrawlBarLog.actions.notice("Running \(action, privacy: .public) for \(appID.rawValue, privacy: .public) from settings")
                let outcome = try CrawlActionCoordinator.shared.run(
                    installation: installation,
                    config: config,
                    configValues: actionConfigValues,
                    action: action,
                    allowShare: {
                        registry.matchesPersistedAppConfig(config, manifest: installation.manifest) && nativePublicationGuard()
                    },
                    execute: { next in
                        try runner.run(
                            installation: installation, configValues: actionConfigValues,
                            action: next, timeoutSeconds: 600)
                    })
                generation = outcome.generation
                for result in outcome.results { _ = try? logStore.save(result) }
                message = outcome.failure?.summary ?? "\(Self.actionTitle(action)) finished"
                actionError = outcome.failure
            } catch CrawlActionCoordinatorError.busy {
                await MainActor.run {
                    self.runningActions[appID] = nil
                    self.actionMessages[appID] = "An action is already running for this crawler"
                }
                return
            } catch {
                CrawlBarLog.actions.error(
                    "\(action, privacy: .public) for \(appID.rawValue, privacy: .public) threw: \(error.localizedDescription, privacy: .public)")
                message = error.localizedDescription
                actionError = CrawlAppStatus.commandFailure(
                    appID: appID, action: action, message: error.localizedDescription, fallback: "\(action) failed")
            }
            let refreshedStatus = statusService.status(
                for: installation,
                configValues: registry.statusConfigValues(for: installation),
                timeoutSeconds: 5)
            await MainActor.run {
                self.runningActions[appID] = nil
                if let generation, !CrawlActionCoordinator.shared.isCurrent(appID, generation: generation) {
                    self.actionMessages[appID] = nil
                    return
                }
                let status = refreshedStatus.applyingFailure(actionError, previous: self.statuses[appID])
                self.statuses[appID] = status
                CrawlBarStateBroadcast.statusesDidChange([appID: status])
                self.actionMessages[appID] = message
                self.loadRecentResults()
            }
        }
    }

    func loadRecentResults() {
        self.recentResultsGeneration = UUID()
        self.recentResults = Self.recentResults(logStore: self.logStore)
    }

    func loadRecentResultsAsync() {
        let logStore = self.logStore
        let generation = UUID()
        self.recentResultsGeneration = generation
        Task.detached {
            let results = Self.recentResults(logStore: logStore)
            await MainActor.run {
                guard self.recentResultsGeneration == generation else { return }
                self.recentResults = results
            }
        }
    }

    @objc func statusesDidChange(_ notification: Notification) {
        guard let updates = CrawlBarStateBroadcast.statuses(from: notification) else { return }
        self.statuses.merge(updates) { _, latest in latest }
    }

    nonisolated static func actionTitle(_ action: String) -> String {
        switch action {
        case "refresh":
            "Sync"
        case "doctor":
            "Doctor"
        case "unlock":
            "Unlock"
        case "publish":
            "Publish"
        case "cloud-publish":
            "Cloud Publish"
        case "remote-status":
            "Remote Status"
        case "remote-archives":
            "Remote Archives"
        case "update":
            "Update"
        case "desktop-cache-import":
            "Desktop Import"
        default:
            action
        }
    }
}
