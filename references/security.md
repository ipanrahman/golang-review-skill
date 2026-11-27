---
description: Actionable, evidence-based Go security review checks for injection, SSRF, path containment, deserialization, cryptography, secrets, sensitive data, access control, and fail-closed error handling.
scope: implementation
metadata:
  tags: [security, appsec, sql-injection, command-injection, xss, ssrf, path-traversal, deserialization, cryptography, secrets, access-control]
---

# Security Review Checks

Review Go code for security flaws at trust boundaries: untrusted input, identity decisions, outbound requests, filesystem access, cryptographic operations, and error paths.

## Canonical Ownership

This file owns implementation-level Go security checks. Do not duplicate these rules in other references. Related checks owned elsewhere:

- Error wrapping, `errors.Is/As/Join`, typed nil: [`correctness-and-error-handling.md`](correctness-and-error-handling.md) §1–2.
- `slog` odd key-value pairs and sensitive log attributes: [`correctness-and-error-handling.md`](correctness-and-error-handling.md) §8.
- Resource lifecycles, HTTP timeouts, transaction cleanup: [`performance-and-resource-management.md`](performance-and-resource-management.md).
- `govulncheck`, module hygiene, tool execution safety: [`dependencies-and-tooling.md`](dependencies-and-tooling.md).
- OWASP category mapping, ASVS, CWE: [`owasp-security.md`](owasp-security.md).
- HTTP/API framework checks: [`api-security.md`](api-security.md).
- LLM, agent, MCP, RAG checks: [`ai-agent-security.md`](ai-agent-security.md).

Security findings use identifier prefix `GR-SEC-` regardless of which security reference supplies the check. OWASP, CWE, and ASVS fields go in the finding, not the identifier.

---

## 1. SQL Injection and Unsafe ORM Expressions

- **Detection:** String concatenation, `fmt.Sprintf`, or template rendering builds SQL or ORM fragments from request data, environment data, or database content. Watch for `db.Query(query)` where `query` is composed dynamically, `db.Raw(...)`, `db.Where(...)`, `db.Order(...)`, `db.Group(...)`, `db.Table(...)`, `db.Select(...)` receiving untrusted values.
- **Vulnerable pattern:**

```go
// ❌ BAD: untrusted value becomes SQL syntax
q := fmt.Sprintf("SELECT id FROM users WHERE email = '%s'", email)
rows, err := db.QueryContext(ctx, q)

// ❌ BAD: ORM fragment is also raw SQL
db.Where("org_id = '" + orgID + "'").Find(&users)
db.Order(req.SortBy).Find(&users) // ORDER BY cannot be parameterized
```

- **Secure alternative:**

```go
// ✅ GOOD: driver placeholder; use $1 for pgx/postgres, ? for mysql/sqlite
rows, err := db.QueryContext(ctx,
    "SELECT id FROM users WHERE email = $1", email)

// ✅ GOOD: ORM placeholder binding
db.Where("org_id = ?", orgID).Find(&users)

// ✅ GOOD: non-parameterizable clauses use an allowlist
allowed := map[string]string{"newest": "created_at DESC", "oldest": "created_at ASC"}
clause, ok := allowed[req.SortBy]
if !ok {
    return fmt.Errorf("unsupported sort field")
}
db.Order(clause).Find(&users)
```

- **Evidence requirements:** Exact line where untrusted data enters query construction; the sink (`QueryContext`, `ExecContext`, `Raw`, `Where`); trust boundary (HTTP body, path, header, imported file); proof no placeholder or allowlist is applied.
- **False-positive prevention:** Do not flag constant query strings, values bound with `?`/`$n`, or allowlisted identifiers. Do not flag SQL built from signed, integrity-checked internal configuration. Placeholder dialect varies by driver; confirm the driver before claiming a placeholder is unsupported.
- **Go version:** All supported versions. `database/sql` parameterization has been stable since Go 1.0.

---

