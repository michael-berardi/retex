use core::*;
// Ordered key/value pairs. Keep ownership of values independent of JSON arenas.
pub fn fields() -> Vec<String> {
    let a: Vec<String> = Vec::new ();
    a
}

pub fn get(a: &Vec<String>, key: &str) -> String {
    let mut i = 0;
    while i < (a.len() as i64) {
        if a[i] == key {
            return a[i + 1].clone();
        }
        i = i + 2;
    }
    String::new ()
}

pub fn put(a: &mut Vec<String>, key: &str, v: &str) {
    let mut i = 0;
    while i < (a.len() as i64) {
        if a[i] == key {
            a[i + 1] = v.to_string();
            return;
        }
        i = i + 2;
    }
    a.push(key.to_string());
    a.push(v.to_string());
}

pub fn opt(a: &Vec<String>, k: &str, fallback: &str) -> String {
    let x = get(a, k);
    if x.len() == 0 {
        return fallback.to_string();
    } x
}

pub fn num(s: &str) -> i64 {
    s.parse_i64().unwrap_or(0)
}

pub fn append(a: &mut Vec<String>, k: &str, v: &str, sep: &str) {
    let mut s = get(&*a, k);
    if s.len()>0 {
        s.push_str(sep);
    }
    s.push_str(v);
    put(a, k, s.as_str());
}

pub fn has(items: &str, v: &str) -> bool {
    for x in items.split(" ") {
        if x == v {
            return true;
        }
    }
    false
}

pub fn unique(v: &mut Vec<String>, s: &str) {
    for i in 0..v.len() {
        if v[i] == s {
            return;
        }
    }
    v.push(s.to_string());
}

pub fn sorted(v: &mut Vec<String>) {
    for i in 1..v.len() {
        let mut j = i as i64;
        while j>0 && v[j]<v[j - 1] {
            let tmp = v[j].clone();
            v[j] = v[j - 1].clone();
            v[j - 1] = tmp;
            j = j - 1;
        }
    }
}

pub fn head(s: &str, sep: &str) -> String {
    let p = s.find(sep);
    if p<0 {
        return s.to_string();
    } s.slice(0, p)
}

pub fn tail(s: &str, sep: &str) -> String {
    let p = s.find(sep);
    if p<0 {
        return String::new ();
    } s.slice(p + (sep.len() as i64), s.len())
}

pub fn prefix(s: &str, n: i64) -> String {
    if n >= (s.len() as i64) {
        return s.to_string();
    }
    let mut end = n;
    while end>0 && s[end] >= 128 && s[end]<192 {
        end = end - 1;
    }
    s.slice(0, end)
}

pub fn q(s: &str) -> String {
    let mut out = "\"".to_string();
    let mut from = 0;
    for i in 0..s.len() {
        let c = s[i] as i64;
        if c<32 || c == 34 || c == 92 {
            out.push_str(s.slice(from, i));
            if c == 34 {
                out.push_str("\\\"");
            }
            else if c == 92 {
                out.push_str("\\\\");
            }
            else {
                let digits = "0123456789abcdef";
                out.push_str("\\u00");
                out.push_str(digits.slice(c / 16, c / 16 + 1));
                out.push_str(digits.slice(c % 16, c % 16 + 1));
            }
            from = (i as i64) + 1;
        }
    }
    out.push_str(s.slice(from, s.len()));
    out.push_str("\"");
    out
}

pub fn canonical(raw: &str) -> String {
    let parsed = std::json::parse(raw);
    if parsed.is_err() {
        return "null".to_string();
    }
    std::json::stringify_canonical(parsed.unwrap())
}

pub fn unquote(s: &str) -> String {
    if !s.starts_with("\"") {
        return s.to_string();
    }
    let v = std::json::parse(s);
    if v.is_err() {
        return String::new ();
    }
    v.unwrap().as_str().clone()
}
// Split a validated, compact JSON container at its top-level commas.
// Never transfer borrowed children out of the parser's arena.
pub fn parts(text: &str) -> Vec<String> {
    let mut out = fields();
    let mut quoted = false;
    let mut escape = false;
    let mut start = 1;
    let mut depth = 0;
    for i in 0..text.len() {
        let c = text[i];
        if quoted {
            if escape {
                escape = false;
            }
            else if c == 92 {
                escape = true;
            }
            else if c == 34 {
                quoted = false;
            }
        } else if c == 34 {
            quoted = true;
        }
        else {
            if depth == 1 && (c == 44 || c == 125 || c == 93) {
                if (i as i64)>start {
                    out.push(text.slice(start, i));
                }
                start = (i as i64) + 1;
            }
            if c == 123 || c == 91 {
                depth = depth + 1;
            }
            else if c == 125 || c == 93 {
                depth = depth - 1;
            }
        }
    }
    out
}

pub fn pairs(s: &str) -> Vec<String> {
    let mut a = fields();
    let text = canonical(s);
    if text.starts_with("{") {
        for row in parts(text.as_str()) {
            let mut escaped = false;
            for i in 1..row.len() {
                if escaped {
                    escaped = false;
                }
                else if row[i] == 92 {
                    escaped = true;
                }
                else if row[i] == 34 {
                    a.push(unquote(row.slice(0, i + 1)));
                    a.push(unquote(row.slice(i + 2, row.len())));
                    break;
                }
            }
        }
    }
    a
}

pub fn json_get(s: &str, key: &str) -> String {
    let a = pairs(s);
    get(&a, key)
}

pub fn items(s: &str) -> Vec<String> {
    let mut out = fields();
    let text = canonical(s);
    if text.starts_with("[") {
        for raw in parts(text.as_str()) {
            out.push(unquote(raw.as_str()));
        }
    }
    out
}

pub fn array(v: &Vec<String>) -> String {
    format!("[{}]", v.join(","))
}

pub fn strings(v: &Vec<String>) -> String {
    let mut a = fields();
    for i in 0..v.len() {
        a.push(q(v[i].as_str()));
    } array(&a)
}

pub fn failure(msg: &str) -> String {
    format!("!{}", msg)
}

#[test]
fn json_roundtrip() {
    let a = pairs("{\"k\":\"hi\\nthere\",\"v\":[1,2]}");
    assert_eq!(get(&a, "k"), "hi\nthere");
    assert_eq!(items(get(&a, "v")).len(), 2);
    assert_eq!(unquote(q("é\t\"")), "é\t\"");
    assert_eq!(prefix("a🍎", 3), "a");
}
