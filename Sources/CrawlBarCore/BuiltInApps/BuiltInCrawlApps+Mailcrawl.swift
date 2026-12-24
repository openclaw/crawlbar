import Foundation

public extension BuiltInCrawlApps {
    static let mailcrawl = CrawlAppManifest(
        id: Self.mailcrawlID,
        displayName: "MailCrawl",
        description: "Local mail archive with read-only Gmail access",
        binary: .init(name: "mailcrawl"),
        branding: .init(symbolName: "envelope", accentColor: "#2678CD"),
        paths: .init(),
        commands: [
            "status": ["crawlbar", "status", "--account", "{config:account}", "--json"],
            "doctor": ["crawlbar", "doctor", "--account", "{config:account}", "--json"],
        ],
        capabilities: [.status, .doctor],
        statusRequiresSecrets: false,
        privacy: .init(containsPrivateMessages: true, exportsSecrets: false, localOnlyScopes: ["mail archive"]),
        configOptions: [
            .init(id: "account", label: "MailCrawl account", help: "Account alias of the local MailCrawl archive.", placeholder: "personal"),
        ])
}
