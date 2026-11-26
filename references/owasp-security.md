---
description: Maps OWASP Top 10 2025 categories to Go-specific review checks with verified ASVS 5.0.0 and CWE identifiers. Mapping only; not a compliance checklist.
scope: mapping
metadata:
  tags: [owasp, owasp-top-10, asvs, cwe, appsec, go-security]
---

# OWASP Application Security Reference (Go)

Use this reference for application security reviews. It maps OWASP Top 10 categories to Go checks; implementation detail lives in [`security.md`](security.md), [`api-security.md`](api-security.md), and [`dependencies-and-tooling.md`](dependencies-and-tooling.md).

This is a review mapping, not a compliance claim. Passing these checks does not establish OWASP compliance, and category coverage alone does not establish severity.

## Standards and Versions

| Standard | Version used | Official reference |
| :--- | :--- | :--- |
| OWASP Top 10 | 2025 | <https://owasp.org/Top10/2025/> |
| OWASP Application Security Verification Standard | 5.0.0 (published 2025-05-30) | <https://asvs.owasp.org/> |
| ASVS requirement CSV (source of IDs below) | v5.0.0 | <https://github.com/OWASP/ASVS/blob/v5.0.0/5.0/docs_en/OWASP_Application_Security_Verification_Standard_5.0.0_en.csv> |
| CWE | MITRE CWE, identifiers as listed | <https://cwe.mitre.org/> |
| Effective Go | current | <https://go.dev/doc/effective_go> |
| Go Code Review Comments | current | <https://go.dev/wiki/CodeReviewComments> |
| Go security resources | current | <https://go.dev/security/> |
| Go vulnerability management | current | <https://go.dev/doc/security/vuln/> |

ASVS identifiers use the versioned form `v5.0.0-<id>`. Requirement numbers change between ASVS versions; do not reuse these IDs for other versions without re-verification.

## Coverage Map

| OWASP Top 10:2025 | Primary Go reference | Activation |
| :--- | :--- | :--- |
| A01 Broken Access Control | `security.md` §10, `api-security.md` §1–3, §5 | Auth or object-ID handling |
| A02 Security Misconfiguration | `security.md` §7, §9; `performance-and-resource-management.md` §6 | Server, TLS, headers, config |
| A03 Software Supply Chain Failures | `dependencies-and-tooling.md` §1–2 | `go.mod`, dependency changes |
| A04 Cryptographic Failures | `security.md` §7 | Crypto, TLS, secrets, sensitive data |
| A05 Injection | `security.md` §1–6 | Untrusted input reaching an interpreter |
| A06 Insecure Design | `api-security.md` §7–8; this file §A06 | Business flows, anti-automation |
| A07 Authentication Failures | `security.md` §10; `api-security.md` §4 | Login, tokens, sessions |
| A08 Software or Data Integrity Failures | `security.md` §6, §7; `dependencies-and-tooling.md` | Deserialization, updates, integrity checks |
| A09 Security Logging and Alerting Failures | `security.md` §11; `correctness-and-error-handling.md` §8 | Logging of security events |
| A10 Mishandling of Exceptional Conditions | `security.md` §11 | Error paths, fail-open logic |

---

## A01:2025 Broken Access Control

**Go review checks**

- Object IDs from requests must be authorized against the authenticated subject at a trusted layer; compare tenant and owner, not just authentication state (`security.md` §10; `api-security.md` §1–2).
- Administrative functions need explicit function-level checks on every route, including internal handlers reachable by direct request (`api-security.md` §3).
- Response DTOs must exclude fields the viewer may not read (`api-security.md` §3; `security.md` §9).
- Identity must come from verified context, never from `X-User-ID`, `X-Real-IP`, or other client-set headers (`security.md` §10; ASVS v5.0.0-4.1.3).
- Deny by default: a missing authorization result must not fall through to the success path (`security.md` §11).

**Verified mappings**