## 2. Command and Argument Injection

- **Detection:** `os/exec` receives untrusted data as the executable name, a flag, or an argument to a shell. Also flag `exec.Command(binary, args...)` where `binary` comes from `PATH` lookup with an attacker-influenced name, and arguments beginning with `-` passed to programs that parse options. Go does not spawn a shell implicitly; a shell only appears when the code names `sh`, `bash`, `cmd.exe`, etc.
- **Vulnerable pattern:**

```go
// ❌ BAD: shell metacharacters and chaining are interpreted
cmd := exec.CommandContext(ctx, "sh", "-c", "ping -c 1 "+host)

// ❌ BAD: argument injection; user value may be parsed as an option
cmd := exec.CommandContext(ctx, "tar", "-xf", archiveName) // archiveName = "--checkpoint-action=exec=..."
```

- **Secure alternative:**

```go
// ✅ GOOD: no shell; accept public IP literals or an allowlisted hostname
ip, err := netip.ParseAddr(host)
switch {
case err == nil && ip.IsGlobalUnicast():
    // literal public IP: safe as an argument, cannot start with "-"
case allowedHosts[host]:
    // hostname from a vetted allowlist
default:
    return fmt.Errorf("host is not allowed")
}
cmd := exec.CommandContext(ctx, "/usr/bin/ping", "-c", "1", host)

// ✅ GOOD: stop option parsing where the tool supports "--", and allowlist flags
cmd := exec.CommandContext(ctx, "/usr/bin/tar", "-xf", "--", safeArchivePath)
```

- **Evidence requirements:** The untrusted variable, the `exec.Command`/`CommandContext` call, whether a shell is named, and whether the callee accepts option-like arguments.
- **False-positive prevention:** Do not flag `exec.Command` with literal static arguments. Do not flag values constrained to a closed enum before use. Do not claim shell injection when no shell interpreter is invoked; argument injection may still apply.
- **Go version:** All versions. `exec.CommandContext` Go 1.7+; prefer it for cancellation.

---

## 3. XSS and Context-Aware Output Encoding

- **Detection:** Untrusted data is written into an HTML, attribute, JavaScript, CSS, URL, or header context without context-appropriate encoding. Common Go causes: `text/template` used for HTML, `template.HTML`/`template.JS`/`template.URL` applied to user data, `fmt.Fprintf(w, ...)`, `io.WriteString(w, ...)`, manual string concatenation into markup, or untrusted values in `w.Header().Set`.
- **Vulnerable pattern:**

```go
// ❌ BAD: text/template has no HTML escaping
t := texttemplate.Must(texttemplate.New("x").Parse(`<div>{{.Name}}</div>`))
t.Execute(w, data)

// ❌ BAD: explicit bypass of html/template escaping
t := htmltemplate.Must(htmltemplate.New("x").Parse(`<div>{{.Bio}}</div>`))
t.Execute(w, struct{ Bio htmltemplate.HTML }{Bio: htmltemplate.HTML(req.Bio)})

// ❌ BAD: untrusted value is reflected into a response header without validation
w.Header().Set("X-Ref", r.URL.Query().Get("ref"))
```

- **Secure alternative:**

```go
// ✅ GOOD: html/template applies contextual escaping automatically
t := htmltemplate.Must(htmltemplate.New("x").Parse(`<div>{{.Bio}}</div>`))
t.Execute(w, struct{ Bio string }{Bio: req.Bio}) // keep the type as string

// ✅ GOOD: restrict untrusted HTML through a vetted sanitizer before conversion
clean := sanitize(req.Bio) // e.g. bluemonday allowlist policy
t.Execute(w, struct{ Bio htmltemplate.HTML }{Bio: htmltemplate.HTML(clean)})

// ✅ GOOD: validate header values against a strict character set
if !safeToken.MatchString(ref) {
    http.Error(w, "invalid ref", http.StatusBadRequest)
    return
}
w.Header().Set("X-Ref", ref)
```

