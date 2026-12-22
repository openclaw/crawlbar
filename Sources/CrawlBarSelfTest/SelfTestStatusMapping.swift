import CrawlBarCore
import Foundation

extension CrawlBarSelfTest {
    static func testStatusMapperNormalizesCounts() throws {
        let output = """
        {"message_count":42,"channel_count":3,"last_sync_at":"2026-05-01T12:00:00Z","db_path":"/tmp/discrawl.db"}
        """
        let result = CrawlCommandResult(
            appID: BuiltInCrawlApps.discrawlID,
            action: "status",
            exitCode: 0,
            stdout: output,
            stderr: "",
            startedAt: Date(),
            finishedAt: Date())

        let status = CrawlStatusMapper().status(from: result, manifest: BuiltInCrawlApps.discrawl)
        try Self.expect(status.counts.contains(CrawlCount(id: "messages", label: "Messages", value: 42)), "discrawl messages map")
        try Self.expect(status.lastSyncAt != nil, "whole-second last sync dates map")
        try Self.expect(status.databasePath == "/tmp/discrawl.db", "database path maps")
        try Self.expect(status.databases.first?.label == "Discord archive", "database inventory maps")
        try Self.expect(status.databases.first?.counts.contains(CrawlCount(id: "messages", label: "Messages", value: 42)) == true, "database inventory carries counts")
    }

    static func testStatusMapperTelegramFreshness() throws {
        let telecrawlOutput = """
        {
          "db_path": "/tmp/telecrawl.db",
          "chats": 3,
          "messages": 42,
          "unread_chats": 1,
          "unread_messages": 5,
          "media_messages": 6,
          "folders": 2,
          "topics": 4,
          "last_import_at": "2026-05-01T12:00:00Z"
        }
        """
        let telecrawlResult = CrawlCommandResult(
            appID: BuiltInCrawlApps.telecrawlID,
            action: "status",
            exitCode: 0,
            stdout: telecrawlOutput,
            stderr: "",
            startedAt: Date(),
            finishedAt: Date())
        let telecrawlStatus = CrawlStatusMapper().status(
            from: telecrawlResult,
            manifest: BuiltInCrawlApps.telecrawl,
            staleAfterSeconds: 60)
        try Self.expect(telecrawlStatus.counts.contains(CrawlCount(id: "messages", label: "Messages", value: 42)), "telecrawl messages map")
        try Self.expect(telecrawlStatus.counts.contains(CrawlCount(id: "chats", label: "Chats", value: 3)), "telecrawl chats map")
        try Self.expect(telecrawlStatus.lastSyncAt == telecrawlStatus.lastImportAt, "telecrawl import time maps to sync freshness")
        try Self.expect(telecrawlStatus.state == .stale, "telecrawl import freshness drives stale state")
        try Self.expect(telecrawlStatus.databases.first?.label == "Telegram archive", "telecrawl database inventory maps")
    }

    static func testStatusMapperNormalizesNotifdexSnapshot() throws {
        let example = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("examples/manifests/notifdex.json")
        let manifest = try CrawlCoding.makeJSONDecoder().decode(CrawlAppManifest.self, from: Data(contentsOf: example))
        try Self.expect(manifest.branding.bundleIdentifier == "com.notifdex.mac", "Notifdex identifies its native app")
        try Self.expect(manifest.branding.symbolName == "bell.badge", "Notifdex retains its fallback icon")
        let mapper = CrawlStatusMapper()
        func snapshot(_ json: String, for app: CrawlAppManifest) -> CrawlAppStatus {
            let result = CrawlCommandResult(
                appID: app.id, action: "status", exitCode: 0, stdout: json, stderr: "",
                startedAt: Date(), finishedAt: Date())
            return mapper.status(from: result, manifest: app, staleAfterSeconds: 900)
        }

        let output = """
        {"contractVersion":2,"lastCapturedAt":1700000000,"observationCount":42,
         "openFollowUpCount":1,"peopleCount":3,"workspaceCount":2,"schemaVersion":14}
        """
        let status = snapshot(output, for: manifest)
        try Self.expect(status.counts == [
            CrawlCount(id: "observations", label: "Observations", value: 42),
            CrawlCount(id: "people", label: "People", value: 3),
            CrawlCount(id: "workspaces", label: "Workspaces", value: 2),
            CrawlCount(id: "open_follow_ups", label: "Open Follow-Ups", value: 1),
        ], "Notifdex snapshot counts retain their order")
        try Self.expect(status.lastSyncAt == Date(timeIntervalSince1970: 1_700_000_000), "capture epoch is in seconds")
        try Self.expect(status.freshness?.status == .stale && status.state == .stale, "old captures are stale")
        try Self.expect(status.summary == "42 observations, 3 people", "summary uses the leading counters")

        let empty = snapshot(#"{"observationCount":0}"#, for: manifest)
        try Self.expect(empty.counts.first?.value == 0 && empty.freshness == nil, "an empty archive has no capture time")
        var unrelated = manifest
        unrelated.id = CrawlAppID(rawValue: "other")
        unrelated.binary.name = "other"
        let other = snapshot(output, for: unrelated)
        try Self.expect(other.counts.isEmpty && other.lastSyncAt == nil, "only Notifdex uses the snapshot adapter")
    }
}
