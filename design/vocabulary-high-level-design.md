# LASS Vocabulary — High-Level Design

> **What this document is.** The architecture for the **vocabulary feature** of LASS
> (Phase 1): building and managing meanings, translations, connections, the
> find-or-link flow, and browse/search. It answers *what we are building and which
> technology choices support it* — not endpoint-level or code-level detail. It
> derives from `vocabulary-requirements.md` and `general-requirements.md`.
>
> **Note on the API model.** This design establishes **that** a formal, client-agnostic
> API is required and fixes its style (a REST contract). The contract is authored in
> **TypeSpec** as the source of truth, which emits the **OpenAPI** spec; Go server code
> and per-platform clients are generated from that OpenAPI. The **detailed API design** —
> resources, payloads, status codes, pagination cursors — lives in a separate
> **API-model document** (the TypeSpec), not here.

## 1. Overview

LASS is a **web application**. The vocabulary feature is delivered by two independently
deployed services plus managed Firebase/GCP building blocks:

- A **web client** — SvelteKit (Svelte 5, `adapter-node`) running on **Firebase App
  Hosting** (Cloud Run under the hood). It owns presentation and SSR only; it holds
  **no vocabulary business logic**.
- A **Vocabulary API** — a **Go** service on **Cloud Run** that owns every vocabulary
  capability and integrity invariant from `vocabulary-requirements.md` §6.8. It is the
  single, client-agnostic entry point for vocabulary behavior.
- **Firebase Authentication** for passwordless **email-link** sign-in (US-22), issuing
  ID tokens the API verifies.
- **Cloud Firestore** for vocabulary records and **Firebase Storage** (a GCS bucket)
  for picture and audio binaries; entities hold **references** to media, never the
  bytes.

Clients never talk to Firestore or Storage directly. Every read and write goes through
the Vocabulary API, which authenticates the caller with a Firebase ID token and scopes
all data access to that learner. This is what makes the same capabilities reusable by a
future **mobile or desktop** client with no reimplementation (`vocabulary-requirements.md`
§6.1): a new client speaks plain HTTP to the API and builds only its own UI.

Out of scope for this design (later features / add-ons): the sign-in flow's internals,
picture search, audio acquisition, progress/training, and the AI-assist, import add-ons.

## 2. Architecture Summary

```mermaid
flowchart TB
    subgraph clients["Clients"]
        Browser["Web browser - SvelteKit UI"]
        BFF["SvelteKit server - BFF and web session"]
        Future["Future mobile or desktop client"]
    end

    subgraph identity["Identity"]
        Auth["Firebase Authentication - passwordless email link"]
    end

    subgraph backend["Vocabulary API - Go on Cloud Run"]
        REST["REST endpoints"]
        Verify["Token verification"]
        Domain["Vocabulary capabilities and invariants"]
        FindLink["Find or link"]
        MediaRef["Media reference and signed URLs"]
    end

    subgraph data["Managed data plane"]
        FS[("Cloud Firestore - vocabulary records")]
        ST[("Firebase Storage - media binaries")]
    end

    Browser -- "sign in" --> Auth
    Future -- "sign in" --> Auth
    Auth -- "ID token" --> Browser
    Auth -- "ID token" --> Future

    Browser -- "HttpOnly session cookie" --> BFF
    BFF -- "REST plus bearer token" --> REST
    Future -- "REST plus bearer token" --> REST

    REST --> Verify
    Verify --> Domain
    Domain --> FindLink
    Domain --> MediaRef
    Domain --> FS
    MediaRef --> ST
```

The web client is intentionally thin: it renders UI, and its own **SvelteKit server acts as
a Backend-for-Frontend (BFF)** — the browser holds an HttpOnly session cookie and never a
Firebase token, and the BFF attaches a bearer ID token when it calls the API (decision 6.9).
A future mobile or desktop client skips the BFF and calls the API directly with a bearer
token. Either way all behavior and data-integrity rules live in the Go service, and the API
verifies the same Firebase ID token, so every client consumes one contract with no capability
tied to a single front end.

## 3. Core Components

### 3.1 Web client (SvelteKit on Firebase App Hosting)

The user-facing app: add a word, browse by known or learning language, search, view and
edit meanings, manage connections. Built with SvelteKit and served SSR by
`adapter-node` on App Hosting.

| Subcomponent | Responsibility | Communicates With |
|--------------|----------------|-------------------|
| **Routes and components (browser)** | Render lists, forms, the find-or-link picker; call the BFF, never the API directly | BFF |
| **Firebase Auth client (browser)** | Run passwordless email-link sign-in, obtain the ID token, hand it to the BFF to establish the session | Firebase Authentication, BFF |
| **BFF (SvelteKit server)** | Establish and verify the web session (browser gets an HttpOnly, KMS-signed cookie — no server-side store), attach a bearer ID token, and proxy calls to the Vocabulary API | Vocabulary API |

**Rule (from `vocabulary-requirements.md` §6.1):** the web client holds **no vocabulary
business rules**. The BFF may proxy, orchestrate for SSR, and manage the session, but it MUST
NOT be the home of find-or-link, uniqueness, or cascade logic — those live only in the API, so
another client cannot be forced to reimplement them. The BFF is an auth/session proxy, not a
second implementation of the domain.

### 3.2 Vocabulary API (Go on Cloud Run)

The heart of the feature. Owns every capability in `vocabulary-requirements.md` §4 and
enforces every invariant in §6.8, independent of any client.

| Subcomponent | Responsibility | Communicates With |
|--------------|----------------|-------------------|
| **REST endpoints** | Expose the vocabulary capabilities as an HTTP contract described by OpenAPI | Clients |
| **Token verification** | Verify the Firebase ID token (identity) and the App Check token (app integrity, §7.5) with the Admin SDK, derive the learner id, reject unauthenticated or unattested calls | Firebase Authentication and App Check public keys |
| **Vocabulary capabilities** | Create and edit meanings, add and edit translations, manage connections, browse and search with pagination and sort, filtered to active languages | Firestore |
| **Find or link** | Surface matching meanings and reuse-or-create translations while adding a word | Firestore |
| **Validation and invariants** | Trim and length-check terms, enforce active-language rule, enforce uniqueness and deletion rules inside Firestore transactions | Firestore |
| **Media reference manager** | Validate that a media reference is owned by the learner and mint short-lived signed URLs for upload and download | Firebase Storage |

**Why a separate Go service:** it keeps capabilities reusable across web and future
clients (§6.1); it enforces data-integrity invariants in one place inside transactions
rather than in UI code; Go has the **official Firebase Admin SDK** (Auth token
verification including the emulator, Firestore, Storage), is statically typed and
compiled, and fits Cloud Run with small images and fast starts.

### 3.3 Firebase Authentication (identity)

Provides passwordless **email-link** sign-in (US-22, NFR-11) and issues ID tokens. The
web client runs the sign-in; the API only **verifies** the resulting token. Firebase
owns the account store, token issuance, key rotation, and session refresh — none of that
is custom code.

### 3.4 Cloud Firestore (vocabulary records)

Stores learners, learning-language configuration, meanings, translations, connections,
and usage examples. Firestore is reached **only** by the API's service account; clients
have no direct access (see §7). Because Firestore has **no unique constraints**, the API
enforces uniqueness and referential rules itself, transactionally (decision 6.6).

### 3.5 Firebase Storage (media binaries)

Picture and audio **binaries** live in a per-learner path in a GCS bucket fronted by
Firebase Storage; entities hold only references. Clients transfer bytes via short-lived
signed URLs the API issues after checking ownership, so Storage is never directly
client-addressable and the API stays the authority. The picture-**search** and
audio-acquisition workflows that produce media are out of scope here.

## 4. Data Models

### 4.1 Entity Relationships (conceptual)

