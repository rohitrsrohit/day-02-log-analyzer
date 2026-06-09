#!/bin/bash
# =============================================================================
# Log Analyzer & Report Generator
# Day 02 — 30 Days of DevOps
# Parses log files, extracts patterns, generates HTML + text reports
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
CONFIG_FILE="${PROJECT_DIR}/config/analyzer.conf"

[[ -f "$CONFIG_FILE" ]] && source "$CONFIG_FILE" || { echo "[ERROR] Config not found: $CONFIG_FILE"; exit 1; }

# ── Dirs & timestamps ──────────────────────────────────────────────────────────
REPORTS_DIR="${PROJECT_DIR}/reports"
mkdir -p "$REPORTS_DIR"
TS=$(date '+%Y-%m-%d_%H-%M-%S')
DATE_LABEL=$(date '+%Y-%m-%d %H:%M:%S')
REPORT_TXT="${REPORTS_DIR}/report_${TS}.txt"
REPORT_HTML="${REPORTS_DIR}/report_${TS}.html"

# ── Colors ─────────────────────────────────────────────────────────────────────
RED='\033[0;31m'; YELLOW='\033[1;33m'; GREEN='\033[0;32m'
BLUE='\033[0;34m'; CYAN='\033[0;36m'; BOLD='\033[1m'; NC='\033[0m'

# ── Logging ────────────────────────────────────────────────────────────────────
LOG_FILE="${REPORTS_DIR}/analyzer.log"
log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] [$1] $2" | tee -a "$LOG_FILE"; }

# ── Resolve log target ─────────────────────────────────────────────────────────
# Accept a path as argument, else use config default
LOG_TARGET="${1:-${DEFAULT_LOG_PATH:-${PROJECT_DIR}/sample-logs}}"

collect_log_files() {
  local target="$1"
  if [[ -f "$target" ]]; then
    echo "$target"
  elif [[ -d "$target" ]]; then
    find "$target" -type f \( -name "*.log" -o -name "*.txt" \) | sort
  else
    log "ERROR" "Log target not found: $target"
    exit 1
  fi
}

# =============================================================================
# PARSERS
# =============================================================================

# Count occurrences of a pattern (case-insensitive) — always returns a single integer
count_pattern() {
  { grep -i "$1" "$2" 2>/dev/null || true; } | wc -l | tr -d '[:space:]'
}

# Extract ERROR lines
extract_errors() {
  { { grep -i "error\|exception\|critical\|fatal" "$1" 2>/dev/null || true; }; }
}

# Extract WARNING lines
extract_warnings() {
  grep -i "warn\|warning" "$1" 2>/dev/null || true
}

# Top N most frequent lines
top_frequent_lines() {
  local file="$1" n="${2:-10}"
  sort "$file" 2>/dev/null | uniq -c | sort -rn | head -"$n" | awk '{$1=$1; print}'
}

# Unique IPs from common log formats
extract_ips() {
  grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' "$1" 2>/dev/null | sort | uniq -c | sort -rn | head -20 || true
}

# HTTP status code summary (for access logs)
http_status_summary() {
  awk '{print $9}' "$1" 2>/dev/null | grep -E '^[0-9]{3}$' | sort | uniq -c | sort -rn || true
}

# Extract timestamps to find busiest hour
busiest_hour() {
  grep -oE '[0-9]{2}:[0-9]{2}:[0-9]{2}' "$1" 2>/dev/null \
    | cut -d: -f1 \
    | sort | uniq -c | sort -rn | head -5 || true
}

