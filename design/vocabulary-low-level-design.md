# LASS Vocabulary — Low-Level Design

## 1. Overview

This document specifies the code structure and testing strategy for the Phase-1 vocabulary feature,
bridging the [high-level design](vocabulary-high-level-design.md) to implementation. It covers two
codebases:

- **Vocabulary API** — a **Go** service on Cloud Run (`api/`), which owns all capabilities and
  invariants. This is where the bulk of this document focuses.
- **Web BFF** — the **SvelteKit/TypeScript** server (`web/`), covered for the pieces the HLD deferred
  here: the browser↔BFF **session mechanism**, **CSRF**, **CSP**, and the API proxy.

It is constrained by these fixed HLD decisions: dedicated Go API (§6.1/§6.3); REST via
**TypeSpec → OpenAPI → generated Go server** (§6.2); Firebase ID token + App Check verified at the API,
**fail-closed** (§7.1/§7.5); **per-account Firestore subcollections** (§4.3); **API-enforced uniqueness
via deterministic document IDs + transactions** (§6.6); **signed-URL media** (§6.8); **stateless KMS-signed BFF session, refresh token off the browser in usable
form** (§6.9); **internal API ingress in v1** (§7.7); **OpenTelemetry → Cloud Monitoring/Trace** (§8.5);
GDPR **export/erase** (§5.6). It also discharges the two threat-model LLD "Must" items: **CSRF (M-21)**
and **CSP (M-22)**.

> **Scope note — per-tenant rate limiting is deferred (HLD §7.7).** It is a **cross-cutting platform
> capability**, not a vocabulary concern, so it is **not** built in v1: there is no `ratelimit` package,
> no Redis/Memorystore dependency, and no limiter middleware in this design. The `RATE_LIMITED` code stays
> reserved in the API taxonomy; the API does not emit it in v1. When the platform limiter ships it will be
> a shared Redis-backed middleware (or gateway policy) applied across services.

**Prerequisites:**
- [Requirements](vocabulary-requirements.md), [General Requirements](general-requirements.md)
- [High-Level Design](vocabulary-high-level-design.md)
- [API Model](vocabulary-api-model.md) (the frozen contract), [Threat Model](vocabulary-threat-model.md)

**Languages & key libraries:** Go 1.2x (API) — Firebase Admin SDK for Go (Auth, App Check, Firestore,
Storage), `oapi-codegen` (OpenAPI→Go server), OpenTelemetry-Go, `slog` (structured logs), `oklog/ulid`
(meaning IDs). No Redis client in v1 (rate limiting deferred, above). TypeScript/SvelteKit (BFF) — Node
22, per `web/AGENTS.md`; `@google-cloud/kms` for the stateless session (sign/verify + envelope-encrypt),
`jose` for the signed cookie token.

---

## 2. Package/Module Structure

The API is a **single Go module** at `api/` (module path `github.com/ssenchenko/lass/api`), a sibling of
`web/` and `terraform/` so CI path filters stay clean (`api/**` gets its own workflow, distinct from
`web/**`). Layering follows ports-and-adapters: the **domain (`vocab`) defines repository interfaces**;
**`store` implements them** against Firestore. Nothing in the domain imports Firestore or HTTP.

### 2.1 Package Dependency Graph

```mermaid
graph TD
    cmd["cmd/server - composition root"]
    httpapi["httpapi - handlers, middleware, HTTP mapping"]
    gen["httpapi/gen - generated OpenAPI server"]
    auth["auth - token and App Check verification"]
    vocab["vocab - domain services and ports"]
    gdpr["gdpr - export and erasure"]
    media["media - signed URL minting"]
    store["store - Firestore adapters"]
    page["page - pagination cursor codec"]
    ids["ids - deterministic id derivation"]
    apperr["apperr - domain errors and codes"]
    obs["obs - OTel, logging, metrics"]
    config["config - env configuration"]

    cmd --> httpapi
    cmd --> config
    cmd --> obs
    cmd --> store
    cmd --> media
    cmd --> auth
    httpapi --> gen
    httpapi --> vocab
    httpapi --> gdpr
    httpapi --> auth
    httpapi --> apperr
    httpapi --> obs
    vocab --> store
    vocab --> ids
    vocab --> page
    vocab --> apperr
    gdpr --> store
    gdpr --> media
    store --> page
    store --> apperr
    media --> apperr
```

*Domain rule: `vocab` depends only on `store` **interfaces** it declares (implemented by the `store`
package), plus `ids`, `page`, `apperr`. Adapters (`store`, `media`, `auth`) never import `httpapi`.*

### 2.2 Package Details

| Package | Purpose | Public Exports | Internal Deps |
|---------|---------|----------------|---------------|
| `config` | Load & validate env config | `Config` struct, `Load()` | — |
| `obs` | OTel tracer/meter/provider setup, `slog` JSON logger, RED-metric helpers | `Setup()`, `Logger`, `Meter`, span helpers | `config` |
| `apperr` | Domain error type + stable codes | `Error`, code constants, constructors, `HTTPStatus()` | — |
| `ids` | Deterministic IDs (translation, connection) + ULID (meaning) | `TranslationID()`, `ConnectionID()`, `NewMeaningID()`, `Normalize()` | — |
| `page` | Signed, identity+filter-bound cursor tokens | `Encode()`, `Decode()`, `Cursor` | `apperr` |
| `vocab` | Domain services + repository **ports** + validation + invariants | `MeaningService`, `TranslationService`, `ConnectionService`, `ProfileService`, port interfaces | `store` (ifaces), `ids`, `page`, `apperr` |
| `store` | Firestore repository adapters, transaction runner, cursor materialization | `Firestore*Repo`, `TxRunner` | `page`, `apperr`, `ids` |
| `media` | Signed upload/read URL minting, ownership checks (Storage) | `Signer` | `apperr` |
| `gdpr` | Full export assembly + recursive erasure orchestration | `Exporter`, `Eraser` | `store`, `media` |
| `auth` | Verify Firebase ID token + App Check; extract `uid`; middleware | `Verifier`, `Middleware`, `Principal` | `apperr`, `obs` |
| `httpapi` | Implement the generated server interface; middleware chain; map domain errors → HTTP | `Server`, `Router()` | `gen`, `vocab`, `gdpr`, `auth`, `apperr`, `obs` |
| `httpapi/gen` | **Generated** from OpenAPI (do not hand-edit) | strict server interface, request/response models | — |
| `cmd/server` | Composition root: build deps, wire middleware, start HTTP server | `main` | all adapters |

