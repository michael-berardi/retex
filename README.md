# Retex

Query a folder of plain Markdown notes like a database — in 4 milliseconds, with zero lock-in.

**413 KiB native binary.** **2.94 MiB peak RAM.** **4.17 ms warm recall across 500 notes.** **130 proved, 0 unproved** compile-time safety contracts in [Clack](https://github.com/michael-berardi/clack).

[Website](https://paretocybernetics.com/projects/retex/) · [Benchmarks](docs/guide.md#architecture--performance) · [Reference](docs/REFERENCE.md) · [Agent Memory](docs/AGENT-MEMORY.md) · [Releases](https://github.com/michael-berardi/retex/releases) · [Changelog](CHANGELOG.md)

Keep your notes in Git or iCloud. Query them by field, follow wiki-links, and give your coding agent searchable memory over MCP without importing a single file into a proprietary database.

## Benchmarks: Native Clack vs. Previous Swift Engine

500-note Markdown vault, Apple silicon, median of 8 runs (`clack/tests/test_retex_clack.sh`):

| Metric | Retex 1.12.1 (Clack) | Previous Swift 1.10.0 | Advantage |
|---|---:|---:|---:|
| Stripped binary | **413 KiB** | 1.84 MiB | **4.6× smaller** |
| Peak RSS | **2.94 MiB** | 10.27 MiB | **3.5× less RAM** |
| Startup latency | **2.62 ms** | 4.56 ms | **1.7× faster** |
| Warm structured query (500 notes) | **4.32 ms** | 12.58 ms | **2.9× faster** |
| Warm natural-language recall (500 notes) | **4.17 ms** | 15.32 ms | **3.7× faster** |

Cold query finishes in **8.41 ms** and cold recall in **8.81 ms**. Compiled with **130 proved, 0 unproved** compile-time contract obligations covering byte budgets, limits, and path confinement. [Full benchmarks and architecture](docs/guide.md#architecture--performance)

## Why Retex

- **Database queries over plain files:** Filter notes by `type`, `status`, tags, dates, or any YAML frontmatter field without importing into a database.
- **Token-budgeted recall with citations:** Ask in natural language and get the highest-signal notes with exact file paths, sized cleanly to fit an LLM context window.
- **Instant wiki-link graph traversal:** Inspect outbound links and backlinks across your entire vault from the CLI or MCP.
- **Optimistic-locked frontmatter edits:** Update fields programmatically without opening the file — Retex refreshes timestamps automatically and refuses conflicting writes if a file changed concurrently.
- **Structured AI agent memory:** Give coding agents durable, reviewable memory vaults for decisions, corrections, and facts stored as readable Markdown. [Agent memory guide](docs/AGENT-MEMORY.md)
- **Read-only by default over MCP:** Connect any MCP-compatible agent safely; writes stay disabled until you explicitly pass `--allow-write`.

## Install

Requires macOS 14+ (Apple silicon) or Linux (x86-64 / ARM).

```sh
curl -fsSL https://github.com/michael-berardi/retex/releases/latest/download/install.sh | sh
```

Re-run the same command to update, or see [build from source](docs/guide.md#build-from-source).

## First use

Initialize a vault, create a structured record, query it like a table, and search it in natural language:

```sh
retex init --vault ./demo-vault
retex create --vault ./demo-vault --type invoice --title "Example invoice" --set amount=120
retex query --vault ./demo-vault --type invoice
retex recall "invoice" --vault ./demo-vault
```

Attach Retex to any MCP-compatible AI agent (read-only by default; add `--allow-write` to permit edits):

```sh
retex mcp --vault ./demo-vault
```

## Compatibility and limitations

- Targets macOS Apple silicon and Linux (x86-64 / ARM); requires plain Markdown files with standard YAML frontmatter for structured queries.
- Benchmarks measure a 500-note local vault on Apple silicon; latency scales linearly with unindexed cold scans on very large vaults.

## Privacy

- Zero telemetry. Retex never uploads or syncs your notes anywhere.
- Indexing, querying, graph traversal, and agent memory run 100% locally on your files.
- When connected over MCP, any note returned to your AI agent is sent to that agent's model provider.
- Full details are in [PRIVACY.md](PRIVACY.md) and [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE). Built at [Pareto Cybernetics](https://paretocybernetics.com/projects/retex/).
