#!/usr/bin/env python3
"""Exercise crawler CLI contracts with a synthetic home and no saved credentials."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile


def check_mailcrawl(binary, expect):
    with tempfile.TemporaryDirectory(prefix="crawlbar-mailcrawl-test-") as temporary:
        home = Path(temporary)
        manifests = home / "manifests"
        manifests.mkdir()
        config_path = home / ".crawlbar/config.json"
        config_path.parent.mkdir()
        fake = home / "mailcrawl"
        calls = home / "calls"
        fake.write_text(
            "#!/bin/sh\n"
            "printf '%s\\n' \"$*\" >> \"${0%/*}/calls\"\n"
            'if [ "$3" != "--account=sample" ]; then exit 2; fi\n'
            "echo '{\"schema_version\":\"crawlkit.control.v1\",\"app_id\":\"mailcrawl\","
            "\"state\":\"current\",\"summary\":\"5 messages\","
            "\"counts\":[{\"id\":\"messages\",\"label\":\"Messages\",\"value\":5}]}'\n"
        )
        fake.chmod(0o755)
        config = {"version": 3, "manifest_directories": [str(manifests)], "apps": [
            {"id": "mailcrawl", "binary_path": str(fake)},
        ]}
        config_path.write_text(json.dumps(config))
        environment = {"PATH": "/usr/bin:/bin", "HOME": str(home), "CFFIXED_USER_HOME": str(home)}

        def run(*arguments):
            return subprocess.run([binary, *arguments], env=environment, capture_output=True, text=True, timeout=15)

        if run("config", "path").stdout.strip() != str(config_path):
            raise RuntimeError("CLI did not select the isolated configuration")
        apps = json.loads(run("apps", "--json").stdout)
        row = next(app for app in apps if app["id"] == "mailcrawl")
        expect(row["built_in"] and row["available"], "MailCrawl is discovered as a built-in")
        metadata = json.loads(run("metadata", "--app", "mailcrawl", "--json").stdout)[0]
        expect(set(metadata["capabilities"]) == {"status", "doctor"}, "default capabilities are read-only")
        expect(metadata["privacy"]["contains_private_messages"] and not metadata["privacy"]["exports_secrets"],
               "MailCrawl privacy metadata identifies private messages")
        before_status = config_path.read_bytes()
        unset = json.loads(run("status", "--app", "mailcrawl", "--json").stdout)[0]
        expect(unset["state"] == "needs_config" and "MailCrawl account" in unset["summary"],
               "an unset account points to the account field in Settings")
        expect(not calls.exists(), "an unset account does not start MailCrawl")
        expect(config_path.read_bytes() == before_status, "status does not change CrawlBar settings")
        updated = run("config", "set", "--app", "mailcrawl", "--key", "account", "--value", "sample")
        expect(updated.returncode == 0, "MailCrawl account can be selected in settings")
        status = run("status", "--app", "mailcrawl", "--json")
        expect(status.returncode == 0 and any(count["value"] == 5 for count in json.loads(status.stdout)[0]["counts"]),
               "selected account shows local message counts")
        doctor = run("doctor", "--app", "mailcrawl", "--json")
        expect(doctor.returncode == 0 and json.loads(doctor.stdout)["exitCode"] == 0,
               "doctor accepts the selected account")
        expect(calls.read_text().splitlines()[-2:] == [
            "crawlbar status --account=sample --json", "crawlbar doctor --account=sample --json"],
            "status and doctor forward the selected account")
        (manifests / "mailcrawl.json").write_text(json.dumps(metadata))
        overridden = json.loads(run("apps", "--json").stdout)
        expect(next(app for app in overridden if app["id"] == "mailcrawl")["built_in"] is False,
               "an identical external override is still external")
        metadata["display_name"] = "Customized mail"
        (manifests / "mailcrawl.json").write_text(json.dumps(metadata))
        customized = json.loads(run("metadata", "--app", "mailcrawl", "--json").stdout)
        expect(customized[0]["display_name"] == "Customized mail", "external manifests override the built-in")
        (manifests / "mailcrawl.json").unlink()
        restored = json.loads(run("apps", "--json").stdout)
        expect(next(app for app in restored if app["id"] == "mailcrawl")["built_in"] is True,
               "removing the override restores the built-in")
        metadata["id"] = "fixture-profile"
        metadata["binary"]["name"] = str(fake)
        metadata["commands"]["status"] = ["crawlbar", "status", "--account={config:profile}", "--json"]
        metadata["config_options"] = []
        (manifests / "fixture-profile.json").write_text(json.dumps(metadata))
        before_calls = calls.read_bytes()
        profile_status = json.loads(run("status", "--app", "fixture-profile", "--json").stdout)[0]
        expect(profile_status["state"] == "needs_config" and
               profile_status["summary"] == "Set profile using crawlbar config set",
               "undeclared configuration points to the CLI")
        expect(calls.read_bytes() == before_calls, "missing external configuration does not start the crawler")
        expect(run("config", "set", "--app", "fixture-profile", "--key", "profile", "--value", "sample").returncode == 0,
               "the CLI accepts the undeclared configuration")
        configured = json.loads(run("status", "--app", "fixture-profile", "--json").stdout)[0]
        expect(any(count["value"] == 5 for count in configured["counts"]),
               "the configured external crawler returns its counts")
        metadata["id"] = "fixture-remote"
        metadata["execution"] = {"kind": "ssh"}
        metadata["commands"]["status"] = ["status", "--json"]
        (manifests / "fixture-remote.json").write_text(json.dumps(metadata))
        remote = json.loads(run("status", "--app", "fixture-remote", "--json").stdout)[0]
        expect(remote["state"] == "needs_config" and "remote_target" in remote["summary"]
               and "crawlbar config set" in remote["summary"], "an undeclared SSH target points to the CLI")


def main():
    binary = str(Path(sys.argv[1]).resolve())
    failures = []

    def expect(condition, message):
        if not condition:
            failures.append(message)

    with tempfile.TemporaryDirectory(prefix="crawlbar-cli-test-") as temporary:
        home = Path(temporary)
        manifests = home / "manifests"
        manifests.mkdir()
        config_path = home / ".crawlbar/config.json"
        config_path.parent.mkdir()
        native = home / "fixture.toml"
        credential = "opaque-fixture-value"
        native.write_text('[auth]\ncredential = "' + credential + '"\n[settings]\nlabel = "original"\n')
        status_path = home / "status.json"
        status_path.write_text(json.dumps({"state": "current", "summary": "Fixture ready"}))
        crawler = home / "fixturecrawl"
        crawler.write_text(
            '#!/bin/sh\n'
            'if [ "$1" = fail ]; then echo "fixture failed" >&2; exit 7; fi\n'
            'if [ "$1" = status ]; then\n'
            '  cat "${0%/*}/status.json"\n'
            '  exit 0\n'
            'fi\n'
            'if [ "$1" = query ] && [ "$2" != needle ] && [ "$2" != --help ]; then exit 42; fi\n'
            'if [ "$FIXTURE_CREDENTIAL" != "opaque-fixture-value" ]; then\n'
            '  echo "fixture credential missing" >&2\n'
            '  exit 41\n'
            'fi\n'
            'printf \'%s\\n\' "$FIXTURE_CREDENTIAL"\n'
        )
        crawler.chmod(0o755)
        manifest = {
            "id": "fixture", "display_name": "Fixture", "binary": {"name": str(crawler)},
            "paths": {"default_config": str(native)},
            "commands": {"status": ["status"], "doctor": ["doctor"], "query": ["query"], "fail": ["fail"]},
            "capabilities": ["status", "doctor", "search"],
            "config_options": [
                {"id": "credential", "kind": "secret", "env_var": "FIXTURE_CREDENTIAL", "config_key": "auth.credential"},
                {"id": "label", "config_key": "settings.label"},
                {"id": "note", "config_key": "settings.note"},
                {"id": "limit", "kind": "number", "config_key": "settings.limit"},
                {"id": "profile", "config_key": 'settings."profile=work"'},
            ],
        }
        (manifests / "fixture.json").write_text(json.dumps(manifest))
        config = {"version": 3, "manifest_directories": [str(manifests)], "apps": []}
        config_path.write_text(json.dumps(config))
        environment = {"PATH": "/usr/bin:/bin", "CFFIXED_USER_HOME": str(home)}

        def run(*arguments):
            return subprocess.run([binary, *arguments], env=environment, capture_output=True, text=True, timeout=15)

        # Refuse all writes unless Foundation is using the disposable home.
        if run("config", "path").stdout.strip() != str(config_path):
            raise RuntimeError("CLI did not select the isolated configuration")
        metadata = run("metadata", "--json")
        metadata.check_returncode()
        config["apps"] = [
            {"id": row["id"], "enabled": False, "show_in_menu_bar": False}
            for row in json.loads(metadata.stdout) if row["id"] != "fixture"
        ]
        config_path.write_text(json.dumps(config))

        version_file = Path(__file__).resolve().parents[1] / "version.env"
        version = next(line.split("=", 1)[1] for line in version_file.read_text().splitlines()
                       if line.startswith("CRAWLBAR_VERSION="))
        result = run("--version")
        expect(result.returncode == 0 and result.stdout.strip() == version and not result.stderr,
               "CLI version agrees with the package")
        help_text = run("--help").stdout
        for command in ("apps", "metadata", "status", "backup", "folder", "logs", "doctor", "refresh",
                        "install", "action", "query", "config", "config init", "config path", "config validate",
                        "config get", "config set", "dev", "dev list", "dev register", "dev unregister",
                        "doctor --app fixture", "action doctor --app fixture",
                        "config set --app fixture --key label --value changed"):
            result = run(*command.split(), "--help")
            expect(result.returncode == 0 and result.stdout == help_text and not result.stderr,
                   "help should exit without executing " + command)
        expect(json.loads(config_path.read_text()) == config and "changed" not in native.read_text(),
               "help leaves the config unchanged")
        for command, option in [
            ("metadata", "--app"), ("status", "--app"), ("query", "--app"),
            ("doctor", "--app"), ("refresh", "--app"), ("install", "--app"),
            ("backup", "--app"), ("folder", "--app"), ("action doctor", "--app"),
            ("config get", "--app"), ("config set --key label --value changed", "--app"),
            ("config get --app fixture", "--key"), ("config set --app fixture --value changed", "--key"),
            ("dev register --binary /bin/echo", "--app"), ("dev unregister", "--app"),
            ("dev register --app fixture", "--binary"),
        ]:
            for args in [(option,), (option, ""), (option, "  "), (option + "=",), (option + "=  ",)]:
                result = run(*command.split(), *args)
                expect(result.returncode != 0 and option in result.stderr and not result.stdout,
                       f"{command} rejects {args!r} before execution")
        for blank in ("", "  "):
            result = run("query", "--app", "fixture", "--", blank)
            expect(result.returncode != 0 and "query requires" in result.stderr, "blank query rejected")
            result = run("action", blank, "--app", "fixture")
            expect(result.returncode != 0 and "action requires" in result.stderr, "blank action rejected")
        result = run("status", "--ap", "fixture", "--json")
        expect(result.returncode != 0 and not result.stdout and "--ap" in result.stderr,
               "a misspelled scope flag must not run status for every crawler")
        result = run("query", "--app", "fixture", "--json", "--", "--help")
        expect(result.returncode == 0 and "REDACTED" in result.stdout, "query forwards help after the separator")

        for timestamp in ["NaN", "Infinity", "-Infinity", "1e100", "-1e100", 1e100, -1e100]:
            status_path.write_text(json.dumps({
                "last_sync_at": timestamp, "last_import_at": timestamp, "last_export_at": timestamp,
                "counts": {"items": 7},
                "databases": [{"id": "remote", "kind": "remote", "modified_at": timestamp}],
                "remote": {"endpoint": "https://example.invalid", "last_ingest_at": timestamp},
                "sqlite_object": {"uploaded_at": timestamp},
                "sqlite_bundle": {"generated_at": timestamp},
            }))
            result = run("status", "--app", "fixture", "--json")
            expect(result.returncode == 0, "invalid timestamps do not crash status: " + str(timestamp))
            if result.returncode == 0:
                status = json.loads(result.stdout)[0]
                expect("last_sync_at" not in status and "freshness" not in status,
                       "invalid timestamps are omitted: " + str(timestamp))
                expect("last_import_at" not in status and "last_export_at" not in status,
                       "invalid import and export timestamps are omitted")
                expect("modified_at" not in status["databases"][0]
                       and "last_ingest_at" not in status["remote"]
                       and "uploaded_at" not in status["sqlite_object"]
                       and "generated_at" not in status["sqlite_bundle"], "nested timestamps are validated")
                expect(status["counts"][0]["value"] == 7, "other status fields survive invalid timestamps")
        for timestamp in [1700000000, 1700000000000, "1700000000", "1700000000000", "2023-11-14T22:13:20Z"]:
            status_path.write_text(json.dumps({"last_sync_at": timestamp}))
            result = run("status", "--app", "fixture", "--json")
            expect(result.returncode == 0, "valid timestamps still produce status")
            if result.returncode == 0:
                status = json.loads(result.stdout)[0]
                expect(status.get("last_sync_at") == "2023-11-14T22:13:20Z", "supported timestamp formats are preserved")
                expect(status["freshness"]["age_seconds"] >= 0, "valid timestamps retain freshness")
        status_path.write_text(json.dumps({"state": "current", "summary": "Fixture ready"}))

        query = run("query", "--app", "fixture", "--json", "--", "needle")
        expect(query.returncode == 0, "query loads native execution credentials")
        expect(credential not in query.stdout + query.stderr, "query output redacts injected credentials")
        if query.returncode == 0:
            expect("[REDACTED]" in json.loads(query.stdout)[0]["stdout"], "query preserves redacted command output")
        doctor = run("doctor", "--app", "fixture", "--json")
        expect(doctor.returncode == 0 and credential not in doctor.stdout, "ordinary actions retain credential handling")

        failed = run("action", "fail", "--app", "fixture")
        expect(failed.returncode == 7 and failed.stdout == "fixture failed\n", "action uses stderr when stdout is empty")
        failure = run("action", "fail", "--app", "fixture", "--json")
        expect(failure.returncode == 7 and json.loads(failure.stdout)["exitCode"] == 7,
               "failed JSON actions print the result and return the child status")
        listed = json.loads(run("logs", "--json").stdout)
        expect(len(listed) == 3, "both failed actions and doctor write logs, queries do not")

        registered = run("dev", "register", "--app", "fixture", "--binary", "/usr/bin/true", "--json")
        expect(registered.returncode == 0 and json.loads(registered.stdout)["resolved_binary_path"] == "/usr/bin/true",
               "registration resolves the newly saved path")
        binaries = json.loads(run("dev", "list", "--json").stdout)
        expect(binaries == [json.loads(registered.stdout)], "registered binary appears in the developer list")
        removed = run("dev", "unregister", "--app", "fixture", "--json")
        expect(removed.returncode == 0 and json.loads(removed.stdout)["resolved_binary_path"] == str(crawler),
               "unregister restores the manifest binary")
        expect(json.loads(run("dev", "list", "--json").stdout) == [], "unregister removes the override")
        config_path.write_text(json.dumps(config))

        updated = run("config", "set", "--app", "fixture", "--key", "label", "--value", "changed")
        expect(updated.returncode == 0, "config set accepts discovered crawlers without a saved app row")
        value = run("config", "get", "--app", "fixture", "--key", "label", "--json")
        expect(value.returncode == 0 and json.loads(value.stdout)[0].get("value") == "changed", "custom crawler configuration round-trips")
        literal = run("config", "set", "--app=fixture", "--key=label", "--value=--json")
        expect(literal.returncode == 0, "attached option values preserve flag-like text")
        literal_value = run("config", "get", "--app", "fixture", "--key", "label", "--json")
        expect(literal_value.returncode == 0 and json.loads(literal_value.stdout)[0].get("value") == "--json",
               "flag-like configuration values round-trip")
        cleared = run("config", "set", "--app", "fixture", "--key", "label", "--value", "")
        expect(cleared.returncode == 0, "an explicitly empty value still clears configuration")
        empty = run("config", "get", "--app", "fixture", "--key", "label", "--json")
        expect(empty.returncode == 0 and json.loads(empty.stdout)[0].get("value") is None, "cleared values are removed")
        expect(credential in native.read_text(), "editing nonsecret values preserves native credentials")
        expect(credential not in config_path.read_text(), "native credentials stay out of main configuration")

        for eol, tail in [(b"\n", b"\n"), (b"\r\n", b"\r\n"), (b"\r\n", b"")]:
            config_path.write_text(json.dumps(config))
            prefix = b"[settings]" + eol
            suffix = b"[other]" + (tail or b"\n") + b'label = "unchanged"' + tail
            native.write_bytes(prefix + b'label = "original"' + eol + suffix)
            initial = run("config", "get", "--app", "fixture", "--key", "label", "--json")
            expect(initial.returncode == 0 and json.loads(initial.stdout)[0].get("value") == "original",
                   f"read native label with {eol!r} endings")
            for label in ("changed", "-h", " Sample Archive ", "   ", "", "restored", ""):
                saved = run("config", "set", "--app", "fixture", "--key", "label", "--value", label)
                setting = f'label = "{label}"'.encode() + eol if label else b""
                expect(saved.returncode == 0 and native.read_bytes() == prefix + setting + suffix,
                       f"editing {label!r} preserves unrelated tables with {eol!r} endings and {tail!r} tail")
                loaded = run("config", "get", "--app", "fixture", "--key", "label", "--json")
                expect(loaded.returncode == 0 and json.loads(loaded.stdout)[0].get("value") == (label or None),
                       f"string {label!r} round-trips with {eol!r} line endings")

        for eol in (b"\n", b"\r\n"):
            config_path.write_text(json.dumps(config))
            prefix = b"[settings]" + eol
            note = eol.join([b'note = """first', b"[other]", b'label = "inside"', b'last"""', b""])
            suffix = b'label = "old"' + eol + b"[other]" + eol
            for key, value, expected in [
                ("label", "new", note + b'label = "new"' + eol + b"[other]" + eol),
                ("note", "short", b'note = "short"' + eol + suffix),
                ("note", "", suffix),
            ]:
                native.write_bytes(prefix + note + suffix)
                result = run("config", "set", "--app", "fixture", "--key", key, "--value", value)
                expect(result.returncode == 0 and native.read_bytes() == prefix + expected,
                       f"multiline statement stays whole when setting {key} to {value!r} with {eol!r}")

        for original in [b"['settings']\r\n'label'", b'settings.label']:
            config_path.write_text(json.dumps(config))
            native.write_bytes(original + b' = "old"\r\n')
            edited = run("config", "set", "--app", "fixture", "--key", "label", "--value", "new")
            expect(edited.returncode == 0 and native.read_bytes() == original + b' = "new"\r\n',
                   "quoted and dotted assignments are updated in place")

        for collection in (b'["one # two", "three"]', b'{ label = "keep" }', b'[\r\n  "one",\r\n]\r\n'):
            config_path.write_text(json.dumps(config))
            original = b"[settings]\r\nnote = " + collection
            native.write_bytes(original)
            saved = run("config", "set", "--app", "fixture", "--key", "note", "--value", "changed")
            expect(saved.returncode == 0 and native.read_bytes() == original, "scalar overrides preserve native collections")

        for original in [b'settings = { label = "old" }\n', b'settings = ["keep"]\n', b'[settings.label]\nmode = "keep"\n']:
            config_path.write_text(json.dumps(config))
            native.write_bytes(original)
            saved = run("config", "set", "--app", "fixture", "--key", "label", "--value", "new")
            expect(saved.returncode == 0 and native.read_bytes() == original, "a scalar cannot redefine a table or collection")
            value = run("config", "get", "--app", "fixture", "--key", "label", "--json")
            expect(json.loads(value.stdout)[0]["value"] == "new", "the saved override is still readable")
            cleared = run("config", "set", "--app", "fixture", "--key", "label", "--value", "")
            value = run("config", "get", "--app", "fixture", "--key", "label", "--json")
            expect(cleared.returncode == 0 and native.read_bytes() == original and json.loads(value.stdout)[0].get("value") is None,
                   "clearing an override does not expose an inline member as an editable scalar")

        config_path.write_text(json.dumps(config))
        native.write_bytes(b'settings.mode = "old"\n')
        saved = run("config", "set", "--app", "fixture", "--key", "label", "--value", "new")
        expect(saved.returncode == 0 and native.read_bytes() == b'settings.mode = "old"\nsettings.label = "new"\n',
               "a sibling of a dotted key does not redefine the parent table")

        for opener, tail in [(b'"""', b""), (b"[", b""), (b"[", b"}"), (b"{", b"]")]:
            config_path.write_text(json.dumps(config))
            original = b"[settings]\r\nnote = " + opener + b'\r\n[other]\r\nlabel = "keep"\r\n' + tail
            native.write_bytes(original)
            for value in ("changed", ""):
                result = run("config", "set", "--app", "fixture", "--key", "note", "--value", value)
                expect(result.returncode != 0 and native.read_bytes() == original
                       and json.loads(config_path.read_text()) == config,
                       "incomplete or mismatched native assignments must not consume other settings or save an override")

        config_path.write_text(json.dumps(config))
        native.write_bytes(b'[settings]\n"profile=work" = "old"\n')
        result = run("config", "set", "--app", "fixture", "--key", "profile", "--value", "updated")
        expect(result.returncode == 0 and native.read_bytes() == b'[settings]\n"profile=work" = "updated"\n',
               "an equals sign inside a quoted key is not a delimiter")

        for empty in (b"", b" # incomplete"):
            config_path.write_text(json.dumps(config))
            original = b"[settings]\nlimit =" + empty + b"\n"
            native.write_bytes(original)
            result = run("config", "set", "--app", "fixture", "--key", "label", "--value", "new")
            expect(result.returncode != 0 and native.read_bytes() == original and json.loads(config_path.read_text()) == config,
                   "a missing right-hand side stops unrelated changes")

        for invalid in ("[", "123\n[other]", "01", "1_", "3.", "9223372036854775808", "-9223372036854775809",
                        "0x8000_0000_0000_0000", "0o1000000000000000000000", "0b1" + "0" * 63, "1e999"):
            config_path.write_text(json.dumps(config))
            original = b"[settings]\nlimit = 10\n"
            native.write_bytes(original)
            result = run("config", "set", "--app", "fixture", "--key", "limit", "--value", invalid)
            expect(result.returncode != 0 and native.read_bytes() == original and json.loads(config_path.read_text()) == config,
                   f"invalid numeric setting {invalid!r} does not modify either file")
        for valid in ("0", "-3", "1_200", "0x2a", "1.5e-3", "-9223372036854775808", "0x7fff_ffff_ffff_ffff"):
            result = run("config", "set", "--app", "fixture", "--key", "limit", "--value", valid)
            expect(result.returncode == 0 and native.read_bytes() == f"[settings]\nlimit = {valid}\n".encode(),
                   f"valid TOML number {valid!r} round-trips")

        for arguments in [
            ("status", "--app"),
            ("config", "get", "--app", "fixture", "--key"),
            ("dev", "register", "--app", "fixture", "--binary"),
            ("config", "set", "--app", "fixture", "--key", "label", "--value"),
        ]:
            for suffix in [(), ("--json",)]:
                result = run(*arguments, *suffix)
                expect(result.returncode != 0 and not result.stdout and "requires a value" in result.stderr,
                       "missing option values fail before command execution: " + arguments[-1] + str(suffix))

        persisted = json.loads(config_path.read_text())
        persisted["apps"].append({"id": "orphan", "config_values": {"label": "old"}})
        config_path.write_text(json.dumps(persisted))
        orphan = run("config", "set", "--app", "orphan", "--key", "label", "--value", "kept")
        expect(orphan.returncode == 0, "existing orphaned configuration remains editable")
        saved = json.loads(config_path.read_text())
        expect(next(row for row in saved["apps"] if row["id"] == "orphan")["config_values"]["label"] == "kept",
               "orphaned configuration updates persist")
        unknown = run("config", "set", "--app", "unknown", "--key", "label", "--value", "invalid")
        expect(unknown.returncode != 0, "unknown crawlers still fail configuration writes")

        for comment in ["", " # section comment", " # comment containing ] and #"]:
            trailing = ('[[sources]]' + comment + '\nlabel = "source-one"\n'
                        '[[sources]]' + comment + '\nlabel = "source-two"\n'
                        '[tail]' + comment + '\nlabel = "tail"\n')
            original = '[settings]' + comment + '\nmode = "original"\n' + trailing
            config_path.write_text(json.dumps(config))
            native.write_text(original)
            value = run("config", "get", "--app", "fixture", "--key", "label", "--json")
            expect(value.returncode == 0 and json.loads(value.stdout)[0].get("value") is None,
                   "array table values do not bleed into preceding configuration")
            updated = run("config", "set", "--app", "fixture", "--key", "label", "--value", "changed")
            expect(updated.returncode == 0, "a scalar can be inserted before array tables")
            expected = '[settings]' + comment + '\nmode = "original"\nlabel = "changed"\n' + trailing
            expect(native.read_text().rstrip() == expected.rstrip(),
                   "inserting a scalar preserves all following array elements")
            # Read from the native file without a saved CrawlBar override hiding parser errors.
            config_path.write_text(json.dumps(config))
            value = run("config", "get", "--app", "fixture", "--key", "label", "--json")
            expect(value.returncode == 0 and json.loads(value.stdout)[0].get("value") == "changed",
                   "native scalar reads stop at the next table boundary")
            updated = run("config", "set", "--app", "fixture", "--key", "label", "--value", "updated")
            expect(updated.returncode == 0 and native.read_text().rstrip() == expected.replace('"changed"', '"updated"').rstrip(),
                   "updating a scalar preserves all following array elements")
            cleared = run("config", "set", "--app", "fixture", "--key", "label", "--value", "")
            expect(cleared.returncode == 0 and native.read_text().rstrip() == original.rstrip(),
                   "clearing a scalar preserves array values with the same key")
            cleared = run("config", "set", "--app", "fixture", "--key", "label", "--value", "")
            expect(cleared.returncode == 0 and native.read_text().rstrip() == original.rstrip(),
                   "clearing an absent scalar does not delete an array value")

        banners = [
            'banner = ' + quote + '\n[[example]]\nlabel = "inside-banner"\n' + quote + '\n'
            for quote in ['"""', "'''"]
        ] + [
            'banner = """\n\\"""\n[[example]]\nlabel = "inside-banner"\n"""\n',
            'banner = [\n[[1]], # nested array\n"""\n[[example]]\nlabel = "inside-banner"\n""",\n"last"\n]\n',
        ]
        for banner in banners:
            original = '[settings]\n' + banner + 'label = "original"\n[[sources]]\nlabel = "source"\n'
            config_path.write_text(json.dumps(config))
            native.write_text(original)
            value = run("config", "get", "--app", "fixture", "--key", "label", "--json")
            expect(value.returncode == 0 and json.loads(value.stdout)[0].get("value") == "original",
                   "table-shaped text in multiline strings does not hide following scalars")
            updated = run("config", "set", "--app", "fixture", "--key", "label", "--value", "changed")
            expect(updated.returncode == 0 and native.read_text().rstrip() == original.replace('"original"', '"changed"').rstrip(),
                   "scalar updates preserve multiline string contents")
            cleared = run("config", "set", "--app", "fixture", "--key", "label", "--value", "")
            expect(cleared.returncode == 0 and native.read_text().rstrip() == original.replace('label = "original"\n', '').rstrip(),
                   "scalar clears preserve multiline string contents")

        manifest["config_options"][1]["config_key"] = "sources.auth.label"
        manifest["config_options"].append({"id": "plain", "config_key": "settings.plain"})
        (manifests / "fixture.json").write_text(json.dumps(manifest))
        for array_name in ["sources", '"sources"', "'sources'", r'"\u0073ources"', r'"\U00000073ources"']:
            original = ('[settings]\nplain = "original"\n'
                        '[[' + array_name + ']]\nname = "first"\n[sources.auth]\nlabel = "first-label"\n'
                        '[other]\nlabel = "unrelated"\n'
                        '[[' + array_name + ']]\nname = "second"\n[sources.auth]\nlabel = "second-label"\n')
            config_path.write_text(json.dumps(config))
            native.write_text(original)
            value = run("config", "get", "--app", "fixture", "--key", "label", "--json")
            expect(value.returncode == 0 and json.loads(value.stdout)[0].get("value") is None,
                   "array child tables are excluded from native scalar reads")
            for value in ["changed", ""]:
                saved = dict(config, apps=config["apps"] + [
                    {"id": "fixture", "config_values": {"label": "legacy", "plain": "original"}},
                ])
                config_path.write_text(json.dumps(saved))
                native.chmod(0o644)
                updated = run("config", "set", "--app", "fixture", "--key", "label", "--value", value)
                expect(updated.returncode == 0, "CrawlBar overrides remain editable for array-backed options")
                expect(native.read_text() == original, "CrawlBar overrides never edit native array elements")
                expect(native.stat().st_mode & 0o777 == 0o600,
                       "native permissions remain private even when contents do not change")
                readback = run("config", "get", "--app", "fixture", "--key", "label", "--json")
                expect(readback.returncode == 0 and json.loads(readback.stdout)[0].get("value") == (value or None),
                       "CrawlBar override updates and clears round-trip independently of arrays")
            config_path.write_text(json.dumps(saved))
            updated = run("config", "set", "--app", "fixture", "--key", "plain", "--value", "changed")
            expect(updated.returncode == 0, "legacy array-backed overrides do not block unrelated edits")
            expect(native.read_text().rstrip() == original.replace('plain = "original"', 'plain = "changed"').rstrip(),
                   "unrelated edits preserve all array elements with legacy overrides")
            readback = run("config", "get", "--app", "fixture", "--key", "label", "--json")
            expect(readback.returncode == 0 and json.loads(readback.stdout)[0].get("value") == "legacy",
                   "unrelated edits preserve the saved legacy override")

    check_mailcrawl(binary, expect)
    for failure in failures:
        print("FAIL: " + failure, file=sys.stderr)
    if failures:
        return 1
    print("crawlbar CLI contracts ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
