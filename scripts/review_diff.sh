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
# analysis is performed. Exit 0 = no deterministic failure, 1 = formatting or check failure, 2 = usage or discovery error.
# Nonzero tool exits up to 125 are propagated; the first failure wins.
# ==============================================================================

set -euo pipefail

if (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4) )); then
    echo "review_diff.sh requires Bash 4.4 or newer." >&2
    exit 2
fi
export GIT_OPTIONAL_LOCKS=0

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
    [[ "${FAIL_STATUS}" -eq 0 ]] || return 0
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

if [[ "${GO_VERSION}" != "unknown" ]] && version_ge "${GO_VERSION}" "1.22"; then
    echo -e "${GREEN}[NOTE]${NC} Loop variables declared by the loop have per-iteration scope in Go language version 1.22+. Check assignment to existing variables and per-file build constraints separately."
fi

# A nonempty whitespace GOFLAGS overrides saved flags without adding arguments.
TOOLCHAIN="unknown"
WORKSPACE="unknown"
if command -v go >/dev/null 2>&1 &&
   go_env="$(cd "${REPO_ROOT}" && GOFLAGS=' ' GOPROXY=off GONOPROXY=none go env GOVERSION GOWORK 2>/dev/null)"; then
    TOOLCHAIN="${go_env%%$'\n'*}"
    WORKSPACE=""
    if [[ "${go_env}" == *$'\n'* ]]; then
        WORKSPACE="${go_env#*$'\n'}"
    fi
fi
if [[ "${TOOLCHAIN}" =~ ^go([0-9]+\.[0-9]+) ]]; then
    TOOLCHAIN_VERSION="${BASH_REMATCH[1]}"
    echo -e "${BLUE}[INFO]${NC} Selected Go toolchain: ${TOOLCHAIN}"
    if version_ge "${TOOLCHAIN_VERSION}" "1.24"; then
        echo -e "${GREEN}[NOTE]${NC} API availability: the toolchain provides os.OpenRoot and iter.Seq; check the project's minimum supported version."
    elif version_ge "${TOOLCHAIN_VERSION}" "1.23"; then
        echo -e "${GREEN}[NOTE]${NC} API availability: the toolchain provides iter.Seq; check the project's minimum supported version."
    fi
    if version_ge "${TOOLCHAIN_VERSION}" "1.27"; then
        echo -e "${GREEN}[NOTE]${NC} Runtime compatibility: Go 1.27+ uses unbuffered timer channels and collects unreferenced channel timers and tickers regardless of the go directive; asynctimerchan was removed."
    elif version_ge "${TOOLCHAIN_VERSION}" "1.23"; then
        echo -e "${YELLOW}[NOTE]${NC} Runtime compatibility: on Go 1.23–1.26, verify main-module/workspace defaults and effective GODEBUG. asynctimerchan=1 restores buffering and old retention; =0 selects synchronous, collectable timers."
    else
        echo -e "${YELLOW}[NOTE]${NC} Runtime compatibility: Go toolchains before 1.23 use buffered timer channels and retain unstopped timers until they fire and tickers until stopped."
    fi
else
    echo -e "${YELLOW}[NOTE]${NC} Effective toolchain unavailable; API and timer behavior could not be determined."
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

AUDIT_TMP="$(mktemp -d "${TMPDIR:-/tmp}/golang-review-diff.XXXXXX")"
trap 'rm -rf "${AUDIT_TMP}"' EXIT

if [[ "${MODE}" == "diff" ]]; then
    if ! base="$(git -C "${REPO_ROOT}" rev-parse --verify --quiet "${REF}^{commit}")"; then
        echo -e "${RED}[ERROR]${NC} Invalid or missing ref '${REF}'. No files were scanned." >&2
        exit 2
    fi
    if ! git -C "${REPO_ROOT}" diff --no-ext-diff --no-textconv --name-only -z "${base}" -- '*.go' 'go.mod' > "${AUDIT_TMP}/tracked" ||
       ! git -C "${REPO_ROOT}" ls-files -z --others --exclude-standard -- '*.go' 'go.mod' > "${AUDIT_TMP}/untracked"; then
        echo -e "${RED}[ERROR]${NC} Could not enumerate changed and untracked files." >&2
        exit 2
    fi
    while IFS= read -r -d '' f; do
        UNTRACKED+=("${f}")
        add_file "${f}"
    done < "${AUDIT_TMP}/untracked"
