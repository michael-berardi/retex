use util::*;
use core::*;
use app::*;

// One allowlist drives both discovery and dispatch. Never use the incoming
// name or an argument as a CLI command. Only the process owns write authority.
fn tools(writable: bool) -> Vec<String> {
    let mut a = fields();
    put(&mut a, "list_notes", "list");
    put(&mut a, "search_notes", "search");
    put(&mut a, "read_note", "show");
    put(&mut a, "query_records", "query");
    put(&mut a, "recall_context", "recall");
    put(&mut a, "get_links", "links");
    put(&mut a, "get_schema", "schema");
    put(&mut a, "get_stats", "stats");
    put(&mut a, "get_board", "board");
    put(&mut a, "memory_context", "memory-context");
    put(&mut a, "memory_recall", "memory-recall");
    put(&mut a, "memory_review", "memory-review");
    if writable {
        put(&mut a, "create_note", "create");
        put(&mut a, "set_property", "set");
        put(&mut a, "move_card", "move");
        put(&mut a, "archive_note", "archive");
        put(&mut a, "memory_propose", "memory-propose");
    }
    a
}

fn input_schema(cmd: &str) -> String {
    let mut params = "type status tag where on_or_before on_or_after archived limit".to_string();
    let mut required = fields();
    if has("search recall memory-recall", cmd) {
        params.push_str(" query budget ranked");
        required.push("query".to_string());
    }
    if cmd == "memory-recall" {
        params.push_str(" project harness scope heading include_proposed");
    }
    if cmd == "board" {
        params.push_str(" view");
    }
    if cmd == "memory-context" {
        params = "budget project harness scope heading include_proposed".to_string();
    }
    if has("schema stats memory-review", cmd) {
        params = String::new ();
    }
    if cmd == "create" {
        params = "title type status tag set body folder".to_string();
        required.push("title".to_string());
    }
    if cmd == "memory-propose" {
        params = "op key record evidence if_hash".to_string();
        required.push("op".to_string());
    }
    if has("show links set move archive", cmd) {
        params = "path id".to_string();
        if has("set move archive", cmd) {
            params.push_str(" expected_hash");
        }
        if cmd == "move" {
            params.push_str(" status");
            required.push("status".to_string());
        }
        if cmd == "set" {
            params.push_str(" key value");
            required.push("key".to_string());
            required.push("value".to_string());
        }
    }
    schema_properties(params.as_str(), &required)
}

fn schema_properties(params: &str, required: &Vec<String>) -> String {
    let mut props = fields();
    for p in params.split(" ") {
        if p.len() == 0 {
            continue;
        }
        let mut typ = "string".to_string();
        if has("budget limit", p.as_str()) {
            typ = "integer".to_string();
        }
        if has("archived ranked include_proposed", p.as_str()) {
            typ = "boolean".to_string();
        }
        if has("record where set on_or_before on_or_after", p.as_str()) {
            props.push(format!("{}:{{\"type\":[\"object\",\"string\"]}}", q(p.as_str())));
            continue;
        }
        props.push(format!("{}:{{\"type\":{}}}", q(p.as_str()), q(typ.as_str())));
    }
    format!("{{\"type\":\"object\",\"properties\":{{{}}},\"required\":{}}}", props.join(","), strings(required))
}

fn list_tools(writable: bool) -> String {
    let allowed = tools(writable);
    let mut out = fields();
    let mut i = 0;
    while i<(allowed.len() as i64) {
        out.push(format!("{{\"name\":{},\"description\":{},\"inputSchema\":{}}}", q(allowed[i].as_str()), q(allowed[i].replace("_", " ")), input_schema(allowed[i + 1].as_str())));
        i = i + 2;
    }
    format!("{{\"tools\":{}}}", array(&out))
}

fn properties(text: &str) -> String {
    if !text.starts_with("{") {
        return text.replace(";", "\n");
    }
    let data = pairs(text);
    let mut values = fields();
    let mut i = 0;
    while i<(data.len() as i64) {
        values.push(format!("{}={}", data[i], data[i + 1]));
        i = i + 2;
    }
    values.join("\n")
}

