use core::*;
use util::*;

pub fn valid_key(k: &str) -> bool {
    k.len()>0 && !k.starts_with("@") && !k.starts_with("#") && k != "---" && !k.contains(":") && !k.contains("\n") && !k.contains("\r") && clean(k) && k.trim_ascii() == k
}

// Find a comment or flow-list separator outside scalar quotes and nested
// collections. A quote in a plain word (e.g. O'Brien) is not an opener.
fn separator(s: &str, start: i64, comma: bool) -> i64 {
    let mut i = start;
    let mut quote = 0;
    let mut depth = 0;
    let mut first = true;
    while i<(s.len() as i64) {
        let c = s[i] as i64;
        if quote != 0 {
            if quote == 34 && c == 92 {
                i = i + 1;
            }
            else if c == quote {
                if quote == 39 && i + 1<(s.len() as i64) && s[i + 1] == 39 {
                    i = i + 1;
                }
                else {
                    quote = 0;
                }
            }
        } else if c == 35 && (i == start || s[i - 1] == 32 || s[i - 1] == 9) {
            return i;
        }
        else if c == 44 && comma && depth == 0 {
            return i;
        }
        else if c != 32 && c != 9 {
            if first && (c == 34 || c == 39) {
                quote = c;
            }
            if (c == 91 || c == 123) && first {
                depth = depth + 1;
            }
            if (c == 93 || c == 125) && depth>0 {
                depth = depth - 1;
            }
            first = c == 44 || c == 91 || c == 123 || c == 58;
        }
        i = i + 1;
    }
    if quote != 0 || depth != 0 {
        return -1;
    }
    i
}

fn scalar(v: &str) -> String {
    if v.starts_with("\"") {
        return unquote(v);
    }
    if v.starts_with("'") && v.ends_with("'") && v.len()>1 {
        return v.slice(1, v.len() - 1).replace("''", "'");
    }
    v.to_string()
}

pub fn tags(s: &str) -> Vec<String> {
    let mut a = fields();
    let mut text = s.to_string();
    if s.starts_with("[") && s.ends_with("]") {
        text = s.slice(1, s.len() - 1);
    }
    let mut i = 0;
    while i<(text.len() as i64) {
        let end = separator(text.as_str(), i, true);
        if end<0 {
            break;
        }
        let t = scalar(text.slice(i, end).trim_ascii());
        if t.len()>0 {
            unique(&mut a, t.as_str());
        }
        i = end + 1;
    }
    a
}

// Preserve nested mappings and sequences as the parent property's text.
// Only top-level properties participate in filtering and identity.
fn continuations(key: &str, raw: &str, v: &str, block: bool, value: &mut String) -> bool {
    let mut indent = -1;
    let mut list = fields();
    let mut blank = 0;
    for row in tail(raw, "\n").split("\n") {
        let line = row.trim_ascii();
        if block {
            if line.len() == 0 {
                blank = blank + 1;
                continue;
            }
            if indent<0 {
                indent = 0;
                while indent<(row.len() as i64) && (row[indent] == 32 || row[indent] == 9) {
                    indent = indent + 1;
                }
            }
            if value.len()>0 {
                if v.starts_with("|") {
                    value.push_str("\n");
                }
                else if blank == 0 {
                    value.push_str(" ");
                }
            }
            while blank>0 {
                value.push_str("\n");
                blank = blank - 1;
            }
            let mut cut = 0;
            while cut<indent && cut<(row.len() as i64) && (row[cut] == 32 || row[cut] == 9) {
                cut = cut + 1;
            }
            value.push_str(row.slice(cut, row.len()));
        } else if line.len()>0 && !line.starts_with("#") {
            if line.starts_with("- ") && (key == "tags" || key == "evidence") {
                let item = line.slice(2, line.len()).trim_ascii();
                let stop = separator(item.as_str(), 0, false);
                if stop<0 {
                    return false;
                }
                list.push(scalar(item.slice(0, stop).trim_ascii()));
            } else {
                if value.len()>0 {
                    value.push_str("\n");
                }
                value.push_str(row.as_str());
            }
        }
    }
    if list.len()>0 {
        if key == "tags" {
            *value = strings(&list);
        } else {
            *value = list.join("\n");
        }
    }
    true
}

fn property(key: &str, raw: &str, a: &mut Vec<String>) -> bool {
    let mut first = head(raw, "\n").trim_ascii();
    let folded = raw.contains("\n") && separator(first.as_str(), 0, false)<0;
    if folded {
        let mut parts = fields();
        for line in raw.split("\n") {
            parts.push(line.trim_ascii());
        }
        first = parts.join(" ").replace("\\ ", " ");
    }
    let end = separator(first.as_str(), 0, false);
    if end<0 {
        return false;
    }
    let v = first.slice(0, end).trim_ascii();
    if v.starts_with("\"") && !v.ends_with("\"") {
        return false;
    }
    let block = v.starts_with("|") || v.starts_with(">");
    let mut value = String::new ();
    if !block {
        value = scalar(v.as_str());
    }
    if key == "tags" && (v.starts_with("\"") || v.starts_with("'")) {
        value = q(value.as_str());
    }
    if v.starts_with("\"") && v.len()>2 && value.len() == 0 {
        value = v.slice(1, v.len() - 1);
    }
    if !folded && raw.contains("\n") {
        if !continuations(key, raw, v.as_str(), block, &mut value) {
            return false;
        }
    }
    a.push(key.to_string());
    a.push(value);
    true
}