- ASVS v5.0.0-8.2.1 (function-level), v5.0.0-8.2.2 (data-specific/BOLA), v5.0.0-8.2.3 (field-level/BOPLA), v5.0.0-8.3.1 (trusted layer), v5.0.0-8.4.1 (cross-tenant), v5.0.0-4.1.3 (intermediary headers).
- CWE-862, CWE-863, CWE-639, CWE-306, CWE-269.

**Evidence focus:** Route table, middleware order, identity source, authorization predicate, data-access query, and the exact denial branch.

---

## A02:2025 Security Misconfiguration

**Go review checks**

- Production must not enable debug endpoints, profiling handlers (`net/http/pprof`), verbose stack traces, or exposed documentation/metrics (`api-security.md` §9).
- `http.Server` needs explicit timeouts; this is also owned by `performance-and-resource-management.md` §6 and must not be duplicated there.
- TLS configuration must pin a minimum version and validate certificates (`security.md` §7).
- CORS must use a fixed origin or an allowlist; `Access-Control-Allow-Origin: *` must not accompany sensitive data (`api-security.md` §9).
- Security headers should match the response context: HSTS, CSP, `X-Content-Type-Options: nosniff`, frame-ancestors (`security.md` §3).
- Do not rely on network location as the only control for administrative access (`security.md` §10).

**Verified mappings**

- ASVS v5.0.0-13.4.2 (debug off), v5.0.0-13.4.5 (docs/monitoring exposure), v5.0.0-13.4.1 (SCM metadata), v5.0.0-13.4.6 (version disclosure), v5.0.0-3.4.1 (HSTS), v5.0.0-3.4.2 (CORS), v5.0.0-3.4.3 (CSP), v5.0.0-3.4.4 (nosniff), v5.0.0-12.1.1 (TLS versions).
- CWE-16, CWE-732, CWE-693, CWE-1188, CWE-200.

**Evidence focus:** Server construction, router registration, middleware chain, config defaults, and what an unauthenticated client can reach.

---

## A03:2025 Software Supply Chain Failures

**Go review checks**

- Dependency changes must be checked with `govulncheck` when available; call-graph reachability is the deciding evidence, not a raw CVE count (`dependencies-and-tooling.md` §2).
- Avoid local `replace` directives, unmaintained forks, and dependencies fetched from mutable sources (`dependencies-and-tooling.md` §1).
- Pin third-party binaries, container bases, and generated code by digest or version; verify provenance before execution.
- Treat build scripts, code generators, and `go:generate` directives as executable supply-chain input; inspect them before running.

**Verified mappings**

- ASVS v5.0.0-15.1.1 (remediation timeframes), v5.0.0-15.1.2 (SBOM), v5.0.0-15.2.1 (no components past remediation window), v5.0.0-15.2.4 (dependency confusion).
- CWE-1104, CWE-829, CWE-494, CWE-1357.

**Evidence focus:** `go.mod`/`go.sum` diff, tool output with status, provenance of new dependencies, and whether vulnerable symbols are reachable.

---

## A04:2025 Cryptographic Failures

**Go review checks**

- Secrets and tokens require `crypto/rand`, not `math/rand` or `math/rand/v2` (`security.md` §7).
- Passwords require an approved password KDF (Argon2id, bcrypt, scrypt); SHA-256 with a salt is not a password hash (`security.md` §7).
- Encryption must be authenticated: AES-GCM from `crypto/cipher`, or ChaCha20-Poly1305 from `golang.org/x/crypto/chacha20poly1305`. Nonces must never repeat for the same key (`security.md` §7).
- TLS verification must stay enabled; avoid `InsecureSkipVerify: true` outside tests (`security.md` §7).
- Sensitive data must not travel in URLs or query strings, and must not be returned in full (`security.md` §9).

**Verified mappings**