### 2.3 Domain package (`vocab`) — detail

Owns the capabilities and every invariant from requirements §6.8. Split into services by aggregate:

- **`ProfileService`** — reads the learner profile (known + learning languages), FR-V-3.6; provides the
  **active-language set** used by every list/read path.
- **`MeaningService`** — create/read/update/delete meanings, browse/search (FR-V-3.1, 3.5.2).
- **`TranslationService`** — the **find-or-link** add-a-word flow, edit, cascade remove, browse/search
  (FR-V-3.2, 3.4, 3.5.1).
- **`ConnectionService`** — re-link, edit notes/examples, detach (FR-V-3.3).

Services depend on **port interfaces** (`MeaningRepo`, `TranslationRepo`, `ConnectionRepo`,
`LearnerRepo`, `TxRunner`) they declare and `store` implements. Validation (trim, length, active-language)
lives here, not in handlers, so every client is protected identically (NFR §6.1). Services never format
HTTP; they return domain values or `apperr.Error`.

### 2.4 Store package (`store`) — detail

Firestore adapters implementing the domain ports. Owns: subcollection path construction, **deterministic
document IDs** (via `ids`), **transactions** for multi-document invariants, query construction (equality
+ range for exact/prefix), and **cursor materialization** (turning a decoded `page.Cursor` into a
Firestore `startAfter`). Encapsulates the Firestore field schema so the domain stays storage-agnostic.

### 2.5 BFF module (`web/`, SvelteKit)

Server-only code under `src/lib/server/**` per `web/AGENTS.md`. New modules:

| Module | Purpose |
|--------|---------|
| `src/lib/server/session.ts` | **Stateless** session cookie: issue a KMS-signed token (claims `{uid, sid, iat, exp, epoch}`) at sign-in; verify per request **locally** with the cached KMS public key — no server-side store. Read/rotate/clear the cookie |
| `src/lib/server/tokens.ts` | Envelope the Firebase refresh token via **Cloud KMS** (encrypt at sign-in, decrypt only when the ID token needs refreshing); exchange it at Firebase's secure-token endpoint for a fresh ID token to forward |
| `src/lib/server/apiClient.ts` | Proxy to the Vocabulary API over the VPC (internal ingress), attaching bearer ID token + App Check |
| `src/lib/server/csrf.ts` | Double-submit CSRF token issue/verify for mutations (M-21) |
| `src/hooks.server.ts` | Load session, enforce CSRF/Origin, set security headers |
| `svelte.config.js` (`kit.csp`) | Strict Content-Security-Policy (M-22) |

---

## 3. Class Diagrams

### 3.1 Domain (`vocab`) types and ports

```mermaid
classDiagram
    class ProfileService {
        +Get(ctx, uid) Profile
        +ActiveLanguages(ctx, uid) Set~string~
    }
    class MeaningService {
        +Create(ctx, uid, CreateMeaning) Meaning
        +Get(ctx, uid, id) MeaningDetail
        +List(ctx, uid, MeaningQuery) Page~Meaning~
        +Update(ctx, uid, id, UpdateMeaning) Meaning
        +Delete(ctx, uid, id) void
    }
    class TranslationService {
        +Add(ctx, uid, AddTranslation) AddResult
        +List(ctx, uid, TranslationQuery) Page~TranslationDetail~
        +Update(ctx, uid, id, UpdateTranslation) Translation
        +Remove(ctx, uid, id) void
    }
    class ConnectionService {
        +Update(ctx, uid, id, UpdateConnection) Connection
        +Detach(ctx, uid, id) void
    }
    class LearnerRepo {
        <<interface>>
        +Get(ctx, uid) Learner
    }
    class MeaningRepo {
        <<interface>>
        +Create(ctx, uid, Meaning) Meaning
        +Get(ctx, uid, id) Meaning
        +Query(ctx, uid, MeaningQuery) Page~Meaning~
        +Update(ctx, uid, id, patch) Meaning
        +Delete(ctx, uid, id) void
    }
    class TranslationRepo {
        <<interface>>
        +GetByNatural(ctx, uid, lang, textNorm) Translation
        +Query(ctx, uid, TranslationQuery) Page~Translation~
    }
    class ConnectionRepo {
        <<interface>>
        +ByMeaning(ctx, uid, meaningId) Connection[]
        +ByTranslation(ctx, uid, translationId) Connection[]
    }
    class TxRunner {
        <<interface>>
        +Run(ctx, uid, func) error
    }

    MeaningService --> MeaningRepo
    MeaningService --> ConnectionRepo
    MeaningService --> LearnerRepo
    MeaningService --> TxRunner
    TranslationService --> TranslationRepo
    TranslationService --> MeaningRepo
    TranslationService --> ConnectionRepo
    TranslationService --> TxRunner
    ConnectionService --> ConnectionRepo
    ConnectionService --> TxRunner
    ProfileService --> LearnerRepo
```

