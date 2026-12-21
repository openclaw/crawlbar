import Foundation

public struct CrawlNativeConfigStore: @unchecked Sendable {
    private let fileManager: FileManager
    private let cache: CrawlNativeConfigCache

    public init(fileManager: FileManager = .default, cache: CrawlNativeConfigCache = .shared) {
        self.fileManager = fileManager
        self.cache = cache
    }

    public func resolvedConfigValues(
        appConfig: CrawlBarAppConfig,
        manifest: CrawlAppManifest,
        includeSecrets: Bool = true)
        -> [String: String]
    {
        let path = self.configPath(appConfig: appConfig, manifest: manifest)
        let nativeValues = path.flatMap { self.cachedRead(path: $0, manifest: manifest) } ?? [:]
        let merged = nativeValues.merging(appConfig.configValues) { _, explicit in explicit }
        guard !includeSecrets else { return merged }
        let secretIDs = Set(manifest.configOptions.filter { $0.kind == .secret }.map(\.id))
        return merged.filter { !secretIDs.contains($0.key) }
    }

    public func write(
        appConfig: CrawlBarAppConfig,
        manifest: CrawlAppManifest,
        clearMissingSecretIDs: Set<String> = [])
        throws
    {
        try self.write(appConfig: appConfig, manifest: manifest, editing: nil, clearMissingSecretIDs: clearMissingSecretIDs)
    }

    package func write(
        appConfig: CrawlBarAppConfig,
        manifest: CrawlAppManifest,
        editing option: CrawlAppManifest.ConfigOption?,
        clearMissingSecretIDs: Set<String>)
        throws
    {
        let options = option.map { [$0] } ?? manifest.configOptions
        guard options.contains(where: { $0.configKey?.nilIfBlank != nil }),
              let path = self.configPath(appConfig: appConfig, manifest: manifest)
        else { return }
        try self.write(
            values: appConfig.configValues,
            options: options,
            explicitEdit: option != nil,
            path: path,
            clearMissingSecretIDs: clearMissingSecretIDs)
        self.cache.remove(path: PathExpander.expandHome(path), appID: manifest.id)
    }

    public func write(
        config: CrawlBarConfig,
        clearMissingSecretIDsByAppID: [CrawlAppID: Set<String>] = [:])
        throws
    {
        let manifests = Dictionary(uniqueKeysWithValues: CrawlManifestCatalog(fileManager: self.fileManager)
            .manifests(config: config)
            .map { ($0.id, $0) })
        for appConfig in config.apps {
            guard let manifest = manifests[appConfig.id] else { continue }
            try self.write(
                appConfig: appConfig,
                manifest: manifest,
                clearMissingSecretIDs: clearMissingSecretIDsByAppID[appConfig.id] ?? [])
        }
    }

    package func validateForEditing(
        appConfig: CrawlBarAppConfig,
        manifest: CrawlAppManifest,
        option: CrawlAppManifest.ConfigOption)
        throws
    {
        try option.validateNumber(appConfig.configValues[option.id])
        guard let path = self.configPath(appConfig: appConfig, manifest: manifest) else { return }
        _ = try self.read(path: path, manifest: manifest)
    }

    public func read(path: String, manifest: CrawlAppManifest) throws -> [String: String] {
        guard self.fileManager.fileExists(atPath: path) else { return [:] }
        return try self.readValues(path: path, manifest: manifest)
    }

    private func readValues(path: String, manifest: CrawlAppManifest, requiredScalars: Set<String> = []) throws -> [String: String] {
        var optionIDsByConfigKey: [[String]: String] = [:]
        for option in manifest.configOptions {
            guard let key = option.configKey?.nilIfBlank else { continue }
            let path = Self.keyPathComponents(key)
            if optionIDsByConfigKey[path] == nil { optionIDsByConfigKey[path] = option.id }
        }
        let source = try String(contentsOfFile: path, encoding: .utf8)
        return try Self.readValues(in: Self.statements(in: source), optionIDsByConfigKey: optionIDsByConfigKey, requiredScalars: requiredScalars)
    }

