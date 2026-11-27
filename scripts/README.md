# Skill Scripts & Tooling

This directory contains the contract validator, its regression tests, and the read-only evidence harvester for the `golang-review` skill.

---

## 1. Skill Contract Validator (`validate_skill.sh`)

Validates the repository contract from any working directory. Use Bash 4.4+ and install the locked Node.js development dependencies with `pnpm install --frozen-lockfile`.

### What it checks

- Required files and references exist. Scripts and the commit hook have executable working-tree modes and executable Git index modes when run in a Git checkout.
- YAML frontmatter syntax, delimiters, required fields, and skill metadata types in [`SKILL.md`](../SKILL.md), reference files, and templates.
- Exactly one explicit routing row per reference in `SKILL.md`, with a non-empty activation condition.
- Rendered local Markdown links resolve relative to the document, with heading fragments checked for Markdown targets. Named `.md` references in backticks also resolve. Discovery includes tracked and non-ignored untracked Markdown.
- One finding contract: severity `P0|P1|P2|P3`, confidence `High|Medium|Low`, identifiers `GR-<CATEGORY>-<NNN>`, and the required finding fields across `SKILL.md` and both templates. The emitted-ID check scans contract files only; historical audit reports use `GR-AUDIT-NNN` and are not scanned.
- Canonical ownership of security checks via the `scope` frontmatter field.
- OWASP Top 10 2025, API Top 10 2023, LLM/agentic 2026 coverage, and required security topics.
- Version-aware gates use three axes: language semantics from the `go` directive, standard-library API availability from the toolchain, and runtime compatibility behavior from the toolchain plus `go.mod` settings. Timer/ticker rules are banded: Go < 1.23, Go 1.23–1.26 (where `asynctimerchan` exists), and Go 1.27+ (where it is removed). No unconditional `time.Tick` leak claim is allowed.
- `package.json` license matches `LICENSE`, no irrelevant entry points, and every advertised script is bound to its exact implementation via JSON parsing (`node` is required for this check).
- Markdown hygiene (trailing whitespace, tabs, balanced fences) across all discovered Markdown files.

### Usage and exit codes

```bash
./scripts/validate_skill.sh
```

`0` means no errors. `1` means at least one validation error. `2` means invalid invocation or an unsupported Bash version.

---

## 2. Regression Tests (`test_skill_contract.sh`)

Runs positive and negative cases against disposable copies in a temporary directory. The user's repository is never modified.

```bash
./scripts/test_skill_contract.sh
```

Covers validator success and failure, missing references, broken routing, broken links, finding-schema drift, invalid metadata, missing security and version guidance, untracked/tracked Markdown discovery, exact package-script binding, non-executable scripts, frontmatter delimiters, and harvester behavior (empty diff, changed files, untracked files, staged-only changes, full audit, invalid ref, gofmt/go vet failure propagation, unavailable tools).

---

## 3. Read-Only Evidence Harvester (`review_diff.sh`)

Collects evidence for a review with Bash 4.4+. The script uses a temporary copy of Go module metadata for vet and exits nonzero when a deterministic check fails.

### Modes

| Invocation | Mode | Scope |
| :--- | :--- | :--- |
| `./scripts/review_diff.sh` | diff | Changed and untracked `.go`/`go.mod` files vs `HEAD` |
| `./scripts/review_diff.sh origin/main` | diff | Changed and untracked `.go`/`go.mod` files vs a ref |
| `./scripts/review_diff.sh --all` | full audit | All tracked `.go`/`go.mod` files, no truncation |

Diff mode reports an empty diff explicitly and does **not** substitute a full audit. Full audit mode is opt-in only. The exact files in scope and any deleted files skipped are printed before checks run.

### Checks and statuses

- `gofmt -d` and `go vet` are probed with `command -v`. A missing tool is reported as `[UNAVAILABLE]`. With zero Go sources, gofmt is `[SKIPPED]`. With an active Go workspace, vet is `[SKIPPED]` because Go can update `go.work.sum`. Otherwise vet uses temporary module metadata, normal module/vendor defaults, and dependencies and toolchains already available locally. A package that needs unavailable dependencies can make vet fail.
- Executed checks are reported as `[PASSED]` or `[FAILED]` with the command's exit status.
- Regex pattern hits are labelled `[CANDIDATE]`. They are heuristic leads, **not** AST analysis and not proof of a defect. They never affect the exit status.
- Version notes distinguish per-file language semantics, API availability in the selected toolchain, and runtime compatibility. On Go 1.23–1.26 the notes ask the reviewer to verify effective compatibility settings.

### Exit codes

| Code | Meaning |
| :--- | :--- |
| `0` | No deterministic check failed (including an empty diff) |
| `1` | Formatting discrepancy, diagnostics with a zero tool exit, or a tool failure outside the propagatable range |
| `2` | Usage, unsupported Bash, or Git discovery error |
| `1–125` | Exit from the first failed deterministic tool, when available |

Exit codes can overlap. The labeled output identifies the failing check or discovery step.

---

## 4. Required File Modes and Git Index

The validator checks the working-tree executable bit for:

- `scripts/validate_skill.sh` — mode `0755`
- `scripts/review_diff.sh` — mode `0755`
- `scripts/test_skill_contract.sh` — mode `0755`
- `.husky/commit-msg` — mode `0755` (Git hook must be executable)

A normal commit records the mode in the Git index. Check it with `git ls-files --stage -- scripts/*.sh .husky/commit-msg`. In an archive without Git metadata the validator checks working-tree modes.

---

## 5. Go Tooling Safety Rules

1. **Read-only:** Never run `gofmt -w` on reviewed code; use `gofmt -d`.
2. **No unrequested changes:** Never run `go mod tidy` or `go get` on a target repository.
3. **Isolated tests:** If tests are authorized, use `go test -race -short ./...`. Skip tests for untrusted repositories unless the user approves, because tests execute repository code.
4. **No arbitrary scripts:** Inspect repository-provided scripts before executing them.

---

## 6. Version-Aware Rules

Use the selected toolchain for standard-library API availability, and the effective per-file language version for language rules. For runtime compatibility, check the actual toolchain, main module or workspace defaults, and GODEBUG overrides. Before Go 1.23, timer channels are buffered and unstopped timers and tickers can be retained. On Go 1.23–1.26, `asynctimerchan=1` restores buffering and old retention. Go 1.27+ removes the setting and uses synchronous, collectable channel timers regardless of the module directive. See the [skill version rules](../SKILL.md#version-aware-review-rules) and the [concurrency reference](../references/concurrency-and-context.md).
