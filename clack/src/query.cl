use yaml::*;
use core::*;
use util::*;
use store::*;

pub fn bounded(args: &Vec<String>, fallback: i64) -> i64 {
    let value = get(args, "limit");
    if value.len() == 0 {
        return limit(fallback);
    } limit(num(value.as_str()))
}

pub fn cap_bytes(args: &Vec<String>) -> i64 {
    budget(num(opt(args, "budget", "12000")))
}

pub fn is_date(s: &str) -> bool {
    if s.len() != 10 || s[4] != 45 || s[7] != 45 {
        return false;
    }
    for i in 0..s.len() {
        if i != 4 && i != 7 && (s[i]<48 || s[i]>57) {
            return false;
        }
    }
    let m = num(s.slice(5, 7));
    let d = num(s.slice(8, 10));
    m >= 1 && m <= 12 && d >= 1 && d <= 31
}

pub fn valid_filters(args: &Vec<String>) -> bool {
    for k in "where on-or-after on-or-before".split(" ") {
        let s = get(args, k.as_str());
        if s.len()>0 {
            for kv in s.split("\n") {
                if !kv.contains("=") || !valid_key(head(kv.as_str(), "=")) {
                    return false;
                }
                if k != "where" && !is_date(tail(kv.as_str(), "=")) {
                    return false;
                }
            }
        }
    }
    true
}

pub fn matches(n: &Vec<String>, args: &Vec<String>) -> bool {
    if get(n, "archived").to_ascii_lowercase() == "true" && get(args, "all") != "true" {
        return false;
    }
    let typ = get(args, "type");
    let status = get(args, "status");
    let tag = get(args, "tag");
    if typ.len()>0 && typ.to_ascii_lowercase() != opt(n, "type", "note").to_ascii_lowercase() {
        return false;
    }
    if status.len()>0 && status.to_ascii_lowercase() != opt(n, "status", "Unsorted").to_ascii_lowercase() {
        return false;
    }
    if tag.len()>0 {
        let ts = tags(get(n, "tags").to_ascii_lowercase());
        for word in tag.to_ascii_lowercase().split(",") {
            let mut ok = false;
            for i in 0..ts.len() {
                if ts[i] == word {
                    ok = true;
                }
            } if !ok {
                return false;
            }
        }
    }
    if get(args, "where").len() == 0 && get(args, "on-or-before").len() == 0 && get(args, "on-or-after").len() == 0 {
        return true;
    }
    for k in "where on-or-after on-or-before".split(" ") {
        let text = get(args, k.as_str());
        if text.len() == 0 {
            continue;
        }
        for kv in text.split("\n") {
            let actual = get(n, head(kv.as_str(), "="));
            let value = tail(kv.as_str(), "=");
            if k == "where" {
                if actual.to_ascii_lowercase() != value.to_ascii_lowercase() {
                    return false;
                }
            }
            else {
                let date = prefix(actual.as_str(), 10);
                if !is_date(date.as_str()) {
                    return false;
                }
                if k == "on-or-before" && date>value {
                    return false;
                }
                if k == "on-or-after" && date<value {
                    return false;
                }
            }
        }
    }
    true
}

// Compare bytes directly; no lowercase copy of the body or per-hit splits.
fn frequency(text: &str, term: &str, once: bool) -> i64 {
    let mut i = 0;
    let mut count = 0;
    let n = term.len() as i64;
    if n == 0 {
        return 0;
    }
    while i + n <= (text.len() as i64) {
        let mut j = 0;
        while j<n {
            let mut c = text[i + j] as i64;
            if c >= 65 && c <= 90 {
                c = c + 32;
            }
            if c != term[j] as i64 {
                break;
            }
            j = j + 1;
        }
        if j == n {
            if once {
                return 1;
            }
            count = count + 1;
            i = i + n;
        } else {
            i = i + 1;
        }
    }
    count
}