- **Evidence requirements:** The sink and its output context (HTML body, attribute, script, URL, header); proof the value is untrusted; whether `html/template` is used and whether `template.HTML`-family conversions bypass it.
- **False-positive prevention:** Do not flag JSON responses with `Content-Type: application/json` that never render as HTML, but still check for JSON injection in script contexts. Do not flag `html/template` auto-escaping by itself. Do not flag already-sanitized HTML when the sanitizer policy is visible and allowlist-based. Do not claim a vulnerability from rendered output alone without showing the encoding context. `net/http` rejects CR/LF in header values at write time; do not claim CRLF response splitting solely from `Header.Set` with untrusted input.
- **Go version:** `html/template` contextual escaping available in all supported versions. JavaScript template literal handling changed in Go 1.21 (also backported to Go 1.19.8 and 1.20.3). Go 1.23 re-enabled support and disabled the effect of `jstmpllitinterp`. Verify behavior on the effective toolchain.

---

## 4. SSRF, DNS Rebinding, and Redirect Validation

- **Detection:** `http.Client`, `http.Get`, `http.Post`, or custom `net.Dialer` targets a URL built from user input. Flag missing scheme allowlists, missing IP-range checks, follow-all redirects, hostname-only validation, and validation performed before DNS resolution.
- **Vulnerable pattern:**

```go
// ❌ BAD: arbitrary scheme/host, redirects followed to internal networks
resp, err := http.Get(body.URL)

// ❌ BAD: string check can be bypassed by DNS rebinding or redirects
if !strings.Contains(host, "example.com") { return err }
resp, err := client.Get(target)
```

- **Secure alternative:**

```go
// ✅ GOOD: validate the resolved address inside DialContext, then re-check on redirect
client := &http.Client{
    CheckRedirect: func(req *http.Request, via []*http.Request) error {
        if len(via) >= 3 {
            return fmt.Errorf("too many redirects")
        }
        return validateTarget(req.URL) // same scheme/host/IP checks
    },
    Transport: &http.Transport{
        DialContext: func(ctx context.Context, network, addr string) (net.Conn, error) {
            host, port, err := net.SplitHostPort(addr)
            if err != nil {
                return nil, err
            }
            ips, err := net.DefaultResolver.LookupIPAddr(ctx, host)
            if err != nil || len(ips) == 0 {
                return nil, fmt.Errorf("resolution failed")
            }
            for _, ip := range ips {
                a, ok := netip.AddrFromSlice(ip.IP)
                if !ok || !a.IsGlobalUnicast() || isMetadataAddress(a) {
                    return nil, fmt.Errorf("blocked address")
                }
            }
            // Pin the validated IP so the connection cannot re-resolve to a private address
            return (&net.Dialer{}).DialContext(ctx, network,
                net.JoinHostPort(ips[0].IP.String(), port))
        },
    },
}
```

- **Evidence requirements:** The untrusted URL source; the client and transport configuration; whether scheme, userinfo, port, resolved IP, and each redirect hop are checked; whether validation happens at dial time.
- **False-positive prevention:** Do not flag requests to hosts fixed in trusted configuration with no user-controlled component. Do not flag loopback calls in tests or same-process mocks. Do not treat a hostname string match as sufficient evidence of safety. Do not claim DNS rebinding solely from a public hostname; show that the dial path re-resolves or is not pinned.
- **Go version:** `net/netip` Go 1.18+; `Addr.IsGlobalUnicast` Go 1.18+. For older versions use `net.IP.IsGlobalUnicast` plus explicit private-range checks. `DialContext` Go 1.7+.

---

## 5. Path Traversal and Filesystem Containment

- **Detection:** User-influenced strings reach `os.Open`, `os.Create`, `os.Remove`, `http.ServeFile`, `http.FileServer`, `archive/zip` extraction, or template paths. `filepath.Clean` alone is not containment. Lexical `filepath.Rel` checks remain vulnerable to symlink TOCTOU races.
- **Vulnerable pattern:**

