use core::*;
use util::*;
use store::*;
use yaml::*;

extern "C" {
    #[axiom]
    fn lstat(path: &_, stat: &mut u64) -> i32;
}

// lstat's 64-bit layouts, in words: on Darwin mode is the upper half of word
// 0 and mtime words 6 and 7. On Linux mtime is words 11 and 12, and mode is
// the lower half of word 3 on x86_64 and of word 2 on arm64. Inspect one
// component at a time from the canonical root. Never follow a symlink or
// read a device, socket or FIFO as a note.
fn kind(p: &str, darwin: bool, stamp: &mut String, snapshot: bool, mtime: &mut i64) -> i64 {
    if darwin {
        let mut st: [u64; 32] = [0; 32];
        if unsafe {
            lstat(&p[0], &mut st[0])
        } != 0 {
            return -1;
        }
        let mode = ((st[0] >> 32) & 61440) as i64;
        *mtime = (st[6] as i64) * 1000000000 + (st[7] as i64);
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
    if std::env::os() == "linux" {
        let mut st: [u64; 32] = [0; 32];
        if unsafe {
            lstat(&p[0], &mut st[0])
        } != 0 {
            return -1;
        }
        let mut word = 2;
        if std::env::arch() == "x86_64" {
            word = 3;
        }
        let mode = (st[word] & 61440) as i64;
        *mtime = (st[11] as i64) * 1000000000 + (st[12] as i64);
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

pub fn modified(p: &str) -> i64 {
    let mut mtime = 0;
    let mut unused = String::new ();
    kind(p, std::env::os() == "macos", &mut unused, false, &mut mtime);
    mtime / 1000000000
}

// Sort indices, not path strings. Use the same lstat that checks confinement
// for newest-first listing, with a deterministic path tie-breaker.
fn newest(paths: &Vec<String>, times: &Vec<i64>, order: &mut Vec<i64>, tmp: &mut Vec<i64>, lo: i64, hi: i64) {
    if hi - lo<2 {
        return;
    }
    let mid = lo + (hi - lo) / 2;
    newest(paths, times, &mut *order, &mut *tmp, lo, mid);
    newest(paths, times, &mut *order, &mut *tmp, mid, hi);
    let mut left = lo;
    let mut right = mid;
    for k in lo..hi {
        let mut first = right == hi;
        if !first && left<mid {
            let a = order[left];
            let b = order[right];
            first = times[a]>times[b] || times[a] == times[b] && paths[a]<paths[b];
        }
        if first {
            tmp[k] = order[left];
            left = left + 1;
        } else {
            tmp[k] = order[right];
            right = right + 1;
        }
    }
    for k in lo..hi {
        order[k] = tmp[k];
    }
}

fn walk(root: &str, rel: &str, paths: &mut Vec<String>, errors: &mut Vec<String>, darwin: bool, stamp: &mut String, snapshot: bool, times: &mut Vec<i64>, linked: &mut i64) {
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
        let mut mtime = 0;
        let mode = kind(p.as_str(), darwin, &mut *stamp, snapshot, &mut mtime);
        if mode == 40960 {
            // Doctor counts Markdown directory entries. Never descend into a
            // symlink or read its target, even when the name ends in .md.
            if name.to_ascii_lowercase().ends_with(".md") {
                *linked = *linked + 1;
            }
        } else if mode<0 || name.contains("\\") {
            errors.push(format!("unsafe path {}", sub));
        } else if mode == 16384 {
            walk(root, sub.as_str(), &mut *paths, &mut *errors, darwin, &mut *stamp, snapshot, &mut *times, &mut *linked);
        } else if mode == 32768 && (name.ends_with(".md") || name.to_ascii_lowercase().ends_with(".md")) {
            paths.push(sub);
            times.push(mtime);
        }
    }
}

pub fn enumerate(root: &str, paths: &mut Vec<String>, errors: &mut Vec<String>, snapshot: bool, linked: &mut i64) -> String {
    let mut stamp = String::new ();
    let mut files = fields();
    let mut times: Vec<i64> = Vec::new ();
    walk(root, "", &mut files, &mut *errors, std::env::os() == "macos", &mut stamp, snapshot, &mut times, &mut *linked);
    let mut order: Vec<i64> = Vec::new ();
    let mut tmp: Vec<i64> = Vec::new ();
    for i in 0..files.len() {
        order.push(i as i64);
        tmp.push(0);
    }
    newest(&files, &times, &mut order, &mut tmp, 0, files.len() as i64);
    for i in 0..order.len() {
        paths.push(files[order[i]].clone());
    }
    if !snapshot || errors.len()>0 {
        return String::new ();
    }
    hash(stamp.as_str())
}

pub fn scan(root: &str, errors: &mut Vec<String>, notes: &mut Vec<Vec<String >>, cmd: &str, writing: bool, paths: &Vec<String>) {
    let digest = writing || has("show read memory-show", cmd);
    let body = digest || has("search recall links memory-context memory-recall", cmd);
    let only_memory = cmd.starts_with("memory-") && !writing;
    let mut sources = fields();
    let loaded = parallel::batch(root, paths, &mut sources);
    for i in 0..paths.len() {
        let rel = paths[i].clone();
        if only_memory && !rel.starts_with("Memory/") {
            continue;
        }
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
            if cmd != "doctor" {
                errors.push(format!("{}: {}", rel, problem));
            }
            continue;
        }
        notes.push(n);
    }
}
