#!/usr/bin/env bash
# ==============================================================================
# test_skill_contract.sh
# Regression tests for validate_skill.sh and review_diff.sh.
#
# Every case runs against disposable copies in a temporary directory. The
# repository containing this script is only read, never modified.
# ==============================================================================

set -euo pipefail

if (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4) )); then
    echo "test_skill_contract.sh requires Bash 4.4 or newer." >&2
    exit 2
fi
export GIT_OPTIONAL_LOCKS=0
export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=/dev/null
export GIT_CONFIG_KEY_1=commit.gpgsign GIT_CONFIG_VALUE_1=false

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
HARVESTER="${SKILL_ROOT}/scripts/review_diff.sh"
TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/golang-review-contract.XXXXXX")"
trap 'rm -rf "${TMP_ROOT}"' EXIT

BASELINE_STATUS="$(git -C "${SKILL_ROOT}" status --porcelain 2>/dev/null || true)"

PASSES=0
FAILURES=0
CASE_DIR=""

record_pass() { echo "[TEST PASS] $1"; PASSES=$((PASSES + 1)); }
record_fail() {
    echo "[TEST FAIL] $1${2:+ — $2}"
    FAILURES=$((FAILURES + 1))
}

clean_output() {
    sed $'s/\x1B\[[0-9;]*m//g' "$1" > "$2"
}

copy_repo() {
    local dest="$1"
    mkdir -p "${dest}"
    (cd "${SKILL_ROOT}" && tar -cf - --exclude='./.git' --exclude='./node_modules' --exclude='./.pnpm-store' --exclude='./.zvec-grep' --exclude='./docs/tasks' .) |
        tar -xf - -C "${dest}"
    ln -s "${SKILL_ROOT}/node_modules" "${dest}/node_modules"
}

new_case() {
    CASE_DIR="${TMP_ROOT}/$1"
    copy_repo "${CASE_DIR}"
}

expect_validator() {
    local name="$1" expect="$2" pattern="${3:-}"
    local safe="${name//\//_}"
    local out="${TMP_ROOT}/${safe}.out" clean="${TMP_ROOT}/${safe}.clean" status reason=""
    if (cd "${TMP_ROOT}" && bash "${CASE_DIR}/scripts/validate_skill.sh") >"${out}" 2>&1; then
        status=0
    else
        status=$?
    fi
    clean_output "${out}" "${clean}"
    [[ "${status}" -eq "${expect}" ]] || reason="expected exit ${expect}, got ${status}"
    if [[ -n "${pattern}" ]] && ! grep -qiE "${pattern}" "${clean}"; then
        reason="${reason:+$reason; }missing message: ${pattern}"
    fi
    if [[ -z "${reason}" ]]; then record_pass "${name}"; else record_fail "${name}" "${reason}"; fi
}

new_git_case() {
    new_case "$1"
    (
        cd "${CASE_DIR}"
        git init -q -b main
        git config user.email test@example.invalid
        git config user.name "Contract Test"
        git add -A
        git commit -qm init
    )
}

expect_validator_multi() {
    local name="$1" expect="$2"
    shift 2
    local safe="${name//\//_}"
    local out="${TMP_ROOT}/${safe}.out" clean="${TMP_ROOT}/${safe}.clean" status reason=""
    if (cd "${TMP_ROOT}" && bash "${CASE_DIR}/scripts/validate_skill.sh") >"${out}" 2>&1; then
        status=0
    else
        status=$?
    fi
    clean_output "${out}" "${clean}"
    [[ "${status}" -eq "${expect}" ]] || reason="expected exit ${expect}, got ${status}"
    local pattern
    for pattern in "$@"; do
        if ! grep -qiE "${pattern}" "${clean}"; then
            reason="${reason:+$reason; }missing message: ${pattern}"
        fi
    done
    if [[ -z "${reason}" ]]; then record_pass "${name}"; else record_fail "${name}" "${reason}"; fi
}