- ASVS v5.0.0-11.2.3 (128-bit security), v5.0.0-11.3.1 (no ECB/weak padding), v5.0.0-11.3.2 (approved ciphers), v5.0.0-11.3.3 (authenticated encryption), v5.0.0-11.4.1 (approved hashes), v5.0.0-11.4.2 (password KDF), v5.0.0-11.5.1 (CSPRNG), v5.0.0-12.1.1 (TLS versions), v5.0.0-12.3.2 (certificate validation), v5.0.0-14.2.1 (no secrets in URLs).
- CWE-327, CWE-328, CWE-338, CWE-916, CWE-295, CWE-319, CWE-312.

**Evidence focus:** Algorithm and parameter values, key/nonce origin, TLS config, data classification, and the wire or storage format.

---

## A05:2025 Injection

**Go review checks**

- SQL/ORM: parameterize values; allowlist identifiers and sort clauses (`security.md` §1).
- Commands: no shell interpolation; validate values and stop option parsing (`security.md` §2).
- XSS: use `html/template` with contextual escaping; never convert untrusted input to `template.HTML` (`security.md` §3).
- SSRF: validate scheme, resolved IP, and every redirect at dial time (`security.md` §4; `api-security.md` §7).
- Paths and archives: confine with `os.Root` on Go 1.24+, or resolve symlinks and check the exact boundary; constrain archive entry names (`security.md` §5).
- Deserialization: concrete types, byte limits, type allowlists, and integrity checks (`security.md` §6).

**Verified mappings**

- ASVS v5.0.0-1.2.1 (contextual output encoding), v5.0.0-1.2.4 (parameterized queries), v5.0.0-1.2.5 (OS command injection), v5.0.0-1.3.1 (HTML sanitization), v5.0.0-1.3.6 (SSRF), v5.0.0-1.5.1 (XXE/parser config), v5.0.0-1.5.2 (safe deserialization), v5.0.0-5.3.2 (path traversal), v5.0.0-5.3.3 (zip slip).
- CWE-89, CWE-78, CWE-88, CWE-79, CWE-918, CWE-22, CWE-502, CWE-611, CWE-94.

**Evidence focus:** Untrusted source, interpreter sink, and the specific encoding or parameterization that is missing.

---

## A06:2025 Insecure Design

**Go review checks**

- Enforce business flow order server-side; do not trust a client-supplied step indicator (`api-security.md` §8).
- Apply per-user and global limits to resource-consuming or high-value flows (`api-security.md` §7–8).
- Use transactional or locking logic for limited-quantity resources to prevent double booking.
- Require step-up or multi-party approval for high-value actions where the threat model demands it.
- Do not treat client validation, hidden fields, or UI state as a security control.

**Verified mappings**

- ASVS v5.0.0-2.3.1 (expected step order), v5.0.0-2.3.2 (business limits), v5.0.0-2.3.4 (limited-resource locking), v5.0.0-2.3.5 (multi-user approval for high-value flows), v5.0.0-2.4.1 (anti-automation), v5.0.0-2.1.3 (documented business limits).
- CWE-840, CWE-602, CWE-799, CWE-362, CWE-841.

**Evidence focus:** State transitions, limit enforcement point, and whether the control survives a crafted client request.

---

## A07:2025 Authentication Failures

**Go review checks**

- Verify token signature, algorithm allowlist, `exp`, `nbf`, `aud`, and `iss` before trusting claims (`security.md` §10; `api-security.md` §4).
- Generate session identifiers with `crypto/rand`; rotate the token on authentication and re-authentication.
- Enforce rate limiting and credential-stuffing defenses at a trusted layer.
- Terminate sessions on logout, expiry, and account disable; invalidate reference tokens server-side.
- Do not allow default or hardcoded accounts, and do not reveal whether an account exists through different errors or timings.

**Verified mappings**

