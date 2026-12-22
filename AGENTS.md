---
written_by: ai
---

# AGENTS.md

This file governs work in this repository.

## Read Order

For non-trivial CrawlBar work, start with:

1. `README.md`
2. `docs/control-protocol.md`
3. `docs/quality-rubric.md`
4. `docs/ui-rules.md`

## CrawlBar Boundary

CrawlBar is a native macOS menu/settings control plane for local source
crawlers. It discovers crawler manifests, maps crawler status/actions to UI and
CLI controls, runs configured crawler commands, and stores local CrawlBar
configuration.

CrawlBar should stay on the crawler control boundary. Source crawlers own source
archives, auth/session handling, parsing, search/open/evidence, raw schemas,
and source-specific privacy policy. Avoid adding higher-level synthesis,
cross-source interpretation, dashboards, or background daemon behavior unless a
maintainer explicitly accepts that product direction.

## Engineering Review

Use `docs/quality-rubric.md` for architecture, API, macOS behavior, proof,
privacy, and complexity review. Use `docs/ui-rules.md` for SwiftUI composition
and shared UI primitives.

For substantial refactors, gather a baseline before changing code:

```sh
Scripts/quality_baseline.sh
```

Treat the baseline as evidence, not as a score to game. A smaller file count,
LOC count, or type count is useful only when the change also reduces concepts,
API burden, settings clutter, or change amplification.

Review findings are most useful when they include:

```text
axis:
severity:
evidence:
recommended_fix:
proof_needed:
```

## Engineering Preferences

Prefer boring code with one obvious place for each responsibility.

- Keep new Swift files under roughly 400 LOC.
- Avoid grab-bag files with many unrelated top-level types.
- Keep `CrawlBarCore` free of AppKit and SwiftUI.
- Preserve shipped SwiftPM products and public APIs unless a maintainer accepts
  a breaking change.
- Keep AppKit escapes narrow and local to app/window/menu boundaries.
- Treat new settings, modes, scripts, feature flags, and adapters as design
  debt unless there is repeated evidence they are needed.
- Treat removal of user-visible functionality as a product decision, not a
  metrics cleanup.

## Proof

For changes touching app launch, packaging, menu behavior, settings behavior,
command execution, status mapping, or public contracts, include current proof.
Use the smallest useful subset:

```sh
swift build
swift run crawlbar-selftest
Scripts/quality_baseline.sh
Scripts/package_app.sh
codesign --verify --deep --strict --verbose=2 dist/CrawlBar.app
dist/CrawlBar.app/Contents/Helpers/crawlbar config validate
```

When UI behavior matters, prefer packaged-app proof plus an AX dump or
screenshot. Avoid claiming native macOS behavior that was only tested by
launching the raw SwiftPM executable.

## Privacy

Keep proof and docs to paths, counts, status, capabilities, and redacted command
output. Do not include raw messages, contacts, phone numbers, message bodies,
mail bodies, GPS coordinates, tokens, private endpoints, or account-specific
content unless a maintainer explicitly asks for it and the task requires it.

## Source comments

Write first-party source without explanatory comments. Use clear names and control
flow. Cover important invariants with tests.

When removing source comments, preserve legal notices, shebangs, required type
tags, compiler and tooling directives, and comments with a verified external
consumer. Preserve documentation, runtime strings, docstrings and fixtures.
Leave generated and vendored code intact. Remove trailing whitespace and redundant
blank lines left by the removed comments.

Keep the first-line Swift tools declaration in the package manifest. The manifest
also declares the `crawlbar-selftest` executable. [Package manifest](Package.swift)

## Shared Maintainer Skills

Before Crabbox work, read [shared skill installation](.agents/skills/AGENTS.md).
