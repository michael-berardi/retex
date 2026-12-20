// Contracts use mathematical integers; at the boundary, all lengths are UTF-8 bytes.
pub fn budget(n: i64) -> i64
    ensures { result >= 256 && result <= 1000000 }
{
    if n < 256 {
        return 256;
    }
    if n > 1000000 {
        return 1000000;
    }
    n
}

pub fn limit(n: i64) -> i64
    ensures { result >= 1 && result <= 10000 }
{
    if n < 1 {
        return 1;
    }
    if n > 10000 {
        return 10000;
    }
    n
}

pub fn remaining(cap: i64, used: i64) -> i64
    requires { cap >= 0 && used >= 0 && used <= cap }
    ensures { result >= 0 && result <= cap - used }
{
    cap - used
}

// String primitives are not in Clack's arithmetic proof fragment. Prove
// the decision over the three independently measured hazard indicators.
pub fn path_gate(absolute: i64, nul: i64, traversal: i64) -> i64
    ensures { result == 0 || (absolute == 0 && nul == 0 && traversal == 0) }
{
    if absolute != 0 {
        return 0;
    }
    if nul != 0 {
        return 0;
    }
    if traversal != 0 {
        return 0;
    }
    1
}

pub fn clean(s: &str) -> bool {
    // C string literals truncate at NUL; inspect bytes, including JSON \u0000.
    for i in 0..s.len() {
        if s[i] == 0 {
            return false;
        }
    }
    true
}

pub fn safe(s: &str) -> bool {
    if s.len() == 0 || s.contains("\\") || s.contains("//") || s.ends_with("/") {
        return false;
    }
    if s.starts_with(".") || s.contains("/.") {
        return false;
    }
    path_gate(s.starts_with("/") as i64, (!clean(s)) as i64, s.contains("..") as i64) == 1
}

#[test]
fn bounds() {
    assert_eq!(budget(-8), 256);
    assert_eq!(budget(12000), 12000);
    assert_eq!(budget(9000000), 1000000);
    assert_eq!(limit(0), 1);
    assert_eq!(limit(10001), 10000);
    assert_eq!(remaining(256, 256), 0);
}

#[test]
fn paths() {
    assert!(safe("Notes/abc.md"));
    assert!(!safe("/outside"));
    assert!(!safe("a/../b"));
    let bad = std::json::parse("\"ab\\u0000cd\"").unwrap().as_str().clone();
    assert!(!safe(bad.as_str()));
}
