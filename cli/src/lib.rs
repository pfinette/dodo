// Dodo core. Every rule, query and write lives here. The CLI and `dodo serve` are thin shells over `cmd::dispatch`.

pub mod agenda;
pub mod capture;
pub mod cmd;
pub mod dates;
pub mod db;
pub mod export;
pub mod fetch;
pub mod log;
pub mod parse;
pub mod plan;
pub mod project;
pub mod repeat;
pub mod serve;
pub mod store;
pub mod things;
pub mod views;
