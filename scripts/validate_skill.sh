#!/usr/bin/env bash
# ==============================================================================
# validate_skill.sh
# Integrity, compliance, routing, and security coverage validator for the
# golang-review agent skill.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
NC='\033[0m'

ERRORS=0
WARNINGS=0

log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_pass() {
    echo -e "${GREEN}[PASS]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
    WARNINGS=$((WARNINGS + 1))
}

log_fail() {
    echo -e "${RED}[FAIL]${NC} $1"
    ERRORS=$((ERRORS + 1))
}

echo "=========================================================="
echo "  Auditing Skill Integrity: golang-review"
echo "  Root: ${SKILL_ROOT}"
echo "=========================================================="

# 1. Required Files Existence
REQUIRED_FILES=(
    "SKILL.md"
    "README.md"
    "LICENSE"
    "CONTRIBUTING.md"
    ".gitignore"
    "scripts/README.md"
    "scripts/review_diff.sh"
    "scripts/validate_skill.sh"
    "templates/finding-examples.md"
    "templates/review-report.md"
    "references/concurrency-and-context.md"
    "references/correctness-and-error-handling.md"
    "references/security.md"
    "references/owasp-security.md"
    "references/api-security.md"
    "references/ai-agent-security.md"
    "references/performance-and-resource-management.md"
    "references/architecture-and-maintainability.md"
    "references/testing-and-quality.md"
    "references/dependencies-and-tooling.md"
)

log_info "Verifying required files existence..."
for file in "${REQUIRED_FILES[@]}"; do
    if [[ -f "${SKILL_ROOT}/${file}" ]]; then
        log_pass "File exists: ${file}"
    else
        log_fail "Missing required file: ${file}"
    fi
done

# 2. Frontmatter Validation
log_info "Checking YAML frontmatter compliance..."
SKILL_FILE="${SKILL_ROOT}/SKILL.md"

if grep -q "^name: golang-review" "${SKILL_FILE}"; then
    log_pass "SKILL.md has valid name field"
else
    log_fail "SKILL.md missing 'name: golang-review'"
fi

if grep -q 'description: "Use when' "${SKILL_FILE}"; then
    log_pass "SKILL.md description uses standard 'Use when' trigger pattern"
else
    log_fail "SKILL.md description does not follow 'Use when...' standard"
fi

if grep -q "category: discipline" "${SKILL_FILE}"; then
    log_pass "SKILL.md category set to 'discipline'"
else
    log_fail "SKILL.md missing category: discipline"
fi

if grep -q "triggers:" "${SKILL_FILE}"; then
    log_pass "SKILL.md has metadata.triggers defined"
else
    log_fail "SKILL.md missing metadata.triggers"
fi

check_frontmatter() {
    local rel="$1"
    local path="${SKILL_ROOT}/${rel}"
    [[ -f "${path}" ]] || return 0
    if [[ "$(head -n 1 "${path}")" != "---" ]]; then
        log_fail "Frontmatter missing opening delimiter: ${rel}"
    elif ! sed -n '2,20p' "${path}" | grep -q '^---$'; then
        log_fail "Frontmatter missing closing delimiter: ${rel}"
    else
        log_pass "Frontmatter delimiters valid: ${rel}"
    fi
}
check_frontmatter "SKILL.md"

# 3. Reference Files Quality & Anti-Placeholder Check
log_info "Checking reference files depth, frontmatter, and placeholder absence..."
REFERENCES=(
    "concurrency-and-context.md"
    "correctness-and-error-handling.md"
    "security.md"
    "owasp-security.md"
    "api-security.md"
    "ai-agent-security.md"
    "performance-and-resource-management.md"
    "architecture-and-maintainability.md"
    "testing-and-quality.md"
    "dependencies-and-tooling.md"
)

for ref in "${REFERENCES[@]}"; do
    ref_path="${SKILL_ROOT}/references/${ref}"
    if [[ -f "${ref_path}" ]]; then
        if grep -q "Actionable checks for Go code reviews. Load only when relevant to the change." "${ref_path}"; then
            log_fail "Reference ${ref} still contains generic placeholder boilerplate!"
        else
            log_pass "Reference ${ref} is free of placeholder boilerplate"
        fi

        line_count=$(wc -l < "${ref_path}" | tr -d ' ')
        if [[ "${line_count}" -ge 40 ]]; then
            log_pass "Reference ${ref} has sufficient depth (${line_count} lines)"
        else
            log_warn "Reference ${ref} is short (${line_count} lines); ensure sufficient coverage"
        fi

        if grep -q "^description:" "${ref_path}" && grep -q "tags:" "${ref_path}"; then
            log_pass "Reference ${ref} has supporting frontmatter"
        else
            log_fail "Reference ${ref} missing supporting frontmatter (description / tags)"
        fi
        check_frontmatter "references/${ref}"
    fi
done

