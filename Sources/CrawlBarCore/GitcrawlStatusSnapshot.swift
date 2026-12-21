import Foundation

public enum GitcrawlStatusSnapshot {
    public static func repository(for installation: CrawlAppInstallation) -> String? {
        guard let selection = try? Self.databaseSelection(for: installation) else { return nil }
        return selection.path.flatMap(Self.repository(fromDatabasePath:))
            ?? Self.reportContext(databasePath: selection.path, allowLatest: selection.allowLatest)?.repository
    }

    public static func status(for installation: CrawlAppInstallation) -> CrawlAppStatus? {
        guard let selection = try? Self.databaseSelection(for: installation),
              let context = Self.reportContext(databasePath: selection.path, allowLatest: selection.allowLatest),
              let data = try? Data(contentsOf: context.reportURL),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return nil }

        let portable = object["portable"] as? [String: Any]
        let threads = portable?["threads"] as? [String: Any]
        let clusters = portable?["clusters"] as? [String: Any]
        let repository = object["repository"] as? [String: Any]
        let latestUpdatedAt = Self.date(threads?["latestUpdatedAt"])
        let mapper = CrawlStatusMapper()
        let totalThreads = threads?["total"].flatMap(mapper.int)
        let openThreads = threads?["open"].flatMap(mapper.int)
        let clusterGroups = clusters?["groups"].flatMap(mapper.int)

        let counts = [
            totalThreads.map { CrawlCount(id: "threads", label: "Threads", value: $0) },
            openThreads.map { CrawlCount(id: "open_threads", label: "Open Threads", value: $0) },
            clusterGroups.map { CrawlCount(id: "clusters", label: "Clusters", value: $0) },
            repository == nil ? nil : CrawlCount(id: "repositories", label: "Repositories", value: 1),
        ].compactMap { $0 }

        let status = CrawlAppStatus(
            appID: installation.id,
            state: mapper.state(lastSyncAt: latestUpdatedAt, fallback: .current, staleAfterSeconds: installation.staleAfterSeconds),
            summary: mapper.summary(from: counts, fallback: "Git Crawl status is current"),
            configPath: Self.configPath(for: installation)?.path,
            databasePath: context.databasePath,
            lastSyncAt: latestUpdatedAt,
            counts: counts,
            freshness: mapper.freshness(lastSyncAt: latestUpdatedAt, staleAfterSeconds: installation.staleAfterSeconds))
        return CrawlDatabaseInventory.enrich(status, manifest: installation.manifest)
    }

    private struct ReportContext {
        var reportURL: URL
        var databasePath: String?
        var repository: String?
    }

    private static func reportContext(databasePath: String?, allowLatest: Bool) -> ReportContext? {
        if let databasePath,
           let reportURL = Self.adjacentReportURL(databasePath: databasePath)
        {
            return ReportContext(
                reportURL: reportURL,
                databasePath: databasePath,
                repository: Self.repository(fromDatabasePath: databasePath) ?? Self.reportRepository(reportURL))
        }

        // Only an unconfigured crawler can use the newest report from another store.
        guard allowLatest else { return nil }
        guard let reportURL = Self.latestStoreReportURL() else { return nil }
        let repository = Self.reportRepository(reportURL)
        return ReportContext(
            reportURL: reportURL,
            databasePath: Self.storeDatabasePath(reportURL: reportURL, repository: repository),
            repository: repository)
    }

    private static func latestStoreReportURL() -> URL? {
        let storesURL = URL(fileURLWithPath: PathExpander.expandHome("~/.config/gitcrawl/stores"), isDirectory: true)
        guard let storeURLs = try? FileManager.default.contentsOfDirectory(
            at: storesURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles])
        else { return nil }

        var candidates: [(url: URL, modifiedAt: Date)] = []
        for storeURL in storeURLs {
            let reportURL = storeURL.appendingPathComponent("reports/latest-status.json")
            guard FileManager.default.fileExists(atPath: reportURL.path) else { continue }
            let values = try? reportURL.resourceValues(forKeys: [.contentModificationDateKey])
            candidates.append((reportURL, values?.contentModificationDate ?? .distantPast))
        }
        return candidates.sorted { $0.modifiedAt > $1.modifiedAt }.first?.url
    }

    private static func storeDatabasePath(reportURL: URL, repository: String?) -> String? {
        let storeURL = reportURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let dataURL = storeURL.appendingPathComponent("data", isDirectory: true)
        if let repository {
            let filename = repository.replacingOccurrences(of: "/", with: "__") + ".sync.db"
            let databaseURL = dataURL.appendingPathComponent(filename)
            if FileManager.default.fileExists(atPath: databaseURL.path) {
                return databaseURL.path
            }
        }
        return CrawlDatabaseInventory.sqliteFiles(in: dataURL).first?.path
    }

    private static func adjacentReportURL(databasePath: String) -> URL? {
        let databaseURL = URL(fileURLWithPath: databasePath)
        let reportURL = databaseURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("reports/latest-status.json")
        return FileManager.default.fileExists(atPath: reportURL.path) ? reportURL : nil
    }

    private static func reportRepository(_ reportURL: URL) -> String? {
        guard let data = try? Data(contentsOf: reportURL),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let repository = object["repository"] as? [String: Any]
        else { return nil }

        if let fullName = repository["fullName"] as? String ?? repository["full_name"] as? String,
           fullName.contains("/")
        {
            return fullName
        }
        if let owner = repository["owner"] as? String,
           let name = repository["name"] as? String
        {
            return "\(owner)/\(name)"
        }
        return nil
    }

    private static func repository(fromDatabasePath databasePath: String) -> String? {
        let filename = URL(fileURLWithPath: databasePath).lastPathComponent
        let stem = filename.replacingOccurrences(of: ".sync.db", with: "")
        let parts = stem.split(separator: "__", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        return "\(parts[0])/\(parts[1])"
    }

    private static func databaseSelection(for installation: CrawlAppInstallation) throws -> (path: String?, allowLatest: Bool)? {
        guard installation.id == BuiltInCrawlApps.gitcrawlID else { return nil }
        if let url = Self.configPath(for: installation), FileManager.default.fileExists(atPath: url.path) {
            let source = try String(contentsOf: url, encoding: .utf8)
            let statements = try CrawlNativeConfigStore.statements(in: source)
            for key in [["db_path"], ["portable_store", "db_path"]] {
                let values = try CrawlNativeConfigStore.readValues(
                    in: statements, optionIDsByConfigKey: [key: "db_path"], requiredScalars: ["db_path"])
                if let path = values["db_path"]?.nilIfBlank {
                    return (PathExpander.expandHome(path), false)
                }
            }
        }
        return (installation.manifest.paths.defaultDatabase.map { PathExpander.expandHome($0) }, true)
    }

    private static func configPath(for installation: CrawlAppInstallation) -> URL? {
        if let override = installation.configPathOverride?.nilIfBlank {
            return URL(fileURLWithPath: PathExpander.expandHome(override))
        }
        if let envName = installation.manifest.paths.configEnv,
           let envValue = ProcessInfo.processInfo.environment[envName]?.nilIfBlank
        {
            return URL(fileURLWithPath: PathExpander.expandHome(envValue))
        }
        guard let defaultConfig = installation.manifest.paths.defaultConfig else { return nil }
        return URL(fileURLWithPath: PathExpander.expandHome(defaultConfig))
    }

    private static func date(_ value: Any?) -> Date? {
        guard let string = value as? String, let trimmed = string.nilIfBlank else { return nil }
        return ISO8601DateFormatter.crawlBarDate(from: trimmed)
    }
}
