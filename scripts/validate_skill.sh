#!/usr/bin/env bash
# ==============================================================================
# validate_skill.sh
# Contract validator for the golang-review agent skill repository.
#
# Checks repository structure, frontmatter, routing rules, finding schema,
# internal references, security coverage, version gates, and package metadata.
# All paths are resolved from this script's location, so the working directory
# does not matter. Exit 0 means no errors; exit 1 means at least one error.
# ==============================================================================

set -euo pipefail

if (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4) )); then
    echo "validate_skill.sh requires Bash 4.4 or newer." >&2
    exit 2
fi
if (( $# > 0 )); then
    echo "Usage: validate_skill.sh" >&2
    exit 2
fi
export GIT_OPTIONAL_LOCKS=0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
SKILL_FILE="${SKILL_ROOT}/SKILL.md"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
NC='\033[0m'

ERRORS=0
WARNINGS=0

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_pass() { echo -e "${GREEN}[PASS]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; WARNINGS=$((WARNINGS + 1)); }
log_fail() { echo -e "${RED}[FAIL]${NC} $1"; ERRORS=$((ERRORS + 1)); }

echo "=========================================================="
echo "  Auditing Skill Contract: golang-review"
echo "  Root: ${SKILL_ROOT}"
echo "=========================================================="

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

CORE_FILES=(
    "SKILL.md"
    "README.md"
    "LICENSE"
    "CONTRIBUTING.md"
    "package.json"
    "pnpm-lock.yaml"
    "pnpm-workspace.yaml"
    ".husky/commit-msg"
    ".gitignore"
    ".github/copilot-instructions.md"
    ".github/workflows/validate.yml"
    ".cursor/rules/golang-review.mdc"
    "scripts/README.md"
    "scripts/review_diff.sh"
    "scripts/validate_skill.sh"
    "scripts/validate_documents.cjs"
    "scripts/test_skill_contract.sh"
    "templates/finding-examples.md"
    "templates/review-report.md"
)

CATEGORY_PREFIXES=(GR-CONC GR-CORR GR-SEC GR-RES GR-PERF GR-ARCH GR-TEST GR-DEPS)
# ------------------------------------------------------------------------------
# 1. Structure
# ------------------------------------------------------------------------------
log_info "Verifying required files..."
for rel in "${CORE_FILES[@]}"; do
    if [[ -f "${SKILL_ROOT}/${rel}" ]]; then
        log_pass "File exists: ${rel}"
    else
        log_fail "Missing required file: ${rel}"
    fi
done
for ref in "${REFERENCES[@]}"; do
    if [[ -f "${SKILL_ROOT}/references/${ref}" ]]; then
        log_pass "Reference exists: references/${ref}"
    else
        log_fail "Missing required reference: references/${ref}"
    fi
done
for rel in scripts/validate_skill.sh scripts/review_diff.sh scripts/test_skill_contract.sh .husky/commit-msg; do
    if [[ -x "${SKILL_ROOT}/${rel}" ]]; then
        log_pass "Script is executable: ${rel}"
    else
        log_fail "Script is not executable: ${rel}"
    fi
    if git -C "${SKILL_ROOT}" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        entry="$(git -C "${SKILL_ROOT}" ls-files --stage -- "${rel}")"
        if [[ "${entry}" == 100755\ * ]]; then
            log_pass "Git index mode 100755: ${rel}"
        else
            log_fail "Git index mode must be 100755: ${rel}"
        fi
    fi
done

if grep -qi "security applicability screen" "${SKILL_FILE}"; then
    log_pass "Security applicability screen is required"
else
    log_fail "SKILL.md missing security applicability screen requirement"
fi
if grep -qi "comprehensive security audit" "${SKILL_FILE}"; then
    log_pass "Comprehensive security audit behavior is defined"
else
    log_fail "SKILL.md missing comprehensive security audit behavior"
fi

# ------------------------------------------------------------------------------
# 4. Internal reference integrity
# ------------------------------------------------------------------------------
log_info "Checking internal Markdown references..."
# Include tracked, untracked, and newly created Markdown files. Exclude Git
# metadata, dependency directories, and documented generated directories.
MD_FILES=()
MD_SEEN=()
add_md_file() {
    local rel="$1"
    [[ -n "${rel}" ]] || return 0
    case "${rel}" in
        .git/*|*/.git/*|node_modules/*|*/node_modules/*|dist/*|*/dist/*|build/*|*/build/*) return 0 ;;
    esac
    if [[ ${#MD_SEEN[@]} -gt 0 ]]; then
        local seen
        for seen in "${MD_SEEN[@]}"; do
            if [[ "${seen}" == "${rel}" ]]; then return 0; fi
        done
    fi
    MD_SEEN+=("${rel}")
    MD_FILES+=("${rel}")
}
DOC_LIST="$(mktemp "${TMPDIR:-/tmp}/golang-review-docs.XXXXXX")"
trap 'rm -f "${DOC_LIST}"' EXIT
if git -C "${SKILL_ROOT}" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    if ! git -C "${SKILL_ROOT}" ls-files -z --cached --others --exclude-standard -- '*.md' > "${DOC_LIST}"; then
        log_fail "Could not enumerate Markdown files with Git"
    fi
elif ! (cd "${SKILL_ROOT}" && find . -type f -name '*.md' \
    -not -path './.git/*' -not -path './node_modules/*' \
    -not -path '*/node_modules/*' -not -path './dist/*' -not -path './build/*' -print0) > "${DOC_LIST}"; then
    log_fail "Could not enumerate Markdown files with find"
fi
while IFS= read -r -d '' rel; do
    if [[ -f "${SKILL_ROOT}/${rel#./}" ]]; then
        add_md_file "${rel#./}"
    fi
done < "${DOC_LIST}"
log_pass "Markdown files discovered: ${#MD_FILES[@]} (tracked and untracked)"

FRONTMATTER_FILES=(SKILL.md .cursor/rules/golang-review.mdc templates/finding-examples.md templates/review-report.md)
for ref in "${REFERENCES[@]}"; do
    FRONTMATTER_FILES+=("references/${ref}")
done
if printf '%s\0' "${MD_FILES[@]}" .cursor/rules/golang-review.mdc |
   node "${SKILL_ROOT}/scripts/validate_documents.cjs" "${SKILL_ROOT}" "${FRONTMATTER_FILES[@]}"; then
    log_pass "YAML frontmatter and rendered Markdown links are valid"
else
    log_fail "Frontmatter or rendered Markdown link validation failed"
fi

resolve_doc() {
    local from_dir="$1" target="$2"
    if [[ "${target}" == */ ]]; then
        if [[ -d "${from_dir}/${target}" ]]; then return 0; fi
        if [[ -d "${SKILL_ROOT}/${target}" ]]; then return 0; fi
        return 1
    fi
    if [[ -f "${from_dir}/${target}" ]]; then return 0; fi
    if [[ -f "${SKILL_ROOT}/references/${target}" ]]; then return 0; fi
    if [[ -f "${SKILL_ROOT}/${target}" ]]; then return 0; fi
    return 1
}

BROKEN_LINKS=0
for rel in "${MD_FILES[@]}"; do
    path="${SKILL_ROOT}/${rel}"
    [[ -f "${path}" ]] || continue
    from_dir="$(dirname "${path}")"
    while IFS= read -r hit; do
        [[ -z "${hit}" ]] && continue
        target="${hit#\`}"; target="${target%\`}"
        [[ "${target}" != *".md" ]] && continue
        if ! resolve_doc "${from_dir}" "${target}"; then
            log_fail "Unresolved document reference in ${rel}: ${target}"
            BROKEN_LINKS=$((BROKEN_LINKS + 1))
        fi
    done < <(grep -oE '`[A-Za-z0-9._/-]+\.md`' "${path}" || true)
done
if [[ "${BROKEN_LINKS}" -eq 0 ]]; then
    log_pass "All named Markdown document references resolve"
fi

# ------------------------------------------------------------------------------
# 5. Finding schema contract
# ------------------------------------------------------------------------------
log_info "Checking finding schema consistency..."
for token in P0 P1 P2 P3; do
    if grep -q "${token} - " "${SKILL_FILE}"; then
        log_pass "Severity token defined: ${token}"
    else
        log_fail "Severity token not defined in SKILL.md: ${token}"
    fi
done
for token in High Medium Low; do
    if grep -q "\*\*${token}:\*\*" "${SKILL_FILE}"; then
        log_pass "Confidence token defined: ${token}"
    else
        log_fail "Confidence token not defined in SKILL.md: ${token}"
    fi
done
if grep -qF '| Severity |' "${SKILL_FILE}" && grep -qF '| Confidence |' "${SKILL_FILE}"; then
    log_pass "Finding format defines severity and confidence slots"
else
    log_fail "Finding format slots missing from SKILL.md"
fi
for prefix in "${CATEGORY_PREFIXES[@]}"; do
    if grep -qF "${prefix}" "${SKILL_FILE}"; then
        log_pass "Category prefix defined: ${prefix}"
    else
        log_fail "Category prefix missing from SKILL.md: ${prefix}"
    fi
done
if grep -qE '^\[ P[0-3] \] \[ (High|Medium|Low) \] GR-[A-Z]+-[0-9]{3}:' \
        "${SKILL_ROOT}/templates/finding-examples.md" && \
   grep -qE '^\[ P[0-3] \] \[ (High|Medium|Low) \] GR-[A-Z]+-[0-9]{3}:' "${SKILL_FILE}"; then
    log_pass "Canonical finding header examples present"
else
    log_fail "No canonical finding header in SKILL.md or finding-examples.md"
fi

# Scan only files that define the review contract. Audit reports use their own
# GR-AUDIT-NNN IDs and are not finding templates, so they are not part of this
# check and need no filename exclusions.
ID_SCAN_FILES=(
    "${SKILL_FILE}"
    "${SKILL_ROOT}/README.md"
    "${SKILL_ROOT}/CONTRIBUTING.md"
    "${SKILL_ROOT}/scripts/README.md"
    "${SKILL_ROOT}/templates/finding-examples.md"
    "${SKILL_ROOT}/templates/review-report.md"
    "${SKILL_ROOT}/.cursor/rules/golang-review.mdc"
    "${SKILL_ROOT}/.github/copilot-instructions.md"
)
for ref in "${SKILL_ROOT}"/references/*.md; do
    if [[ -f "${ref}" ]]; then ID_SCAN_FILES+=("${ref}"); fi
done
if grep -qE '\[ (High|Medium|Low) confidence \]' "${ID_SCAN_FILES[@]}"; then
    log_fail "Legacy confidence spelling found; use '[ High ]', '[ Medium ]', or '[ Low ]'"
else
    log_pass "Confidence token spelling is consistent"
fi
if grep -nE '^\[ P[^]]* \] \[ [^]]+ \] GR-' "${ID_SCAN_FILES[@]}" |
   grep -vE ':\[ P[0-3] \] \[ (High|Medium|Low) \] GR-(CONC|CORR|SEC|RES|PERF|ARCH|TEST|DEPS)-[0-9]{3}: ' > "${DOC_LIST}"; then
    log_fail "Invalid finding header: $(head -n 1 "${DOC_LIST}")"
fi
UNKNOWN_IDS="$(grep -hoE 'GR-[A-Z]+-[0-9]{3}' "${ID_SCAN_FILES[@]}" | sort -u \
    | grep -vE '^GR-(CONC|CORR|SEC|RES|PERF|ARCH|TEST|DEPS)-[0-9]{3}$' || true)"
if [[ -n "${UNKNOWN_IDS}" ]]; then
    log_fail "Finding IDs use undeclared category prefixes: ${UNKNOWN_IDS//$'\n'/, }"
else
    log_pass "All finding IDs use declared category prefixes"
fi

for field in File Evidence Trigger Impact Recommendation; do
    if grep -qF "${field}:" "${SKILL_FILE}" && \
       grep -qF "${field}:" "${SKILL_ROOT}/templates/finding-examples.md" && \
       grep -qF "${field}:" "${SKILL_ROOT}/templates/review-report.md"; then
        log_pass "Required finding field consistent: ${field}"
    else
        log_fail "Required finding field missing from skill/templates: ${field}"
    fi
done
for field in Standards "Trust Boundary" "Exploit Prerequisites" "Execution Path" \
             "Security Impact" "Business Impact" "Compensating Controls" "Security Regression Test"; do
    if grep -qF "${field}:" "${SKILL_FILE}" && \
       grep -qF "${field}:" "${SKILL_ROOT}/templates/finding-examples.md" && \
       grep -qF "${field}" "${SKILL_ROOT}/templates/review-report.md"; then
        log_pass "Security finding field consistent: ${field}"
    else
        log_fail "Security finding field missing from skill/templates: ${field}"
    fi
done
for status in PASSED FAILED SKIPPED UNAVAILABLE; do
    if grep -qF "${status}" "${SKILL_FILE}" && \
       grep -qF "${status}" "${SKILL_ROOT}/templates/review-report.md"; then
        log_pass "Tool status defined: ${status}"
    else
        log_fail "Tool status missing from skill or report template: ${status}"
    fi
done
if grep -qF "Residual Risks" "${SKILL_ROOT}/templates/review-report.md"; then
    log_pass "Report template includes residual risks"
else
    log_fail "Report template missing residual risks section"
fi

# ------------------------------------------------------------------------------
# 6. Security coverage
# ------------------------------------------------------------------------------
log_info "Checking security guidance coverage..."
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
for pair in "references/security.md:SQL.{0,20}injection" \
            "references/security.md:SSRF" \
            "references/security.md:Authentication and Authorization" \
            "references/api-security.md:Broken Object Level Authorization" \
            "references/ai-agent-security.md:Prompt Injection" \
            "references/owasp-security.md:Mishandling of Exceptional Conditions"; do
    rel="${pair%%:*}"; regex="${pair#*:}"
    if grep -qiE "${regex}" "${SKILL_ROOT}/${rel}"; then
        log_pass "Required security topic documented in ${rel}: ${regex}"
    else
        log_fail "Missing security topic in ${rel}: ${regex}"
    fi
done

# ------------------------------------------------------------------------------
# 7. Version-aware guidance
# ------------------------------------------------------------------------------
log_info "Checking version-aware guidance..."
for phrase in '**Language semantics**' '**Standard-library API availability**' \
              '**Runtime compatibility behavior**' 'Go < 1.22' 'Go >= 1.22' \
              'Go < 1.23' 'Go 1.27+' 'per-iteration scope' 'go 1.23.0' \
              'time.Tick' 'asynctimerchan=1' 'removed in Go 1.27' \
              'always unbuffered' 'old retention' 'iter.Seq' 'os.OpenRoot' 'net/netip' \
              'log/slog' 'slices'; do
    if grep -qF "${phrase}" "${SKILL_FILE}"; then
        log_pass "SKILL.md documents version-sensitive rule: ${phrase}"
    else
        log_fail "SKILL.md missing version-sensitive rule: ${phrase}"
    fi
done
for ref in concurrency-and-context.md testing-and-quality.md; do
    for gate in 'Go < 1.22' 'Go >= 1.22'; do
        if grep -qF "${gate}" "${SKILL_ROOT}/references/${ref}"; then
            log_pass "${ref} states both sides of the loop-scope gate: ${gate}"
        else
            log_fail "${ref} missing loop-scope gate: ${gate}"
        fi
    done
done
for phrase in 'go 1.23.0' 'time.Tick' 'asynctimerchan' 'go.mod' \
              'Go < 1.23' 'Go 1.27+' 'always unbuffered' 'Go 1.23–1.26 toolchains' 'old retention'; do
    if grep -qF "${phrase}" "${SKILL_ROOT}/references/concurrency-and-context.md"; then
        log_pass "Concurrency reference documents timer gate: ${phrase}"
    else
        log_fail "Concurrency reference missing timer gate: ${phrase}"
    fi
done
if grep -qiE '(Go 1\.27\+|Go 1\.27 or later|1\.27 or newer).{0,120}asynctimerchan=1.{0,80}(restor|support|availab)' \
        "${SKILL_FILE}" \
        "${SKILL_ROOT}/references/concurrency-and-context.md" \
        "${SKILL_ROOT}/.cursor/rules/golang-review.mdc" \
        "${SKILL_ROOT}/.github/copilot-instructions.md"; then
    log_fail "Found a claim that asynctimerchan=1 is usable on Go 1.27+; the setting was removed"
else
    log_pass "No Go 1.27+ asynctimerchan availability claim"
fi
if grep -qiE 'time\.Tick.{0,60}(on every|every version|all versions)' "${SKILL_FILE}" || \
   grep -qiE 'time\.Tick.{0,60}(on every|every version|all versions)' \
        "${SKILL_ROOT}/references/concurrency-and-context.md"; then
    log_fail "Unconditional time.Tick leak claim found; timer behavior is go.mod-gated"
else
    log_pass "No unconditional time.Tick leak claim"
fi
if grep -qiE 'Go 1\.21\+' "${SKILL_ROOT}/README.md"; then
    log_fail "README states a fixed Go 1.21+ baseline; version gates are go.mod-driven"
else
    log_pass "README does not claim a fixed Go version baseline"
fi

# ------------------------------------------------------------------------------
# 8. Package metadata
# ------------------------------------------------------------------------------
log_info "Checking package metadata..."
PKG="${SKILL_ROOT}/package.json"
if [[ -f "${PKG}" ]]; then
    if ! command -v node >/dev/null 2>&1; then
        log_fail "node is required to parse package.json; script bindings were not validated"
    else
        # Parse JSON and assert exact key-to-value associations. Substring
        # matching allowed swapped or misplaced implementations to pass.
        if pkg_out="$(node -e '
const fs = require("fs");
let data;
try {
    data = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
} catch (err) {
    console.error("INVALID_JSON: " + err.message);
    process.exit(2);
}
const expected = {
    test: process.argv[2],
    validate: process.argv[3],
    "lint:md": process.argv[4],
    "lint:md:fix": process.argv[5],
    prepare: process.argv[6]
};
let bad = 0;
if (!data || typeof data !== "object" || Array.isArray(data)) {
    console.error("package.json must be a JSON object");
    process.exit(1);
}
if (data.license !== "MIT" || !/^MIT License/m.test(fs.readFileSync(process.argv[7], "utf8"))) {
    console.error("package.json license does not match LICENSE (MIT)");
    bad = 1;
}
if (!/^pnpm@\d+\.\d+\.\d+$/.test(data.packageManager)) {
    console.error("packageManager must pin an exact pnpm version");
    bad = 1;
}
for (const key of ["main", "devEngines"]) {
    if (Object.hasOwn(data, key)) {
        console.error("package.json contains irrelevant metadata: " + key);
        bad = 1;
    }
}
for (const key of Object.keys(expected)) {
    const actual = data.scripts && data.scripts[key];
    if (actual === expected[key]) {
        console.log("OK " + key);
    } else {
        console.error("MISMATCH " + key + " expected=" + JSON.stringify(expected[key]) +
            " actual=" + JSON.stringify(actual === undefined ? null : actual));
        bad = 1;
    }
}
if (!data.scripts || Object.keys(data.scripts).length === 0) {
    console.error("NO_SCRIPTS");
    bad = 1;
}
process.exit(bad ? 1 : 0);
' "${PKG}" \
              'bash scripts/test_skill_contract.sh' \
              'bash scripts/validate_skill.sh' \
              "markdownlint --dot '**/*.md'" \
              "markdownlint --dot --fix '**/*.md'" \
              'husky' "${SKILL_ROOT}/LICENSE" 2>&1)"; then
            pkg_status=0
        else
            pkg_status=$?
        fi
        if [[ "${pkg_status}" -eq 0 ]]; then
            log_pass "package.json parses and every script is bound to its intended implementation"
        else
            log_fail "package.json script binding validation failed (exit ${pkg_status}): ${pkg_out//$'\n'/; }"
        fi
    fi
fi

# ------------------------------------------------------------------------------
# 9. Markdown hygiene
# ------------------------------------------------------------------------------
log_info "Checking Markdown hygiene..."
HYGIENE_START="${ERRORS}"
for rel in "${MD_FILES[@]}"; do
    path="${SKILL_ROOT}/${rel}"
    [[ -f "${path}" ]] || continue
    if grep -n '[[:blank:]]$' "${path}" >/dev/null; then
        log_fail "Trailing whitespace: ${rel}"
    fi
    if grep -n $'\t' "${path}" >/dev/null; then
        log_fail "Literal tab: ${rel}"
    fi
    fences="$(grep -c '^[[:space:]]*```' "${path}" || true)"
    if [[ $((fences % 2)) -ne 0 ]]; then
        log_fail "Unbalanced fenced code blocks: ${rel}"
    fi
done
[[ "${ERRORS}" -ne "${HYGIENE_START}" ]] || log_pass "Markdown hygiene scan complete"

# ------------------------------------------------------------------------------
# 10. Preserved architecture
# ------------------------------------------------------------------------------
log_info "Checking preserved architecture..."
if grep -q 'git clone' "${SKILL_ROOT}/README.md" && \
   grep -q '.agents/skills/golang-review' "${SKILL_ROOT}/README.md"; then
    log_pass "Installation instructions preserved"
else
    log_fail "Installation instructions missing from README.md"
fi
if grep -q 'Effective Go' "${SKILL_FILE}" && grep -q 'Go Code Review Comments' "${SKILL_FILE}"; then
    log_pass "Foundational Go standards retained"
else
    log_fail "Foundational Go standards missing from SKILL.md"
fi
if grep -qF 'Progressive Disclosure' "${SKILL_ROOT}/README.md" || \
   grep -qi 'progressive.disclosure' "${SKILL_FILE}"; then
    log_pass "Progressive disclosure architecture retained"
else
    log_fail "Progressive disclosure architecture not documented"
fi

# ------------------------------------------------------------------------------
echo "=========================================================="
if [[ ${ERRORS} -eq 0 ]]; then
    echo -e "${GREEN}VALIDATION SUCCEEDED!${NC} 0 error(s), ${WARNINGS} warning(s)."
    exit 0
else
    echo -e "${RED}VALIDATION FAILED!${NC} ${ERRORS} error(s), ${WARNINGS} warning(s)."
    exit 1
fi
