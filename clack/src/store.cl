use yaml::*;
use core::*;
use util::*;

// POSIX advisory directory lock: serialize the hash check, snapshot and
// replacement across cooperating writers. The root is canonical and nonempty.
extern "C" {
    #[axiom]
    fn umask(mask: i32) -> i32;
    #[axiom]
    fn open(path: &_, flags: i32) -> i32;
    #[axiom]
    fn flock(fd: i32, operation: i32) -> i32;
    #[axiom]
    fn close(fd: i32) -> i32;
}

pub fn private_files() {
    unsafe {
        umask(63);
    }
}

pub fn lock(root: &str) -> i32 {
    let fd = unsafe {
        open(&root[0], 0)
    };
    if fd<0 {
        return fd;
    }
    if unsafe {
        flock(fd, 2)
    } != 0 {
        unsafe {
            close(fd);
        }
        return -1;
    }
    fd
}

pub fn unlock(fd: i32) {
    unsafe {
        close(fd);
    }
}

pub fn path_join(a: &str, b: &str) -> String {
    std::path::join(a, b)
}

pub fn readfile(p: &str) -> String {
    std::fs::read_to_string(p).unwrap_or("")
}

pub fn hash(s: &str) -> String {
    std::crypto::sha256::hex(s)
}

pub fn writefile(p: &str, s: &str) -> bool {
    std::fs::write_atomic(p, s).is_ok()
}

pub fn mkdir(p: &str) -> bool {
    std::fs::create_dir_all(p).is_ok()
}
// Test each existing component, not just the final target. A dangling link
// also counts as a path conflict, even when exists() follows it to nowhere.
pub fn confined(root: &str, rel: &str) -> bool {
    let mut p = root.to_string();
    for part in rel.split("/") {
        let next = path_join(p.as_str(), part.as_str());
        if !std::fs::exists(next.as_str()) {
            let entries = std::fs::read_dir(p.as_str());
            if entries.is_err() {
                return false;
            }
            for name in entries.unwrap() {
                if name == part {
                    return false;
                }
            }
            return true;
        }
        if std::fs::canonicalize(next.as_str()) != next {
            return false;
        }
        p = next;
    }
    true
}

pub fn state_ok(root: &str) -> bool {
    if !confined(root, ".retex") {return false;}
    if !std::fs::exists(path_join(root,".retex")) {return true;}
    confined(root, ".retex/config.json") && confined(root, ".retex/undo") && confined(root, ".retex/undo/clack")
}

pub fn init_vault(root: &str, memory: bool) -> String {
    if !state_ok(root) {
        return failure("unsafe .retex path");
    }
    if !mkdir(path_join(root, ".retex/undo/clack")) {
        return failure("cannot initialize vault");
    }
    let cfg = path_join(root, ".retex/config.json");
    if !std::fs::exists(cfg.as_str()) && !writefile(cfg.as_str(), "{\"recordTypes\":[],\"views\":[]}\n") {
        return failure("cannot write config");
    }
    if memory && (!confined(root, "Memory/global") || !mkdir(path_join(root, "Memory/global"))) {
        return failure("unsafe Memory directory");
    }
    format!("{{\"vault\":{},\"state\":{}}}", q(root), q(path_join(root, ".retex")))
}

pub fn config(root: &str) -> String {
    readfile(path_join(root, ".retex/config.json"))
}

pub fn pad(n: i64) -> String {
    if n<10 {
        return format!("0{}", n);
    } n.to_string()
}
// UTC Gregorian calendar, counting from the Unix epoch.
pub fn today() -> String {
    date(std::time::unix_secs())
}

pub fn timestamp(seconds: i64) -> String {
    format!("{}T{}:{}:{}Z", date(seconds), pad(seconds / 3600 % 24), pad(seconds / 60 % 60), pad(seconds % 60))
}

fn date(seconds: i64) -> String {
    let mut days = seconds / 86400;
    let mut y = 1970;
    let mut m = 1;
    while true {
        let mut span = 31;
        if m == 4 || m == 6 || m == 9 || m == 11 {
            span = 30;
        }
        if m == 2 {
            span = 28;
            if y % 4 == 0 && (y % 100 != 0 || y % 400 == 0) {
                span = 29;
            }
        }
        if days<span {
            break;
        }
        days = days - span;
        m = m + 1;
        if m == 13 {
            y = y + 1;
            m = 1;
        }
    }
    format!("{}-{}-{}", y, pad(m), pad(days + 1))
}

