# Foundational Packages — Architecture

This document maps every conceptual layer to the actual `plan.sh` file that defines it.
All `path:` tokens below are verified by [`scripts/validate-arch-diagram.sh`](../scripts/validate-arch-diagram.sh)
on every CI run.

---

## Layer overview

```
Bootstrap (stage0 / stage1 / build-tools)
  └─ OS Layer  (kernel-headers, glibc, shadow, util-linux)
       └─ Compilers  (gcc, rust)
            └─ Core Libraries  (zlib, openssl, cacerts)
                 └─ Networking Tools  (curl, wget, openssh)
                      └─ Habitat Runtime  (hab-plan-build, hab-sup, hab-studio, hab-backline)
```

---

## Dependency-flow diagram

Each node label contains the package name and its canonical `path:` in this repo.

```mermaid
flowchart TD
    BS0["bootstrap/stage0/glibc\npath: linux/bootstrap/stage0/glibc/plan.sh"]
    GLIBC["glibc\npath: linux/development/libraries/glibc/plan.sh"]
    CACERTS["cacerts\npath: linux/data/cacerts/plan.sh"]
    GCC["gcc-base 14\npath: linux/development/compilers/gcc/14/base/x86_64-linux/plan.sh"]
    ZLIB["zlib\npath: linux/development/libraries/zlib/glibc/plan.sh"]
    OPENSSL["openssl\npath: linux/development/libraries/openssl/glibc/x86_64-linux/plan.sh"]
    CURL["curl\npath: linux/tools/networking/curl/plan.sh"]
    HABSUP["hab-sup\npath: linux/tools/habitat/hab-sup/plan.sh"]
    HABBACK["hab-backline\npath: linux/tools/habitat/hab-backline/plan.sh"]

    BS0     -->|bootstraps| GLIBC
    GLIBC   -->|runtime dep| GCC
    GLIBC   -->|runtime dep| ZLIB
    GLIBC   -->|runtime dep| OPENSSL
    CACERTS -->|TLS trust store| OPENSSL
    OPENSSL -->|TLS + crypto| CURL
    ZLIB    -->|compression| CURL
    GLIBC   -->|runtime dep| HABSUP
    CURL    -->|HTTP client for plan downloads| HABBACK
```

---

## Data-flow diagram

Shows how a package travels from upstream source to a distributable Hart artifact.

```mermaid
flowchart LR
    SRC["Upstream Source\n(tarball / git tag)"]
    HPB["hab-plan-build\npath: linux/tools/habitat/hab-plan-build/plan.sh"]
    DEPS["Runtime deps\nresolved from Builder depot"]
    BUILD["Build sandbox\n(hab-studio)"]
    HART["Hart artifact\n(*.hart)"]
    DEPOT["Builder Depot\n/ Artifact store"]

    SRC   -->|downloaded by| HPB
    DEPS  -->|injected into| BUILD
    HPB   -->|orchestrates| BUILD
    BUILD -->|produces| HART
    HART  -->|uploaded to| DEPOT
```

---

## Node → file path index

| Package | File path |
|---------|-----------|
| `bootstrap/stage0/glibc` | `linux/bootstrap/stage0/glibc/plan.sh` |
| `glibc` | `linux/development/libraries/glibc/plan.sh` |
| `cacerts` | `linux/data/cacerts/plan.sh` |
| `gcc-base` | `linux/development/compilers/gcc/14/base/x86_64-linux/plan.sh` |
| `zlib` | `linux/development/libraries/zlib/glibc/plan.sh` |
| `openssl` | `linux/development/libraries/openssl/glibc/x86_64-linux/plan.sh` |
| `curl` | `linux/tools/networking/curl/plan.sh` |
| `hab-plan-build` | `linux/tools/habitat/hab-plan-build/plan.sh` |
| `hab-sup` | `linux/tools/habitat/hab-sup/plan.sh` |
| `hab-backline` | `linux/tools/habitat/hab-backline/plan.sh` |

---

## Key dependency flows (prose)

### `glibc → openssl → curl`

- **glibc** (`linux/development/libraries/glibc/plan.sh`) provides the C runtime. Both `openssl`
  and `curl` declare `core/glibc` in their `pkg_deps`.
- **openssl** (`linux/development/libraries/openssl/glibc/x86_64-linux/plan.sh`) provides TLS and
  crypto primitives; it also requires `core/cacerts` for the trust store.
- **curl** (`linux/tools/networking/curl/plan.sh`) is the HTTP/HTTPS client used by `hab-plan-build`
  to fetch source tarballs and communicate with the Builder depot.

### Bootstrap chain

`linux/bootstrap/stage0/glibc/plan.sh` is the seed C library used during cross-compilation.
Once the full toolchain exists it is superseded by the production
`linux/development/libraries/glibc/plan.sh`.

---

*Run `scripts/validate-arch-diagram.sh` to confirm every path above still exists in the repo.*
