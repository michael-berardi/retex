use core::*;
use util::*;
use store::*;
use mutate::*;
use reports::*;
use memory::*;

pub fn execute(root: &str, cmd: &str, args: &Vec<String>, writing: bool) -> String {
    if !state_ok(root) {
        return failure("unsafe state path");
    }
    if cmd == "init" || cmd == "memory-init" {
        return init_vault(root, cmd == "memory-init");
    }
    let mut errors = fields();
    let mut notes: Vec<Vec<String >> = Vec::new ();
    scan(root, &mut errors, &mut notes);
    if cmd == "doctor" || cmd == "memory-doctor" {
        return doctor(root, &notes, &mut errors, cmd == "memory-doctor");
    }
    if writing && errors.len()>0 {
        return failure(errors.join("; "));
    }
    if has("show read links", cmd) {
        let idx = locate(root, &notes, get(args, "target"));
        if idx<0 {
            return failure("note not found or ambiguous");
        }
        if cmd == "links" {
            return graph(root, &notes, idx);
        }
        let n: Vec<String> = notes[idx].clone();
        return detail(root, &n, true);
    }
    if has("create set move archive undo", cmd) {
        return mutate(root, &notes, cmd, args);
    }
    if has("list query search recall count board views vocabulary schema stats memory-context memory-review memory-recall", cmd) {
        return report(root, &notes, cmd, args);
    }
    if cmd.starts_with("memory-") {
        return memory(root, &notes, cmd, args);
    }
    failure("unknown command")
}

pub fn dispatch(root: &str, cmd: &str, args: &Vec<String>) -> String {
    if root.len() == 0 || root == "/" || !std::fs::is_dir(root) {
        return failure("invalid vault");
    }
    for i in 0..args.len() {
        if !clean(args[i].as_str()) || args[i].contains("\r") {
            return failure("invalid control character");
        }
    }
    for key in "limit budget".split(" ") {
        let value = get(args, key.as_str());
        if value.len()>0 && value.parse_i64().is_err() {
            return failure("invalid numeric option");
        }
    }
    if has("init memory-init create set move archive undo memory-propose memory-promote memory-reject memory-stale memory-retire memory-cite", cmd) {
        let fd = lock(root);
        if fd<0 {
            return failure("cannot lock vault");
        }
        let result = execute(root, cmd, args, true);
        unlock(fd);
        return result;
    }
    execute(root, cmd, args, false)
}
