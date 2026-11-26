#!/usr/bin/env bash
# ==============================================================================
# review_diff.sh
# Read-only evidence harvester for Go code reviews.
#
# Modes:
#   diff (default)  Scan changed and untracked Go files against a git ref.
#   --all|--full    Scan every tracked Go file (full audit, no truncation).
#
# Deterministic checks (gofmt, go vet) set the exit status. Regex pattern hits
# are heuristic candidates only; they never set the exit status and no AST
# analysis is performed. Exit 0 = no deterministic failure, 1 = deterministic
# check failed, 2 = usage or repository/ref error.
# ==============================================================================

set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
BOLD='\033[1m'
NC='\033[0m'

usage() {
    cat <<'EOF'
Usage: review_diff.sh [--all|--full] [ref]

  (no args)   diff mode: changed and untracked .go/go.mod files vs HEAD
  [ref]       diff mode: changed and untracked .go/go.mod files vs <ref>
  --all       full audit: every tracked .go/go.mod file, no truncation
  -h, --help  show this help

Diff mode never expands into a full audit when the diff is empty.
EOF
}

MODE="diff"
REF=""
REF_SET=0
for arg in "$@"; do
    case "${arg}" in
        --all|--full) MODE="full" ;;
        -h|--help) usage; exit 0 ;;
        -*)
            echo -e "${RED}[ERROR]${NC} Unknown option: ${arg}" >&2
            usage >&2
            exit 2
            ;;
        *)
            if [[ "${REF_SET}" -eq 1 ]]; then
                echo -e "${RED}[ERROR]${NC} Only one ref argument is allowed (got '${REF}' and '${arg}')." >&2
                exit 2
            fi
            REF="${arg}"
            REF_SET=1
            ;;
    esac
done

if [[ "${MODE}" == "full" && "${REF_SET}" -eq 1 ]]; then
    echo -e "${RED}[ERROR]${NC} --all cannot be combined with a ref argument." >&2
    exit 2
fi
[[ "${REF_SET}" -eq 1 ]] || REF="HEAD"

if ! git -C "${REPO_ROOT}" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo -e "${RED}[ERROR]${NC} Not inside a Git repository: ${REPO_ROOT}" >&2
    exit 2
fi

FAIL_STATUS=0
record_failure() {
    local status="$1"
    if [[ "${status}" -ge 1 && "${status}" -le 125 ]]; then
        FAIL_STATUS="${status}"
    else
        FAIL_STATUS=1
    fi
}

echo -e "${BOLD}==========================================================${NC}"
echo -e "${BOLD}  golang-review: read-only evidence harvester${NC}"
if [[ "${MODE}" == "full" ]]; then
    echo -e "${BOLD}  Mode: FULL AUDIT (all tracked Go files)${NC}"
else
    echo -e "${BOLD}  Mode: DIFF (ref: ${REF})${NC}"
fi
echo -e "${BOLD}  Repository: ${REPO_ROOT}${NC}"
echo -e "${BOLD}==========================================================${NC}"

# ------------------------------------------------------------------------------
# 1. Go version directive (the go.mod language version is the primary signal)
# ------------------------------------------------------------------------------
GO_VERSION="unknown"
if [[ -f "${REPO_ROOT}/go.mod" ]]; then
    GO_VERSION="$(awk '$1 == "go" && $2 ~ /^[0-9]+\.[0-9]+/ { print $2; exit }' "${REPO_ROOT}/go.mod")"
    [[ -n "${GO_VERSION}" ]] || GO_VERSION="unknown"
fi
echo -e "${BLUE}[INFO]${NC} Go directive from go.mod: ${BOLD}${GO_VERSION}${NC}"