```mermaid
erDiagram
    LEARNER ||--o{ LEARNING_LANGUAGE : configures
    LEARNER ||--o{ MEANING : owns
    LEARNER ||--o{ TRANSLATION : owns
    MEANING ||--o{ CONNECTION : "appears in"
    TRANSLATION ||--o{ CONNECTION : "appears in"
    CONNECTION ||--o{ USAGE_EXAMPLE : embeds
    LEARNER {
        string uid PK
        string known_language
    }
    LEARNING_LANGUAGE {
        string language
        string status
    }
    MEANING {
        string id PK
        string known_term
        string known_term_normalized
        string picture_ref "optional"
        datetime created_at
        datetime updated_at
    }
    TRANSLATION {
        string id PK
        string language
        string text
        string text_normalized
        string audio_ref "optional"
        datetime created_at
        datetime updated_at
    }
    CONNECTION {
        string id PK
        string meaning_id FK
        string translation_id FK
        string notes "optional"
        string_array examples "embedded"
        datetime created_at
        datetime updated_at
    }
    USAGE_EXAMPLE {
        string sentence "embedded value"
    }
```

> **Usage examples are embedded values, not a first-class entity.** They live as an ordered
> `examples` string array on the connection document (few, small, always read and written with the
> connection), so they carry **no independent id or timestamp**. `USAGE_EXAMPLE` is shown above only
> to preserve the conceptual mapping to `vocabulary-requirements.md` §2.1. Editing examples is a
> whole-array replacement on the connection (matching the API model), which satisfies "add, edit,
> and remove a connection's usage examples" (FR-V-3.3.3) without addressing an example individually.

### 4.2 Key entities

| Entity | Purpose | Key Attributes | Relationships |
|--------|---------|----------------|---------------|
| **Learner** | The authenticated account that scopes all data; the Firebase `uid` is the identity | uid, known_language | Owns languages, meanings, translations |
| **Learning language** | A studied language with active or archived status | language, status | Belongs to learner |
| **Meaning** | A unit to remember, in the known language | known_term, known_term_normalized, picture_ref | Has many connections |
| **Translation** | A word or phrase in a learning language | language, text, text_normalized, audio_ref | Has many connections |
| **Connection** | A link between one meaning and one translation | notes, examples (embedded) | Carries its embedded usage examples |
| **Usage example** | An example sentence, embedded on the connection as an array element — not an independently identified record | sentence | Embedded value on a connection |

**Normalized lookup fields.** `known_term_normalized` and `text_normalized` (lowercased,
trimmed) back exact and prefix matching for find-or-link and search (FR-V-3.4, FR-V-3.5)
without a full-text index, and back the uniqueness rules below.

**Uniqueness and identity — enforced by the API, not the database:**
- A translation is unique per (learner, language, `text_normalized`) — the same word is
  reused, never duplicated.
- A connection is unique per (meaning, translation).
- A meaning's `known_term` is **not** unique (homonyms are distinct meanings).

> Firestore has no unique-constraint mechanism, so these are enforced by the API using
> deterministic document identifiers derived from the unique tuple plus transactional
> read-then-write (decision 6.6). The `uid` scopes every record even though it is one
> learner per account, keeping isolation explicit at the data layer.

### 4.3 Firestore modeling approach

Records are stored **per account as subcollections under the learner** — a learner
document with `learningLanguages`, `meanings`, `translations`, and `connections`
subcollections beneath it (`learners/{uid}/meanings/{id}`, and so on). Storage paths mirror
the same per-account layout.

**Why subcollections (decided):** the learner `uid` is in the path, so learner-scoping is
**structural** — a query physically cannot cross accounts, which turns isolation (NFR-1,
§6.2) from a per-query discipline into a property of the layout and removes a class of code
bugs. It also needs **fewer composite indexes**, because per-learner queries (which
dominate — browse, find-or-link lookup, list by language) never combine a `uid` filter with
an order field. The many-to-many connection and cascade deletes are unaffected: connections
live in `learners/{uid}/connections` with `meaningId`/`translationId` fields and are queried
by either side within the subtree, and Firestore transactions span the database regardless
of nesting. The only thing given up — easy cross-learner querying — is out of scope for a
single-learner product (and admin/reporting can use collection-group queries if ever
needed).

**Usage examples** default to **embedded** on the connection document (they are few, small,
and always read with the connection) rather than a nested subcollection. Composite indexes,
cursor shapes, and the embedded-vs-subcollection detail for usage examples are finalized in
**low-level design**.

### 4.4 Data lifecycle

- **Create:** meanings and translations are created directly or via find-or-link;
  connections are created when a translation is linked to a meaning.
- **Update:** editing a translation applies to every meaning it connects to; picture,
  notes, and examples are edited in place.
- **Delete:** a meaning is deletable only when it has **no connections**. Removing a
  translation removes all of its connections and their usage examples together, in one
  transaction, leaving no orphans. Re-linking a connection moves it to another meaning
  while preserving connection uniqueness.
- **Archived languages:** never deleted; their vocabulary is retained and excluded from
  view, browse, search, and new adds until un-archived. This filtering is a
  responsibility of the API read paths, not the client.
- **Media cleanup:** when a picture or audio reference is removed or replaced, the API
  deletes the owning learner's now-unreferenced binary from Storage **synchronously and
  best-effort**, after the record write that dropped the reference commits (never inside the record
  transaction — Storage is a separate store). If that delete fails, the binary is simply
  orphaned, not dangling — records never point at it. Reclaiming such orphans (and flagging a
  reference whose binary is missing) is the job of a **reconciliation sweep whose component design
  is deferred** — see §10; the product is correct without it, the sweep only reclaims cost.
- **Erasure (GDPR right to erasure, US-28):** the API can **purge a learner's entire vocabulary** —
  recursively delete the `learners/{uid}` subtree (meanings, translations, connections, embedded
  examples) and delete every media binary under the learner's Storage path. Structural per-account
  isolation (§4.3) makes this a single-subtree operation. The **account-deletion foundation** composes
  it: purge vocabulary + media, then delete the Firebase Auth user — after which no learner data
  remains in the running system. Propagation to backups is bounded (§8.4).
- **Export (GDPR access/portability, US-29):** the API can return the learner's **full vocabulary as a
  machine-readable document** (meanings, translations, connections, notes, examples, and media
  references), scoped to that `uid`.

## 5. Data Flows

### 5.1 Sign in and authenticate a call

```mermaid
sequenceDiagram
    participant U as Learner
    participant B as Web browser
    participant BFF as SvelteKit BFF
    participant Auth as Firebase Authentication
    participant API as Vocabulary API

    U->>B: Enter email address
    B->>Auth: Request passwordless sign in link
    Auth-->>U: Email with one time sign in link
    U->>B: Open the link
    B->>Auth: Complete sign in
    Auth-->>B: ID token
    B->>BFF: Post ID token to establish session
    BFF-->>B: HttpOnly session cookie
    B->>BFF: Vocabulary request with cookie and App Check token
    BFF->>API: Forward request with bearer ID token and App Check token
    API->>API: Verify ID token and App Check token, derive learner id
    API-->>BFF: Response scoped to the learner
    BFF-->>B: Response
```

A future mobile or desktop client completes sign-in with the Firebase SDK and calls the API
directly with its bearer ID token and App Check token, skipping the BFF; the API path is
identical.

**Account provisioning is a precondition, not this feature's job.** The `learners/{uid}` record and
its known/learning-language configuration are created **by the customer during first-time setup
(US-1)** — choosing the fixed known language and at least one learning language — which is a separate
feature, out of scope here (requirements §3.6, and `general-requirements.md` US-1). This feature
**assumes an already-provisioned learner** and only *reads* that configuration (FR-V-3.6) to label,
filter, and validate. It does not create the learner or pick languages. (For this feature's own tests,
a provisioned learner is seeded as a fixture — see §8.2.)

### 5.2 Add a word (find-or-link)