    static func readValues(
        in statements: [Substring],
        optionIDsByConfigKey: [[String]: String],
        requiredScalars: Set<String>)
        throws -> [String: String]
    {
        let arrayPaths = Self.arrayTablePaths(in: statements)
        var values: [String: String] = [:]
        var pending = try Self.assignments(in: statements)
        while let assignment = pending.popLast() {
            // Read-only checks can inspect inline members. Editable settings must
            // exclude them because scalar writes cannot clear an inline member.
            if assignment.rawValue.hasPrefix("{"),
               optionIDsByConfigKey.contains(where: { path, id in
                   requiredScalars.contains(id) && path.count > assignment.path.count && path.starts(with: assignment.path)
               })
            {
                let entries = try Self.statements(in: String(assignment.rawValue.dropFirst()), insideTable: true)
                pending.append(contentsOf: try Self.assignments(in: entries, under: assignment.path))
            }
            guard let optionID = optionIDsByConfigKey[assignment.path],
                  !arrayPaths.contains(where: { assignment.path.starts(with: $0) })
            else { continue }
            if assignment.isCollection || Self.isMultiline(assignment.source) {
                if requiredScalars.contains(optionID) { throw CocoaError(.fileReadCorruptFile) }
                continue
            }
            values[optionID] = Self.decodeTomlScalar(assignment.rawValue)
        }
        return values
    }

    func publicationValues(path: String, manifest: CrawlAppManifest, optionIDs: Set<String>) throws -> [String: String] {
        try self.readValues(path: path, manifest: manifest, requiredScalars: optionIDs).filter { optionIDs.contains($0.key) }
    }

