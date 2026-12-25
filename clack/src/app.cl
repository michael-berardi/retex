use core::*;
use util::*;
use store::*;
use mutate::*;
use reports::*;
use memory::*;

// Select only from lstat-checked paths, never read the raw argument.
fn narrow(root: &str, target: &str, paths: &mut Vec<String>) {
    let mut rel = target.to_string();
    if target.starts_with(format!("{}/", root)) {
        rel = target.slice(root.len() + 1, target.len());
    }
    for i in 0..paths.len() {
        if paths[i] == rel {
            let mut one = fields();
            one.push(rel);
            *paths = one;
            return;
        }
    }
}

fn cached(cache: &str, key: &str) -> String {
    let mut saved = String::new ();
    if std::fs::is_file(cache) && std::fs::file_size(cache)<1000200 {
        saved = readfile(cache);
    }
    if saved.starts_with(format!("[\"{}\",\"", key)) && saved.len()>136 && saved.ends_with("]") {
        let result = saved.slice(135, saved.len() - 1);
        if hash(result.as_str()) == saved.slice(69, 133) {
            return result;
        }
    }
    String::new ()
}

pub fn execute(root: &str, cmd: &str, args: &Vec<String>, writing: bool) -> String {
    if !state_ok(root) {
        return failure("unsafe state path");
    }
    if cmd == "init" || cmd == "memory-init" {
        return init_vault(root, cmd == "memory-init");
    }
    let mut errors = fields();
    let mut notes: Vec<Vec<String >> = Vec::new ();
    let mut paths = fields();
    let snapshot = std::env::os() == "macos" && (cmd == "query" || cmd == "recall") && get(args, "cli") == "true" && std::env::var("RETEX_CACHE").unwrap_or("1") != "0";
    let mut linked = 0;
    let stamp = scan::enumerate(root, &mut paths, &mut errors, snapshot, &mut linked);
    if has("show read", cmd) {
        narrow(root, get(args, "target"), &mut paths);
    }
    let mut cache = String::new ();
    let mut key = String::new ();
    if stamp.len()>0 && paths.len() >= 128 && confined(root, ".retex/cache") {
        let rel = format!(".retex/cache/{}-1.12.11.json", cmd);
        if confined(root, rel.as_str()) {
            cache = path_join(root, rel.as_str());
            key = hash(format!("{}:{}:{}:{}", stamp, cmd, strings(args), hash(config(root))));
            let hit = cached(cache.as_str(), key.as_str());
            if hit.len()>0 { return hit; }
        }
    }
    scan::scan(root, &mut errors, &mut notes, cmd, writing, &paths);
    if cmd == "doctor" || cmd == "memory-doctor" {
        return doctor(root, &notes, &mut errors, cmd == "memory-doctor", (paths.len() as i64) + linked);
    }
    if writing && errors.len()>0 {
        return failure(errors.join("; "));
    }
    if has("show read links", cmd) {
        let idx = locate(root, &notes, get(args, "target"));
        if idx<0 {
            return failure("note not found or ambiguous");
        }
        if cmd == "links" {
            return graph(root, &notes, idx);
        }
        let n: Vec<String> = notes[idx].clone();
        return detail(root, &n, "show");
    }
    if has("create set move archive undo", cmd) {
        return mutate(root, &notes, cmd, args);
    }
    if has("list query search recall count board views vocabulary schema stats memory-context memory-review memory-recall", cmd) {
        let result = report(root, &notes, cmd, args);
        if cache.len()>0 && errors.len() == 0 && !result.starts_with("!") && result.len()<1000000 && mkdir(path_join(root, ".retex/cache")) {
            writefile(cache.as_str(), format!("[\"{}\",\"{}\",{}]", key, hash(result.as_str()), result));
        }
        return result;
    }
    if cmd.starts_with("memory-") {
        return memory(root, &notes, cmd, args);
    }
    failure("unknown command")
}

pub fn dispatch(root: &str, cmd: &str, args: &Vec<String>) -> String {
    if root.len() == 0 || root == "/" || !std::fs::is_dir(root) {
        return failure("invalid vault");
    }
    for i in 0..args.len() {
        if !clean(args[i].as_str()) || args[i].contains("\r") {
            return failure("invalid control character");
        }
    }
    for key in "limit budget".split(" ") {
        let value = get(args, key.as_str());
        if value.len()>0 && value.parse_i64().is_err() {
            return failure("invalid numeric option");
        }
    }
    if has("init memory-init create set move archive undo memory-propose memory-promote memory-reject memory-stale memory-retire memory-cite", cmd) {
        let fd = lock(root);
        if fd<0 {
            return failure("cannot lock vault");
        }
        let result = execute(root, cmd, args, true);
        unlock(fd);
        return result;
    }
    execute(root, cmd, args, false)
}