new_git_repo() {
    local dir="${TMP_ROOT}/$1"
    mkdir -p "${dir}"
    (
        cd "${dir}"
        git init -q -b main
        git config user.email test@example.invalid
        git config user.name "Contract Test"
        printf 'module example.com/fixture\n\ngo 1.22\n' > go.mod
        printf 'package main\n\nfunc main() {}\n' > main.go
        git add go.mod main.go
        git commit -qm init
    )
    echo "${dir}"
}

expect_harvester() {
    local name="$1" dir="$2" expect="$3" pattern="${4:-}" absent="${5:-}"
    shift 5
    local safe="${name//\//_}"
    local out="${TMP_ROOT}/${safe}.out" clean="${TMP_ROOT}/${safe}.clean" status reason=""
    if (cd "${dir}" && bash "${HARVESTER}" "$@") >"${out}" 2>&1; then
        status=0
    else
        status=$?
    fi
    clean_output "${out}" "${clean}"
    [[ "${status}" -eq "${expect}" ]] || reason="expected exit ${expect}, got ${status}"
    if [[ -n "${pattern}" ]] && ! grep -qE -- "${pattern}" "${clean}"; then
        reason="${reason:+$reason; }missing output: ${pattern}"
    fi
    if [[ -n "${absent}" ]] && grep -qE -- "${absent}" "${clean}"; then
        reason="${reason:+$reason; }unexpected output: ${absent}"
    fi
    if [[ -z "${reason}" ]]; then record_pass "${name}"; else record_fail "${name}" "${reason}"; fi
}

echo "=========================================================="
echo "  golang-review contract regression tests"
echo "  Temporary root: ${TMP_ROOT}"
echo "=========================================================="

# --- Validator: positive case, run from an unrelated working directory --------
new_case baseline
expect_validator "validator/canonical-repository" 0 'VALIDATION SUCCEEDED'

# --- Validator: negative cases ------------------------------------------------
new_case missing_reference
rm "${CASE_DIR}/references/testing-and-quality.md"
expect_validator "validator/missing-reference" 1 'Missing required reference.*testing-and-quality'

new_case broken_routing
awk '!/references\/testing-and-quality\.md\)/' "${CASE_DIR}/SKILL.md" > "${CASE_DIR}/SKILL.md.tmp"
mv "${CASE_DIR}/SKILL.md.tmp" "${CASE_DIR}/SKILL.md"
expect_validator "validator/broken-routing" 1 'exactly one routing link.*testing-and-quality'

new_case broken_link
awk '{gsub(/performance-and-resource-management\.md/, "performance.md"); print}' \
    "${CASE_DIR}/references/owasp-security.md" > "${CASE_DIR}/references/owasp-security.md.tmp"
mv "${CASE_DIR}/references/owasp-security.md.tmp" "${CASE_DIR}/references/owasp-security.md"
expect_validator "validator/broken-internal-reference" 1 'Unresolved document reference.*performance\.md'

new_case finding_drift
awk '{gsub(/\] \[ High \]/, "] [ High confidence ]"); print}' \
    "${CASE_DIR}/templates/finding-examples.md" > "${CASE_DIR}/templates/finding-examples.md.tmp"
mv "${CASE_DIR}/templates/finding-examples.md.tmp" "${CASE_DIR}/templates/finding-examples.md"
expect_validator "validator/finding-schema-consistency" 1 'Legacy confidence spelling'

new_case metadata
awk '{gsub(/"license": "MIT"/, "\"license\": \"ISC\""); print}' \
    "${CASE_DIR}/package.json" > "${CASE_DIR}/package.json.tmp"
mv "${CASE_DIR}/package.json.tmp" "${CASE_DIR}/package.json"
expect_validator "validator/invalid-metadata" 1 'license does not match LICENSE'

new_case security_coverage
awk '/^## A05:2025/{skip=1} /^## A06:2025/{skip=0} !skip{print}' \
    "${CASE_DIR}/references/owasp-security.md" > "${CASE_DIR}/references/owasp-security.md.tmp"
