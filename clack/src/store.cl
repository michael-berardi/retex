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

pub fn join(a: &str, b: &str) -> String {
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
        let next = join(p.as_str(), part.as_str());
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
    confined(root, ".retex/config.json") && confined(root, ".retex/undo") && confined(root, ".retex/undo/clack")
}

pub fn init_vault(root: &str, memory: bool) -> String {
    if !state_ok(root) {
        return failure("unsafe .retex path");
    }
    if !mkdir(join(root, ".retex/undo/clack")) {
        return failure("cannot initialize vault");
    }
    let cfg = join(root, ".retex/config.json");
    if !std::fs::exists(cfg.as_str()) && !writefile(cfg.as_str(), "{\"recordTypes\":[],\"views\":[]}\n") {
        return failure("cannot write config");
    }
    if memory && (!confined(root, "Memory/global") || !mkdir(join(root, "Memory/global"))) {
        return failure("unsafe Memory directory");
    }
    format!("{{\"vault\":{},\"state\":{}}}", q(root), q(join(root, ".retex")))
}

pub fn config(root: &str) -> String {
    readfile(join(root, ".retex/config.json"))
}

pub fn pad(n: i64) -> String {
    if n<10 {
        return format!("0{}", n);
    } n.to_string()
}
// UTC Gregorian calendar, counting from the Unix epoch.
pub fn today() -> String {
    let mut days = std::time::unix_secs() / 86400;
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

pub fn scalar(s: &str) -> String {
    let v = s.trim();
    if v.starts_with("\"") && v.ends_with("\"") {
        return unquote(v.as_str());
    }
    if v.starts_with("'") && v.ends_with("'") && v.len()>1 {
        return v.slice(1, v.len() - 1).replace("''", "'");
    }
    head(v.as_str(), " #").trim()
}

pub fn tags(s: &str) -> Vec<String> {
    let mut a = fields();
    let mut text = s.to_string();
    if s.starts_with("[") && s.ends_with("]") {
        if canonical(s).starts_with("[") {
            return items(s);
        }
        text = s.slice(1, s.len() - 1);
    }
    for word in text.split(",") {
        let t = scalar(word.as_str());
        if t.len()>0 {
            unique(&mut a, t.as_str());
        }
    }
    a
}

pub fn valid_key(k: &str) -> bool {
    k.len()>0 && !k.starts_with("@") && !k.starts_with("#") && k != "---" && !k.contains(":") && !k.contains("\n") && !k.contains("\r") && clean(k) && k.trim() == k
}

pub fn parse_note(rel: &str, source: &str) -> Vec<String> {
    let mut a = fields();
    put(&mut a, "@rel", rel);
    put(&mut a, "@hash", hash(source));
    let text = source.replace("\r\n", "\n");
    let mut body = text.clone();
    if !clean(source) {
        put(&mut a, "@error", "NUL in source");
        return a;
    }
    if text.starts_with("---\n") || text == "---" {
        let rest = format!("{}\n", tail(text.as_str(), "\n"));
        let end = rest.find("\n---\n");
        if end<0 {
            put(&mut a, "@error", "unterminated frontmatter");
            return a;
        }
        let front = rest.slice(0, end);
        body = rest.slice(end + 5, rest.len()).trim();
        let mut active = String::new ();
        let mut block = String::new ();
        for row in front.split("\n") {
            let line = row.trim();
            if block.len()>0 && (row.starts_with(" ") || row.starts_with("\t")) {
                let sep = if block == "|" {
                    "\n"
                } else {
                    " "
                };
                append(&mut a, active.as_str(), line.as_str(), sep);
                continue;
            }
            if line.len() == 0 || line.starts_with("#") {
                continue;
            }
            if line.starts_with("- ") && active.len()>0 {
                append(&mut a, active.as_str(), scalar(line.slice(2, line.len())), ",");
                continue;
            }
            let k = head(line.as_str(), ":").trim();
            let v = tail(line.as_str(), ":").trim();
            if !line.contains(":") || !valid_key(k.as_str()) || row.starts_with(" ") || get(&a, k.as_str()).len()>0 || (v.starts_with("[") && !v.ends_with("]")) || (v.starts_with("\"") && canonical(v.as_str()) == "null") {
                put(&mut a, "@error", "malformed frontmatter");
                return a;
            }
            active = k.clone();
            block = String::new ();
            if v.starts_with("|") || v.starts_with(">") {
                block = v.slice(0, 1);
                put(&mut a, k.as_str(), "");
            }
            else {
                put(&mut a, k.as_str(), scalar(v.as_str()));
            }
        }
    }
    put(&mut a, "@body", body.trim());
    if get(&a, "title").len() == 0 {
        let mut title = std::path::stem(rel);
        for line in body.split("\n") {
            if line.starts_with("# ") {
                title = line.slice(2, line.len()).trim();
                break;
            }
        }
        put(&mut a, "title", title.as_str());
    }
    a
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
            else if v.len() == 0 || v.contains(": ") || v.contains(" #") || v.starts_with("#") || v.starts_with("[") || v.starts_with("\"") || v.starts_with("'") || v.starts_with("|") || v.starts_with(">") || v.trim() != v {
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

pub fn identity(a: &Vec<String>) -> String {
    opt(a, "id", get(a, "@rel"))
}

pub fn detail(root: &str, a: &Vec<String>, full: bool) -> String {
    let mut meta = fields();
    let mut i = 0;
    while i<(a.len() as i64) {
        if !a[i].starts_with("@") {
            meta.push(format!("{}:{}", q(a[i].as_str()), q(a[i + 1].as_str())));
        } i = i + 2;
    }
    let mut out = fields();
    out.push(format!("\"metadata\":{{{}}}", meta.join(",")));
    let ts = tags(get(a, "tags"));
    let typ = opt(a, "type", "note");
    out.push(format!("\"tags\":{},\"type\":{},\"recordType\":{}", strings(&ts), q(typ.as_str()), q(typ.as_str())));
    out.push(format!("\"id\":{},\"path\":{},\"title\":{}", q(identity(a)), q(join(root, get(a, "@rel"))), q(get(a, "title"))));
    out.push(format!("\"archived\":{},\"status\":{}", get(a, "archived").to_lowercase() == "true", q(opt(a, "status", "Unsorted"))));
    if full {
        let h = q(get(a, "@hash"));
        out.push(format!("\"body\":{},\"hash\":{},\"contentHash\":{}", q(get(a, "@body")), h, h));
    }
    if typ == "memory" {
        for key in "key scope kind confidence certainty source_harness".split(" ") {
            out.push(format!("{}:{}", q(key.as_str()), q(get(a, key.as_str()))));
        }
        out.push(format!("\"cited\":{},\"support\":{}", num(get(a, "cited")), num(get(a, "support"))));
    }
    format!("{{{}}}", out.join(","))
}

pub fn walk(root: &str, rel: &str, paths: &mut Vec<String>, errors: &mut Vec<String>) {
    let dir = join(root, rel);
    let listing = std::fs::read_dir(dir.as_str());
    if listing.is_err() {
        errors.push(format!("unreadable {}", rel));
        return;
    }
    for name in listing.unwrap() {
        if name.starts_with(".") {
            continue;
        }
        let mut sub = name.clone();
        if rel.len()>0 {
            sub = join(rel, name.as_str());
        }
        let p = join(root, sub.as_str());
        if !safe(sub.as_str()) || std::fs::canonicalize(p.as_str()) != p {
            errors.push(format!("unsafe path {}", sub));
            continue;
        }
        if std::fs::is_dir(p.as_str()) {
            walk(root, sub.as_str(), &mut *paths, &mut *errors);
        }
        else if name.to_lowercase().ends_with(".md") && std::fs::is_file(p.as_str()) {
            paths.push(sub);
        }
    }
}

pub fn scan(root: &str, errors: &mut Vec<String>, notes: &mut Vec<Vec<String >>) {
    let mut paths = fields();
    walk(root, "", &mut paths, &mut *errors);
    sorted(&mut paths);
    let mut ids = fields();
    for rel in paths {
        let r = std::fs::read_to_string(join(root, rel.as_str()));
        if r.is_err() {
            errors.push(format!("unreadable {}", rel));
            continue;
        }
        let n = parse_note(rel.as_str(), r.unwrap());
        let problem = get(&n, "@error");
        if problem.len()>0 {
            errors.push(format!("{}: {}", rel, problem));
            continue;
        }
        let id = identity(&n);
        if get(&ids, id.as_str()).len()>0 {
            errors.push(format!("duplicate id {}", id));
        }
        put(&mut ids, id.as_str(), rel.as_str());
        notes.push(n);
    }
}
