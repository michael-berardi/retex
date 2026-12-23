# Retex

Retex lets you search and query a folder of Markdown notes like a database. Your notes stay ordinary files.

[Website](https://paretocybernetics.com/projects/retex/) · [Reference](docs/REFERENCE.md) · [Releases](https://github.com/michael-berardi/retex/releases) · [Changelog](CHANGELOG.md)

As notes pile up, it gets hard to find anything. A database would solve that, but then your notes are locked inside it. Retex lets you search by type, tag or date, or ask in your own words, and your notes stay where they are. On a folder of 500 notes, a search takes [about a hundredth of a second](docs/guide.md#architecture--performance).

Use it from the terminal, or connect it to an AI agent so the agent can look things up in your notes. Agents can only read unless you allow them to write.

## Install

You need macOS 14 or newer on Apple silicon, or Linux on x86-64 or ARM.

```sh
curl -fsSL https://github.com/michael-berardi/retex/releases/latest/download/install.sh | sh
```

Run the same line again to update. To build Retex yourself, see the [guide](docs/guide.md#build-from-source).

## First use

This makes a folder of notes, which Retex calls a vault, adds an invoice and finds it again:

```sh
retex init --vault ./demo-vault
retex create --vault ./demo-vault --type invoice --title "Example invoice" --set amount=120
retex query --vault ./demo-vault --type invoice
retex recall "invoice" --vault ./demo-vault
```

## What it does

- **Finds records.** Filter notes by type, status, tag, date or any other property.
- **Answers questions.** Ask in your own words and get the best matching notes, with the file each one came from.
- **Follows links.** See what a note links to and what links back to it.
- **Edits safely.** Change a property without opening the file; Retex also updates the note's date. It can refuse the change if the file was edited in the meantime.
- **Remembers for agents.** Agents can keep facts, decisions and corrections in the vault. [Agent memory](docs/AGENT-MEMORY.md)

## Connect an agent

If your agent supports MCP, a common way to connect tools, give it this command in its settings:

```sh
retex mcp --vault ./demo-vault
```

Add `--allow-write` only if the agent should be able to change your notes.

## Speed

In a test with 500 notes, a search took about 9 milliseconds the first time and about 4 after that. Measured with Retex 1.12.1 on an Apple silicon Mac. [Details](docs/guide.md#architecture--performance)

## Privacy

- No telemetry, and Retex never sends your notes anywhere. An agent you connect passes what it reads to its model provider.
- Searching, linking and agent memory all work on local files.
- [PRIVACY.md](PRIVACY.md) and [SECURITY.md](SECURITY.md) have the details.

## License

[MIT](LICENSE). Retex is part of [Pareto Cybernetics](https://paretocybernetics.com/projects/retex/).