- ASVS v5.0.0-6.3.1 (brute-force controls), v5.0.0-6.3.3 (MFA), v5.0.0-6.5.3 (CSPRNG for factors), v5.0.0-6.8.2 (assertion signature), v5.0.0-6.8.4 (strength claims), v5.0.0-7.2.4 (token rotation), v5.0.0-7.4.1 (termination), v5.0.0-6.3.2 (no default accounts), v5.0.0-6.3.8 (no user enumeration).
- CWE-287, CWE-307, CWE-798, CWE-522, CWE-613, CWE-347.

**Evidence focus:** Verification order, claim validation, session lifecycle, and observable differences between failure modes.

---

## A08:2025 Software or Data Integrity Failures

**Go review checks**

- Verify integrity before deserializing or executing downloaded data, plugins, templates, or update artifacts (`security.md` §6).
- Do not load plugins or dynamic code from a writable or user-controlled path.
- Validate self-contained tokens cryptographically; reject unsigned tokens and unexpected algorithms (`security.md` §10).
- Protect logs and audit data from modification (`security.md` §11).
- Flag dependency confusion and mutable artifact sources (`dependencies-and-tooling.md` §1).

**Verified mappings**

- ASVS v5.0.0-9.1.1 (token signature/MAC), v5.0.0-9.1.2 (algorithm allowlist), v5.0.0-11.3.3 (authenticated encryption), v5.0.0-15.2.4 (dependency confusion), v5.0.0-16.4.2 (log protection).
- CWE-494, CWE-345, CWE-347, CWE-353, CWE-829.

**Integrity caveat:** ASVS 5.0.0 has no dedicated requirement that maps to every CI/CD or update-artifact integrity scenario. Do not stretch an adjacent requirement to claim coverage; record the check without an ASVS ID and state the limitation.

**Evidence focus:** Where integrity is verified, what key or digest is trusted, and what executes or is trusted before verification.

---

## A09:2025 Security Logging and Alerting Failures

**Go review checks**

- Log authentication outcomes, authorization denials, security-control bypass attempts, and unexpected control failures (`security.md` §11).
- Include metadata that supports investigation (when, where, who, what, request ID) without logging the secret itself.
- Encode untrusted values before logging to prevent log injection; use `slog` typed attributes (`correctness-and-error-handling.md` §8).
- Ship security logs to a separate system when the threat model requires tamper resistance.
- Do not let logging failures suppress or alter the security decision.

**Verified mappings**

- ASVS v5.0.0-16.2.1 (log metadata), v5.0.0-16.2.5 (sensitive data in logs), v5.0.0-16.3.1 (authentication events), v5.0.0-16.3.2 (authorization failures), v5.0.0-16.3.3 (control bypass), v5.0.0-16.3.4 (unexpected errors), v5.0.0-16.4.1 (log injection), v5.0.0-16.4.3 (separate log system).
- CWE-778, CWE-117, CWE-532, CWE-223.

**Evidence focus:** Which events are logged, which are silent, what fields reach the sink, and whether an alert can be generated.

---

## A10:2025 Mishandling of Exceptional Conditions

**Go review checks**

- Fail closed when validation, authorization, signature, or policy checks error (`security.md` §11).
- Return generic client errors; keep detailed errors in internal logs with a correlation ID.
- Handle panics at process boundaries with a last-resort recovery handler; do not expose stack traces to clients.
- Validate input before use rather than catching downstream failures; use typed errors and `errors.Is/As` per the correctness reference.
- Continue operating securely when external dependencies fail; avoid carrying partial state into privileged actions.

**Verified mappings**

- ASVS v5.0.0-16.5.1 (generic error message), v5.0.0-16.5.2 (graceful degradation), v5.0.0-16.5.3 (fail securely / no fail-open), v5.0.0-16.5.4 (last-resort error handler), v5.0.0-2.2.1 (input validation).
- CWE-703, CWE-754, CWE-755, CWE-636, CWE-209, CWE-248.

**Evidence focus:** The specific error branch, what state remains after it, and what the client or downstream service observes.
