# foundational-packages

A collection of [Chef Habitat](https://www.habitat.sh/) build plans for foundational open-source packages,
organised by platform (`linux/`, `windows/`) and category (compilers, libraries, tools, …).

## Documentation

| Document | Purpose |
|----------|---------|
| [`docs/architecture.md`](docs/architecture.md) | Architecture diagram — maps conceptual nodes to real file paths |
| [`docs/onboarding-walk.md`](docs/onboarding-walk.md) | **Start here** — paste into Copilot Chat to get oriented; describes the Walk workflow |
| [`CONTRIBUTING.md`](CONTRIBUTING.md) | How to add packages, run local checks, branching strategy, and PR expectations |
| [`SECURITY.md`](SECURITY.md) | Vulnerability reporting, secret scanning process, and known remediations |
| [`docs/backlog.md`](docs/backlog.md) | Future work — 5 backlog items with acceptance criteria and code path links |

## Testing and coverage

This repo contains **no standalone test framework** — see [`CONTRIBUTING.md`](CONTRIBUTING.md#testing-and-coverage)
for a full explanation of why and what is planned.

The one locally-runnable check validates that every path referenced in the architecture diagram exists:

```bash
bash scripts/validate-arch-diagram.sh
# All 10 paths verified ✓
```

This check also runs in CI on every PR that touches `docs/` or the script
([`ci-architecture-validation`](.github/workflows/ci-architecture-validation.yaml)).

| Check | Coverage |
|-------|----------|
| Architecture diagram path validation | 10/10 paths — **100%** |
| Plan `do_check()` hooks | Run inside Habitat build sandbox only (not standalone) |