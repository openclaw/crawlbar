# Changelog

## Unreleased

## 0.8.0 - 2026-12-22

**Highlights:** Open CLI help without triggering a refresh or install, check the installed version with `--version`, and open Notifdex from CrawlBar with the updated example manifest.

- Show CLI help without executing a command, report the version with `--version`, and reject blank targets, blank queries and unknown long options.
- Identify the native Notifdex app in the example manifest so CrawlBar can show its icon and offer Open Native App when installed. Thanks @qzyu999 (#69).
- CI: wait seven days before Dependabot proposes routine GitHub Actions updates.

## 0.7.0 - 2026-12-21

**Highlights:** See Notifdex archive counts and capture freshness, keep spaces in crawler settings, and prevent automatic publishing to a changed destination.

- Show counts and capture freshness for Notifdex with the optional read-only example manifest. Thanks @qzyu999 (#60).
- Verify the selected native destination before refresh and again before automatic publication. A changed destination requires a fresh sync.
- Preserve spaces in Settings and CLI string values, keep native TOML line endings intact, and reject invalid numeric edits or incomplete assignments.
- Keep Gitcrawl queries on the configured repository when TOML contains CRLF line endings, inline comments, or multiline examples.
- Development: use the small AWS Crabbox class and automatic root disk sizing for routine checks.

## 0.6.1 - 2026-12-05

**Highlights:** Preserve native crawler settings faithfully and keep action-log history bounded, with macOS 14 compatibility verified for every release architecture.

- Preserve native TOML literal strings, inline-commented scalars, whitespace, and escaped control characters when saving crawler settings. Thanks @SebTardif.
- Keep the newest 200 action logs when saving or listing history, preserving non-log files, directories, and symlinks. Thanks @SebTardif.
- Move CI and release verification to Xcode 27 while retaining macOS 14 support; add a read-only release rehearsal for Apple Silicon and Intel builds.
- Verify the macOS 14 deployment target in every app and CLI architecture before publishing signed release archives.
- Use the shared Crabbox skill for maintainer proof instead of a vendored workflow copy; document installation and preserve repository approval rules.

## 0.6.0 - 2026-09-22

**Highlights:** Smaller downloads for Apple Silicon and Intel Macs, plus safer crawler timestamps and native configuration edits.

- Ignore non-finite and out-of-range crawler timestamps so malformed status output cannot crash the app or CLI.
- Preserve unrelated TOML array-table values when reading, setting, or clearing native crawler configuration, including table headers with comments.
- Add optional arm64 and x86_64 macOS release archives while keeping the universal archive and its filename.
- Generate architecture-specific Homebrew formulas from verified release archives, preserving signature checks and universal downloads for older releases.
- Exclude generated iconset intermediates from macOS app packages while retaining the compiled app icon and crawler icons.

## 0.5.0 - 2026-09-13

**Highlights:** Safer archive backups (collision-proof directories) and stricter CLI option parsing; both change on-disk paths and `--option=value` syntax.

- Preserve repeated and case-colliding archive backups, keep crawler IDs inside the backup root, and remove incomplete snapshots in private directories.
- Compatibility: new backup directories add a random suffix and encode unusual crawler IDs to prevent collisions and path traversal; use the returned `directory` and `files` paths instead of constructing timestamp paths.
- Pass native credentials to CLI queries, configure newly discovered crawlers without prior registration, and reject missing option values before running commands.
- Compatibility: values starting with `--` now use `--option=value` syntax, preventing a missing value from consuming the next flag and changing configuration unintentionally.
- Keep app packaging and CLI installation working with newer SwiftPM output layouts, and verify both Swift 6.1 and current stable Xcode builds in CI.

## 0.4.2 - 2026-09-11

**Highlights:** More reliable publishing consent checks, safer archive backups, and bounded waits for stalled crawler commands.

### Fixes

- Honor revoked sharing consent before scheduled publication and retries, even when external config edits preserve the file timestamp; stop on missing or malformed config without recreating it. Thanks @vincentkoc.
- Recheck both sharing consent settings and main/native configuration before automatic publication, including changes hidden by saved Settings values; unchanged native-only settings still permit publishing. Thanks @vincentkoc.
- Validate the native configuration selected by the command environment before automatic publication, refusing empty selectors or unreadable config while preserving manually invoked commands. Thanks @vincentkoc.
- Coordinate manual and scheduled mutations per crawler, respect retry intervals after failures, retry publication without repeating successful sync, and discard superseded status updates. Thanks @vincentkoc.
- Keep crawler credentials out of UI/CLI installation state and redact echoed credentials before displaying command output or saving action logs. Thanks @vincentkoc.
- Keep iMessage backups limited to archive databases, excluding the Messages source database. Thanks @vincentkoc.
- Bound crawler-command and Homebrew-install timeout teardown when process termination fails, and limit SQLite backup waits to 600 seconds so stalled actions return. Thanks @SebTardif.
- Keep status-check timestamps separate from import/sync freshness, retain legacy data `updated_at` as a fallback, and recognize missing external archives as requiring setup. Thanks @vincentkoc.
- Preserve recursive configuration substitution while bounding cycles and expansion. Thanks @vincentkoc.

## v0.4.1 - 2026-07-09

### Changes

- Distribute notarized universal macOS builds signed by the OpenClaw Foundation, including Homebrew installs, so the app identity persists across upgrades.

### Fixes

- Accept current `crawlkit/control` manifests when optional descriptions or branding metadata are omitted.

## v0.4.0 - 2026-06-19

### Changes

- Add iMessage as a built-in crawler with status, refresh, search, privacy metadata, and native Messages branding.
- Add Apple Photos as a coming-soon built-in crawler with read-only status, initialization, search, and platform-native storage paths.
- Add development binary registration commands for testing local crawler builds in CrawlBar.

### Fixes

- Install OpenClaw crawler apps from the current Homebrew tap instead of legacy formulas that lag released versions.

## v0.3.0 - 2026-06-09

### Changes

- Redesign the menu bar UI with RepoBar-style native rich menu rows, branded crawler icons, status summaries, and tabbed settings.
- Replace crawler detail tabs in Settings with one native scrolling detail page grouped into status, data, sync, and configuration sections.
- Improve app responsiveness by caching repeated config, manifest, binary lookup, native app, formatter, and icon work while reducing status refresh task overhead.
- Open Settings immediately by moving manifest, binary, config, and recent-log loading off the main actor.
- Use native switch-style controls for crawler boolean settings.
- Replace the generated app icon with a richer image-generated CrawlBar icon and use it for both runtime and packaged app icons.
- Enable Google (`gog`) and WhatsApp (`wacli`) crawler entries with real status, doctor, search, and install wiring.
- Fix Settings sidebar clicks so selecting crawler rows reliably updates the detail pane, and show the active sidebar selection clearly.
- Normalize crawler command environments with `HOME` so launchd-started menu bar status matches terminal status for tools like `gog`.
- Add Telecrawl as a built-in Telegram crawler with status, import, doctor, search, privacy, install metadata, and branded menu icon support.
- Add Weicrawl as a built-in Weixin/WeChat crawler with status, desktop snapshot import, unlock status, search, export, privacy, install metadata, and native WeChat icon support.
- Make menu and settings opening faster by caching rendered crawler icons, coalescing status menu rebuilds, and avoiding synchronous refresh work during settings presentation.
- Add CrawlBar support for Cloudflare remote crawler archives, including built-in `remote status`, `remote archives`, and compressed SQLite `cloud publish` actions for `gitcrawl` and `discrawl`.
- Surface Cloudflare D1/R2 archive status, remote archive metadata, and gzip chunked SQLite bundle details in normalized status JSON and the settings UI.
- Bundle real macOS app icons for GitHub Desktop, Slack, Discord, Notion, WhatsApp, and Granola crawler rows.
- Guard source and packaged brand icon assets in CI so crawler logos cannot regress silently. Thanks @vincentkoc.

## v0.2.2 - 2026-05-22

### Fixes

- Fix crawler discovery from the macOS app by normalizing PATH with common Homebrew, MacPorts, and user-local CLI locations before resolving or running crawler commands. Thanks @mbelinky.

## v0.2.1 - 2026-05-22

### Fixes

- Fix packaged app icon loading by resolving the SwiftPM resource bundle from installed app locations and failing packaging when the bundle is missing or empty. Thanks @mbelinky.

## v0.2.0 - 2026-05-20

### Changes

- Add the native CrawlBar menu bar app for local-first crawler status, refreshes, logs, settings, and packaged CLI access.
- Add built-in crawler manifests for GitHub, Slack, Discord, Notion, and Granola, with coming-soon entries for Google, WhatsApp, and X.
- Add branded crawler icons, including bundled Google, X, and Granola assets for offline app/package rendering.
- Add crawler detail tabs for Overview, Data, Sync, and Settings, with refresh, archive, binary, snapshot, and config state shown where relevant.
- Add local app packaging through `Scripts/package_app.sh`, including the `CrawlBar.app` bundle and embedded `crawlbar` helper.
- Add Homebrew source-build support for installing the app bundle and CLI together.

### Fixes

- Avoid macOS Keychain prompts during read-only status paths.
- Preserve native crawler secret semantics while still allowing CrawlBar-managed secrets to be cleared explicitly.
- Keep all-app query behavior searchable and route SQL/text queries to the right crawler capability.
- Surface crawler action failures instead of hiding them behind stale successful state.
- Normalize GitHub authentication failures as credential problems instead of raw request errors.
- Preserve useful current crawler data when refreshes fail.
- Hide successful exit-0 stdout noise in the latest-run summary.
- Remove window-level tooltips from the main app while keeping menu bar affordances usable.
- Hide empty snapshot remote details and avoid duplicating Data summaries in Overview.
- Show remote crawler stores for GitHub-backed archives.
- Write numeric crawler config values as numbers, fixing Graincrawl desktop-cache recovery after cache-version failures.

### Maintenance

- Add SwiftPM CI covering build, selftest, CLI smoke, app packaging, and packaged CLI smoke.
- Add a selftest suite for config normalization, metadata mapping, crawler failure semantics, query routing, and settings behavior.
- Add the control protocol documentation and example manifest for future crawler integrations.

## v0.1.0

- Initial local CrawlBar prototype.