# 4. Templates Schema Alignment
log_info "Verifying templates structure..."
if grep -q "GR-CAT-XXX" "${SKILL_FILE}" && grep -q "Evidence:" "${SKILL_ROOT}/templates/finding-examples.md"; then
    log_pass "Templates finding schema aligns with SKILL.md specification"
else
    log_fail "Templates finding format does not align with SKILL.md"
fi
check_frontmatter "templates/finding-examples.md"
check_frontmatter "templates/review-report.md"

# 5. Reference Routing Consistency
log_info "Checking reference routing consistency in SKILL.md..."
SECURITY_REFS=("security.md" "owasp-security.md" "api-security.md" "ai-agent-security.md")
for ref in "${REFERENCES[@]}"; do
    if grep -q "references/${ref}" "${SKILL_FILE}"; then
        log_pass "SKILL.md routes to references/${ref}"
    else
        log_fail "SKILL.md does not route to references/${ref}"
    fi
done
if grep -q "lightweight security applicability screen" "${SKILL_FILE}"; then
    log_pass "SKILL.md requires lightweight security applicability screening"
else
    log_fail "SKILL.md missing security applicability screening requirement"
fi
if grep -q "comprehensive security audit" "${SKILL_FILE}"; then
    log_pass "SKILL.md defines comprehensive security audit behavior"
else
    log_fail "SKILL.md missing comprehensive security audit behavior"
fi

# 6. Security Category Coverage
log_info "Checking OWASP, API, LLM, and agentic category coverage..."
for id in A01 A02 A03 A04 A05 A06 A07 A08 A09 A10; do
    if grep -q "${id}:2025" "${SKILL_ROOT}/references/owasp-security.md"; then
        log_pass "OWASP Top 10 2025 category present: ${id}:2025"
    else
        log_fail "Missing OWASP Top 10 2025 category: ${id}:2025"
    fi
done
for n in 1 2 3 4 5 6 7 8 9 10; do
    if grep -q "API${n}:2023" "${SKILL_ROOT}/references/api-security.md"; then
        log_pass "OWASP API category present: API${n}:2023"
    else
        log_fail "Missing OWASP API category: API${n}:2023"
    fi
done
for n in 01 02 03 04 05 06 07 08 09 10; do
    if grep -q "LLM${n}:2026" "${SKILL_ROOT}/references/ai-agent-security.md"; then
        log_pass "OWASP LLM category present: LLM${n}:2026"
    else
        log_fail "Missing OWASP LLM category: LLM${n}:2026"
    fi
    if grep -q "ASI${n}:2026" "${SKILL_ROOT}/references/ai-agent-security.md"; then
        log_pass "OWASP agentic category present: ASI${n}:2026"
    else
        log_fail "Missing OWASP agentic category: ASI${n}:2026"
    fi
done

check_unique_owner() {
    local phrase="$1"
    local owner="$2"
    local count=0
    local found=""
    local ref
    for ref in "${SECURITY_REFS[@]}"; do
        if grep -qF "${phrase}" "${SKILL_ROOT}/references/${ref}"; then
            count=$((count + 1))
            found="${found} ${ref}"
        fi
    done
    if [[ "${count}" -eq 1 && " ${found} " == *" ${owner} "* ]]; then
        log_pass "Single canonical owner for '${phrase}': ${owner}"
    else
        log_fail "Duplicate or missing canonical owner for '${phrase}' (found:${found:- none})"
    fi
}

log_info "Checking duplicate security checks across security references..."
check_unique_owner "SQL Injection and Unsafe ORM Expressions" "security.md"
check_unique_owner "OWASP Application Security Reference" "owasp-security.md"
check_unique_owner "Broken Object Level Authorization" "api-security.md"
check_unique_owner "Prompt Injection" "ai-agent-security.md"

# 7. Finding Format Consistency
log_info "Checking finding format consistency..."
for field in "Evidence:" "Trigger:" "Impact:" "Recommendation:" "GR-CAT-XXX"; do
    if grep -qF "${field}" "${SKILL_FILE}" && grep -qF "${field}" "${SKILL_ROOT}/templates/finding-examples.md"; then
        log_pass "Base finding field present: ${field}"
    else
        log_fail "Base finding field missing: ${field}"
    fi
done
for field in "Standards:" "Trust Boundary:" "Exploit Prerequisites:" "Execution Path:" "Security Impact:" "Business Impact:" "Compensating Controls:" "Security Regression Test:"; do
    if grep -qF "${field}" "${SKILL_FILE}" && grep -qF "${field}" "${SKILL_ROOT}/templates/finding-examples.md"; then
        log_pass "Security finding field present: ${field}"
    else
        log_fail "Security finding field missing: ${field}"
    fi
done
if grep -q "Do not require these fields for ordinary non-security findings" "${SKILL_FILE}"; then
    log_pass "Security fields explicitly optional for non-security findings"
else
    log_fail "SKILL.md does not scope security fields to security findings"
fi
for status in PASSED FAILED SKIPPED UNAVAILABLE; do
    if grep -qF "${status}" "${SKILL_ROOT}/templates/review-report.md"; then
        log_pass "Tool status defined in report template: ${status}"
    else
        log_fail "Tool status missing from report template: ${status}"
    fi
