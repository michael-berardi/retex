use core::*;
use util::*;
use store::*;
use mutate::*;
use query::*;

pub fn targets(body: &str) -> Vec<String> {
    let mut links = fields();
    let mut first = true;
    for part in body.split("[[") {
        if first {
            first = false;
            continue;
        }
        if part.contains("]]") {
            let target = head(head(head(part.as_str(), "]]"), "|"), "#").trim();
            if target.len()>0 {
                unique(&mut links, target.as_str());
            }
        }
    }
    links
}

// Build aliases in scan order once, preserving first-match resolution.
fn alias(index: &mut Map<String, i64>, name: &str, i: i64) {
    if name.len()>0 && !index.contains_key(name) {
        index.insert(name.to_string(), i);
    }
}

fn aliases(notes: &Vec<Vec<String >>) -> Map<String, i64> {
    let mut index: Map<String, i64 >= Map::new ();
    for i in 0..notes.len() {
        let n: Vec<String >= notes[i].clone();
        let rel = get(&n, "@rel").to_lowercase();
        alias(&mut index, get(&n, "id").to_lowercase(), i as i64);
        alias(&mut index, get(&n, "title").to_lowercase(), i as i64);
        alias(&mut index, rel.as_str(), i as i64);
        alias(&mut index, rel.slice(0, rel.len() - 3), i as i64);
        alias(&mut index, std::path::stem(rel.as_str()), i as i64);
        alias(&mut index, get(&n, "key").to_lowercase(), i as i64);
    }
    index
}

pub fn graph(root: &str, notes: &Vec<Vec<String >>, idx: i64) -> String {
    let index = aliases(notes);
    let mut outgoing = fields();
    let mut incoming = fields();
    let mut broken = fields();
    for i in 0..notes.len() {
        let n: Vec<String> = notes[i].clone();
        for target in targets(get(&n, "@body")) {
            let j = index.get(target.to_lowercase()).unwrap_or(-1);
            if (i as i64) == idx {
                if j<0 {
                    broken.push(target);
                } else {
                    let other: Vec<String> = notes[j].clone();
                    unique(&mut outgoing, detail(root, &other, false));
                }
            }
            if j == idx {
                unique(&mut incoming, detail(root, &n, false));
            }
        }
    }
    format!("{{\"outgoing\":{},\"backlinks\":{},\"unresolved\":{}}}", array(&outgoing), array(&incoming), strings(&broken))
}

pub fn doctor(root: &str, notes: &Vec<Vec<String >>, errors: &mut Vec<String>, memory: bool) -> String {
    let cfg = config(root);
    if cfg.len()>0 && !canonical(cfg.as_str()).starts_with("{") {
        errors.push("malformed config.json".to_string());
    }
    for rec in items(json_get(cfg.as_str(), "recordTypes")) {
        let dir = json_get(rec.as_str(), "folder");
        if dir.len()>0 && (!safe(dir.as_str()) || !confined(root, dir.as_str())) {
            errors.push(format!("unsafe schema folder {}", dir));
        }
    }
    let mut count = 0;
    let index = aliases(notes);
    let mut keys = fields();
    for i in 0..notes.len() {
        let n: Vec<String> = notes[i].clone();
        let rel = get(&n, "@rel");
        if memory && get(&n, "type") != "memory" {
            continue;
        }
        count = count + 1;
        let id = get(&n, "id");
        if id.len()>0 && !safe(id.as_str()) {
            errors.push(format!("unsafe id {}", id));
        }
        if get(&n, "type") == "memory" {
            let key = get(&n, "key");
            if !safe(key.as_str()) || rel != format!("Memory/{}.md", key) || !has("proposed active rejected stale retired", get(&n, "status")) || !has("decision preference correction gotcha procedure", get(&n, "kind")) || get(&n, "evidence").len() == 0 || get(&keys, key.as_str()).len()>0 {
                errors.push(format!("invalid memory {}", rel));
            }
            put(&mut keys, key.as_str(), "1");
        }
        for t in targets(get(&n, "@body")) {
            if index.get(t.to_lowercase()).unwrap_or(-1)<0 {
                errors.push(format!("{}: broken link [[{}]]", rel, t));
            }
        }
    }
    sorted(&mut *errors);
    format!("{{\"ok\":{},\"records\":{},\"issues\":{}}}", errors.len() == 0, count, strings(&*errors))
}

pub fn board(root: &str, notes: &Vec<Vec<String >>, cfg: &str) -> String {
    let mut specs = items(json_get(cfg, "columns"));
    if specs.len() == 0 {
        specs = items("[{\"title\":\"Inbox\",\"statuses\":[\"Inbox\",\"New\"]},{\"title\":\"Qualified\",\"statuses\":[\"Qualified\"]},{\"title\":\"Proposal\",\"statuses\":[\"Proposal\",\"Negotiation\"]},{\"title\":\"Won\",\"statuses\":[\"Won\"]}]");
    }
    let mut labels = fields();
    let mut groups = fields();
    let mut cards = fields();
    for spec in specs {
        let name = json_get(spec.as_str(), "title");
        unique(&mut labels, name.as_str());
        for status in items(json_get(spec.as_str(), "statuses")) {
            put(&mut groups, status.as_str(), name.as_str());
        }
    }
    for i in 0..notes.len() {
        let n: Vec<String> = notes[i].clone();
        let status = opt(&n, "status", "Unsorted");
        let label = opt(&groups, status.as_str(), status.as_str());
        unique(&mut labels, label.as_str());
        append(&mut cards, label.as_str(), detail(root, &n, false), ",");
    }
    let mut columns = fields();
    for label in labels {
        columns.push(format!("{{\"name\":{},\"cards\":[{}]}}", q(label.as_str()), get(&cards, label.as_str())));
    }
    format!("{{\"columns\":{}}}", array(&columns))
}

