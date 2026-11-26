---
description: Standardized Markdown template for Go code review reports, providing structured sections for scope, findings table, detailed evidence blocks, and verification audit.
metadata:
  tags: [template, report, code-review, golang]
---

# Go Code Review Report

## 1. Executive Summary

- **Overall Outcome:** [ Changes Requested | Follow-up Recommended | Approved / No Actionable Findings ]
- **Risk Assessment:** [ High Risk | Moderate Risk | Low Risk / Production-Ready ]
- **Key Highlights:** Brief 2-3 sentence overview of the most critical findings (if any) or validation summary.

---

## 2. Review Scope & Environment

- **Review Target:** `[PR #, branch name, or commit hash]`
- **Base Revision:** `[main / target commit]`
- **Go Version:** `[e.g. Go 1.22 from go.mod]`
- **Reviewed Files:**
  - `path/to/file1.go`
  - `path/to/file2.go`

### Security Review Scope

- **Screen Result:** `[ Not applicable | Targeted security review | Comprehensive security audit ]`
- **Trust Boundaries Reviewed:** `[e.g. untrusted HTTP input -> SQL query; service -> outbound HTTP]`
- **Expansion Beyond Diff:** `[None | files/functions traced and reason]`
- **Loaded Security References:** `[security.md | owasp-security.md | api-security.md | ai-agent-security.md | none]`

### Standards & Versions

- OWASP Top 10: 2025 (<https://owasp.org/Top10/2025/>)
- OWASP API Security Top 10: 2023 (<https://owasp.org/www-project-api-security/>)
- OWASP ASVS: 5.0.0 (<https://asvs.owasp.org/>)
- OWASP LLM Top 10: 2026; OWASP Agentic Top 10: 2026 (<https://genai.owasp.org/>)
- Go: Effective Go, Go Code Review Comments, <https://go.dev/security/>

### OWASP Category Coverage

| Category | Assessed | Result |
| :--- | :---: | :--- |
| A01 Broken Access Control | [Yes/No] | [Finding IDs or No finding] |
| A02 Security Misconfiguration | [Yes/No] | [Finding IDs or No finding] |
| A03 Software Supply Chain Failures | [Yes/No] | [Finding IDs or No finding] |
| A04 Cryptographic Failures | [Yes/No] | [Finding IDs or No finding] |
| A05 Injection | [Yes/No] | [Finding IDs or No finding] |
| A06 Insecure Design | [Yes/No] | [Finding IDs or No finding] |
| A07 Authentication Failures | [Yes/No] | [Finding IDs or No finding] |
| A08 Software and Data Integrity Failures | [Yes/No] | [Finding IDs or No finding] |
| A09 Security Logging and Alerting Failures | [Yes/No] | [Finding IDs or No finding] |
| A10 Mishandling of Exceptional Conditions | [Yes/No] | [Finding IDs or No finding] |
| API1-API10 (if applicable) | [Yes/No] | [Finding IDs or No finding] |
| LLM/ASI (if applicable) | [Yes/No] | [Finding IDs or No finding] |

Coverage here means the category was assessed, not that the application complies with OWASP.

---

## 3. Findings Summary

Tokens follow `SKILL.md`: severity `P0|P1|P2|P3`, confidence `High|Medium|Low` (independent axes), identifier `GR-<CATEGORY>-<NNN>` with a category from `GR-CONC`, `GR-CORR`, `GR-SEC`, `GR-RES`, `GR-PERF`, `GR-ARCH`, `GR-TEST`, or `GR-DEPS`.

| ID | Severity | Confidence | Location | Title |
| :--- | :---: | :---: | :--- | :--- |
| **GR-SEC-001** | P0 | High | `internal/repo/user.go:58` | SQL Injection via string formatting |
| **GR-CONC-001** | P1 | High | `pkg/worker/fetcher.go:112` | Goroutine leak on unbuffered channel |

*(If no issues are identified, state: "No actionable findings identified within the reviewed scope.")*

---

## 4. Detailed Findings

### [ Severity ] [ Confidence ] GR-CAT-XXX: Concise Title

**File:** `path/to/file.go:lines`

**Evidence:**
Detailed description of the code flaw, citing the exact lines and why it violates Go runtime, concurrency, or correctness semantics.

**Trigger:**
The concrete runtime condition, caller argument, or error scenario that triggers this defect.

**Impact:**
Real-world production consequence (e.g. panic, memory leak, security compromise, data race).

**Recommendation:**
Idiomatic Go code or architectural modification to resolve the issue:

```go
// Proposed fix
```

For security findings, also include the verified extension fields defined in `SKILL.md`:
`Standards`, `Trust Boundary`, `Exploit Prerequisites`, `Execution Path`, `Security Impact`,
`Business Impact`, `Compensating Controls`, and `Security Regression Test`. Omit fields with
no verified value. These fields are not required for non-security findings.

---

## 5. Verification & Tooling Execution

Status values: **PASSED** (executed, zero findings), **FAILED** (executed, findings present),
**SKIPPED** (intentionally not run, with reason), **UNAVAILABLE** (tool or permission absent).

| Check | Status | Command / Reason | Result / Findings |
| :--- | :---: | :--- | :--- |
| `gofmt -l -d` | PASSED | `gofmt -l -d <files>` | No diff |
| `go vet ./...` | PASSED | `go vet ./...` | 0 issues |
| `go test -race -short ./...` | SKIPPED | Long-running integration suite; not authorized | — |
| `golangci-lint` | UNAVAILABLE | `command -v` returned not found | — |
| `gosec` | UNAVAILABLE | Not installed | — |
| `govulncheck` | SKIPPED | No dependency changes in diff | — |
| `gitleaks` | UNAVAILABLE | Not installed | — |
| `trivy` | UNAVAILABLE | Not installed | — |

> [!NOTE]
> Scanner findings are supporting evidence, not confirmed vulnerabilities. Confirm reachability
> in code before reporting. Only checks marked PASSED or FAILED were actually executed.

---

## 6. Residual Risks

- List risks that remain after the reported findings are fixed, including unverified controls,
  untested third-party services, accepted exceptions, and deferred security work.
- State explicitly when no residual risks were identified within the reviewed scope.

---

## 7. Limitations & Assumptions

- Document unexecuted tests, external dependencies that could not be verified, and assumptions about upstream caller inputs.
- State that OWASP category coverage does not establish compliance.
- Record which security references were not loaded and why.

---

## 8. Recommendation & Next Steps

- **Action:** [ Block merge until P0/P1 resolved | Merge with non-blocking follow-up | Proceed to merge ]