fn rank(n: &Vec<String>, words: &str, terms: &Vec<String>, ranked: bool) -> i64 {
    if words.len() == 0 {
        return 1;
    }
    let mut text = String::new ();
    let mut i = 1;
    while i<(n.len() as i64) {
        text.push_str(n[i]);
        text.push_str(" ");
        i = i + 2;
    }
    if !ranked {
        return frequency(text.as_str(), words, true);
    }
    let title = get(n, "title").to_ascii_lowercase();
    let mut score = 0;
    for j in 0..terms.len() {
        let tf = frequency(text.as_str(), terms[j].as_str(), false);
        if tf>0 {
            score = score + 100 + 100 * tf / (tf + 1 + (text.len() as i64) / 512);
            if title.contains(terms[j].as_str()) {
                score = score + 90;
            }
        }
    }
    if title == words {
        score = score + 100;
    }
    score
}

fn memory_filter(n: &Vec<String>, args: &Vec<String>, cmd: &str) -> bool {
    if cmd.starts_with("memory-") {
        if get(n, "type") != "memory" || !get(n, "@rel").starts_with("Memory/") {
            return false;
        }
        let status = get(n, "status");
        if cmd == "memory-review" {
            if status != "proposed" {
                return false;
            }
        }
        else if status != "active" && !(cmd == "memory-recall" && status == "proposed" && get(args, "include-proposed") == "true") {
            return false;
        }
        let project = get(args, "project");
        let scope = get(n, "scope");
        let wanted = get(args, "scope");
        if wanted.len()>0 && wanted != scope {
            return false;
        }
        if wanted.len() == 0 && cmd != "memory-review" && scope != "global" && (project.len() == 0 || scope != format!("project:{}", project)) {
            return false;
        }
    }
    true
}

pub fn selected(notes: &Vec<Vec<String >>, args: &Vec<String>, cmd: &str) -> Vec<Vec<String >> {
    let mut result: Vec<Vec<String >> = Vec::new ();
    let mut query = String::new ();
    if cmd == "search" || cmd == "recall" || cmd == "memory-recall" {
        query = get(args, "query").to_ascii_lowercase();
    }
    let terms: Vec<String >= query.split(" ");
    let mut stop = notes.len() as i64;
    if has("list query search", cmd) && get(args, "limit").len()>0 && !(cmd == "query" && get(args, "cli") != "true") {
        stop = bounded(args, 10000);
    }
    if cmd.ends_with("recall") {
        stop = bounded(args, 20) + 1;
    }
    let mut scores: Vec<i64 >= Vec::new ();
    let mut indexes: Vec<i64 >= Vec::new ();
    let ranked = get(args, "ranked") == "true" || cmd.ends_with("recall");
    for i in 0..notes.len() {
        let mut n: Vec<String> = notes[i].clone();
        if !matches(&n, args) {
            continue;
        }
        if !memory_filter(&n, args, cmd) {
            continue;
        }
        if !ranked {
            if rank(&n, query.as_str(), &terms, false)>0 {
                result.push(n);
                if (result.len() as i64) >= stop {
                    break;
                }
            }
            continue;
        }
        let score = rank(&n, query.as_str(), &terms, true);
        if score == 0 {
            continue;
        }
        let size = scores.len() as i64;
        if size >= stop && score <= scores[size - 1] {
            continue;
        }
        if size<stop {
            scores.push(0);
            indexes.push(0);
        }
        let mut j = (scores.len() as i64) - 1;
        while j>0 && score>scores[j - 1] {
            scores[j] = scores[j - 1];
            indexes[j] = indexes[j - 1];
            j = j - 1;
        }
        scores[j] = score;
        indexes[j] = i as i64;
    }
    for i in 0..scores.len() {
        let mut n: Vec<String >= notes[indexes[i]].clone();
        put(&mut n, "@score", scores[i].to_string());
        result.push(n);
    }
    result
}

