#!/usr/bin/env bash
# acceptance-tools — check a test script, arm and disarm the write gate for a run, log what each
# step showed, and write the PASS/FAIL report.
#
#   acceptance-tools check  <script.md>
#   acceptance-tools start  <script.md>
#   acceptance-tools log    <step> <pass|fail|blocked|done|skipped> <observed> [--evidence <path>]
#   acceptance-tools status
#   acceptance-tools report [<run-dir>]
#   acceptance-tools stop
#
# Exit codes: 0 ok, 1 runtime error, 2 usage, 3 gate refused (the script has findings, or no run).
# State: ${ACCEPTANCE_TOOLS_STATE:-${XDG_STATE_HOME:-~/.local/state}/acceptance-tools}. Nothing here
# is committed: runs hold screenshots of whatever the app showed.

set -euo pipefail

STATE="${ACCEPTANCE_TOOLS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/acceptance-tools}"
ACTIVE="$STATE/active"
# Labels guarded in every run, whatever the script says. A click whose summary names one is denied.
DENY_WORDS="Save|Publish|Delete|Remove|Share|Submit|Send|Settings|Approve"

die() { echo "acceptance-tools: $*" >&2; exit 1; }
usage() { sed -n '2,12p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2; exit 2; }
need() { command -v "$1" >/dev/null 2>&1 || die "$1 is required"; }

# Parse a script into tab-separated rows: kind<TAB>value. Kinds: hosts, mode, step (n, tag, text),
# finding. Step text joins the step line with its indented continuation lines.
parse() {
  awk -v deny="$DENY_WORDS" '
    function flush() {
      if (n == "") return
      steps[++count] = n
      tagof[n] = tag; textof[n] = text
      n = ""; tag = ""; text = ""
    }
    /^Allowed hosts:/ { sub(/^Allowed hosts:[ \t]*/, ""); hosts = $0; next }
    /^Mode:/ { sub(/^Mode:[ \t]*/, ""); mode = $0; next }
    /^Also guarded:/ { sub(/^Also guarded:[ \t]*/, ""); also = $0; next }
    /^## / { flush(); insteps = ($0 ~ /^## Steps[ \t]*$/); next }
    /^### / { flush(); next }
    insteps && /^[0-9]+\. / {
      flush()
      n = $0; sub(/\..*/, "", n)
      rest = $0; sub(/^[0-9]+\.[ \t]*/, "", rest)
      if (match(rest, /^\[(READ|FILL|WRITE|CHECK)\]/)) { tag = substr(rest, 2, RLENGTH - 2); rest = substr(rest, RLENGTH + 1) }
      else tag = ""
      text = rest
      next
    }
    insteps && n != "" && /^[ \t]+[^ \t]/ { line = $0; sub(/^[ \t]+/, "", line); text = text " " line; next }
    END {
      flush()
      print "hosts\t" hosts
      print "mode\t" mode
      print "also\t" also
      for (i = 1; i <= count; i++) { s = steps[i]; printf "step\t%s\t%s\t%s\n", s, tagof[s], textof[s] }
    }
  ' "$1"
}

# Fixed deny words, the script's "Also guarded:" labels and bold labels in WRITE steps, one per line.
guarded_labels() {
  { printf '%s\n' "$DENY_WORDS" | tr '|' '\n'
    awk -F'\t' '$1=="also" { n=split($2, a, ","); for (i=1; i<=n; i++) { gsub(/^[ \t]+|[ \t]+$/, "", a[i]); if (a[i] != "") print a[i] } }' <<<"$1"
    # Only the part before "Expected:" names the control pressed; screens named in the expected
    # result are not guarded.
    awk -F'\t' '$1=="step" && $3=="WRITE" { t=$4; e=index(t, "Expected:"); if (e) t=substr(t, 1, e-1); while (match(t, /\*\*[^*]+\*\*/)) { print substr(t, RSTART+2, RLENGTH-4); t=substr(t, RSTART+RLENGTH) } }' <<<"$1"
  } | awk 'NF && !seen[tolower($0)]++'
}

cmd_check() {
  [[ $# -eq 1 ]] || usage
  local file="$1" parsed findings=0 hosts mode
  [[ -f "$file" ]] || die "no such file: $file"
  parsed="$(parse "$file")"
  hosts="$(awk -F'\t' '$1=="hosts"{print $2}' <<<"$parsed")"
  mode="$(awk -F'\t' '$1=="mode"{print $2}' <<<"$parsed")"
  local guarded; guarded="$(guarded_labels "$parsed")"
  report_finding() { echo "$file: $1"; findings=$((findings + 1)); }

  [[ -n "${hosts// /}" ]] || report_finding "missing 'Allowed hosts:' line (comma-separated host names)"
  [[ "$mode" == "A" || "$mode" == "B" ]] || report_finding "missing or invalid 'Mode:' line (A: the person presses every WRITE; B: Claude presses it after the person's go)"

  local expected=1 total=0 r=0 f=0 w=0 c=0 n tag text lbl
  while IFS=$'\t' read -r kind n tag text; do
    [[ "$kind" == "step" ]] || continue
    total=$((total + 1))
    [[ "$n" == "$expected" ]] || report_finding "step $n: numbering should be $expected (steps are numbered 1, 2, 3 … across the whole Steps section)"
    expected=$((n + 1))
    case "$tag" in
      READ) r=$((r + 1)) ;; FILL) f=$((f + 1)) ;; WRITE) w=$((w + 1)) ;; CHECK) c=$((c + 1)) ;;
      *) report_finding "step $n: starts without a tag; begin with [READ], [FILL], [WRITE] or [CHECK]"; continue ;;
    esac
    if [[ "$tag" == "WRITE" || "$tag" == "CHECK" ]] && ! grep -q 'Expected:' <<<"$text"; then
      report_finding "step $n: a $tag step needs 'Expected:' with what should be seen"
    fi
    if [[ "$tag" == "WRITE" ]] && ! grep -q '\*\*[^*]\{1,\}\*\*' <<<"${text%%Expected:*}"; then
      report_finding "step $n: a WRITE step must name the control it presses in bold"
    fi
    if [[ "$tag" == "READ" || "$tag" == "FILL" ]]; then
      while IFS= read -r lbl; do
        [[ -n "$lbl" ]] || continue
        if grep -Fqi "**$lbl**" <<<"$text"; then
          report_finding "step $n: a $tag step names the guarded control **$lbl**; pressing it belongs in a WRITE step"
        fi
      done <<<"$guarded"
    fi
  done <<<"$parsed"
  [[ $total -gt 0 ]] || report_finding "no numbered steps under '## Steps'"

  echo "Examined: $file — $total step(s): $r READ, $f FILL, $w WRITE, $c CHECK; mode ${mode:-?}; hosts: ${hosts:-none}"
  echo "Guarded during a run: $(paste -sd ',' - <<<"$guarded" | sed 's/,/, /g')"
  if [[ $findings -gt 0 ]]; then echo "findings: $findings"; return 3; fi
  echo "findings: 0"
}