### 3.2 Store adapters

```mermaid
classDiagram
    class FirestoreClient {
        +Collection(path) ref
        +RunTransaction(ctx, fn) error
    }
    class FirestoreMeaningRepo {
        +Create(...)
        +Query(...)
    }
    class FirestoreTranslationRepo {
        +GetByNatural(...)
    }
    class FirestoreConnectionRepo {
        +ByMeaning(...)
    }
    class FirestoreTxRunner {
        +Run(ctx, uid, fn) error
    }
    class CursorCodec {
        +Encode(Cursor) string
        +Decode(token, uid, filterHash) Cursor
    }

    FirestoreMeaningRepo ..|> MeaningRepo
    FirestoreTranslationRepo ..|> TranslationRepo
    FirestoreConnectionRepo ..|> ConnectionRepo
    FirestoreTxRunner ..|> TxRunner
    FirestoreMeaningRepo --> FirestoreClient
    FirestoreMeaningRepo --> CursorCodec
```

### 3.3 HTTP, auth, and cross-cutting

```mermaid
classDiagram
    class Server {
        +handlers implement gen.StrictServerInterface
    }
    class Verifier {
        <<interface>>
        +VerifyIDToken(ctx, token) Principal
        +VerifyAppCheck(ctx, token) void
    }
    class Principal {
        +UID: string
    }
    class Signer {
        +UploadURL(ctx, uid, kind, contentType) UploadGrant
        +ReadURL(ctx, uid, mediaRef) ReadGrant
    }
    class AppError {
        +Code: string
        +Message: string
        +cause: error
        +HTTPStatus() int
    }

    Server --> Verifier
    Server --> Signer
    Server ..> AppError
```

### 3.4 Key type definitions

| Type | Purpose | Notable fields / invariants |
|------|---------|-----------------------------|
| `Principal` | Verified caller identity | `UID` only — derived from the token, never client-supplied |
| `Learner` | Account root | `KnownLanguage`, `LearningLanguages []{Language, Status}` — **stored on the learner document** (bounded, read on every list for active-language filtering; an LLD refinement of HLD §4.3, which listed a subcollection) |
| `Meaning` | Known-language unit | `ID` (ULID), `KnownTerm`, `KnownTermNormalized`, `PictureRef?`, timestamps. `KnownTerm` **not** unique |
| `Translation` | Learning-language word | `ID` (**deterministic** from `lang`+`textNormalized`), `Language`, `Text`, `TextNormalized`, `AudioRef?`, timestamps. Unique per (uid, lang, textNorm) |
| `Connection` | Meaning↔Translation link | `ID` (**deterministic** from `meaningId`+`translationId`), `MeaningID`, `TranslationID`, `Notes?`, `Examples []string`, timestamps. Unique per (meaning, translation) |
| `AppError` | Domain error | `Code` ∈ API taxonomy, `Message`, wrapped `cause`; `HTTPStatus()` maps code→status |
| `Cursor` | Decoded pagination state | `LastOrderKey`, `LastDocID`, `FilterHash`, `UID`, `IssuedAt` — validated on decode |

Normalization (`ids.Normalize`): Unicode NFC, trim, case-fold (lowercase). Backs exact/prefix matching
and the deterministic IDs (FR-V-3.4.3).

---

## 4. Class Interactions

### 4.1 Add-a-word (find-or-link) — OP-7, FR-V-3.2.1 / 3.4

```mermaid
sequenceDiagram
    participant H as httpapi.Server
    participant T as TranslationService
    participant P as ProfileService
    participant Tx as TxRunner
    participant TR as TranslationRepo
    participant MR as MeaningRepo
    participant CR as ConnectionRepo

    H->>T: Add(ctx, uid, req)
    T->>P: ActiveLanguages(uid)
    P-->>T: active set
    Note over T: reject if language not active - LANGUAGE_NOT_ACTIVE
    T->>Tx: Run(ctx, uid, fn)
    Note over Tx,CR: single transaction
    Tx->>TR: read translation by deterministic id
    TR-->>Tx: found or absent
    Tx->>MR: resolve meaning selector - existing id or create new
    MR-->>Tx: meaning
    Tx->>CR: read connection by deterministic id
    Note over Tx,CR: exists then DUPLICATE_CONNECTION
    Tx->>CR: create translation if absent, create connection with examples and notes
    Tx-->>T: committed result
    T-->>H: AddResult - translation, meaning, connection
```

**Covers:** FR-V-3.2.1, 3.4.1–3.4.3, 3.3.4. Uniqueness holds because a duplicate translation/connection
**collides on the deterministic document ID** inside the transaction (HLD §6.6). Idempotency-Key
handling wraps this at the handler (§6.4 of this doc).

### 4.2 Remove translation (cascade) — OP-10, FR-V-3.2.3

```mermaid
sequenceDiagram
    participant H as httpapi.Server
    participant T as TranslationService
    participant Tx as TxRunner
    participant CR as ConnectionRepo
    participant TR as TranslationRepo

    H->>T: Remove(ctx, uid, id)
    T->>Tx: Run(ctx, uid, fn)
    Tx->>CR: ByTranslation(uid, id)
    CR-->>Tx: connections
    Tx->>CR: delete each connection with its embedded examples
    Tx->>TR: delete the translation
    Tx-->>T: committed - no orphans
    T-->>H: 204
```

**Covers:** FR-V-3.2.3, §6.8. All deletes in one transaction ⇒ no orphaned connections.

### 4.3 Media upload handoff — OP-13, FR-V-3.1.2 / HLD §6.8

