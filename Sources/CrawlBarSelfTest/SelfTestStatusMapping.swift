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
        let manifestData = try Data(contentsOf: URL(fileURLWithPath: "examples/manifests/notifdex.json"))
        let manifest = try CrawlCoding.makeJSONDecoder().decode(CrawlAppManifest.self, from: manifestData)
        let staleEpoch = Date().timeIntervalSince1970 - 3_600
        let notifdexOutput = """
        {
          "agentAccessEnabled": true,
          "contractVersion": 1,
          "lastCapturedAt": \(staleEpoch),
          "observationCount": 42,
          "openFollowUpCount": 1,
          "peopleCount": 3,
          "schemaVersion": 14,
          "syncPaired": true,
          "workspaceCount": 2
        }
        """
        let result = CrawlCommandResult(
            appID: CrawlAppID(rawValue: "notifdex"),
            action: "status",
            exitCode: 0,
            stdout: notifdexOutput,
            stderr: "",
            startedAt: Date(),
            finishedAt: Date())
        let status = CrawlStatusMapper().status(
            from: result,
            manifest: manifest,
            staleAfterSeconds: 900)
        try Self.expect(status.counts.contains(CrawlCount(id: "observations", label: "Observations", value: 42)), "notifdex observationCount maps")
        try Self.expect(status.counts.contains(CrawlCount(id: "people", label: "People", value: 3)), "notifdex peopleCount maps")
        try Self.expect(status.counts.contains(CrawlCount(id: "workspaces", label: "Workspaces", value: 2)), "notifdex workspaceCount maps")
        try Self.expect(status.counts.contains(CrawlCount(id: "open_follow_ups", label: "Open Follow-Ups", value: 1)), "notifdex openFollowUpCount maps")
        try Self.expect(status.lastSyncAt != nil, "notifdex lastCapturedAt maps to lastSyncAt")
        try Self.expect(status.freshness?.status == .stale, "notifdex old capture maps to stale freshness")
        try Self.expect(status.state == .stale, "notifdex stale capture drives stale state")
        try Self.expect(status.summary == "42 observations, 3 people", "notifdex summary reflects mapped counts")
    }
}
