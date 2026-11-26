# Phase 1D — Go 1.27 Compatibility Remediation Report

## 1. Findings and remediation

| Finding (Phase 1B) | Status | Evidence |
| :--- | :--- | :--- |
| GR-AUDIT-001 | RESOLVED | `time.Tick` guidance banded for Go < 1.23, 1.23–1.26, and 1.27+. |
| GR-AUDIT-002 | RESOLVED | Three-axis compatibility model retained and extended with the 1.27 runtime band. |
| GR-AUDIT-003 | RESOLVED | Untracked and newly created Markdown files are validated (38-case suite). |
| GR-AUDIT-004 | RESOLVED | Exact `node` JSON script bindings; swapped values fail. |
| GR-AUDIT-005 | RESOLVED | All 23 Markdown lint errors fixed; `pnpm run lint:md` passes. |
| GR-AUDIT-006 | PENDING USER ACTION | `.husky/commit-msg` worktree mode `0755`, index mode `100644`; staging forbidden. |
| GR-AUDIT-007 | PENDING USER ACTION | Three report/test files are untracked; staging forbidden. |
| GR-AUDIT-008 | RESOLVED | Regression suite grew from 20 to 38 cases, including four Go version boundaries. |

Phase 1D-specific corrections:

1. **Timer/ticker version bands.** `SKILL.md`, `references/concurrency-and-context.md`, Cursor rules, Copilot instructions, `scripts/review_diff.sh`, and `scripts/README.md` now distinguish:
   - Go < 1.23: buffered timer channels; unstopped `time.NewTimer`/`time.NewTicker`/`time.Tick` can retain resources.
   - Go 1.23–1.26: with `go 1.23.0+` modules, unreferenced timers/tickers are GC-eligible and channels are unbuffered; `GODEBUG=asynctimerchan=1` restores buffered channels only on toolchains 1.23–1.26.
   - Go 1.27+: `asynctimerchan` permanently removed; channels always unbuffered; `asynctimerchan=1` rejected by the `go` command and never recommended.

2. **Source of truth.** Official Go 1.26 release notes state `asynctimerchan` will be removed in the next major release and that Go 1.27 will always use unbuffered timer channels regardless of `GODEBUG` or `go.mod` language version. Official Go 1.27 release notes confirm permanent removal and state that the `go` command accepts a removed GODEBUG setting only at its final default value; `asynctimerchan=1` is an old value and fails.

3. **Validator.** Requires the 1.27 band (`Go 1.27+`, `removed in Go 1.27`, `always unbuffered`) in `SKILL.md` and the concurrency reference, and rejects any claim that `asynctimerchan=1` restores behavior on Go 1.27+.

4. **Harvester.** Emits distinct runtime notes for the 1.22, 1.23–1.26, and 1.27+ bands instead of a single "check asynctimerchan" note.

5. **Reports.** `PHASE1C_REMEDIATION_REPORT.md` now contains an explicit status table for the eight Phase 1B findings and updated test counts.

## 2. Files modified in Phase 1D

| File | Change |
| :--- | :--- |
| `SKILL.md` | Three-band timer/ticker rule; routing gate mentions Go 1.27 removal. |
| `references/concurrency-and-context.md` | Banded detection rule and false-positive checklist. |
| `.cursor/rules/golang-review.mdc` | Added Go 1.27 gate and toolchain-limited `asynctimerchan` note. |
| `.github/copilot-instructions.md` | Added Go 1.27 gate row and toolchain-limited `asynctimerchan` note. |
| `scripts/review_diff.sh` | Distinct runtime notes for Go < 1.23, 1.23–1.26, and 1.27+. |
| `scripts/validate_skill.sh` | Requires 1.27 band; rejects 1.27 `asynctimerchan=1` availability claims. |
| `scripts/test_skill_contract.sh` | Seven new cases; total 38. |
| `scripts/README.md` | Three-band timer documentation. |
| `PHASE1C_REMEDIATION_REPORT.md` | Finding status table and corrected test counts. |
| `PHASE1D_REMEDIATION_REPORT.md` | This report (new). |

## 3. Regression tests added

Validator negatives:

- `validator/asynctimerchan-go127-claim` — injects "On Go 1.27+ set GODEBUG=asynctimerchan=1 to restore..."; expects exit 1 and diagnostic.
- `validator/missing-go127-band` — removes `Go 1.27+` from `SKILL.md`; expects exit 1.
- `validator/missing-timer-band` — replaces `always unbuffered` in the concurrency reference; expects exit 1.

Harvester boundary positives:

- `harvester/go122-timer-band` — `go 1.22` module; expects the Go < 1.23 runtime note and no 1.23–1.26 `asynctimerchan` note.
- `harvester/go123-timer-band` — `go 1.23` module; expects the GC note and the 1.23–1.26 `asynctimerchan` note.
- `harvester/go126-timer-band` — `go 1.26` module; expects the same 1.23–1.26 notes.
- `harvester/go127-timer-band` — `go 1.27` module; expects the permanent-removal/rejection note and no 1.23–1.26 support note.

All new tests use temporary Git repositories with isolated `go.mod` values; the original repository is not modified by fixtures. Temporary files are removed by an EXIT trap.

## 4. Verification commands and actual results

| Command | Result | Detail |
| :--- | :--- | :--- |
| `./scripts/validate_skill.sh` | PASSED | Exit 0; 200 PASS, 0 FAIL, 0 WARN |
| `./scripts/test_skill_contract.sh` | PASSED | Exit 0; 38 passed, 0 failed |
| `pnpm test` | PASSED | Exit 0 |
| `pnpm run validate` | PASSED | Exit 0 |
| `pnpm run lint:md` | PASSED | Exit 0; zero Markdown errors |
| `bash -n scripts/*.sh` | PASSED | Exit 0 for all three scripts |
| ShellCheck | NOT AVAILABLE | Not installed locally; CI step remains mandatory |
| Package JSON validation (`node`) | PASSED | License MIT, exact `test`/`validate` bindings |
| CI YAML parse (`python3` + PyYAML) | PASSED | `jobs.validate.steps` = 9; workflow not executed locally |
| `git diff --check` | PASSED | Exit 0 |
| Go 1.26 / 1.27 release-note verification | PASSED | Official `go.dev/doc/go1.26`, `go.dev/doc/go1.27`, `pkg.go.dev/time` read |

NOT APPLICABLE: executing Go 1.27 runtime behavior locally (local toolchain is `go1.26.4`); Phase 2 AST work.

## 5. Git state

- Staged files: **0** (`git diff --cached --name-only` empty).
- Untracked files: `scripts/test_skill_contract.sh`, `PHASE1_REMEDIATION_REPORT.md`, `PHASE1C_REMEDIATION_REPORT.md`, `PHASE1D_REMEDIATION_REPORT.md`.
- Modified-but-unstaged files: 18 tracked files listed by `git status --short`.
- No commit, push, reset, stash, or discard was performed.

## 6. Working-tree versus Git-index permission status

| File | Working tree | Git index | Commit-ready |
| :--- | :--- | :--- | :--- |
| `scripts/validate_skill.sh` | `0755` | `100755` | Yes |
| `scripts/review_diff.sh` | `0755` | `100755` | Yes |
| `scripts/test_skill_contract.sh` | `0755` | Not in index | No — add file |
| `.husky/commit-msg` | `0755` | `100644` | No — stage mode change |

## 7. Residual risks

- Local Go toolchain is `go1.26.4`; Go 1.27 runtime behavior was verified from official documentation, not executed.
- ShellCheck could not be run locally; CI may surface issues not visible here.
- CI workflow was parsed but not executed; GitHub Actions availability of `shellcheck` on the runner is assumed from the standard `ubuntu-latest` image.
- Dev dependencies are installed from semver ranges because `pnpm-lock.yaml` remains gitignored.
- Four files remain untracked and the husky mode change remains unstaged; these require user action before commit.

## 8. Final gate

**READY_FOR_FINAL_AUDIT.**

Reason: all eight Phase 1B findings have an accurate status, all locally executable mandatory checks pass (validator 0, 38/38 tests, package scripts 0, markdown lint 0, Bash syntax 0, package JSON valid, `git diff --check` 0, CI YAML parses), and Go 1.27 timer guidance is consistent across every documentation and script surface. The two PENDING USER ACTION items are Git staging state that this task explicitly forbids changing, not code defects. Awaiting independent review; Phase 2 has not started.