mv "${CASE_DIR}/references/owasp-security.md.tmp" "${CASE_DIR}/references/owasp-security.md"
expect_validator "validator/missing-security-guidance" 1 'Missing OWASP Top 10 2025 category: A05:2025'

new_case version_guidance
printf '\ntime.Tick remains problematic on every version\n' >> "${CASE_DIR}/SKILL.md"
expect_validator "validator/version-dependent-guidance" 1 'Unconditional time.Tick leak claim'

new_case version_axes
awk '!/\*\*Runtime compatibility behavior\*\*/' "${CASE_DIR}/SKILL.md" > "${CASE_DIR}/SKILL.md.tmp"
mv "${CASE_DIR}/SKILL.md.tmp" "${CASE_DIR}/SKILL.md"
expect_validator "validator/version-axis-model" 1 'missing version-sensitive rule: .*Runtime compatibility behavior'

new_case asynctimerchan_127_claim
printf '\nOn Go 1.27+ set GODEBUG=asynctimerchan=1 to restore buffered timer channels.\n' >> "${CASE_DIR}/SKILL.md"
expect_validator "validator/asynctimerchan-go127-claim" 1 'asynctimerchan=1 is usable on Go 1.27'

new_case missing_127_band
awk '!/Go 1\.27\+/' "${CASE_DIR}/SKILL.md" > "${CASE_DIR}/SKILL.md.tmp"
mv "${CASE_DIR}/SKILL.md.tmp" "${CASE_DIR}/SKILL.md"
expect_validator "validator/missing-go127-band" 1 'missing version-sensitive rule: Go 1\.27\+'

new_case missing_timer_band
awk '{gsub(/always unbuffered/, "buffered"); print}' \
    "${CASE_DIR}/references/concurrency-and-context.md" > "${CASE_DIR}/references/concurrency-and-context.md.tmp"
mv "${CASE_DIR}/references/concurrency-and-context.md.tmp" "${CASE_DIR}/references/concurrency-and-context.md"
expect_validator "validator/missing-timer-band" 1 'Concurrency reference missing timer gate: always unbuffered'

new_case frontmatter
awk 'NR > 1 && /^description:/{next} {print}' "${CASE_DIR}/SKILL.md" > "${CASE_DIR}/SKILL.md.tmp"
mv "${CASE_DIR}/SKILL.md.tmp" "${CASE_DIR}/SKILL.md"
expect_validator "validator/invalid-frontmatter" 1 "description must start with"

# --- Validator: Markdown discovery, package binding, permissions ---------------
new_git_case untracked_broken_md
printf '# New\n\n[broken](does-not-exist.md)\n' > "${CASE_DIR}/NEW_UNTRACKED.md"
expect_validator "validator/untracked-markdown-broken-link" 1 \
    'NEW_UNTRACKED\.md: Broken Markdown link: does-not-exist\.md'

new_git_case untracked_valid_md
printf '# New\n\n[ok](SKILL.md)\n' > "${CASE_DIR}/NEW_VALID.md"
expect_validator "validator/untracked-markdown-valid-link" 0 'VALIDATION SUCCEEDED'

new_git_case tracked_and_untracked_md
printf '# Tracked\n\n[bad](missing-tracked.md)\n' > "${CASE_DIR}/TRACKED_BAD.md"
git -C "${CASE_DIR}" add TRACKED_BAD.md
git -C "${CASE_DIR}" commit -qm 'add tracked bad doc'
printf '# Untracked\n\n[bad](missing-untracked.md)\n' > "${CASE_DIR}/UNTRACKED_BAD.md"
expect_validator_multi "validator/tracked-and-untracked-discovery" 1 \
    'TRACKED_BAD\.md: Broken Markdown link: missing-tracked\.md' \
    'UNTRACKED_BAD\.md: Broken Markdown link: missing-untracked\.md'

