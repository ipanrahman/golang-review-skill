# GitHub Copilot Instructions for golang-review

These instructions apply when using GitHub Copilot to review Go code, write Go code, or analyze Go diffs.

## Core Review Philosophy

- **Evidence-based**: Every finding must cite exact file:line and concrete execution path.
- **Version-aware**: Read `go.mod` first. Apply version gates (see below).
- **Non-destructive**: Never run mutating commands during review.
- **Severity-focused**: Prioritize P0/P1 (crash, RCE, goroutine leak, data race, connection leak).

## Go Version Gates (Mandatory)

Use the version rules in `SKILL.md`. The module directive and file build constraints determine language semantics. The selected toolchain determines API availability. The main module or workspace defaults and GODEBUG overrides affect runtime behavior.

- Go 1.22+ gives variables declared by the loop per-iteration scope. Assignment to a pre-existing variable can still share it across iterations.
- On Go 1.23+ toolchains, review the `iter.Seq` and `iter.Seq2` yield contract. Check the minimum supported Go version before recommending new APIs.
- On Go 1.24+ toolchains, prefer `os.OpenRoot` for path containment when supported by the project.
- On toolchains before Go 1.23, timer channels are buffered and unreferenced unstopped timers or tickers may retain resources. On Go 1.23–1.26, check the effective GODEBUG setting. `asynctimerchan=1` restores buffering and old retention. On Go 1.27+, channels are always unbuffered and unreferenced channel timers/tickers can be collected regardless of the module directive.

## High-Impact Patterns (Always Check)

### Concurrency (GR-CONC)

- Unbuffered channel send without `select { case <-ctx.Done() }`
- Missing `defer cancel()` for `context.WithTimeout/WithCancel/WithDeadline`
- `sync.Mutex` in value receiver or passed by value
- Check timer/ticker lifetimes against effective runtime mode and reachability.
- Iterator ignoring `yield` false return (Go 1.23+)
- `sync.OnceValue`/`OnceValues` preferred over manual `sync.Once` (Go 1.21+)

### Security (GR-SEC)

- SQL via `fmt.Sprintf`/concat → use parameterized queries (`$1`, `?`)
- `exec.Command("sh", "-c", input)` → use direct args: `exec.Command("bin", "arg", input)`
- Path traversal: `filepath.Clean` alone is insufficient. Use `os.Root` (1.24+) or `filepath.Rel` prefix check
- SSRF: `http.Get(userURL)` → block loopback, RFC1918, 169.254.169.254
- `math/rand` for secrets → use `crypto/rand`
- `InsecureSkipVerify: true` in production
- Logging credentials in `slog` (password, token, secret, apiKey)

### Resource Management (GR-RES)

- `defer resp.Body.Close()` before error check → nil panic
- `defer f.Close()` in loop → use helper function
- `db.BeginTx()` without `defer tx.Rollback()` → connection leak
- `sql.Rows` without `defer rows.Close()` + `rows.Err()` check
- HTTP server without timeouts → Slowloris DoS:

  ```go
  ReadHeaderTimeout: 5s, ReadTimeout: 15s, WriteTimeout: 30s, IdleTimeout: 60s
  ```

- Sub-slice retaining large backing array → use `copy()` to new slice

### Performance (GR-PERF)

- Struct field ordering: 8-byte (int64, uint64, ptr) → 4-byte → 2-byte → 1-byte
- String concat in loop → `strings.Builder` with `Grow()`
- Custom loops for slice/map ops → `slices`/`maps` pkg (Go 1.21+)
- Error string comparison → `errors.Is/As/Join`

## Finding Output Format

Use the single contract from `SKILL.md`: severity `P0|P1|P2|P3`, confidence `High|Medium|Low` (independent axes, never "High confidence"), and identifier `GR-<CATEGORY>-<NNN>` with a category from `GR-CONC`, `GR-CORR`, `GR-SEC`, `GR-RES`, `GR-PERF`, `GR-ARCH`, `GR-TEST`, `GR-DEPS`. `GR-CAT-XXX` is a schema placeholder, not an emitted ID. Required fields: `File`, `Evidence`, `Trigger`, `Impact`, `Recommendation`.

```markdown
[ P1 ] [ High ] GR-CONC-001: Goroutine leak on unbuffered channel

File: path/to/file.go:123

Evidence: <code snippet + why it violates guarantees>

Trigger: <runtime condition/user input>

Impact: <production effect>

Recommendation: <exact code fix>
```

## Automated Harvester

Run before manual review for deterministic evidence:

```bash
.agents/skills/golang-review/scripts/review_diff.sh [HEAD|branch]
```

Outputs: Go version, changed files, gofmt diff, go vet, and regex pattern triggers for all categories above.

## Reference Files

Run the `SKILL.md` security applicability screen on every review, then load only the relevant references from `.agents/skills/golang-review/references/`. Load a second security reference only for a distinct check it owns.

- `correctness-and-error-handling.md`
- `concurrency-and-context.md`
- `security.md` (Go security implementation)
- `owasp-security.md` (OWASP Top 10 2025 mapping)
- `api-security.md` (HTTP/API checks)
- `ai-agent-security.md` (LLM/agent/MCP checks, conditional)
- `performance-and-resource-management.md`
- `architecture-and-maintainability.md`
- `testing-and-quality.md`
- `dependencies-and-tooling.md`
