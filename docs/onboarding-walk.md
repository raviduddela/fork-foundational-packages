# Onboarding prompt — foundational-packages + Walk workflow

> **How to use this file:** Paste the entire contents into GitHub Copilot Chat (or any Copilot
> agent session) at the start of a work session. It gives Copilot the context it needs to help
> you work effectively in this repository using the Walk methodology.

---

## Repo snapshot

**Name:** `foundational-packages`
**Purpose:** A collection of Chef Habitat build plans (`plan.sh` / `plan.ps1`) for ~200
foundational open-source packages. Each plan describes how to build one upstream package as a
reproducible Hart (`.hart`) artifact.

**Layout:**
```
linux/
  bootstrap/          # stage0 → stage1 → build-tools: cross-compilation toolchain
  development/        # compilers (gcc, rust), libraries (openssl, glibc, …), tools
  tools/              # networking (curl, wget), habitat runtime (hab, hab-sup, …)
  os-specific/        # Linux-only: kernel headers, glibc, shadow, util-linux
  shells/             # bash (static and shared)
windows/              # Windows plans (.ps1)
scripts/              # Repo-level tooling (validation, parity checks)
docs/                 # Architecture diagram, onboarding
```

**Key files to know:**
| Path | What it is |
|------|-----------|
| `docs/architecture.md` | Mermaid diagrams mapping package nodes to real file paths |
| `scripts/validate-arch-diagram.sh` | Checks every `path:` token in the architecture doc exists |
| `scripts/check-wrapper-parity.sh` | Asserts identical wrapper copies haven't silently diverged |
| `.github/workflows/ci-architecture-validation.yaml` | CI job running both scripts above |
| `CONTRIBUTING.md` | Full contributor guide including Walk workflow and branching strategy |

**There is no standalone test framework.** `plan.sh` files run only inside a Habitat Studio
sandbox. The two `scripts/` files above are the only locally-runnable checks.

---

## Walk methodology (how we work here)

Walk is a structured, evidence-backed workflow for AI-assisted development. Every change follows
this loop:

```
1. PLAN   → write the intent, files to change, reason, rollback — before touching anything
2. DIFF   → generate changes file-by-file; review each diff before accepting
3. VERIFY → run the local checks; capture terminal output as evidence
4. PR     → open with the plan + evidence in the description; keep scope ≤ 4 files
```

### The three questions before opening a PR

1. **Can I explain the change in one sentence?** If not, the scope is too large — split it.
2. **Do the local checks pass?** Run `bash scripts/validate-arch-diagram.sh` and
   `bash scripts/check-wrapper-parity.sh`. Both must exit 0.
3. **Is the rollback obvious?** For additive changes: delete the new files. For edits: `git revert`.

---

## Copilot prompt patterns

| What you want | How to ask |
|---------------|-----------|
| Start a planned change | `[[PLAN]] <one-sentence goal>` |
| Get file-by-file diffs | *"produce diffs file-by-file, don't commit"* |
| Run the test suite | *"run bash scripts/validate-arch-diagram.sh and bash scripts/check-wrapper-parity.sh and show output"* |
| Write PR description | *"write a PR description with the plan, files changed, and test evidence"* |
| Understand a package | *"show me the pkg_deps for linux/tools/networking/curl/plan.sh"* |
| Find duplication | *"find files with identical or near-identical content across the repo"* |

---

## Common tasks

### Add a new Linux package
```
[[PLAN]] Add a new plan for <pkg-name> under linux/<category>/<subcategory>/<pkg-name>/
```
Copilot will: check sibling packages for conventions, list required fields (`pkg_name`, `pkg_origin`,
`pkg_version`, `pkg_source`, `pkg_shasum`), create `plan.sh` and `.hab-plan-config.toml`.

### Update an existing package version
```
[[PLAN]] Update <pkg-name> from version X.Y.Z to A.B.C
```
Copilot will: locate the plan, update `pkg_version` and `pkg_shasum`, check for any hardcoded
version strings in wrapper scripts.

### Update the architecture diagram
After adding a package, update `docs/architecture.md` with a new node and run:
```bash
bash scripts/validate-arch-diagram.sh
```
If a path is missing, the script tells you exactly which one.

---

## Local setup checklist

- [ ] Clone the repo (or use the worktree already checked out)
- [ ] Confirm you are on a feature branch, **not** `main` or `base-2025`
- [ ] Run `bash scripts/validate-arch-diagram.sh` — should print `All 10 paths verified ✓`
- [ ] Run `bash scripts/check-wrapper-parity.sh` — should print `All wrapper parity checks passed ✓`
- [ ] Read `CONTRIBUTING.md` for branching conventions and PR checklist
