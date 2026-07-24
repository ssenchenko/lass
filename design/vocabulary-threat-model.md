# LASS Vocabulary — Threat Model

**Scope:** Full system — the Phase-1 vocabulary feature architecture as defined in the high-level design
**Methodology:** STRIDE
**Architecture Reference:** `design/vocabulary-high-level-design.md`
**Requirements Reference:** `design/vocabulary-requirements.md`, `design/general-requirements.md`
**Low-Level Design Reference:** not yet available (this threat model is an input to it)
**API Model Reference:** `design/vocabulary-api-model.md`

---

## 1. Overview

This threat model analyzes the LASS vocabulary feature: an internet-facing web app (a thin SvelteKit
BFF) plus a Go **Vocabulary API** on Cloud Run that owns all capabilities and invariants, backed by
Firebase Authentication, Cloud Firestore, and Firebase Storage. The security-shaping characteristics
are: **every request is authenticated** with a Firebase ID token and an App Check token verified at the
API edge; **all data access is scoped per learner `uid`**; clients **never touch Firestore or Storage
directly** (except out-of-band media transfer via signed URLs); and the web client keeps tokens **off
browser JS** behind an HttpOnly session cookie via a Backend-for-Frontend.

The dominant risks for this system are **cross-tenant data access** (one learner reaching another's
vocabulary), **session/token theft** (chiefly via web XSS, since the token is otherwise off-JS; the web
session is now a **stateless KMS-signed cookie**, so forging one requires misuse of the BFF's KMS signing
key rather than guessing a secret), **cost/abuse denial of service** (Cloud Run scales, so abuse becomes a
billing event), and **compromise of the highly-privileged API service account** (which can read every
learner's data). The architecture addresses most of these well. The web-session hardening gaps (CSRF/CSP)
are now **specified in the LLD (§7.4)**; per-tenant **rate limiting is deferred to a platform capability**
(not built in v1); and the two remaining focus areas are the **session-signing KMS key as a new trust
anchor** (least-privilege IAM + audit) and CI/CD + service-account least-privilege.

**Threat-environment assumptions:** internet-facing; adversaries are opportunistic attackers, curious
or malicious *users* attempting horizontal access, and cost-abuse bots — **not** nation-state actors or
a malicious insider (single-maintainer POC; the GCP/Firebase control plane is trusted). Data is
**personal but low-sensitivity** (private vocabulary, media, and the account email). **GDPR compliance
is a design goal:** data minimization, right to erasure (US-28), access/portability (US-29), and
data-residency intent (NFR-13) are addressed in the requirements and HLD; this model analyzes the new
erasure/export surfaces (T-25/T-26) and the erasure-vs-backups completeness concern (§5.3.8).

---

## 2. System Context

LASS is a browser-based, cloud-backed language-learning app; this feature covers building and managing
vocabulary (meanings, translations, connections, find-or-link, browse/search). Two deployed services
(SvelteKit web/BFF on Firebase App Hosting; Go Vocabulary API on Cloud Run) run in **`us-central1`**
(project `learning-assistant-poc`), with managed Firebase Authentication (passwordless email-link),
Firestore (single-region `us-central1`), and Firebase Storage. External interfaces:

- **Browser → BFF** over HTTPS (HttpOnly session cookie).
- **Browser/mobile → Firebase Authentication** for sign-in (ID token issuance).
- **BFF (and future mobile/desktop) → Vocabulary API** over HTTPS with a bearer ID token + App Check token.
- **Browser → Firebase Storage** directly, out-of-band, via short-lived signed URLs for media bytes.
- **CI/CD (GitHub Actions) → GCP** for build/deploy via Workload Identity Federation (no static keys).

Trust posture (HLD §7.2): the **Cloud Run API edge is the trust boundary**. Clients are untrusted; the
API's service account is the only principal on the data plane; Firestore security rules deny direct
client access as a second layer.

---

## 3. Trust Boundaries

### 3.1 Trust Boundary Diagram

```mermaid
flowchart TB
    subgraph untrusted["Untrusted - browser, mobile, network"]
        Browser["Web browser - SvelteKit UI and JS"]
        Mobile["Future mobile or desktop client"]
    end

    subgraph google["Google-managed identity and attestation"]
        Auth["Firebase Authentication"]
        AppCheckP["App Check attestation - reCAPTCHA, Play Integrity, App Attest"]
    end

    subgraph webtier["Web tier - our code on App Hosting"]
        BFF["SvelteKit BFF - stateless KMS-signed session and proxy"]
    end

    subgraph apitier["Trusted - Vocabulary API on Cloud Run"]
        Verify["Verify ID token and App Check"]
        Domain["Capabilities and invariants"]
        Signer["Media signed-URL minting"]
    end

    subgraph dataplane["Trusted data plane - Google-managed"]
        FS[("Cloud Firestore")]
        ST[("Firebase Storage")]
    end

    subgraph platform["Platform and pipeline"]
        SM["Secret Manager"]
        AR["Artifact Registry"]
        CICD["GitHub Actions - WIF"]
    end

    Browser -- "TB1 HTTPS cookie" --> BFF
    Browser -- "TB2 sign in" --> Auth
    Mobile -- "TB2 sign in" --> Auth
    Browser -- "TB2 attestation" --> AppCheckP
    BFF -- "TB3 bearer token and App Check" --> Verify
    Mobile -- "TB3 bearer token and App Check" --> Verify
    Verify --> Domain
    Domain --> Signer
    Domain -- "TB4 service account" --> FS
    Signer -- "TB5 owner-checked URL" --> ST
    Browser -- "TB6 out-of-band signed URL" --> ST
    Verify -- "TB8 verify keys" --> Auth
    Domain -- "TB8 read secrets" --> SM
    CICD -- "TB7 deploy" --> AR
    CICD -- "TB7 deploy" --> Domain
```

*Learner-A-vs-learner-B (TB-9) is a logical boundary inside the API/data plane, not drawable as a zone;
it is enforced by per-`uid` scoping and per-account subcollections and analyzed in §5.3.6 and §6.2.*

### 3.2 Trust Boundary Inventory

| Boundary | From Zone | To Zone | Crossing Flows | Notes |
|----------|-----------|---------|----------------|-------|
| TB-1 | Untrusted (browser) | Web tier (BFF) | DF-2, DF-3 | Internet-facing; HttpOnly session cookie; HTTPS |
| TB-2 | Untrusted (client) | Google identity/attestation | DF-1 | Sign-in + App Check attestation; Google-managed |
| TB-3 | Web tier (BFF) / future mobile | Trusted API edge | DF-3, DF-4 | **The primary trust boundary**; bearer ID token + App Check, verified per request. **In v1 the API is internal (BFF-only via VPC, M-29)**; the future direct-mobile path makes it public and adds a Cloud Armor front |
| TB-4 | Trusted API | Data plane (Firestore) | DF-5 | API service account only; ADC; rules deny clients |
| TB-5 | Trusted API | Data plane (Storage) | DF-6 | Signed-URL minting after ownership check |
| TB-6 | Untrusted (browser) | Data plane (Storage) | DF-7 | **Out-of-band**; bypasses the API edge; signed URL is the only control |
| TB-7 | Pipeline (CI/CD) | Production (Cloud Run, AR) | DF-9 | GitHub Actions via WIF; no static keys |
| TB-8 | Trusted API | Platform (Secret Manager, Google keys) | DF-8, DF-10 | Token-verification keys; runtime secrets |
| TB-9 | Tenant A | Tenant B | DF-5 (logical) | Per-`uid` isolation; structural via subcollections |

---

## 4. Data Flow Analysis

### 4.1 Data Flow Inventory

| Flow ID | Description | Source | Destination | Data Content | Transport | Crosses | Sensitivity |
|---------|-------------|--------|-------------|--------------|-----------|---------|-------------|
| DF-1 | Passwordless sign-in | Browser/mobile | Firebase Auth | Email address, one-time link, ID token | HTTPS | TB-2 | High (auth) |
| DF-2 | Establish web session | Browser | BFF | ID token → HttpOnly cookie | HTTPS | TB-1 | High |
| DF-3 | Vocabulary request (web) | Browser → BFF → API | Vocabulary API | Vocab content, ids, tokens | HTTPS | TB-1, TB-3 | Medium |
| DF-4 | Vocabulary request (mobile) | Mobile client | Vocabulary API | Vocab content, ids, tokens | HTTPS | TB-3 | Medium |
| DF-5 | Persist/read records | Vocabulary API | Firestore | Meanings, translations, connections, notes | TLS (ADC) | TB-4, TB-9 | High |
| DF-6 | Mint signed URL | Vocabulary API | Storage | Signed URL grant (path, content-type, size, TTL) | TLS | TB-5 | Medium |
| DF-7 | Media bytes transfer | Browser | Storage | Picture/audio binaries | HTTPS (signed URL) | TB-6 | Medium |
| DF-8 | Token/App Check verify | Vocabulary API | Firebase/Google keys | Public keys, verification | TLS | TB-8 | Low |
| DF-9 | Build and deploy | GitHub Actions | Artifact Registry, Cloud Run | Container image, deploy | TLS (WIF) | TB-7 | High |
| DF-10 | Read runtime secrets | Vocabulary API | Secret Manager | Secret values | TLS (ADC) | TB-8 | High |

### 4.2 Data Flow Diagrams

**Sign-in and authenticated request (web path):**

```mermaid
sequenceDiagram
    participant B as Browser
    participant Auth as Firebase Auth
    participant AC as App Check
    participant BFF as SvelteKit BFF
    participant API as Vocabulary API
    participant FS as Firestore

    B->>Auth: Request email sign-in link
    Auth-->>B: One-time link by email, then ID token
    B->>BFF: Post ID token to establish session
    BFF-->>B: HttpOnly session cookie
    B->>AC: Obtain App Check token
    B->>BFF: Vocab request, cookie plus App Check token
    BFF->>API: Forward request, bearer ID token plus App Check token
    Note over API: Fail closed - verify ID token and App Check before any data access
    API->>API: Derive learner uid
    API->>FS: Query scoped to uid subtree
    FS-->>API: Records for this learner only
    API-->>BFF: Response
    BFF-->>B: Response
```

**Out-of-band media transfer (bypasses the API edge):**

```mermaid
sequenceDiagram
    participant B as Browser
    participant API as Vocabulary API
    participant ST as Firebase Storage

    B->>API: Request upload URL, kind and content type, with token
    Note over API: Check ownership, bake path plus content-type plus max-size plus TTL into signature
    API-->>B: Signed upload URL and mediaRef
    B->>ST: PUT bytes directly to signed URL
    Note over ST: Storage rejects mismatched content-type or oversize
    B->>API: Set mediaRef on the entity, with token
```

---

## 5. Threat Analysis

### 5.1 Risk Rating Framework

**Likelihood:** 1 (Low) / 2 (Medium) / 3 (High) — **Impact:** 1 (Low) / 2 (Medium) / 3 (High) —
**Risk = Likelihood x Impact:**

| Score | Rating |
|-------|--------|
| 1-2 | Low |
| 3-4 | Medium |
| 6 | High |
| 9 | Critical |

### 5.2 Threat Summary

| Threat ID | STRIDE | Subject | Threat | L | I | Risk | Mitigation | Residual |
|-----------|--------|---------|--------|---|---|------|------------|----------|
| T-1 | Spoofing | DF-1 | Forge/replay a Firebase ID token | 1 | 3 | Medium | M-1 | Low |
| T-2 | Spoofing | DF-1 | Email-link interception → account takeover | 1 | 3 | Medium | M-2 | Medium |
| T-3 | Spoofing | TB-3 | Bot/script impersonates the genuine app | 2 | 2 | Medium | M-3 | Medium |
| T-4 | Spoofing | DF-2/DF-3 | Stolen session cookie/token replay | 2 | 3 | High | M-4, M-14 | Medium |
| T-5 | Tampering | TB-1/TB-3 | MITM alters request/response in transit | 1 | 2 | Low | M-5 | Low |
| T-6 | Tampering | DF-3/DF-5 | IDOR: submit another learner's id to modify data | 2 | 3 | High | M-6 | Low |
| T-7 | Tampering | TB-6 | Alter signed URL to write elsewhere/oversize | 1 | 2 | Low | M-7 | Low |
| T-8 | Tampering | DF-9 | Malicious dependency or container image | 1 | 3 | Medium | M-8 | Medium |
| T-9 | Repudiation | DF-5 | Learner denies an action; weak audit trail | 1 | 1 | Low | M-9 | Low |
| T-10 | Info Disclosure | TB-9/DF-5 | Cross-tenant read: learner A reads B | 2 | 3 | High | M-6, M-10 | Low |
| T-11 | Info Disclosure | TB-6/DF-7 | Signed read URL leaks (logged/shared/cached) | 2 | 2 | Medium | M-11 | Medium |
| T-12 | Info Disclosure | TB-4/TB-6 | Misconfig: public bucket or rules not deployed | 2 | 3 | High | M-12 | Medium |
| T-13 | Info Disclosure | DF-5 | Sensitive content/secrets in logs or error bodies | 1 | 2 | Low | M-13 | Low |
| T-14 | DoS | TB-1 | Unauthenticated flood → cost and availability | 2 | 2 | Medium | M-27, M-29, M-3, M-15 | Low |
| T-27 | DoS | TB-1 | Volumetric DDoS degrades availability | 2 | 2 | Medium | M-27, M-29 | Low |
| T-15 | DoS | DF-5 | Authenticated abuse → Firestore/egress billing blowout | 2 | 2 | Medium | M-15 | Medium |
| T-16 | DoS | DF-1 | Sign-in email bombing a victim address | 1 | 2 | Low | M-16 | Low |
| T-17 | DoS | DF-7/DF-3 | Oversized upload or unbounded response | 1 | 1 | Low | M-7, M-17 | Low |
| T-18 | EoP | DF-3/DF-5 | Horizontal escalation (see T-6/T-10) | 2 | 3 | High | M-6, M-10 | Low |
| T-19 | EoP | TB-4 | API service-account compromise → all-tenant data | 1 | 3 | Medium | M-18, M-19 | Medium |
| T-20 | EoP | TB-7 | CI/CD compromise → malicious deploy | 1 | 3 | Medium | M-8, M-20 | Medium |
| T-21 | Tampering | TB-1 | CSRF: state-changing request via the session cookie | 2 | 2 | Medium | M-21 | Low |
| T-22 | EoP | TB-1 | Web XSS → session riding (defeats HttpOnly) | 2 | 3 | High | M-22 | Medium |
| T-23 | Spoofing | DF-2 | Stolen session valid until expiry (~30m cookie); global revocation via `epoch` | 1 | 2 | Low | M-14, M-30 (accept) | Low |
| T-24 | Info Disclosure | TB-3 | App Check debug token / emulator bypass reaches prod | 1 | 2 | Low | M-23 | Low |
| T-25 | Info Disclosure | OP-15 | Stolen session bulk-exfiltrates the whole vocabulary in one export call | 2 | 2 | Medium | M-6, M-24 (deferred) | Medium |
| T-26 | Tampering/DoS | OP-16 | Malicious erasure of the learner's data via a ridden session or CSRF | 2 | 3 | High | M-21, M-25, M-24 (deferred) | Medium |
| T-28 | Spoofing/EoP | TB-1 | Forged session cookie via misuse of the BFF's KMS signing key → impersonate any `uid` | 1 | 3 | Medium | M-30 | Low |

### 5.3 Detailed Threat Analysis

#### 5.3.1 Sign-in & Firebase Authentication (TB-2, DF-1)

**Subject:** Passwordless email-link sign-in and ID-token issuance. **Relevant Flows:** DF-1, DF-2.

| STRIDE | Threat | L | I | Risk | Mitigation | Residual |
|--------|--------|---|---|------|------------|----------|
| **Spoofing** | T-1: forged/replayed ID token to impersonate a learner | 1 | 3 | Medium | M-1: Admin SDK `verifyIdToken` (signature vs Google public keys, iss/aud/exp); 1h expiry (HLD §6.4/§7.1) | Low |
| **Spoofing** | T-2: link interception or inbox access → account takeover | 1 | 3 | Medium | M-2: single-use, expiring links (NFR-11), TLS, Firebase cross-device email re-confirm; email security is outside the boundary | Medium |
| **Tampering** | Modify the sign-in link/token | 1 | 3 | Medium | Signed token; single-use link; TLS (folds into M-1/M-2) | Low |
| **Repudiation** | N/A — sign-in events are logged by Firebase Auth; per-user linkage is inherent to the account | — | — | — | Firebase Auth audit logs | — |
| **Info Disclosure** | Account-existence enumeration via sign-in | 1 | 1 | Low | Email-link creates-or-signs-in without revealing prior existence; no distinct "no such user" path | Low |
| **DoS** | T-16: email bombing a victim address | 1 | 2 | Low | M-16: Firebase per-project/per-email quotas; reCAPTCHA on Auth | Low |
| **EoP** | N/A — sign-in grants only the learner's own scope; no role elevation exists | — | — | — | No admin role (see §6.2) | — |

#### 5.3.2 Browser ↔ BFF: web session (TB-1, DF-2/DF-3)

**Subject:** The SvelteKit BFF and its **stateless, KMS-signed session cookie** (no server-side store; the
cookie carries KMS-signed claims + a KMS-encrypted refresh token — LLD §7.4). The browser holds only an
HttpOnly cookie it can neither read nor decrypt.

| STRIDE | Threat | L | I | Risk | Mitigation | Residual |
|--------|--------|---|---|------|------------|----------|
| **Spoofing** | T-4: stolen session cookie replayed | 2 | 3 | High | M-4: HttpOnly + Secure cookie, TLS, token off browser JS; the cookie is a **short-lived** (~30m) signed session and the refresh token in it is **KMS-encrypted** — theft yields a bounded session, **not** the durable refresh credential (LLD §7.4); M-14: expiry bounds the window | Medium |
| **Spoofing/EoP** | T-28: forged session cookie — misuse of the BFF's **KMS signing key** mints a valid cookie for **any** `uid` | 1 | 3 | Medium | M-30: least-privilege KMS IAM (BFF SA may `sign`/`decrypt` only — no key export/admin), key material never leaves KMS, **Cloud Audit Logs** on all KMS ops; verification pins the expected key resource | Low |
| **Tampering** | T-21: CSRF — cross-site state-changing request rides the cookie | 2 | 2 | Medium | M-21: `SameSite` cookie + required custom `X-Firebase-AppCheck` header (CORS-gated) + anti-CSRF token — **specified in LLD §7.4** | Low |
| **Repudiation** | Learner disputes a change made from their browser | 1 | 1 | Low | M-9: structured logs keyed by `uid` + `request_id` (HLD §8.5) | Low |
| **Info Disclosure** | T-22: XSS exfiltrates data or rides the session | 2 | 3 | High | M-22: SvelteKit auto-escaping + strict **CSP** — **specified in LLD §7.4** | Medium |
| **DoS** | Flood the BFF | 2 | 2 | Medium | App Hosting/Cloud Run autoscale; edge L3/L4 DDoS + App Check + BFF throttle (M-27) — per-tenant API rate limiting is deferred (M-15) | Medium |
| **EoP** | T-22 continued: XSS acts with the learner's authority (defeats HttpOnly) | 2 | 3 | High | M-22 (CSP) is the primary control; token being off-JS limits theft but not session-riding | Medium |

#### 5.3.3 Client ↔ Vocabulary API edge (TB-3, DF-3/DF-4)

**Subject:** The primary trust boundary — every request verified here (fail-closed).

| STRIDE | Threat | L | I | Risk | Mitigation | Residual |
|--------|--------|---|---|------|------------|----------|
| **Spoofing** | T-3: script/bot poses as the genuine app | 2 | 2 | Medium | M-3: App Check verified with the Admin SDK, both tokens required (HLD §7.5) | Medium (score-based) |
| **Tampering** | T-5: alter payload in transit | 1 | 2 | Low | M-5: TLS on all hops | Low |
| **Repudiation** | Caller denies an API action | 1 | 1 | Low | M-9: `request_id` + `uid` structured logging; `traceparent` propagation (HLD §8.5, API §12) | Low |
| **Info Disclosure** | T-13: verbose errors/stack traces leak internals | 1 | 2 | Low | M-13: stable error `code` + non-sensitive `message`; no vocab content logged (API §5, §12) | Low |
| **DoS** | T-14/T-27: request flood or volumetric DDoS → cost + latency | 2 | 2 | Medium | **M-29: the API is internal in v1** (not internet-facing); **M-27: App Hosting edge** absorbs L3/L4 DDoS on the browser surface + BFF/App-Check L7 throttle (HLD §7.7). The per-tenant cost throttle (M-15) is **deferred** to the platform limiter — residual cost exposure accepted (§8) | Low |
| **EoP** | T-6/T-18: reference another learner's resource id | 2 | 3 | High | M-6: per-`uid` scoping; non-owned id → `RESOURCE_NOT_FOUND` (API §4.2) | Low |

#### 5.3.4 Vocabulary API ↔ Firestore (TB-4, DF-5)

**Subject:** The record data store; reachable only by the API service account.

| STRIDE | Threat | L | I | Risk | Mitigation | Residual |
|--------|--------|---|---|------|------------|----------|
| **Spoofing** | Impersonate the API to Firestore | 1 | 3 | Medium | ADC-attached service account, no key files (HLD §8); Google IAM | Low |
| **Tampering** | Direct client writes bypassing invariants | 1 | 3 | Medium | M-10: rules deny direct client access; only the SA writes; invariants in transactions (HLD §6.5/§6.6) | Low |
| **Repudiation** | N/A — all writes carry the `uid` and run server-side under logging | — | — | — | M-9 | — |
| **Info Disclosure** | T-10/T-12: cross-tenant read; or misconfigured rules expose data | 2 | 3 | High | M-6, M-10 (per-`uid` + subcollection structural isolation); M-12: verify deny-all rules deployed via IaC | Medium |
| **DoS** | T-15: expensive queries / write contention → billing + latency | 2 | 2 | Medium | M-15: per-`uid` rate limits/quotas (deferred); indexed queries; per-account subtrees limit blast radius | Medium |
| **EoP** | T-19: a compromised API (RCE/SSRF) uses the SA to read every learner | 1 | 3 | Medium | M-18: least-privilege SA (Firestore/Storage only); M-19: input validation, memory-safe patterns, no arbitrary outbound fetch in v1 | Medium |

#### 5.3.5 Media: signed-URL transfer (TB-5/TB-6, DF-6/DF-7)

**Subject:** Out-of-band upload/download between the browser and Storage — **bypasses the API edge**.

| STRIDE | Threat | L | I | Risk | Mitigation | Residual |
|--------|--------|---|---|------|------------|----------|
| **Spoofing** | Use a URL minted for another learner's path | 1 | 2 | Low | M-7: URL binds a per-learner path; ownership checked at mint (HLD §6.8) | Low |
| **Tampering** | T-7: alter the URL to change path/size/type | 1 | 2 | Low | M-7: signature covers path + content-type + max-size + TTL; Storage rejects mismatch (API OP-13) | Low |
| **Repudiation** | N/A — mint events carry `uid` + `request_id` | — | — | — | M-9 | — |
| **Info Disclosure** | T-11: a signed read URL leaks and is replayed until expiry | 2 | 2 | Medium | M-11: short TTL; URLs not logged/cached; mint only after owner check | Medium |
| **DoS** | T-17: oversized or repeated uploads | 1 | 1 | Low | M-7 (max-size condition); M-17: allow-list + size caps (API OP-13) | Low |
| **EoP** | Uploaded content executed | 1 | 2 | Low | Binaries served from a data bucket, never executed; format allow-list + decode-failure-as-handled-error (HLD §7.4) | Low |

#### 5.3.6 Tenant isolation (TB-9, DF-5)

**Subject:** Learner-A-vs-learner-B — the highest-value boundary for a multi-user store. See also §6.2.

| STRIDE | Threat | L | I | Risk | Mitigation | Residual |
|--------|--------|---|---|------|------------|----------|
| **Spoofing** | Assume another learner's `uid` | 1 | 3 | Medium | M-1: `uid` derived only from the verified token, never client-supplied | Low |
| **Tampering** | T-6: cross-tenant write via an id in the body | 2 | 3 | High | M-6: every id resolved within `learners/{uid}` subtree; non-owned → NOT_FOUND | Low |
| **Repudiation** | N/A | — | — | — | M-9 | — |
| **Info Disclosure** | T-10: cross-tenant read | 2 | 3 | High | M-10: structural isolation — queries physically cannot cross accounts (HLD §4.3); + M-6 | Low |
| **DoS** | One tenant degrades another | 1 | 2 | Low | Per-account subtrees; M-15 per-`uid` limits (deferred) | Low |
| **EoP** | Horizontal escalation (= T-6/T-10) | 2 | 3 | High | M-6, M-10 | Low |

#### 5.3.7 CI/CD → Production (TB-7, DF-9)

**Subject:** The pipeline-to-production boundary; a classic high-impact target.

| STRIDE | Threat | L | I | Risk | Mitigation | Residual |
|--------|--------|---|---|------|------------|----------|
| **Spoofing** | Forge deploy identity | 1 | 3 | Medium | M-20: Workload Identity Federation — short-lived, no static keys (HLD §9) | Low |
| **Tampering** | T-8: inject a malicious dependency or image | 1 | 3 | Medium | M-8: dependency + container scanning, pinned action SHAs — **design change (CI)** | Medium |
| **Repudiation** | Deny a deploy | 1 | 1 | Low | GitHub Actions run logs; commit provenance | Low |
| **Info Disclosure** | Leak secrets in CI logs | 1 | 2 | Low | Secrets in Secret Manager, not CI vars; masked logs (HLD §8) | Low |
| **DoS** | Break the pipeline | 1 | 1 | Low | Not production-facing; folds into ops | Low |
| **EoP** | T-20: compromised pipeline deploys attacker code → full compromise | 1 | 3 | Medium | M-20: branch protection, least-privilege deploy SA (the **CI SA-split** follow-up, HLD §8.3/§10) | Medium |

#### 5.3.8 Account-data operations: export & erasure (OP-15/OP-16, GDPR)

**Subject:** The bulk export and full-erasure endpoints added for GDPR. Both are self-scoped to the
caller `uid`, but they concentrate impact: one reads *everything*, one destroys *everything*.

| STRIDE | Threat | L | I | Risk | Mitigation | Residual |
|--------|--------|---|---|------|------------|----------|
| **Spoofing** | Call export/erase as another learner | 1 | 3 | Medium | M-1, M-6: `uid` from token; both ops scoped to the caller's subtree | Low |
| **Tampering** | T-26: erasure triggered by a ridden session or CSRF wipes the learner's data | 2 | 3 | High | M-21 (CSRF), M-25 (client confirmation gate); erasure is self-scoped only. M-24 (erase rate limit) **deferred with M-15** — not a v1 control | Medium |
| **Repudiation** | Learner disputes an erasure/export | 1 | 2 | Low | M-9: erase/export logged with `uid` + `request_id` (no content) | Low |
| **Info Disclosure** | T-25: a stolen session exfiltrates the entire collection in one export | 2 | 2 | Medium | M-6 (scoped) — export is self-scoped, so this is single-user theft, not cross-tenant scrape. M-24 (export rate limit 5/hr) **deferred with M-15** | Medium |
| **DoS** | Repeated export/erase to exhaust resources or cost | 1 | 2 | Low | M-24/M-15 (export/erase 5/hr cap) **deferred** to the platform limiter; meanwhile self-scoped ops + client confirmation (M-25) bound abuse; low likelihood | Low |
| **EoP** | Use these ops to reach another tenant | 1 | 3 | Medium | M-6: subtree-scoped; no cross-learner path exists | Low |

**GDPR-specific (not attacker) concern — erasure completeness:** erased data survives in backups until
the bounded retention window rolls off (HLD §8.4). This is accepted practice *because* retention is
bounded and stated; the restore runbook must re-apply pending erasures after any backup restore (M-26).

---

## 6. Authentication & Authorization Deep Dive

### 6.1 Authentication Flow Analysis

**Mechanism:** Firebase passwordless **email-link** → Firebase **ID token** (JWT, 1 h) verified per request
with the Firebase Admin SDK; **App Check** token required alongside. Web uses a **BFF** with a **stateless,
KMS-signed session cookie** (no server-side store): the browser holds an HttpOnly cookie, the SvelteKit
server verifies its signature and forwards a **real** bearer ID token (LLD §7.4).

| Aspect | Current Design | Threats | Mitigation |
|--------|----------------|---------|------------|
| Credential storage | No passwords. Firebase owns the account store. The web refresh credential is **KMS-encrypted inside the cookie** (no server-side store), decryptable only by the BFF service account via KMS — never usable in browser JS (LLD §7.4) | T-4, T-28 | M-4, M-14, M-30 |
| Credential transmission | HTTPS throughout; ID token in `Authorization` header API-side, never in URLs; token not exposed to browser JS | T-4, T-5 | M-4, M-5 |
| Token/session lifecycle | ID token fixed 1 h, auto-refreshed; session cookie short-lived (~30m, `SESSION_TTL`) and re-issued on refresh; stateless — no server session record (LLD §7.4) | T-4, T-23 | M-14 |
| Token revocation | No hot-path revocation; 1 h ID-token + ~30m cookie expiry bound a leaked token. Per-device sign-out clears the cookie. **Global "sign out everywhere" is mechanically available** (bump per-user `epoch` in the signed cookie + revoke Firebase refresh tokens); enabling the user-facing control is deferred (HLD §6.9/§10) | T-23 | M-14, M-30 (accept, §8) |
| Auth failure mode | **Fail closed** — missing/invalid ID token or App Check → `UNAUTHENTICATED`, rejected before any data access (HLD §7.1, API §4) | — | M-1, M-3 |
| App integrity | App Check (reCAPTCHA web / Play Integrity / App Attest) verified with the Admin SDK; monitor-then-enforce rollout | T-3, T-24 | M-3, M-23 |

**Confused-deputy note (strength):** the BFF forwards a **real Firebase ID token** rather than asserting
identity to the API, so the API's verification path does not branch by client and the BFF is not an
identity authority (HLD §6.9). This deliberately avoids a common EoP.

### 6.2 Authorization Model Analysis

**Model:** Per-learner `uid` scoping derived from the verified token. **No roles, no scopes, no admin
surface** in v1 (API model excludes admin/cross-learner operations).

| Aspect | Current Design | Threats | Mitigation |
|--------|----------------|---------|------------|
| Vertical escalation | No admin/role hierarchy exists to escalate into; the only privileged principal is the API service account (see T-19) | T-19 | M-18, M-19 |
| Horizontal escalation | Every read/write resolved within `learners/{uid}`; non-owned id → `RESOURCE_NOT_FOUND` (no enumeration) | T-6, T-10, T-18 | M-6, M-10 |
| Tenant isolation | **Structural** — the `uid` is in the Firestore path, so a query physically cannot cross accounts (HLD §4.3); rules deny direct client access as defense-in-depth | T-10, T-12 | M-10, M-12 |
| Default permissions | Deny-all: unauthenticated → rejected; direct datastore access denied by rules | T-12 | M-10, M-12 |

**Fail-open vs fail-closed:** the design is **fail-closed** at every checkpoint (token verify, App Check,
ownership). If Firebase key fetch or App Check verification is unavailable, requests are rejected, not
admitted — correct posture, at the cost of a hard dependency on Google identity availability (accepted).

---

## 7. Mitigations

### 7.1 Mitigation Inventory

| ID | Control | Applied To | Addresses | Status |
|----|---------|------------|-----------|--------|
| M-1 | Firebase Admin SDK `verifyIdToken` (sig/iss/aud/exp), `uid` only from token | TB-3, TB-9 | T-1, tenant spoof | Exists (HLD §7.1) |
| M-2 | Single-use expiring sign-in links, TLS, cross-device email re-confirm | DF-1 | T-2 | Exists (NFR-11); email security external |
| M-3 | App Check verified with Admin SDK; both tokens required; monitor-then-enforce | TB-3 | T-3, T-14 | Exists (HLD §7.5); enforce cutover pending |
| M-4 | HttpOnly + Secure session cookie; token off browser JS; refresh token **KMS-encrypted in-cookie** (theft yields a short session, not the durable refresh credential) | TB-1 | T-4 | Specified (HLD §6.9, LLD §7.4) |
| M-5 | TLS on all client↔BFF↔API hops | TB-1, TB-3 | T-5 | Exists (HLD §7.3) |
| M-6 | Per-`uid` scoping; non-owned id → `RESOURCE_NOT_FOUND` | TB-3, TB-9 | T-6, T-10, T-18 | Exists (API §4.2) |
| M-7 | Signed URL binds path + content-type + max-size + TTL; owner check at mint | TB-5, TB-6 | T-7, T-17 | Exists (HLD §6.8, API OP-13) |
| M-8 | Dependency + container image scanning; pinned action SHAs | TB-7 | T-8, T-20 | Specified (HLD §8.6) |
| M-9 | Structured logs keyed by `uid` + `request_id`; trace propagation | All | T-9, repudiation | Exists (HLD §8.5) |
| M-10 | Firestore deny-all rules + structural subcollection isolation | TB-4, TB-9 | T-10, T-12 | Exists (HLD §4.3/§6.5) |
| M-11 | Short signed-read-URL TTL; no logging/caching of URLs | TB-6 | T-11 | Specified (HLD §6.8, §8.6) |
| M-12 | Verify rules deployed + bucket private via IaC; no public access | TB-4, TB-6 | T-12 | Specified (HLD §8.6) |
| M-13 | Stable error `code` + non-sensitive `message`; no vocab content in logs | TB-3 | T-13 | Exists (API §5/§12, HLD §8.5) |
| M-14 | 1 h ID-token expiry + ~30m signed-cookie expiry bound a leaked session; per-user `epoch` enables global revocation | DF-2 | T-4, T-23 | Specified (HLD §6.9, LLD §7.4) |
| M-15 | Per-tenant token-bucket rate limits (budgets in API §11) | TB-3, DF-5 | T-14, T-15 | **Deferred — platform capability, not in v1 (HLD §7.7)**; v1 leans on M-3/M-27/M-29 |
| M-16 | Firebase Auth quotas + reCAPTCHA on sign-in | DF-1 | T-16 | Exists (Firebase default) |
| M-17 | Media allow-list + size caps; pagination + embedded-array caps | TB-6, TB-3 | T-17 | Exists (API OP-13, §7.5) |
| M-18 | Least-privilege runtime service account (Firestore + Storage only) | TB-4 | T-19 | Specified (HLD §8.6) |
| M-19 | Input validation; no arbitrary outbound fetch in v1; container hardening (non-root, read-only FS) | API, deploy | T-19 | Specified — validation (API §6), hardening (HLD §8.6) |
| M-20 | WIF (no static keys) + branch protection + least-privilege deploy SA (SA-split) | TB-7 | T-20 | Specified (HLD §8.6); SA-split planned (§10) |
| M-21 | `SameSite` cookie + required custom App Check header + anti-CSRF token | TB-1 | T-21 | **Specified (LLD §7.4)** |
| M-22 | SvelteKit auto-escaping + strict Content-Security-Policy | TB-1 | T-22 | **Specified (LLD §7.4)** |
| M-23 | App Check debug provider only in dev; emulator hosts unset in prod | TB-3 | T-24 | Exists (HLD §7.5/§8.2); confirm prod config |
| M-24 | Export & erase per-tenant rate limit (5/hour, budget in API §11) | OP-15, OP-16 | T-25, T-26 | **Deferred with M-15 (platform rate limiter)**; v1 relies on M-6 (scoping), M-25 (confirmation), M-21 (CSRF) |
| M-25 | Erasure gated behind an explicit client confirmation | OP-16 | T-26 | Partly exists (API OP-16 note); client responsibility |
| M-26 | Restore runbook re-applies pending erasures after a backup restore | Backups | T-26, GDPR erasure | Exists (HLD §8.4) |
| M-27 | Web edge protection: App Hosting's Google-managed edge gives built-in L3/L4 DDoS; L7 via App Check + BFF throttle (custom Cloud Armor on the App Hosting LB if supported — verify). Future: ALB + Cloud Armor on the API when it goes public (mobile) | TB-1 | T-14, T-27 | Specified (HLD §7.7); App-Hosting Cloud Armor is a verify item |
| M-28 | Memorystore (Redis) shared token-bucket counters across Cloud Run instances | API | T-14, T-15 | **Deferred with M-15** — returns with the platform rate limiter (HLD §7.7); out of v1 |
| M-29 | Vocabulary API ingress restricted to internal (BFF-only over VPC) — not internet-facing in v1 | TB-3 | T-14, T-27, T-19 | Specified (HLD §7.7, §8.1) |
| M-30 | **KMS session-key least privilege:** BFF SA may `sign`/`decrypt` only (no key export/admin); signing/encryption key material never leaves KMS; Cloud Audit Logs on KMS ops; verifier pins the expected key resource | TB-1, BFF→KMS | T-28 | Specified (LLD §7.4, §9 OQ2) |

### 7.2 Design Changes Required

| ID | Required Change | Affected Section | Priority |
|----|-----------------|------------------|----------|
**Remaining (implementation, not design):**

| ID | Required Change | Affected Section | Priority |
|----|-----------------|------------------|----------|
| M-30 | Provision the two KMS session keys + bind the BFF SA to `sign`/`decrypt` only (no admin/export); enable Cloud Audit Logs on KMS | LLD §7.4 → terraform `platform` | **Must** |
| M-15 | Build the deferred **platform** rate limiter (per-tenant token bucket + Memorystore); re-enables M-24/M-28 | HLD §7.7 → platform | **Later** |

**Now specified in the design (were design-change items; resolved at the architecture level):**

| ID | Change | Where Specified |
|----|--------|-----------------|
| M-21 | CSRF protection for the BFF session (SameSite + custom App Check header + anti-CSRF token) | LLD §7.4 |
| M-22 | Strict Content-Security-Policy on the web client | LLD §7.4 |
| M-12 | Firestore rules deployed + verified in CI; Storage bucket private + CORS | HLD §8.6 |
| M-18 | API runtime SA scoped to least privilege | HLD §8.6 |
| M-8 | Dependency + container scanning; pinned action SHAs | HLD §8.6 |
| M-20 | CI service-account split (deploy-only vs tofu-only) | HLD §8.6, §10 |
| M-11 | Signed URLs excluded from logs; short TTLs | HLD §6.8, §8.6 |
| M-19 | Container hardening (non-root, read-only FS, minimal base, no egress) | HLD §8.6 |

---

## 8. Risk Acceptance Register

| Threat | Threat | Residual | Accepting Role | Rationale | Revisit Conditions |
|--------|--------|----------|----------------|-----------|--------------------|
| T-2 | Email-link interception → account takeover | Medium | Product owner (maintainer) | Email channel security is outside the system boundary; Firebase single-use/expiring links + cross-device re-confirm are the available controls | Revisit if the account holds regulated data, or if targeted phishing is observed |
| T-23 | Stolen session valid until expiry | Low | Product owner (maintainer) | ~30m signed-cookie + 1 h ID-token expiry bound exposure; **global revocation is mechanically available** (per-user `epoch`) — only the user-facing "sign out everywhere" control is deferred (HLD §10) | Revisit before handling sensitive data, or when a multi-device "sign out everywhere" need is real |
| T-14/T-15 | Per-tenant rate limiting deferred — cost/abuse throttle absent in v1 | Medium | Product owner (maintainer) | Rate limiting is a **platform capability, not built in v1** (HLD §7.7). v1 leans on edge L3/L4 DDoS + App Check (M-3) + BFF throttle (M-27) + internal-only API (M-29) + Firebase Auth quotas; the residual is a **billing/cost** exposure under authenticated abuse, not a data-safety one | Build the platform limiter (M-15) before opening the API publicly (mobile path) or on the first sign of billing abuse |
| T-3 | App Check is score-based; a determined attacker can still obtain tokens | Medium | Product owner (maintainer) | HLD explicitly treats App Check as defense-in-depth, not authz; per-`uid` authorization is the real control | Revisit if scraping/billing abuse is observed post-enforce; pair with the deferred M-15 |

---

## 9. Downstream Impact Analysis

Not applicable — this is a net-new system, not a change to an existing one.

---

## 10. Security Architecture Review Findings

### 10.1 Design Strengths

- **Uniform, fail-closed verification at one edge.** Every client presents the same bearer ID token +
  App Check, verified with the Admin SDK before any data access (HLD §7.1). No branch-by-client trust.
- **Structural tenant isolation.** Per-account subcollections put the `uid` in the path, so cross-tenant
  queries are physically impossible, not merely policy-checked (HLD §4.3) — the strongest possible answer
  to the highest-impact threat (T-10/T-18).
- **Non-enumerable resources.** Non-owned ids return `RESOURCE_NOT_FOUND`, not `PERMISSION_DENIED`,
  closing id/user enumeration (API §4.2).
- **Tokens off the browser + stateless sessions.** The BFF keeps the bearer token out of browser JS and
  carries the refresh credential **KMS-encrypted** in an HttpOnly cookie — theft yields at most a
  short-lived session, never the durable refresh token, and there is no server-side session store to breach
  (HLD §6.9, LLD §7.4).
- **No confused deputy.** Forwarding a real ID token (not an asserted identity) avoids a classic EoP.
- **No standing keys.** ADC on Cloud Run (no SA key files) and WIF for CI (no static credentials) remove
  the most commonly leaked secrets.
- **Defense-in-depth on the data plane.** Deny-all Firestore rules behind an already-SA-only path.
- **Signed-URL conditions.** Content-type + max-size baked into the signature contain the out-of-band
  media path (TB-6), which would otherwise be an unguarded bypass of the API edge.
- **Small internet surface + layered DoS defense.** In v1 only App Hosting is internet-facing (with
  Google's built-in edge L3/L4 DDoS); the **API is internal** (BFF-only), off the public attack surface
  entirely. App Check (bot gate) + BFF L7 throttle + Firebase Auth quotas contain availability abuse; the
  **per-tenant cost throttle is deferred to a platform limiter** (M-15), leaving a bounded billing exposure
  accepted for v1 (§8), closed before the API goes public (HLD §7.7).

### 10.2 Design Gaps

| Gap | Related Threats | Recommendation | Priority |
|-----|-----------------|----------------|----------|
**Remaining (implementation / accepted):**

| Gap | Related Threats | Recommendation | Priority |
|-----|-----------------|----------------|----------|
| KMS session keys not yet provisioned | T-28 | Create the two keys + least-privilege IAM (`sign`/`decrypt` only) + KMS audit logs in the `platform` stack (M-30) | **Must** |
| Per-tenant rate limiting deferred | T-14, T-15, T-25, T-26 | Accepted for v1 (§8); build the **platform** limiter (M-15) before the API goes public or on first billing abuse | **Accepted / Later** |

**Resolved since the initial review (now specified in the design):**

| Gap | Related Threats | Resolution |
|-----|-----------------|------------|
| Web-session CSRF not specified | T-21, T-26 | M-21 specified in LLD §7.4 (SameSite + custom App Check header + anti-CSRF token) |
| No Content-Security-Policy stated | T-22 | M-22 specified in LLD §7.4 (strict CSP, per-response nonces) |
| Rules-deployed / bucket-private not verified | T-12 | HLD §8.6: rules deployed + CI-asserted, private bucket + CORS (M-12) |
| Runtime SA privilege not scoped | T-19 | HLD §8.6: least-privilege API SA (M-18) |
| No dependency/image scanning | T-8, T-20 | HLD §8.6: dependency + container scanning, pinned actions, SA-split (M-8, M-20) |
| Signed-URL log/TTL handling unstated | T-11 | HLD §8.6: URLs excluded from logs, short TTLs (M-11) |
| API container not hardened | T-19 | HLD §8.6: non-root, read-only FS, minimal base (M-19) |

---

## 11. Risk Summary

### 11.1 Risk Heat Map (initial risk)

| | Impact: Low (1) | Impact: Medium (2) | Impact: High (3) |
|---|---|---|---|
| **Likelihood: High (3)** | — | — | — |
| **Likelihood: Medium (2)** | — | T-3, T-11, T-14, T-15, T-21, T-25, T-27 | T-4, T-6, T-10, T-12, T-18, T-22, T-26 |
| **Likelihood: Low (1)** | T-9, T-17 | T-5, T-7, T-13, T-16, T-23, T-24 | T-1, T-2, T-8, T-19, T-20, T-28 |

*Cells list initial risk (before mitigation). 28 threats total.*

### 11.2 Risk Distribution

| Rating | Count | Mitigated | Accepted | Residual Critical/High |
|--------|-------|-----------|----------|------------------------|
| Critical | 0 | 0 | 0 | 0 |
| High | 7 | 7 | 0 | 0 |
| Medium | 13 | 9 | 4 (T-2, T-3, T-14, T-15) | 0 |
| Low | 8 | 7 | 1 (T-23) | 0 |

High = T-4, T-6, T-10, T-12, T-18, T-22, T-26. After mitigation, **no residual High or Critical** remains:
the horizontal-access threats (T-6/T-10/T-18) reduce to Low via structural isolation; the misconfig
threat (T-12) to Medium; the High web threats (T-4/T-22) and the malicious-erasure threat (T-26) to
Medium, now that CSRF/CSP are **specified in LLD §7.4** (M-21, M-22). The new session-forgery threat
**T-28** (misuse of the BFF's KMS signing key) is Medium initial, reduced to **Low** by least-privilege
KMS IAM + audit logging (M-30). **Five threats are formally accepted (§8):** T-2 and T-3 (Medium); with
per-tenant rate limiting deferred to a platform capability, **T-14/T-15** (Medium — a bounded billing/cost
exposure, not a data-safety one); and T-23 (Low).

---

## 12. Out of Scope

- [ ] **Sign-in flow internals** (link issuance, verification, session cookie exchange mechanism) —
      a separate foundation; analyzed here only at the DF-1/TB-2 boundary level.
- [ ] **Picture-search / audio-acquisition (US-18)** — a separate feature; note it will introduce
      **server-side outbound fetch (SSRF surface)** and third-party API keys, invalidating the "no
      arbitrary outbound fetch" assumption behind M-19 — threat-model it when built.
- [ ] **AI-assist / import add-ons (US-19/20)** — separate paid add-ons with their own LLM/billing threats.
- [ ] **GCP/Firebase control-plane compromise** — the managed platform is trusted (HLD §9 lock-in).
- [ ] **Physical/data-center security** — handled by Google infrastructure.
- [ ] **ML-based adaptive DDoS defense** — v1 relies on App Hosting's built-in Google edge L3/L4 DDoS
      plus App Check + BFF throttle (M-27), and keeps the API internal (M-29); **Cloud Armor on a public
      API** (per-IP L7 + WAF) arrives with the mobile path, and **Managed Protection Plus / Adaptive
      Protection** is a further cost-gated upgrade (HLD §7.7/§10). Volumetric/flood DDoS **is in scope
      and mitigated** at the real edge (T-14, T-27) — not deferred to "Google handles it."
- [ ] **Malicious insider / social engineering of the maintainer** — single-maintainer POC trust model.
- [ ] **Supply-chain compromise of the Firebase/Go SDKs themselves** — dependency scanning (M-8) covers
      known-vulnerability detection, not a novel upstream compromise.

---

## 13. Open Questions

1. **Account & data deletion (GDPR erasure)** — *resolved.* Erasure + export are now in scope: the API
   exposes purge (OP-16) and export (OP-15), composed by the account-deletion foundation (HLD §5.6, API
   §6.16/§6.17). Requirements updated (general US-28/US-29/US-30, NFR-12; vocabulary §6.10). New surfaces
   analyzed as T-25/T-26 below.
2. **Data residency** — *resolved (deferred by decision).* Stays single-region `us-central1` for now; an
   **EU location is a planned future step** for EU learners (NFR-13, HLD §7.6). No blocker for v1.
3. **Per-tenant rate limiting (M-15)** — *deferred to a platform capability, accepted for v1 (§8).* It is a
   cross-cutting concern, built once at the platform layer, not in the vocabulary API (HLD §7.7). The
   budgets remain documented in API §11 (writes 60/min, reads 300/min, export/erase 5/hr, unauth 20/min per
   IP) as targets for when the limiter is built. v1 relies on M-3/M-27/M-29 meanwhile; residual T-14/T-15
   accepted. Revisit before the API goes public (mobile path) or on first billing abuse.
4. **App Check enforce trigger** — *resolved.* Flip to enforce when the valid-App-Check fraction of
   **authenticated** traffic is **≥ 99% for 7 consecutive days** after a **≥ 2-week** monitor bake, with
   fast rollback; maintainer signs off (HLD §7.5).

---

*This threat model analyzes the architecture in the design documents. It identifies threats, assesses
risk, and specifies mitigations — but does not replace security testing, penetration testing, or ongoing
monitoring. The "design changes required" (§7.2) are inputs to the low-level design.*