```mermaid
sequenceDiagram
    participant Web as Web client
    participant API as Vocabulary API
    participant FL as Find or link
    participant FS as Firestore

    Web->>API: Submit language, text, known term, extras, with token
    API->>FL: Look up meanings by normalized known term
    FL->>FS: Query the learner meanings
    FS-->>FL: Candidate meanings
    FL-->>Web: Candidate meanings to choose from
    Web->>API: Choose a candidate or proceed with none
    API->>FS: Transaction - reuse or create translation, reuse chosen or create meaning, create connection
    FS-->>API: Committed
    API-->>Web: Confirmation and updated list
```

The two exchanges above are **independent, stateless API calls** — a candidate lookup and, once the
learner has chosen (or declined), an atomic create that carries the chosen meaning selector. The API
holds no session state between them; the client carries the chosen candidate forward. The commit
runs entirely server-side in one Firestore transaction.

### 5.3 Delete a meaning (integrity check)

```mermaid
flowchart TD
    A["Learner asks to delete a meaning"] --> B{"Meaning has connections"}
    B -- "Yes" --> C["Reject and ask to clear translations first"]
    B -- "No" --> D["Delete meaning in a transaction"]
    C --> E["Done"]
    D --> E
```

### 5.4 Remove a translation (cascade) and re-link

Removing a translation deletes the translation and all of its connections and their
usage examples in one transaction, leaving no orphans. Re-linking moves a connection to a
different meaning while preserving connection uniqueness.

```mermaid
flowchart TD
    A["Learner removes a translation"] --> B["Begin transaction"]
    B --> C["Delete usage examples of its connections"]
    C --> D["Delete its connections"]
    D --> E["Delete the translation"]
    E --> F["Commit"]
    F --> G["No orphaned connections remain"]
```

```mermaid
flowchart TD
    R1["Learner re-links a connection to another meaning"] --> R2{"Target already linked to this translation"}
    R2 -- "Yes" --> R3["Reject to preserve connection uniqueness"]
    R2 -- "No" --> R4["Update connection meaning in a transaction"]
    R3 --> R5["Done"]
    R4 --> R5
```

### 5.5 Failure paths

- **Unauthenticated or expired token:** the API rejects the call before any data access;
  the client re-runs sign-in. No partial work occurs.
- **User-input errors** (empty or too-long term, a translation in an archived or unknown
  language, deleting a meaning that still has connections): the API returns a clear,
  typed validation error; the client shows a plain-language message at the field and
  nothing is written. Realizes US-24 and NFR-8.
- **System errors** (Firestore unavailable, contention, a would-be broken invariant): the
  transaction is rolled back so no partial write survives; the API returns a retriable or
  terminal error accordingly.
- **Transactions are the unit of integrity:** every multi-document change (add a word,
  remove a translation and its connections, re-link) runs as one Firestore transaction,
  so records are never left half-updated.
- **Media and record consistency:** binaries and records are two stores, so writes are
  ordered — a media reference is committed only after its upload is confirmed, and an
  app-owned binary is deleted (synchronously, best-effort) only after the reference is removed
  (§4.4). A crash between the two steps can therefore leave an **orphaned binary** (never a dangling
  reference). A reconciliation sweep to reclaim orphans and flag a missing binary is the backstop;
  its component design is **deferred** (§10). Until it exists, orphans accumulate as bounded, benign
  storage cost, not a correctness problem.

### 5.6 Account erasure and data export (GDPR)

Erasure is a cascade the account-deletion foundation orchestrates through the API; export is a single
scoped read. The vocabulary API remains the **only** principal that touches the data plane, so both go
through it (no second data-plane authority).

```mermaid
sequenceDiagram
    participant Learner
    participant Account as Account-deletion foundation
    participant API as Vocabulary API
    participant FS as Firestore
    participant ST as Firebase Storage
    participant Auth as Firebase Auth

    Learner->>Account: Delete my account, with confirmation
    Account->>API: Purge my vocabulary, with token
    API->>ST: Delete all media under learners uid path
    API->>FS: Recursively delete the learners uid subtree
    FS-->>API: Purged
    API-->>Account: Vocabulary and media erased
    Account->>Auth: Delete the Firebase user
    Auth-->>Account: Identity erased
    Account-->>Learner: Account deleted, cannot be undone
    Note over API,FS: Backups expire the erased data within the retention window - section 8.4
```

Export is `GET`-shaped: the API reads the learner's full subtree and returns it as one machine-readable
document (JSON) including media references (not the binaries; the client fetches those via signed URLs if
wanted). Both operations are scoped to the authenticated `uid` and never touch another learner.

### 5.7 Localization boundary (FR-V-6.5, NFR-2)

Learner-facing text is a **client** responsibility; the API is language-neutral. Concretely:

- Every API error carries a **stable machine-readable `code`** plus a human-readable `message`. The
  `code` is the contract; the `message` is an **English diagnostic for logs/support, not for display**.
  Clients map the `code` to a localized string in the learner's chosen interface language.
- The API stores and returns learner **content** (terms, translation text, notes, examples) verbatim
  in whatever language the learner typed — it is data, not localized by the system.
- All UI chrome, labels, and validation messaging are localized in the web client (and any future
  client), independent of the learner's known/learning languages. This keeps a new client able to
  localize fully without server changes, consistent with the client-agnostic rule (§6.1).

## 6. Key Design Decisions

### 6.1 Dedicated Cloud Run API owns capabilities; the web front end is presentation-only

**Decision:** Put all vocabulary capabilities and invariants in a standalone Go service on
Cloud Run. The web client and any future client call it; no business logic lives in
SvelteKit server-side actions.

**Rationale:** Directly satisfies client-agnostic access (§6.1) — a new mobile or desktop
client reuses everything by calling HTTP and builds only UI. Invariants are enforced once,
server-side, inside transactions.

**Alternatives considered:**
| Alternative | Why Not |
|-------------|---------|
| Firebase Callable Functions | Keeps logic server-side too, but couples clients to the Firebase SDK and gives only an informal contract — more friction for a native desktop or non-TS client, and a weaker answer to the API-model question |
| Direct Firestore access from clients with security rules | Pushes find-or-link, uniqueness, and cascade logic into every client and cannot enforce the multi-document transactional invariants; violates §6.1 |
| Logic in SvelteKit server actions | Ties capabilities to the web front end; a second client would have to reimplement them — the exact outcome §6.1 forbids |

### 6.2 REST contract, authored in TypeSpec, emitted as OpenAPI

**Decision:** Expose the API as REST. Author the contract in **TypeSpec** as the single
source of truth; **emit OpenAPI** from it; **generate** the Go server types/interfaces and
per-platform clients from that OpenAPI. The contract itself lives in a separate
**API-model document** (the TypeSpec source); this design fixes only the style and pipeline.

**Rationale:** A plain HTTP/OpenAPI contract is the most universally consumable surface
(browser, native mobile, desktop, CLI) and supports typed client generation per platform —
the concrete answer to "do we need an API model?" is **yes**. TypeSpec gives one concise,
typed source to author instead of hand-writing large OpenAPI YAML, and still produces a
standard OpenAPI spec every client can generate from. Code generation on both server and
client sides keeps the contract authoritative rather than drifting from handwritten code.

**Alternatives considered:**
| Alternative | Why Not |
|-------------|---------|
| Hand-authored OpenAPI (no TypeSpec) | Verbose to write and easy to let drift; TypeSpec is a terser typed source that emits the same OpenAPI |
| Code-first (generate OpenAPI from Go handlers) | Reverses the source of truth — the contract should drive the code, so a new client never waits on the server implementation |
| gRPC / Connect | Stronger typing but heavier tooling and a poorer browser fit (needs grpc-web/Connect) for a CRUD-shaped API |
| GraphQL | Adds a schema/resolver layer and query-cost concerns not justified by this data shape |

### 6.3 Go for the backend

**Decision:** Implement the Vocabulary API in Go.

**Rationale:** Go has the **official Firebase Admin SDK** covering ID-token verification
(including the Auth emulator), Firestore, and Storage — so the auth and data layers, and
the emulator-based integration tier, are first-class and battle-tested. Go is statically
typed and compiled, produces small Cloud Run images, and starts fast.