# Keyword frequency from config
keyword_frequency() {
  local file="$1"
  local keywords=("${KEYWORDS[@]:-ERROR WARNING CRITICAL TIMEOUT REFUSED FAILED}")
  for kw in "${keywords[@]}"; do
    local count
    count=$(grep -ci "$kw" "$file" 2>/dev/null | head -1 | tr -d '
' || echo 0)
    count=${count:-0}
    printf "  %-20s : %s\n" "$kw" "$count"
  done
}

# =============================================================================
# ANALYSIS ENGINE
# =============================================================================

analyze_file() {
  local file="$1"
  local filename
  filename=$(basename "$file")
  local total_lines
  total_lines=$(wc -l < "$file" 2>/dev/null || echo 0)
  local error_count warning_count info_count
  error_count=$(count_pattern "error\|critical\|fatal\|exception" "$file")
  warning_count=$(count_pattern "warn\|warning" "$file")
  info_count=$(count_pattern "\binfo\b" "$file")

  # ── Terminal output per file ─────────────────────────────────────────────────
  echo -e "\n${BOLD}${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
  echo -e "${BOLD}  File: ${filename}${NC}"
  echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
  echo -e "  Total lines  : ${BOLD}${total_lines}${NC}"
  echo -e "  Errors       : ${RED}${error_count}${NC}"
  echo -e "  Warnings     : ${YELLOW}${warning_count}${NC}"
  echo -e "  Info         : ${GREEN}${info_count}${NC}"

  echo -e "\n${BOLD}  Keyword Frequency:${NC}"
  keyword_frequency "$file"

  echo -e "\n${BOLD}  Busiest Hours (UTC):${NC}"
  local busy
  busy=$(busiest_hour "$file")
  if [[ -n "$busy" ]]; then
    echo "$busy" | while read -r line; do echo "  $line"; done
  else
    echo "  (no timestamps found)"
  fi

  echo -e "\n${BOLD}  Top IPs:${NC}"
  local ips
  ips=$(extract_ips "$file")
  if [[ -n "$ips" ]]; then
    echo "$ips" | while read -r line; do echo "  $line"; done
  else
    echo "  (no IPs found)"
  fi

  echo -e "\n${BOLD}  HTTP Status Codes:${NC}"
  local http
  http=$(http_status_summary "$file")
  if [[ -n "$http" ]]; then
    echo "$http" | while read -r line; do echo "  $line"; done
  else
    echo "  (not an access log or no status codes)"
  fi

}  # end analyze_file

# =============================================================================
# TEXT REPORT
# =============================================================================

generate_text_report() {
  local files=("$@")
  local total_errors=0 total_warnings=0 total_lines=0 total_files=0

  {
    echo "============================================================"
    echo "  LOG ANALYSIS REPORT"
    echo "  Generated : ${DATE_LABEL}"
    echo "  Target    : ${LOG_TARGET}"
    echo "============================================================"
    echo ""

    for file in "${files[@]}"; do
      [[ ! -f "$file" ]] && continue
      total_files=$(( total_files + 1 ))
      local filename total_lines_f error_count warning_count info_count
      filename=$(basename "$file")
      total_lines_f=$(wc -l < "$file" 2>/dev/null || echo 0)
      error_count=$(count_pattern "error\|critical\|fatal\|exception" "$file")
      warning_count=$(count_pattern "warn\|warning" "$file")
      info_count=$(count_pattern "\binfo\b" "$file")

      total_lines=$(( total_lines + total_lines_f ))
      total_errors=$(( total_errors + error_count ))
      total_warnings=$(( total_warnings + warning_count ))

      echo "------------------------------------------------------------"
      echo "  File    : ${filename}"
      echo "  Lines   : ${total_lines_f}"
      echo "  Errors  : ${error_count}"
      echo "  Warnings: ${warning_count}"
      echo "  Info    : ${info_count}"
      echo ""
      echo "  Keyword Frequency:"
      keyword_frequency "$file"
      echo ""
      echo "  Top IPs:"
      extract_ips "$file" | head -5 | while read -r l; do echo "    $l"; done
      echo ""
      echo "  HTTP Status Codes:"
      http_status_summary "$file" | head -5 | while read -r l; do echo "    $l"; done
      echo ""
      echo "  Recent Errors (last 5):"
      extract_errors "$file" | tail -5 | while read -r l; do echo "    $l"; done
      echo ""
    done

    echo "============================================================"
    echo "  SUMMARY"
    echo "  Files Analyzed : ${total_files}"
    echo "  Total Lines    : ${total_lines}"
    echo "  Total Errors   : ${total_errors}"
    echo "  Total Warnings : ${total_warnings}"
    echo "============================================================"
  } > "$REPORT_TXT"

  log "INFO" "Text report saved: $REPORT_TXT"
}

# =============================================================================
# HTML REPORT
# =============================================================================

generate_html_report() {
  local files=("$@")
  local total_errors=0 total_warnings=0 total_lines=0 total_files=0

  # Aggregate totals first
  for file in "${files[@]}"; do
    [[ ! -f "$file" ]] && continue
    total_files=$(( total_files + 1 ))
    local tl ec wc_count
    tl=$(wc -l < "$file" 2>/dev/null || echo 0)
    ec=$(count_pattern "error\|critical\|fatal\|exception" "$file")
    wc_count=$(count_pattern "warn\|warning" "$file")
    total_lines=$(( total_lines + tl ))
    total_errors=$(( total_errors + ec ))
    total_warnings=$(( total_warnings + wc_count ))
  done

  # ── HTML header ──────────────────────────────────────────────────────────────
  cat > "$REPORT_HTML" << HTML_HEADER
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Log Analysis Report — ${DATE_LABEL}</title>
<style>
  :root {
    --bg: #0f1117; --surface: #1a1d27; --surface2: #242736;
    --border: #2e3248; --text: #e2e4ef; --muted: #7b7f9e;
    --red: #ff6b6b; --yellow: #ffd93d; --green: #6bcb77;
    --blue: #4d96ff; --cyan: #00d2ff;
    --font: 'Segoe UI', system-ui, sans-serif;
    --mono: 'Cascadia Code', 'Fira Code', monospace;
  }
  * { box-sizing: border-box; margin: 0; padding: 0; }
  body { background: var(--bg); color: var(--text); font-family: var(--font); padding: 2rem; line-height: 1.6; }
  h1 { font-size: 1.6rem; font-weight: 700; margin-bottom: 0.25rem; }
  h2 { font-size: 1.1rem; font-weight: 600; color: var(--cyan); margin: 1.5rem 0 0.75rem; }
  h3 { font-size: 0.95rem; font-weight: 600; color: var(--blue); margin: 1rem 0 0.5rem; }
  .meta { color: var(--muted); font-size: 0.85rem; margin-bottom: 2rem; }
  .summary-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(160px, 1fr)); gap: 1rem; margin-bottom: 2rem; }
  .stat-card { background: var(--surface); border: 1px solid var(--border); border-radius: 10px; padding: 1.25rem; text-align: center; }
  .stat-card .value { font-size: 2rem; font-weight: 700; }
  .stat-card .label { font-size: 0.78rem; color: var(--muted); text-transform: uppercase; letter-spacing: 0.06em; margin-top: 0.3rem; }
  .red { color: var(--red); } .yellow { color: var(--yellow); } .green { color: var(--green); } .blue { color: var(--blue); }
  .file-card { background: var(--surface); border: 1px solid var(--border); border-radius: 10px; padding: 1.5rem; margin-bottom: 1.5rem; }
  .file-header { display: flex; align-items: center; gap: 0.75rem; margin-bottom: 1rem; }
  .file-icon { font-size: 1.2rem; }
  .file-name { font-size: 1rem; font-weight: 600; font-family: var(--mono); color: var(--cyan); }
  .stats-row { display: flex; gap: 1.5rem; flex-wrap: wrap; margin-bottom: 1rem; }
  .stat-pill { padding: 3px 12px; border-radius: 20px; font-size: 0.82rem; font-weight: 600; }
  .pill-red { background: rgba(255,107,107,0.15); color: var(--red); }
  .pill-yellow { background: rgba(255,217,61,0.15); color: var(--yellow); }
  .pill-green { background: rgba(107,203,119,0.15); color: var(--green); }
  .pill-blue { background: rgba(77,150,255,0.15); color: var(--blue); }
  .two-col { display: grid; grid-template-columns: 1fr 1fr; gap: 1.5rem; }
  @media (max-width: 640px) { .two-col { grid-template-columns: 1fr; } }
  table { width: 100%; border-collapse: collapse; font-size: 0.85rem; }
  th { background: var(--surface2); color: var(--muted); font-size: 0.75rem; text-transform: uppercase; letter-spacing: 0.05em; padding: 8px 12px; text-align: left; }
  td { padding: 7px 12px; border-top: 1px solid var(--border); font-family: var(--mono); }
  tr:hover td { background: var(--surface2); }
  .errors-block { background: var(--surface2); border-left: 3px solid var(--red); border-radius: 0 6px 6px 0; padding: 1rem; font-family: var(--mono); font-size: 0.78rem; max-height: 200px; overflow-y: auto; white-space: pre-wrap; word-break: break-all; color: #ffb3b3; }
  .no-data { color: var(--muted); font-size: 0.85rem; font-style: italic; }
  footer { margin-top: 3rem; text-align: center; color: var(--muted); font-size: 0.8rem; }
  .badge { display: inline-block; padding: 2px 10px; border-radius: 20px; font-size: 0.75rem; font-weight: 600; margin-left: 0.5rem; }
  .badge-ok { background: rgba(107,203,119,0.15); color: var(--green); }
  .badge-warn { background: rgba(255,217,61,0.15); color: var(--yellow); }
  .badge-crit { background: rgba(255,107,107,0.15); color: var(--red); }
</style>
</head>
<body>
<h1>📋 Log Analysis Report</h1>
<p class="meta">Generated: ${DATE_LABEL} &nbsp;|&nbsp; Target: ${LOG_TARGET}</p>

<h2>📊 Overall Summary</h2>
<div class="summary-grid">
  <div class="stat-card"><div class="value blue">${total_files}</div><div class="label">Files Analyzed</div></div>
  <div class="stat-card"><div class="value">${total_lines}</div><div class="label">Total Lines</div></div>
  <div class="stat-card"><div class="value red">${total_errors}</div><div class="label">Total Errors</div></div>
  <div class="stat-card"><div class="value yellow">${total_warnings}</div><div class="label">Total Warnings</div></div>
</div>

<h2>📁 File Analysis</h2>
HTML_HEADER

  # ── Per-file sections ────────────────────────────────────────────────────────
  for file in "${files[@]}"; do
    [[ ! -f "$file" ]] && continue
    local filename tl ec wc_count ic health_badge
    filename=$(basename "$file")
    tl=$(wc -l < "$file" 2>/dev/null || echo 0)
    ec=$(count_pattern "error\|critical\|fatal\|exception" "$file")
    wc_count=$(count_pattern "warn\|warning" "$file")
    ic=$(count_pattern "\binfo\b" "$file")

    if [[ $ec -gt 50 ]]; then health_badge='<span class="badge badge-crit">Critical</span>'
    elif [[ $ec -gt 0 ]]; then health_badge='<span class="badge badge-warn">Has Errors</span>'
    else health_badge='<span class="badge badge-ok">Clean</span>'
    fi

    cat >> "$REPORT_HTML" << FILE_BLOCK
<div class="file-card">
  <div class="file-header">
    <span class="file-icon">📄</span>
    <span class="file-name">${filename}</span>
    ${health_badge}
  </div>
  <div class="stats-row">
    <span class="stat-pill pill-blue">Lines: ${tl}</span>
    <span class="stat-pill pill-red">Errors: ${ec}</span>
    <span class="stat-pill pill-yellow">Warnings: ${wc_count}</span>
    <span class="stat-pill pill-green">Info: ${ic}</span>
  </div>
  <div class="two-col">
FILE_BLOCK

    # Keyword frequency table
    cat >> "$REPORT_HTML" << KW_BLOCK
    <div>
      <h3>🔍 Keyword Frequency</h3>
      <table>
        <tr><th>Keyword</th><th>Count</th></tr>
KW_BLOCK

    for kw in "${KEYWORDS[@]:-ERROR WARNING CRITICAL TIMEOUT REFUSED FAILED}"; do
      local kw_count
      kw_count=$(grep -ci "$kw" "$file" 2>/dev/null || echo 0)
      echo "        <tr><td>${kw}</td><td>${kw_count}</td></tr>" >> "$REPORT_HTML"
    done

    # IP table
    cat >> "$REPORT_HTML" << IP_BLOCK
      </table>
    </div>
    <div>
      <h3>🌐 Top IPs</h3>
      <table>
        <tr><th>Count</th><th>IP Address</th></tr>
IP_BLOCK

    local ip_data
    ip_data=$(extract_ips "$file" | head -8)
    if [[ -n "$ip_data" ]]; then
      echo "$ip_data" | while read -r count ip; do
        echo "        <tr><td>${count}</td><td>${ip}</td></tr>" >> "$REPORT_HTML"
      done
    else
      echo "        <tr><td colspan='2' class='no-data'>No IPs found</td></tr>" >> "$REPORT_HTML"
    fi

    # HTTP codes + busiest hours
    cat >> "$REPORT_HTML" << HTTP_BLOCK
      </table>
    </div>
  </div>
  <div class="two-col" style="margin-top:1rem">
    <div>
      <h3>📡 HTTP Status Codes</h3>
      <table>
        <tr><th>Count</th><th>Status</th></tr>
HTTP_BLOCK

    local http_data
    http_data=$(http_status_summary "$file" | head -8)
    if [[ -n "$http_data" ]]; then
      echo "$http_data" | while read -r count code; do
        echo "        <tr><td>${count}</td><td>${code}</td></tr>" >> "$REPORT_HTML"
      done
    else
      echo "        <tr><td colspan='2' class='no-data'>No HTTP codes found</td></tr>" >> "$REPORT_HTML"
    fi

    # Busiest hours
    cat >> "$REPORT_HTML" << HOUR_BLOCK
      </table>
    </div>
    <div>
      <h3>⏰ Busiest Hours</h3>
      <table>
        <tr><th>Count</th><th>Hour (HH)</th></tr>
HOUR_BLOCK

    local hour_data
    hour_data=$(busiest_hour "$file" | head -5)
    if [[ -n "$hour_data" ]]; then
      echo "$hour_data" | while read -r count hour; do
        echo "        <tr><td>${count}</td><td>${hour}:xx</td></tr>" >> "$REPORT_HTML"
      done
    else
      echo "        <tr><td colspan='2' class='no-data'>No timestamps found</td></tr>" >> "$REPORT_HTML"
    fi

    # Recent errors block
    local recent_errors
    recent_errors=$(extract_errors "$file" | tail -5 | sed 's/</\&lt;/g; s/>/\&gt;/g')
    cat >> "$REPORT_HTML" << ERR_BLOCK
      </table>
    </div>
  </div>
  <div style="margin-top:1rem">
    <h3>🚨 Recent Errors (last 5)</h3>
ERR_BLOCK

    if [[ -n "$recent_errors" ]]; then
      echo "    <div class='errors-block'>${recent_errors}</div>" >> "$REPORT_HTML"
    else
      echo "    <p class='no-data'>No errors found in this file.</p>" >> "$REPORT_HTML"
    fi

    echo "  </div>" >> "$REPORT_HTML"
    echo "</div>" >> "$REPORT_HTML"
  done

  # Footer
  cat >> "$REPORT_HTML" << HTML_FOOTER
<footer>
  Generated by <strong>Day 02 — Log Analyzer & Report Generator</strong> |
  30 Days of DevOps &nbsp;•&nbsp; ${DATE_LABEL}
</footer>
</body>
</html>
HTML_FOOTER

  log "INFO" "HTML report saved: $REPORT_HTML"
}

