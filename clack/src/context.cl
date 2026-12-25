use util::*;
use store::*;
use query::*;

fn review_row(n: &Vec<String>) -> String {
    let mut evidence = fields();
    let mut sessions = fields();
    let mut operator = false;
    let raw = get(n, "evidence");
    let mut lines = raw.split("\n");
    if raw.starts_with("[") {
        lines = yaml::tags(raw.as_str());
    }
    for line in lines {
        let source = line.trim_ascii();
        if source.len()>0 {
            if source.starts_with("operator:") {
                operator = true;
            }
            unique(&mut sessions, head(source.as_str(), "#"));
            evidence.push(source);
        }
    }
    let support = num(get(n, "support"));
    let kind = get(n, "kind");
    let ready = operator && kind == "correction" && support >= 2 && sessions.len() >= 2;
    format!("{{\"created\":{},\"distinctSessions\":{},\"evidence\":{},\"key\":{},\"kind\":{},\"promoteReady\":{},\"support\":{},\"title\":{}}}", q(get(n, "created")), sessions.len(), strings(&evidence), q(get(n, "key")), q(kind.as_str()), ready, support, q(get(n, "title")))
}

pub fn review(rows: &Vec<Vec<String >>, args: &Vec<String>) -> String {
    let mut order: Vec<i64> = Vec::new ();
    let mut weights: Vec<i64> = Vec::new ();
    let mut ties = fields();
    for i in 0..rows.len() {
        let n: Vec<String> = rows[i].clone();
        weights.push(num(get(&n, "support")));
        ties.push(format!("{}:{}", get(&n, "created"), get(&n, "key")));
        let mut j = i as i64;
        order.push(j);
        while j>0 {
            let prev = order[j - 1];
            if weights[prev]>weights[i] || weights[prev] == weights[i] && ties[prev]<=ties[i] {
                break;
            }
            order[j] = prev;
            j = j - 1;
        }
        order[j] = i as i64;
    }
    let mut result = fields();
    let stop = bounded(args, 10000);
    for i in 0..order.len() {
        if (i as i64) >= stop { break; }
        let n: Vec<String> = rows[order[i]].clone();
        result.push(review_row(&n));
    }
    array(&result)
}

// ISO-8601 UTC timestamps in the memory ledger. Missing dates get no decay.
fn decay(s: &str, half_life: i64, now: i64) -> f64 {
    if s.len() != 20 || !is_date(s.slice(0, 10)) || !s.ends_with("Z") {
        return 1.0;
    }
    let mut year = num(s.slice(0, 4));
    let mut month = num(s.slice(5, 7));
    if month <= 2 {
        year = year - 1;
        month = month + 12;
    }
    let days = 365 * year + year / 4 - year / 100 + year / 400 + (153 * (month - 3) + 2) / 5 + num(s.slice(8, 10)) - 719469;
    let seconds = days * 86400 + num(s.slice(11, 13)) * 3600 + num(s.slice(14, 16)) * 60 + num(s.slice(17, 19));
    if seconds >= now { return 1.0; }
    std::math::pow(2.0, ((seconds - now) as f64) / (86400.0 * (half_life as f64)))
}

fn capped(n: i64, max: i64) -> i64 {
    if n<0 { return 0; }
    if n>max { return max; }
    n
}

fn score(n: &Vec<String>, usage: &Vec<String>, now: i64) -> f64 {
    let kind = get(n, "kind");
    let mut weight = 0.14;
    if kind == "correction" { weight = 0.35; }
    if kind == "gotcha" { weight = 0.28; }
    if kind == "decision" { weight = 0.21; }
    if kind == "procedure" { weight = 0.175; }
    let support = capped(num(get(n, "support")), 4);
    let record = pairs(get(usage, get(n, "key")));
    let cites = capped(num(opt(&record, "cited", get(n, "cited"))), 3);
    let hits = capped(num(opt(&record, "recall_hits", get(n, "recall_hits"))), 3);
    let recent = decay(opt(&record, "last_used", get(n, "last_used")), 60, now);
    weight + 0.0625 * (support as f64) + 0.2 * decay(get(n, "updated"), 90, now) + 0.2 * recent * (capped(cites + hits, 3) as f64) / 3.0
}