**Alternatives considered:**
| Alternative | Why Not |
|-------------|---------|
| Rust | No official Firebase Admin SDK; Firestore access via community crates, and the Auth **emulator** issues unsigned tokens the official SDKs handle automatically but Rust would hand-roll — real integration risk against the tier we rely on |
| TypeScript / Node | Would share types with the web app, but is not the statically-typed compiled runtime chosen for the backend |
| Python | Only compelling if the later AI-assist/import add-ons pulled the backend toward Python; not this feature |

### 6.4 Firebase Authentication, passwordless email link; API verifies tokens

**Decision:** Use Firebase-native passwordless **email-link** sign-in. The client obtains a
Firebase ID token; the API verifies it with the Admin SDK and derives the learner id.

**Rationale:** Firebase owns the account store, token issuance, key rotation, and session
refresh — the security-critical machinery is not custom code — and the Auth **emulator**
supports the integration tier with locally minted tokens. Email-link is fully native and
free-tier friendly.

**Trade-off / scope:** v1 uses the email **link only**; the "typed one-time code" idea from
early discussion is dropped for v1 (a code could be added later atop Firebase custom
tokens without changing token verification). Custom OTP and third-party auth were rejected:
custom re-owns all token/session risk, and a third-party provider sits outside the Firebase
emulator, degrading the integration tier.

### 6.5 Clients never access Firestore or Storage directly

**Decision:** All reads and writes go through the API; Firestore and Storage are reachable
only by the API's service account. Firestore security rules **deny** direct client access
as defense in depth.

**Rationale:** Keeps invariant enforcement and learner isolation single-sourced in the API
and prevents a client from bypassing business rules by writing documents directly.

**Trade-off:** No client-side realtime Firestore listeners in v1. If live updates are wanted
later, a hybrid (direct Firestore **reads** for realtime, all writes still API-only) can be
added without moving logic out of the API. Deferred (§11).

### 6.6 Invariants enforced in the API because Firestore has no unique constraints

**Decision:** Enforce translation uniqueness, connection uniqueness, the
delete-only-when-unconnected rule, and cascade delete in the API — using deterministic
document identifiers derived from the unique tuple and Firestore transactions.

**Rationale:** Firestore provides no unique indexes or foreign keys. A deterministic id (for
example derived from learner, language, and normalized text for a translation) makes a
duplicate create collide on the same document, and a transactional read-then-write closes
the check-then-act race. Cascade and integrity deletes run in one transaction so no orphans
remain.

### 6.7 Exact and prefix matching via normalized indexed fields

**Decision:** Implement find-or-link matching and search as exact (case-insensitive,
trimmed) and prefix matching over `known_term_normalized` / `text_normalized`; defer
full-text and fuzzy search.

**Rationale:** Matches requirements (§3.4.3, §3.5.3) and keeps queries to indexed
equality/range lookups Firestore serves efficiently, avoiding an external search index.

**Search scope (FR-V-3.5.3):** v1 search is **per view** — searching the meanings browse matches
`known_term_normalized`; searching a learning-language browse matches `text_normalized`. There is
**no single unified box** that returns meanings and translations merged in one ranked result set;
that would need cross-collection fan-out and merge/ranking and is deferred (§10). "Search across
`known_term` and translation text" is satisfied by the two per-view searches.

### 6.8 Media as references with signed-URL transfer

**Decision:** Store media binaries in a per-learner Storage path and keep only references on
entities; transfer bytes through short-lived signed URLs the API issues after an ownership
check.

**Rationale:** Keeps records small, keeps Storage non-client-addressable, and preserves the
API as the authority over what a learner may read or write. The acquisition workflow
(picture search, audio) is out of scope; this feature references already-stored media.

**Operational notes:** because the **browser** PUTs bytes directly to Storage against a signed
upload URL, the bucket needs **CORS** configured for the web origin (an infra/`platform` concern);
without it browser uploads fail preflight. Signed **read** URLs are short-lived bearer capabilities —
they MUST NOT be logged or cached by intermediaries, and TTLs stay short. The reference-plus-signed-URL
model also **supports a future copyright takedown** (US-26): deleting the binary and nulling the
owning entity's reference is exactly the operation §4.4 already performs — the takedown *trigger*
(an operator/admin path) is a separate feature, out of scope here.

### 6.9 Session handling: BFF for web, bearer tokens for other clients

**Decision:** The **API is always called with a bearer Firebase ID token** (1-hour, verified
per request with the Admin SDK) — stateless, and identical for every client. The **web app
uses a Backend-for-Frontend**: the browser holds an **HttpOnly session cookie** (no Firebase
token in browser JS), and the SvelteKit server manages the session (**stateless — a KMS-signed
cookie, no server-side store**) and attaches a bearer ID token when it proxies to the API. Future mobile/desktop clients call the API
directly with a bearer token. The BFF forwards a **real Firebase ID token**, so the API's
trust model does not branch by client.

**Rationale:**
- A bearer ID token is the universal, client-agnostic credential (§6.1) — mobile and desktop
  present the same thing, and the API stays stateless with no session store.