new_case swapped_scripts
awk '{ if ($0 ~ /"test":/) print "    \"test\": \"bash scripts/validate_skill.sh\","; else if ($0 ~ /"validate":/) print "    \"validate\": \"bash scripts/test_skill_contract.sh\","; else print }' \
    "${CASE_DIR}/package.json" > "${CASE_DIR}/package.json.tmp"
mv "${CASE_DIR}/package.json.tmp" "${CASE_DIR}/package.json"
expect_validator "validator/swapped-package-scripts" 1 'MISMATCH test'

new_case missing_script_impl
awk '{ if ($0 ~ /"test":/) print "    \"test\": \"echo ok\","; else print }' \
    "${CASE_DIR}/package.json" > "${CASE_DIR}/package.json.tmp"
mv "${CASE_DIR}/package.json.tmp" "${CASE_DIR}/package.json"
expect_validator "validator/missing-script-implementation" 1 'MISMATCH test'

new_case non_executable_script
chmod 644 "${CASE_DIR}/scripts/review_diff.sh"
expect_validator "validator/non-executable-script" 1 'Script is not executable: scripts/review_diff.sh'

new_case missing_fence_delimiter
awk 'NR > 1 && $0 == "---" && !done {done=1; next} {print}' \
    "${CASE_DIR}/SKILL.md" > "${CASE_DIR}/SKILL.md.tmp"
mv "${CASE_DIR}/SKILL.md.tmp" "${CASE_DIR}/SKILL.md"
expect_validator "validator/missing-frontmatter-delimiter" 1 'Frontmatter delimiters invalid: SKILL.md'

new_case malformed_yaml
awk '/^metadata:/ {print "metadata: ["; next} {print}' "${CASE_DIR}/SKILL.md" > "${CASE_DIR}/SKILL.md.tmp"
mv "${CASE_DIR}/SKILL.md.tmp" "${CASE_DIR}/SKILL.md"
expect_validator "validator/malformed-yaml" 1 'Invalid YAML frontmatter'

new_case invalid_metadata_type
awk '/^  triggers:/ {print "  triggers: [review]"; next} {print}' "${CASE_DIR}/SKILL.md" > "${CASE_DIR}/SKILL.md.tmp"
mv "${CASE_DIR}/SKILL.md.tmp" "${CASE_DIR}/SKILL.md"
expect_validator "validator/metadata-string-values" 1 'Skill metadata must map keys to strings'

new_git_case rendered_links
printf '# Links\n\n[missing](SKILL.md)\n\n[bad anchor](../SKILL.md#no-such-heading)\n' > "${CASE_DIR}/references/LINKS.md"
expect_validator_multi "validator/rendered-paths-and-fragments" 1 \
    'Broken Markdown link: SKILL.md' 'Broken Markdown link fragment: ../SKILL.md#no-such-heading'

new_case nested_license
node -e '
const fs = require("node:fs");
const filename = process.argv[1];
const pkg = JSON.parse(fs.readFileSync(filename));
pkg.license = "ISC";
pkg.other = { license: "MIT" };
fs.writeFileSync(filename, JSON.stringify(pkg));
' "${CASE_DIR}/package.json"
expect_validator "validator/license-top-level" 1 'license does not match LICENSE'

new_case copilot_schema
awk '{gsub(/\[ P1 \] \[ High \]/, "[ P9 ] [ High ]"); print}' \
    "${CASE_DIR}/.github/copilot-instructions.md" > "${CASE_DIR}/copilot.tmp"
mv "${CASE_DIR}/copilot.tmp" "${CASE_DIR}/.github/copilot-instructions.md"
expect_validator "validator/copilot-finding-header" 1 'Invalid finding header.*copilot-instructions.md'

new_git_case staged_hook_mode
git -C "${CASE_DIR}" update-index --chmod=-x .husky/commit-msg
expect_validator "validator/rejects-non-executable-index-mode" 1 'Git index mode must be 100755: .husky/commit-msg'
chmod -x "${CASE_DIR}/.husky/commit-msg"
expect_validator_multi "validator/rejects-non-executable-hook" 1 \
    'Script is not executable: .husky/commit-msg' 'Git index mode must be 100755: .husky/commit-msg'