pub fn parse_note(rel: &str, source: &str) -> Vec<String> {
    parse_fields(rel, source, true, true)
}

pub fn render(a: &Vec<String>) -> String {
    let mut out = "---\n".to_string();
    let mut i = 0;
    while i<(a.len() as i64) {
        if !a[i].starts_with("@") {
            let v = a[i + 1].clone();
            out.push_str(a[i]);
            out.push_str(": ");
            if a[i] == "tags" {
                let ts = tags(v.as_str());
                out.push_str(strings(&ts));
            }
            else if v.contains("\n") || a[i] == "evidence" {
                out.push_str("|\n  ");
                out.push_str(v.replace("\n", "\n  "));
            }
            else if v.len() == 0 || v.contains(": ") || v.contains(" #") || v.starts_with("#") || v.starts_with("[") || v.starts_with("\"") || v.starts_with("'") || v.starts_with("|") || v.starts_with(">") || v.trim_ascii() != v {
                out.push_str(q(v.as_str()));
            }
            else {
                out.push_str(v);
            }
            out.push_str("\n");
        }
        i = i + 2;
    }
    out.push_str("---\n\n");
    out.push_str(get(a, "@body"));
    out.push_str("\n");
    out
}

// Swift exposes the path as the record identifier. A frontmatter id stays
// in metadata and can still be used as an unambiguous CLI lookup alias.
pub fn detail(root: &str, a: &Vec<String>, mode: &str) -> String {
    let full = mode == "show" || mode == "write";
    let summary = mode == "list" || mode == "search";
    let mut out = fields();
    if summary {
        let mut rank = get(a, "rank");
        if rank.len() == 0 || !std::regex::is_match("^-?(0|[1-9][0-9]*)([.][0-9]+)?$", rank.as_str()) {
            rank = "0".to_string();
        }
        out.push(format!("\"owner\":{},\"rank\":{}", q(opt(a, "owner", "Unassigned")), rank));
    } else {
        let mut meta = fields();
        let mut i = 0;
        while i<(a.len() as i64) {
            if !a[i].starts_with("@") && !(a[i] == "title" && get(a, "@inferred") == "true") {
                meta.push(format!("{}:{}", q(a[i].as_str()), q(a[i + 1].as_str())));
            }
            i = i + 2;
        }
        out.push(format!("\"metadata\":{{{}}}", meta.join(",")));
    }
    let ts = tags(get(a, "tags"));
    let typ = opt(a, "type", "note");
    let mut kind = typ.clone();
    if (summary || full) && !has("task deal contact agent-run", typ.as_str()) {
        kind = "note".to_string();
    }
    let path = path_join(root, get(a, "@rel"));
    let id = q(path.as_str());
    out.push(format!("\"tags\":{},\"type\":{},\"status\":{}", strings(&ts), q(kind.as_str()), q(opt(a, "status", "Unsorted"))));
    out.push(format!("\"id\":{},\"path\":{},\"title\":{}", id, id, q(get(a, "title"))));
    if !full || mode == "write" && get(a, "archived").len()>0 {
        out.push(format!("\"archived\":{}", get(a, "archived").to_ascii_lowercase() == "true"));
    }
    if full {
        let h = q(get(a, "@hash"));
        out.push(format!("\"recordType\":{},\"body\":{},\"contentHash\":{},\"modifiedAt\":{}", q(typ.as_str()), q(get(a, "@body")), h, q(timestamp(scan::modified(path.as_str())))));
    }
    if mode == "write" && typ == "memory" {
        for key in "key scope kind confidence certainty source_harness".split(" ") {
            out.push(format!("{}:{}", q(key.as_str()), q(get(a, key.as_str()))));
        }
        out.push(format!("\"hash\":{},\"cited\":{},\"support\":{}", q(get(a, "@hash")), num(get(a, "cited")), num(get(a, "support"))));
    }
    format!("{{{}}}", out.join(","))
}
