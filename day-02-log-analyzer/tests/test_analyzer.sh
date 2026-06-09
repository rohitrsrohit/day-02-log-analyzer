#!/bin/bash
# =============================================================================
# Test suite — Log Analyzer & Report Generator
# Run: bash tests/test_analyzer.sh
# =============================================================================

set -uo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0; FAIL=0

GREEN='\033[0;32m'; RED='\033[0;31m'; BOLD='\033[1m'; NC='\033[0m'
pass() { echo -e "  ${GREEN}PASS${NC} — $1"; PASS=$(( PASS + 1 )); }
fail() { echo -e "  ${RED}FAIL${NC} — $1"; FAIL=$(( FAIL + 1 )); }

echo -e "${BOLD}Running Log Analyzer Tests${NC}"
echo "──────────────────────────────────────"

# 1. Config exists
echo "1. Config file exists"
[[ -f "${PROJECT_DIR}/config/analyzer.conf" ]] && pass "analyzer.conf found" || fail "analyzer.conf missing"

# 2. Main script is executable
echo "2. Script is executable"
chmod +x "${PROJECT_DIR}/scripts/log_analyzer.sh"
[[ -x "${PROJECT_DIR}/scripts/log_analyzer.sh" ]] && pass "log_analyzer.sh executable" || fail "Not executable"

# 3. Sample logs exist
echo "3. Sample log files exist"
[[ -f "${PROJECT_DIR}/sample-logs/app.log" ]] && pass "app.log found" || fail "app.log missing"
[[ -f "${PROJECT_DIR}/sample-logs/nginx-access.log" ]] && pass "nginx-access.log found" || fail "nginx-access.log missing"
[[ -f "${PROJECT_DIR}/sample-logs/syslog.log" ]] && pass "syslog.log found" || fail "syslog.log missing"

# 4. grep works on sample log
echo "4. Error pattern matching"
count=$(grep -ci "error\|critical\|fatal" "${PROJECT_DIR}/sample-logs/app.log" || echo 0)
[[ $count -gt 0 ]] && pass "Errors detected in app.log: $count" || fail "No errors detected in app.log"

# 5. IP extraction from nginx log
echo "5. IP extraction"
ips=$(grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' "${PROJECT_DIR}/sample-logs/nginx-access.log" | wc -l)
[[ $ips -gt 0 ]] && pass "IPs found: $ips" || fail "No IPs extracted"

# 6. HTTP status codes detected
echo "6. HTTP status code extraction"
codes=$(awk '{print $9}' "${PROJECT_DIR}/sample-logs/nginx-access.log" | grep -E '^[0-9]{3}$' | wc -l)
[[ $codes -gt 0 ]] && pass "HTTP codes found: $codes" || fail "No HTTP codes detected"

# 7. Reports directory is writable
echo "7. Reports directory writable"
mkdir -p "${PROJECT_DIR}/reports"
touch "${PROJECT_DIR}/reports/.write_test" 2>/dev/null && \
  pass "Reports dir writable" && rm -f "${PROJECT_DIR}/reports/.write_test" || \
  fail "Reports dir not writable"

# 8. Run the analyzer end-to-end
echo "8. End-to-end run on sample-logs"
bash "${PROJECT_DIR}/scripts/log_analyzer.sh" "${PROJECT_DIR}/sample-logs" > /dev/null 2>&1 && \
  pass "Analyzer ran without error" || fail "Analyzer exited with error"

# 9. HTML report was generated
echo "9. HTML report generated"
html_count=$(find "${PROJECT_DIR}/reports" -name "*.html" 2>/dev/null | wc -l)
[[ $html_count -gt 0 ]] && pass "HTML report found" || fail "No HTML report generated"

# 10. Text report was generated
echo "10. Text report generated"
txt_count=$(find "${PROJECT_DIR}/reports" -name "*.txt" 2>/dev/null | wc -l)
[[ $txt_count -gt 0 ]] && pass "Text report found" || fail "No text report generated"

echo ""
echo "──────────────────────────────────────"
echo -e "Results: ${GREEN}${PASS} passed${NC}  ${RED}${FAIL} failed${NC}"
echo ""
[[ $FAIL -eq 0 ]] && echo -e "${GREEN}All tests passed! ✔${NC}" && exit 0 || \
  echo -e "${RED}Some tests failed.${NC}" && exit 1