pub fn envelope(payload: &str, wrapped: bool) -> String {
    if !wrapped {
        return payload.to_string();
    }
    format!("{{\"ok\":true,\"schema_version\":1,\"data\":{}}}", payload)
}

pub fn fits(cap: i64, used: i64, extra: i64) -> bool {
    if cap<0 || used<0 || used>cap || extra<0 {
        return false;
    }
    extra <= remaining(cap, used)
}

pub fn pack(query: &str, cap: i64, raw: &str, more: bool, memory: bool) -> String {
    if memory {
        return format!("{{\"budgetBytes\":{},\"countersUpdated\":false,\"query\":{},\"records\":{},\"truncated\":{},\"usedBytes\":{}}}", cap, q(query), raw, more, raw.len());
    }
    format!("{{\"budgetBytes\":{},\"query\":{},\"records\":{},\"truncated\":{},\"usedBytes\":{}}}", cap, q(query), raw, more, raw.len())
}

pub fn recall(root: &str, notes: &Vec<Vec<String >>, args: &Vec<String>, memory: bool) -> String {
    let mut cap = cap_bytes(args);
    if memory && get(args, "budget").len() == 0 { cap = 4000; }
    let stop = bounded(args, 20);
    let wrapped = get(args, "wrap") == "true";
    let mut query = get(args, "query");
    let mut hits = fields();
    let mut truncated = false;
    let empty = envelope(pack(query.as_str(), cap, "[]", false, memory), wrapped);
    if !fits(cap, empty.len() as i64, 1) {
        query = String::new ();
        truncated = true;
    }
    let overhead = (envelope(pack(query.as_str(), cap, "[]", false, memory), wrapped).len() as i64) - 3;
    let mut used = 2;
    for i in 0..notes.len() {
        if (i as i64) >= stop {
            truncated = true;
            break;
        }
        let n: Vec<String> = notes[i].clone();
        let mut hit = fields();
        let mut title = get(&n, "title");
        let status = opt(&n, "status", "Unsorted");
        let path = q(path_join(root, get(&n, "@rel")));
        if memory && status == "proposed" {
            title = format!("[proposed] {}", title);
        }
        hit.push(format!("\"title\":{},\"score\":{},\"path\":{},\"status\":{}", q(title.as_str()), get(&n, "@score"), path, q(status.as_str())));
        if memory {
            hit.push(format!("\"key\":{}", q(get(&n, "key"))));
        } else {
            let ts = tags(get(&n, "tags"));
            let mut terms = fields();
            for term in query.to_ascii_lowercase().split(" ") {
                if term.len()>0 && ( !query.contains(" ") || rank(&n, term.as_str(), &terms, false)>0 ) {
                    unique(&mut terms, term.as_str());
                }
            }
            hit.push(format!("\"id\":{},\"type\":{},\"tags\":{},\"matchedTerms\":{}", path, q(opt(&n, "type", "note")), strings(&ts), strings(&terms)));
        }
        let base = hit.join(",");
        let body = get(&n, "@body");
        let mut count = if memory {
            600
        } else {
            320
        };
        let mut added = false;
        while count >= 0 {
            let excerpt = prefix(body.as_str(), count);
            let row = format!("{{{},\"excerpt\":{}}}", base, q(excerpt.as_str()));
            let encoded = canonical(row.as_str());
            let mut size = used + (encoded.len() as i64);
            if hits.len()>0 {
                size = size + 1;
            }
            let bytes = overhead + size + (size.to_string().len() as i64);
            if fits(cap, bytes, 1) {
                hits.push(encoded);
                used = size;
                added = true;
                if excerpt.len()<body.len() {
                    truncated = true;
                } break;
            }
            if count == 0 {
                break;
            } count = count / 2;
        }
        if !added {
            truncated = true;
            break;
        }
    }
    let raw = array(&hits);
    pack(query.as_str(), cap, raw.as_str(), truncated, memory)
}
