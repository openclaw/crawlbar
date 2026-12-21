import CrawlBarCore
import Foundation

enum CLIOutput {
    static func writeJSON<T: Encodable>(_ value: T) throws {
        let data = try CrawlCoding.makeJSONEncoder().encode(value)
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write(Data("\n".utf8))
    }

    static func writeAction(_ result: CrawlCommandResult, json: Bool, fallback: String? = nil) throws {
        do {
            _ = try CrawlActionLogStore().save(result)
        } catch {
            CrawlBarLog.actions.error("Could not save action log: \(error.localizedDescription, privacy: .private)")
        }
        if json {
            try Self.writeJSON(result)
        } else {
            Self.printResult(result, fallback: fallback)
        }
        if !result.succeeded { Foundation.exit(result.exitCode) }
    }

    static func printResult(_ result: CrawlCommandResult, fallback: String? = nil) {
        print(result.stdout.nilIfBlank ?? result.stderr.nilIfBlank ?? fallback ?? "exit \(result.exitCode)")
    }

    static func writeError(_ message: String) {
        FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    }
}