# =============================================================================
# MAIN
# =============================================================================

main() {
  log "INFO" "Log Analyzer started. Target: ${LOG_TARGET}"

  # Collect files
  mapfile -t LOG_FILES < <(collect_log_files "$LOG_TARGET")

  if [[ ${#LOG_FILES[@]} -eq 0 ]]; then
    log "ERROR" "No .log or .txt files found in: $LOG_TARGET"
    exit 1
  fi

  log "INFO" "Found ${#LOG_FILES[@]} file(s) to analyze."

  # Terminal analysis
  echo -e "\n${BOLD}${BLUE}╔══════════════════════════════════════════════════════╗${NC}"
  echo -e "${BOLD}${BLUE}║        LOG ANALYZER & REPORT GENERATOR               ║${NC}"
  echo -e "${BOLD}${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
  echo -e "  Target : ${LOG_TARGET}"
  echo -e "  Files  : ${#LOG_FILES[@]}"
  echo -e "  Time   : ${DATE_LABEL}"

  for file in "${LOG_FILES[@]}"; do
    analyze_file "$file"
  done

  # Generate reports
  echo -e "\n${BOLD}Generating reports...${NC}"
  generate_text_report "${LOG_FILES[@]}"
  generate_html_report "${LOG_FILES[@]}"

  echo -e "\n${BOLD}${GREEN}✔ Reports generated:${NC}"
  echo -e "  📄 Text  : ${REPORT_TXT}"
  echo -e "  🌐 HTML  : ${REPORT_HTML}"
  echo -e "  📋 Log   : ${LOG_FILE}"

  log "INFO" "Log Analyzer completed."
}

main "$@"
