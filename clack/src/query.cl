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
    if get(n, "archived").to_lowercase() == "true" && get(args, "all") != "true" {
        return false;
    }
    let typ = get(args, "type");
    let status = get(args, "status");
    let tag = get(args, "tag");
    if typ.len()>0 && typ.to_lowercase() != opt(n, "type", "note").to_lowercase() {
        return false;
    }
    if status.len()>0 && status.to_lowercase() != opt(n, "status", "Unsorted").to_lowercase() {
        return false;
    }
    if tag.len()>0 {
        let ts = tags(get(n, "tags").to_lowercase());
        for word in tag.to_lowercase().split(",") {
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
    for k in "where on-or-after on-or-before".split(" ") {
        let text = get(args, k.as_str());
        if text.len() == 0 {
            continue;
        }
        for kv in text.split("\n") {
            let actual = get(n, head(kv.as_str(), "="));
            let value = tail(kv.as_str(), "=");
            if k == "where" {
                if actual.to_lowercase() != value.to_lowercase() {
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

pub fn rank(n: &Vec<String>, query: &str, ranked: bool) -> i64 {
    if query.len() == 0 {
        return 1;
    }
    let mut text = String::new ();
    let mut i = 0;
    while i<(n.len() as i64) {
        if n[i] != "@hash" {
            text.push_str(n[i + 1]);
            text.push_str(" ");
        } i = i + 2;
    }
    let content = text.to_lowercase();
    let words = query.to_lowercase();
    if !ranked {
        if content.contains(words.as_str()) {
            return 1;
        }
        return 0;
    }
    // Saturating term frequency with length normalization and field boosts.
    let title = get(n, "title").to_lowercase();
    let mut score = 0;
    for t in words.split(" ") {
        if t.len() == 0 || !content.contains(t.as_str()) {
            continue;
        }
        let tf = (content.split(t.as_str()).len() as i64) - 1;
        score = score + 100 + 100 * tf / (tf + 1 + (content.len() as i64) / 512);
        if title.contains(t.as_str()) {
            score = score + 90;
        }
    }
    if title == words {
        score = score + 100;
    }
    score
}

pub fn selected(notes: &Vec<Vec<String >>, args: &Vec<String>, cmd: &str) -> Vec<Vec<String >> {
    let mut result: Vec<Vec<String >> = Vec::new ();
    let mut query = String::new ();
    if cmd == "search" || cmd == "recall" || cmd == "memory-recall" {
        query = get(args, "query");
    }
    let ranked = get(args, "ranked") == "true" || cmd.ends_with("recall");
    for i in 0..notes.len() {
        let mut n: Vec<String> = notes[i].clone();
        if !matches(&n, args) {
            continue;
        }
        if cmd.starts_with("memory-") {
            if get(&n, "type") != "memory" {
                continue;
            }
            let status = get(&n, "status");
            if cmd == "memory-review" {
                if status != "proposed" {
                    continue;
                }
            }
            else if status != "active" && !(status == "proposed" && get(args, "include-proposed") == "true") {
                continue;
            }
            let project = get(args, "project");
            let scope = get(&n, "scope");
            if project.len()>0 && scope != "global" && scope != format!("project:{}", project) {
                continue;
            }
        }
        let score = rank(&n, query.as_str(), ranked);
        if score == 0 {
            continue;
        }
        put(&mut n, "@score", score.to_string());
        result.push(n);
        if ranked {
            let mut j = (result.len() as i64) - 1;
            while j>0 {
                let prev: Vec<String> = result[j - 1].clone();
                if num(get(&prev, "@score")) >= score {
                    break;
                }
                result[j - 1] = result[j].clone();
                result[j] = prev;
                j = j - 1;
            }
        }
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

pub fn pack(query: &str, cap: i64, raw: &str, more: bool) -> String {
    format!("{{\"budgetBytes\":{},\"query\":{},\"records\":{},\"truncated\":{},\"usedBytes\":{}}}", cap, q(query), raw, more, raw.len())
}

pub fn recall(root: &str, notes: &Vec<Vec<String >>, args: &Vec<String>, memory: bool) -> String {
    let cap = cap_bytes(args);
    let stop = bounded(args, 20);
    let wrapped = get(args, "wrap") == "true";
    let mut query = get(args, "query");
    let mut hits = fields();
    let mut truncated = false;
    let empty = envelope(pack(query.as_str(), cap, "[]", false), wrapped);
    if !fits(cap, empty.len() as i64, 1) {
        query = String::new ();
        truncated = true;
    }
    for i in 0..notes.len() {
        if (i as i64) >= stop {
            truncated = true;
            break;
        }
        let n: Vec<String> = notes[i].clone();
        let mut hit = fields();
        hit.push(format!("\"title\":{},\"score\":{}", q(get(&n, "title")), get(&n, "@score")));
        if memory {
            hit.push(format!("\"key\":{},\"kind\":{},\"status\":{}", q(get(&n, "key")), q(get(&n, "kind")), q(get(&n, "status"))));
        }
        else {
            hit.push(format!("\"id\":{}", q(identity(&n))));
        }
        let mut base = hit.join(",");
        if cap >= 512 && !memory {
            base.push_str(format!(",\"path\":{},\"type\":{},\"status\":{}", q(join(root, get(&n, "@rel"))), q(opt(&n, "type", "note")), q(opt(&n, "status", "Unsorted"))));
        }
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
            let mut candidate = hits.join(",");
            if hits.len()>0 {
                candidate.push_str(",");
            } candidate.push_str(row.as_str());
            let encoded = canonical(format!("[{}]", candidate));
            let payload = pack(query.as_str(), cap, encoded.as_str(), false);
            let bytes = envelope(payload.as_str(), wrapped).len() as i64;
            if fits(cap, bytes, 1) {
                hits.push(row);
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
    let raw = canonical(array(&hits));
    pack(query.as_str(), cap, raw.as_str(), truncated)
}
