mod context;
mod parallel;
mod scan;
mod yaml;
mod mcp;
mod core;
mod util;
mod store;
mod mutate;
mod query;
mod reports;
mod memory;
mod app;
mod cli;
fn main() {
    cli::cli();
}