```mermaid
sequenceDiagram
    participant H as httpapi.Server
    participant S as media.Signer
    participant ST as Cloud Storage

    H->>S: UploadURL(ctx, uid, kind, contentType)
    Note over S: validate allow-list, build per-learner path
    S->>ST: create signed URL with content-type and max-size conditions
    ST-->>S: signed url
    S-->>H: UploadGrant - mediaRef, uploadUrl, expiresAt
    Note over H: client PUTs bytes directly to Storage - out of band
```

**Covers:** FR-V-3.1.2, media handling. Ownership is enforced at mint; content-type/size are baked into
the signature (threat T-7).

### 4.4 Authenticated request middleware chain

```mermaid
sequenceDiagram
    participant C as Caller - BFF or mobile
    participant M as Middleware chain
    participant Sv as httpapi.Server

    C->>M: request with bearer ID token and App Check token
    Note over M: recover then trace and RED metrics then request-id
    M->>M: VerifyAppCheck - reject if missing or invalid
    M->>M: VerifyIDToken - derive Principal.UID
    Note over M: any failure short-circuits - fail closed
    M->>Sv: handler with uid in context
    Sv-->>C: response with X-Request-Id
```

**Covers:** HLD §7.1/§7.5; threat model auth deep dive. Order matters: App Check and identity are
verified **before** any handler runs. **No rate-limit step in v1** — per-tenant rate limiting is a
deferred platform capability (HLD §7.7; overview scope note). When it lands it slots in here, after
`uid` is known.

### 4.5 Error propagation

```mermaid
flowchart TD
    A["Service or repo call"] --> B{"error?"}
    B -- "no" --> C["return value"]
    B -- "yes" --> D{"typed domain error?"}
    D -- "yes" --> E["map Code to HTTP status and Error body"]
    D -- "no - unexpected" --> F["wrap as INTERNAL, log at error with cause, no cause to client"]
    E --> G["write Error - code, message, requestId"]
    F --> G
```

Domain and repo layers return typed `apperr.Error`; only the handler boundary formats HTTP. Unexpected
errors become `INTERNAL` with the cause logged (never returned to the client) — no vocabulary content in
logs (HLD §8.5).

---

## 5. Data Access Layer

### 5.1 Firestore document model

Paths (per-account subcollections, HLD §4.3):

| Entity | Path | Doc ID |
|--------|------|--------|
| Learner | `learners/{uid}` | `uid`; holds `knownLanguage`, `learningLanguages[]` |
| Meaning | `learners/{uid}/meanings/{id}` | **ULID** (sortable by creation; `knownTerm` not unique) |
| Translation | `learners/{uid}/translations/{id}` | **deterministic**: `TranslationID(lang, textNorm)` |
| Connection | `learners/{uid}/connections/{id}` | **deterministic**: `ConnectionID(meaningId, translationId)` |

Deterministic IDs are a URL-safe encoding of a SHA-256 over the normalized tuple. Because the tuple maps
to exactly one document, a duplicate create is a **write to an existing ID** and is rejected inside the
transaction (`DUPLICATE_CONNECTION`; translation reuse). Usage examples are an **embedded `examples`
string array on the connection** (HLD §4.3; whole-array replace).

### 5.2 Repository interfaces (selected signatures)

| Interface · Method | Returns / Errors | Contract |
|--------------------|------------------|----------|
| `LearnerRepo.Get(ctx, uid)` | `Learner` / `RESOURCE_NOT_FOUND` | Missing ⇒ un-provisioned account (setup foundation precondition, HLD FLOW-1) |
| `MeaningRepo.Create(ctx, uid, m)` | `Meaning` | Assigns ULID; sets timestamps |
| `MeaningRepo.Query(ctx, uid, q)` | `Page[Meaning]` (never nil slice) | Applies match/sort/paging; empty ⇒ empty page, `nextToken` nil |
| `MeaningRepo.Delete(ctx, uid, id)` | `void` / `RESOURCE_NOT_FOUND` | Caller checks no-connections invariant in tx |
| `TranslationRepo.GetByNatural(ctx, uid, lang, textNorm)` | `Translation?` | Deterministic-ID read; drives reuse |
| `ConnectionRepo.ByTranslation(ctx, uid, tid)` | `[]Connection` | For cascade/last-connection guard |
| `TxRunner.Run(ctx, uid, fn)` | `error` | Wraps `RunTransaction`; retries on contention (§6.3) |

All reads/writes are **path-scoped to `uid`**; a non-owned or unknown id surfaces as
`RESOURCE_NOT_FOUND` (never `PERMISSION_DENIED`) — structural isolation (HLD §4.3, threat T-10).

### 5.3 Query patterns & composite indexes

| Operation | Pattern | Tx? | Index |
|-----------|---------|-----|-------|
| List meanings, recency | order `createdAt` desc | No | single-field (auto) |
| List meanings, alpha | order `knownTermNormalized` asc | No | single-field (auto) |
| Search meanings (prefix) | `knownTermNormalized >= p AND < p+` | No | single-field (auto) |
| Find-or-link lookup | `knownTermNormalized == x` | No | single-field (auto) |
| Browse translations by language, alpha | `language == L` order `textNormalized` | No | **composite** (language, textNormalized) |
| Browse translations by language, recency | `language == L` order `createdAt` | No | **composite** (language, createdAt) |
| Search translations (prefix, opt. language) | `language == L AND textNormalized range` | No | **composite** (language, textNormalized) |
| Connections by meaning / translation | `meaningId == X` / `translationId == X` | No | single-field (auto) |
| Add-a-word / cascade / re-link / detach / delete-meaning | read-then-write | **Yes** | — |
| Export | read profile + full subtree | No (consistent read) | — |
| Erase | recursive subtree delete + Storage delete | batched | — |

