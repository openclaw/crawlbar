import CrawlBarCore
import Foundation

@main
enum CrawlBarCLI {
    private static let version = "0.8.1"

    static func main() {
        do {
            try Self.run(Array(CommandLine.arguments.dropFirst()))
        } catch {
            CLIOutput.writeError(error.localizedDescription)
            Foundation.exit(1)
        }
    }

    private static func run(_ arguments: [String]) throws {
        let wantsHelp = arguments.prefix { $0 != "--" }.indices.contains { index in
            arguments[index] == "--help" ||
                (arguments[index] == "-h" && (index == 0 || arguments[index - 1] != "--value"))
        }
        guard let command = arguments.first, command != "help", !wantsHelp else {
            Self.printHelp()
            return
        }
        if arguments == ["--version"] {
            print(Self.version)
            return
        }

        let options = try CLIOptions(arguments.dropFirst())
        let registry = CrawlAppRegistry()
        let runner = CrawlCommandRunner()
        let statusService = CrawlStatusService(runner: runner)
        let installer = CrawlInstaller()

        switch command {
        case "apps":
            try Self.printApps(registry: registry, json: options.json)
        case "logs":
            try Self.printLogs(json: options.json)
        case "metadata":
            try Self.printMetadata(
                registry: registry,
                appID: options.appID,
                json: options.json,
                diagnostics: options.diagnostics)
        case "status":
            try Self.printStatus(registry: registry, statusService: statusService, options: options)
        case "backup":
            try Self.backup(registry: registry, statusService: statusService, json: options.json, appID: options.requiredAppID())
        case "folder":
            try Self.printFolder(registry: registry, statusService: statusService, json: options.json, appID: options.requiredAppID())
        case "doctor", "refresh":
            try Self.runAction(command, registry: registry, runner: runner, json: options.json, appID: options.requiredAppID())
        case "install":
            try Self.install(registry: registry, installer: installer, json: options.json, appID: options.requiredAppID())
        case "query":
            try Self.query(registry: registry, runner: runner, options: options)
        case "action":
            guard let action = options.positionals.first, action.nilIfBlank != nil else {
                throw CLIError.usage("action requires an action id")
            }
            try Self.runAction(action, registry: registry, runner: runner, json: options.json, appID: options.requiredAppID())
        case "config":
            try Self.runConfig(options, registry: registry)
        case "dev":
            try Self.runDev(options, registry: registry)
        default:
            throw CLIError.usage("unknown command: \(command)")
        }
    }

    private static func printApps(registry: CrawlAppRegistry, json: Bool) throws {
        let apps = try registry.installationsWithSources(includeDisabled: true).map {
            CLIApp($0.installation, builtIn: $0.builtIn)
        }
        if json {
            try CLIOutput.writeJSON(apps)
            return
        }
        for app in apps {
            let marker = app.availability == .comingSoon ? "soon" : (app.enabled ? (app.available ? "ok" : "missing") : "disabled")
            print("\(marker)\t\(app.id)\t\(app.displayName)")
        }
    }

    private static func printMetadata(
        registry: CrawlAppRegistry,
        appID: CrawlAppID?,
        json: Bool,
        diagnostics: Bool)
        throws
    {
        if diagnostics {
            let config = try registry.loadConfig()
            let diagnostics = CrawlManifestCatalog().diagnostics(config: config)
            if json {
                try CLIOutput.writeJSON(diagnostics)
                return
            }
            if diagnostics.isEmpty {
                print("ok")
                return
            }
            for diagnostic in diagnostics {
                print("warning\t\(diagnostic.path)\t\(diagnostic.message)")
            }
            return
        }

        let installations = try registry.installations(includeDisabled: true)
        let manifests = installations
            .filter { appID == nil || $0.id == appID }
            .map(\.manifest)
        if json {
            try CLIOutput.writeJSON(manifests)
            return
        }
        for manifest in manifests {
            print("\(manifest.id.rawValue)\t\(manifest.displayName)\t\(manifest.binary.name)")
        }
    }

    private static func printLogs(json: Bool) throws {
        let logs = CrawlActionLogStore().recent(limit: 50).map { $0.path }
        if json {
            try CLIOutput.writeJSON(logs)
            return
        }
        logs.forEach { print($0) }
    }