```go
// ❌ BAD: Clean does not confine the path to baseDir
target := filepath.Join(baseDir, filepath.Clean(userInput))
f, err := os.Open(target)

// ❌ BAD: prefix check accepts sibling directories such as "../base-evil"
rel, _ := filepath.Rel(baseDir, target)
if strings.HasPrefix(rel, "..") { return err }

// ❌ BAD: zip slip; entry names are attacker-controlled
os.WriteFile(filepath.Join(dest, entry.Name), data, 0o600)
```

- **Secure alternative:**

```go
// ✅ ACCEPTABLE Go < 1.24: exact boundary check, resolves symlinks first
resolvedBase, err := filepath.EvalSymlinks(baseDir)
if err != nil { return err }
target := filepath.Join(resolvedBase, filepath.Clean("/"+userInput))
// For creation, resolve the existing parent instead: EvalSymlinks(target) fails
// when the file does not exist yet.
resolvedTarget, err := filepath.EvalSymlinks(target) // use filepath.Dir(target) on create
if err != nil { return err }
rel, err := filepath.Rel(resolvedBase, resolvedTarget)
if err != nil || rel == ".." ||
    strings.HasPrefix(rel, ".."+string(os.PathSeparator)) {
    return fmt.Errorf("path escapes base directory")
}

// ✅ BEST Go >= 1.24: OS-enforced containment, including symlink traversal
root, err := os.OpenRoot(baseDir)
if err != nil { return err }
defer root.Close()
f, err := root.Open(userInput) // cannot escape the root descriptor
if err != nil { return err }
defer f.Close()

// ✅ Archive extraction: strip directories or use os.Root
name := filepath.Base(entry.Name)
if name == "." || name == ".." { return fmt.Errorf("invalid entry") }
```

- **Evidence requirements:** The untrusted path source; the filesystem sink; whether symlinks are resolved or OS-enforced; whether archive entry names are constrained.
- **False-positive prevention:** Do not flag input proven to be a generated ID, a closed enum, or a trusted constant. Do not flag `embed.FS`/`http.FS` access with names validated against a fixed set. Do not report TOCTOU for Go 1.24+ code that actually uses `os.Root` for the operation.
- **Go version:** `os.OpenRoot`/`os.Root` Go 1.24+. Lexical checks apply to all versions. `filepath.EvalSymlinks` all versions.

---

## 6. Unsafe Deserialization

- **Detection:** Untrusted bytes are decoded into interface types, plugin-style registered types, or objects with attacker-influenced structure, without a type allowlist or input limit. Watch `encoding/gob` with `gob.Register`, `json.Unmarshal` into `interface{}`, YAML v2 into `map[interface{}]interface{}`, `xml.Decoder.Entity` maps, and reflective field assignment.
- **Vulnerable pattern:**

```go
// ❌ BAD: unbounded decode into interface{} allows type confusion and memory exhaustion
var payload any
json.NewDecoder(r.Body).Decode(&payload)

// ❌ BAD: gob instantiates registered types from untrusted input
var msg any
gob.NewDecoder(conn).Decode(&msg)
```

- **Secure alternative:**

```go
// ✅ GOOD: concrete schema, explicit byte limit, unknown fields rejected
r.Body = http.MaxBytesReader(w, r.Body, 1<<20)
var req CreateUserRequest
dec := json.NewDecoder(r.Body)
dec.DisallowUnknownFields()
if err := dec.Decode(&req); err != nil {
    http.Error(w, "invalid request", http.StatusBadRequest)
    return
}

// ✅ GOOD: signed/encrypted payload verified before decode, type fixed in code
if !verifyMAC(raw, mac, key) { return err }
var envelope SignedEnvelope // concrete type, not any
if err := gob.NewDecoder(bytes.NewReader(raw)).Decode(&envelope); err != nil { return err }
```

