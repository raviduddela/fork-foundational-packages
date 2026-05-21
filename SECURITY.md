# Security Policy

## Reporting a vulnerability

Please **do not** open a public GitHub issue for security vulnerabilities.
Report privately via [GitHub's private vulnerability reporting](https://docs.github.com/en/code-security/security-advisories/guidance-on-reporting-and-writing/privately-reporting-a-security-vulnerability)
or email the maintainers directly.

We aim to acknowledge reports within **5 business days** and provide a fix timeline within **14 days**
for confirmed issues.

---

## Secret scanning

All commits and pull requests are automatically scanned for accidentally committed secrets using
**[Gitleaks](https://github.com/gitleaks/gitleaks)** (CI workflow: `.github/workflows/ci-secret-scanning.yaml`).

### Running locally

```bash
# Scan working tree (no git history)
gitleaks detect --source . --no-git

# Scan full git history (same as CI)
gitleaks detect --source .
```

Install Gitleaks: `brew install gitleaks` (macOS) or see [upstream releases](https://github.com/gitleaks/gitleaks/releases).

### Suppressing false positives

If Gitleaks flags a known-safe pattern (e.g., a build-time placeholder or a package version string),
add an `[[allowlists]]` entry to `.gitleaks.toml`:

```toml
[[allowlists]]
description = "Explain why this match is safe"
regexes     = ['''<regex-that-matches-the-false-positive>''']
paths       = ['''<optional-file-glob>''']   # omit to apply globally
```

Commit `.gitleaks.toml` alongside the file that triggered the false positive.
Add a comment in `.gitleaks.toml` explaining **why** the match is safe — reviewers
must be able to verify the justification without external context.

### Current allowlisted patterns

| Pattern | Location | Reason |
|---|---|---|
| `@token@` placeholders | `*-wrapper.sh` | Habitat build-time substitution tokens, not credentials |
| `${{ secrets.NAME }}` references | any | GitHub Actions secrets store references; no value in source |
| `pkg_name=`, `pkg_version=` | `plan.sh`, `plan.ps1` | Package metadata strings, not credentials |

---

## Known security remediations

### Script injection in `cd-dockerized-hab-package-security-scan.yaml` (fixed 2025-05)

**Finding:** `workflow_dispatch` inputs were interpolated directly into `run:` shell blocks
(`${{ inputs.hab_package }}` → `eval ${INSTALL_CMD}` / `Invoke-Expression $InstallCmd`).
An operator with `workflow_dispatch` permission could inject shell metacharacters and execute
arbitrary commands on the runner.

**Fix:** All user-controlled inputs are now passed through `env:` variables at the step level.
The shell receives them as environment data (not code), eliminating the injection vector.
`eval` and `Invoke-Expression` were replaced with array-based argument expansion
(`"${CHANNEL_ARG[@]}"` / `& hab @InstallArgs`).

**Affected versions:** All commits before `<!-- FILL IN SHA AFTER MERGE -->`.

---

## Supply-chain hygiene

- GitHub Actions are pinned to explicit `@vMAJOR.MINOR.PATCH` tags (not floating `@vMAJOR` aliases).
  See [CONTRIBUTING.md § Dependency upgrades](CONTRIBUTING.md#dependency-upgrades).
- **Dependabot** is configured (`.github/dependabot.yml`) to open weekly PRs when newer patch
  versions of any `uses:` action are available.
- No third-party packages or language runtimes are vendored in this repository.
  All build dependencies are resolved at Habitat Studio build time.
