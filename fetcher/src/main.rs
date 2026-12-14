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
/// How many pull requests each list holds; the widget scrolls through them.
const LIST_SIZE: usize = 50;
const QUERY: &str = "query { viewer { login contributionsCollection { contributionCalendar { \
    totalContributions weeks { contributionDays { date weekday contributionCount contributionLevel } } } } } \
  mine: search(query: \"is:open is:pr author:@me archived:false sort:updated-desc\", type: ISSUE, first: 50) { issueCount nodes { ...pr } } \
  reviews: search(query: \"is:open is:pr review-requested:@me archived:false sort:updated-desc\", type: ISSUE, first: 50) { issueCount nodes { ...pr } } } \
fragment pr on PullRequest { title number url isDraft updatedAt reviewDecision author { login } \
  repository { nameWithOwner } commits(last: 1) { nodes { commit { statusCheckRollup { state } } } } }";

#[derive(Deserialize)]
struct Resp { data: Option<Data> }
#[derive(Deserialize)]
struct Data { viewer: Option<Viewer>, mine: Option<Search>, reviews: Option<Search> }
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Search { issue_count: Option<i64>, #[serde(default)] nodes: Vec<Option<Pr>> }
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Pr {
    title: Option<String>,
    number: Option<i64>,
    url: Option<String>,
    is_draft: Option<bool>,
    updated_at: Option<String>,
    review_decision: Option<String>,
    author: Option<Login>,
    repository: Option<Repo>,
    commits: Option<Commits>,
}
#[derive(Deserialize)]
struct Login { login: Option<String> }
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Repo { name_with_owner: Option<String> }
#[derive(Deserialize)]
struct Commits { #[serde(default)] nodes: Vec<Option<CommitNode>> }
#[derive(Deserialize)]
struct CommitNode { commit: Option<Commit> }
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Commit { status_check_rollup: Option<Rollup> }
#[derive(Deserialize)]
struct Rollup { state: Option<String> }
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

/// The open pull requests of one search, trimmed to what the widget shows.
/// Only github.com links survive, since the widget opens them in a browser.
fn pull_requests(search: Option<Search>) -> (i64, Vec<Value>) {
    let Some(search) = search else { return (0, Vec::new()) };
    let list = search
        .nodes
        .into_iter()
        .flatten()
        .filter_map(|pr| {
            let url = clip(pr.url, 300);
            if !url.starts_with("https://github.com/") { return None }
            let checks = pr.commits
                .and_then(|c| c.nodes.into_iter().flatten().last())
                .and_then(|n| n.commit)
                .and_then(|c| c.status_check_rollup)
                .and_then(|r| r.state);
            let checks = match checks.as_deref() {
                Some("SUCCESS") => "success",
                Some("FAILURE") | Some("ERROR") => "failure",
                Some("PENDING") | Some("EXPECTED") => "pending",
                _ => "",
            };
            let review = match pr.review_decision.as_deref() {
                Some("APPROVED") => "approved",
                Some("CHANGES_REQUESTED") => "changes",
                Some("REVIEW_REQUIRED") => "required",
                _ => "",
            };
            let updated = clip(pr.updated_at, 25);
            let updated = if updated.chars().all(|c| c.is_ascii_digit() || "-:TZ.+".contains(c)) { updated } else { String::new() };
            Some(json!({
                "title": clip(pr.title, 200),
                "number": pr.number.unwrap_or(0).max(0),
                "url": url,
                "repo": clip(pr.repository.and_then(|r| r.name_with_owner), 100),
                "author": clip(pr.author.and_then(|a| a.login), 60),
                "draft": pr.is_draft.unwrap_or(false),
                "updated": updated,
                "checks": checks,
                "review": review,
            }))
        })
        .take(LIST_SIZE)
        .collect();
    (search.issue_count.unwrap_or(0).max(0), list)
}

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

    let Some(data) = serde_json::from_slice::<Resp>(&body).ok().and_then(|r| r.data) else {
        emit(json!({"ok": false, "error": "http", "source": source}))
    };
    let Some(viewer) = data.viewer else { emit(json!({"ok": false, "error": "http", "source": source})) };
    let (my_pr_count, my_prs) = pull_requests(data.mine);
    let (review_count, reviews) = pull_requests(data.reviews);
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
        "myPrCount": my_pr_count,
        "myPrs": my_prs,
        "reviewCount": review_count,
        "reviews": reviews,
    }))
}