// Scan bytes once. Ordinary unquoted scalar fields require just the two
// slices stored in the note. Slower YAML forms consume all continuation lines.
fn space(c: i64) -> bool {
    c == 32 || c == 9 || c == 13
}

fn complex(c: i64, last: i64) -> bool {
    c == 34 || c == 39 || c == 124 || c == 62 || c == 123 || (c == 91 && last != 93)
}

fn continuation(c: i64) -> bool {
    c == 32 || c == 9 || c == 10 || c == 13 || c == 35
}

fn duplicate(a: &Vec<String>, key: &str) -> bool {
    let mut j = 2;
    while j<(a.len() as i64) {
        if a[j] == key {
            return true;
        } j = j + 2;
    }
    false
}

fn key_at(s: &str, row: i64, colon: i64, a: &Vec<String>) -> String {
    if space(s[row] as i64) || colon <= row || s[row] == 64 {
        return String::new ();
    }
    let mut last = colon;
    while last>row && space(s[last - 1] as i64) {
        last = last - 1;
    }
    let mut key = s.slice(row, last);
    if s[row] == 34 || s[row] == 39 {
        key = scalar(key.as_str());
        if !valid_key(key.as_str()) {
            return String::new ();
        }
    }
    if duplicate(a, key.as_str()) {
        return String::new ();
    }
    key
}

fn value_at(s: &str, colon: i64, stop: i64, next: i64, slow: bool, key: &str, a: &mut Vec<String>) -> i64 {
    let mut i = next;
    let mut end = stop;
    let mut special = slow;
    let len = s.len() as i64;
    let mut from = colon + 1;
    while from<end && space(s[from] as i64) {
        from = from + 1;
    }
    while i<len && (continuation(s[i] as i64) || (s[i] == 45 && i + 1<len && s[i + 1] == 32)) {
        special = true;
        while i<len && s[i] != 10 {
            i = i + 1;
        }
        end = i;
        if i<len {
            i = i + 1;
        }
    }
    if from<end && complex(s[from] as i64, s[end - 1] as i64) {
        special = true;
    }
    if special {
        if !property(key, s.slice(from, end), &mut *a) {
            return -2;
        }
    } else {
        a.push(key.to_string());
        a.push(s.slice(from, end));
    }
    i
}

fn front(s: &str, start: i64, a: &mut Vec<String>) -> i64 {
    let len = s.len() as i64;
    let mut i = start;
    while i<len {
        let row = i;
        let mut colon = -1;
        let mut special = false;
        while i<len && s[i] != 10 {
            if s[i] == 58 && colon<0 {
                colon = i;
            }
            if s[i] == 35 {
                special = true;
            }
            i = i + 1;
        }
        let mut end = i;
        while end>row && space(s[end - 1] as i64) {
            end = end - 1;
        }
        if i<len {
            i = i + 1;
        }
        if end == row || s[row] == 35 {
            continue;
        }
        if end - row == 3 && (s.slice(row, end) == "---" || s.slice(row, end) == "...") {
            return i;
        }
        let key = key_at(s, row, colon, &*a);
        if key.len() == 0 {
            return -2;
        }
        i = value_at(s, colon, end, i, special, key.as_str(), &mut *a);
        if i<0 {
            return i;
        }
    }
    - 1
}

pub fn parse_fields(rel: &str, source: &str, body: bool, digest: bool) -> Vec<String> {
    let mut a = fields();
    a.push("@rel".to_string());
    a.push(rel.to_string());
    if !clean(source) {
        put(&mut a, "@error", "NUL in source");
        return a;
    }
    let mut pos = 0;
    if source.starts_with("---\n") {
        pos = 4;
    }
    else if source.starts_with("---\r\n") {
        pos = 5;
    }
    else if source == "---" {
        pos = 3;
    }
    else if source.starts_with("\u{feff}---\n") {
        pos = 7;
    }
    else if source.starts_with("\u{feff}---\r\n") {
        pos = 8;
    }
    if pos>0 {
        pos = front(source, pos, &mut a);
        if pos<0 {
            if pos == -1 {
                put(&mut a, "@error", "unterminated frontmatter");
            }
            else {
                put(&mut a, "@error", "malformed frontmatter");
            }
            return a;
        }
    }
    if digest {
        put(&mut a, "@hash", std::crypto::sha256::hex(source));
    }
    if body {
        let mut text = source.slice(pos, source.len()).trim_ascii();
        if text.contains("\r\n") {
            text = text.replace("\r\n", "\n");
        }
        a.push("@body".to_string());
        a.push(text);
    }
    if get(&a, "title").len() == 0 {
        let mut title = std::path::stem(rel);
        while pos + 1<(source.len() as i64) {
            let heading = source[pos] == 35 && source[pos + 1] == 32;
            let begin = pos;
            while pos<(source.len() as i64) && source[pos] != 10 {
                pos = pos + 1;
            }
            if heading {
                title = source.slice(begin + 2, pos).trim_ascii();
                break;
            }
            pos = pos + 1;
        }
        put(&mut a, "title", title.as_str());
        put(&mut a, "@inferred", "true");
    }
    a
}
