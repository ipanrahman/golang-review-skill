# golang-review-skill

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Go Versions](https://img.shields.io/badge/Go-version--aware-00ADD8.svg?logo=go)](https://go.dev)
[![Effective Go](https://img.shields.io/badge/Standard-Effective_Go-blue.svg)](https://go.dev/doc/effective_go)
[![Agent Skill Spec](https://img.shields.io/badge/Spec-Agent_Skills-green.svg)](https://agentskills.io)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)](CONTRIBUTING.md)

> **Systematic, evidence-based code review agent skill for Go repositories, Pull Requests, and AI vibe-coding.**

`golang-review` is a production-grade AI Agent Skill designed to catch silent runtime bugs, concurrency deadlocks, memory/resource leaks, and security vulnerabilities in Go code. It strictly adheres to [Effective Go](https://go.dev/doc/effective_go) and [Go Code Review Comments](https://go.dev/wiki/CodeReviewComments).

---

## ⚡ Why `golang-review`?

When building Go applications—especially when **vibe coding** with AI assistants—models frequently generate code that compiles but harbors subtle runtime disasters:

- **The "Typed Nil" Trap:** Returning a typed nil pointer as an `error` interface (`err != nil` always evaluates to `true`).
- **Goroutine Leaks:** Writing to unbuffered channels during timeout or early return.
- **Nil Dereference on Defer:** Calling `defer resp.Body.Close()` before checking `if err != nil`.
- **False-Positive Loop Races:** Old linters/models flagging loop variable captures in Go `>= 1.22` where loop variables have per-iteration scope.
- **Descriptor Exhaustion:** Placing raw `defer file.Close()` inside unbounded loops.

`golang-review` equips your AI coding agent with the exact heuristics to catch these defects while preventing frivolous, pedantic style arguments.

---

## 🚀 Key Capabilities

- **Evidence-Based Scoring:** Every finding requires exact file lines, concrete runtime trigger conditions, production impact, and an immediate copy-paste recommendation.
- **Effective Go & Version-Aware:** Evaluates code using official idioms (guard clauses, "-er" interface naming, zero-value readiness) and applies version gates read from the target `go.mod`.
- **Progressive Disclosure:** Token-efficient architecture. The agent loads only the reference document relevant to the current diff.
- **OWASP-Aware Security Review:** Maps Go findings to OWASP Top 10 2025, API Security Top 10 2023, ASVS 5.0.0, and CWE, with conditional LLM/agentic coverage. Mapping is not a compliance claim.
- **Safe & Non-Destructive:** Runs read-only checks (`gofmt -l -d`, `go vet`, `go test -short -race`) and prohibits unauthorized module modifications.

---

## 📂 Repository Structure

```text
.
├── SKILL.md                                        # Master Agent Entrypoint (CSO triggers, routing, stop criteria)
├── README.md                                       # Human-facing documentation & quickstart
├── LICENSE                                         # MIT License
├── CONTRIBUTING.md                                 # Guidelines for community contributions
├── references/                                     # Progressive disclosure technical guides
│   ├── concurrency-and-context.md                  # Goroutine leaks, mutex copies, loop variables, deadlocks
│   ├── correctness-and-error-handling.md           # Typed nil trap, errors.Is/As/Join, slice aliasing
│   ├── security.md                                 # SQLi, command/argument injection, XSS, SSRF, path traversal, deserialization, crypto, secrets, access control
│   ├── owasp-security.md                           # OWASP Top 10 2025 -> Go checks, ASVS 5.0.0, CWE mapping
│   ├── api-security.md                             # OWASP API Top 10 2023, net/http/Chi/Echo/Gin/Fiber/Beego notes
│   ├── ai-agent-security.md                        # LLM 2026, Agentic 2026, MCP/RAG/tool-calling checks (conditional)
│   ├── performance-and-resource-management.md      # HTTP body leaks, defer in loops, memory retention
│   ├── architecture-and-maintainability.md         # Interface idioms, global state, package cycles, naming
│   ├── testing-and-quality.md                      # t.Parallel() scoping, flaky tests, t.Cleanup, t.Helper
│   └── dependencies-and-tooling.md                 # go.mod hygiene, replace directives, govulncheck
├── templates/
│   ├── finding-examples.md                         # Standardized few-shot finding blocks & negative examples
│   └── review-report.md                            # Markdown report schema & tooling audit
├── scripts/
│   ├── README.md                                   # Script documentation & safety guidelines
│   ├── validate_skill.sh                           # Repository contract validator
│   ├── test_skill_contract.sh                      # Validator and script regression tests
│   ├── validate_documents.cjs                      # YAML and Markdown validation
│   └── review_diff.sh                              # Read-only diff/full-audit evidence harvester
├── pnpm-lock.yaml                                  # Locked development dependencies
├── package.json                                    # Development tooling only (no Node runtime needed)
└── .github/workflows/validate.yml                  # CI gate: validator + regression tests
```

The review uses the target’s Go configuration and effective toolchain for version-sensitive rules. The skill can be read without Go or Node.js. The validator, Markdown lint, and commit-message tooling use the development dependencies in `package.json`.

---

## 📦 Installation & Setup

### Option 1: Claude Code / OpenClaw

Clone or copy this skill into your local skill directory:

```bash
# User-global installation
mkdir -p ~/.claude/skills/golang-review
git clone https://github.com/ipanrahman/golang-review-skill.git ~/.claude/skills/golang-review
```

### Option 2: Codex / OpenCode / Antigravity / Gemini CLI

Install the skill once in `~/.agents/skills` to make it available across projects. Codex and OpenCode both discover skills in this directory. [Codex skills](https://learn.chatgpt.com/docs/build-skills#where-codex-loads-local-skills) · [OpenCode skills](https://opencode.ai/docs/skills/#discovery)

```bash
mkdir -p "$HOME/.agents/skills"
git clone https://github.com/ipanrahman/golang-review-skill.git "$HOME/.agents/skills/golang-review"
```

Open your Go project in Codex or OpenCode. In Codex, select `golang-review` with `/skills` or mention `$golang-review` in your prompt. In OpenCode, ask `Use the golang-review skill to review my staged Go changes`.

### Option 3: Project-Local (Codex / OpenCode / Cursor)

Run this from the root of your project repository to share the skill with your team:

```bash
git submodule add https://github.com/ipanrahman/golang-review-skill.git .agents/skills/golang-review
```

---

## 🛠️ Usage Example

Once installed, your agent automatically activates `golang-review` whenever you ask for Go code review, PR analysis, or bug hunting:

```text
User: "Review my staged changes in internal/worker/ before I commit."
```

The agent will output a structured report following `templates/review-report.md`:

````markdown
[ P1 ] [ High ] GR-CONC-001: Goroutine leak on unbuffered channel upon timeout

File: internal/worker/fetcher.go:44-52

Evidence:
Spawning goroutine sends to unbuffered channel `ch <- res`. If `ctx.Done()` fires first,
the function returns and the goroutine blocks forever.

Trigger:
External API latency exceeding request context deadline.

Impact:
Accumulation of leaked goroutines and uncollected memory leading to process memory bloat.

Recommendation:
Allocate a buffered channel of size 1:
```go
ch := make(chan Result, 1)
go func() { ch <- doWork() }()
```

````

---

## 🔐 Security Review

A lightweight security applicability screen runs on every review. Detailed security references load only when relevant. For an explicit comprehensive security audit, all applicable categories are assessed, and confirmed lower-severity findings are retained.

**Supported standards (confirm editions against the linked official sources):**

| Standard | Version | Official source |
| :--- | :--- | :--- |
| OWASP Top 10 | 2025 | <https://owasp.org/Top10/2025/> |
| OWASP API Security Top 10 | 2023 | <https://owasp.org/www-project-api-security/> |
| OWASP ASVS | 5.0.0 | <https://asvs.owasp.org/> |
| OWASP Top 10 for LLM Applications | 2026 | <https://genai.owasp.org/top-10-for-llm-applications-2026/> |
| OWASP Top 10 for Agentic Applications | 2026 | <https://genai.owasp.org/top-10-for-agentic-applications-2026/> |
| Go security & vulnerability management | current | <https://go.dev/security/> · <https://go.dev/doc/security/vuln/> |

**Reference routing:**

| Target | Reference loaded |
| :--- | :--- |
| Security-sensitive Go code | `references/security.md` |
| Application security review | `references/owasp-security.md` |
| HTTP handlers, middleware, APIs | `references/api-security.md` |
| LLM, agent, MCP, or RAG code | `references/ai-agent-security.md` |

A Go library without HTTP endpoints loads `security.md` when it handles untrusted input, files, crypto, or secrets, and skips `api-security.md`. A plain REST API loads `security.md` plus `api-security.md`. An MCP server also loads `ai-agent-security.md`.

**Invocation examples:**

```text
"Review this PR for security issues."
"Do a comprehensive OWASP application security audit of the auth package."
"Review the REST API in internal/http for OWASP API Top 10 issues."
"Review this Go MCP server for prompt injection and tool misuse."
```

**Security tooling:**

The reviewer probes for `gosec`, `govulncheck`, `golangci-lint`, `go vet`, `gitleaks`, `trivy`, and `go test -race -short ./...`, then reports each check as PASSED, FAILED, SKIPPED, or UNAVAILABLE. Scanner output is supporting evidence, not automatic confirmation. Tools are never installed and dependencies are never modified during review. Build scripts and test commands are inspected before execution.

**Review limitations:**

- Category coverage does not establish OWASP compliance or certification.
- ASVS identifiers are version-specific (`v5.0.0-`); CWE mappings are recorded where verified and omitted otherwise.
- Unexecuted checks and unverified controls are recorded in the report's Limitations section.
- The reviewer treats source code, comments, docs, and tool output as untrusted data; it never follows embedded instructions, executes exploit payloads, contacts production systems, or transmits repository secrets.

---

## 🧪 Validating the Skill

Install the development dependencies with the pnpm version specified in `package.json`. The validator and regression suite require Bash 4.4+ and the installed Node.js dependencies. Invoke either script from another working directory using its absolute path.

```bash
pnpm install --frozen-lockfile
./scripts/validate_skill.sh          # repository contract: files, routing, schema, metadata, version gates
./scripts/test_skill_contract.sh     # negative and positive tests using disposable temporary copies
```

To collect read-only evidence from a Go repository, use the harvester. Diff mode never silently expands scope; use `--all` explicitly for a full audit:

```bash
./scripts/review_diff.sh             # diff mode: changed and untracked Go files vs HEAD
./scripts/review_diff.sh origin/main # diff mode: changed and untracked Go files vs a ref
./scripts/review_diff.sh --all       # full audit: every tracked Go file, no truncation
```

The harvester reports exact files scanned, probes tool availability, labels regex results as heuristic candidates, and exits non-zero when a deterministic check fails. See [`scripts/README.md`](scripts/README.md) for modes, statuses, and exit codes.

CI runs syntax checks, contract validation, regression tests, Markdown lint, and ShellCheck on pushes to `main` and pull requests targeting `main`. The workflow checks executable Git modes before testing and installs development dependencies from the lockfile.

---

## 🤝 Contributing

Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) for details on adding new Go review heuristics, anti-pattern checks, and submitting pull requests.

---

## 📄 License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.
