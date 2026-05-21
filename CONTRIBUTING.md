# Contributing to foundational-packages

## Overview

This repository is a collection of [Chef Habitat](https://www.habitat.sh/) build plans (`plan.sh` / `plan.ps1`).
Each plan describes how to build one upstream open-source package as a reproducible Hart artifact.

---

## Testing and Coverage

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

### The one locally-runnable check: path validation

The script `scripts/validate-arch-diagram.sh` is the only check that runs outside a Habitat build
sandbox. It validates that every file path referenced in `docs/architecture.md` still exists in the
repository.

```bash
# Run from repo root
bash scripts/validate-arch-diagram.sh
```

Expected output:

```
  ✓  linux/bootstrap/stage0/glibc/plan.sh
  ✓  linux/data/cacerts/plan.sh
  ✓  linux/development/compilers/gcc/14/base/x86_64-linux/plan.sh
  ✓  linux/development/libraries/glibc/plan.sh
  ✓  linux/development/libraries/openssl/glibc/x86_64-linux/plan.sh
  ✓  linux/development/libraries/zlib/glibc/plan.sh
  ✓  linux/tools/habitat/hab-backline/plan.sh
  ✓  linux/tools/habitat/hab-plan-build/plan.sh
  ✓  linux/tools/habitat/hab-sup/plan.sh
  ✓  linux/tools/networking/curl/plan.sh

All 10 paths verified ✓
```

This check runs automatically in CI via
[`.github/workflows/ci-architecture-validation.yaml`](.github/workflows/ci-architecture-validation.yaml)
on every PR that touches `docs/` or the script itself.

**Proxy coverage:** 10/10 documented paths verified = **100% path coverage** of the architecture diagram.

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

## How to add a new package plan

1. Create the directory: `linux/<category>/<subcategory>/<pkg-name>/`
2. Add `plan.sh` with at minimum: `pkg_name`, `pkg_origin`, `pkg_version`, `pkg_source`, `pkg_shasum`
3. Add `.hab-plan-config.toml` (copy from a sibling package)
4. If your plan references a local patch file, ensure it is committed alongside `plan.sh`
5. If `docs/architecture.md` is updated to include your package, run `scripts/validate-arch-diagram.sh`
   to verify all paths resolve before opening a PR
