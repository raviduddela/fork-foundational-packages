# Contributing to foundational-packages

## Overview

This repository is a collection of [Chef Habitat](https://www.habitat.sh/) build plans (`plan.sh` / `plan.ps1`).
Each plan describes how to build one upstream open-source package as a reproducible Hart artifact.

---

## Architecture diagram refresh

`docs/architecture.md` contains two hand-curated Mermaid diagrams (dependency-flow and data-flow)
plus a `<!-- BEGIN AUTO-GENERATED PACKAGE INDEX -->` section managed by `scripts/refresh-arch-diagram.sh`.

### Keeping the index current

Run after adding or removing packages from `linux/`:

```bash
# Check for drift (exit 1 if any packages are unindexed or removed)
bash scripts/refresh-arch-diagram.sh --check

# Regenerate the auto-generated index section
bash scripts/refresh-arch-diagram.sh --update

# Print a change summary without modifying any file
bash scripts/refresh-arch-diagram.sh --summary-only
```

The script scans all `linux/**/plan.sh` files, extracts `pkg_name` (handles both
`pkg_name="foo"` and `pkg_name=foo` forms), and compares against the managed section.

### Change summary format

```
ADDED   <pkg_name>                    <path>
REMOVED <pkg_name>                    <path>
TOTAL   N repo packages / N indexed / N added / N removed
```

This is emitted in all modes and written to the GitHub Actions Step Summary by the
`arch-drift` advisory CI job.

### CI integration

The `arch-drift` job in `.github/workflows/ci-architecture-validation.yaml` runs
`--check` mode on every push/PR and writes the change summary to the Step Summary tab.
It is `continue-on-error: true` — it never blocks merges, only surfaces drift.

### Rollback

To remove the auto-generated section entirely:
1. Delete the lines between `<!-- BEGIN AUTO-GENERATED PACKAGE INDEX -->` and
   `<!-- END AUTO-GENERATED PACKAGE INDEX -->` (inclusive) in `docs/architecture.md`
2. Delete `scripts/refresh-arch-diagram.sh` and `scripts/tests/test-refresh-arch-diagram.sh`
3. Remove the `arch-drift` job from `.github/workflows/ci-architecture-validation.yaml`

The curated Mermaid diagrams and `validate-arch-diagram.sh` are unaffected.

---



### Instrumentation point: CI check health and timing

This repo has no running service, so the meaningful "system behavior" to observe is the
**validation pipeline itself** — how long each check takes and whether it passes.

`scripts/ci-observe.sh` wraps all three validation scripts and emits:

1. **JSON log lines** (NDJSON / JSON Lines) to stdout — one object per check, machine-readable
2. **GitHub Actions Step Summary** (Markdown table) when `$GITHUB_STEP_SUMMARY` is set

#### JSON log format

```
{"timestamp":"<ISO8601>","check":"<name>","status":"pass|fail",
 "duration_ms":<int>,"items_checked":<int>,"detail":"<last ✓ line>"}
```

Example output from a local run:

```json
{"timestamp":"2026-05-21T18:31:48Z","check":"arch-paths","status":"pass","duration_ms":59,"items_checked":10,"detail":"All 10 paths verified ✓"}
{"timestamp":"2026-05-21T18:31:48Z","check":"wrapper-parity","status":"pass","duration_ms":159,"items_checked":7,"detail":"All wrapper parity checks passed ✓"}
{"timestamp":"2026-05-21T18:31:50Z","check":"plan-schema","status":"pass","duration_ms":1720,"items_checked":190,"detail":"All contract checks passed ✓"}
```

#### Where to view the output

| Environment | Location | How |
|---|---|---|
| Locally | Terminal stdout | `bash scripts/ci-observe.sh` |
| JSON only (no human output) | stdout | `bash scripts/ci-observe.sh --json` |
| GitHub Actions | **Summary** tab of the workflow run | Open the `validate` job → click "Summary" |
| Log aggregator | Ingest job stdout | Filter on `check=` field; alert on `status=fail` |

#### Running locally

```bash
# Full output (human-readable to stderr, JSON to stdout)
bash scripts/ci-observe.sh

# JSON lines only — pipe to jq for pretty-print
bash scripts/ci-observe.sh --json | jq .

# Save JSON log for later analysis
bash scripts/ci-observe.sh --json > ci-results.ndjson 2>/dev/null
```

#### Adding new checks

To instrument a new validation script, add a `run_check` call in `scripts/ci-observe.sh`:

```bash
run_check "<check-name>" "<items-label>" "<expected-count>" "scripts/<your-script>.sh"
```

The script must exit 0 on success and non-zero on failure. The items count is extracted
automatically from the script's output if it matches `<N> paths|plans|wrapper|package`.


#### Standalone script instrumentation (EMIT_LOG=1)

`validate-arch-diagram.sh` and `check-wrapper-parity.sh` also support direct JSON
emission when called outside the `ci-observe.sh` orchestrator. Set `EMIT_LOG=1`:

```bash
# Emit JSON log line from validate-arch-diagram.sh
EMIT_LOG=1 bash scripts/validate-arch-diagram.sh

# Emit JSON log line from check-wrapper-parity.sh
EMIT_LOG=1 bash scripts/check-wrapper-parity.sh

# Pipe to jq for pretty output
EMIT_LOG=1 bash scripts/validate-arch-diagram.sh 2>/dev/null | grep '^{' | jq .
```

Sample output:
```json
{"timestamp":"2026-05-22T13:39:23Z","check":"arch-paths","status":"pass","duration_ms":47,"items_checked":10,"detail":"All 10 paths verified"}
{"timestamp":"2026-05-22T13:40:00Z","check":"wrapper-parity","status":"pass","duration_ms":160,"items_checked":7,"detail":"All 7 pairs identical"}
```

The JSON schema matches the `ci-observe.sh` format exactly, so log aggregators
ingesting `ci-observe.sh` output will accept these lines without changes.

In CI (`ci-architecture-validation.yaml`), `EMIT_LOG: "1"` is set on both steps so
each standalone run produces a structured log line in the job output.

---

## Soft coverage gating

### What it is

`scripts/ci-soft-gate.sh` is a **non-blocking** advisory CI job that computes four coverage
proxy metrics (no traditional test coverage tool is available in this repo):

| Metric | Threshold | What it measures |
|--------|-----------|-----------------|
| Architecture path coverage | 100% | All `path:` tokens in `docs/architecture.md` resolve to real files |
| Wrapper script parity | 100% | All 7 known identical wrapper copies remain byte-for-byte equal |
| Plan metadata schema | 100% | Every `plan.sh`/`plan.ps1` declares `pkg_name`, `pkg_origin`, `pkg_version` |
| Plan count drift (linux) | ±5% | Current linux plan count is within 5% of the golden snapshot baseline |

### Non-blocking design

The `advisory` job in `ci-architecture-validation.yaml` uses two GitHub Actions mechanisms
to guarantee it never blocks a merge:

```yaml
continue-on-error: true   # job outcome reported as neutral even if exit non-zero
if: always()              # job runs regardless of whether `validate` passed or failed
```

This means:
- A warning in the soft gate shows as ⚠️ in the Actions UI, not ❌
- Branch protection rules should require `validate` — **not** `advisory`
- The `advisory` job is visible in the "Summary" tab of every PR run

### Running locally

```bash
# Full report (human-readable to stderr, JSON metric to stdout)
bash scripts/ci-soft-gate.sh

# Simulate the GitHub Step Summary
GITHUB_STEP_SUMMARY=/tmp/summary.md bash scripts/ci-soft-gate.sh
cat /tmp/summary.md
```

### Local evidence (current state — all healthy)

```
  ✅  Architecture path coverage 100% (10/10)
  ✅  Wrapper parity coverage 100% (7/7 pairs)
  ✅  Plan schema coverage 100% (214/214 plans)
  ✅  Plan count drift 3% within ±5% threshold (linux: 197 vs golden: 190)

Soft gate: all metrics healthy ✅ (non-blocking)
```

JSON metric line emitted to stdout:

```json
{"timestamp":"2026-05-21T18:41:21Z","check":"soft-gate","status":"pass","path_pct":100,"wrapper_pct":100,"schema_pct":100,"plan_drift_pct":3,"warnings":0}
```

### Promoting to a hard gate

To make the soft gate block merges (e.g., to enforce 100% plan schema on every PR):

1. Remove `continue-on-error: true` from the `strict` matrix leg
2. Add `soft-gate (strict)` to your branch protection required status checks
3. Update this section to reflect the new policy

---

## Flag lifecycle: `SOFT_GATE_STRICT`

This flag controls whether `scripts/ci-soft-gate.sh` exits non-zero when a threshold
is breached. It implements the advisory → hard-gate promotion path without requiring
workflow YAML changes.

| Property | Value |
|----------|-------|
| **Name** | `SOFT_GATE_STRICT` |
| **Type** | Environment variable (`0` or `1`) |
| **Default** | `0` — advisory, always exits 0 |
| **Created** | 2026-05-22 |
| **Scope** | `scripts/ci-soft-gate.sh` only |

### States

**OFF (default — advisory):**
```bash
bash scripts/ci-soft-gate.sh        # SOFT_GATE_STRICT defaults to 0
# or
SOFT_GATE_STRICT=0 bash scripts/ci-soft-gate.sh
```
- Warnings shown as ⚠️ in output and Step Summary
- Always exits 0 — merge is never blocked
- CI matrix leg: `soft-gate (advisory)` with `continue-on-error: true`

**ON (strict — hard gate):**
```bash
SOFT_GATE_STRICT=1 bash scripts/ci-soft-gate.sh
```
- Same metrics computed, same thresholds
- Any warning → exits 1 with `❌ (SOFT_GATE_STRICT=1)` message
- CI matrix leg: `soft-gate (strict)` with `continue-on-error: false`

### Local validation evidence

```
# SOFT_GATE_STRICT=0 (advisory, warning condition):
⚠️  ADVISORY: Architecture path coverage 90% (10/11) — expected 100%
Soft gate: 1 advisory warning(s) ⚠️  — non-blocking, merge not prevented
exit=0  ✅ does not block

# SOFT_GATE_STRICT=1 (strict, same warning condition):
⚠️  ADVISORY: Architecture path coverage 90% (10/11) — expected 100%
Soft gate: 1 warning(s) treated as failure(s) ❌  (SOFT_GATE_STRICT=1)
exit=1  ✅ correctly blocks
```

### Removal criteria

Remove this flag (and always exit non-zero on warnings) when:
- The strict leg has been a required status check for ≥ 1 release cycle with no issues
- All existing warnings have been resolved or formally accepted

---

## Flag lifecycle: `CONTRACT_WARN_ONLY`

This flag controls whether `scripts/contract-test-plan-schema.sh` exits non-zero on
contract violations. Set it to `1` during schema migrations or contributor onboarding
to report violations without blocking CI or PRs.

| Property | Value |
|----------|-------|
| **Name** | `CONTRACT_WARN_ONLY` |
| **Type** | Environment variable (`0` or `1`) |
| **Default** | `0` -- strict, exits 1 on any violation |
| **Created** | 2026-05-22 |
| **Scope** | `scripts/contract-test-plan-schema.sh` only |
| **Telemetry** | `EMIT_LOG=1` emits JSON with `warn_only` field |

### States

**OFF (default -- strict):**
```bash
bash scripts/contract-test-plan-schema.sh        # CONTRACT_WARN_ONLY defaults to 0
# or
CONTRACT_WARN_ONLY=0 bash scripts/contract-test-plan-schema.sh
```
- Violations printed with `x` prefix to stderr
- Script exits 1 -- PR/CI blocked
- Use in production CI and pre-merge checks

**ON (advisory -- warn-only):**
```bash
CONTRACT_WARN_ONLY=1 bash scripts/contract-test-plan-schema.sh
```
- Same checks run, same output printed
- `WARN: N contract check(s) failed (CONTRACT_WARN_ONLY=1 -- advisory, exit 0)` on stderr
- Always exits 0 -- merge is never blocked
- Use during schema migrations or when adding new required fields to existing plans

### Telemetry (EMIT_LOG=1)

```bash
EMIT_LOG=1 bash scripts/contract-test-plan-schema.sh
# emits to stdout:
{"timestamp":"2026-05-22T14:30:00Z","check":"contract-test-plan-schema","status":"pass","duration_ms":123,"items_checked":0,"detail":"All checks passed","warn_only":false}
```

The `warn_only` field (`true`/`false`) lets dashboards distinguish advisory from
strict runs without parsing prose output.

### Local validation evidence

```
# OFF mode (strict, clean repo):
=== plan.sh schema contract ===
  check   linux/tools/foo/plan.sh
Schema contract: all plans pass check
All contract checks passed check
exit=0  check does not block

# OFF mode (strict, violation injected):
  x  linux/tools/bad/plan.sh
       missing: pkg_origin
Schema contract: 1 violation(s)
ERROR: 1 contract check(s) failed
exit=1  check correctly blocks

# ON mode (advisory, same violation):
  x  linux/tools/bad/plan.sh
       missing: pkg_origin
Schema contract: 1 violation(s)
WARN: 1 contract check(s) failed (CONTRACT_WARN_ONLY=1 -- advisory, exit 0)
exit=0  check does not block (advisory)
```

### Rollback

```bash
unset CONTRACT_WARN_ONLY          # revert to strict (default)
# or
CONTRACT_WARN_ONLY=0 bash scripts/contract-test-plan-schema.sh
```

No code changes required to roll back. The flag is opt-in; removing it from env restores strict behavior immediately.

### Removal criteria

Remove this flag (and remove the warn-only branch) when:
- All plans in the repo satisfy the schema contract with no violations
- Schema migration is complete and no onboarding use cases require advisory mode

---

## Dependency upgrades

### Finding: no language-level package manager

This repository contains no `package.json`, `requirements.txt`, `Gemfile`, `go.mod`, or `Cargo.toml`.
There is no runtime application code — only shell build recipes and the CI/CD workflows that run them.

The only versioned external dependencies are **GitHub Actions** used in `.github/workflows/`.

### GitHub Actions version policy

Actions are pinned to explicit `@vMAJOR.MINOR.PATCH` tags (not floating `@vMAJOR` aliases).
Floating tags (e.g., `actions/checkout@v4`) are mutable — the upstream maintainer can move the tag
to a new commit without warning. Explicit pinning avoids silent breakage.

### Upgrade applied (2025-05)

| Workflow | Action | Before | After | Type |
|---|---|---|---|---|
| `ci-architecture-validation.yaml` | `actions/checkout` | `@v4` (floating) | `@v4.6.2` | minor pin |
| `cd-dockerized-hab-package-security-scan.yaml` | `actions/upload-artifact` | `@v4` (floating) | `@v4.3.1` | minor pin |

**Rationale:** The floating `@v4` aliases were replaced with the latest patch in the v4 line.
No workflow logic changed; the behaviour is identical. Supply-chain risk is reduced because
the exact commit being run is now explicit and auditable.

**Test evidence:** All local scripts pass after the change:

```
All 10 paths verified ✓           # scripts/validate-arch-diagram.sh
All wrapper parity checks passed ✓ # scripts/check-wrapper-parity.sh
Schema contract: all plans pass ✓  # scripts/contract-test-plan-schema.sh
Golden snapshot matches (190 package names) ✓
All contract checks passed ✓
```

### Rollback

To revert to the previous (floating) pins:

```bash
# In .github/workflows/ci-architecture-validation.yaml
sed -i 's|actions/checkout@v4.6.2|actions/checkout@v4|g' .github/workflows/ci-architecture-validation.yaml

# In .github/workflows/cd-dockerized-hab-package-security-scan.yaml
sed -i 's|actions/upload-artifact@v4.3.1|actions/upload-artifact@v4|g' .github/workflows/cd-dockerized-hab-package-security-scan.yaml
```

Or use `git revert <commit-sha>` to undo the entire commit cleanly.

### Automated future upgrades — Dependabot

`.github/dependabot.yml` is now active. Dependabot will open weekly PRs when
newer patch or minor versions of any `uses:` action are available.
Each Dependabot PR should be reviewed for the same criteria as a manual upgrade:

1. Check the action's changelog for breaking changes
2. Confirm CI passes (the `validate` job runs on every PR)
3. Merge or close; do not leave Dependabot PRs stale

---

## Testing and Coverage

The `scripts/tests/` subsystem contains all bash unit tests for the scripts in `scripts/`.
Tests use a shared harness (`scripts/tests/test-harness.sh`) — no external framework required.

### Test files

| File | Tests | What it covers |
|------|-------|----------------|
| `scripts/tests/test-harness.sh` | (shared) | `assert_eq`, `assert_contains`, `PASS/FAIL` counters, `print_results` |
| `scripts/tests/test-retry.sh` | 6 / 15 assertions | `scripts/retry.sh` — success, transient recovery, exhaustion, backoff cap |
| `scripts/tests/test-refresh-arch-diagram.sh` | 10 / 19 assertions | `scripts/refresh-arch-diagram.sh` — all modes, drift detection, edge cases |
| `scripts/tests/test-contract-test-plan-schema.sh` | 8 / 15 assertions | `scripts/contract-test-plan-schema.sh` — schema, golden snapshot, unquoted pkg_name fix |

### Running locally

```bash
bash scripts/tests/test-retry.sh
bash scripts/tests/test-refresh-arch-diagram.sh
```

### Adding a new test script

1. Create `scripts/tests/test-<name>.sh`
2. Source the shared harness at the top:
   ```bash
   # shellcheck source=test-harness.sh
   source "$(dirname "$0")/test-harness.sh"
   ```
3. Use `assert_eq <desc> <expected> <actual>` and `assert_contains <desc> <needle> <haystack>`
4. End the script with `print_results` (handles exit code and summary output)
5. Add the file to the ShellCheck command in the "Running locally" section below and to
   the CI step `"Run retry helper unit tests"` in `.github/workflows/ci-architecture-validation.yaml`

### Risks

* Tests run the target scripts in subshell sandboxes (temp dirs via `mktemp -d`) to avoid
  writing to the real repo. If a test leaks a temp dir due to a premature exit, run
  `rm -rf /tmp/tmp.*` to clean up.
* `COVERAGE_LOG` is used by `scripts/measure-coverage.sh` to instrument `refresh-arch-diagram.sh`.
  Running the test suite standalone with `COVERAGE_LOG` set in your shell environment will
  silently write coverage data to that file — unset it before running tests manually.



Shell scripts under `scripts/` are checked with [ShellCheck](https://www.shellcheck.net/) as a blocking CI step.

### Configuration

`scripts/.shellcheckrc` sets the scope, severity, and optional rules:

| Setting | Value | Reason |
|---------|-------|--------|
| `severity` | `warning` | Suppress info/style noise; only enforce actionable findings |
| `add-default-case` | enabled | Flag `case` statements missing a wildcard arm |
| `avoid-nullary-conditions` | enabled | Prefer `[ -n "$var" ]` over `[ "$var" ]` |
| `deprecate-which` | enabled | Prefer `command -v` for portability |
| `require-double-brackets` | enabled | Prefer `[[ ]]` over `[ ]` in bash |

The `.shellcheckrc` is scoped to `scripts/` only. It does **not** apply to `linux/*/plan.sh` or
`windows/*/plan.ps1` files, which are managed upstream and are not modified by this project.

### Running locally

```bash
# Run shellcheck with the project config (from repo root)
# NOTE: --severity=warning must be passed on the CLI; shellcheck 0.11.0 ignores
# the severity= key in .shellcheckrc (known upstream limitation).
shellcheck --severity=warning --rcfile=scripts/.shellcheckrc \
  scripts/validate-arch-diagram.sh \
  scripts/check-wrapper-parity.sh \
  scripts/contract-test-plan-schema.sh \
  scripts/ci-observe.sh \
  scripts/ci-soft-gate.sh \
  scripts/retry.sh \
  scripts/refresh-arch-diagram.sh \
  scripts/measure-coverage.sh \
  scripts/tests/test-harness.sh \
  scripts/tests/test-retry.sh \
  scripts/tests/test-refresh-arch-diagram.sh \
  scripts/tests/test-contract-test-plan-schema.sh
```

### ShellCheck suppressions

All inline `# shellcheck disable` directives are documented here with rationale.

| File | Rule | Location | Rationale |
|------|------|----------|-----------|
| `scripts/ci-observe.sh` | SC2016 | `printf '| %s \| ...'` | `%s` tokens are `printf` format specifiers, not shell variable expansions. Single quotes are correct here. ShellCheck cannot distinguish printf format strings from variable expansion contexts. |
| `scripts/contract-test-plan-schema.sh` | SC2001 | `sed 's/^/ /'` | ShellCheck suggests `${var//search/replace}` but bash parameter expansion cannot add a prefix to every line of a multi-line string. `sed` is the correct tool for per-line prefixing. |
| `scripts/refresh-arch-diagram.sh` | SC2064 | `trap "echo \${LINENO} >> …" DEBUG` | The `COVERAGE_LOG` path must expand **now** (at trap-install time) so subprocesses write to the same file. Using double quotes is intentional; SC2064 warns about this but the early-expansion behaviour is required here. |
| `scripts/refresh-arch-diagram.sh` | SC2016 | `printf '| \`%s\` | \`%s\` |'` | Backtick literals in a `printf` markdown format string — not shell command substitution. Single-quote context is unavoidable inside the `{ … } > file` block. |
| `scripts/validate-arch-diagram.sh` | SC2154 | `trap '_ec=$?; _t1=...'` | `_ec`, `_t1`, `_dur` are assigned inside the single-quoted trap body. ShellCheck cannot trace variable assignments across single-quote boundaries and incorrectly reports them as unassigned. |
| `scripts/check-wrapper-parity.sh` | SC2154 | `trap '_ec=$?; _t1=...'` | Same as above — trap body variables assigned and used entirely within the quoted string. |
| `scripts/contract-test-plan-schema.sh` | SC2329 | `now_iso()` and `emit_log()` inside EMIT_LOG block | These helpers are invoked inside a single-quoted EXIT trap string. ShellCheck cannot trace function calls across single-quote boundaries and incorrectly reports them as never invoked. |
| `scripts/tests/test-contract-test-plan-schema.sh` | SC2016 | `printf '$pkg_name=...'` | PowerShell-style `$` variable names in fixture string. Single quotes are intentional -- `$` must not expand in shell context. |
| `scripts/tests/test-refresh-arch-diagram.sh` | SC2016 | `sed -i ... 's/.../\\n.../` and backtick literals | `\n` is a sed escape; backtick literals prevent glob. Single-quote context required in both cases. |
| All `scripts/` | SC2312 | `.shellcheckrc` (bulk) | 38 occurrences in test assertion calls: `assert_contains "label" "$(cat file)"`. Command substitution in function argument position is the established assertion pattern -- exit code intentionally not captured. |
| All `scripts/` | SC2310 | `.shellcheckrc` (bulk) | 3 occurrences in `ci-observe.sh` using `||` to capture exit codes. `set -e` is already disabled around these calls. Pattern is intentional. |
| All `scripts/tests/` | SC1091 | `# shellcheck source=tests/test-harness.sh` | Updated from `source=test-harness.sh` so `-x` can resolve the file when shellcheck runs from the `scripts/` directory. |

To add a new suppression:
1. Place `# shellcheck disable=SCXXXX` on the line immediately before the flagged code
2. Add a comment on the line above the directive explaining *why* the finding does not apply
3. Add a row to the table above in this file

### Autofix script

`scripts/autofix-shellcheck.sh` is a repeatable fix helper:

```bash
# Dry-run: print all findings (no changes)
bash scripts/autofix-shellcheck.sh

# Apply: insert disable directives for safe-to-suppress findings (SC2016, SC2329, SC1091)
bash scripts/autofix-shellcheck.sh --apply

# Rollback all autofix changes:
git checkout scripts/
```

Codes requiring manual fix or bulk suppression in `.shellcheckrc`: `SC2312`, `SC2310`, `SC2154`.



### CI step timeouts

Every slow or potentially unbounded CI step in `ci-architecture-validation.yaml` has a
`timeout-minutes:` cap to prevent a hung run from consuming the 6-hour GitHub Actions limit:

| Step | Baseline (local) | Cap |
|------|-----------------|-----|
| Run plan schema contract tests | ~3.5 s | 3 min |
| Emit structured observability summary | ~2.3 s | 3 min |
| Check architecture index for drift | ~5.3 s | 5 min |

To adjust a cap, edit the `timeout-minutes:` value in `.github/workflows/ci-architecture-validation.yaml`.
To remove a cap, delete the `timeout-minutes:` line (rollback).

### ShellCheck coverage

The ShellCheck step in `ci-architecture-validation.yaml` covers all scripts in `scripts/`:

```
scripts/validate-arch-diagram.sh
scripts/check-wrapper-parity.sh
scripts/contract-test-plan-schema.sh
scripts/ci-observe.sh
scripts/ci-soft-gate.sh
scripts/retry.sh
scripts/refresh-arch-diagram.sh
scripts/tests/test-retry.sh
scripts/tests/test-refresh-arch-diagram.sh
scripts/tests/test-contract-test-plan-schema.sh
scripts/tests/test-harness.sh
```

To add a new script: append it to the `for f in` list in the ShellCheck step.


### Finding: no standalone test framework

This repository does **not** contain a language-level test framework (no pytest, no Jest, no RSpec, etc.).
The codebase is almost entirely shell build scripts, and the conventional coverage tooling does not apply.

**Why:** `plan.sh` files are not programs — they are declarative build recipes executed inside a
Habitat Studio sandbox. Running them outside that sandbox produces nothing useful and errors immediately.

### `do_check()` hooks (upstream package tests)

Many `plan.sh` files define a `do_check()` hook:

```sh
do_check() {
  make check   # or equivalent upstream test suite
}
```

These run the *upstream package's own test suite* (GNU make check, pytest, etc.) during a Habitat build.
They are **not** repo-level tests and cannot be run standalone. They require a full
Habitat Studio environment with all build dependencies resolved.

To exercise them you must build the package:

```bash
hab studio enter
build linux/development/libraries/openssl/glibc/x86_64-linux
```

`do_check()` runs automatically during `build` if `HAB_DO_CHECK=1` is set.

### The locally-runnable checks

Two scripts in `scripts/` run outside a Habitat build sandbox.

#### Path validation

Validates that every file path referenced in `docs/architecture.md` still exists in the repo.

```bash
bash scripts/validate-arch-diagram.sh
# All 10 paths verified ✓
```

#### Wrapper parity check

Asserts that wrapper script copies which must be byte-for-byte identical have not silently diverged.
Wrapper files (`cc-wrapper.sh`, `ld-wrapper.sh`, `rustc-wrapper.sh`) are Habitat build-time
templates — each package keeps its own copy, but identical copies must stay in sync.

```bash
bash scripts/check-wrapper-parity.sh
# All wrapper parity checks passed ✓
```

Both scripts run together in CI via
[`ci-architecture-validation`](.github/workflows/ci-architecture-validation.yaml)
on every PR that touches `docs/`, either script, or any wrapper file.

**Proxy coverage:** 10/10 documented paths verified + 7/7 wrapper pairs verified = **100%** of checks green.

---

## Resilience: retry-with-backoff helper

`scripts/retry.sh` provides a lightweight exponential-backoff retry function for any shell command
that may fail transiently.  It is sourced by `ci-observe.sh` to wrap each validation sub-script
call.

### How it works

```
retry_with_backoff <max_retries> <initial_delay_s> <max_delay_s> <command> [args...]
```

Each failure sleeps `initial_delay_s`, then doubles the delay on the next failure, capped at
`max_delay_s`.  Returns 0 if any attempt succeeds; returns the last non-zero exit code after all
retries are exhausted.

### Tuning parameters

| Variable | Default | Description |
|---|---|---|
| `RETRY_MAX` | `3` | Maximum number of attempts (1 = no retries) |
| `RETRY_INITIAL_DELAY` | `2` | Seconds to wait after the first failure |
| `RETRY_MAX_DELAY` | `16` | Upper bound on inter-attempt sleep |

Set these in the environment before invoking any script that sources `retry.sh`:

```bash
RETRY_MAX=5 RETRY_INITIAL_DELAY=1 RETRY_MAX_DELAY=8 bash scripts/ci-observe.sh
```

### Running the unit tests

```bash
bash scripts/tests/test-retry.sh
```

Tests use `RETRY_SLEEP_CMD=:` (a no-op) so the suite completes in under 1 second.  The test
file covers: immediate success, transient recovery, exhaustion, max_retries=1, and backoff-cap
behaviour (15 assertions total).

### Rollback

To remove retry behaviour from `ci-observe.sh`:

1. Remove the `source "${REPO_ROOT}/scripts/retry.sh"` line and the three `RETRY_*` defaults above it
2. Replace the `retry_with_backoff "$RETRY_MAX" ...` call in `run_check` with the bare `bash "${REPO_ROOT}/${script}"` call
3. Delete `scripts/retry.sh` and `scripts/tests/test-retry.sh`

No state is persisted by the helper; removal is safe at any time.

### Suppression in ShellCheck

The `source` directive for `retry.sh` uses a dynamic path and is suppressed with `SC1091`
(cannot follow dynamic source at analysis time — the path is valid at runtime).  This suppression
is applied in both `ci-observe.sh` and `scripts/tests/test-retry.sh`.

---

## Contract tests

The file `scripts/contract-test-plan-schema.sh` runs two contract checks:

### 1. Schema contract

Every `plan.sh` / `plan.ps1` must declare:

| Field | Required | Example |
|-------|----------|---------|
| `pkg_name` | ✓ | `pkg_name="curl"` |
| `pkg_origin` | ✓ | `pkg_origin="core"` |
| `pkg_version` or `pkg_version()` | ✓ | `pkg_version="8.19.0"` |

Edge cases handled by the schema regex:
- `pkg_name=""` (empty quoted value) → **rejected** — regex requires ≥1 non-quote, non-space character
- `pkg_version() {` (dynamic version function) → **accepted** — alternate branch in regex
- PowerShell `$pkg_name="value"` and `$pkg_name = "value"` → **accepted** — `(\$)?` prefix and `\s*=\s*` allow optional `$` and surrounding spaces

### 2. Golden snapshot contract

`scripts/golden/plan-names.txt` contains the sorted list of all known `linux/` package names
(197 entries). Any addition, deletion, or rename of a Linux package will cause this check to fail.

**Both `pkg_name="quoted"` and `pkg_name=unquoted` forms are captured.** The grep uses
`-E '^pkg_name="?[^"[:space:]]+"?'` followed by `sed 's/^pkg_name=//;s/^"//;s/"$//'`
to normalise both forms to bare package names before comparing against the golden file.

> **Previous limitation (fixed in this PR):** The original grep `'^pkg_name="[^"]*"'` only
> matched the quoted form, silently excluding 7 packages with unquoted `pkg_name` syntax
> (`musl`, `node`, `pkg-config`, `protobuf-cpp`, `protobuf-rust`, `python`, `raml2html`)
> from drift detection. The golden file has been updated from 190 → 197 entries.

### Contract test suite

`scripts/tests/test-contract-test-plan-schema.sh` exercises the boundary in isolation
using sandbox fixtures (no writes to the real repo):

| Test | Boundary | Rationale |
|------|----------|-----------|
| 1 | Valid plans → exit 0 | Baseline happy path |
| 2 | Missing `pkg_origin` → exit 1 + named error | Schema rejects incomplete plans |
| 3 | `pkg_name=""` (empty value) → exit 1 | Empty string must not satisfy the contract |
| 4 | Unquoted `pkg_name=bar` in golden snapshot | Core fix — both syntax forms captured |
| 5 | New package added (golden drift) → exit 1 | Drift detection works for additions |
| 6 | Package removed (golden drift) → exit 1 | Drift detection works for removals |
| 7 | Windows plans excluded from golden | Linux-only golden file not polluted |
| 8 | `pkg_version()` function form → exit 0 | Dynamic version function accepted |

```bash
bash scripts/tests/test-contract-test-plan-schema.sh
# Results: 15 passed, 0 failed
```

### Running locally

```bash
bash scripts/contract-test-plan-schema.sh
```

### How to update the contract intentionally

| Situation | Action |
|-----------|--------|
| You **added** a new Linux package | Run `bash scripts/contract-test-plan-schema.sh --update-golden` and commit the updated `scripts/golden/plan-names.txt` alongside your plan |
| You **renamed** a Linux package | Same as above |
| You **deleted** a Linux package | Same as above |
| A plan is **missing a required field** | Fix the plan — the schema contract is not optional |
| You used **unquoted `pkg_name=value`** syntax | Both forms are now captured; `--update-golden` handles it automatically |

After updating the golden file, re-run without `--update-golden` to confirm the check passes:

```bash
bash scripts/contract-test-plan-schema.sh
# All contract checks passed ✓
```

The contract test runs automatically in CI on every PR that touches `scripts/`, `plan.sh`, or
`plan.ps1` files.

---

## Performance

### `contract-test-plan-schema.sh` optimization

The per-file schema check was originally implemented as **4 separate `grep -qE` subprocesses** per
plan file — totalling **808 subprocess forks** for 202 plans. Each fork pays OS process-creation
overhead on top of file I/O.

**Optimization applied:** Replaced the 4 forks with a **single combined `grep -E`** using alternation,
then used pure-bash `[[ $matched == *pattern* ]]` glob checks (no subprocess) to test for each field.
Forks reduced from 808 → 202 (75% reduction).

#### Before/After measurements (macOS, 3 runs each)

| Run | Before | After |
|-----|--------|-------|
| 1 | 6.7 s | 1.6 s |
| 2 | 4.9 s | 1.7 s |
| 3 | 5.0 s | 1.7 s |
| **Median** | **5.0 s** | **1.7 s** |

**~3× speedup.** All 202 plans continue to pass; no behavior change.

#### Why it is safe

- The combined grep pattern is equivalent: `(pkg_name|pkg_origin|pkg_version)\s*=` matches exactly the
  same lines as the three separate patterns did.
- Bash glob `[[ "$matched" == *"pkg_origin"* ]]` is true only when the grep output contains the field
  name — identical semantics to `grep -q`.
- The `pkg_version()` alternate branch is preserved unchanged in the combined pattern.
- Contract test output (✓/✗ per file) is identical to the original.

---

### `refresh-arch-diagram.sh` optimization (Exercise 21)

Two hotspots were identified and replaced with zero-fork pure-bash alternatives.

#### Hotspot 1 — per-file `grep|sed` chain (filesystem scan loop)

The scan loop called two separate `grep -E | sed` pipelines per `plan.sh` file to extract
`pkg_name`. With 197 Linux plans this spawned ~400 subprocess forks per run.

**Fix:** Single `grep -E` with a pattern covering both quoted and unquoted forms, followed by
three pure-bash string-strip operations (`${var#prefix}`, `${var#"}`, `${var%"}`).

```
Before: 2-4 subprocess forks × 197 files ≈ 408 forks
After:  1 subprocess fork × 197 files  = 197 forks  (-52%)
```

#### Hotspot 2 — per-row `echo|sed` in index-parse loop

Parsing each `| \`name\` | \`path\` |` row from `docs/architecture.md` called
`echo "${line}" | sed ...` twice per row — 197 rows × 2 = 394 subprocess forks per run.

**Fix:** Pure-bash `${var#prefix}` / `${var%%suffix*}` / `${var##*prefix}` string stripping
eliminates all subprocess forks from the loop body.

```
Before: 2 subprocess forks × 197 rows = 394 forks
After:  0 subprocess forks              (pure-bash)
```

#### Before/After measurements (macOS, 3 runs each)

| Run | Before (--check) | After (--check) |
|-----|-----------------|----------------|
| 1 | 6.28 s | 4.85 s |
| 2 | 6.20 s | 4.53 s |
| 3 | 6.18 s | 4.35 s |
| **Median** | **6.20 s** | **4.53 s** |

**~1.4× speedup (27% wall-clock reduction).** All 19 tests pass; contract check still passes.

Hot-spot isolation measurements (pure loop timing, no I/O overhead):

| Loop | Before | After | Reduction |
|------|--------|-------|-----------|
| filesystem scan (197 files) | 1.70 s | 1.24 s | −27% |
| index parse (197 rows) | 2.48 s | 0.006 s | −99.8% |

The index-parse loop is now faster than measurement noise. The filesystem scan loop
retains one `grep` fork per file (unavoidable — must read file content).

#### Why it is safe

- Single-grep pattern `'^pkg_name="?[^"[:space:]]+"?'` was verified against all 197 plans:
  zero mismatches vs the original dual-grep approach (under `set -o pipefail`).
- String-strip ops on index rows were verified against all 197 rows in `docs/architecture.md`:
  zero mismatches vs `echo | sed`.
- All 19 `test-refresh-arch-diagram.sh` assertions continue to pass.

#### Rollback

```bash
git revert <commit>
```
Restores the original `grep|sed` calls. No external dependencies; change is self-contained
within `scripts/refresh-arch-diagram.sh`.

---

## Backlog: proposed lightweight test layer

Because `plan.sh` files are shell scripts, the natural fit for future repo-level testing is
**[BATS (Bash Automated Testing System)](https://github.com/bats-core/bats-core)** — the same tool
already packaged at `linux/development/interpreters/bats/plan.sh`.

Proposed scope (tracked as a future enhancement):

| What to test | How |
|---|---|
| `scripts/validate-arch-diagram.sh` edge cases (missing paths, empty doc, no tokens) | `.bats` test file |
| Plan metadata contracts (every `plan.sh` has `pkg_name`, `pkg_origin`, `pkg_version` or `pkg_version()`) | `.bats` test file |
| No plan references a non-existent local patch file | `.bats` test file |

Once BATS tests are added, coverage can be tracked with
[`bash-cov`](https://github.com/nicowillis/bash-cov) or `kcov`, both of which instrument bash
scripts without requiring changes to the scripts under test.

---

## Walk Workflow

This repository is developed using the **Walk methodology** — a structured, evidence-backed way of
working with GitHub Copilot. Every meaningful change follows this loop:

```
Plan → Implement (diff-by-diff) → Verify (run checks) → PR (with evidence)
```

### Why Walk?

Most AI-assisted coding fails silently — the change looks plausible but breaks something or doesn't
fully address the goal. Walk forces you to slow down just enough to:

- Write the plan before touching a file
- Review each diff before accepting it
- Capture evidence (command output, test results) before opening a PR
- Keep scope small and reviewable (2–4 files per PR is the target)

### Branching strategy

| Branch type | Naming convention | Example |
|-------------|------------------|---------|
| Feature / new package | `<username>/add-<pkg>` | `rduddela/add-libpng` |
| Fix / update | `<username>/fix-<short-description>` | `rduddela/fix-curl-version` |
| Docs / tooling | `<username>/docs-<short-description>` | `rduddela/docs-walk-workflow` |
| Copilot-assisted | `copilot/<short-description>` | `copilot/architecture-mapping-file-paths` |

Branch off `base-2025` (the current integration branch). Never push directly to `main`.

### PR expectations

Every PR must include:

1. **Plan** — what you intended to change and why (paste into the PR description, or link to a
   `plan.md` in your session state)
2. **File list** — which files changed and the reason for each
3. **Evidence** — output of `bash scripts/validate-arch-diagram.sh` and/or
   `bash scripts/check-wrapper-parity.sh` (copy-paste the terminal output)
4. **Rollback** — one sentence on how to undo the change if it causes a regression

Keep PRs to ≤ 4 files where possible. If a change touches more, split it.

### How to use Copilot in this track

Use the `[[PLAN]]` prefix to enter plan mode before writing any code:

```
[[PLAN]] I want to add a new package plan for libpng under linux/development/libraries/libpng/
```

Copilot will explore the repo, write a structured plan, and ask for approval before touching any
file. Once you approve, implementation proceeds diff-by-diff.

Key prompts for Walk:

| Goal | Prompt pattern |
|------|---------------|
| Start a new change | `[[PLAN]] <goal description>` |
| Generate diffs | *"produce diffs file-by-file"* |
| Run verification | *"run the full test suite and capture output"* |
| Write PR description | *"write a PR description including the plan and evidence"* |

For a ready-to-paste Copilot orientation prompt, see [`docs/onboarding-walk.md`](docs/onboarding-walk.md).

---

## How to add a new package plan

1. Create the directory: `linux/<category>/<subcategory>/<pkg-name>/`
2. Add `plan.sh` with at minimum: `pkg_name`, `pkg_origin`, `pkg_version`, `pkg_source`, `pkg_shasum`
3. Add `.hab-plan-config.toml` (copy from a sibling package)
4. If your plan references a local patch file, ensure it is committed alongside `plan.sh`
5. If `docs/architecture.md` is updated to include your package, run `scripts/validate-arch-diagram.sh`
   to verify all paths resolve before opening a PR

---

## Coverage measurement

`scripts/measure-coverage.sh` reports line-coverage for `scripts/refresh-arch-diagram.sh` using
bash's built-in `DEBUG` trap — no external tooling required.

### How it works

1. `measure-coverage.sh` exports `COVERAGE_LOG=<tmpfile>` then runs the test suite.
2. `refresh-arch-diagram.sh` detects `COVERAGE_LOG` and installs a `DEBUG` trap with `set -T`
   (functrace) so every executed line number — including function-body lines — is appended to the file.
3. After the test run, the script counts unique line numbers and reports coverage as a percentage
   of non-blank, non-comment lines.

### Running locally

```bash
bash scripts/measure-coverage.sh \
  scripts/refresh-arch-diagram.sh \
  scripts/tests/test-refresh-arch-diagram.sh
```

Expected output (format):

```
target:                  refresh-arch-diagram.sh
total_non_blank_lines:   112
covered_lines:           78
coverage:                69%
```

### Before/after evidence (Exercise 17)

| Metric | Before (7 tests) | After (10 tests) |
|--------|-----------------|-----------------|
| Total executable lines | 111 | 112 |
| Covered lines | 75 | 78 |
| **Coverage** | **67%** | **69%** |

New tests added (Tests 8–10):

| Test | Branch covered |
|------|---------------|
| 8: missing `ARCH_DOC` | `die()` called from L62; function body lines |
| 9: missing `LINUX_DIR` | `die()` called from L63; function body lines |
| 10: `plan.sh` without `pkg_name` | Empty-name guard (`[[ -n "${pkg_name}" ]]` false branch) |

`set -T` (bash functrace) was added to the instrumentation block so the DEBUG trap
propagates into `die()` and other function bodies; without it, function-internal lines
are invisible to the trap.

### Rollback

Remove the `if [[ -n "${COVERAGE_LOG:-}" ]]; then … fi` block from `refresh-arch-diagram.sh`
and delete `scripts/measure-coverage.sh`. Normal script behaviour is unaffected because
`COVERAGE_LOG` is never set outside the measurement tool.


---

## Exercise 15 -- Resilience patterns (`with_timeout`)

### What was added

The `with_timeout <seconds> <cmd>` helper was added to `scripts/retry.sh` and applied
to three call paths that previously had no timeout guard.

| Script | Guarded call | Timeout |
|--------|-------------|---------|
| `validate-arch-diagram.sh` | `grep` path extraction | 10 s |
| `check-wrapper-parity.sh` | `diff` per wrapper pair | 5 s |
| `ci-soft-gate.sh` | `find linux/ | wc -l` | 30 s |

### `with_timeout` usage pattern

```bash
source "${REPO_ROOT}/scripts/retry.sh"
TIMEOUT_DEFAULT_S="${TIMEOUT_DEFAULT_S:-30}"   # tunable per script

result=$(with_timeout "${TIMEOUT_DEFAULT_S}" my_function) || rc=$?
if [[ $rc -eq 124 ]]; then
  warn "Operation timed out after ${TIMEOUT_DEFAULT_S}s"
fi
```

Exit code 124 follows the GNU `timeout` convention and is produced by mapping
SIGTERM (exit 143) or SIGKILL (exit 137) to 124.

### Tuning

| Env var | Default | Override |
|---------|---------|---------|
| `TIMEOUT_DEFAULT_S` | Per-script (30/10/5) | `TIMEOUT_DEFAULT_S=120 bash scripts/ci-soft-gate.sh` |
| `RETRY_SLEEP_CMD` | `sleep` | `RETRY_SLEEP_CMD=: bash ...` (tests only) |

See `docs/runbook.md` for full tuning guidance and escalation procedures.

### Test coverage

`scripts/tests/test-resilience.sh` (12 assertions):

| Test | What it validates |
|------|------------------|
| 1 | Fast command passes through (exit 0) |
| 2 | Non-zero exit propagated |
| 3 | Timeout returns exit 124 |
| 4 | `retry_with_backoff` retries on transient failure |
| 5 | `validate-arch-diagram.sh` runs cleanly end-to-end |
| 6 | Hanging command terminated with exit 124 |
| 7 | `ci-soft-gate.sh` advisory mode exits 0 when find times out |

### Rollback

Replace `with_timeout N cmd` with bare `cmd` in the affected script.
Remove the `source scripts/retry.sh` line and `TIMEOUT_DEFAULT_S` initialisation.
