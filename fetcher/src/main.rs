//! Prints the viewer's GitHub contribution calendar as JSON on stdout.
//!
//! Finds credentials without setup: $GH_TOKEN / $GITHUB_TOKEN, then
//! `gh auth token`, then git's credential helper for https://github.com.
//! Talks only to api.github.com over HTTPS and never prints the token.
//! Always exits 0 with {"ok": false, "error": ...} on failure, so the
//! widget can tell "not signed in" from "offline".

use serde::Deserialize;
use serde_json::{json, Value};
use std::io::{Read, Write};
use std::process::{Command, Stdio};
use std::time::Duration;

const API: &str = "https://api.github.com/graphql";
const MAX_BYTES: u64 = 2 * 1024 * 1024;
const QUERY: &str = "query { viewer { login contributionsCollection { contributionCalendar { \
    totalContributions weeks { contributionDays { date weekday contributionCount contributionLevel } } } } } }";

#[derive(Deserialize)]
struct Resp { data: Option<Data> }
#[derive(Deserialize)]
struct Data { viewer: Option<Viewer> }
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Viewer { login: Option<String>, contributions_collection: Option<Collection> }
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Collection { contribution_calendar: Option<Calendar> }
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Calendar { total_contributions: Option<i64>, #[serde(default)] weeks: Vec<Week> }
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Week { #[serde(default)] contribution_days: Vec<Day> }
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Day {
    date: Option<String>,
    weekday: Option<i64>,
    contribution_count: Option<i64>,
    contribution_level: Option<String>,
}

fn emit(v: Value) -> ! {
    let mut out = std::io::stdout();
    let _ = out.write_all(v.to_string().as_bytes());
    let _ = out.flush();
    std::process::exit(0)
}

/// Runs a credential command without ever letting it prompt.
fn run(cmd: &str, args: &[&str], stdin: Option<&str>) -> String {
    let mut c = Command::new(cmd);
    c.args(args)
        .env("GIT_TERMINAL_PROMPT", "0")
        .env("GIT_ASKPASS", "/bin/false")
        .env("SSH_ASKPASS", "/bin/false")
        .env("GCM_INTERACTIVE", "never")
        .stdin(if stdin.is_some() { Stdio::piped() } else { Stdio::null() })
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    let Ok(mut child) = c.spawn() else { return String::new() };
    if let (Some(input), Some(mut pipe)) = (stdin, child.stdin.take()) {
        let _ = pipe.write_all(input.as_bytes());
    }
    // Kill a helper that hangs instead of hanging the widget with it.
    let deadline = std::time::Instant::now() + Duration::from_secs(8);
    loop {
        match child.try_wait() {
            Ok(Some(status)) => {
                let mut s = String::new();
                if status.success() {
                    if let Some(mut o) = child.stdout.take() { let _ = o.read_to_string(&mut s); }
                }
                return s;
            }
            Ok(None) if std::time::Instant::now() < deadline => std::thread::sleep(Duration::from_millis(25)),
            _ => { let _ = child.kill(); let _ = child.wait(); return String::new(); }
        }
    }
}

fn find_token() -> Option<(String, &'static str)> {
    for var in ["GH_TOKEN", "GITHUB_TOKEN"] {
        if let Ok(v) = std::env::var(var) {
            if !v.trim().is_empty() { return Some((v.trim().to_string(), var)); }
        }
    }
    let tok = run("gh", &["auth", "token", "--hostname", "github.com"], None);
    if !tok.trim().is_empty() { return Some((tok.trim().to_string(), "gh")); }
    let cred = run("git", &["credential", "fill"], Some("protocol=https\nhost=github.com\n\n"));
    cred.lines()
        .find_map(|l| l.strip_prefix("password=").map(str::trim).filter(|p| !p.is_empty()))
        .map(|p| (p.to_string(), "git"))
}

fn level(s: Option<&str>) -> i64 {
    match s {
        Some("FIRST_QUARTILE") => 1,
        Some("SECOND_QUARTILE") => 2,
        Some("THIRD_QUARTILE") => 3,
        Some("FOURTH_QUARTILE") => 4,
        _ => 0,
    }
}

fn clip(s: Option<String>, n: usize) -> String { s.unwrap_or_default().chars().take(n).collect() }

fn main() {
    let Some((token, source)) = find_token() else { emit(json!({"ok": false, "error": "noauth"})) };

    let agent = ureq::AgentBuilder::new().timeout(Duration::from_secs(15)).build();
    let resp = agent
        .post(API)
        .set("Authorization", &format!("Bearer {token}"))
        .set("Accept", "application/vnd.github+json")
        .set("User-Agent", "omarchy-github-widget")
        .send_json(json!({ "query": QUERY }));

    let body = match resp {
        Ok(r) => {
            let mut buf = Vec::new();
            if r.into_reader().take(MAX_BYTES + 1).read_to_end(&mut buf).is_err() || buf.len() as u64 > MAX_BYTES {
                emit(json!({"ok": false, "error": "offline", "source": source}));
            }
            buf
        }
        Err(ureq::Error::Status(code, _)) => {
            let error = if code == 401 || code == 403 { "unauthorized" } else { "http" };
            emit(json!({"ok": false, "error": error, "source": source}))
        }
        Err(_) => emit(json!({"ok": false, "error": "offline", "source": source})),
    };

    let viewer = serde_json::from_slice::<Resp>(&body).ok().and_then(|r| r.data).and_then(|d| d.viewer);
    let Some(viewer) = viewer else { emit(json!({"ok": false, "error": "http", "source": source})) };
    let cal = viewer.contributions_collection.and_then(|c| c.contribution_calendar);
    let total = cal.as_ref().and_then(|c| c.total_contributions).unwrap_or(0).max(0);
    let raw_weeks = cal.map(|c| c.weeks).unwrap_or_default();
    let skip = raw_weeks.len().saturating_sub(53);

    let weeks: Vec<Vec<Value>> = raw_weeks
        .into_iter()
        .skip(skip)
        .map(|w| {
            w.contribution_days
                .into_iter()
                .take(7)
                .map(|d| json!({
                    "date": clip(d.date, 10),
                    "weekday": d.weekday.unwrap_or(0).clamp(0, 6),
                    "count": d.contribution_count.unwrap_or(0).max(0),
                    "level": level(d.contribution_level.as_deref()),
                }))
                .collect()
        })
        .collect();
    let counts: Vec<i64> = weeks.iter().flatten().map(|d| d["count"].as_i64().unwrap_or(0)).collect();

    // Current streak: today may still be empty without breaking it.
    let mut streak = 0;
    for (i, &c) in counts.iter().rev().enumerate() {
        if c > 0 { streak += 1 } else if i > 0 { break }
    }
    let (mut longest, mut run_len) = (0, 0);
    for &c in &counts {
        run_len = if c > 0 { run_len + 1 } else { 0 };
        longest = longest.max(run_len);
    }
    let n = counts.len();

    emit(json!({
        "ok": true,
        "source": source,
        "login": clip(viewer.login, 60),
        "total": total,
        "today": counts.last().copied().unwrap_or(0),
        "week": counts[n.saturating_sub(7)..].iter().sum::<i64>(),
        "streak": streak,
        "longest": longest,
        "best": counts.iter().copied().max().unwrap_or(0),
        "weeks": weeks,
    }))
}
