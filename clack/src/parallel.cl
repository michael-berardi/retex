use util::*;

// Clack 0.3 worker arguments are integers, not shared references. Each
// worker owns one endpoint of a private local stream. Requests contain
// paths; replies contain length-prefixed source bytes, in path order.
extern "C" {
    #[axiom]
    fn socketpair(domain: i32, kind: i32, protocol: i32, pair: &mut i32) -> i32;
    #[axiom]
    fn read(fd: i32, dst: &mut _, count: usize) -> i64;
    #[axiom]
    fn write(fd: i32, src: &_, count: usize) -> i64;
    #[axiom]
    fn shutdown(fd: i32, how: i32) -> i32;
}

fn send_all(fd: i32, s: &str) -> bool {
    let mut i = 0;
    let len = s.len() as i64;
    while i<len {
        let n = unsafe {
            write(fd, &s[i], (len - i) as usize)
        };
        if n <= 0 {
            return false;
        }
        i = i + n;
    }
    true
}

fn receive(fd: i32) -> String {
    let mut buffer = "................................................................".to_string();
    while buffer.len()<16384 {
        buffer.push_str(buffer.clone());
    }
    let mut data = String::new ();
    while true {
        let n = unsafe {
            read(fd, &mut buffer[0], 16384)
        };
        if n <= 0 {
            break;
        }
        data.push_str(buffer.slice(0, n));
    }
    data
}

fn reader(arg: i64) -> i64 {
    let fd = arg as i32;
    let request = receive(fd);
    let mut out = String::new ();
    for p in request.split("\n") {
        let read = std::fs::read_to_string(p.as_str());
        if read.is_err() {
            out.push_str("-:");
        }
        else {
            let s = read.unwrap();
            out.push_str(s.len().to_string());
            out.push_str(":");
            out.push_str(s.as_str());
        }
    }
    let ok = send_all(fd, out.as_str());
    unlock(fd);
    ok as i64
}

fn unpack(data: &str, sources: &mut Vec<String>) -> bool {
    let mut i = 0;
    let len = data.len() as i64;
    while i<len {
        let start = i;
        while i<len && data[i] != 58 {
            i = i + 1;
        }
        if i >= len {
            return false;
        }
        let size = data.slice(start, i).parse_i64().unwrap_or(-1);
        i = i + 1;
        if size<0 || size>len - i {
            return false;
        }
        sources.push(data.slice(i, i + size));
        i = i + size;
    }
    true
}

pub fn batch(root: &str, paths: &Vec<String>, sources: &mut Vec<String>) -> bool {
    let len = paths.len() as i64;
    if len<128 || len>2048 || root.contains("\n") {
        return false;
    }
    let mut fds: Vec<i32 >= Vec::new ();
    let mut handles: Vec<i64 >= Vec::new ();
    let mut ok = true;
    for worker in 0..6 {
        let mut group = fields();
        let first = (worker as i64) * len / 6;
        let last = ((worker as i64) + 1) * len / 6;
        for i in first..last {
            if paths[i].contains("\n") {
                ok = false;
                break;
            }
            group.push(store::path_join(root, paths[i].as_str()));
        }
        let mut pair: [i32; 2] = [0; 2];
        if !ok || unsafe {
            socketpair(1, 1, 0, &mut pair[0])
        } != 0 {
            ok = false;
            break;
        }
        let t = std::thread::spawn(reader, pair[1] as i64);
        if t<0 {
            unlock(pair[0]);
            unlock(pair[1]);
            ok = false;
            break;
        }
        handles.push(t);
        fds.push(pair[0]);
        if !send_all(pair[0], group.join("\n")) {
            ok = false;
        }
        unsafe {
            shutdown(pair[0], 1);
        }
    }
    for j in 0..fds.len() {
        let data = receive(fds[j]);
        unlock(fds[j]);
        let done = std::thread::join(handles[j]);
        if done != 1 || !unpack(data.as_str(), &mut *sources) {
            ok = false;
        }
    }
    ok && sources.len() == paths.len()
}
