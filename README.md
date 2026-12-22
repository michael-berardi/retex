# Retex

[![Latest release](https://img.shields.io/github/v/release/michael-berardi/retex?style=flat-square&label=release)](https://github.com/michael-berardi/retex/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-green?style=flat-square)](LICENSE)
[![Built with Clack](https://img.shields.io/badge/built%20with-Clack%200.4.0-111111?style=flat-square)](https://github.com/michael-berardi/clack)
[![MCP server](https://img.shields.io/badge/MCP-server-6d28d9?style=flat-square)](#first-vault)

**Query a folder of plain Markdown like a database — native Clack CLI and read-only-by-default MCP server.**

Retex is a Markdown vault CLI for people and coding agents. Query notes and structured records, follow wiki links, manage typed agent memory, and edit frontmatter properties without locking your files into a proprietary database. Agents can consume deterministic `--lean` JSON or connect over the built-in, read-only-by-default stdio MCP server.

## Install

macOS 14+ on Apple silicon:

```sh
curl -fsSL https://github.com/michael-berardi/retex/releases/latest/download/install.sh | sh
```

The installer checks the archive's SHA-256 and Developer ID signature, puts the release in `~/.local/share/retex` and links `~/.local/bin/retex`, without sudo. Run it again to update; to remove, delete those two. The archive and `SHA256SUMS` are also on [GitHub Releases](https://github.com/michael-berardi/retex/releases/latest).

### Build from source

Requires [Clack 0.4.0+](https://github.com/michael-berardi/clack):

```sh
git clone https://github.com/michael-berardi/retex.git
cd retex
clack verify --strict clack
clack test clack
clack build --release -o clack/build/retex clack
```

## First vault

```sh
retex init --vault ./demo-vault --lean
retex create --vault ./demo-vault --type invoice --title "Example invoice" --set amount=120 --lean
retex query --vault ./demo-vault --type invoice --lean
retex recall "invoice" --vault ./demo-vault --budget 12000 --lean
retex doctor --vault ./demo-vault --strict --lean
retex mcp --vault ./demo-vault
```

`retex mcp` serves JSON-RPC 2.0 over stdio and is read-only by default; mutations require `--allow-write`. `--lean` emits compact deterministic JSON. Recall budgets strictly bound UTF-8 output bytes.

## Architecture & Performance

Retex is written in [Clack](https://github.com/michael-berardi/clack) (`clack/src/`) because Markdown vault queries, recall budgeting, and MCP serving benefit directly from native compilation, predictable memory usage, and compile-time contract checks (`132 proved, 0 unproved` obligations covering byte budgets, limits, and path confinement).

Measured on Apple Silicon (500-note vault, median of 8 runs via `clack/tests/test_retex_clack.sh`):

| Metric | Retex 1.12.1 (Clack) | Previous Swift 1.10.0 | Improvement |
|---|---:|---:|---:|
| Stripped binary | **413 KiB** | 1.84 MiB | **5.2× smaller** |
| Peak RSS | **2.94 MiB** | 10.27 MiB | **3.4× lower** |
| Startup | **2.62 ms** | 4.56 ms | **1.6× faster** |
| Cold query (500 notes) | **8.41 ms** | 12.75 ms | **1.2× faster** |
| Cold recall (500 notes) | **8.81 ms** | 14.97 ms | **1.4× faster** |
| Warm query (500 notes) | **4.32 ms** | 12.58 ms | **2.7× faster** |
| Warm recall (500 notes) | **4.17 ms** | 15.32 ms | **3.4× faster** |

## Privacy & Integrity

- **Local-only, zero telemetry:** All indexing, search, recall, and memory operations stay on disk. See [`PRIVACY.md`](PRIVACY.md) and [`SECURITY.md`](SECURITY.md).
- **Clone-first verification:** Always verify candidate builds against temporary vault clones before touching live vaults.

## License

MIT — see [`LICENSE`](LICENSE).