- **Evidence requirements:** Untrusted byte source; decode target type; presence or absence of size limits, type allowlists, and integrity verification; downstream use of decoded values in privileged decisions.
- **False-positive prevention:** Go's `encoding/xml` does not fetch external DTD entities by default; do not claim XXE unless code explicitly configures `Decoder.Entity` from untrusted data. Do not flag `json.Unmarshal` into a concrete struct with a request body limit. Do not flag decoding of locally generated, integrity-checked data.
- **Go version:** `json.Decoder.DisallowUnknownFields` Go 1.10+; `http.MaxBytesReader` all versions; `encoding/gob` all versions.

---

## 7. Cryptographic Weaknesses

- **Detection:** Non-cryptographic randomness for secrets; deprecated hashes for passwords or signatures; unauthenticated or broken ciphers; nonce reuse; disabled certificate verification; weak TLS minimum versions; secret comparison with `==`.
- **Vulnerable pattern:**

```go
// ❌ BAD: predictable values, broken hash, unauthenticated cipher, disabled TLS checks
token := rand.Int63()                       // math/rand or math/rand/v2
sum := md5.Sum([]byte(password))             // broken for signatures/passwords
block, _ := aes.NewCipher(key)
stream := cipher.NewCTR(block, iv)           // no authentication; iv reuse risk
tlsCfg := &tls.Config{InsecureSkipVerify: true}
if suppliedMAC == expectedMAC { /* ... */ }  // timing leak
```

- **Secure alternative:**

```go
// ✅ GOOD: CSPRNG, password KDF, AEAD, verified TLS, constant-time compare
b := make([]byte, 32)
if _, err := rand.Read(b); err != nil { return err } // crypto/rand

hash, err := argon2id.CreateHash(string(password), argon2id.DefaultParams)
if err != nil { return err } // golang.org/x/crypto/argon2

aead, err := cipher.NewGCM(block)
if err != nil { return err }
nonce := make([]byte, aead.NonceSize())
if _, err := rand.Read(nonce); err != nil { return err } // unique per (key, message)
ciphertext := aead.Seal(nil, nonce, plaintext, nil)

tlsCfg := &tls.Config{MinVersion: tls.VersionTLS12} // Set the server policy explicitly.
if subtle.ConstantTimeCompare([]byte(suppliedMAC), []byte(expectedMAC)) != 1 {
    return fmt.Errorf("invalid mac")
}
```

- **Evidence requirements:** Exact crypto call, algorithm parameters, key/nonce source, TLS config, and the security property at stake (confidentiality, integrity, authenticity, unpredictability).
- **False-positive prevention:** Do not flag `math/rand` for simulations, test data, or jitter. `math/rand/v2` (Go 1.22+) seeds its top-level generator randomly but is documented as unsuitable for security-sensitive work; still require `crypto/rand` for secrets. Do not flag MD5/SHA-1 for non-security checksums such as cache ETags. Do not flag `InsecureSkipVerify` in `httptest` fixtures. Do not flag RSA PKCS#1 v1.15 in legacy protocol interop without assessing the specific padding-oracle exposure.
- **Go version:** `crypto/ecdh` Go 1.20+. `math/rand/v2` Go 1.22+ (not a CSPRNG API). `crypto/tls` introduced a TLS 1.2 server minimum default in Go 1.22. Compatibility settings through Go 1.26 can restore the previous default via `tls10server=1`. Go 1.27 removed that setting. Set `MinVersion` explicitly when policy requires it. AES-GCM and `crypto/subtle` available in all supported versions.

---

## 8. Secret and Credential Exposure

- **Detection:** Credentials, tokens, private keys, or seeds appear as literals, `//go:embed` content, default config values, environment fallbacks committed to source, error messages, URLs, log attributes, or serialized structs.
- **Vulnerable pattern:**

