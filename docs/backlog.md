#  foundational-packages Walk trackBacklog 

Identified during the Walk methodology learning track (exercises 10).1
Each item is scoped to one PR and includes acceptance criteria and relevant code paths.

Items are ordered by risk (highest first).

---

## BACK- Fix golden snapshot to capture unquoted `pkg_name` values1 

**Type:** Bug / correctness  
**Risk:**  silent false-negative in contract test  Medium 
**Code path:** `scripts/contract-test-plan-schema.sh` lines 78, `scripts/golden/plan-names.txt`77

### Problem

The golden snapshot extraction uses:

```bash
grep -rh '^pkg_name="[^"]*"' "${REPO_ROOT}/linux"
```

This only matches **quoted** values (`pkg_name="curl"`). Seven plans use **unquoted** form
(`pkg_name=musl`, `pkg_name=node`, etc.) and are silently excluded from the snapshot:

| Missing from golden | File |
|---------------------|------|
| `musl` | `linux/development/libraries/musl/x86_64-linux/plan.sh` |
| `node` | `linux/development/interpreters/node/x86_64-linux/plan.sh` |
| `pkg-config` | `linux/development/tools/misc/pkg-config/plan.sh` |
| `protobuf-cpp` | `linux/development/libraries/protobuf-cpp/plan.sh` |
| `protobuf-rust` | `linux/development/libraries/protobuf-rust/plan.sh` |
| `python` | `linux/development/interpreters/python/plan.sh` |
| `raml2html` | `linux/tools/text/raml2html/plan.sh` |

 1 grep) already handles both forms correctly. Only the
golden extraction lags behind.

### Fix

Replace the grep in the golden extraction block with the same broad pattern used in schema
checking:

```bash
grep -rh '^pkg_name\s*=\s*"?[^"[:space:]]+"?' "${REPO_ROOT}/linux" \
  | sed 's/pkg_name\s*=\s*"*\([^"[:space:]]*\)"*/\1/' \
  | sort -u
```

Then regenerate: `bash scripts/contract-test-plan-schema.sh --update-golden`

### Acceptance criteria

- [ ] Golden file includes all 197 linux `pkg_name` values (was 190)
- [ ] `bash scripts/contract-test-plan-schema.sh` exits 0 with updated golden
- [ ] `ci-soft-gate.sh` plan count drift drops from 3% to 0%
- [ ] No regex change needed in schema-checking path (already correct)

### Dependencies

 self-contained change to `scripts/contract-test-plan-schema.sh` and `scripts/golden/plan-names.txt`.None 

---

## BACK- Pin `gitleaks/gitleaks-action` to an explicit SHA or patch tag2 

**Type:** Security / supply-chain  
**Risk:**  floating `@v2` tag means the action could be updated silently  Medium 
**Code path:** `.github/workflows/ci-secret-scanning.yaml` line 19

### Problem

```yaml
uses: gitleaks/gitleaks-action@v2   # floating major tag
```

All other actions in this repo were pinned to explicit `@vMAJOR.MINOR.PATCH` tags
(exercise 7). The gitleaks action was missed.

### Fix

```bash
# Find latest v2 patch
curl -s https://api.github.com/repos/gitleaks/gitleaks-action/releases?per_page=10 \
  | grep tag_name | grep v2
```

Update `.github/workflows/ci-secret-scanning.yaml` to the latest v2.x.y tag.
Add gitleaks-action to `.github/dependabot.yml` so future patches are automated.

### Acceptance criteria

- [ ] `gitleaks/gitleaks-action` pinned to explicit `@v2.x.y`
- [ ] `.github/dependabot.yml` covers `gitleaks/gitleaks-action`
- [ ] Secret scan CI job still runs and exits 0

### Dependencies

Depends on BACK-1 being done first if golden changes affect the scan (no hard dependency).

---

## BACK- Auto-discover wrapper pairs instead of hardcoding them3 

**Type:** Maintainability  
**Risk:** Low- new wrapper files added without updating the parity list are silently unchecked  Medium 
**Code path:** `scripts/check-wrapper-parity.sh` lines 60, `scripts/ci-soft-gate.sh` lines 906829

### Problem

Both `check-wrapper-parity.sh` and `ci-soft-gate.sh` contain **hardcoded lists** of wrapper
pairs. Currently 12 wrapper files exist across 3 types:

```
6  ld-wrapper.sh
4  cc-wrapper.sh
2  rustc-wrapper.sh
```

When a new package adding a wrapper is merged, the parity check will not cover it unless
the pair is manually added to both scripts.

### Fix

