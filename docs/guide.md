# Retex guide

The details behind the [README](../README.md). New versions are covered in [Updates](updates.md).

## Build from source

Requires [Clack 0.10.11+](https://github.com/michael-berardi/clack):

```sh
git clone https://github.com/michael-berardi/retex.git
cd retex
clack verify --strict clack
clack test clack
clack build --release -o clack/build/retex clack
```

Try a new build on a copy of your notes before you use it on the originals.

## Architecture & Performance

Retex is written in [Clack](https://github.com/michael-berardi/clack) (`clack/src/`) because Markdown vault queries, recall budgeting, and MCP serving benefit directly from native compilation, predictable memory usage, and compile-time contract checks (`130 proved, 0 unproved` obligations covering byte budgets, limits, and path confinement).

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