```go
// ❌ BAD: hardcoded fallback credential and secret in URL
const apiKey = "sk_live_abc123" // #nosec false sense of safety
resp, err := http.Get("https://api.example.com?token=" + apiKey)

// ❌ BAD: secret leaks through formatting and JSON
type Config struct { Password string `json:"password"` }
log.Printf("config: %+v", cfg)
```

- **Secure alternative:**

```go
// ✅ GOOD: fail closed when the secret is absent; keep it out of URLs and logs
apiKey, ok := os.LookupEnv("API_KEY")
if !ok || apiKey == "" {
    return fmt.Errorf("API_KEY is not configured")
}
req, err := http.NewRequestWithContext(ctx, http.MethodGet,
    "https://api.example.com/v1/resource", nil)
if err != nil { return err }
req.Header.Set("Authorization", "Bearer "+apiKey)

type Config struct {
    Password string `json:"-"`
}
func (c Config) LogValue() slog.Value { return slog.GroupValue(
    slog.Bool("password_set", c.Password != ""),
) }
```

- **Evidence requirements:** The secret literal or source, every sink (log, wire, URL, error, artifact), and whether the value is production or a test fixture.
- **False-positive prevention:** Do not flag public keys, OAuth client IDs, non-secret identifiers, or obvious placeholder values in test fixtures. Do not flag environment variable *names*; flag hardcoded values or insecure fallbacks. Do not flag redacted logging that emits only presence booleans.
- **Go version:** `slog.LogValuer` Go 1.21+. `os.LookupEnv` all versions.

---

## 9. Sensitive Data Protection

- **Detection:** Sensitive fields are returned in full, cached, placed in URLs, retained in logs, or transmitted without TLS. Review DTOs and `json` tags, not only database code.
- **Vulnerable pattern:**

```go
// ❌ BAD: full entity, including sensitive fields, returned to the client
func handler(w http.ResponseWriter, r *http.Request) {
    u, _ := store.Get(r.PathValue("id"))
    json.NewEncoder(w).Encode(u) // includes PasswordHash, SSN, InternalNotes
}
```

- **Secure alternative:**

```go
// ✅ GOOD: explicit response DTO and masking
type userResponse struct {
    ID    string `json:"id"`
    Email string `json:"email"`
    Card  string `json:"card_last4"`
}
w.Header().Set("Cache-Control", "no-store") // set before the first Write
json.NewEncoder(w).Encode(userResponse{
    ID: u.ID, Email: u.Email, Card: maskLast4(u.CardNumber),
})
```

- **Evidence requirements:** Data classification for the field; flow from storage to response or log; whether masking/encryption/TLS/no-store is applied; retention behavior.
- **False-positive prevention:** Do not flag public, non-sensitive fields. Do not flag masked values. Do not demand field-level encryption without evidence the data is classified sensitive and the threat model requires it.
- **Go version:** All versions. `net/http` `ResponseWriter.Header` and `json` tags stable across supported versions.

---

## 10. Authentication and Authorization

- **Detection:** A handler acts on a user-controlled object ID without an ownership check; an administrative route has no role check; identity comes from a client-set header or unsigned token; token verification is skipped or partial; authorization errors fall through to the success path.
- **Vulnerable pattern:**

```go
// ❌ BAD: any authenticated user can read any invoice by ID
func getInvoice(w http.ResponseWriter, r *http.Request) {
    inv, _ := store.Invoice(r.PathValue("id"))
    json.NewEncoder(w).Encode(inv) // no owner comparison
}

// ❌ BAD: identity from a client-controlled header
user := r.Header.Get("X-User-ID")

// ❌ BAD: token signature never verified
claims, _ := jwt.ParseUnverified(raw, &Claims{})
```

- **Secure alternative:**