    private static func printStatus(
        registry: CrawlAppRegistry,
        statusService: CrawlStatusService,
        options: CLIOptions)
        throws
    {
        let requestedID = options.appID
        let installations = try registry.installations(includeDisabled: true)
            .filter { requestedID == nil || requestedID == CrawlAppID(rawValue: "all") || $0.id == requestedID }
        let statuses = installations.map { installation -> CrawlAppStatus in
            statusService.status(
                for: installation,
                configValues: registry.statusConfigValues(for: installation),
                timeoutSeconds: 30)
        }

        if options.json {
            try CLIOutput.writeJSON(statuses)
            return
        }
        for status in statuses {
            print("\(status.state.rawValue)\t\(status.appID.rawValue)\t\(status.summary)")
        }
    }

    private static func runAction(
        _ action: String,
        registry: CrawlAppRegistry,
        runner: CrawlCommandRunner,
        json: Bool,
        appID: CrawlAppID)
        throws
    {
        guard let installation = try registry.installation(for: appID) else {
            throw CLIError.usage("unknown app: \(appID.rawValue)")
        }
        guard installation.enabled else {
            throw CLIError.usage("\(appID.rawValue) is disabled")
        }
        guard installation.binaryPath != nil else {
            throw CLIError.usage("\(installation.manifest.binary.name) is not on PATH")
        }
        let result = try runner.run(
            installation: installation,
            configValues: registry.executionConfigValues(for: installation),
            action: action,
            timeoutSeconds: 600)
        try CLIOutput.writeAction(result, json: json)
    }

    private static func install(
        registry: CrawlAppRegistry,
        installer: CrawlInstaller,
        json: Bool,
        appID: CrawlAppID)
        throws
    {
        guard let installation = try registry.installation(for: appID) else {
            throw CLIError.usage("unknown app: \(appID.rawValue)")
        }
        guard installation.manifest.availability == .available else {
            throw CLIError.usage("\(installation.manifest.displayName) is coming soon")
        }
        let result = try installer.install(installation)
        try CLIOutput.writeAction(result, json: json, fallback: "installed \(installation.manifest.binary.name)")
    }

    private static func backup(
        registry: CrawlAppRegistry,
        statusService: CrawlStatusService,
        json: Bool,
        appID: CrawlAppID)
        throws
    {
        let status = try Self.status(for: appID, registry: registry, statusService: statusService)
        let backup = try CrawlDatabaseBackupStore.backup(status: status)
        if json {
            try CLIOutput.writeJSON(backup)
            return
        }
        print(backup.directory)
    }

    private static func printFolder(
        registry: CrawlAppRegistry,
        statusService: CrawlStatusService,
        json: Bool,
        appID: CrawlAppID)
        throws
    {
        let status = try Self.status(for: appID, registry: registry, statusService: statusService)
        guard let path = status.databases.first(where: { $0.isPrimary })?.path ?? status.databasePath else {
            throw CLIError.usage("no database folder for \(appID.rawValue)")
        }
        let folder = URL(fileURLWithPath: PathExpander.expandHome(path)).deletingLastPathComponent().path
        if json {
            try CLIOutput.writeJSON(["app_id": appID.rawValue, "folder": folder])
            return
        }
        print(folder)
    }

    private static func status(
        for appID: CrawlAppID,
        registry: CrawlAppRegistry,
        statusService: CrawlStatusService)
        throws -> CrawlAppStatus
    {
        guard let installation = try registry.installation(for: appID) else {
            throw CLIError.usage("unknown app: \(appID.rawValue)")
        }
        return statusService.status(
            for: installation,
            configValues: registry.statusConfigValues(for: installation),
            timeoutSeconds: 30)
    }

    private static func printHelp() {
        print("""
        crawlbar commands:
          --version
          apps [--json]
          backup --app <id> [--json]
          folder --app <id> [--json]
          logs [--json]
          metadata [--app <id>] [--json] [--diagnostics]
          status [--app <id|all>] [--json]
          install --app <id> [--json]
          query [--app <id|all>] [--json] -- <text-or-sql>
          doctor --app <id> [--json]
          refresh --app <id> [--json]
          action <action-id> --app <id> [--json]
          config path|validate|init
          config get --app <id> [--key <id>] [--json] [--reveal]
          config set --app <id> --key <id> --value <value> [--json]
          dev register --app <id> --binary <path> [--json]
          dev unregister --app <id> [--json]
          dev list [--json]
        """)
    }
}