Composite indexes are declared as code in **`firestore.indexes.json`** and applied via the OpenTofu
`platform` stack (verified in CI, threat M-12). Active-language filtering (FR-V-3.5.4, 3.1.3) uses the
profile's active set to exclude archived-language translations in the read path (in-memory for the few
per meaning; by `language IN active` for list-by-language).

### 5.4 Pagination cursor (`page`)

`nextToken` is an **opaque, HMAC-signed** base64 token holding `{lastOrderKey, lastDocID, filterHash,
uid, issuedAt}` (API §7.3). Decode validates: signature (tamper), `uid` == caller (identity-binding →
`PAGINATION_TOKEN_INVALID`), `filterHash` == current filters (filter-binding → `..._INVALID`), age ≤ 1h
(→ `PAGINATION_TOKEN_EXPIRED`). The HMAC key is a secret from Secret Manager. Materialization maps the
decoded cursor to Firestore `startAfter(lastOrderKey, lastDocID)` with the doc ID as a stable tiebreaker.

### 5.5 Transaction boundaries & connection management

Transactions (`TxRunner`) wrap every multi-document invariant (§4.1/§4.2, re-link, delete-meaning guard,
erase batches). The Firestore and Storage clients are **process singletons** (concurrency-safe, built
once at startup). No SQL pool. Firestore transactions retry on contention automatically (SDK) with a
bounded attempt count.

### 5.6 GDPR export & erasure (`gdpr`)

- **Export** (OP-15): a consistent read of `learners/{uid}` + all subcollections, assembled into
  `VocabularyExport` (media as references). Synchronous; bounded by one learner's collection.
- **Erase** (OP-16): delete every Storage object under `learners/{uid}/` (best-effort, logged), then
  **recursively delete** the `learners/{uid}` subtree via a bulk writer in bounded batches, then the
  learner doc. Idempotent (second call finds nothing). Backups expire per HLD §8.4.

---

## 6. Error Handling Strategy

### 6.1 Error type

A single `apperr.Error{Code, Message, cause}` carries a **stable code** from the API taxonomy (API §5.2).
Constructors per code (e.g. `apperr.LanguageNotActive(...)`). Domain/store return these; unexpected
errors are wrapped as `INTERNAL`. `errors.Is/As` used for classification. No panics on expected paths.

### 6.2 Error mapping

| Domain condition | Code | HTTP | Log |
|------------------|------|------|-----|
| Empty/too-long term, bad enum/param | `INVALID_ARGUMENT` | 400 | info |
| Language archived/unknown | `LANGUAGE_NOT_ACTIVE` | 400 | info |
| Bad/expired cursor | `PAGINATION_TOKEN_INVALID` / `_EXPIRED` | 400 | info |
| Missing/invalid ID or App Check token | `UNAUTHENTICATED` | 401 | info |
| Non-owned/unknown id | `RESOURCE_NOT_FOUND` | 404 | info |
| Delete meaning with connections | `MEANING_HAS_CONNECTIONS` | 409 | info |
| Detach last connection | `CANNOT_ORPHAN_TRANSLATION` | 409 | info |
| Duplicate (meaning, translation) | `DUPLICATE_CONNECTION` | 409 | info |
| Idempotency-Key reuse, different body | `IDEMPOTENCY_KEY_CONFLICT` | 409 | info |
| Rate limit exceeded (reserved; **not emitted in v1** — rate limiting deferred, §7.7) | `RATE_LIMITED` | 429 | — |
| Unexpected | `INTERNAL` | 500 | error (with cause) |
| Firestore contention/unavailable | `UNAVAILABLE` | 503 | warn |

Response body is always `{code, message, requestId}` (camelCase, API §5.1). `message` is a non-sensitive
diagnostic; clients localize from `code` (HLD §5.7). **No vocabulary content is ever logged.**

### 6.3 Retry & recovery

| Operation | Retryable | Strategy | Attempts |
|-----------|-----------|----------|----------|
| Firestore transaction (contention) | Yes | SDK backoff | bounded (SDK default) |
| Media best-effort delete | Yes (sweep backstop) | none inline | 1 |
| Client 4xx | No | — | — |

Auth and App Check verification **fail closed** (a missing/invalid token is rejected, never waved through).
On the BFF, session-cookie signature verification is local (cached KMS public key); a KMS **decrypt** for
the refresh token happens only on ID-token refresh (~hourly), and a KMS outage there fails the refresh
(the user re-authenticates) rather than silently downgrading trust.

---

## 7. Configuration & Wiring

### 7.1 Startup sequence

```mermaid
flowchart TD
    A["Load config from env"] --> B["Init obs - OTel exporters, slog"]
    B --> C["Build Firestore, Storage clients"]
    C --> D["Build auth Verifier - Firebase Admin SDK"]
    D --> E["Build repos, TxRunner, Signer"]
    E --> F["Build domain services and gdpr"]
    F --> G["Build httpapi.Server and middleware chain"]
    G --> H["Start HTTP server, register health endpoint"]
```

### 7.2 Dependency wiring

Hand-wired **constructor injection** in `cmd/server` (no DI framework — idiomatic Go). The composition
root creates each singleton once and threads it via constructors: clients → adapters → services →
handlers → middleware. Emulator mode is a config branch only (hosts set via env, §7.3) — no code
difference (HLD §8.2). Interfaces at each seam make every dependency substitutable in tests.

### 7.3 Configuration parameters

