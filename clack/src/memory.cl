use core::*;
use util::*;
use store::*;
use mutate::*;

pub fn valid_memory_key(key: &str) -> bool {
    if key.len()>96 || !safe(key) || !key.contains("/") {
        return false;
    }
    let scope = head(key, "/");
    if scope != "global" && !(scope.starts_with("project-") && scope.len()>8) {
        return false;
    }
    for part in key.split("/") {
        if part.starts_with("-") || !std::regex::is_match("^[a-z0-9-]+$", part.as_str()) {
            return false;
        }
    }
    true
}

pub fn evidence_ok(s: &str) -> bool {
    if s.len() == 0 {
        return false;
    }
    for e in s.split("\n") {
        if !has("pi claude git agents-md operator usap note", head(e.as_str(), ":")) || tail(e.as_str(), ":").len() == 0 || e.contains(" ") || e.contains("\t") || e.contains("\r") {
            return false;
        }
    }
    true
}

pub fn memory(root: &str, notes: &Vec<Vec<String >>, cmd: &str, args: &Vec<String>) -> String {
    let raw = get(args, "record");
    let data = pairs(raw.as_str());
    let key = opt(&data, "key", opt(args, "key", get(args, "target")));
    if !valid_memory_key(key.as_str()) {
        return failure("invalid memory key: expected global/slug or project-name/slug");
    }
    let rel = format!("Memory/{}.md", key);
    let idx = locate(root, notes, key.as_str());
    let mut n = fields();
    let mut ev = fields();
    let loc = get(&data, "evidence");
    if loc.starts_with("[") {
        ev = items(loc.as_str());
    } else if loc.len()>0 {
        ev.push(loc);
    }
    for e in get(args, "evidence").split(";") {
        if e.len()>0 {
            ev.push(e.clone());
        }
    }
    let evidence = ev.join("\n");
    let op = opt(args, "op", "add");
    if cmd == "memory-propose" && op == "add" {
        if idx >= 0 || std::fs::exists(path_join(root, rel.as_str())) {
            return failure("duplicate memory key");
        }
        for k in "title kind confidence certainty source_harness applies_when verified_by confirmation".split(" ") {
            let v = opt(&data, k.as_str(), get(args, k.as_str()));
            if v.contains("\n") || v.contains("\r") {
                return failure("invalid memory field");
            }
            if v.len()>0 {
                put(&mut n, k.as_str(), v.as_str());
            }
        }
        let title = get(&n, "title").trim_ascii();
        let body = opt(&data, "body", get(args, "body")).trim_ascii();
        if title.len() == 0 || title.len()>120 || body.len() == 0 || body.len()>600 {
            return failure("invalid memory title or body");
        }
        if !has("correction gotcha decision procedure preference", get(&n, "kind")) {
            return failure("bad memory kind");
        }
        if !evidence_ok(evidence.as_str()) {
            return failure("missing or invalid evidence");
        }
        let certainty = opt(&n, "certainty", "reported");
        let confidence = opt(&n, "confidence", "0.5");
        if !has("observed inferred reported", certainty.as_str()) || !std::regex::is_match("^(0([.][0-9]+)?|1([.]0+)?)$", confidence.as_str()) {
            return failure("bad certainty or confidence");
        }
        let scope = head(key.as_str(), "/").replace("project-", "project:");
        if opt(&data, "scope", scope.as_str()) != scope {
            return failure("scope mismatch");
        }
        put(&mut n, "scope", scope.as_str());
        put(&mut n, "key", key.as_str());
        put(&mut n, "type", "memory");
        put(&mut n, "@rel", rel.as_str());
        put(&mut n, "@body", body.as_str());
        put(&mut n, "status", "proposed");
        put(&mut n, "evidence", evidence.as_str());
        put(&mut n, "confidence", confidence.as_str());
        put(&mut n, "certainty", certainty.as_str());
        put(&mut n, "support", "1");
        put(&mut n, "cited", "0");
        put(&mut n, "recalled", "0");
        put(&mut n, "recurrences", "0");
        put(&mut n, "as_of", today());
        put(&mut n, "created", timestamp(std::time::unix_secs()));
    } else {
        if idx<0 {
            return failure("memory not found");
        } n = notes[idx].clone();
        if get(&n, "type") != "memory" || get(&n, "@rel") != rel || get(&n, "key") != key {
            return failure("invalid memory record");
        }
        if cmd == "memory-show" {
            return detail(root, &n, "write");
        }
        let status = get(&n, "status");
        if cmd == "memory-cite" {
            let count = num(get(&n, "cited"));
            if count<0 || count >= 1000000000 {
                return failure("invalid citation count");
            }
            put(&mut n, "cited", (count + 1).to_string());
            put(&mut n, "last_used", today());
        } else if cmd == "memory-propose" {
            if op != "upvote" || !evidence_ok(evidence.as_str()) {
                return failure("expected add or upvote with evidence");
            }
            let count = num(get(&n, "support"));
            if count<0 || count >= 1000000000 {
                return failure("invalid support count");
            }
            append(&mut n, "evidence", evidence.as_str(), "\n");
            put(&mut n, "support", (count + 1).to_string());
        } else {
            if get(args, "operator-approved") != "true" {
                return failure("requires --operator-approved");
            }
            if cmd == "memory-promote" && has("proposed stale", status.as_str()) {
                put(&mut n, "status", "active");
                put(&mut n, "valid_from", today());
            }
            else if cmd == "memory-reject" && has("proposed stale", status.as_str()) {
                put(&mut n, "status", "rejected");
            }
            else if cmd == "memory-stale" && has("active proposed", status.as_str()) {
                put(&mut n, "status", "stale");
            }
            else if cmd == "memory-retire" && has("active stale", status.as_str()) {
                put(&mut n, "status", "retired");
                put(&mut n, "valid_until", today());
            }
            else {
                return failure("invalid memory transition");
            }
        }
    }
    // Second resolution: hosts order a decision against the proposal it answers, and a date alone cannot.
    put(&mut n, "updated", timestamp(std::time::unix_secs()));
    commit(root, &n, get(args, "if-hash"))
}
