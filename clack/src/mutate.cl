use yaml::*;
use core::*;
use store::*;
use util::*;

pub fn folder(root: &str, typ: &str) -> String {
    for rec in items(json_get(config(root), "recordTypes")) {
        if json_get(rec.as_str(), "name") == typ {
            let dir = json_get(rec.as_str(), "folder");
            if dir.len()>0 {
                return dir;
            }
        }
    }
    if typ == "deal" {
        return "Deals".to_string();
    }
    if typ == "task" {
        return "Tasks".to_string();
    }
    if typ == "contact" {
        return "Contacts".to_string();
    }
    if typ == "agent-run" {
        return "Agent Runs".to_string();
    }
    "Notes".to_string()
}

pub fn slug(title: &str) -> String {
    let text = title.to_ascii_lowercase();
    let mut out = String::new ();
    for i in 0..text.len() {
        let c = text[i];
        if (c >= 97 && c <= 122) || (c >= 48 && c <= 57) {
            out.push_str(text.slice(i, i + 1));
        }
        else if out.len()>0 && !out.ends_with("-") {
            out.push_str("-");
        }
        if out.len() >= 80 {
            break;
        }
    }
    if out.len() == 0 {
        return "note".to_string();
    }
    if out.ends_with("-") {
        return out.slice(0, out.len() - 1);
    } out
}

pub fn locate(root: &str, notes: &Vec<Vec<String >>, target: &str) -> i64 {
    if target.len() == 0 || !clean(target) {
        return -1;
    }
    let mut rel = target.to_string();
    let absolute = target.starts_with("/");
    if absolute {
        if !target.starts_with(format!("{}/", root)) {
            return -1;
        }
        rel = target.slice(root.len() + 1, target.len());
    }
    let alias = !absolute && safe(target);
    let mut idx = -1;
    let mut matches = 0;
    for i in 0..notes.len() {
        let n: Vec<String> = notes[i].clone();
        // Only an exact scanned path can resolve an absolute argument. Never
        // let an arbitrary frontmatter id redirect it, even on a collision.
        if rel == get(&n, "@rel") {
            return i as i64;
        }
        if alias && (target == get(&n, "id") || target == get(&n, "key")) {
            idx = i as i64;
            matches = matches + 1;
        }
    }
    if matches == 1 {
        return idx;
    } - 1
}

pub fn commit(root: &str, n: &Vec<String>, expected: &str) -> String {
    let rel = get(n, "@rel");
    let path = path_join(root, rel.as_str());
    if !safe(rel.as_str()) || !rel.ends_with(".md") || !confined(root, rel.as_str()) {
        return failure("unsafe path");
    }
    if init_vault(root, false).starts_with("!") || !mkdir(std::path::parent(path.as_str())) {
        return failure("cannot prepare vault");
    }
    let exists = std::fs::exists(path.as_str());
    let mut old = String::new ();
    if exists {
        let r = std::fs::read_to_string(path.as_str());
        if r.is_err() {
            return failure("cannot read note");
        } old = r.unwrap();
        let actual = hash(old.as_str());
        if actual != get(n, "@hash") || (expected.len()>0 && expected != actual) {
            return failure("stale write: content hash mismatch");
        }
    } else if get(n, "@hash").len()>0 || expected.len()>0 {
        return failure("stale write: missing record");
    }
    let text = render(n);
    let after = parse_note(rel.as_str(), text.as_str());
    if get(&after, "@error").len()>0 {
        return failure("invalid frontmatter");
    }
    let history = path_join(root, ".retex/undo/clack");
    let snap = path_join(history.as_str(), format!("{}-{}.json", std::time::unix_ms(), std::time::monotonic_ns()));
    let data = format!("{{\"path\":{},\"before\":{},\"exists\":{},\"hash\":{}}}", q(rel.as_str()), q(old.as_str()), exists, q(hash(text.as_str())));
    if !writefile(snap.as_str(), data.as_str()) {
        return failure("cannot snapshot");
    }
    if !writefile(path.as_str(), text.as_str()) {
        std::fs::remove_file(snap.as_str());
        return failure("cannot write note");
    }
    detail(root, &after, "write")
}

