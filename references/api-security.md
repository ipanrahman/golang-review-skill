---
description: Go-specific review checks for the OWASP API Security Top 10 2023, with framework-aware guidance for net/http, Chi, Echo, Gin, Fiber, and Beego.
scope: api
metadata:
  tags: [api-security, owasp-api-top-10, rest, http, authorization, mass-assignment]
---

# API Security Reference (Go)

Activate for HTTP handlers, middleware, and APIs. Many Go services use only `net/http`; framework-specific notes are optional and must not be assumed. Implementation detail belongs to [`security.md`](security.md); OWASP mapping belongs to [`owasp-security.md`](owasp-security.md).

## Standards and Versions

| Standard | Version used | Official reference |
| :--- | :--- | :--- |
| OWASP API Security Top 10 | 2023 | <https://owasp.org/www-project-api-security/> |
| OWASP ASVS | 5.0.0 | <https://asvs.owasp.org/> |
| Go net/http | current; version gates noted inline | <https://pkg.go.dev/net/http> |

ASVS IDs use the `v5.0.0-` prefix. Category names and numbers below follow API Top 10 2023.

## Framework-Neutral Baseline

Apply these before any framework-specific check:

- Identify the identity source. A value from `X-User-ID`, a query parameter, or an unsigned cookie is not an identity (`security.md` §10).
- Identify the object source. Every path/query ID is untrusted until authorized.
- Identify the binder. Automatic binding of request data into a domain struct enables mass assignment.
- Identify the serializer. Returning a database struct directly exposes fields the client should not see.
- Identify the client. `http.Client` with a user-supplied URL is SSRF, not a feature (`security.md` §4).
- Identify the limit. Request size, rate, timeout, and concurrency limits must exist somewhere in the chain.

## Framework Quick Reference

| Framework | Parameter read | Binding | Auth hook | Notes |
| :--- | :--- | :--- | :--- | :--- |
| `net/http` | `r.PathValue("id")` (Go 1.22+), `r.URL.Query().Get` | `json.NewDecoder(r.Body).Decode(&dto)` | wrapper handler or middleware | `ServeMux` method patterns Go 1.22+; use `http.MaxBytesReader`. |
| Chi | `chi.URLParam(r, "id")` | manual decode | `r.Use(...)` middleware | Router-level middleware applies to mounted subrouters; verify route registration order. |
| Echo | `c.Param("id")` | `c.Bind(&dto)` binds path, query, and body | `e.Use(...)` or per-route middleware | Prefer `c.BindBody` when body-only binding is intended. |
| Gin | `c.Param("id")` | `c.ShouldBindJSON(&dto)` or `c.ShouldBind(&dto)` | `r.Use(...)` middleware | `ShouldBind*` returns errors to the handler; `Bind*` writes a 400 automatically. |
| Fiber | `c.Params("id")` | `c.BodyParser(&dto)` (body), `c.Bind(&dto)` (body + params + query + cookies + headers) | `app.Use(...)` middleware | Prefer `BodyParser` and explicit `QueryParser` to limit binding surface. |
| Beego | `ctx.Input.Param(":id")`, `ctx.Input.Query("x")` | `ctx.Bind(&dto)` (automatic parameter binding) | `Prepare()` or `beego.InsertFilter` | Automatic binding into a controller struct is a mass-assignment risk; bind to a request DTO. |

Framework APIs change between major versions. Confirm the version in `go.mod` before applying a framework-specific rule.

---

## API1:2023 Broken Object Level Authorization

- **Detection:** A handler fetches an object using a client-supplied ID and returns or mutates it without comparing ownership, tenancy, or policy to the authenticated subject.
- **Go-specific checks:** Verify the predicate at the storage or service layer (`Where id = ? AND owner_id = ?`), not only in middleware. Return 404 rather than 403 when revealing existence is undesirable. Check IDs from path, query, body, and header alike.
- **Evidence:** Route, parameter source, query predicate, identity source, and a concrete cross-user request that succeeds.
- **False positives:** Public resources; objects genuinely shared by policy; IDs that are server-generated and non-enumerable with a separate authorization decision already proven.
- **Mappings:** ASVS v5.0.0-8.2.2, v5.0.0-8.3.1; CWE-639, CWE-862, CWE-863.
- **Implementation detail:** [`security.md`](security.md) §10.

## API2:2023 Broken Authentication