# --- Harvester: diff mode ------------------------------------------------------
EMPTY_REPO="$(new_git_repo empty_diff)"
expect_harvester "harvester/empty-diff" "${EMPTY_REPO}" 0 \
    'Empty diff|Files scanned: 0' 'Mode: FULL AUDIT'

CHANGED_REPO="$(new_git_repo changed_files)"
printf 'package main\n\nfunc main() {\n\tch := make(chan int)\n\t_ = ch\n}\n' > "${CHANGED_REPO}/main.go"
expect_harvester "harvester/changed-files" "${CHANGED_REPO}" 0 \
    'Files in scope: 1' 'Mode: FULL AUDIT'
if grep -q '  - main.go' "${TMP_ROOT}/harvester_changed-files.clean" &&
   grep -q '\[CANDIDATE\] \[GR-CONC\]' "${TMP_ROOT}/harvester_changed-files.clean"; then
    record_pass "harvester/exact-file-reporting"
else
    record_fail "harvester/exact-file-reporting" "main.go not listed in scope"
fi

UNTRACKED_REPO="$(new_git_repo untracked_file)"
printf 'package main\n\nvar extra = 1\n' > "${UNTRACKED_REPO}/extra.go"
expect_harvester "harvester/untracked-file" "${UNTRACKED_REPO}" 0 \
    '  - extra.go' 'Empty diff'

FULL_REPO="$(new_git_repo full_audit)"
for i in $(seq 1 35); do
    n="$(printf '%02d' "${i}")"
    printf 'package main\n\nvar gen%s = %s\n' "${n}" "${i}" > "${FULL_REPO}/gen_${n}.go"
done
(
    cd "${FULL_REPO}"
    git add .
    git commit -qm "add generated files"
)
expect_harvester "harvester/full-audit-no-truncation" "${FULL_REPO}" 0 \
    'Files in scope: 37' 'Empty diff' --all
if grep -q '  - gen_35.go' "${TMP_ROOT}/harvester_full-audit-no-truncation.clean"; then
    record_pass "harvester/full-audit-last-file"
else
    record_fail "harvester/full-audit-last-file" "gen_35.go not listed"
fi
expect_harvester "harvester/full-audit-rejects-ref" "${FULL_REPO}" 2 \
    '--all cannot be combined with a ref argument' '' --all HEAD

expect_harvester "harvester/invalid-ref" "${EMPTY_REPO}" 2 \
    'Invalid or missing ref' '' does-not-exist

expect_harvester "harvester/invalid-option" "${EMPTY_REPO}" 2 'Unknown option' '' --bogus

UNUSUAL_REPO="$(new_git_repo unusual_paths)"
printf 'package main\n\nvar Unicode = 1\n' > "${UNUSUAL_REPO}/δ.go"
printf 'package main\n\nvar LineBreak = 1\n' > "${UNUSUAL_REPO}/"$'line\nbreak.go'
expect_harvester "harvester/untracked-unusual-paths" "${UNUSUAL_REPO}" 0 'Files scanned: 2' 'Empty diff'
git -C "${UNUSUAL_REPO}" add -- '*.go'
git -C "${UNUSUAL_REPO}" commit -qm 'track unusual paths'
printf '\n// changed\n' >> "${UNUSUAL_REPO}/δ.go"
printf '\n// changed\n' >> "${UNUSUAL_REPO}/"$'line\nbreak.go'
expect_harvester "harvester/tracked-unusual-paths" "${UNUSUAL_REPO}" 0 'Files scanned: 2' 'Empty diff'

NO_GO_REPO="${TMP_ROOT}/empty-full"
mkdir "${NO_GO_REPO}"
git -C "${NO_GO_REPO}" init -qb main
expect_harvester "harvester/full-no-go-files" "${NO_GO_REPO}" 0 \
    '\[SKIPPED\] gofmt: no Go source files' '\[PASSED\]' --all
