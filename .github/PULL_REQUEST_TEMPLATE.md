## Summary

<!-- One paragraph: what changed, why, and the scope. -->

## Review focus

<!-- List the 2-3 highest-risk areas a reviewer should spend time on. -->

1. **Risk area  description and how to verify1** 
2. **Risk area  description and how to verify2** 
3. **Risk area  description and how to verify3** 

## Verification steps

```bash
# Run these locally before approving:

bash scripts/tests/test-retry.sh
bash scripts/tests/test-refresh-arch-diagram.sh
bash scripts/tests/test-contract-test-plan-schema.sh

bash scripts/validate-arch-diagram.sh
bash scripts/check-wrapper-parity.sh
bash scripts/contract-test-plan-schema.sh

# Structured log output (optional)
EMIT_LOG=1 bash scripts/validate-arch-diagram.sh 2>/dev/null | grep '^{'
EMIT_LOG=1 bash scripts/check-wrapper-parity.sh  2>/dev/null | grep '^{'
```

Expected: all checks exit 0, all tests show `0 failed`.

## AI / simulated review checklist

See `docs/review-checklist.md` for the full checklist.
Completed items are recorded in the checklist and responses documented below.

| Category | Finding | Response |
|----------|---------|----------|
| Correctness | | |
| Test coverage | | |
| Security | | |
| Performance | | |
| Documentation | | |

## Changes by file

| File | Change | Risk |
|------|--------|------|
| | | |

## Before/after evidence

<!-- Paste test output, timing, or metric comparisons here. -->

```
Before:

After:
```

## Rollback

```bash
# Targeted rollback for this commit:
git revert <commit-sha>

# Or restore specific files:
git checkout HEAD~1 -- <file>
```

---
Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>