| Parameter | Type | Default | Required | Source |
|-----------|------|---------|----------|--------|
| `PORT` | int | 8080 | no | env (Cloud Run) |
| `GCP_PROJECT_ID` | string | — | yes | env |
| `STORAGE_BUCKET` | string | — | yes | env |
| `PAGINATION_HMAC_KEY` | secret | — | yes | Secret Manager → env |
| `SIGNED_URL_TTL` | duration | 5m | no | env |
| `FIRESTORE_EMULATOR_HOST` | string | unset | no | env (tests only) |
| `FIREBASE_AUTH_EMULATOR_HOST` | string | unset | no | env (tests only) |
| `APP_CHECK_ENFORCE` | bool | false→true | no | env (monitor→enforce, HLD §7.5) |
| `OTEL_EXPORTER_*` | — | Cloud Monitoring/Trace | no | env |

Missing required config **fails startup** (fail-closed).

### 7.4 BFF session & security wiring (discharges HLD §6.9, M-21, M-22)

**Session model — stateless, KMS-signed cookie (no server-side store).** The BFF holds *no* session
state. The cookie is a self-contained, tamper-evident token backed by two **Cloud KMS** keys: an
asymmetric **signing** key (`KMS_SIGNING_KEY`) proves the BFF issued it, and a symmetric **encryption**
key (`KMS_ENCRYPTION_KEY`) wraps the refresh token so the browser never holds it in usable form. This
removes the session store entirely — and with it the BFF's dependency on Memorystore/VPC (HLD §6.9, §7.7).

*Sign-in.* The browser (Firebase JS SDK) obtains an ID token + refresh token and POSTs them to the BFF
over HTTPS. The BFF:

1. Verifies the ID token (Firebase Admin / JWKS), derives `uid`.
2. **Envelope-encrypts the refresh token** with `KMS_ENCRYPTION_KEY` → `encRefresh` (KMS Encrypt; the
   plaintext key never leaves KMS).
3. Builds a session token and **signs it with `KMS_SIGNING_KEY`** (KMS AsymmetricSign, done once per
   issue/refresh). Structure:
   - **Header:** `{alg: ES256, kid}` — `kid` is the **KMS key-version** id that signed this token; the
     verifier uses it to select the right public key (rotation, below).
   - **Claims:** `{uid, sid (random), iat, exp (short, `SESSION_TTL` ≈ 30m), epoch}`.
   - **Body:** `encRefresh` (the KMS-encrypted refresh token) carried alongside the claims.
4. Sets it as an **HttpOnly, Secure, SameSite=Lax** cookie. The browser holds only signed claims +
   ciphertext it cannot read (HttpOnly) or decrypt (no KMS permission).

*Per API-bound request.* The BFF **verifies the cookie signature locally** against the cached KMS public
key (no KMS round-trip), checks `exp`, and — for global-revocation — compares `epoch` to the user's
current epoch (a cheap, cacheable lookup; skipped if relying on short `exp` alone). If the forwarded ID
token is near expiry, it **KMS-Decrypts `encRefresh`** (only here, ~hourly), exchanges the refresh token
at Firebase's secure-token endpoint for a fresh ID token, and **re-issues the cookie** (new `exp`). It
then forwards the **real Firebase ID token** as the bearer to the internal API (with the App Check token
the browser supplied) — uniform API trust model, unchanged.

*Sign-out & revocation.* Per-device sign-out clears the cookie (US-27). Because the session is stateless,
instant server-side revocation is bounded by the short `exp`; a global **"sign out everywhere"** bumps the
per-user `epoch` (invalidating every outstanding cookie on next verify) and revokes Firebase refresh
tokens. Optional finer-grained single-session kill is a small **revoked-`sid` denylist** (TTL = token
lifetime), written only on explicit revoke — the sole trickle of state, and only if the product needs it.

*Refresh & statelessness (load-bearing assumption).* Statelessness relies on Firebase refresh tokens
being **long-lived and non-rotating** (the default): exchanging one yields a fresh ID token but the **same**
refresh token, so the cookie's `encRefresh` stays valid and no server-side record of "the current refresh
token" is needed. The fresh ID token is written back into the **re-issued cookie**, so requests within its
1-hour life reuse it without another Firebase call. Consequences of this assumption:
- **Concurrent refreshes are safe but redundant** — parallel near-expiry requests each decrypt + call
  Firebase and each `Set-Cookie` (last write wins); idempotent because the refresh token doesn't change.
  A per-instance in-memory single-flight can dedupe *within* an instance; cross-instance dedupe isn't worth
  a shared store.
- **If refresh-token rotation is ever required** (single-use refresh tokens for theft detection), the
  stateless model races: a concurrent request still carrying the pre-rotation cookie refreshes with an
  already-invalidated token and gets bounced. Making rotation safe means **serializing refreshes via a
  minimal server-side record** (or a grace window on the old token) — i.e. it reintroduces the persistence
  this design otherwise avoids. Out of scope for v1; flagged so the assumption is explicit, not accidental.

*Signature verification & key caching.* Per-request verification is a **local ES256 verify** using the
signing key's **public key held in the BFF instance's process memory** — not Redis, not a network cache.
Each Cloud Run instance fetches the public key via **KMS `GetPublicKey`** once (lazily, on first sighting
of a `kid`) and caches it **per key-version**, keyed by the token's `kid`. The public key is **not a
secret** (only the private half stays in KMS), so holding it in memory exposes nothing. **Rotation:** a
new key version signs new tokens with a new `kid`; tokens signed by the previous version still verify
against its still-cached public key until they expire (short `exp`), so rotation needs no coordinated
cutover. A cold start costs one `GetPublicKey` per active version — negligible and off the hot path.

*KMS ops profile.* AsymmetricSign at sign-in and on each refresh (~hourly); Decrypt on refresh only;
`GetPublicKey` once per version per instance; per-request verification is local and free. So **KMS is off
the hot path — no per-request calls.**