printf 'module example.com/onlymod\n\ngo 1.22\n' > "${NO_GO_REPO}/go.mod"
git -C "${NO_GO_REPO}" -c user.name="Contract Test" -c user.email=test@example.invalid commit -qm empty --allow-empty
expect_harvester "harvester/untracked-module" "${NO_GO_REPO}" 1 '  - go.mod' 'Empty diff'

GIT_SHIM="${TMP_ROOT}/git-shim"
mkdir "${GIT_SHIM}"
cat > "${GIT_SHIM}/git" <<'GIT_SHIM_SCRIPT'
#!/usr/bin/env bash
if [[ "$3" == diff ]]; then
    exit 7
fi
exec "${FIXTURE_GIT}" "$@"
GIT_SHIM_SCRIPT
chmod +x "${GIT_SHIM}/git"
FIXTURE_GIT="$(command -v git)" PATH="${GIT_SHIM}:${PATH}" \
    expect_harvester "harvester/discovery-failure" "${EMPTY_REPO}" 2 'Could not enumerate' 'Empty diff'

# --- Harvester: tool status and exit propagation -------------------------------
FAIL_REPO="$(new_git_repo command_failure)"
printf 'package main\n\n// deliberate change\nfunc main() {}\n' > "${FAIL_REPO}/main.go"
FAKE_BIN="${TMP_ROOT}/fake-bin"
mkdir -p "${FAKE_BIN}"
printf '#!/usr/bin/env bash\necho "simulated gofmt failure" >&2\nexit 3\n' > "${FAKE_BIN}/gofmt"
chmod +x "${FAKE_BIN}/gofmt"
if (cd "${FAIL_REPO}" && PATH="${FAKE_BIN}:${PATH}" bash "${HARVESTER}" HEAD) \
        > "${TMP_ROOT}/command_failure.out" 2>&1; then status=0; else status=$?; fi
clean_output "${TMP_ROOT}/command_failure.out" "${TMP_ROOT}/command_failure.clean"
if [[ "${status}" -eq 3 ]] && grep -q 'simulated gofmt failure' "${TMP_ROOT}/command_failure.clean" \
        && grep -q '\[FAILED\]' "${TMP_ROOT}/command_failure.clean"; then
    record_pass "harvester/command-failure-propagation"
else
    record_fail "harvester/command-failure-propagation" "expected non-zero exit with FAILED status"
fi

PARSE_REPO="$(new_git_repo gofmt_parse_error)"
printf 'package main\n\nfunc main( {\n' > "${PARSE_REPO}/main.go"
if (cd "${PARSE_REPO}" && bash "${HARVESTER}" HEAD) \
        > "${TMP_ROOT}/gofmt_parse.out" 2>&1; then status=0; else status=$?; fi
clean_output "${TMP_ROOT}/gofmt_parse.out" "${TMP_ROOT}/gofmt_parse.clean"
if [[ "${status}" -ne 0 ]] && grep -q 'gofmt failed for' "${TMP_ROOT}/gofmt_parse.clean" \
        && grep -q '\[FAILED\]' "${TMP_ROOT}/gofmt_parse.clean"; then
    record_pass "harvester/gofmt-failure-propagation"
else
    record_fail "harvester/gofmt-failure-propagation" "expected non-zero exit with parse FAILED status"
fi

VET_BIN="${TMP_ROOT}/vet-bin"
mkdir -p "${VET_BIN}"
printf '#!/usr/bin/env bash\necho "fake vet failure" >&2\nexit 5\n' > "${VET_BIN}/go"
chmod +x "${VET_BIN}/go"
if (cd "${FAIL_REPO}" && PATH="${VET_BIN}:${PATH}" bash "${HARVESTER}" HEAD) \
        > "${TMP_ROOT}/vet_failure.out" 2>&1; then status=0; else status=$?; fi