fn arguments(cmd: &str, raw: &str) -> Vec<String> {
    let data = pairs(raw);
    let mut args = fields();
    for k in "query limit budget type status tag title body ranked folder view project harness scope heading op key record evidence source_harness include_proposed".split(" ") {
        let value = get(&data, k.as_str());
        if value.len()>0 {
            put(&mut args, k.replace("_", "-"), value.as_str());
        }
    }
    put(&mut args, "all", opt(&data, "archived", get(&data, "all")));
    put(&mut args, "target", opt(&data, "path", get(&data, "id")));
    put(&mut args, "if-hash", opt(&data, "expected_hash", opt(&data, "if_hash", get(&data, "if-hash"))));
    for k in "where on_or_before on_or_after".split(" ") {
        put(&mut args, k.replace("_", "-"), properties(get(&data, k.as_str())));
    }
    if cmd == "create" {
        put(&mut args, "set", properties(opt(&data, "set", opt(&data, "properties", get(&data, "metadata")))));
    }
    if cmd == "set" && get(&data, "key").len()>0 {
        let mut i = 0;
        while i<(data.len() as i64) {
            if data[i] == "value" {
                put(&mut args, "set", format!("{}={}", get(&data, "key"), data[i + 1]));
            } i = i + 2;
        }
    }
    args
}

fn rpc_error(id: &str, code: i64, msg: &str) -> String {
    format!("{{\"jsonrpc\":\"2.0\",\"id\":{},\"error\":{{\"code\":{},\"message\":{}}}}}", id, code, q(msg))
}

fn rpc_result(id: &str, value: &str) -> String {
    format!("{{\"jsonrpc\":\"2.0\",\"id\":{},\"result\":{}}}", id, value)
}

fn call_tool(root: &str, writable: bool, id: &str, params: &str) -> String {
    let data = pairs(params);
    let name = get(&data, "name");
    let allowed = tools(writable);
    let cmd = get(&allowed, name.as_str());
    if cmd.len() == 0 {
        return rpc_error(id, -32601, "unknown or disabled tool; writes require --allow-write");
    }
    let raw = opt(&data, "arguments", "{}");
    if !raw.starts_with("{") {
        return rpc_error(id, -32602, "expected arguments object");
    }
    let args = arguments(cmd.as_str(), raw.as_str());
    let mut result = dispatch(root, cmd.as_str(), &args);
    if result.starts_with("!") {
        return rpc_error(id, -32602, result.slice(1, result.len()));
    }
    if cmd == "links" {
        result = format!("{{\"truncated\":false,{}", result.slice(1, result.len()));
    }
    if cmd == "create" {
        let path = json_get(result.as_str(), "path");
        result = format!("{{\"created\":{},{}", q(path.as_str()), result.slice(1, result.len()));
    }
    let value = canonical(result.as_str());
    let content = format!("{{\"content\":[{{\"type\":\"text\",\"text\":{}}}],\"isError\":false}}", q(value.as_str()));
    rpc_result(id, content.as_str())
}

fn respond(root: &str, writable: bool, line: &str) -> String {
    if std::json::parse(line).is_err() {
        return rpc_error("null", -32700, "parse error");
    }
    let text = canonical(line);
    let request = pairs(text.as_str());
    let method = get(&request, "method");
    if get(&request, "jsonrpc") != "2.0" || method.len() == 0 {
        return rpc_error("null", -32600, "invalid request");
    }
    // Preserve id type (the string "1" must not become the number 1).
    let mut id = String::new ();
    for field in parts(text.as_str()) {
        if field.starts_with("\"id\":") {
            id = field.slice(5, field.len());
        }
    }
    if id.len() == 0 || method == "notifications/initialized" {
        return String::new ();
    }
    if id.starts_with("{") || id.starts_with("[") || id == "true" || id == "false" {
        return rpc_error("null", -32600, "invalid id");
    }
    let params = opt(&request, "params", "{}");
    if method == "initialize" {
        let mut version = json_get(params.as_str(), "protocolVersion");
        if !has("2024-11-05 2025-03-26 2025-06-18 2025-11-25", version.as_str()) {
            version = "2024-11-05".to_string();
        }
        let result = format!("{{\"protocolVersion\":{},\"capabilities\":{{\"tools\":{{}}}},\"serverInfo\":{{\"name\":\"retex\",\"version\":\"1.12.10\"}}}}", q(version.as_str()));
        return rpc_result(id.as_str(), result.as_str());
    }
    if method == "ping" {
        return rpc_result(id.as_str(), "{}");
    }
    if method == "tools/list" {
        return rpc_result(id.as_str(), list_tools(writable));
    }
    if method == "tools/call" {
        return call_tool(root, writable, id.as_str(), params.as_str());
    }
    rpc_error(id.as_str(), -32601, "method not found")
}

pub fn serve(root: &str, writable: bool) {
    while true {
        let line = std::io::read_line();
        if line.is_none() {
            break;
        }
        let response = respond(root, writable, line.unwrap());
        if response.len()>0 {
            println!("{}", canonical(response.as_str()));
            std::io::flush();
        }
    }
}