// Supported memories precede single-source entries. Tie-break on key rather
// than directory enumeration order, and never update the usage sidecar here.
fn ranked(root: &str, rows: &Vec<Vec<String >>, scores: &mut Vec<f64>, order: &mut Vec<i64>) {
    let mut usage = fields();
    let rel = ".retex/memory-usage.json";
    if confined(root, rel) && std::fs::is_file(path_join(root, rel)) {
        usage = pairs(json_get(readfile(path_join(root, rel)), "records"));
    }
    let now = std::time::unix_secs();
    let mut priorities: Vec<f64> = Vec::new ();
    let mut keys = fields();
    for i in 0..rows.len() {
        let n: Vec<String> = rows[i].clone();
        let mut priority = score(&n, &usage, now);
        scores.push(priority);
        if num(get(&n, "support")) >= 2 { priority = priority + 1.0; }
        priorities.push(priority);
        keys.push(get(&n, "key"));
        let mut j = i as i64;
        order.push(j);
        while j>0 {
            let prev = order[j - 1];
            if priorities[prev]>priority || priorities[prev] == priority && keys[prev]<=keys[i] { break; }
            order[j] = prev;
            j = j - 1;
        }
        order[j] = i as i64;
    }
}

fn summary(body: &str) -> String {
    let line = head(body, "\n\n").replace("\n", " ");
    for i in 1..line.len() {
        if line[i] == 32 && (line[i - 1] == 46 || line[i - 1] == 63 || line[i - 1] == 33) {
            return line.slice(0, i);
        }
    }
    line
}

fn frame(heading: &str, total: i64, shown: i64, lines: &str) -> String {
    let mut text = format!("## {} ({} of {} active)\n", heading, shown, total);
    text.push_str(lines);
    if shown<total {
        text.push_str(format!("\n({} more active memories; run: retex memory recall \"<topic>\")\n", total - shown));
    }
    text
}

fn bullet(n: &Vec<String>, full: bool, first: bool) -> String {
    let title = get(n, "title").replace("\n", " ");
    let mut line = String::new ();
    if first {
        line.push_str("\n");
        if !full { line.push_str("Index (recall a line's words to load it):\n"); }
    }
    if full {
        line.push_str(format!("- **{}** — {} (key: {})\n", title, summary(get(n, "@body")), get(n, "key")));
    } else {
        line.push_str(format!("- {}\n", prefix(title.as_str(), 200)));
    }
    line
}

fn heading(args: &Vec<String>) -> String {
    let text = get(args, "heading").trim_ascii();
    if text.len() == 0 || text.len()>60 || text.contains("\n") || text.contains("#") || text.contains("<") || text.contains(">") || text.contains("*") {
        return "Agent memory".to_string();
    }
    text
}

pub fn pack_memory(root: &str, rows: &Vec<Vec<String >>, args: &Vec<String>) -> String {
    let cap = num(opt(args, "budget", "6000"));
    if cap<1 || cap>8000 { return failure("--budget must be an integer from 1 through 8000"); }
    let heading = heading(args);
    let total = rows.len() as i64;
    let mut scores: Vec<f64> = Vec::new ();
    let mut order: Vec<i64> = Vec::new ();
    ranked(root, rows, &mut scores, &mut order);
    let mut lines = String::new ();
    let mut records = fields();
    let mut full = 0;
    let mut index = 0;
    let mut detailed = true;
    for i in 0..order.len() {
        let k = order[i];
        let n: Vec<String> = rows[k].clone();
        let shown = full + index + 1;
        let header = frame(heading.as_str(), total, shown, "");
        let used = (header.len() as i64) + (lines.len() as i64);
        let mut line = bullet(&n, detailed, detailed && full == 0 || !detailed && index == 0);
        if detailed && (!fits(cap, used, line.len() as i64) || full >= 12 && !fits(cap * 60 / 100, used, line.len() as i64)) {
            detailed = false;
            line = bullet(&n, false, true);
        }
        if !fits(cap, used, line.len() as i64) { continue; }
        lines.push_str(line.as_str());
        let mut mode = "full".to_string();
        if detailed { full = full + 1; }
        else { index = index + 1; mode = "index".to_string(); }
        records.push(format!("{{\"key\":{},\"mode\":{},\"score\":{},\"title\":{}}}", q(get(&n, "key")), q(mode.as_str()), scores[k], q(get(&n, "title"))));
    }
    let mut pack = frame(heading.as_str(), total, full + index, lines.as_str());
    if (pack.len() as i64)>cap { pack = String::new (); }
    let mut harness = String::new ();
    if get(args, "harness").len()>0 { harness = format!(",\"harness\":{}", q(get(args, "harness"))); }
    format!("{{\"budget\":{},\"countersUpdated\":false,\"emitted\":{},\"fullCount\":{},\"fullShare\":60,\"indexCount\":{},\"indexTitleWidth\":200,\"pack\":{},\"records\":{},\"scope\":{},\"totalActive\":{},\"usedBytes\":{}{}}}", cap, full + index, full, index, q(pack.as_str()), array(&records), q(opt(args, "scope", "global")), total, pack.len(), harness)
}