pub fn undo(root: &str, target: &str, expected: &str) -> String {
    let history = path_join(root, ".retex/undo/clack");
    let entries = std::fs::read_dir(history.as_str());
    if entries.is_err() {
        return failure("no undo history");
    }
    let mut names: Vec<String> = entries.unwrap();
    sorted(&mut names);
    let mut i = names.len() as i64;
    while i>0 {
        i = i - 1;
        let name = names[i].clone();
        if !name.ends_with(".json") {
            continue;
        }
        let snap = path_join(history.as_str(), name.as_str());
        if std::fs::canonicalize(snap.as_str()) != snap {
            return failure("unsafe snapshot");
        }
        let state = pairs(readfile(snap.as_str()));
        let rel = get(&state, "path");
        if !safe(rel.as_str()) || !rel.ends_with(".md") || !confined(root, rel.as_str()) {
            return failure("unsafe snapshot path");
        }
        let path = path_join(root, rel.as_str());
        let curr = readfile(path.as_str());
        let n = parse_note(rel.as_str(), curr.as_str());
        if target.len()>0 && target != path && target != rel && target != get(&n, "id") {
            continue;
        }
        let actual = hash(curr.as_str());
        if actual != get(&state, "hash") || (expected.len()>0 && expected != actual) {
            return failure("stale undo: hash mismatch");
        }
        let mut result = format!("{{\"removed\":{}}}", q(rel.as_str()));
        if get(&state, "exists") == "true" {
            let before = get(&state, "before");
            if !writefile(path.as_str(), before.as_str()) {
                return failure("restore failed");
            }
            let restored = parse_note(rel.as_str(), before.as_str());
            result = detail(root, &restored, "write");
        } else if std::fs::remove_file(path.as_str()).is_err() {
            return failure("remove failed");
        }
        if std::fs::remove_file(snap.as_str()).is_err() {
            return failure("cannot remove snapshot");
        }
        return result;
    }
    failure("no undo history")
}

pub fn mutate(root: &str, notes: &Vec<Vec<String >>, cmd: &str, args: &Vec<String>) -> String {
    let target = get(args, "target");
    let expected = get(args, "if-hash");
    if cmd == "undo" {
        return undo(root, target.as_str(), expected.as_str());
    }
    let mut n = fields();
    if cmd != "create" {
        let idx = locate(root, notes, target.as_str());
        if idx<0 {
            return failure("note not found or ambiguous");
        }
        n = notes[idx].clone();
        if get(&n, "type") == "memory" {
            return failure("use memory commands for typed records");
        }
    }
    if cmd == "archive" {
        put(&mut n, "archived", "true");
    }
    else if cmd == "move" {
        let status = get(args, "status");
        if status.len() == 0 {
            return failure("missing status");
        } put(&mut n, "status", status.as_str());
    } else {
        let updates = get(args, "set");
        if cmd == "set" && updates.len() == 0 {
            return failure("missing --set key=value");
        }
        for pair in updates.split("\n") {
            if pair.len() == 0 {
                continue;
            }
            let k = head(pair.as_str(), "=");
            let v = tail(pair.as_str(), "=");
            if !valid_key(k.as_str()) || !pair.contains("=") || k == "id" && cmd != "create" {
                return failure("invalid property");
            }
            put(&mut n, k.as_str(), v.as_str());
        }
        if cmd == "create" {
            for k in "title status type id".split(" ") {
                let value = get(args, k.as_str());
                if value.len()>0 {
                    put(&mut n, k.as_str(), value.as_str());
                }
            }
            let title = get(&n, "title").trim_ascii();
            if title.len() == 0 || title.contains("\n") {
                return failure("invalid title");
            }
            let typ = opt(&n, "type", "note");
            let dir = opt(args, "folder", folder(root, typ.as_str()));
            if !safe(dir.as_str()) || dir.to_ascii_lowercase().starts_with("memory/") || dir.to_ascii_lowercase() == "memory" || !confined(root, dir.as_str()) {
                return failure("unsafe folder");
            }
            let base = path_join(dir.as_str(), slug(title.as_str()));
            let mut rel = format!("{}.md", base);
            let mut count = 1;
            while std::fs::exists(path_join(root, rel.as_str())) {
                count = count + 1;
                rel = format!("{}-{}.md", base, count);
            }
            let id = opt(&n, "id", prefix(hash(format!("{}:{}", rel, std::time::monotonic_ns())), 20));
            if !safe(id.as_str()) || locate(root, notes, id.as_str()) >= 0 {
                return failure("invalid or duplicate id");
            }
            put(&mut n, "id", id.as_str());
            put(&mut n, "type", typ.as_str());
            put(&mut n, "@rel", rel.as_str());
            put(&mut n, "title", title.as_str());
            if get(&n, "status").len() == 0 {
                put(&mut n, "status", "Inbox");
            }
            if get(args, "tag").len()>0 {
                put(&mut n, "tags", get(args, "tag"));
            }
            put(&mut n, "created", today());
            put(&mut n, "@body", opt(args, "body", format!("# {}", title)));
        }
    }
    if get(&n, "type") == "memory" {
        return failure("use memory propose");
    }
    put(&mut n, "updated", today());
    commit(root, &n, expected.as_str())
}