```go
// ✅ GOOD: identity from verified context; ownership checked at the trusted layer
func getInvoice(w http.ResponseWriter, r *http.Request) {
    viewer, ok := auth.IdentityFromContext(r.Context())
    if !ok {
        http.Error(w, "unauthorized", http.StatusUnauthorized)
        return
    }
    inv, err := store.InvoiceForViewer(r.Context(), r.PathValue("id"), viewer.ID)
    if errors.Is(err, store.ErrNotFound) {
        http.Error(w, "not found", http.StatusNotFound) // avoid existence oracle
        return
    }
    if err != nil {
        http.Error(w, "internal error", http.StatusInternalServerError)
        return
    }
    json.NewEncoder(w).Encode(inv)
}

// ✅ GOOD: verify signature, algorithm allowlist, exp, aud, iss before trusting claims
token, err := jwt.ParseWithClaims(raw, &Claims{}, func(t *jwt.Token) (any, error) {
    if t.Method.Alg() != jwt.SigningMethodRS256.Alg() {
        return nil, fmt.Errorf("unexpected signing method")
    }
    return publicKey, nil
})
if err != nil || !token.Valid {
    http.Error(w, "unauthorized", http.StatusUnauthorized)
    return
}
```

- **Evidence requirements:** The route/middleware chain, the source of identity, the authorization predicate, the data access query, and the denial path for each decision.
- **False-positive prevention:** Do not flag a public endpoint that is intentionally unauthenticated. Do not flag a network-layer control as the only control when the application also exposes the endpoint directly. Do not flag `X-Forwarded-*` handling unless the value reaches a security decision and the proxy trust boundary is not enforced. Do not claim broken access control without showing the missing predicate and the affected object or function.
- **Go version:** `net/http.ServeMux` supports method and wildcard patterns on Go 1.22+ when extended matching is enabled. Check effective `httpmuxgo121` compatibility behavior. `Request.PathValue` is available on Go 1.22+ toolchains.

---

## 11. Security-Critical Error Handling

- **Detection:** A validation, signature, authorization, or policy error is swallowed and execution continues; a client-facing error contains internal detail; a security event produces no audit record; secret comparisons short-circuit.
- **Vulnerable pattern:**

```go
// ❌ BAD: fail-open; verification error still returns success
if err := verifySignature(raw, sig, key); err != nil {
    log.Print("signature check failed; continuing")
}
process(raw)

// ❌ BAD: internal detail returned to the client
http.Error(w, err.Error(), http.StatusInternalServerError)
```

- **Secure alternative:**

```go
// ✅ GOOD: deny by default, log internally, return a generic message
if err := verifySignature(raw, sig, key); err != nil {
    slog.Warn("signature verification failed", "err", err, "request_id", rid)
    http.Error(w, "invalid request", http.StatusBadRequest)
    return
}
process(raw)

// ✅ GOOD: generic client response, correlated with internal detail
slog.Error("database query failed", "err", err, "request_id", rid)
http.Error(w, "internal error", http.StatusInternalServerError)
```

- **Evidence requirements:** The error path that reaches a privileged action or client response; which errors are swallowed; what the client can observe; what is logged.
- **False-positive prevention:** Do not flag verbose errors in internal CLIs or debug builds where no untrusted party observes them. Do not require error wrapping here; that rule is owned by the correctness reference. Do not flag a generic client message when detailed internal logging exists.
- **Go version:** `log/slog` Go 1.21+; substitute the project logger on older versions. All other guidance version-independent.

---

## False Positive Prevention Checklist

- [ ] Apply the version gates above before reporting; state the `go.mod` directive when a gate matters.
- [ ] Treat scanner output from `gosec`, `govulncheck`, `gitleaks`, or `trivy` as supporting evidence, not proof; confirm reachability in code.
- [ ] Do not flag constants, closed enums, or signed internal configuration as untrusted input.
- [ ] Do not flag test fixtures or `httptest` servers unless the same pattern exists in production paths.
- [ ] Do not assign P0 solely from a vulnerability category; use exposure, exploitability, data, privileges, and business impact.