- **Detection:** Token signature not verified; `ParseUnverified` used; algorithm allowlist missing; `exp`/`nbf`/`aud`/`iss` ignored; session token in a URL; hardcoded signing key; authentication middleware registered after the protected route.
- **Go-specific checks:** In `net/http`, middleware must wrap the handler, not be called and discarded. In Chi/Gin/Echo/Fiber, confirm `Use` is applied to the group that owns the route. Verify claims before populating request context. Rotate tokens on re-authentication and terminate sessions server-side.
- **Evidence:** Verification call and its error branch, claim checks, middleware registration, and session lifecycle.
- **False positives:** Signed internal service tokens with verified audience; test-only fake authenticators excluded from production builds.
- **Mappings:** ASVS v5.0.0-9.1.1, v5.0.0-9.1.2, v5.0.0-9.2.1, v5.0.0-9.2.3, v5.0.0-6.8.2; CWE-287, CWE-347, CWE-613.
- **Implementation detail:** [`security.md`](security.md) §7, §10.

## API3:2023 Broken Object Property Level Authorization

- **Detection:** Response serializes a full database/model struct; request binder writes directly into that same struct; field-level read or write permissions are not enforced.
- **Go-specific checks:** Use separate request and response DTOs with explicit `json` tags. Reject or ignore unknown fields (`json.Decoder.DisallowUnknownFields`, framework validator rules). For Echo `c.Bind`, Gin `ShouldBind`, Fiber `c.Bind`, and Beego `ctx.Bind`, verify the binder's full source set; prefer body-only binders and explicit field allowlists.
- **Vulnerable pattern:**

```go
// ❌ BAD: same struct is bound from the request and serialized back
var u User
json.NewDecoder(r.Body).Decode(&u) // client can set Role, IsAdmin
store.Save(u)
json.NewEncoder(w).Encode(u)       // exposes PasswordHash, InternalNotes

// ✅ GOOD: separate DTOs with explicit fields
var in updateProfileRequest
dec := json.NewDecoder(r.Body)
dec.DisallowUnknownFields()
if err := dec.Decode(&in); err != nil { /* 400 */ }
u, err := store.UpdateProfile(ctx, viewer.ID, in.DisplayName)
```

- **Evidence:** Binder target type, serializer target type, the fields omitted by each, and a request that changes or reads a forbidden field.
- **False positives:** DTOs that enumerate only permitted fields; read-only fields with `json:"-"`; framework binders configured to bind body only and validated against a DTO.
- **Mappings:** ASVS v5.0.0-8.2.3, v5.0.0-15.3.1, v5.0.0-15.3.3; CWE-915, CWE-213, CWE-862.
- **Implementation detail:** [`security.md`](security.md) §9.

## API4:2023 Unrestricted Resource Consumption

- **Detection:** No limit on request body size, pagination, query depth, result count, upload size, rate, or outbound call retries; expensive work runs synchronously without a timeout.
- **Go-specific checks:** Apply `http.MaxBytesReader`, bounded `Limit`/`Offset` values, `context.WithTimeout`, worker/concurrency caps, and rate limiting before expensive work. Check that decompression has an uncompressed-size cap. For GraphQL, enforce depth and cost limits and disable introspection in production.
- **Evidence:** The unbounded parameter, the cost it drives, and the missing or insufficient cap.
- **False positives:** Limits enforced by a verified gateway or middleware in the same trust boundary; internal endpoints with no untrusted callers.
- **Mappings:** ASVS v5.0.0-2.4.1, v5.0.0-4.3.1, v5.0.0-13.1.3, v5.0.0-15.1.3; CWE-400, CWE-770, CWE-799.
- **Implementation detail:** Resource lifecycle checks are owned by [`performance-and-resource-management.md`](performance-and-resource-management.md).

## API5:2023 Broken Function Level Authorization

- **Detection:** Administrative or privileged routes lack a role/permission check; HTTP method trust is assumed; a group middleware is skipped for one handler.
- **Go-specific checks:** Enforce authorization per handler or per router group, not only at the UI. With Go 1.22+ extended matching enabled, register method-specific patterns (`"DELETE /admin/users/{id}"`); with legacy matching validate `r.Method` explicitly. Do not infer privilege from `Referer` or origin alone.
- **Evidence:** Route table, middleware chain, role predicate, and a concrete lower-privileged request that reaches the handler.
- **False positives:** Routes intentionally public and documented as such; privileged access guaranteed by a verified mTLS identity with application-layer mapping.
- **Mappings:** ASVS v5.0.0-8.2.1, v5.0.0-8.3.1; CWE-862, CWE-863, CWE-306.
- **Implementation detail:** [`security.md`](security.md) §10.

## API6:2023 Unrestricted Access to Sensitive Business Flows