pub fn schema(notes: &Vec<Vec<String >>, cfg: &str) -> String {
    let mut types = fields();
    let mut props = fields();
    let mut statuses = fields();
    let schemas = items(json_get(cfg, "recordTypes"));
    for i in 0..schemas.len() {
        unique(&mut types, json_get(schemas[i].as_str(), "name"));
    }
    for i in 0..notes.len() {
        let n: Vec<String> = notes[i].clone();
        unique(&mut types, opt(&n, "type", "note"));
        unique(&mut statuses, opt(&n, "status", "Unsorted"));
        let mut j = 0;
        while j<(n.len() as i64) {
            if !n[j].starts_with("@") {
                unique(&mut props, n[j].as_str());
            } j = j + 2;
        }
    }
    sorted(&mut types);
    sorted(&mut props);
    sorted(&mut statuses);
    format!("{{\"recordTypes\":{},\"recordSchemas\":{},\"discoveredProperties\":{},\"statuses\":{},\"coreProperties\":[\"id\",\"type\",\"title\",\"status\",\"tags\",\"archived\",\"created\",\"updated\"]}}", strings(&types), array(&schemas), strings(&props), strings(&statuses))
}

pub fn vocabulary(notes: &Vec<Vec<String >>, max: i64) -> String {
    let mut words = fields();
    let mut counts: Map<String, i64 >= Map::new ();
    let mut sources: Map<String, i64 >= Map::new ();
    for i in 0..notes.len() {
        let n: Vec<String> = notes[i].clone();
        let mut seen = fields();
        for k in "title tags company organization project client product name".split(" ") {
            let line = get(&n, k.as_str()).replace(",", " ").replace("[", "").replace("]", "").replace("\"", "");
            for term in line.split(" ") {
                if term.len()<2 || term.len()>64 || term.contains("/") || term.contains("@") {
                    continue;
                }
                let c = counts.get(term.as_str()).unwrap_or(0);
                if c == 0 {
                    words.push(term.clone());
                }
                counts.insert(term.clone(), c + 1);
                if get(&seen, term.as_str()).len() == 0 {
                    let rows = sources.get(term.as_str()).unwrap_or(0);
                    sources.insert(term.clone(), rows + 1);
                    put(&mut seen, term.as_str(), "1");
                }
            }
        }
    }
    let mut terms = fields();
    for word in words {
        if (terms.len() as i64) >= max {
            break;
        }
        terms.push(format!("{{\"term\":{},\"occurrences\":{},\"sourceCount\":{},\"confidence\":\"medium\"}}", q(word.as_str()), counts.get(word.as_str()).unwrap_or(0), sources.get(word.as_str()).unwrap_or(0)));
    }
    format!("{{\"recordsScanned\":{},\"terms\":{}}}", notes.len(), array(&terms))
}

pub fn view_args(args: &Vec<String>, cfg: &str) -> Vec<String> {
    let mut out = fields();
    for i in 0..args.len() {
        out.push(args[i].clone());
    }
    let view = get(args, "view");
    if view.len() == 0 {
        return out;
    }
    for raw in items(json_get(cfg, "views")) {
        if json_get(raw.as_str(), "name") == view {
            for key in "type status tag".split(" ") {
                let v = json_get(raw.as_str(), key.as_str());
                if v.len()>0 {
                    put(&mut out, key.as_str(), v.as_str());
                }
            }
            let props = pairs(json_get(raw.as_str(), "properties"));
            let mut j = 0;
            while j<(props.len() as i64) {
                append(&mut out, "where", format!("{}={}", props[j], props[j + 1]), "\n");
                j = j + 2;
            }
            return out;
        }
    }
    put(&mut out, "invalid-view", "true");
    out
}

pub fn report(root: &str, notes: &Vec<Vec<String >>, cmd: &str, args: &Vec<String>) -> String {
    let cfg = config(root);
    if cmd == "views" {
        let v = items(json_get(cfg.as_str(), "views"));
        return array(&v);
    }
    if cmd == "schema" {
        return schema(notes, cfg.as_str());
    }
    let options = view_args(args, cfg.as_str());
    if get(&options, "invalid-view") == "true" {
        return failure("unknown view");
    }
    if !valid_filters(&options) {
        return failure("invalid filter");
    }
    if has("search recall memory-recall", cmd) && get(args, "query").trim().len() == 0 {
        return failure("missing query");
    }
    let rows = selected(notes, &options, cmd);
    if cmd == "count" || cmd == "stats" {
        return format!("{{\"count\":{},\"total\":{}}}", rows.len(), notes.len());
    }
    if cmd == "board" {
        return board(root, &rows, cfg.as_str());
    }
    if cmd == "vocabulary" {
        return vocabulary(&rows, bounded(args, 256));
    }
    if cmd == "recall" || cmd == "memory-recall" || cmd == "memory-context" {
        return recall(root, &rows, args, cmd != "recall");
    }
    let mut result = fields();
    let stop = bounded(args, 10000);
    for i in 0..rows.len() {
        if (i as i64) >= stop {
            break;
        }
        let n: Vec<String> = rows[i].clone();
        result.push(detail(root, &n, false));
    }
    array(&result)
}