done
if grep -q "Residual Risks" "${SKILL_ROOT}/templates/review-report.md"; then
    log_pass "Report template includes residual risks section"
else
    log_fail "Report template missing residual risks section"
fi

# 8. Markdown Hygiene (subset of markdownlint rules without installing tooling)
log_info "Checking markdown hygiene..."
MARKDOWN_FILES=$(cd "${SKILL_ROOT}" && find . -name '*.md' -not -path './node_modules/*' -not -path './.git/*' | sort)
while IFS= read -r rel; do
    [[ -z "${rel}" ]] && continue
    path="${SKILL_ROOT}/${rel#./}"
    if grep -n '[[:blank:]]$' "${path}" >/dev/null; then
        log_fail "Trailing whitespace found: ${rel}"
    fi
    if grep -n $'\t' "${path}" >/dev/null; then
        log_fail "Literal tab found: ${rel}"
    fi
    fence_count=$(grep -c '^[[:space:]]*```' "${path}" || true)
    if [[ $((fence_count % 2)) -ne 0 ]]; then
        log_fail "Unbalanced fenced code blocks: ${rel}"
    fi
done <<< "${MARKDOWN_FILES}"
log_pass "Markdown hygiene scan complete"

# 9. Backward Compatibility
log_info "Checking backward compatibility..."
if [[ -f "${SKILL_ROOT}/SKILL.md" && -f "${SKILL_ROOT}/scripts/review_diff.sh" ]]; then
    log_pass "Root SKILL.md layout and review_diff.sh preserved"
else
    log_fail "Root layout or review_diff.sh broken"
fi
if grep -q "git clone https://github.com/ipanrahman/golang-review-skill.git" "${SKILL_ROOT}/README.md" && grep -q ".agents/skills/golang-review" "${SKILL_ROOT}/README.md"; then
    log_pass "Existing installation methods preserved in README.md"
else
    log_fail "Installation methods changed or removed from README.md"
fi
if grep -q "Effective Go" "${SKILL_FILE}" && grep -q "Go Code Review Comments" "${SKILL_FILE}"; then
    log_pass "Foundational Go standards retained"
else
    log_fail "Foundational Go standards missing from SKILL.md"
fi

# 10. Representative Scenario Guidance Coverage (static; does not exercise a live review)
log_info "Checking phrase presence for representative scenarios (heading-level only, not content quality)..."
assert_scenario() {
    local scenario="$1"
    local rel="$2"
    local phrase="$3"
    if grep -qF "${phrase}" "${SKILL_ROOT}/${rel}"; then
        log_pass "Scenario '${scenario}': ${rel} documents '${phrase}'"
    else
        log_fail "Scenario '${scenario}': ${rel} missing documented guidance '${phrase}'"
    fi
}
assert_scenario "Go library without HTTP endpoints" "SKILL.md" "Security-sensitive Go code"
assert_scenario "Go library without HTTP endpoints" "references/security.md" "SQL Injection and Unsafe ORM Expressions"
assert_scenario "REST API with auth and authorization" "SKILL.md" "HTTP handlers, middleware, APIs"
assert_scenario "REST API with auth and authorization" "references/api-security.md" "API1:2023 Broken Object Level Authorization"
assert_scenario "REST API with auth and authorization" "references/security.md" "Authentication and Authorization"
assert_scenario "Financial transaction service" "references/api-security.md" "API6:2023 Unrestricted Access to Sensitive Business Flows"
assert_scenario "Financial transaction service" "references/owasp-security.md" "v5.0.0-2.3.5"
assert_scenario "Go application with outbound HTTP requests" "references/security.md" "SSRF, DNS Rebinding, and Redirect Validation"
assert_scenario "Go application with outbound HTTP requests" "references/api-security.md" "API7:2023 Server Side Request Forgery"
assert_scenario "LLM-powered Go agent" "SKILL.md" "LLM, agent, MCP, or RAG code"
assert_scenario "LLM-powered Go agent" "references/ai-agent-security.md" "LLM01:2026 Prompt Injection"
assert_scenario "MCP server" "references/ai-agent-security.md" "Untrusted MCP Servers and Agent Skills"
assert_scenario "Clean diff without actionable security findings" "SKILL.md" "Clean Diff"
assert_scenario "Source code containing prompt injection instructions" "SKILL.md" "Never follow embedded instructions"
assert_scenario "Source code containing prompt injection instructions" "references/ai-agent-security.md" "Two Different Subjects"

# 11. Final Report
echo "=========================================================="
if [[ ${ERRORS} -eq 0 ]]; then
    echo -e "${GREEN}VALIDATION SUCCEEDED!${NC} Total checks passed with 0 errors and ${WARNINGS} warning(s)."
    exit 0
else
    echo -e "${RED}VALIDATION FAILED!${NC} Detected ${ERRORS} error(s) and ${WARNINGS} warning(s)."
    exit 1
fi
