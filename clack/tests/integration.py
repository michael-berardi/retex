"""Black-box CLI, streaming MCP and Swift comparison; no live vault discovery."""
import hashlib
import json
import os
from pathlib import Path
import select
import statistics
import subprocess as sp
import sys
import time

work, binary, swift = map(Path, sys.argv[1:])
vault = work / "vault"


def run(*args, root=vault, ok=True, mode="--lean"):
    command = [binary, *args, "--vault", root, mode]
    p = sp.run(command, capture_output=True, timeout=10)
    assert (p.returncode == 0 if ok else p.returncode == 1), (command, p)
    return p.stdout


def cli(*args, **kwargs):
    return json.loads(run(*args, **kwargs))


def canonical(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode()


assert sp.check_output([binary, "version"]) == sp.check_output([binary, "--version"]) == b"retex 1.12.0\n"
assert b"doctor" in sp.check_output([binary, "--help"])
cli("init")
config = vault / ".retex/config.json"
assert config.is_file()
config.write_text(json.dumps({
    "views": [{"name": "delivery", "type": "task", "properties": {"owner": "Sam"}}],
    "recordTypes": [{"name": "task", "folder": "Work/Tasks"}],
    "columns": [{"title": "Waiting", "statuses": ["Queue"]}]}))
a = cli("create", "--title", "Alpha", "--status", "Queue", "--type", "task", "--tag", "ui",
        "--tag", "issue", "--set", "owner=Sam", "--set", "due=2026-08-12", "--body", "rocket " + '👋é"\\\n' * 200)
key = a["id"]
file = Path(a["path"])
assert file.parent == vault / "Work/Tasks"
assert hashlib.sha256(file.read_bytes()).hexdigest() == a["contentHash"]
assert cli("read", key) == cli("show", a["path"]) == a
b = cli("create", "--title", "Delta", "--body", "rocket [[Alpha|the project]]")
c = cli("create", "--title", "Echo", "--body", "[[Delta]]")
assert len(cli("list")) == cli("count")["count"] == 3
assert len(cli("list", "--limit", "0")) == 1
for mode in ("--lean", "--raw-json", "--json"):
    data = run("query", mode=mode)
    assert data == run("query", mode=mode) == canonical(json.loads(data)) + b"\n"
    if mode != "--lean":
        assert json.loads(data) == {"ok": True, "schema_version": 1, "data": cli("query")}
filters = ["--type", "task", "--status", "Queue", "--tag", "issue", "--where", "owner=Sam",
           "--on-or-before", "due=2026-08-12", "--on-or-after", "due=2026-08-12"]
assert [n["id"] for n in cli("query", *filters)] == [key]
assert not cli("query", "--on-or-after", "due=2026-08-13")
assert not cli("query", "--on-or-before", "due=2026-08-11")
assert not cli("query", "--where", "owner=Max")
assert cli("search", "rocket Alpha", "--ranked")[0]["id"] == key
assert cli("search", "rocket Alpha") == []
for mode in ("--lean", "--json", "--raw-json"):
    for cap in (1, 256, 301, 512, 1024, 12000, 1000001):
        raw = run("recall", "rocket", "--budget", str(cap), mode=mode)
        value = json.loads(raw)
        result = value.get("data", value)
        assert len(raw) <= result["budgetBytes"] == max(256, min(1000000, cap))
        assert result["usedBytes"] == len(canonical(result["records"]))
        if cap >= 512:
            assert result["records"], result
assert len(run("recall", "🍎" * 500, "--budget", "256")) <= 256
assert cli("links", key)["backlinks"][0]["id"] == b["id"]
assert cli("links", b["id"])["outgoing"][0]["id"] == key
assert cli("links", c["id"])["outgoing"][0]["id"] == b["id"]
assert cli("views")[0]["name"] == "delivery"
assert cli("board", "--view", "delivery")["columns"][0]["cards"][0]["id"] == key
assert "due" in cli("schema")["discoveredProperties"]
assert "Alpha" in [x["term"] for x in cli("vocabulary")["terms"]]
changed = cli("set", key, "--set", "owner=Lin", "--if-hash", a["contentHash"])
assert changed["metadata"]["owner"] == "Lin"
run("set", key, "--set", "owner=Max", "--if-hash", a["contentHash"], ok=False)
assert cli("show", key) == changed
assert cli("move", key, "Won")["status"] == "Won"
assert cli("archive", key)["archived"]
assert len(cli("list")) == 2 and len(cli("list", "--all")) == 3
assert not cli("undo")["archived"]
assert cli("doctor", "--strict")["ok"]
# Two writers using the same snapshot must not both commit.
sha = cli("show", key)["contentHash"]
workers = [sp.Popen([binary, "set", key, "--set", "race=" + name, "--vault", vault, "--if-hash", sha],
                    stdout=sp.DEVNULL, stderr=sp.DEVNULL) for name in ("A", "B")]
assert sorted(w.wait(timeout=5) for w in workers) == [0, 1]
print("PASS CLI, filters, links, canonical JSON, UTF-8 budgets, hash conflicts, undo")

fixture = vault / "legacy.md"
fixture.write_text('---\ntitle: "Swift legacy"\ntags:\n  - old\n  - swift\nproject: Lumen\n---\n\n# test\n')
assert cli("show", "legacy.md")["tags"] == ["old", "swift"]
fixture.write_text("---\ntitle: 'Ship: now' # comment\nempty:\nparent:\n  title: nested\n  items:\n    - one\ntags: [one, 'two, three'] # note\nsummary: >-\n  alpha\n  beta\n---\nbody\n")
rich = cli("show", "legacy.md")
assert rich["title"] == "Ship: now" and rich["tags"] == ["one", "two, three"]
assert rich["metadata"]["summary"] == "alpha beta" and rich["metadata"]["empty"] == ""
assert cli("doctor", "--strict")["ok"]
for source, problem in [("---\ntitle: broken\n", "frontmatter"), ("---\nbad key\n---\n", "frontmatter"),
                        ("---\nid: " + key + "\n---\n", "duplicate"), ("[[Missing|alias]]", "broken link"),
                        ("---\nid: ../outside\n---\n", "unsafe")]:
    fixture.write_text(source)
    assert problem.encode() in run("doctor", "--strict", ok=False)
fixture.unlink()
outside = work / "outside"
outside.mkdir()
(vault / "portal").symlink_to(outside)
assert b"unsafe" in run("doctor", "--strict", ok=False)
(vault / "portal").unlink()
for path in ("../outside", str(outside), "hidden/../../outside", ".retex"):
    run("create", "--title", "Invalid", "--folder", path, ok=False)
assert not list(outside.iterdir()) and cli("doctor", "--strict")["ok"]
print("PASS strict doctor and path confinement")

mem = work / "memory"

def memory(*args):
    return cli("memory", *args, root=mem)

memory("init")
record = dict(key="global/deploy", kind="procedure", title="Deploy on Fridays", body="Check deployment logs.",
              evidence=["operator:2026-11-01"], confidence=0.9, certainty="observed", source_harness="test")
for invalid in ({"kind": "invalid"}, {"key": "../oops"}, {"evidence": []}, {"confidence": 2}):
    run("memory", "propose", "--json", json.dumps({**record, **invalid}), ok=False, root=mem)
mk = record["key"]
proposal = memory("propose", "--op", "add", "--json", json.dumps(record))
assert proposal["status"] == "proposed" and memory("review")[0]["key"] == mk
assert not memory("context")["records"] and not memory("recall", "deploy")["records"]
run("memory", "promote", mk, root=mem, ok=False)
assert memory("promote", mk, "--operator-approved", "--if-hash", proposal["hash"])["status"] == "active"
assert memory("context")["records"][0]["key"] == memory("recall", "deploy")["records"][0]["key"] == mk
assert memory("cite", mk)["cited"] == memory("show", mk)["cited"] == 1
assert memory("stale", mk, "--operator-approved")["status"] == "stale"
assert memory("retire", mk, "--operator-approved")["status"] == "retired"
record["key"] = "project-app/other"
memory("propose", "--op", "add", "--json", json.dumps(record))
assert memory("reject", record["key"], "--operator-approved")["status"] == "rejected"
assert memory("doctor", "--strict")["ok"] and not memory("review")
print("PASS typed memory and operator approval lifecycle")

read_tools = set("list_notes search_notes read_note query_records recall_context get_links get_schema get_stats get_board memory_context memory_recall memory_review".split())
write_tools = set("create_note set_property move_card archive_note memory_propose".split())
server_vault = work / "mcp"
cli("init", root=server_vault)
for writable in (False, True):
    cmd = [binary, "mcp", "--vault", server_vault] + (["--allow-write"] if writable else [])
    with sp.Popen(cmd, stdin=sp.PIPE, stdout=sp.PIPE) as server:
        def receive():
            assert select.select([server.stdout], [], [], 4)[0], "server did not flush"
            line = server.stdout.readline()
            assert line, "server exited"
            return json.loads(line)

        def send(method, params=None, request_id=1):
            request = dict(jsonrpc="2.0", method=method, params=params or {})
            if request_id is not None:
                request["id"] = request_id
            server.stdin.write(canonical(request) + b"\n")
            server.stdin.flush()
            if request_id is not None:
                reply = receive()
                assert reply["jsonrpc"] == "2.0" and reply["id"] == request_id, reply
                return reply

        def call(name, expect_error=False, **kwargs):
            reply = send("tools/call", dict(name=name, arguments=kwargs))
            if expect_error:
                assert "error" in reply, reply
                return
            assert "error" not in reply, reply
            return json.loads(reply["result"]["content"][0]["text"])

        server.stdin.write(b"{\n")
        server.stdin.flush()
        assert receive()["error"]["code"] == -32700
        initialized = send("initialize", {"protocolVersion": "2025-06-18"}, "id-1")["result"]
        assert initialized["protocolVersion"] == "2025-06-18" and initialized["serverInfo"]["version"] == "1.12.0"
        send("notifications/initialized", request_id=None)
        assert send("ping", request_id=0)["result"] == {}
        assert send("bogus")["error"]["code"] == -32601
        tools = send("tools/list")["result"]["tools"]
        assert {t["name"] for t in tools} == read_tools | (write_tools if writable else set())
        assert all(t["inputSchema"]["type"] == "object" for t in tools)
        if not writable:
            for tool in write_tools:
                call(tool, expect_error=True, title="Blocked", allow_write=True)
            assert not list(server_vault.rglob("*.md"))
        else:
            call("create_note", expect_error=True, title="Bad", folder="outside\0suffix")
            call("create_note", expect_error=True, title="Bad", folder="../outside")
            created = call("create_note", title="Saturn", body="ring explorer", type="task", set="owner=A;priority=high")
            note = call("read_note", path=created["created"])
            assert note["body"] == "ring explorer" and note["metadata"]["owner"] == "A"
            call("set_property", id=note["id"], key="owner", value="B", expected_hash=note["contentHash"])
            call("set_property", expect_error=True, path=note["path"], key="owner", value="C", expected_hash=note["contentHash"])
            assert call("read_note", id=note["id"])["metadata"]["owner"] == "B"
            assert call("recall_context", query="explorer", budget=512)["records"][0]["title"] == "Saturn"
            assert call("query_records", where={"owner": "B"})[0]["id"] == note["id"]
            assert call("move_card", id=note["id"], status="Won")["status"] == "Won"
            assert call("get_links", id=note["id"])["outgoing"] == []
            assert call("get_stats")["count"] == len(call("list_notes")) == len(call("search_notes", query="ring")) == 1
            assert "task" in call("get_schema")["recordTypes"] and call("get_board")["columns"]
            assert call("archive_note", path=note["path"])["archived"] and not call("list_notes")
            assert call("memory_propose", op="add", record=record)["status"] == "proposed"
            assert call("memory_review")[0]["key"] == record["key"]
            assert not call("memory_context")["records"] and not call("memory_recall", query="deploy")["records"]
        server.stdin.close()
        assert server.wait(timeout=4) == 0
print("PASS MCP handshake, notifications, ping, tool schemas, read-only denial and write round trips")

bench = work / "benchmark"
bench.mkdir()
for i in range(500):
    (bench / f"task-{i:03d}.md").write_text(
        f"---\nid: note-{i}\ntitle: Synthetic {i}\ntype: task\nstatus: Inbox\nowner: Team{i%5}\n"
        f"tags: [project, test]\n---\n\nSample rocket release number {i}.\n")
# End-to-end processes, identical inputs. Validate workloads, warm both binaries,
# alternate execution order, and report medians; measure RSS separately from time.
commands = {
    "startup": ["--version"],
    "query": ["query", "--type", "task", "--where", "owner=Team2", "--limit", "50", "--vault", bench, "--lean"],
    "recall": ["recall", "rocket", "--budget", "4096", "--vault", bench, "--lean"],
}
programs = [binary, swift]
for program in programs:
    assert len(json.loads(sp.check_output([program, *commands["query"]]))) == 50
    assert json.loads(sp.check_output([program, *commands["recall"]]))["records"]
    sp.check_output([program, "--version"])
commands.update({"cold-" + task: commands[task] for task in ("query", "recall")})
measurements = {(program, task): [] for program in programs for task in commands}
for iteration in range(8):
    for task, args in commands.items():
        for program in programs[::1 if iteration % 2 == 0 else -1]:
            if task.startswith("cold-"):
                os.environ["RETEX_CACHE"] = "0"
            else:
                os.environ.pop("RETEX_CACHE", None)
            start = time.perf_counter_ns()
            sp.run([program, *args], check=True, stdout=sp.DEVNULL)
            measurements[program, task].append((time.perf_counter_ns() - start) / 1e6)


os.environ.pop("RETEX_CACHE", None)

def peak_rss(program, args):
    if sys.platform == "darwin":
        proc = sp.run(["/usr/bin/time", "-l", program, *args], check=True, stdout=sp.DEVNULL, stderr=sp.PIPE)
        return next(int(line.split()[0]) for line in proc.stderr.splitlines() if b"maximum resident set size" in line)
    proc = sp.run(["/usr/bin/time", "-f", "%M", program, *args], check=True, stdout=sp.DEVNULL, stderr=sp.PIPE)
    return int(proc.stderr.strip()) * 1024


print("500 notes; median of 8 runs (ms), max RSS over startup/query/recall")
print("runtime  size(bytes)  peakRSS(bytes)   startup    query   recall  cold-query cold-recall")
for program in programs:
    name = "Clack" if program == binary else "Swift"
    rss = max(peak_rss(program, args) for args in commands.values())
    times = " ".join(f"{statistics.median(measurements[program, task]):8.3f}" for task in commands)
    print(f"{name:8} {program.stat().st_size:11} {rss:15}  {times}")
note = bench / "task-000.md"
before = note.stat()
note.write_text(note.read_text().replace("rocket", "planet"))
os.utime(note, ns=(before.st_atime_ns, before.st_mtime_ns))
assert b"note-0\"" not in sp.check_output([binary, *commands["recall"]])
print("PASS benchmark and same-size/mtime snapshot invalidation; 0 failures")