clean_output "${TMP_ROOT}/vet_failure.out" "${TMP_ROOT}/vet_failure.clean"
if [[ "${status}" -eq 5 ]] && grep -q 'fake vet failure' "${TMP_ROOT}/vet_failure.clean" \
        && grep -q '\[FAILED\] go vet' "${TMP_ROOT}/vet_failure.clean"; then
    record_pass "harvester/go-vet-failure-propagation"
else
    record_fail "harvester/go-vet-failure-propagation" "expected exit 5 with FAILED go vet status"
fi

STAGED_REPO="$(new_git_repo staged_only)"
printf 'package main\n\n// staged change\nfunc main() {}\n' > "${STAGED_REPO}/main.go"
git -C "${STAGED_REPO}" add main.go
expect_harvester "harvester/staged-only-changes" "${STAGED_REPO}" 0 \
    '  - main.go' 'Empty diff'

LARGE_REPO="$(new_git_repo large_formatter_output)"
{
    printf 'package main\n'
    awk 'BEGIN { for (i=0; i<20000; i++) printf "var x%d=  %d\n", i, i }'
} > "${LARGE_REPO}/main.go"
PATH="${VET_BIN}:${PATH}" expect_harvester "harvester/large-formatter-output" "${LARGE_REPO}" 1 \
    'Evidence harvest complete' ''
if grep -q 'Formatting discrepancy' "${TMP_ROOT}/harvester_large-formatter-output.clean" &&
   grep -q '\[FAILED\] go vet exited 5' "${TMP_ROOT}/harvester_large-formatter-output.clean"; then
    record_pass "harvester/large-formatter-keeps-vet"
else
    record_fail "harvester/large-formatter-keeps-vet" "gofmt failure or vet invocation missing"
fi

PATH="${FAKE_BIN}:${VET_BIN}:${PATH}" \
    expect_harvester "harvester/first-tool-failure-wins" "${FAIL_REPO}" 3 'go vet exited 5' ''

MODULE_REPO="$(new_git_repo vet_read_only)"
mkdir "${MODULE_REPO}/local"
printf 'module example.com/local\n\ngo 1.22\n' > "${MODULE_REPO}/local/go.mod"
printf 'package local\n' > "${MODULE_REPO}/local/local.go"
printf '\nreplace example.com/local => ./local\n' >> "${MODULE_REPO}/go.mod"
printf 'package main\n\nimport _ "example.com/local"\n\nfunc main() {}\n' > "${MODULE_REPO}/main.go"
cp "${MODULE_REPO}/go.mod" "${TMP_ROOT}/original.mod"
GOFLAGS=-mod=mod expect_harvester "harvester/does-not-inherit-mutable-module-mode" "${MODULE_REPO}" 1 \
    '\[FAILED\] go vet' ''
if cmp -s "${TMP_ROOT}/original.mod" "${MODULE_REPO}/go.mod" && [[ ! -e "${MODULE_REPO}/go.sum" ]]; then
    record_pass "harvester/vet-preserves-module-metadata"
else
    record_fail "harvester/vet-preserves-module-metadata" "module metadata changed"
fi

# --- Harvester: effective toolchain and module directive can differ -----------
TIMER_BIN="${TMP_ROOT}/timer-bin"
mkdir -p "${TIMER_BIN}"
cat > "${TIMER_BIN}/go" <<'GO_SHIM'
#!/usr/bin/env bash
if [[ "$1" == env ]]; then
    printf '%s\n%s\n' "${FIXTURE_GO_VERSION}" "${FIXTURE_GO_WORKSPACE:-}"
fi
GO_SHIM
chmod +x "${TIMER_BIN}/go"

REPO_122="$(new_git_repo timer_122)"
PATH="${TIMER_BIN}:${PATH}" FIXTURE_GO_VERSION=go1.22.12 \
    expect_harvester "harvester/go122-timer-band" "${REPO_122}" 0 \
        'before 1.23 use buffered timer channels' 'restores buffering'