- **Detection:** A valuable flow (checkout, ticket purchase, comment posting, OTP request, password reset) can be automated without anti-automation, per-user limits, or multi-step state enforcement.
- **Go-specific checks:** Enforce server-side step order with server-held state; apply per-account and per-IP rate limits; add idempotency keys for purchase-like operations; require step-up or multi-party approval for high-value transfers.
- **Evidence:** Flow state location (client vs server), limit implementation, and a replay or out-of-order request path.
- **False positives:** Idempotent, low-value actions with verified gateway rate limits; flows where business owners explicitly accept automation.
- **Mappings:** ASVS v5.0.0-2.3.1, v5.0.0-2.3.2, v5.0.0-2.3.5, v5.0.0-2.4.1; CWE-799, CWE-841, CWE-840.
- **Implementation detail:** [`owasp-security.md`](owasp-security.md) A06.

## API7:2023 Server Side Request Forgery

- **Detection:** Handler accepts a URL, host, webhook, image source, or callback and the server fetches it. Redirects or DNS rebinding can bypass a one-time host check.
- **Go-specific checks:** Allowlist schemes and destinations, validate resolved IPs at dial time, cap redirects and revalidate each hop, and block internal and metadata ranges. Do not rely on string suffix checks of hostnames.
- **Evidence:** Untrusted URL source, client/transport configuration, validation point, and a concrete internal destination reachable.
- **False positives:** Destinations fixed in signed configuration; test-only `httptest` servers.
- **Mappings:** ASVS v5.0.0-1.3.6, v5.0.0-13.2.4; CWE-918.
- **Implementation detail:** [`security.md`](security.md) §4.

## API8:2023 Security Misconfiguration

- **Detection:** Debug endpoints, `pprof`, verbose errors, permissive CORS, missing TLS, missing security headers, exposed docs, or default credentials in production configuration.
- **Go-specific checks:** Register diagnostics only in development builds; set CORS origins explicitly; set `Content-Type` and `nosniff`; set server timeouts; disable directory listings and static file serving from writable directories.
- **Version gate:** `net/http.ServeMux` pattern behavior changed in Go 1.22; verify route matching against the effective toolchain and `httpmuxgo121` compatibility setting before reporting method or wildcard bypasses.
- **Evidence:** Config or registration line, production reachability, and the resulting exposure.
- **False positives:** Diagnostics bound to loopback with verified network isolation; test configurations not shipped to production.
- **Mappings:** ASVS v5.0.0-13.4.2, v5.0.0-13.4.5, v5.0.0-3.4.2, v5.0.0-3.4.3, v5.0.0-12.1.1; CWE-16, CWE-693, CWE-1188.
- **Implementation detail:** [`owasp-security.md`](owasp-security.md) A02; [`performance-and-resource-management.md`](performance-and-resource-management.md) §6.

## API9:2023 Improper Inventory Management

- **Detection:** Deprecated or unversioned endpoints remain reachable; internal or debug APIs share a public host; shadow endpoints exist in old handlers; no route inventory exists.
- **Go-specific checks:** Compare registered routes against documented API inventory. Look for multiple router registrations, legacy handlers, and catch-all patterns. Check version prefixes and removal of deprecated versions. Verify that odd methods (`TRACE`, `OPTIONS`) are not served unintentionally.
- **Evidence:** Route registration sites, deployed version manifest, and an undocumented reachable route.
- **False positives:** Internal-only listeners verified by network policy and host binding; documented compatibility endpoints with a removal plan.
- **Mappings:** ASVS v5.0.0-4.1.4 (unused methods), v5.0.0-13.4.5 (exposed documentation/monitoring); CWE-200.
- **Implementation detail:** None. This check is inventory-level, not code-level.

## API10:2023 Unsafe Consumption of APIs

- **Detection:** Responses from third-party APIs are trusted without validation, size limits, TLS verification, or schema checks; errors from upstream services are returned verbatim to clients.
- **Go-specific checks:** Parse into concrete structs with limits and validation; keep TLS verification enabled; cap response bodies and redirects; treat upstream error bodies as untrusted; do not spread upstream JSON into privileged state. Apply the same SSRF controls as API7 when the upstream URL is influenced by a client.
- **Evidence:** Third-party client construction, response handling, and the path from upstream data to a security decision or client response.
- **False positives:** Trusted, signed responses with verified integrity and a fixed schema.
- **Mappings:** ASVS v5.0.0-12.3.2 (certificate validation), v5.0.0-13.2.4 (outbound allowlist), v5.0.0-2.2.1 (input validation); CWE-20, CWE-295, CWE-345.
- **Implementation detail:** [`security.md`](security.md) §4, §6, §7.

---

## False Positive Prevention Checklist

- [ ] Do not assume a framework is present; confirm imports and version in `go.mod`.
- [ ] Do not claim broken authorization from a missing check alone; show that an untrusted subject reaches the object or function.
- [ ] Do not flag mass assignment when binder targets are validated DTOs with explicit fields.
- [ ] Do not attribute a gateway-enforced limit to application code, or vice versa; name the layer that owns the control.
- [ ] Do not report the same issue under both API and OWASP application categories in one report; map it once and reference the other category in the finding.
