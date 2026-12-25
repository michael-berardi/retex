use core::*;
use util::*;
use store::*;
use query::*;
use app::*;

fn usage() {
    println!("retex 1.12.11 — local Markdown vaults\nUsage: retex COMMAND --vault DIR [OPTIONS]\n  init | create --title TITLE [--body TEXT] [--set k=v]\n  list | count | query | search QUERY [--ranked] | recall QUERY [--budget BYTES]\n  show/read PATH-OR-ID | links ID | set ID --set k=v | move ID STATUS | archive ID | undo [ID]\n  board [--view NAME] | views | schema | vocabulary | doctor [--strict]\n  memory init|context|recall|propose|promote|reject|stale|retire|review|show|cite|doctor\n    context/recall: --harness NAME --heading TEXT --scope SCOPE --include-proposed --budget BYTES\n  mcp [--allow-write]\nOptions: --type T --status S --tag T --where k=v --on-or-before k=DATE\n  --on-or-after k=DATE --all --limit N --if-hash SHA256 --lean --json --raw-json");
}

fn fail(msg: &str) {
    eprintln!("retex: {}", msg);
    std::process::exit(1);
}

fn parse_options(argv: &Vec<String>, args: &mut Vec<String>, pos: &mut Vec<String>) {
    let mut i = 1;
    while i<(argv.len() as i64) {
        let word = argv[i].clone();
        i = i + 1;
        if word == "--help" || word == "-h" {
            usage();
            std::process::exit(0);
            return;
        }
        // `retex version` is the bare number: `retex update` of 1.10 and
        // older compares it with the release before it installs a new copy.
        if word == "version" && pos.len() == 0 {
            println!("1.12.11");
            std::process::exit(0);
            return;
        }
        if word == "update" && pos.len() == 0 {
            fail("this version has no update command. To update, run the install command from the README again");
            return;
        }
        if word == "--version" {
            println!("retex 1.12.11");
            std::process::exit(0);
            return;
        }
        if !word.starts_with("--") {
            pos.push(word);
            continue;
        }
        let k = word.slice(2, word.len());
        if k == "json" && i<(argv.len() as i64) && argv[i].trim_ascii().starts_with("{") {
            put(&mut *args, "record", argv[i].as_str());
            i = i + 1;
            continue;
        }
        if has("lean raw-json json all ranked strict allow-write operator-approved include-proposed", k.as_str()) {
            put(&mut *args, k.as_str(), "true");
            continue;
        }
        if i >= (argv.len() as i64) {
            fail(format!("missing value for {}", word));
            return;
        }
        let v = argv[i].clone();
        i = i + 1;
        if has("set where on-or-before on-or-after", k.as_str()) {
            append(&mut *args, k.as_str(), v.as_str(), "\n");
        }
        else if k == "tag" {
            append(&mut *args, "tag", v.as_str(), ",");
        }
        else if k == "evidence" {
            append(&mut *args, "evidence", v.as_str(), ";");
        }
        else if has("vault id folder title body type status budget limit if-hash view op key kind record confidence certainty project harness heading scope source-harness verified-by confirmation", k.as_str()) {
            if has("source-harness verified-by", k.as_str()) {
                put(&mut *args, k.replace("-", "_"), v.as_str());
            } else {
                put(&mut *args, k.as_str(), v.as_str());
            }
        } else {
            fail(format!("unknown option {}", word));
            return;
        }
    }
}

pub fn cli() {
    private_files();
    let argv: Vec<String> = std::env::args();
    let mut args = fields();
    let mut pos = fields();
    parse_options(&argv, &mut args, &mut pos);
    if pos.len() == 0 {
        usage();
        std::process::exit(0);
        return;
    }
    let mut cmd = pos[0].clone();
    let mut index = 1;
    if cmd == "memory" {
        if pos.len()<2 {
            usage();
            std::process::exit(0);
            return;
        } cmd = format!("memory-{}", pos[1]);
        index = 2;
    }
    if index<(pos.len() as i64) {
        if has("search recall memory-recall", cmd.as_str()) {
            put(&mut args, "query", pos[index].as_str());
        }
        else {
            put(&mut args, "target", pos[index].as_str());
        } index = index + 1;
    }
    while index<(pos.len() as i64) {
        if cmd == "move" {
            put(&mut args, "status", pos[index].as_str());
        }
        else if cmd == "set" {
            append(&mut args, "set", pos[index].as_str(), "\n");
        }
        else {
            fail("unexpected argument");
            return;
        } index = index + 1;
    }
    output(cmd, args);
}

fn output(cmd: String, mut args: Vec<String>) {
    let vault = get(&args, "vault");
    if vault.len() == 0 {
        if !has("init list count query search recall show read links create set move archive undo board views schema stats vocabulary doctor mcp memory-init memory-context memory-recall memory-propose memory-promote memory-reject memory-stale memory-retire memory-review memory-show memory-cite memory-doctor", cmd.as_str()) {
            fail(format!("unknown command {}. retex --help lists the commands", cmd.replace("memory-", "memory ")));
            return;
        }
        fail("--vault PATH is required");
        return;
    }
    if has("init memory-init", cmd.as_str()) && !mkdir(vault.as_str()) {
        fail("cannot initialize vault");
        return;
    }
    let root = std::fs::canonicalize(vault.as_str());
    if cmd == "mcp" {
        mcp::serve(root.as_str(), get(&args, "allow-write") == "true");
        return;
    }
    // A caller may use a noncanonical vault spelling (notably /tmp on macOS).
    let target = get(&args, "target");
    if vault != root && target.starts_with(format!("{}/", vault)) {
        put(&mut args, "target", format!("{}{}", root, target.slice(vault.len(), target.len())));
    }
    let wrapped = get(&args, "lean") != "true" && (get(&args, "json") == "true" || get(&args, "raw-json") == "true");
    if wrapped {
        put(&mut args, "wrap", "true");
    }
    put(&mut args,"cli","true");
    let payload = dispatch(root.as_str(), cmd.as_str(), &args);
    if payload.starts_with("!") {
        fail(payload.slice(1, payload.len()));
        return;
    }
    if cmd == "memory-context" && !wrapped && get(&args, "lean") != "true" {
        print!("{}", json_get(payload.as_str(), "pack"));
        return;
    }
    let encoded = canonical(envelope(payload.as_str(), wrapped));
    if cmd.ends_with("recall") {
        if !fits(cap_bytes(&args), encoded.len() as i64, 1) {
            fail("recall exceeds byte budget");
            return;
        }
    }
    println!("{}", encoded);
    if cmd.ends_with("doctor") && get(&args, "strict") == "true" && json_get(payload.as_str(), "issues") != "[]" {
        std::process::exit(1);
    }
}