for version in 1.23.0 1.26.4; do
    PATH="${TIMER_BIN}:${PATH}" FIXTURE_GO_VERSION="go${version}" \
        expect_harvester "harvester/go${version}-timer-band" "${REPO_122}" 0 \
            'asynctimerchan=1 restores buffering and old retention' 'asynctimerchan was removed'
done
PATH="${TIMER_BIN}:${PATH}" FIXTURE_GO_VERSION=go1.27.4 \
    expect_harvester "harvester/go127-with-old-directive" "${REPO_122}" 0 \
        'Go 1.27\+ uses unbuffered timer channels.*regardless of the go directive' 'restores buffering'

printf '\n// changed\n' >> "${REPO_122}/main.go"
PATH="${TIMER_BIN}:${PATH}" FIXTURE_GO_VERSION=go1.27.4 FIXTURE_GO_WORKSPACE="${REPO_122}/go.work" \
    expect_harvester "harvester/active-workspace-skips-vet" "${REPO_122}" 0 \
        '\[SKIPPED\] go vet: active Go workspace' '\[PASSED\] go vet'

NO_MOD_REPO="${TMP_ROOT}/no_mod_repo"
mkdir -p "${NO_MOD_REPO}"
(
    cd "${NO_MOD_REPO}"
    git init -q -b main
    git config user.email test@example.invalid
    git config user.name "Contract Test"
    printf 'package main\n\nfunc main() {}\n' > main.go
    git add main.go
    git commit -qm init
)
printf 'package main\n\n// changed\nfunc main() {}\n' > "${NO_MOD_REPO}/main.go"
expect_harvester "harvester/unavailable-vs-failed" "${NO_MOD_REPO}" 0 \
    '\[UNAVAILABLE\] go vet: no go.mod' '\[FAILED\] go vet'

SHIM="${TMP_ROOT}/shim"
mkdir -p "${SHIM}"
for tool in git sed grep awk head dirname cat mktemp rm; do
    resolved="$(command -v "${tool}" || true)"
    [[ -n "${resolved}" ]] && ln -s "${resolved}" "${SHIM}/${tool}"
done
BASH_BIN="$(command -v bash)"
if (cd "${FAIL_REPO}" && env -i PATH="${SHIM}" HOME="${HOME}" "${BASH_BIN}" "${HARVESTER}" HEAD) \
        > "${TMP_ROOT}/unavailable_tools.out" 2>&1; then status=0; else status=$?; fi
clean_output "${TMP_ROOT}/unavailable_tools.out" "${TMP_ROOT}/unavailable_tools.clean"
if [[ "${status}" -eq 0 ]] && grep -q '\[UNAVAILABLE\] gofmt' "${TMP_ROOT}/unavailable_tools.clean" \
        && grep -q '\[UNAVAILABLE\] go vet' "${TMP_ROOT}/unavailable_tools.clean" \
        && ! grep -q '\[PASSED\]' "${TMP_ROOT}/unavailable_tools.clean"; then
    record_pass "harvester/unavailable-tools-distinct"
else
    record_fail "harvester/unavailable-tools-distinct" "expected UNAVAILABLE statuses and exit 0"
fi

# --- Repository must remain untouched -----------------------------------------
FINAL_STATUS="$(git -C "${SKILL_ROOT}" status --porcelain 2>/dev/null || true)"
if [[ "${FINAL_STATUS}" == "${BASELINE_STATUS}" ]]; then
    record_pass "tests/do-not-modify-working-repository"
else
    record_fail "tests/do-not-modify-working-repository" "git status changed during tests"
fi

echo "=========================================================="
echo "TESTS PASSED: ${PASSES}   TESTS FAILED: ${FAILURES}"
if [[ "${FAILURES}" -eq 0 ]]; then
    echo "ALL TESTS PASSED"
    exit 0
fi
echo "TEST SUITE FAILED"
exit 1