Replace hardcoded pairs with auto-discovery: find all `*-wrapper.sh` files, group by
filename, pick the `linux/development/` copy as reference, and diff against all others
(excluding known intentional variants via an exclusion list).

```bash
# Prototype: auto-discover all ld-wrapper.sh files
REFERENCE=$(find linux/development -name "ld-wrapper.sh" | head -1)
find linux -name "ld-wrapper.sh" ! -path "$REFERENCE" | while read copy; do
  diff -q "$REFERENCE" "$copy" || echo "DIFFER: $copy"
done
```

Known intentional variants to exclude:
- `linux/development/compilers/rust/glibc/x86_64-linux/ld-wrapper.sh` (simplified env var names)
- `linux/bootstrap/build-tools/cross-compiler/native-cross-gcc/x86_64-linux/cc-wrapper.sh` (extra HAB_CXX_STD headers)

### Acceptance criteria

- [ ] `check-wrapper-parity.sh` discovers pairs dynamically via `find`
- [ ] Exclusion list for intentional variants is documented in the script header
- [ ] Adding a new `ld-wrapper.sh` anywhere in `linux/` is automatically checked
- [ ] `ci-soft-gate.sh` uses the same discovery logic (or delegates to `check-wrapper-parity.sh`)
- [ ] All existing checks still pass

### Dependencies

None. Can be done independently of other items.

---

## BACK- Add BATS unit tests for the validation scripts4 

**Type:** Test coverage  
**Risk:**  currently zero test coverage for `scripts/*.sh` themselves  Low 
**Code path:** `scripts/validate-arch-diagram.sh`, `scripts/check-wrapper-parity.sh`, `scripts/contract-test-plan-schema.sh`

### Problem

The validation scripts are tested only by running them against the real repo. There are no
unit tests for:
- `die()` helper (should exit 1 with correct message)
- Missing-file detection in `validate-arch-diagram.sh`
- Schema failure reporting in `contract-test-plan-schema.sh` (missing field output)
- `ci-soft-gate.sh` warning threshold logic

BATS (Bash Automated Testing System) is already packaged in this repo at:
`linux/development/interpreters/bats/plan.sh` (`pkg_version="1.8.2"`)

### Fix

Create `scripts/tests/` directory with BATS test files:

```
scripts/tests/validate-arch-diagram.bats
scripts/tests/contract-test-plan-schema.bats
scripts/tests/ci-soft-gate.bats
```

Minimum test cases per script (one PR each to keep scope small):
- Happy path (all pass)
 exit 1 + correct error message
 correct warning/error

### Acceptance criteria

- [ ] At least 3 BATS test cases for `validate-arch-diagram.sh`
- [ ] Tests run with `bats scripts/tests/` (requires BATS installed locally)
- [ ] CI workflow extended with a `bats` step using the Ubuntu package (`apt-get install bats`)
- [ ] Tests cover at least one failure scenario (not just happy path)

### Dependencies

- BACK-3 should be complete first (auto-discovery simplifies testing wrapper logic)
- Requires `bats` available in CI runner (`apt-get install bats` on ubuntu-latest)

---

## BACK- Extend architecture diagram to cover bootstrap and Windows plans5 

**Type:** Documentation / architecture visibility  
**Risk:** Low  
**Code path:** `docs/architecture.md`, `scripts/validate-arch-diagram.sh`

### Problem

The current architecture diagram covers 10 nodes in the production linux path:

```
 curl
       
 .hart
```

It omits:
  the dependency chain is ~40 packages deepproduction) 
- Windows plans (18 packages in `windows/`)
- Cross-compilation toolchain (`build-tools-*` series)

The `path:` validation script supports any number of nodes, so adding them is purely a
documentation task.

### Fix

Add a third Mermaid diagram to `docs/architecture.md` showing:
 production/gcc`
 windows/tools/archivers/7zip`

Each new node needs a corresponding `path:` token for CI validation.

### Acceptance criteria

- [ ] At least one new Mermaid diagram added (bootstrap chain OR Windows)
- [ ] All new `path:` tokens point to real files
- [ ] `bash scripts/validate-arch-diagram.sh` exits 0 with expanded path count
- [ ] Architecture diagram renders correctly in GitHub Markdown preview

### Dependencies

None. Purely additive documentation.

---

## Dependency map

```
 independentBACK-1 (golden fix) 
 independentBACK-2 (gitleaks pin) 
 independentBACK-3 (wrapper auto-discovery) 
 (soft dep) depends on BACK-3 BACK-4 (BATS tests) 
 independentBACK-5 (arch diagram) 
```

 BACK-5

---

*Generated during Walk track exercise 11. Last updated: 2026-05-22.*
