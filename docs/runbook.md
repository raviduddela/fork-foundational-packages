# Ops Runbook -- foundational-packages scripts subsystem

This runbook covers the resilience patterns, tuning parameters, and escalation
procedures for the CI scripts under `scripts/`.

---

## Resilience helper: `retry.sh`

Two functions sourced by scripts that call external or slow operations:

| Function | Purpose | Default timeout |
|----------|---------|----------------|
| `retry_with_backoff` | Retry a command N times with exponential backoff | N/A |
| `with_timeout` | Terminate a command after N seconds; return exit 124 | `TIMEOUT_DEFAULT_S=30` |

### Where applied

| Script | Guarded call | Default timeout |
|--------|-------------|----------------|
| `validate-arch-diagram.sh` | `grep` path extraction | 10 s |
| `check-wrapper-parity.sh` | `diff` per wrapper pair | 5 s |
| `ci-soft-gate.sh` | `find linux/ \| wc -l` | 30 s |

---

## Tuning parameters

### retry_with_backoff

| Env var | Default | Effect |
|---------|---------|--------|
| `RETRY_MAX` | `3` | Max attempts before giving up |
| `RETRY_INITIAL_DELAY` | `2` | Seconds after first failure |
| `RETRY_MAX_DELAY` | `16` | Cap on inter-attempt sleep |
| `RETRY_SLEEP_CMD` | `sleep` | Override to `:` (no-op) in tests |

```bash
# Increase retries for flaky network environments:
RETRY_MAX=5 RETRY_INITIAL_DELAY=5 RETRY_MAX_DELAY=60 bash scripts/ci-observe.sh

# Rollback: unset vars -- script defaults are restored automatically
unset RETRY_MAX RETRY_INITIAL_DELAY RETRY_MAX_DELAY
```

### with_timeout

| Env var | Default | Effect |
|---------|---------|--------|
| `TIMEOUT_DEFAULT_S` | Per-script (30/10/5) | Seconds before SIGTERM is sent |

```bash
# Extend timeout for slow NFS mounts:
TIMEOUT_DEFAULT_S=120 bash scripts/ci-soft-gate.sh

# Reduce for local fast filesystems:
TIMEOUT_DEFAULT_S=3 bash scripts/validate-arch-diagram.sh

# Rollback: unset var -- script-local default takes effect
unset TIMEOUT_DEFAULT_S
```

---

## Failure scenarios and responses

### validate-arch-diagram.sh -- 'no path: tokens found'

**Cause:** grep timed out OR `docs/architecture.md` has no `path:` tokens.

```bash
grep -c 'path:' docs/architecture.md        # check token count
TIMEOUT_DEFAULT_S=60 bash scripts/validate-arch-diagram.sh  # extended run
df -h && mount | grep nfs                   # check filesystem health
```

### check-wrapper-parity.sh -- TIMEOUT on diff

**Cause:** `diff` hung on a slow/unavailable mount; `with_timeout` returns 124.

```bash
TIMEOUT_DEFAULT_S=30 bash scripts/check-wrapper-parity.sh
diff linux/development/tools/misc/binutils/ld-wrapper.sh \
     linux/bootstrap/stage0/binutils/ld-wrapper.sh
```

### ci-soft-gate.sh -- 'Plan count: find timed out'

**Cause:** `find linux/ -name plan.sh | wc -l` timed out.
Advisory mode (default) exits 0; drift calculation is skipped.

```bash
time find linux/ -name plan.sh | wc -l      # manual diagnosis
TIMEOUT_DEFAULT_S=120 bash scripts/ci-soft-gate.sh
```

---

## Rollback instructions

### Remove with_timeout from a single script

Replace `with_timeout N cmd` with the bare `cmd`.
Remove the `source scripts/retry.sh` line and `TIMEOUT_DEFAULT_S` initialisation.

### Remove retry.sh entirely

```bash
git rm scripts/retry.sh
git checkout scripts/ci-observe.sh scripts/validate-arch-diagram.sh \
  scripts/check-wrapper-parity.sh scripts/ci-soft-gate.sh
```

---

## Evidence: baseline vs. after resilience

| Call path | Before | After |
|-----------|--------|-------|
| `validate-arch-diagram.sh` grep | No timeout; hangs on slow FS | `with_timeout 10`; exit 124 on timeout |
| `check-wrapper-parity.sh` diff | No timeout | `with_timeout 5` per pair; TIMEOUT logged |
| `ci-soft-gate.sh` find+wc | No timeout; hangs indefinitely | `with_timeout 30`; advisory warn on timeout |

---

## Monitoring guidance

Set `EMIT_LOG=1` to get a JSON line on exit from each script.

```bash
EMIT_LOG=1 bash scripts/ci-observe.sh | grep '"status":"fail"'
```

*Last updated: 2026-05-22. Generated during Walk track exercise 15.*