version_ge() {
    local actual="$1" wanted="$2"
    [[ "${actual}" != "unknown" ]] || return 1
    local a_major="${actual%%.*}" a_minor="${actual#*.}"
    local w_major="${wanted%%.*}" w_minor="${wanted#*.}"
    a_minor="${a_minor%%.*}"; w_minor="${w_minor%%.*}"
    [[ "${a_major}" =~ ^[0-9]+$ && "${a_minor}" =~ ^[0-9]+$ ]] || return 1
    (( 10#${a_major} > 10#${w_major} || (10#${a_major} == 10#${w_major} && 10#${a_minor} >= 10#${w_minor}) ))
}

if [[ "${GO_VERSION}" != "unknown" ]]; then
    if version_ge "${GO_VERSION}" "1.22"; then
        echo -e "${GREEN}[NOTE]${NC} Language semantics (go directive >= 1.22): loop variables have per-iteration scope; do not flag captures."
    else
        echo -e "${YELLOW}[NOTE]${NC} Language semantics (go directive < 1.22): check loop variable captures in goroutines and t.Parallel() subtests."
    fi
    if version_ge "${GO_VERSION}" "1.23"; then
        echo -e "${GREEN}[NOTE]${NC} API availability (toolchain >= 1.23): iter.Seq/iter.Seq2 exist; check yield handling."
    fi
    if version_ge "${GO_VERSION}" "1.27"; then
        echo -e "${GREEN}[NOTE]${NC} Runtime compatibility (go directive >= 1.27): timer channels are always unbuffered. asynctimerchan was removed in Go 1.27 and GODEBUG=asynctimerchan=1 is rejected by the go command; do not recommend it."
    elif version_ge "${GO_VERSION}" "1.23"; then
        echo -e "${GREEN}[NOTE]${NC} Runtime compatibility (go directive >= 1.23.0): unreferenced time.NewTimer/NewTicker values are GC-collected, and time.Tick is collectable on these modules."
        echo -e "${YELLOW}[NOTE]${NC} GODEBUG=asynctimerchan=1 is supported only on toolchains 1.23-1.26; it is removed on Go 1.27+ and must not be recommended there."
    else
        echo -e "${YELLOW}[NOTE]${NC} Runtime compatibility (go directive < 1.23): unstopped timers and tickers, including time.Tick, can retain resources and timer channels are buffered."
    fi
    if version_ge "${GO_VERSION}" "1.24"; then
        echo -e "${GREEN}[NOTE]${NC} API availability (toolchain >= 1.24): os.Root/os.OpenRoot are available; prefer them for untrusted filesystem paths."
    fi
else
    echo -e "${YELLOW}[NOTE]${NC} No go.mod go directive found; version-dependent gates were not applied."
fi

# ------------------------------------------------------------------------------
# 2. File selection
# ------------------------------------------------------------------------------
FILES=()
SKIPPED=()
UNTRACKED=()
add_file() {
    local f="$1"
    [[ -n "${f}" ]] || return 0
    if [[ ${#FILES[@]} -gt 0 ]]; then
        local existing
        for existing in "${FILES[@]}"; do
            [[ "${existing}" == "${f}" ]] && return 0
        done
    fi
    FILES+=("${f}")
}

if [[ "${MODE}" == "diff" ]]; then
    if ! git -C "${REPO_ROOT}" rev-parse --verify --quiet "${REF}^{commit}" >/dev/null 2>&1; then
        echo -e "${RED}[ERROR]${NC} Invalid or missing ref '${REF}'. No files were scanned." >&2
        exit 2
    fi
    while IFS= read -r f; do add_file "${f}"; done < <(
        git -C "${REPO_ROOT}" diff --name-only "${REF}" -- '*.go' 'go.mod' || true
    )
    while IFS= read -r f; do
        [[ -n "${f}" ]] && UNTRACKED+=("${f}") && add_file "${f}"
    done < <(
        git -C "${REPO_ROOT}" ls-files --others --exclude-standard -- '*.go' || true
    )
else
    while IFS= read -r f; do add_file "${f}"; done < <(
        git -C "${REPO_ROOT}" ls-files -- '*.go' 'go.mod' || true
    )
fi

IN_SCOPE=()
for f in "${FILES[@]}"; do
    if [[ -f "${REPO_ROOT}/${f}" ]]; then
        IN_SCOPE+=("${f}")
    else
        SKIPPED+=("${f}")
    fi
done

echo ""
echo -e "${BLUE}[INFO]${NC} Files in scope: ${#IN_SCOPE[@]}"
for f in "${IN_SCOPE[@]}"; do echo "  - ${f}"; done
if [[ ${#SKIPPED[@]} -gt 0 ]]; then
    echo -e "${YELLOW}[INFO]${NC} Files skipped (no longer present): ${#SKIPPED[@]}"
    for f in "${SKIPPED[@]}"; do echo "  - ${f} (deleted)"; done
fi

if [[ "${MODE}" == "diff" && ${#IN_SCOPE[@]} -eq 0 ]]; then
    echo -e "${YELLOW}[INFO]${NC} Empty diff: no changed or untracked Go files against '${REF}'."
    echo -e "${YELLOW}[INFO]${NC} Diff mode does not substitute a full audit. Files scanned: 0. No checks reported as PASSED."
    echo -e "${BOLD}==========================================================${NC}"
    exit 0
fi

# ------------------------------------------------------------------------------
# 3. gofmt (probe availability; report FAILED distinctly from UNAVAILABLE)
# ------------------------------------------------------------------------------
echo ""
if command -v gofmt >/dev/null 2>&1; then
    echo -e "${BLUE}[INFO]${NC} Running gofmt -d on ${#IN_SCOPE[@]} file(s)..."
    FORMAT_FAILURES=0
    for f in "${IN_SCOPE[@]}"; do
        [[ "${f}" == *.go ]] || continue
        if out="$(gofmt -d "${REPO_ROOT}/${f}" 2>&1)"; then
            if [[ -n "${out}" ]]; then
                echo -e "${RED}[FAILED]${NC} Formatting discrepancy: ${f}"
                printf '%s\n' "${out}" | head -n 20
                FORMAT_FAILURES=$((FORMAT_FAILURES + 1))
                record_failure 1
            else
                echo -e "${GREEN}[PASSED]${NC} gofmt: ${f}"
            fi
        else
            status=$?
            echo -e "${RED}[FAILED]${NC} gofmt could not parse ${f} (exit ${status})"
            printf '%s\n' "${out}" | head -n 20
            FORMAT_FAILURES=$((FORMAT_FAILURES + 1))
            record_failure "${status}"
        fi
    done
    if [[ "${FORMAT_FAILURES}" -eq 0 ]]; then
        echo -e "${GREEN}[PASSED]${NC} gofmt reported no discrepancies in scanned files."
    fi
else
    echo -e "${YELLOW}[UNAVAILABLE]${NC} gofmt: command not found; formatting check not executed."
fi

# ------------------------------------------------------------------------------
# 4. go vet
# ------------------------------------------------------------------------------
echo ""
if ! command -v go >/dev/null 2>&1; then
    echo -e "${YELLOW}[UNAVAILABLE]${NC} go vet: 'go' command not found; check not executed."
elif [[ ! -f "${REPO_ROOT}/go.mod" ]]; then
    echo -e "${YELLOW}[UNAVAILABLE]${NC} go vet: no go.mod in ${REPO_ROOT}; check not executed."
else
    echo -e "${BLUE}[INFO]${NC} Running go vet ./..."
    if out="$(cd "${REPO_ROOT}" && go vet ./... 2>&1)"; then
        if [[ -n "${out}" ]]; then
            echo -e "${RED}[FAILED]${NC} go vet printed diagnostics (exit 0):"
            printf '%s\n' "${out}"
            record_failure 1
        else
            echo -e "${GREEN}[PASSED]${NC} go vet: 0 diagnostics."
        fi
    else
        status=$?
        echo -e "${RED}[FAILED]${NC} go vet exited ${status}:"
        printf '%s\n' "${out}"
        record_failure "${status}"
    fi
fi

# ------------------------------------------------------------------------------
# 5. Regex heuristic candidates (not AST analysis, not proof)
# ------------------------------------------------------------------------------
echo ""
echo -e "${BLUE}[INFO]${NC} Regex heuristic scan (candidates only; no AST analysis)..."
SCAN_CONTENT=""
if [[ "${MODE}" == "diff" ]]; then
    SCAN_CONTENT="$(git -C "${REPO_ROOT}" diff "${REF}" -- '*.go' 2>/dev/null || true)"
    for f in "${UNTRACKED[@]}"; do
        [[ -f "${REPO_ROOT}/${f}" ]] && SCAN_CONTENT+=$'\n'"$(sed 's/^/+/' "${REPO_ROOT}/${f}")"
    done
else
    for f in "${IN_SCOPE[@]}"; do
        [[ "${f}" == *.go && -f "${REPO_ROOT}/${f}" ]] && SCAN_CONTENT+=$'\n'"$(sed 's/^/+/' "${REPO_ROOT}/${f}")"
    done
fi

check_pattern() {
    local pattern="$1" category="$2" warning="$3"
    if printf '%s\n' "${SCAN_CONTENT}" | grep -E "^\+.*${pattern}" >/dev/null 2>&1; then
        echo -e "${YELLOW}[CANDIDATE]${NC} [${category}] ${warning}"
    fi
}

check_pattern "make\([[:space:]]*chan[[:space:]]+[^,)]+[[:space:]]*\)" "GR-CONC" "Unbuffered channel creation; verify the sender cannot block after caller return."
check_pattern "defer .*\.Close\(\)" "GR-RES" "Deferred Close(); verify writer flush errors and nil receivers before defer."
check_pattern "fmt\.Sprintf\(.*(SELECT|INSERT|UPDATE|DELETE|FROM|WHERE)" "GR-SEC" "Possible raw SQL formatting; verify parameterization."
check_pattern "exec\.Command\(\"(sh|bash|zsh)\"" "GR-SEC" "Shell interpreter invocation; prefer direct binary arguments."
check_pattern "http\.ListenAndServe\(" "GR-RES" "Default server without timeouts; prefer http.Server with ReadHeaderTimeout."
check_pattern "slog\.(Info|Error|Warn|Debug)\(.*(password|token|secret|apiKey)" "GR-SEC" "Possible credential logging in slog call."
check_pattern "func\(yield func\([^)]+\) bool\)" "GR-CONC" "iter.Seq definition; verify the yield return value is checked."
check_pattern "yield\([^)]+\)" "GR-CONC" "Yield call; verify caller returns on false."
check_pattern "os\.OpenRoot\(" "GR-SEC" "os.Root usage (Go 1.24+); verify untrusted paths use root.Open()."
check_pattern "filepath\.Clean\(|filepath\.Rel\(" "GR-SEC" "Lexical path sanitization; consider os.Root (Go 1.24+) for containment."
check_pattern "db\.Begin(Tx)?\(" "GR-RES" "Transaction started; verify deferred Rollback() immediately follows."
check_pattern "type [A-Z][a-zA-Z0-9]* struct \{" "GR-PERF" "Struct definition; consider field ordering on high-volume 64-bit types."
check_pattern "sync\.OnceValue|sync\.OnceValues" "GR-CONC" "sync.OnceValue/OnceValues (Go 1.21+); idiomatic lazy initialization."
check_pattern "iter\.Seq|iter\.Seq2" "GR-CONC" "iter.Seq usage; verify the yield contract."

echo -e "${YELLOW}[INFO]${NC} Heuristic candidates require manual verification in code; they do not set the exit status."

echo ""
echo -e "${BOLD}==========================================================${NC}"
echo -e "${GREEN}Evidence harvest complete.${NC} Mode: ${MODE}. Files scanned: ${#IN_SCOPE[@]}."
echo -e "${BOLD}Use deterministic CHECK results as evidence; treat CANDIDATE lines as leads.${NC}"
echo -e "${BOLD}==========================================================${NC}"
exit "${FAIL_STATUS}"