- The BFF keeps the long-lived refresh credential **out of browser JavaScript's reach** — the
  HttpOnly cookie is unreadable by page scripts, and the refresh token it carries is
  **KMS-encrypted** (unusable without the BFF's KMS decrypt permission), removing the
  XSS-exfiltration risk of a refresh token in browser storage; the BFF can also server-render
  authenticated pages.
- Forwarding an ID token (rather than having the API trust the BFF's asserted identity) keeps
  a single uniform verification path for all clients.

**Lifetime and sign-out (US-22, US-27):**
- ID token lifetime is a fixed 1 hour (not configurable); short by design, so a leaked token
  self-expires and the API needs no revocation lookup on the hot path.
- "Stay signed in until I sign out" uses persistent session state (browser `local` persistence
  for the SDK step; a long-lived server session behind the cookie).
- **Sign-out is per device** (US-27): clear the cookie; the SDK signs out locally. Because the
  session is stateless, global "sign out everywhere" bumps a **per-user `epoch`** (embedded in the
  signed cookie, so outstanding sessions fail verification) and revokes Firebase refresh tokens —
  the mechanism exists in the session design; enabling the user-facing control is an optional later
  feature, not v1.

**Trade-off:** the BFF is a proxy hop in the web request path (and the browser's App Check token is
forwarded browser to BFF to API), and there are two request paths to test (web via BFF, mobile
direct). Accepted for the stronger XSS/SSR posture; it does not affect the mobile path or the API
contract. **The browser-to-BFF mechanism is a stateless, KMS-signed session cookie** — no server-side
session store; the refresh token rides KMS-encrypted in the cookie, and the cookie signature is
verified per request with a cached KMS public key (LLD §7.4). The cost of statelessness is that
instant per-session revocation is bounded by a short cookie lifetime plus the per-user `epoch`, rather
than deleting a server-side record; the upside is no session store to operate and no BFF dependency on
Memorystore/VPC.

**Alternatives considered:**
| Alternative | Why Not |
|-------------|---------|
| Browser calls the API directly with a bearer token (client-side Firebase session) | Simpler, but the long-lived refresh token sits in browser storage (XSS-exfiltratable) and there is no SSR of authed pages |
| Session cookie for web plus the browser also calling the API directly | Two credential mechanisms to reconcile in one client; avoid |
| API trusts the BFF's asserted identity (service-to-service) | Branches the API trust model by client and makes the BFF an identity authority — larger blast radius |

## 7. Security Architecture

### 7.1 Authentication and authorization

Every vocabulary operation runs under an **authenticated Firebase identity**
(`vocabulary-requirements.md` §6.3). The learner signs in with the email link; the API is
always called with a **bearer ID token** — from the **web BFF** on behalf of the browser, or
directly from a mobile/desktop client (decision 6.9) — and verifies it with the Firebase Admin
SDK (issuer, audience, expiry, signature against Google's public keys) and derives the learner
`uid`. Every Firestore and Storage access is scoped to that `uid`, enforcing user isolation
(§6.2) server-side, independent of any client. On the web the long-lived session stays in an
HttpOnly cookie held by the BFF, never in browser JS.

### 7.2 Trust boundaries

```mermaid
flowchart TB
    subgraph untrusted["Untrusted - the client and network"]
        Client["Web or future client"]
    end

    subgraph trusted["Trusted - Google managed"]
        Auth["Firebase Authentication"]
        subgraph run["Cloud Run - Vocabulary API"]
            Verify["Verify token and scope to learner"]
            Logic["Capabilities and invariants"]
        end
        FS[("Firestore")]
        ST[("Firebase Storage")]
    end

    Client -- "sign in" --> Auth
    Client -- "bearer token over TLS" --> Verify
    Verify --> Logic
    Logic --> FS
    Logic --> ST
```

The trust boundary is the **Cloud Run API edge**. Clients are untrusted; they may hold a
token but cannot reach Firestore or Storage directly. The API's service account is the only
principal on the data plane, and Firestore rules deny direct client access as a second
layer.

### 7.3 Data protection

| Data category | At rest | In transit | Access control |
|---------------|---------|------------|----------------|
| Vocabulary records (Firestore) | Google-managed encryption at rest | TLS | API service account only; scoped to the learner `uid`; direct client access denied |
| Media binaries (Storage) | Google-managed encryption at rest | TLS; short-lived signed URLs | Per-learner path; URLs minted by the API after an ownership check |
| ID tokens | Not stored server-side | TLS | Verified per request; never logged |

No field-level or customer-managed-key encryption in v1 — Google-managed encryption plus
per-learner scoping is the posture. App integrity / anti-abuse is handled by App Check
(§7.5).

### 7.4 Untrusted media

Pictures and audio may be malformed or hostile. The API constrains accepted formats and a
maximum size, and treats a decode or validation failure as a handled error, not a crash. The
binaries are served from a per-learner path via signed URLs, never executed.

### 7.5 App integrity (App Check)

**Adopted.** App Check verifies that a request comes from the genuine app, complementing Auth
(which verifies *who* the user is). Every API call carries **two** credentials: the Firebase
**ID token** (identity) and an **App Check token** (app attestation), and the API verifies
both with the Admin SDK before doing any work.

- **Attestation providers** differ per client and are transparent to the API: **reCAPTCHA v3
  (or Enterprise)** for the web client, **App Attest / DeviceCheck** for iOS, **Play
  Integrity** for Android. Each yields a short-lived App Check token (~1 h, auto-refreshed by
  the SDK) sent in the `X-Firebase-AppCheck` header.
- **Verification** happens in the same API middleware as token verification: `verifyIdToken`
  (who) **and** App Check `VerifyToken` (genuine app); a missing or invalid App Check token is
  rejected. Custom Cloud Run backends verify App Check themselves via the Admin SDK — the
  intended pattern, since clients do not access Firestore/Storage directly.
- **Rollout is staged: monitor then enforce.** Deploy unenforced first and watch the fraction
  of traffic carrying valid tokens, then switch to enforced once legitimate clients are
  covered, so no real user is locked out. **Concrete enforce trigger:** flip to enforce when, among
  **authenticated** requests (those already carrying a valid ID token — legitimate signed-in users
  should always also carry a valid App Check token once the client ships), the **valid-App-Check
  fraction is ≥ 99% for 7 consecutive days**, after a **≥ 2-week** monitor bake, with no open
  legitimate-user reports of missing tokens. Keep a **fast rollback to monitor** if enforce causes
  lockouts. Sign-off is the maintainer (product owner). The metric feeding this is the App-Check
  coverage signal in §8.5.
- **Testing:** App Check's **debug provider** issues valid tokens to local/CI/emulator clients
  without real reCAPTCHA/attestation (or verification is skipped in emulator mode), keeping the
  emulator-based integration tier working.
- **Posture:** App Check is **defense-in-depth, not authentication or authorization** — web
  reCAPTCHA is score-based and a determined attacker can still obtain tokens. It raises the
  cost of scraping, brute force, and billing abuse; it does not replace per-learner
  authorization (§7.1).

### 7.6 Data protection and GDPR

The design is GDPR-aware by construction (NFR-12); the security-relevant mechanics:

- **Data minimization.** LASS holds only the account **email** (in Firebase Auth) and the **vocabulary
  the learner creates**. No tracking identifiers, no third-party analytics by default (telemetry is
  opt-in, NFR-9). Learner content is stored verbatim as data, not profiled.
- **Right to erasure (US-28).** Full purge of a learner's vocabulary + media + identity, orchestrated by
  the account-deletion foundation through the API (§5.6). Structural isolation makes erasure a bounded
  subtree delete, so completeness is easy to reason about.
- **Erasure vs backups.** Erased data can survive briefly in **PITR and scheduled exports** (§8.4). This
  is accepted GDPR practice **provided the backup retention is bounded and stated**: an erasure request
  is complete in the live system immediately and complete in backups once the retention window rolls off.
  Backups are encrypted and access-restricted to the same service principals. The retention window is the
  documented maximum erasure-propagation delay.
- **Access & portability (US-29).** Machine-readable export of the learner's own data (§5.6).
- **Lawful basis & processor.** Processing rests on providing the service (contract) and, for telemetry
  only, consent. The cloud provider (Google) is a **data processor/sub-processor under its DPA**, not an
  independent controller of learner data.
- **Data location (NFR-13).** Learner data currently resides in **`us-central1`** (§8.1). Serving EU
  learners from an **EU location** is a planned future step, done by provisioning an EU database/bucket
  (the Firestore location is per-database and irreversible, so this is a new-location migration, not an
  in-place change).

### 7.7 Rate limiting, DoS and DDoS protection

Abuse and denial-of-service (NFR-14) are addressed **where the traffic actually enters**. The key
topology fact: **in v1 the internet-facing surface is the web app on Firebase App Hosting — not the
Vocabulary API.** The browser hits App Hosting; the API is called only by the BFF. So protection is
layered on the real edge and the real cost centres, not on a surface that is not exposed. This is a v1
control, not deferred.

**The v1 internet edge — App Hosting (browser-facing).** App Hosting is served through Google's managed
external load balancer + Cloud CDN, which carry **always-on, standard L3/L4 volumetric DDoS protection**
at Google's edge (GFE) — automatic, no configuration — and CDN caching absorbs load on top.
Application-layer (L7) abuse on this surface is handled by **App Check** (bot gate, §7.5) and
**rate limiting in the BFF** (per-session/IP throttling before it forwards to the API). If App Hosting
supports attaching a **custom Cloud Armor policy** to its managed load balancer, per-IP L7 rate-limit
and WAF rules are added there — this is a **verify** item (App Hosting manages its own LB; if custom
Cloud Armor attachment is not exposed, the L7 throttle stays in the BFF).

**The Vocabulary API is internal in v1 — not internet-facing.** Its Cloud Run **ingress is restricted to
internal traffic**, reached only by the BFF over a **Serverless VPC connector**. It is **not reachable
from the public internet**, which removes it from the internet attack surface entirely in v1 — a
stronger control than fronting a public API with a WAF. (Direct mobile/desktop access is a future
client, so public API ingress is a future step, below.)

**Per-tenant rate limiting is a required control, but its implementation is a deferred platform
capability — not built into the vocabulary API in v1.** The requirement stands: no single authenticated
tenant should be able to run up Firestore/Storage cost or crowd out others (API model §11 gives target
budgets — e.g. writes 60/min, reads 300/min, export/erase 5/hr). But per-tenant throttling is a
**cross-cutting platform concern**, not vocabulary-specific — every service behind the platform will want
the same control — so it is designed and built **once at the platform layer** (a shared limiter, e.g. a
Redis-backed middleware or an API-gateway policy applied across services), not re-implemented per feature.
**v1 ships without it.** Until it lands, v1 abuse/cost protection leans on the layers that are present:
Google's edge L3/L4 DDoS, **App Check** (bot gate), **BFF per-session/IP throttling**, Firebase Auth's own
built-in limits, and short-lived (1-hour) ID tokens. The residual gap — no per-tenant cost/fairness cap at
the API in v1 — is accepted for the POC and closed when the platform limiter ships. When it does, its
counters need a **shared store (Memorystore/Redis) reached over the VPC connector** so a limit holds across
horizontally-scaled, stateless instances rather than being per-instance and evadable.

**Why the VPC exists — in v1 it is *only* for the internal-API path.** The Vocabulary API's ingress is
restricted to internal traffic, and a serverless caller (the BFF on App Hosting) can reach an
internal-ingress Cloud Run service only by originating its egress **inside the VPC**, via a Serverless VPC
Access connector. That BFF → API leg is the **sole** reason a VPC network + connector are provisioned in
v1. Note the consequence of the two decisions above: with the BFF session now **stateless (KMS-signed
cookie, §6.9)** and rate limiting **deferred**, **Memorystore is out of v1 entirely** — so in v1 *nothing*
is VPC-resident by nature; the connector exists purely to satisfy the internal-ingress policy. Everything
else is reachable without the VPC: Firestore, Storage, Auth, Secret Manager, Artifact Registry, and Cloud
KMS are all Google-managed services reached over `*.googleapis.com` with IAM. **Memorystore returns as the
one genuinely VPC-resident resource** (private IP, no public endpoint) when the platform rate-limiter ships
— at which point the connector carries two jobs instead of one.

**Future — when mobile/desktop clients ship.** The API must then accept **direct internet clients**, so
it becomes internet-facing. At that point it gets **its own Global External ALB + Cloud Armor** (per-IP
L7 rate-limit + WAF, over the same always-on L3/L4 DDoS) — i.e. the edge that App Hosting provides for
the web path in v1, applied to the newly-public API. **Adaptive Protection** (ML-based, Cloud Armor
Managed Protection **Plus**) is a further cost-gated upgrade. Both are deferred (§10).

## 8. Deployment Model

### 8.1 Production

```mermaid
flowchart TB
    Client["Browser - internet"]
    subgraph gcp["GCP project"]
        subgraph hosting["Firebase App Hosting - internet edge, built-in L3 L4 DDoS"]
            Web["Web client and BFF - Cloud Run"]
        end
        subgraph internal["Internal - not internet-facing"]
            Api["Vocabulary API - Cloud Run, internal ingress"]
        end
        Auth["Firebase Authentication"]
        FS[("Cloud Firestore")]
        ST[("Firebase Storage bucket")]
        SM["Secret Manager"]
        AR["Artifact Registry - API image"]
        KMS["Cloud KMS - BFF session sign plus encrypt keys"]
    end

    Client -- "HTTPS to web" --> Web
    Client -- "sign in" --> Auth
    Web -- "REST plus token over VPC" --> Api
    Web -- "sign and encrypt session" --> KMS
    Api --> FS
    Api --> ST
    Api -- "secrets" --> SM
    AR --> Api
```

*Future mobile/desktop clients call the API directly over the internet; at that point the API gains a
public Global External ALB + Cloud Armor front (§7.7). In v1 the API is internal.*

- **Web client (the internet edge):** SvelteKit on **Firebase App Hosting** (Cloud Run), auto-rollout
  from `main` (the existing backend serving `/web`). App Hosting is the browser-facing surface and sits
  behind Google's managed edge (Cloud CDN + external LB) with **built-in always-on L3/L4 DDoS**; L7
  abuse is handled by App Check + BFF throttling (§7.7).
- **Vocabulary API (internal in v1):** the Go service deployed to **Cloud Run** from a container image
  in **Artifact Registry**, built and released by CI. Its **ingress is restricted to internal traffic** —
  reached only by the BFF over a Serverless VPC connector, **not exposed to the public internet** (§7.7).
  A public ALB + Cloud Armor front is added when the direct mobile/desktop path ships (§10).
- **BFF session keys:** a **Cloud KMS** asymmetric **signing** key and a symmetric **encryption** key
  back the stateless session cookie (§6.9): the signing key signs the cookie (verified by the BFF with a
  cached public key), the encryption key wraps the refresh token carried in the cookie. No session store.
- **Deferred — per-tenant rate limiting (§7.7):** a **platform** capability, not built in v1. When it
  ships it adds a **Memorystore (Redis)** instance reached over the VPC connector; it is intentionally
  absent from the v1 resource set below.
- **Managed services:** Firestore (native mode), a Firebase Storage bucket, and Firebase
  Authentication. Their APIs (`firestore`, `firebasestorage`, `identitytoolkit`) and
  resources are added to the existing **OpenTofu** `platform` stack; `bootstrap` already
  enables Cloud Run, Artifact Registry, Secret Manager, and initializes Firebase. The v1
  resources add `vpcaccess` (Serverless VPC connector) and `compute` (the VPC network) for the
  internal-API path, plus `cloudkms` (the two BFF session keys) — **not** `redis`, which arrives with
  the deferred platform rate-limiter. The public ALB + Cloud Armor for the future mobile path is a
  later addition, not v1.
- **Secrets** live in Secret Manager, granted to the runtime service accounts; values are
  added out-of-band, never in state (consistent with the current terraform setup).
- **Region and location:** everything runs in **`us-central1`** (the `region` already set in
  `terraform/envs/dev.tfvars`, project `learning-assistant-poc`) — Cloud Run (API), App Hosting, and
  the Storage bucket. **Firestore uses the single-region `us-central1` location.** This location is
  **fixed at database creation and cannot be changed**, so it is a deliberate POC choice: single-region
  is cheaper and co-located with compute for low latency. A move to a **multi-region** location (e.g.
  `nam5`) for higher availability is a future step **if the product expands**, done by creating a new
  database and migrating data — not an in-place change. An **EU location for EU learners' data**
  (NFR-13, data residency) is the same kind of new-location step and is planned for later (§7.6).

### 8.2 Local development and integration testing

The integration tier uses the **Firebase Emulator Suite** — no real project, no spend.

```mermaid
flowchart TB
    subgraph compose["Docker compose"]
        WebE["Web app - App Hosting emulator"]
        ApiE["Vocabulary API container"]
        AuthE["Auth emulator"]
        FsE["Firestore emulator"]
    end

    WebE -- "REST plus token" --> ApiE
    WebE -- "sign in" --> AuthE
    ApiE -- "verify token" --> AuthE
    ApiE -- "records" --> FsE
```

- The **API runs as a container in `compose.yaml`**, wired to the emulators via
  `FIRESTORE_EMULATOR_HOST` and `FIREBASE_AUTH_EMULATOR_HOST` — the Firebase Admin SDK honors
  both with no code change and accepts the Auth emulator's tokens.
- **Test tiers:**
  - The **API owns its own unit and integration tests** — direct API calls against the
    Firestore emulator, minting emulator tokens against the Auth emulator. This is where the
    invariant-heavy coverage (find-or-link, uniqueness, cascade, active-language filtering)
    lives.
  - **Test-customer fixture.** Because first-time setup (US-1) is out of scope, the integration
    tests **seed a provisioned test learner** directly in the Firestore emulator before exercising
    the API: known language **English (`en`)**, with two **active** learning languages — **Spanish
    (`es`)** and **Italian (`it`)**. This gives active/cross-language coverage (browse-by-language,
    active-language filtering, multi-language meanings) without depending on the setup feature. An
    archived-language case is added by archiving one of them within a test.
  - The web **`test:integ`** (Playwright, App Hosting emulator on 5002) stays browser-driven
    and asserts the **web-to-API path**, with its API base URL pointed at the API container.
  - The web **e2e canary** runs post-deploy against the preview channel, read-mostly and
    cheap, per the existing tier rules.

### 8.3 Infrastructure requirements

| Resource | Purpose | Notes |
|----------|---------|-------|
| Cloud Run (Vocabulary API) | Runs the Go service | New; scales to zero. Cold-start latency on the first request is **accepted for now** (POC); revisit `min-instances=1` if it harms quick-add (NFR-3). **Ingress internal (BFF-only via VPC); not internet-facing in v1** |
| Serverless VPC Access connector | App Hosting/BFF → internal API (v1's only VPC use) | New |
| Cloud KMS (2 keys) | Stateless BFF session: asymmetric **signing** key + symmetric **encryption** key (§6.9) | New; `cloudkms` API on `platform` |
| Memorystore (Redis) | Shared per-tenant rate-limit counters | **Deferred — platform capability, not v1 (§7.7)**; arrives with the platform rate-limiter, reached over the VPC connector |
| Global External ALB + Cloud Armor | Public edge (per-IP L7 rate limit + WAF) for the API | **Future — added when the API goes public for the mobile path (§7.7)**; not v1 |
| Firebase App Hosting (Cloud Run) | Runs the web client; **the internet edge** | Existing backend serving `/web`; Google managed edge with **built-in L3/L4 DDoS** (§7.7) |
| Cloud Firestore (native) | Vocabulary records | New; add API + resource in `platform` |
| Firebase Storage bucket | Media binaries | New; per-learner paths |
| Firebase Authentication | Passwordless email-link sign-in | New; add `identitytoolkit` API |
| Artifact Registry | Hosts the API image | Existing API enabled in `bootstrap` |
| Secret Manager | Secrets for both services | Existing; values out-of-band |
| CI service account (WIF) | Build and deploy | Existing; see the documented SA-split follow-up |

### 8.4 Data durability and backup

The cloud store is the **sole system of record** (US-23, NFR-7; requirements §6.9) — there is no
client-local copy — so its durability is a first-class requirement, not an afterthought.

- **Firestore:** enable **Point-in-Time Recovery (PITR)** (continuous recovery within its retention
  window) and **scheduled exports** to a GCS bucket for longer-horizon/off-database recovery. Both
  are configured in the `platform` stack.
- **Storage (media):** rely on GCS durability, and enable **soft-delete / object versioning** on the
  bucket so an erroneous or malicious binary deletion is recoverable within the retention window.
- **Recovery expectation:** the target is restoring the learner's vocabulary and media after
  accidental loss or corruption; exact RPO/RTO numbers and the restore runbook are a hardening-phase
  detail, but the mechanisms above are provisioned from day one.
- **Bounded retention for erasure (GDPR).** Backup retention is **explicitly bounded** — a suggested
  starting point is **PITR 7 days** and **scheduled exports kept 30 days**, then auto-expired. That
  window is the **maximum time erased data (US-28) can persist in backups**; after it, the erasure is
  complete everywhere. Export files and PITR are encrypted and restricted to the same service principals
  as live data. Restoring a backup after an erasure MUST re-apply pending erasures (a documented step in
  the restore runbook).

### 8.5 Observability and operational readiness

**Instrumentation — OpenTelemetry (vendor-neutral).** The Go API is instrumented with the **OpenTelemetry
(OTel)** SDK for metrics and traces, exporting to Google-managed backends: **metrics → Cloud
Monitoring**, **traces → Cloud Trace**. OTel is chosen deliberately — it keeps instrumentation
backend-agnostic (consistent with the W3C `traceparent` choice and the "client-agnostic API is the
migration seam, lock-in stays contained" stance, §9): the backend can be swapped by changing an exporter,
not the code.

- **Logging:** the API emits **structured JSON logs to stdout** (Cloud Run ingests them into **Cloud
  Logging**), keyed by `request_id`; per the security posture, **no vocabulary content** (terms,
  translation text, notes, examples) is logged — only ids, error `code`s, and the learner `uid`.
- **Tracing:** the API honors inbound W3C `traceparent` and originates one when absent; the web BFF
  forwards the browser's trace context, so a request is followable browser → BFF → API → Firestore.
- **Metrics:** **RED metrics** (Rate, Errors, Duration) **per operation** via OTel, plus Firestore
  contention/`UNAVAILABLE` and transaction-retry counts, and **two design-specific signals** — the **App
  Check token-coverage fraction** (the gate for flipping App Check from monitor to enforce, §7.5) and
  (once it exists) the **reconciliation-sweep** run/health (ARCH-1, §10). **Cardinality rule:** `uid` and
  `request_id` are **never** metric labels (they would explode cardinality and cost); they live in
  logs/traces only. Metrics are labelled by operation and status.
- **Dashboards, alerts, uptime — defined as code (no console clicking).** Dashboards
  (`google_monitoring_dashboard`), alert policies (`google_monitoring_alert_policy`), and uptime checks
  (`google_monitoring_uptime_check_config`) are declared as **OpenTofu resources in the `platform`
  stack** — versioned, reviewable, reproducible. A health endpoint on the API backs Cloud Run readiness
  and the uptime check.
- **No third-party telemetry processor in v1.** All observability stays within the existing GCP
  processor boundary (Cloud Monitoring/Trace/Logging) — no new sub-processor, no telemetry egress, so
  nothing to add to the GDPR posture (§7.6). If richer dashboards are wanted later, **self-hosted Grafana
  on Cloud Run** (dashboards-as-code, Cloud Monitoring as the data source, no external DB) is the
  no-third-party upgrade path; **Grafana Cloud** would be a third-party sub-processor and is a deliberate
  later choice, not v1. Because instrumentation is OTel, either is a config/exporter change, not a
  rewrite.

### 8.6 Platform and pipeline security controls

These are the architecture/deployment-level controls the threat model calls for (mitigations
M-8, M-11, M-12, M-18, M-19, M-20). Code-level web-session hardening (CSRF, CSP) is a low-level-design
concern and is tracked there.

- **Least-privilege runtime service accounts (M-18).** The Vocabulary API's attached service account is
  granted **only** Firestore (datastore user) and Storage (object admin on its bucket) plus Secret
  Manager accessor for its own secrets — nothing project-wide. No key files; identity is via ADC. This
  bounds the blast radius of an API compromise (threat T-19). The web/BFF runtime SA is separate and
  even narrower (it calls only the API). Both are declared in the `platform` stack.
- **Firestore rules deployed and verified (M-12).** The deny-all client rules are part of the `platform`
  stack, and CI **asserts they are deployed** (a smoke check that an unauthenticated/direct client read
  is denied) so a missing-rules regression fails the pipeline rather than silently exposing data
  (threat T-12).
- **Private Storage bucket (M-12, SEC-1).** The media bucket uses **uniform bucket-level access** with
  **no public/`allUsers` grants**; access is only via API-minted signed URLs. **CORS** is restricted to
  the web origin(s) so browser uploads work without opening the bucket. IaC forbids public access.
- **Signed-URL handling (M-11).** Signed upload/download URLs are **never written to logs** and carry
  **short TTLs** (minutes, not hours); they are treated as short-lived secrets (threat T-11).
- **CI/CD supply-chain controls (M-8, M-20).** The pipeline runs **dependency scanning** (`govulncheck`
  for Go, `pnpm audit`/equivalent for web) and **container image scanning** before deploy, and **pins
  GitHub Actions to commit SHAs**. Deploy identity is **WIF** (no static keys). The CI service account is
  **split** into a deploy-only SA and an infra/OpenTofu SA (the documented follow-up, §10) so a
  compromised deploy job cannot rewrite infrastructure (threats T-8, T-20).
- **Container hardening (M-19).** The API image runs as a **non-root** user on a **read-only root
  filesystem** from a **minimal base image**. In v1 the API makes **no outbound calls to
  arbitrary/attacker-influenced destinations** — its egress is limited to Google APIs (Firestore,
  Storage, Secret Manager, token-verification keys), which keeps the SSRF surface effectively nil until
  picture-search/US-18 later introduces one.

## 9. Technology Choices

| Category | Choice | Rationale |
|----------|--------|-----------|
| Backend language | Go | Official Firebase Admin SDK (Auth incl. emulator, Firestore, Storage); statically typed, compiled; small fast Cloud Run images |
| Backend runtime | Cloud Run | Container service; scales to zero; same platform family as App Hosting |
| API style | REST | Universal client contract; CRUD-shaped; browser-friendly |
| API contract source | TypeSpec emitting OpenAPI; codegen to Go and clients | Concise typed source of truth; standard OpenAPI for every client; detailed design in a separate API-model doc |
| Web framework | SvelteKit (Svelte 5, adapter-node) | Existing web app; SSR on App Hosting; also hosts the BFF |
| Web runtime | Firebase App Hosting (Cloud Run) | Existing backend, auto-rollout from main |
| Web session | BFF with a **stateless, KMS-signed HttpOnly cookie** (no server-side store); API called with a bearer ID token | Keeps tokens off browser JS (XSS-resistant), enables SSR, no session store to operate; mobile/desktop call the API directly (§6.9) |
| Authentication | Firebase Authentication, passwordless email link | Managed identity and tokens; emulator support; free |
| Token handling | Firebase Admin SDK for Go (verify ID tokens) | Server-side verification incl. emulator mode |
| App integrity | App Check — reCAPTCHA (web), App Attest / Play Integrity (mobile); verified at the API | Anti-abuse defense-in-depth; monitor-then-enforce rollout (§7.5) |
| Web edge (v1) | Firebase App Hosting managed edge (Cloud CDN + external LB) | Built-in always-on L3/L4 DDoS for the browser-facing surface; L7 via App Check + BFF throttle (§7.7) |
| API exposure (v1) | Cloud Run **internal ingress**, BFF-only over a Serverless VPC connector | API not internet-facing in v1; public ALB + Cloud Armor added for the future mobile path (§7.7, §10) |
| Web session (BFF) | Stateless **KMS-signed cookie**; refresh token KMS-encrypted in-cookie; no session store (§6.9) | Cloud KMS signing + encryption keys; per-user `epoch` for global revocation |
| Per-tenant rate limiting | **Deferred platform capability** — not built in v1 (§7.7) | v1 leans on edge DDoS + App Check + BFF throttle + short-lived tokens; Memorystore returns with the platform limiter |
| Observability | OpenTelemetry → Cloud Monitoring (metrics) + Cloud Trace + Cloud Logging | Vendor-neutral instrumentation; RED metrics; dashboards/alerts/uptime as code in OpenTofu; no third-party processor in v1; Grafana a swappable later option (§8.5) |
| Primary datastore | Cloud Firestore (native) | Cloud, per-account records; invariants enforced by the API |
| Media storage | Firebase Storage (GCS bucket), references on entities | Keeps records small; non-client-addressable via signed URLs |
| Matching and search | Normalized indexed fields, exact and prefix | Requirements §3.4.3, §3.5.3; no external search index |
| Infrastructure as code | OpenTofu (bootstrap plus platform stacks) | Existing setup; add Firestore, Storage, Auth resources to platform |
| Image registry | Artifact Registry | Hosts the API container image |
| Secrets | Secret Manager | Values out-of-band, never in state |
| Local and integ testing | Firebase Emulator Suite (Auth, Firestore) via docker compose; Go tests for the API; Playwright/Vitest for the web | Emulator-only integration, no paid project |
| CI/CD | GitHub Actions with Workload Identity Federation | Existing pipeline |

**On vendor lock-in (accepted deliberately).** The stack is end-to-end Firebase/GCP — Auth,
Firestore, Storage, App Check, App Hosting, Cloud Run. That coupling is **the point**: the managed
identity, attestation, and datastore machinery is exactly the security-critical code we choose not to
own for a single-maintainer POC. The **client-agnostic API (§6.1) is also the migration seam** — swapping
the datastore or auth provider later is contained behind the API and does not touch any client. Lock-in
is a conscious trade, not an oversight; it is revisited only if scale or cost economics change.

## 10. What This Design Defers

- [ ] **Detailed API design** — resources, payloads, status codes, pagination cursors —
      authored in TypeSpec in a separate API-model document, and the Go/OpenAPI codegen setup
      (LLD)
- [ ] Firestore composite indexes, cursor shapes, and the usage-example embed detail —
      low-level design (the layout is decided: per-account subcollections, §4.3)
- [ ] AI-assisted vocabulary building and file import — separate paid add-ons (US-19, US-20)
- [ ] Picture-search workflow — separate feature (US-18); this feature references
      already-stored pictures only
- [ ] Audio-acquisition workflow — audio is referenced only
- [ ] Progress tracking and training — later phases
- [ ] Full-text, substring, and fuzzy search — v1 is exact and prefix
- [ ] **Unified cross-entity search** (one box over meanings and translations, merged/ranked) —
      v1 is per-view search (§6.7)
- [ ] **Media-reconciliation sweep component** (reclaim orphaned binaries, flag missing binaries) —
      the trigger/runtime/cadence design is postponed; synchronous best-effort delete is the primary
      mechanism (§4.4, §5.5), so the product is correct without the sweep
- [ ] **Copyright-takedown trigger** (US-26) — the media model already supports deleting a binary and
      nulling its reference (§6.8); the operator/admin path that initiates a takedown is a separate feature
- [ ] A typed one-time sign-in code — v1 is email-link only
- [ ] Client-side realtime updates (`onSnapshot`) — **deferred**; revisit for multi-device /
      multi-tab live sync via the read-hybrid (direct Firestore reads in the browser, writes
      still API-only). Not a web limitation — architected out by decision 6.5
- [ ] App Check **enforce cutover** — App Check is adopted (§7.5); only the monitor-then-enforce
      rollout timing is a hardening step
- [ ] **Public API ingress for the direct mobile/desktop path** — v1 keeps the Vocabulary API **internal**
      (BFF-only); when the API goes public it gains its own **Global External ALB + Cloud Armor** (per-IP
      L7 rate limit + WAF), the edge App Hosting provides for the web path in v1 (§7.7)
- [ ] **Per-tenant rate limiting — platform capability, deferred** (§7.7). The requirement stands
      (cost/fairness per tenant, budgets in API §11) but it is a **cross-cutting platform concern**, built
      once at the platform layer (shared Redis-backed limiter or gateway policy), **not** in the vocabulary
      API in v1. Brings back a **Memorystore (Redis)** instance on the VPC connector when it lands. v1 relies
      on edge DDoS + App Check + BFF throttle + short-lived tokens meanwhile.
- [ ] Cloud Armor **Adaptive Protection** (ML-based, Managed Protection **Plus**) — a further cost-gated
      upgrade over Cloud Armor Standard (§7.7)
- [ ] **Verify** whether a custom Cloud Armor policy can attach to the App Hosting managed LB for L7
      per-IP/WAF rules; if not, that throttling stays in the BFF (§7.7)
- [ ] Global "sign out everywhere" — per-device sign-out is in v1 (§6.9). The stateless session design
      already provides the mechanism (bump the per-user `epoch` + revoke Firebase refresh tokens); only the
      user-facing control is a later feature
- [ ] Field-level or customer-managed-key encryption — Google-managed encryption in v1
- [ ] Splitting the CI service account into deploy-only and tofu-only — documented follow-up
- [ ] **Account-deletion foundation** (the delete-account confirmation UX and the Firebase-user
      deletion step) — this feature provides the vocabulary **purge and export** capabilities it invokes
      (§5.6, GDPR US-28/US-29); the orchestrating foundation is a separate piece, like sign-in
- [ ] **EU data-residency location** — planned for EU learners (NFR-13, §7.6); a new-location provision,
      since Firestore location is per-database and irreversible

## 11. Open Questions

All architectural decisions for this feature are resolved. Remaining items are deferred
hardening or later-phase work, tracked in §10 — none blocks the low-level design or the
API-model document.

---

*This is a high-level architecture document. Detailed API design lives in the API-model
document; code structure, class design, and Firestore/index specifics belong in the
low-level design.*