elif ! git -C "${REPO_ROOT}" ls-files -z -- '*.go' 'go.mod' > "${AUDIT_TMP}/tracked"; then
    echo -e "${RED}[ERROR]${NC} Could not enumerate tracked files." >&2
    exit 2
fi
while IFS= read -r -d '' f; do add_file "${f}"; done < "${AUDIT_TMP}/tracked"

IN_SCOPE=()
for f in "${FILES[@]}"; do
    if [[ -f "${REPO_ROOT}/${f}" && ! -L "${REPO_ROOT}/${f}" ]]; then
        IN_SCOPE+=("${f}")
    else
        SKIPPED+=("${f}")
    fi
done

echo ""
echo -e "${BLUE}[INFO]${NC} Files in scope: ${#IN_SCOPE[@]}"
for f in "${IN_SCOPE[@]}"; do echo "  - ${f}"; done
if [[ ${#SKIPPED[@]} -gt 0 ]]; then
    echo -e "${YELLOW}[INFO]${NC} Files skipped (deleted or non-regular): ${#SKIPPED[@]}"
    for f in "${SKIPPED[@]}"; do echo "  - ${f} (deleted or non-regular)"; done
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
GO_FILES=()
for f in "${IN_SCOPE[@]}"; do
    [[ "${f}" != *.go ]] || GO_FILES+=("${f}")
done
if (( ${#GO_FILES[@]} == 0 )); then
    echo -e "${YELLOW}[SKIPPED]${NC} gofmt: no Go source files in scope."
elif command -v gofmt >/dev/null 2>&1; then
    echo -e "${BLUE}[INFO]${NC} Running gofmt -d on ${#GO_FILES[@]} file(s)..."
    FORMAT_FAILURES=0
    for f in "${GO_FILES[@]}"; do
        status=0
        gofmt -d "${REPO_ROOT}/${f}" > "${AUDIT_TMP}/format.diff" 2> "${AUDIT_TMP}/format.err" || status=$?
        if [[ "${status}" -eq 0 && ! -s "${AUDIT_TMP}/format.diff" && ! -s "${AUDIT_TMP}/format.err" ]]; then
            echo -e "${GREEN}[PASSED]${NC} gofmt: ${f}"
            continue
        fi
        # gofmt versions differ on whether a formatting diff returns 0 or 1.
        if [[ "${status}" -le 1 && -s "${AUDIT_TMP}/format.diff" && ! -s "${AUDIT_TMP}/format.err" ]]; then
            echo -e "${RED}[FAILED]${NC} Formatting discrepancy: ${f}"
        else
            echo -e "${RED}[FAILED]${NC} gofmt failed for ${f} (exit ${status})"
        fi
        sed -n '1,20p' "${AUDIT_TMP}/format.err"
        sed -n '1,20p' "${AUDIT_TMP}/format.diff"
        FORMAT_FAILURES=$((FORMAT_FAILURES + 1))
        record_failure "${status}"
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
elif [[ "${WORKSPACE}" != "" && "${WORKSPACE}" != "off" && "${WORKSPACE}" != "unknown" ]]; then
    echo -e "${YELLOW}[SKIPPED]${NC} go vet: active Go workspace can write go.work.sum; vet was not run."
else
    cp "${REPO_ROOT}/go.mod" "${AUDIT_TMP}/audit.mod"
    if [[ -f "${REPO_ROOT}/go.sum" ]]; then
        cp "${REPO_ROOT}/go.sum" "${AUDIT_TMP}/audit.sum"
    fi
    echo -e "${BLUE}[INFO]${NC} Running go vet with temporary module metadata..."
    if out="$(cd "${REPO_ROOT}" && GOFLAGS=' ' GOWORK=off GOPROXY=off GONOPROXY=none go vet -modfile="${AUDIT_TMP}/audit.mod" ./... 2>&1)"; then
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
    if ! SCAN_CONTENT="$(git -C "${REPO_ROOT}" diff --no-ext-diff --no-textconv "${base}" -- '*.go')"; then
        echo -e "${RED}[ERROR]${NC} Could not read changes for the heuristic scan." >&2
        exit 2
    fi
    for f in "${UNTRACKED[@]}"; do
        [[ "${f}" == *.go && -f "${REPO_ROOT}/${f}" && ! -L "${REPO_ROOT}/${f}" ]] && SCAN_CONTENT+=$'\n'"$(sed 's/^/+/' "${REPO_ROOT}/${f}")"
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
