use core::*;
use util::*;
use store::*;
use yaml::*;

extern "C" {
    #[axiom]
    fn lstat(path: &_, stat: &mut u64) -> i32;
}

// On Darwin's 64-bit ABI lstat returns mode in the upper half of word
// zero. Inspect one component at a time from the canonical root. Never
// follow a symlink or read a device, socket or FIFO as a note.
fn kind(p: &str, darwin: bool, stamp: &mut String, snapshot: bool) -> i64 {
    if darwin {
        let mut st: [u64; 32] = [0; 32];
        if unsafe {
            lstat(&p[0], &mut st[0])
        } != 0 {
            return -1;
        }
        let mode = ((st[0] >> 32) & 61440) as i64;
        if snapshot && mode == 32768 {
            // Device, mode, inode, owner, mtime/ctime (including ns), birth
            // time and size. Ignore atime, which is affected by reading.
            stamp.push_str(p);
            stamp.push(0);
            for j in 0..13 {
                if j == 3 || j == 4 || j == 5 {
                    continue;
                }
                let n = st[j];
                for b in 0..8 {
                    stamp.push(((n >> (b * 8)) & 255) as u8);
                }
            }
        }
        return mode;
    }
    if std::fs::canonicalize(p) != p {
        return -1;
    }
    if std::fs::is_dir(p) {
        return 16384;
    }
    if std::fs::is_file(p) {
        return 32768;
    }
    0
}

fn walk(root: &str, rel: &str, paths: &mut Vec<String>, errors: &mut Vec<String>, darwin: bool, stamp: &mut String, snapshot: bool) {
    let dir = path_join(root, rel);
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
            sub = path_join(rel, name.as_str());
        }
        let p = path_join(root, sub.as_str());
        let mode = kind(p.as_str(), darwin, &mut *stamp, snapshot);
        if mode<0 || mode == 40960 || name.contains("\\") {
            errors.push(format!("unsafe path {}", sub));
        } else if mode == 16384 {
            walk(root, sub.as_str(), &mut *paths, &mut *errors, darwin, &mut *stamp, snapshot);
        } else if mode == 32768 && (name.ends_with(".md") || name.to_lowercase().ends_with(".md")) {
            paths.push(sub);
        }
    }
}

pub fn enumerate(root: &str, paths: &mut Vec<String>, errors: &mut Vec<String>, snapshot: bool) -> String {
    let mut stamp = String::new ();
    walk(root, "", &mut *paths, &mut *errors, std::env::os() == "macos", &mut stamp, snapshot);
    sorted(&mut *paths);
    if !snapshot || errors.len()>0 {
        return String::new ();
    }
    hash(stamp.as_str())
}

pub fn scan(root: &str, errors: &mut Vec<String>, notes: &mut Vec<Vec<String >>, cmd: &str, writing: bool, paths: &Vec<String>) {
    let mut ids: Map<String, i64 >= Map::new ();
    let digest = writing || has("show read memory-show", cmd);
    let body = digest || has("doctor memory-doctor search recall links memory-context memory-recall", cmd);
    let validate = writing || cmd.ends_with("doctor");
    let mut sources = fields();
    let loaded = parallel::batch(root, paths, &mut sources);
    for i in 0..paths.len() {
        let rel = paths[i].clone();
        let mut source = String::new ();
        if loaded {
            source = sources[i].clone();
        }
        else {
            let r = std::fs::read_to_string(path_join(root, rel.as_str()));
            if r.is_err() {
                errors.push(format!("unreadable {}", rel));
                continue;
            }
            source = r.unwrap();
        }
        let n = parse_fields(rel.as_str(), source.as_str(), body, digest);
        let problem = get(&n, "@error");
        if problem.len()>0 {
            errors.push(format!("{}: {}", rel, problem));
            continue;
        }
        if validate {
            let id = identity(&n);
            if ids.contains_key(id.as_str()) {
                errors.push(format!("duplicate id {}", id));
            }
            ids.insert(id, 1);
        }
        notes.push(n);
    }
}