cmd_start() {
  [[ $# -eq 1 ]] || usage
  need jq
  local file="$1"
  if [[ -f "$ACTIVE" ]]; then die "a run is already active ($(cat "$ACTIVE")); finish it with 'acceptance-tools stop'"; fi
  cmd_check "$file" >/dev/null || { cmd_check "$file" || true; echo "acceptance-tools: the script has findings; fix them before starting" >&2; exit 3; }
  local parsed id dir hosts mode sha
  parsed="$(parse "$file")"
  hosts="$(awk -F'\t' '$1=="hosts"{print $2}' <<<"$parsed")"
  mode="$(awk -F'\t' '$1=="mode"{print $2}' <<<"$parsed")"
  id="$(date -u +%Y%m%dT%H%M%SZ)"
  dir="$STATE/runs/$id"
  mkdir -p "$dir/evidence"
  cp "$file" "$dir/script.md"
  sha="$(shasum -a 256 "$file" | awk '{print $1}')"
  guarded_labels "$parsed" | jq -R . | jq -s \
    --arg script "$(cd "$(dirname "$file")" && pwd)/$(basename "$file")" --arg sha "$sha" --arg mode "$mode" \
    --arg hosts "$hosts" --arg id "$id" --argjson started "$(date -u +%s)" \
    '{id: $id, script: $script, sha256: $sha, mode: $mode, started: $started,
      hosts: ($hosts | split(",") | map(gsub("^\\s+|\\s+$"; "")) | map(select(length > 0))),
      guarded: .}' >"$dir/run.json"
  : >"$dir/log.jsonl"
  mkdir -p "$STATE"
  printf '%s\n' "$dir" >"$ACTIVE"
  echo "Run $id started in mode $mode. The write gate is armed for 12 hours or until 'acceptance-tools stop'."
  echo "Run folder: $dir"
  echo "Evidence folder: $dir/evidence"
  echo "Allowed hosts: $(jq -r '.hosts | join(", ")' "$dir/run.json")"
  echo "Guarded: $(jq -r '.guarded | join(", ")' "$dir/run.json")"
}

active_dir() {
  [[ -f "$ACTIVE" ]] || { echo "acceptance-tools: no active run; start one with 'acceptance-tools start <script>'" >&2; exit 3; }
  cat "$ACTIVE"
}

cmd_log() {
  [[ $# -ge 3 ]] || usage
  need jq
  local step="$1" verdict="$2" observed="$3" evidence="" dir
  shift 3
  while [[ $# -gt 0 ]]; do
    case "$1" in --evidence) evidence="${2:-}"; shift 2 ;; *) usage ;; esac
  done
  [[ "$step" =~ ^[0-9]+$ ]] || die "step must be a number"
  case "$verdict" in pass|fail|blocked|done|skipped) ;; *) die "verdict must be pass, fail, blocked, done or skipped" ;; esac
  dir="$(active_dir)"
  jq -cn --argjson step "$step" --arg verdict "$verdict" --arg observed "$observed" --arg evidence "$evidence" \
    --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    '{step: $step, verdict: $verdict, observed: $observed, evidence: $evidence, at: $at}' >>"$dir/log.jsonl"
  echo "Logged step $step: $verdict ($dir/log.jsonl)"
}

cmd_status() {
  need jq
  if [[ ! -f "$ACTIVE" ]]; then echo "No active run. The write gate is off."; return 0; fi
  local dir; dir="$(cat "$ACTIVE")"
  echo "Active run: $(jq -r '.id' "$dir/run.json"), mode $(jq -r '.mode' "$dir/run.json"), script $(jq -r '.script' "$dir/run.json")"
  echo "Logged entries: $(wc -l <"$dir/log.jsonl" | tr -d ' '); last: $(tail -n 1 "$dir/log.jsonl" | jq -r '"step \(.step) \(.verdict)"' 2>/dev/null || echo none)"
}

cmd_report() {
  need jq
  local dir="${1:-}"
  [[ -n "$dir" ]] || dir="$(active_dir)"
  [[ -f "$dir/run.json" ]] || die "not a run folder: $dir"
  local parsed out="$dir/report.md"
  parsed="$(parse "$dir/script.md")"
  {
    echo "# Acceptance run $(jq -r '.id' "$dir/run.json")"
    echo
    echo "- Script: \`$(jq -r '.script' "$dir/run.json")\` (sha256 \`$(jq -r '.sha256' "$dir/run.json" | cut -c1-12)…\`)"
    echo "- Mode: $(jq -r '.mode' "$dir/run.json")"
    echo "- Started: $(jq -r '.started | todate' "$dir/run.json")"
    echo
    echo "| Step | Tag | Expected | Observed | Verdict | Evidence |"
    echo "|---|---|---|---|---|---|"
  } >"$out"
  local n tag text expected observed verdict evidence fails=0 blocked=0 missing=0 checks=0 passed=0
  while IFS=$'\t' read -r kind n tag text; do
    [[ "$kind" == "step" ]] || continue
    expected=""
    if grep -q 'Expected:' <<<"$text"; then expected="$(sed 's/.*Expected:[ ]*//' <<<"$text")"; fi
    local last; last="$(jq -c --argjson n "$n" 'select(.step == $n)' "$dir/log.jsonl" | tail -n 1)"
    if [[ -n "$last" ]]; then
      observed="$(jq -r '.observed' <<<"$last")"; verdict="$(jq -r '.verdict' <<<"$last")"; evidence="$(jq -r '.evidence' <<<"$last")"
    else
      observed=""; verdict="not run"; evidence=""
    fi
    [[ "$tag" == "CHECK" ]] && checks=$((checks + 1))
    case "$verdict" in
      fail) fails=$((fails + 1)) ;;
      blocked) blocked=$((blocked + 1)) ;;
      pass) [[ "$tag" == "CHECK" ]] && passed=$((passed + 1)) ;;
      "not run") [[ "$tag" == "CHECK" || "$tag" == "WRITE" ]] && missing=$((missing + 1)) ;;
    esac
    printf '| %s | %s | %s | %s | %s | %s |\n' "$n" "$tag" "${expected//|/\\|}" "${observed//|/\\|}" "$verdict" "${evidence:+\`$evidence\`}" >>"$out"
  done <<<"$parsed"
  local overall="PASS"
  if [[ $fails -gt 0 || $blocked -gt 0 || $missing -gt 0 || $passed -lt $checks ]]; then overall="NOT PASSED"; fi
  {
    echo
    echo "**Overall: $overall.** CHECK steps passed: $passed of $checks. Failed: $fails. Blocked: $blocked. WRITE or CHECK steps not run: $missing."
    echo
    echo "PASS means every CHECK step was logged as pass with what was observed. It does not prove anything the script does not check."
  } >>"$out"
  echo "Examined: $dir/script.md and $(wc -l <"$dir/log.jsonl" | tr -d ' ') log entr(ies)"
  echo "Report: $out"
  echo "Overall: $overall ($passed of $checks CHECK steps passed, $fails failed, $blocked blocked, $missing not run)"
}

cmd_stop() {
  if [[ ! -f "$ACTIVE" ]]; then echo "No active run. The write gate is off."; return 0; fi
  local dir; dir="$(cat "$ACTIVE")"
  rm -f "$ACTIVE"
  echo "Run stopped; the write gate is off. Run folder kept: $dir"
}

[[ $# -ge 1 ]] || usage
sub="$1"; shift
case "$sub" in
  check) cmd_check "$@" ;;
  start) cmd_start "$@" ;;
  log) cmd_log "$@" ;;
  status) cmd_status "$@" ;;
  report) cmd_report "$@" ;;
  stop) cmd_stop "$@" ;;
  -h|--help|help) usage ;;
  *) usage ;;
esac