**BFF configuration (SvelteKit `web/`):** `KMS_SIGNING_KEY` and `KMS_ENCRYPTION_KEY` (KMS resource names,
required — startup fails without them), `SESSION_TTL` (default 30m), plus `API_BASE_URL` and
`APP_CHECK`/Firebase project settings. No `REDIS_ADDR` (there is no BFF session store).

**CSRF (M-21):** `SameSite=Lax` + SvelteKit's built-in **Origin check** on form POSTs + a **double-submit
CSRF token** (`csrf.ts`) required on every mutating request (a non-HttpOnly cookie value echoed in a
header/field and compared server-side). The API additionally requires the custom `X-Firebase-AppCheck`
header, which forces a CORS preflight for cross-site callers.

**CSP (M-22):** strict policy via `kit.csp` in `svelte.config.js` — `default-src 'self'`; `script-src`
with per-response **nonces**, no `unsafe-inline`; `connect-src 'self'` + Firebase Auth/App Check hosts;
`img-src 'self' data:` + the Storage host (signed media); `frame-src` for reCAPTCHA; `object-src 'none'`;
`base-uri 'self'`. Set in `hooks.server.ts` alongside `Strict-Transport-Security`, `X-Content-Type-Options`,
`Referrer-Policy`.

---

## 8. Testing Strategy

Two tiers per HLD §8.2: **Go unit tests** (pure logic, fakes) and **Go integration tests** (invariant-heavy,
against the **Firestore/Auth/Storage emulators**, seeding the test-customer fixture — known `en`, active
learning `es`+`it`). BFF tests follow `web/AGENTS.md` (Vitest unit + Playwright integ under the App Hosting
emulator wired to the API container).

### 8.1 Unit tests — per package

#### `ids`, `page`, `apperr` (pure)
| Class | Test | Verifies | Description |
|-------|------|----------|-------------|
| `ids` | `deterministic_translation_id_stable` | FR-V-3.4.2, §6.8 | Same (lang, textNorm) ⇒ same ID; case/space variants normalize equal |
| `ids` | `connection_id_symmetric_inputs` | FR-V-3.3.4 | (meaning, translation) ⇒ stable unique ID |
| `ids` | `normalize_nfc_casefold_trim` | FR-V-3.4.3 | Unicode NFC + fold + trim |
| `page` | `cursor_roundtrip_and_tamper` | API §7.3 | Encode/decode; tampered/foreign-uid/changed-filter/expired → correct code |
| `apperr` | `code_to_http_mapping` | API §5.2 | Every code maps to the specified status |

#### `vocab` (domain, with fake repos)
| Class | Test | Verifies | Description |
|-------|------|----------|-------------|
| `MeaningService` | `delete_blocked_when_connected` | FR-V-3.1.5 | `MEANING_HAS_CONNECTIONS` when connections exist |
| `MeaningService` | `validate_term_length_and_trim` | FR-V-6.7 | Empty/too-long/whitespace rejected `INVALID_ARGUMENT` |
| `TranslationService` | `add_rejects_inactive_language` | FR-V-3.2.1 | `LANGUAGE_NOT_ACTIVE` for archived/unknown |
| `TranslationService` | `find_or_link_reuses_translation` | FR-V-3.4.2 | Existing (lang,text) reused, not duplicated |
| `TranslationService` | `find_or_link_creates_meaning_when_none` | FR-V-3.4.1 | New meaning created + connected |
| `ConnectionService` | `detach_last_connection_guard` | FR-V-3.3 (§6.8) | `CANNOT_ORPHAN_TRANSLATION` on last link |
| `ConnectionService` | `relink_preserves_uniqueness` | FR-V-3.3.2/3.3.4 | `DUPLICATE_CONNECTION` if target already linked |
| `ProfileService` | `active_language_set` | FR-V-3.6.2 | Archived excluded from active set |

#### `media`, `auth`
| Class | Test | Verifies | Description |
|-------|------|----------|-------------|
| `Signer` | `rejects_unlisted_content_type` | OP-13 | Non-allow-list `kind`/type → `INVALID_ARGUMENT` |
| `Signer` | `read_url_requires_ownership` | OP-14, T-11 | Non-owned ref → `RESOURCE_NOT_FOUND` |
| `Verifier` | `rejects_missing_appcheck` | HLD §7.5 | Missing/invalid App Check → `UNAUTHENTICATED` |

### 8.2 Integration tests (emulators, fixture-seeded)

| Test | Requirements | Setup | Exercise | Assert |
|------|--------------|-------|----------|--------|
| `add_word_find_or_link` | FR-V-3.2.1, 3.4.* | Fixture learner; emulators | Add same text twice (2 meanings), add existing text to new meaning | Translation reused; connections unique; new meaning auto-created |
| `translation_uniqueness_concurrent` | §6.8 | Fixture | Two concurrent adds of same (lang,text) | Exactly one translation doc (deterministic ID collision) |
| `remove_translation_cascade` | FR-V-3.2.3 | Meaning+translation+connection+examples | DELETE translation | Translation + connections + examples gone; no orphans |
| `delete_meaning_guard` | FR-V-3.1.5 | Connected meaning | DELETE meaning | `MEANING_HAS_CONNECTIONS`; succeeds after clearing |
| `relink_and_detach` | FR-V-3.3.2/3.3, §6.8 | Shared translation | Re-link; detach; detach last | Uniqueness kept; `CANNOT_ORPHAN_TRANSLATION` on last |
| `browse_search_active_only` | FR-V-3.5.1–3.5.4 | Data in `es`,`it`, one archived | List by language; search prefix | Archived excluded; alpha default; prefix matches |
| `pagination_tokens` | FR-V-3.5.5, API §7 | >25 items | Page through; reuse token w/ changed filter; expired | Correct paging; `_INVALID`/`_EXPIRED` |
| `tenant_isolation` | NFR §6.2 | Two learners | Learner A requests B's ids | `RESOURCE_NOT_FOUND`; no cross access |
| `idempotency_key` | API §8 | — | Repeat POST same key; same key different body | Replay; then `IDEMPOTENCY_KEY_CONFLICT` |
| `media_signed_urls` | FR-V-3.1.2 | Storage emulator | Mint upload, PUT, set ref, mint read | Owned ref works; oversize/type rejected by conditions |
| `gdpr_export` | FR-V-6.10, US-29 | Populated learner | GET /export | Full subtree present; scoped to uid |
| `gdpr_erase` | FR-V-6.10, US-28 | Populated learner + media | DELETE /account-data | Subtree + media gone; second call 204 |
| `auth_fail_closed` | HLD §7.1 | — | Missing/expired token; missing App Check | 401 before any data access |

