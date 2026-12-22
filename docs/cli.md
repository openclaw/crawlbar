# CrawlBar CLI reference

The packaged app installs its helper as `crawlbar`. In a source checkout, use `swift run crawlbarctl` in place of `crawlbar`; the different SwiftPM name avoids a collision with the `CrawlBar` app binary on case-insensitive macOS filesystems.

Run `crawlbar --version` to print the version. Use `--help` or `-h` on any command before the `--` separator to print the command list without running it.

Supply nonblank values for `--app`, `--key` and `--binary`. Omit `--app` to select all crawlers for metadata, status or queries. Omit `--key` to list all settings for one app. Blank queries and unknown long options are errors. Pass crawler-specific query arguments after `--` to forward them literally.

## Discovery and status

```text
crawlbar apps [--json]
crawlbar metadata [--app <id>] [--json] [--diagnostics]
crawlbar status [--app <id|all>] [--json]
crawlbar logs [--json]
```

`apps` reports every discovered manifest and whether its executable is available. `metadata` prints the normalized manifest contract. `status` runs the read-only status command exposed by one crawler or all crawlers. `logs` lists recent redacted action-log paths.

Built-in manifests use these IDs and executable names:

| Source | CrawlBar ID | Executable |
|---|---|---|
| GitHub | `gitcrawl` | `gitcrawl` |
| Slack | `slacrawl` | `slacrawl` |
| Discord | `discrawl` | `discrawl` |
| Telegram | `telecrawl` | `telecrawl` |
| iMessage | `imsgcrawl` | `imsgcrawl` |
| Apple Photos | `photoscrawl` | `photoscrawl` |
| WeChat | `weicrawl` | `weicrawl` |
| Notion | `notcrawl` | `notcrawl` |
| Google | `gogcli` | `gog` |
| WhatsApp | `wacli` | `wacli` |
| X | `birdclaw` | `bird` |
| Granola | `graincrawl` | `graincrawl` |

## Crawler operations

```text
crawlbar doctor --app <id> [--json]
crawlbar refresh --app <id> [--json]
crawlbar query --app <id|all> [--json] -- <text-or-sql>
crawlbar action <action-id> --app <id> [--json]
crawlbar install --app <id> [--json]
crawlbar backup --app <id> [--json]
crawlbar folder --app <id> [--json]
```

Available actions come from each crawler manifest. `query` passes every argument after `--` to the crawler without shell expansion. `backup` creates SQLite snapshots of the crawler's reported local archive and cache databases in CrawlBar's backup location. `folder` prints the primary database's parent directory.

Backups use unique private directories and preserve completed snapshots when a later backup fails. Treat returned backup paths as opaque; directory names may include encoded crawler IDs and a random suffix.

Examples:

```sh
crawlbar status --app all --json
crawlbar query --app slacrawl -- 'select count(*) from messages;'
crawlbar action cloud-publish --app discrawl --json
```

Commands that contact a source, mutate an archive, publish data, or use SSH require the corresponding crawler's configuration and credentials.

## Configuration

```text
crawlbar config path
crawlbar config validate
crawlbar config init
crawlbar config get --app <id> [--key <id>] [--json] [--reveal]
crawlbar config set --app <id> --key <id> --value <value> [--json]
```

The main configuration file is `~/.crawlbar/config.json`. External manifests live under `~/.crawlbar/apps`, and redacted action logs live under `~/.crawlbar/logs`.

`config set` creates a saved entry for a newly discovered crawler and edits only the specified native key. Flags that take values reject a missing value or a following flag. Use `--value=--literal` (or the corresponding `--app=`, `--key=`, or `--binary=` form) when a value begins with `--`. For a declared string setting, `--value '   '` saves the spaces. Use `--value ''` to clear the setting. Numeric options mapped to native configuration require a valid TOML number.

Gitcrawl queries infer the repository from the top-level `db_path` or its adjacent status report. A portable store can supply `[portable_store].db_path` when the top-level key is absent. CrawlBar ignores unrelated tables, inline comments and examples inside multiline strings.

Queries and actions resolve execution credentials separately from displayed installation metadata and redact those credentials from command output. Secret configuration values are hidden by default. Use `--reveal` only in a private terminal when the raw value is explicitly required.

## Development binary overrides

Register a locally built crawler without replacing a Homebrew or system binary:

```text
crawlbar dev register --app <id> --binary <path> [--json]
crawlbar dev unregister --app <id> [--json]
crawlbar dev list [--json]
```

Registration enables the crawler and records the explicit binary path in CrawlBar's configuration. Unregistering removes that override but leaves the crawler's other settings intact.

## JSON output

Commands with `--json` emit machine-readable output and keep diagnostics on standard error. CrawlBar redacts known secret values from crawler command output before returning or persisting it.