    private func cachedRead(path: String, manifest: CrawlAppManifest) -> [String: String] {
        let expandedPath = PathExpander.expandHome(path)
        guard self.fileManager.fileExists(atPath: expandedPath) else { return [:] }
        let modificationDate = (try? URL(fileURLWithPath: expandedPath).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let manifestSignature = Self.configOptionSignature(for: manifest)
        if let cached = self.cache.values(
            path: expandedPath,
            appID: manifest.id,
            manifestSignature: manifestSignature,
            modificationDate: modificationDate)
        {
            return cached
        }
        let values = (try? self.read(path: expandedPath, manifest: manifest)) ?? [:]
        self.cache.set(
            values,
            path: expandedPath,
            appID: manifest.id,
            manifestSignature: manifestSignature,
            modificationDate: modificationDate)
        return values
    }

    private static func configOptionSignature(for manifest: CrawlAppManifest) -> String {
        manifest.configOptions
            .compactMap { option in
                option.configKey?.nilIfBlank.map { "\(option.id)=\($0)" }
            }
            .joined(separator: "\u{0}")
    }

    private func write(
        values: [String: String],
        options: [CrawlAppManifest.ConfigOption],
        explicitEdit: Bool,
        path: String,
        clearMissingSecretIDs: Set<String>)
        throws
    {
        let url = URL(fileURLWithPath: PathExpander.expandHome(path))
        let hasWritableValues = options.contains { option in
            guard option.configKey?.nilIfBlank != nil else { return false }
            return option.persistedValue(values[option.id]) != nil
        }
        guard self.fileManager.fileExists(atPath: url.path) || hasWritableValues else { return }
        let directory = url.deletingLastPathComponent()
        if !self.fileManager.fileExists(atPath: directory.path) {
            try self.fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let source = self.fileManager.fileExists(atPath: url.path)
            ? try String(contentsOf: url, encoding: .utf8) : ""
        var edited = source
        let arrayPaths = try Self.arrayTablePaths(in: Self.statements(in: source))
        for option in options {
            guard let key = option.configKey?.nilIfBlank,
                  !Self.isArrayValue(key, arrayPaths: arrayPaths)
            else { continue }
            try option.validateNumber(values[option.id])
            let value = option.persistedValue(values[option.id])
            let clearing = clearMissingSecretIDs.contains(option.id)
            if value == nil, option.kind == .secret, !clearing { continue }
            let encoded = value.map { Self.encodeTomlScalar($0, kind: option.kind) }
            try Self.update(key, value: encoded, explicitEdit: explicitEdit || clearing, in: &edited)
        }
        if edited != source {
            try edited.write(to: url, atomically: true, encoding: .utf8)
        }
        try self.fileManager.setAttributes([.posixPermissions: NSNumber(value: Int16(0o600))], ofItemAtPath: url.path)
    }

    func configPath(appConfig: CrawlBarAppConfig, manifest: CrawlAppManifest) -> String? {
        (appConfig.configPath?.nilIfBlank ?? manifest.paths.defaultConfig?.nilIfBlank)
            .map { PathExpander.expandHome($0) }
    }

    private static func update(_ configKey: String, value: String?, explicitEdit: Bool, in source: inout String) throws {
        let statements = try Self.statements(in: source)
        let path = Self.keyPathComponents(configKey)
        let assignments = try Self.assignments(in: statements)
        if let assignment = assignments.first(where: { $0.path == path }) {
            let line = assignment.source
            guard !assignment.isCollection else { return }
            if !explicitEdit, Self.isMultiline(line) { return }
            var end = line.endIndex
            if value == nil, end != source.endIndex { end = source.index(after: end) }
            let replacement = value.map { "\(assignment.key) = \($0)" } ?? ""
            source.replaceSubrange(line.startIndex..<end, with: replacement)
            return
        }

        guard let value else { return }
        // A scalar cannot redefine a table or extend an existing value.
        if assignments.contains(where: { path.starts(with: $0.path) || $0.path.starts(with: path) }) { return }
        for header in statements.compactMap(Self.tableHeader) {
            if Self.keyPathComponents(header.name).starts(with: path) { return }
        }
        let tokens = Self.keyPathTokens(configKey)
        let parent = path.dropLast()
        let sibling = assignments.first { $0.sectionDepth < parent.count && $0.path.starts(with: parent) }
        let depth = sibling?.sectionDepth ?? parent.count
        let section = tokens.prefix(depth).joined(separator: ".")
        let key = tokens.dropFirst(depth).joined(separator: ".")
        let replacement = "\(key) = \(value)"
        let range = Self.sectionRange(section, in: statements)
        let newline = source.first(where: { $0 == "\n" || $0 == "\r\n" }).map(String.init) ?? "\n"
        if let range, range.upperBound < statements.count {
            source.insert(contentsOf: replacement + newline, at: statements[range.upperBound].startIndex)
            return
        }
        if let last = source.last, last != "\n", last != "\r\n" { source += newline }
        if range == nil, !section.isEmpty {
            if statements.last?.trimmingCharacters(in: .whitespaces).isEmpty == false { source += newline }
            source += "[\(section)]" + newline
        }
        source += replacement + newline
    }

    private static func sectionRange(_ section: String, in lines: [Substring]) -> Range<Int>? {
        if section.isEmpty {
            let end = lines.firstIndex { Self.tableHeader($0) != nil } ?? lines.count
            return 0..<end
        }

        var start: Int?
        for index in lines.indices {
            guard let header = Self.tableHeader(lines[index]) else { continue }
            if !header.isArray, Self.keyPathComponents(header.name) == Self.keyPathComponents(section) {
                start = index + 1
                continue
            }
            if let start {
                return start..<index
            }
        }
        guard let start else { return nil }
        return start..<lines.count
    }

    static func tableHeader(_ line: Substring) -> (name: String, isArray: Bool)? {
        let text = line.trimmingCharacters(in: .whitespaces)
        guard text.hasPrefix("[") else { return nil }
        let isArray = text.hasPrefix("[[")
        let start = text.index(text.startIndex, offsetBy: isArray ? 2 : 1)
        var quote: Character?
        var escaped = false
        for index in text[start...].indices {
            let character = text[index]
            if let currentQuote = quote {
                if escaped {
                    escaped = false
                } else if currentQuote == "\"", character == "\\" {
                    escaped = true
                } else if character == currentQuote {
                    quote = nil
                }
                continue
            }
            if character == "\"" || character == "'" {
                quote = character
                continue
            }
            guard character == "]" else { continue }
            var end = text.index(after: index)
            if isArray {
                guard end < text.endIndex, text[end] == "]" else { return nil }
                end = text.index(after: end)
            }
            let suffix = text[end...].trimmingCharacters(in: .whitespaces)
            guard suffix.isEmpty || suffix.unicodeScalars.first == "#" else { return nil }
            return (String(text[start..<index]).trimmingCharacters(in: .whitespaces), isArray)
        }
        return nil
    }

    private static func arrayTablePaths(in lines: [Substring]) -> [[String]] {
        lines.compactMap { line in
            guard let header = Self.tableHeader(line), header.isArray else { return nil }
            return Self.keyPathComponents(header.name)
        }
    }

    private static func isArrayValue(_ key: String, arrayPaths: [[String]]) -> Bool {
        let components = Self.keyPathComponents(key)
        return arrayPaths.contains { components.starts(with: $0) }
    }

    private static func encodeTomlScalar(_ value: String, kind: CrawlAppManifest.ConfigOptionKind) -> String {
        if kind == .boolean {
            return ["1", "true", "yes", "on"].contains(value.lowercased()) ? "true" : "false"
        }
        if kind == .number {
            return value.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank ?? "0"
        }
        return "\"\(Self.encodeTomlBasicString(value))\""
    }

    private static func decodeTomlScalar(_ value: String) -> String {
        let scalars = Array(value.unicodeScalars)
        guard let delimiter = scalars.first, delimiter == "\"" || delimiter == "'" else {
            return String(value.unicodeScalars.prefix { $0 != "#" }).trimmingCharacters(in: .whitespaces)
        }
        // A triple-quoted literal can fit on one line. Only a closing delimiter
        // ends the value, so hashes and shorter quote runs remain part of it.
        let width = scalars.prefix(3).elementsEqual([delimiter, delimiter, delimiter]) ? 3 : 1
        var index = width
        while index < scalars.count {
            if delimiter == "\"", scalars[index] == "\\" {
                index += 2
                continue
            }
            guard scalars[index] == delimiter else {
                index += 1
                continue
            }
            let start = index
            repeat { index += 1 } while index < scalars.count && scalars[index] == delimiter
            guard index - start >= width else { continue }
            let body = String(String.UnicodeScalarView(scalars[width..<(index - width)]))
            return delimiter == "'" ? body : Self.decodeTomlBasicString("\"\(body)\"")
        }
        return value
    }
}

public final class CrawlNativeConfigCache: @unchecked Sendable {
    public static let shared = CrawlNativeConfigCache()

    private struct Entry {
        var modificationDate: Date?
        var values: [String: String]
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]

    public init() {}

    func values(path: String, appID: CrawlAppID, manifestSignature: String, modificationDate: Date?) -> [String: String]? {
        let key = self.key(path: path, appID: appID, manifestSignature: manifestSignature)
        return self.lock.withLock {
            guard let entry = self.entries[key], entry.modificationDate == modificationDate else {
                return nil
            }
            return entry.values
        }
    }

    func set(_ values: [String: String], path: String, appID: CrawlAppID, manifestSignature: String, modificationDate: Date?) {
        let key = self.key(path: path, appID: appID, manifestSignature: manifestSignature)
        self.lock.withLock {
            self.entries[key] = Entry(modificationDate: modificationDate, values: values)
        }
    }

    func remove(path: String, appID: CrawlAppID) {
        self.lock.withLock {
            self.entries = self.entries.filter { key, _ in
                !key.hasPrefix("\(appID.rawValue)\u{0}\(path)\u{0}")
            }
        }
    }

    private func key(path: String, appID: CrawlAppID, manifestSignature: String) -> String {
        "\(appID.rawValue)\u{0}\(path)\u{0}\(manifestSignature)"
    }
}