### 8.3 Requirements traceability (excerpt)

| Requirement | Unit | Integration |
|-------------|------|-------------|
| FR-V-3.1.5 | `delete_blocked_when_connected` | `delete_meaning_guard` |
| FR-V-3.2.3 | — | `remove_translation_cascade` |
| FR-V-3.4.1–3 | `find_or_link_*`, `ids_*` | `add_word_find_or_link` |
| FR-V-3.3.4 | `relink_preserves_uniqueness` | `relink_and_detach` |
| FR-V-3.5.4 | `active_language_set` | `browse_search_active_only` |
| FR-V-6.7 | `validate_term_length_and_trim` | (validation in each mutate test) |
| FR-V-6.2 | — | `tenant_isolation` |
| FR-V-6.8 | `ids_*`, service guards | `translation_uniqueness_concurrent`, `remove_translation_cascade` |
| FR-V-6.10 | — | `gdpr_export`, `gdpr_erase` |

*(Full matrix maintained in the doc; every FR-V-3.x and NFR-6.x maps to ≥1 test.)*

### 8.4 Test infrastructure

**Test doubles:**
| Interface | Double | Purpose |
|-----------|--------|---------|
| `*Repo`, `TxRunner` | in-memory **fake** | Fast domain unit tests without a datastore |
| `Verifier` | **fake** | Inject a `Principal` in handler tests; simulate App Check failure |
| `Signer` | fake grants | Handler tests without Storage |

**Integration dependencies:** Firebase Emulator Suite (Auth, Firestore, Storage) via `docker compose`
(HLD §8.2); the API runs as a container wired by `FIRESTORE_EMULATOR_HOST` / `FIREBASE_AUTH_EMULATOR_HOST`;
App Check uses the debug provider / skipped in emulator mode. (No Redis — rate limiting is deferred.)

**Test utilities:** a **fixture builder** seeding the test learner (`en`; active `es`,`it`; one archived
case) and helper constructors for meanings/translations/connections; an **emulator-token minter** (Auth
emulator) for authenticated calls; a **two-tenant** helper for isolation tests.

**BFF (web):** Vitest unit tests for `session.ts`/`tokens.ts`/`csrf.ts` — **session-cookie sign/verify
round-trip** (valid, tampered, expired, wrong-`epoch` → reject), **refresh-token envelope encrypt/decrypt**
and ID-token refresh, CSRF accept/reject, CSP header presence. KMS is faked at the client boundary (a
local key pair / stub `@google-cloud/kms`), so signature and envelope logic are exercised without a live
KMS. Playwright integ (`test:integ`) drives sign-in → authenticated vocabulary call against the App
Hosting emulator + API container (per `web/AGENTS.md`).

---

## 9. Open Questions

1. **BFF session model — RESOLVED: stateless, KMS-signed cookie (§7.4).** Supersedes the earlier
   store-vs-model questions. The session is a KMS-signed self-contained cookie with a KMS-encrypted refresh
   token; there is **no server-side session store**, so the "Memorystore vs Firestore" and "App Hosting VPC
   egress to Memorystore" questions no longer apply to sessions. Remaining sub-decision (product, not
   architecture): the **revocation posture** — short `exp` + per-user `epoch` is the default; add a
   revoked-`sid` denylist only if immediate single-session kill is required.
2. **KMS key shapes.** Confirm the signing key type (**EC P-256**, for cheap local public-key verify) and
   that a single symmetric encryption key with rotation is sufficient for the refresh-token envelope;
   confirm the BFF service account's KMS IAM (sign + decrypt only, no key export).
3. **Refresh-token rotation vs. statelessness (§7.4).** The stateless design assumes **non-rotating**
   Firebase refresh tokens (the default). **Verify** this holds for the chosen Auth tier, and confirm we do
   **not** need single-use/rotating refresh tokens in v1 — enabling rotation would force serializing
   refreshes through a minimal server-side store, giving back part of the statelessness. Default: keep
   non-rotating; revisit only if a theft-detection requirement appears.
4. **API codegen tool.** Assumed **`oapi-codegen`** (strict server interface) for OpenAPI→Go. Confirm, or
   choose an alternative generator.
5. **Firestore recursive-delete mechanism for erasure.** Bulk-writer batched delete vs the Firestore
   recursive-delete API; pick based on subtree size limits and idempotency guarantees (LLD detail).
6. **Meaning-detail active-language filtering at scale.** In-memory filter after fetching a meaning's
   connections is fine for normal fan-out; confirm the practical cap aligns with API §7.5's embedded-array
   bound (100).
