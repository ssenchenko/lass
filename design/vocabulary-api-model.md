# LASS Vocabulary — API Model

**API Style:** REST (HTTP + JSON)
**Scope:** New API
**Contract Artifact:** embedded **TypeSpec** below (§3) — the source of truth. OpenAPI is
emitted from it; the Go server and per-platform clients are generated from that OpenAPI.

---

## 1. Overview

This is the client-agnostic contract for the **Phase 1 vocabulary feature** — creating and
managing meanings, translations, and connections; the find-or-link add-a-word flow; and
browse/search. It is consumed by the web BFF today and, unchanged, by a future mobile or
desktop client. Every operation runs under an authenticated Firebase identity and is scoped to
that learner.

**Requirements reference:** `design/vocabulary-requirements.md`
**High-level design reference:** `design/vocabulary-high-level-design.md`

The contract is authored in TypeSpec (per HLD decision 6.2); this document embeds it and
specifies every operation's inputs, outputs, errors, and auth so it can be reviewed as the
contract without reading code.

---

## 3. Contract Artifact

> Source of truth. The emitted OpenAPI is a build artifact; do not hand-edit it.

```typespec
import "@typespec/http";
import "@typespec/openapi";

using TypeSpec.Http;
using TypeSpec.OpenAPI;

/**
 * LASS Vocabulary API — Phase 1 vocabulary building and management.
 * Source of truth for the REST contract; OpenAPI + clients are generated from this.
 */
@service({ title: "LASS Vocabulary API" })
@info({ version: "1.0.0" })
@server("https://api.lass.example/v1", "v1")
namespace Lass.Vocabulary;

// ---- Common ----

@error
@doc("Consistent error shape returned by every operation.")
model Error {
  @doc("Stable, machine-readable code (NOT an HTTP status).") code: string;
  message: string;
  requestId: string;
}

alias LanguageStatus = "active" | "archived";
alias MediaKind = "picture" | "audio";
alias MatchMode = "exact" | "prefix";
alias SortOrder = "recency" | "alpha";

@doc("A usage-example sentence (length-limited, FR-V-6.7).")
@maxLength(500)
scalar ExampleSentence extends string;

@doc("A reference to stored media, plus a short-lived read URL when returned on an entity.")
model MediaRef {
  mediaRef: string;
  @doc("Short-lived signed read URL; present on reads, absent on writes.") url?: url;
  expiresAt?: utcDateTime;
}

@doc("OP-14 read response — url and expiresAt are always present.")
model MediaReadUrl {
  mediaRef: string;
  url: url;
  expiresAt: utcDateTime;
}

@doc("A single page of a collection.")
model Page<T> {
  items: T[];
  @doc("Opaque cursor. Absent/null when there are no more pages.") nextToken?: string;
}

// ---- Response helpers (pin success status codes into the emitted OpenAPI) ----

@doc("201 Created, entity in the body.")
model Resp201<T> {
  @statusCode _: 201;
  @body body: T;
}

@doc("204 No Content.")
model Resp204 {
  @statusCode _: 204;
}

// ---- Resources ----

model LearningLanguage {
  language: string;
  status: LanguageStatus;
}

model Profile {
  knownLanguage: string;
  learningLanguages: LearningLanguage[];
}

model Meaning {
  id: string;
  knownTerm: string;
  picture?: MediaRef;
  createdAt: utcDateTime;
  updatedAt: utcDateTime;
}

model Translation {
  id: string;
  language: string;
  text: string;
  audio?: MediaRef;
  createdAt: utcDateTime;
  updatedAt: utcDateTime;
}

model Connection {
  id: string;
  meaningId: string;
  translationId: string;
  notes?: string;
  @doc("Usage-example sentences, embedded on the connection.") examples: string[];
  createdAt: utcDateTime;
  updatedAt: utcDateTime;
}

@doc("A meaning with its connections to translations in ACTIVE languages.")
model MeaningDetail {
  ...Meaning;
  connections: ConnectionWithTranslation[];
}

model ConnectionWithTranslation {
  id: string;
  translation: Translation;
  notes?: string;
  examples: string[];
}

@doc("A translation with the meanings it connects to (browse by learning language).")
model TranslationDetail {
  ...Translation;
  meanings: ConnectionWithMeaning[];
}

model ConnectionWithMeaning {
  connectionId: string;
  meaningId: string;
  knownTerm: string;
  notes?: string;
  examples: string[];
}

// ---- Request bodies ----

model CreateMeaningRequest {
  @minLength(1) @maxLength(200) knownTerm: string;
  @doc("mediaRef from POST /media:createUploadUrl after upload.") pictureRef?: string;
}

model UpdateMeaningRequest {
  @minLength(1) @maxLength(200) knownTerm?: string;
  @doc("mediaRef to attach/replace; null to remove; omit to leave unchanged.")
  pictureRef?: string | null;
}

model MeaningById { meaningId: string; }
model MeaningByTerm { @minLength(1) @maxLength(200) knownTerm: string; }
@doc("Exactly one of these forms MUST be supplied.")
alias MeaningSelector = MeaningById | MeaningByTerm;

@doc("Find-or-link add-a-word. Reuses or creates the translation, reuses the selected or " +
     "creates a new meaning, and creates the connection — atomically.")
model AddTranslationRequest {
  language: string;
  @minLength(1) @maxLength(200) text: string;
  meaning: MeaningSelector;
  audioRef?: string;
  @maxItems(50) examples?: ExampleSentence[];
  @maxLength(2000) notes?: string;
}

model AddTranslationResult {
  translation: Translation;
  meaning: Meaning;
  connection: Connection;
}

model UpdateTranslationRequest {
  @minLength(1) @maxLength(200) text?: string;
  @doc("mediaRef to attach/replace; null to remove; omit to leave unchanged.")
  audioRef?: string | null;
}

model UpdateConnectionRequest {
  @doc("Re-link: point the connection at a different meaning.") meaningId?: string;
  @maxLength(2000) notes?: string | null;
  @doc("Full replacement of the embedded examples array.")
  @maxItems(50) examples?: ExampleSentence[];
}

model CreateUploadUrlRequest {
  kind: MediaKind;
  contentType: string;
}

model CreateUploadUrlResult {
  mediaRef: string;
  uploadUrl: url;
  expiresAt: utcDateTime;
}

@doc("A complete, machine-readable export of the caller's own vocabulary (GDPR access/portability). " +
     "Contains references to media, not the binaries themselves.")
model VocabularyExport {
  exportedAt: utcDateTime;
  profile: Profile;
  meanings: Meaning[];
  translations: Translation[];
  connections: Connection[];
}

// ---- Common headers ----

model AuthHeaders {
  @doc("Bearer <Firebase ID token>.") @header("Authorization") authorization: string;
  @header("X-Firebase-AppCheck") appCheck: string;
}

model IdempotencyHeader {
  @header("Idempotency-Key") idempotencyKey?: string;
}

// ---- Operations ----

@route("/profile")
@tag("Profile")
interface Profiles {
  @get get(...AuthHeaders): Profile | Error;
}

@route("/meanings")
@tag("Meanings")
interface Meanings {
  @post create(
    ...AuthHeaders, ...IdempotencyHeader,
    @body body: CreateMeaningRequest,
  ): Resp201<Meaning> | Error;

  @get list(
    ...AuthHeaders,
    @query q?: string,
    @query knownTerm?: string,
    @doc("Defaults to `exact` when `knownTerm` is supplied (find-or-link lookup), " +
         "`prefix` for a `q` search.")
    @query match?: MatchMode,
    @query sort?: SortOrder,
    @query maxResults?: int32,
    @query nextToken?: string,
  ): Page<Meaning> | Error;

  @get read(...AuthHeaders, @path id: string): MeaningDetail | Error;

  @patch update(
    ...AuthHeaders, @path id: string,
    @body body: UpdateMeaningRequest,
  ): Meaning | Error;

  @delete delete(...AuthHeaders, @path id: string): Resp204 | Error;
}

@route("/translations")
@tag("Translations")
interface Translations {
  @post add(
    ...AuthHeaders, ...IdempotencyHeader,
    @body body: AddTranslationRequest,
  ): Resp201<AddTranslationResult> | Error;

  @get list(
    ...AuthHeaders,
    @query language?: string,
    @query q?: string,
    @query sort?: SortOrder,
    @query maxResults?: int32,
    @query nextToken?: string,
  ): Page<TranslationDetail> | Error;

  @patch update(
    ...AuthHeaders, @path id: string,
    @body body: UpdateTranslationRequest,
  ): Translation | Error;

  @delete delete(...AuthHeaders, @path id: string): Resp204 | Error;
}

@route("/connections")
@tag("Connections")
interface Connections {
  @doc("Re-link (move to a different meaning) and/or edit notes and examples.")
  @patch update(
    ...AuthHeaders, @path id: string,
    @body body: UpdateConnectionRequest,
  ): Connection | Error;

  @doc("Detach one meaning-translation pairing, leaving both entities and their other links. " +
       "Rejected with CANNOT_ORPHAN_TRANSLATION if it is the translation's last connection " +
       "(delete the translation instead).")
  @delete delete(...AuthHeaders, @path id: string): Resp204 | Error;
}

@route("/media")
@tag("Media")
interface Media {
  @post @route(":createUploadUrl") createUploadUrl(
    ...AuthHeaders,
    @body body: CreateUploadUrlRequest,
  ): CreateUploadUrlResult | Error;

  @get @route("/{mediaRef}") readUrl(...AuthHeaders, @path mediaRef: string): MediaReadUrl | Error;
}

@route("/export")
@tag("Account data (GDPR)")
interface Export {
  @doc("Return the caller's full vocabulary as one machine-readable document (GDPR access/portability, " +
       "US-29). Scoped to the caller; never includes another learner's data.")
  @get export(...AuthHeaders): VocabularyExport | Error;
}

@route("/account-data")
@tag("Account data (GDPR)")
interface AccountData {
  @doc("Permanently erase ALL of the caller's vocabulary, embedded examples, notes, and media, plus " +
       "the caller's profile record (GDPR right to erasure, US-28). Irreversible. Naturally idempotent " +
       "(a second call finds nothing). Invoked by the account-deletion foundation, which then deletes " +
       "the Firebase identity. Does not delete the identity itself.")
  @delete erase(...AuthHeaders): Resp204 | Error;
}
```

---

## 4. Authentication & Authorization

### 4.1 Authentication

**Mechanism:** Firebase **JWT bearer ID token** in `Authorization: Bearer <token>`, verified
server-side with the Firebase Admin SDK, **plus** a Firebase **App Check** token in
`X-Firebase-AppCheck`. Both are verified on every request; either missing/invalid →
`UNAUTHENTICATED`. On the web the token is attached by the BFF; mobile/desktop send it
directly (HLD §6.9, §7.5). Token acquisition, lifetime, and refresh are the auth foundation
(HLD §6.4/§6.9), not part of this contract.

### 4.2 Authorization Model

**Per-learner isolation.** The learner `uid` derived from the verified token scopes every
read and write. There are no roles or scopes. A caller may only access resources they own;
referencing another learner's resource id returns `RESOURCE_NOT_FOUND` (not
`PERMISSION_DENIED`) so ids are not enumerable.

### 4.3 Per-Operation Auth Matrix

| Operation | Auth Required | Authorization Check |
|-----------|---------------|---------------------|
| All operations (§6) | **Yes** — bearer ID token + App Check | Resource must be owned by the caller `uid` |

*No operation is exempt from auth.*

---

## 5. Error Model

### 5.1 Error Shape

Every operation returns the same body on failure (the `Error` model in §3):

```json
{
  "code": "MEANING_HAS_CONNECTIONS",
  "message": "Meaning 'm_01H…' still has connections; remove its translations first.",
  "requestId": "req_01HX…"
}
```

`code` is a stable string a client switches on; `message` is human-readable and MAY change;
`requestId` is echoed for support/tracing (§12). A single parser handles every response.

> **Field naming.** All wire fields use **camelCase**, matching the TypeSpec source of truth
> (§3). The API-standards' illustrative `request_id`/`next_token`/`max_results` map to
> `requestId`/`nextToken`/`maxResults` here.

### 5.2 Error Code Taxonomy

| Code | HTTP | When | Retryable? |
|------|------|------|------------|
| `INVALID_ARGUMENT` | 400 | Malformed/invalid input (empty or too-long term, bad `match`, `maxResults` out of range, both/neither meaning selector) | No |
| `LANGUAGE_NOT_ACTIVE` | 400 | Translation language is archived or not one of the learner's learning languages | No |
| `PAGINATION_TOKEN_INVALID` | 400 | `nextToken` malformed, or filters/identity do not match the token | No |
| `PAGINATION_TOKEN_EXPIRED` | 400 | `nextToken` past its TTL | No (restart) |
| `UNAUTHENTICATED` | 401 | Missing/invalid ID token or App Check token | No |
| `RESOURCE_NOT_FOUND` | 404 | Referenced meaning/translation/connection/media not found or not owned | No |
| `MEANING_HAS_CONNECTIONS` | 409 | Deleting a meaning that still has connections | No (clear first) |
| `CANNOT_ORPHAN_TRANSLATION` | 409 | Deleting a connection that is a translation's last one | No (delete the translation instead) |
| `DUPLICATE_CONNECTION` | 409 | A connection already exists for (meaning, translation) | No |
| `IDEMPOTENCY_KEY_CONFLICT` | 409 | Same `Idempotency-Key` reused with a different request body | No |
| `RATE_LIMITED` | 429 | Per-caller limit exceeded | Yes, with backoff (`Retry-After`) |
| `INTERNAL` | 500 | Unexpected server error | Yes, with backoff |
| `UNAVAILABLE` | 503 | Transient datastore contention/unavailability | Yes, with backoff |

Every operation's error cases in §6 draw from this taxonomy. `PERMISSION_DENIED` is
intentionally absent — non-owned resources return `RESOURCE_NOT_FOUND` (§4.2).

---

## 6. Operations

### 6.1 Operation Index

| ID | Operation | Mutates? | Auth | Idempotent? |
|----|-----------|----------|------|-------------|
| OP-1 | `GET /v1/profile` | No | uid | Yes (read) |
| OP-2 | `POST /v1/meanings` | Yes | uid | Via `Idempotency-Key` |
| OP-3 | `GET /v1/meanings` | No | uid | Yes (read) |
| OP-4 | `GET /v1/meanings/{id}` | No | uid | Yes (read) |
| OP-5 | `PATCH /v1/meanings/{id}` | Yes | uid | Naturally (partial replace) |
| OP-6 | `DELETE /v1/meanings/{id}` | Yes | uid | Yes (semantic) |
| OP-7 | `POST /v1/translations` | Yes | uid | Via `Idempotency-Key` (find-or-link) |
| OP-8 | `GET /v1/translations` | No | uid | Yes (read) |
| OP-9 | `PATCH /v1/translations/{id}` | Yes | uid | Naturally (partial replace) |
| OP-10 | `DELETE /v1/translations/{id}` | Yes | uid | Yes (semantic, cascade) |
| OP-11 | `PATCH /v1/connections/{id}` | Yes | uid | Naturally (partial replace) |
| OP-12 | `DELETE /v1/connections/{id}` | Yes | uid | Yes (semantic) |
| OP-13 | `POST /v1/media:createUploadUrl` | Yes | uid | Safe to retry (mints a new slot) |
| OP-14 | `GET /v1/media/{mediaRef}` | No | uid | Yes (read) |
| OP-15 | `GET /v1/export` | No | uid | Yes (read) |
| OP-16 | `DELETE /v1/account-data` | Yes | uid | Yes (semantic, erasure) |

**Input validation limits (FR-V-6.7), enforced server-side and emitted into the OpenAPI:**
`knownTerm` and translation `text` 1–200 chars; `notes` ≤ 2000 chars; each example sentence
≤ 500 chars; `examples` ≤ 50 items. Violations → `INVALID_ARGUMENT`. These are declared on the
request models in §3 (`@minLength`/`@maxLength`/`@maxItems`) so generated clients validate them too.

### 6.2 OP-1 · GET /v1/profile
**Purpose:** Return the learner's fixed known language and their learning languages with
active/archived status (FR-V-3.6), so clients can label meanings and populate/filter choices.
**Request:** headers only.
**Response 200:** `Profile`.
**Errors:** `UNAUTHENTICATED`, `INTERNAL`.
**Idempotency:** read.

### 6.3 OP-2 · POST /v1/meanings
**Purpose:** Create a meaning with a required `knownTerm` and optional `pictureRef`
(FR-V-3.1.1).
**Request:** `CreateMeaningRequest`; optional `Idempotency-Key` header.
**Response 201:** `Meaning`.
**Errors:** `INVALID_ARGUMENT` (empty/too-long term; `pictureRef` not a stored, owned media
ref), `IDEMPOTENCY_KEY_CONFLICT`, `UNAUTHENTICATED`, `INTERNAL`.
**Idempotency:** `Idempotency-Key` (§8). `knownTerm` is **not** unique — homonyms are distinct
meanings — so without a key a retry creates a second meaning.

### 6.4 OP-3 · GET /v1/meanings
**Purpose:** Browse by the known language (each meaning listed), and the find-or-link
candidate lookup (FR-V-3.5.2, FR-V-3.4.1). Search `q` matches `knownTerm` (exact/prefix);
`knownTerm` + `match=exact` is the find-or-link lookup.
**Request (query):** `q?`, `knownTerm?`, `match?` (`exact`|`prefix`), `sort?`
(`recency`|`alpha`, default `recency`), `maxResults?`, `nextToken?`. `q` and `knownTerm` are
mutually exclusive. **`match` default is context-dependent:** it defaults to **`exact`** when
`knownTerm` is supplied (so the find-or-link candidate lookup returns exact homonym candidates,
FR-V-3.4.3) and to **`prefix`** for a `q` search. Pass `match` explicitly to override.
**Response 200:** `Page<Meaning>`.
**Errors:** `INVALID_ARGUMENT` (bad `match`/`sort`/`maxResults`, `q` with `knownTerm`),
`PAGINATION_TOKEN_INVALID`, `PAGINATION_TOKEN_EXPIRED`, `UNAUTHENTICATED`, `INTERNAL`.
**Notes:** paginated (§7). Excludes nothing by language (meanings are known-language units).

### 6.5 OP-4 · GET /v1/meanings/{id}
**Purpose:** Fetch a meaning with all its connections to translations in **active** languages,
including each connection's examples and notes (FR-V-3.1.3).
**Response 200:** `MeaningDetail`.
**Errors:** `RESOURCE_NOT_FOUND`, `UNAUTHENTICATED`, `INTERNAL`.
**Notes:** archived-language connections are filtered out by the server, not the client.

### 6.6 OP-5 · PATCH /v1/meanings/{id}
**Purpose:** Edit `knownTerm` and/or the picture (FR-V-3.1.4). Omitted fields are unchanged;
`pictureRef: null` removes the picture.
**Request:** `UpdateMeaningRequest`.
**Response 200:** `Meaning`.
**Errors:** `INVALID_ARGUMENT`, `RESOURCE_NOT_FOUND`, `UNAUTHENTICATED`, `INTERNAL`.
**Idempotency:** naturally idempotent (same body → same result).

### 6.7 OP-6 · DELETE /v1/meanings/{id}
**Purpose:** Delete a meaning **only when it has no connections** (FR-V-3.1.5).
**Response 204:** empty.
**Errors:** `MEANING_HAS_CONNECTIONS` (still connected — clear its translations first),
`RESOURCE_NOT_FOUND`, `UNAUTHENTICATED`, `INTERNAL`.
**Idempotency:** semantic — deleting an already-absent meaning returns `RESOURCE_NOT_FOUND`;
a second delete of the same id is a no-op 404.

### 6.8 OP-7 · POST /v1/translations  (find-or-link add-a-word)
**Purpose:** The atomic add-a-word flow (FR-V-3.2.1, §3.4): reuse an existing translation
matching (learner, language, `text`) or create it; reuse the selected meaning or create a new
one from `knownTerm`; create the connection with `examples` and `notes` (FR-V-3.4).
**Request:** `AddTranslationRequest` — `meaning` is exactly one of `{ meaningId }` or
`{ knownTerm }`; optional `Idempotency-Key`.

```json
{
  "language": "it",
  "text": "cane",
  "meaning": { "knownTerm": "dog" },
  "examples": ["Il cane abbaia."],
  "notes": "animal"
}
```

**Response 201:** `AddTranslationResult` (`translation`, `meaning`, `connection`).
**Errors:** `INVALID_ARGUMENT` (empty/too-long `text`/`knownTerm`; both/neither selector),
`LANGUAGE_NOT_ACTIVE` (language archived or unknown), `RESOURCE_NOT_FOUND` (`meaningId` given
but not found), `DUPLICATE_CONNECTION` (this translation is already connected to this meaning),
`IDEMPOTENCY_KEY_CONFLICT`, `UNAUTHENTICATED`, `INTERNAL`, `UNAVAILABLE`.
**Idempotency:** `Idempotency-Key` (§8). Translation reuse and connection uniqueness make the
core effect self-deduplicating, but a retry without a key could append `examples` twice on an
existing connection — the key prevents that.

### 6.9 OP-8 · GET /v1/translations
**Purpose:** Browse by a single **active** learning language (each translation with its
connected meanings), and search translation text (FR-V-3.5.1, FR-V-3.5.3).
**Request (query):** `language?` (browse that language; MUST be active), `q?` (search text,
exact/prefix), `sort?` (default **`alpha`** for browse-by-language), `maxResults?`,
`nextToken?`. Supply `language`, `q`, or both.
**Response 200:** `Page<TranslationDetail>`.
**Errors:** `INVALID_ARGUMENT` (bad `sort`/`maxResults`), `LANGUAGE_NOT_ACTIVE` (archived
`language`), `PAGINATION_TOKEN_INVALID`, `PAGINATION_TOKEN_EXPIRED`, `UNAUTHENTICATED`,
`INTERNAL`.
**Notes:** results exclude translations in archived languages (FR-V-3.5.4). Paginated (§7).

### 6.10 OP-9 · PATCH /v1/translations/{id}
**Purpose:** Edit `text` and/or `audio`; edits apply to every meaning the translation connects
to (FR-V-3.2.2).
**Request:** `UpdateTranslationRequest`.
**Response 200:** `Translation`.
**Errors:** `INVALID_ARGUMENT` (would collide with an existing (learner, language, text)),
`RESOURCE_NOT_FOUND`, `UNAUTHENTICATED`, `INTERNAL`.
**Idempotency:** naturally idempotent.

### 6.11 OP-10 · DELETE /v1/translations/{id}
**Purpose:** Remove a translation entirely; its connections and their usage examples are
removed together in one transaction, leaving no orphans (FR-V-3.2.3).
**Response 204:** empty.
**Errors:** `RESOURCE_NOT_FOUND`, `UNAUTHENTICATED`, `INTERNAL`, `UNAVAILABLE`.
**Idempotency:** semantic (cascade). Second delete → 404 no-op.

### 6.12 OP-11 · PATCH /v1/connections/{id}
**Purpose:** Re-link a connection to a different meaning (`meaningId`), and/or edit `notes` and
`examples` (FR-V-3.3.2, FR-V-3.3.3). `examples` is a full-array replacement; omitted fields are
unchanged; `notes: null` clears notes.
**Request:** `UpdateConnectionRequest`.
**Response 200:** `Connection`.
**Errors:** `INVALID_ARGUMENT`, `RESOURCE_NOT_FOUND` (connection or target `meaningId`),
`DUPLICATE_CONNECTION` (target meaning already linked to this translation — preserves
uniqueness, FR-V-3.3.4), `UNAUTHENTICATED`, `INTERNAL`.
**Idempotency:** naturally idempotent (same body → same result).
**Concurrency:** `examples` is a full-array replace, so two concurrent edits from different
devices (US-23) are **last-write-wins** — the later PATCH silently overwrites the earlier one.
This is accepted for v1; optimistic concurrency (`ETag`/`If-Match` on the connection) is a
documented deferral (§10) to add if multi-device conflict on examples becomes a real problem.

### 6.13 OP-12 · DELETE /v1/connections/{id}
**Purpose:** Detach a single meaning↔translation pairing (and its embedded examples), leaving
both entities and their other links intact. Unlike re-link (which *moves* a link to another
meaning), this *removes* one link with no destination — the tool for dropping one of a shared
translation's several connections, or emptying a meaning whose translations are shared.
**Response 204:** empty.
**Errors:** `CANNOT_ORPHAN_TRANSLATION` (this is the translation's **last** connection — use
`DELETE /translations/{id}` instead; keeps the model orphan-free, symmetric with OP-6),
`RESOURCE_NOT_FOUND`, `UNAUTHENTICATED`, `INTERNAL`.
**Idempotency:** semantic. Second delete → 404 no-op.

### 6.14 OP-13 · POST /v1/media:createUploadUrl
**Purpose:** Mint a short-lived signed URL to upload a picture or audio binary directly to
Storage, plus the `mediaRef` to reference afterward (HLD §6.8). The client PUTs the bytes to
`uploadUrl`, then supplies `mediaRef` on a create/update.
**Request:** `CreateUploadUrlRequest` (`kind`, `contentType`).
**Response 200:** `CreateUploadUrlResult` (`mediaRef`, `uploadUrl`, `expiresAt`).
**Errors:** `INVALID_ARGUMENT` (unsupported `kind`/`contentType`), `UNAUTHENTICATED`,
`INTERNAL`.
**Idempotency:** no key — each call mints a fresh, independently-referenced slot; retries are
harmless (an unreferenced slot is later swept).
**Allow-list (v1):** pictures `image/jpeg`, `image/png`, `image/webp` ≤ **5 MB**; audio
`audio/mpeg`, `audio/mp4`, `audio/ogg` ≤ **2 MB**. Other `kind`/`contentType` → `INVALID_ARGUMENT`.
The content-type and a max content-length are baked into the signed URL as upload conditions,
so Storage rejects a mismatched or oversized PUT even though the client uploads out of band.
**Source-agnostic:** a picture may originate from the learner's device (this endpoint) or from
the picture-search feature (US-18, out of scope here), which produces a guardrail-compliant,
owned media ref under the same rules. The vocabulary API only ever sees an already-stored,
owned `mediaRef` and does not care how it was produced.

### 6.15 OP-14 · GET /v1/media/{mediaRef}
**Purpose:** Return a fresh short-lived signed **read** URL for an owned media ref (e.g. when a
URL embedded in an entity response has expired).
**Response 200:** `MediaReadUrl` — `url` and `expiresAt` are **always present** here (unlike the
optional `MediaRef` embedded on entities, whose URL may be absent on writes).
**Errors:** `RESOURCE_NOT_FOUND` (unknown or not owned), `UNAUTHENTICATED`, `INTERNAL`.

### 6.16 OP-15 · GET /v1/export  (GDPR access/portability)
**Purpose:** Return the caller's **entire vocabulary** as one machine-readable JSON document —
profile, meanings, translations, connections (with notes and embedded examples), and media
**references** (FR-V-6.10; `general-requirements.md` US-29). The client fetches media binaries
separately via signed read URLs (OP-14) if it wants them.
**Request:** headers only.
**Response 200:** `VocabularyExport`.
**Errors:** `UNAUTHENTICATED`, `INTERNAL`, `UNAVAILABLE`.
**Notes:** scoped strictly to the caller `uid`; never includes another learner's data. The response is
a single synchronous document (bounded by one learner's collection size); if exports ever grow large
enough to need streaming/async, that is an additive future change (§10).

### 6.17 OP-16 · DELETE /v1/account-data  (GDPR erasure)
**Purpose:** **Permanently erase all** of the caller's vocabulary — every meaning, translation,
connection, embedded example, and note — **and every media binary** under the caller's Storage path,
**and the caller's profile record** (FR-V-6.10; US-28). Structural per-account isolation makes this a
single-subtree delete. **Irreversible.**
**Request:** headers only.
**Response 204:** empty.
**Errors:** `UNAUTHENTICATED`, `INTERNAL`, `UNAVAILABLE`.
**Idempotency:** semantic — a second call finds nothing left and returns 204.
**Notes:** this erases the caller's **data**; it does **not** delete the Firebase **identity**. The
**account-deletion foundation** composes the full flow — call this, then delete the Firebase user
(HLD §5.6). Erased data persists in backups only until the bounded retention window rolls off
(HLD §8.4). Callers SHOULD gate this behind an explicit user confirmation.

---

## 7. Pagination

### 7.1 Request Parameters

| Parameter | Type | Required | Description |
|-----------|------|----------|-------------|
| `maxResults` | integer | No | Items per page. Default **25** (requirements §5). Caps at **100**; higher → `INVALID_ARGUMENT`. |
| `nextToken` | string | No | Opaque, server-issued cursor. Omit to start at the beginning. |

### 7.2 Response Shape

```json
{ "items": [ /* ... */ ], "nextToken": "opaque-string-or-null" }
```

### 7.3 Token Rules

- **Expiry:** tokens expire after **1 hour**; an expired token → `PAGINATION_TOKEN_EXPIRED`
  (restart from the beginning).
- **Identity-binding:** a token is bound to the `uid` that generated it; presenting it under a
  different identity → `PAGINATION_TOKEN_INVALID`.
- **Filter-binding:** the originating filters (`q`, `knownTerm`, `match`, `language`, `sort`)
  are encoded in the token; supplying it alongside different filters → `PAGINATION_TOKEN_INVALID`.
- **Invalid token:** malformed or tampered tokens → `PAGINATION_TOKEN_INVALID`.

### 7.4 Operations That Paginate

| Operation | Default `maxResults` | Max `maxResults` |
|-----------|-----------------------|-------------------|
| `GET /v1/meanings` | 25 | 100 |
| `GET /v1/translations` | 25 | 100 |

### 7.5 Embedded Collections

The arrays embedded on a single item are **not** separately paginated but are bounded in
practice: `MeaningDetail.connections` (OP-4) is bounded by the learner's number of active
learning languages; each `TranslationDetail.meanings` (OP-8) by how many homonym meanings share
that translation. Both are small by construction. As a defensive cap, the server returns at most
**100** embedded entries per item and truncates beyond that (a pathological homonym does not
produce an unbounded response); the low-level design owns the exact cap.

---

## 8. Idempotency

### 8.1 Per-Mutation Analysis

| Operation | Strategy | Duplicate-Call Consequence |
|-----------|----------|----------------------------|
| `POST /v1/meanings` | `Idempotency-Key` | Same key → original response; different body + same key → `IDEMPOTENCY_KEY_CONFLICT`. Without a key, a retry creates a second (homonym) meaning. |
| `POST /v1/translations` | `Idempotency-Key` | Same key → original response. Translation reuse + connection uniqueness dedupe the core effect; the key additionally prevents double-appended examples on an existing connection. |
| `POST /v1/media:createUploadUrl` | None | Each call mints a new slot; unreferenced slots are swept. Safe to retry. |
| `PATCH /v1/meanings/{id}`, `PATCH /v1/translations/{id}`, `PATCH /v1/connections/{id}` | Natural | Partial replace — last write wins. |
| `DELETE …` (meaning, translation, connection) | Natural | First delete succeeds (204); subsequent → `RESOURCE_NOT_FOUND` no-op. |

### 8.2 Idempotency-Key Mechanism

- **Header:** `Idempotency-Key` (optional) on the two creating POSTs.
- **Format:** an opaque client-generated string (a UUID is recommended), max 128 chars.
- **Retention:** the key → first response is retained **24 hours**, scoped **per learner
  `uid`**. A repeat within the window replays the original status and body.
- **Conflict:** the same key with a materially different request body → `IDEMPOTENCY_KEY_CONFLICT`.
  "Materially different" is defined concretely: the server stores a hash of the **canonicalized**
  request body (JSON with object keys sorted and insignificant whitespace removed) alongside the
  key; a repeat whose canonicalized-body hash differs from the stored one conflicts, and an
  identical hash replays the original response. Header differences (including `Authorization`
  refreshes) do not count as a body difference.

---

## 9. Async & Long-Running Operations

**None.** Every operation completes within a synchronous request/response. Media transfer is a
signed-URL handoff (the client uploads/downloads directly to Storage out of band) — not a
long-running server operation, so no polling/webhook/streaming pattern is required.

---

## 10. Versioning & Compatibility

### 10.1 Versioning Strategy

**Mechanism:** URL path versioning — `/v1/...`. **Rationale:** simplest and most visible for a
browser + generated-client ecosystem; a future `/v2` can run beside `/v1`. This document
specifies **v1**.

### 10.2 Compatibility Guarantee

**Tier:** additive-only within a version; breaking changes require a new path version with
overlapping support (once `/v2` exists, `/v1` is supported for a stated window).

**Breaking (requires a new version):**
- Removing or renaming an operation, field, query param, or error `code`
- Changing a field's type, or making an optional input required
- Tightening validation on an existing input (e.g. lowering the `maxResults` cap)
- Changing an operation's semantics (e.g. `DELETE /meanings` starting to cascade)
- Adding a new `LanguageStatus`/`MatchMode`/`SortOrder` enum value a strict client may receive

**Non-breaking (allowed in v1):**
- Adding new operations, new optional request fields (with defaults), or new response fields
- Adding a new error `code` for a genuinely new condition
- Loosening validation on an existing input

### 10.3 Deprecation Policy

Deprecations are signaled with a `Deprecation` response header (and release notes). A
deprecated `/v1` surface is supported for **at least 90 days** after `/v2` is generally
available before removal.

---

## 11. Rate Limiting & Quotas

Rate limiting is a **v1 control, not deferred** — because Cloud Run scales, abuse is a billing event
from day one (threat model M-15). Where each limit is enforced follows the topology (HLD §7.7): in v1
the internet-facing surface is the **web app on App Hosting** (built-in Google edge L3/L4 DDoS; App
Check + BFF throttle for L7), while the **Vocabulary API is internal** (BFF-only), so it has no public
per-IP edge to defend yet.

- **Per-`uid` rows (this contract):** enforced **in the API** as a token bucket (steady rate + small
  burst), counters in a shared store (Memorystore) so limits hold across Cloud Run instances. These
  protect Firestore/Storage cost and fairness **regardless of caller**.
- **Per-source-IP row:** enforced at the **web edge / BFF** in v1 (the API is not public). Once the
  direct mobile path makes the API internet-facing, per-IP is enforced at the API's own **Cloud Armor**
  front (HLD §7.7). App Check (HLD §7.5) gates non-genuine apps throughout.

**Baseline limits (v1 starting points — tune from real traffic, all per 1-minute window unless noted):**

| Scope | Limit | Rationale |
|-------|-------|-----------|
| Unauthenticated / pre-auth, per source IP | **20 / min** | Sign-in triggers, rejected calls — tight; humans need very few |
| Authenticated reads (GET), per `uid` | **300 / min** | Generous for browse/search paging; far above human interaction |
| Authenticated writes (POST/PATCH/DELETE), per `uid` | **60 / min** | A person adds/edits a handful of words per minute; 60 is ample |
| Media URL minting (OP-13), per `uid` | **30 / min** | One per picture/audio attach; caps signed-URL farming |
| Export (OP-15), per `uid` | **5 / hour** | Bulk read of the whole collection; rare and expensive |
| Erasure (OP-16), per `uid` | **5 / hour** | Destructive and rare |
| Global ceiling, per `uid` | **600 / min** | Backstop across all categories |

Exceeding a limit → `RATE_LIMITED` (429) + `Retry-After`. Responses also carry proactive
`X-RateLimit-Remaining` / `X-RateLimit-Reset` headers so clients back off **before** a 429 (additive,
§10.2). **Note:** the future **import add-on** (US-20) will legitimately exceed the write limit and
needs its own higher/bulk allowance or a batch endpoint — out of scope here, flagged for that feature.

---

## 12. Observability Contract

- **Request ID:** every response — success or error — carries a request id (the `X-Request-Id`
  response header, and the `requestId` field in the `Error` body on failures). Callers MAY quote
  it in support requests.
- **Trace propagation:** the API honors an inbound `traceparent` (W3C Trace Context); if absent
  it originates one. The web BFF SHOULD forward the browser's `traceparent`.
- **No vocabulary content in logs:** per the security posture, learner field values
  (known terms, translation text, notes, examples) are not logged — only ids and error codes.

---

## 13. Out of Scope

- [ ] Picture **search** and audio **acquisition** — separate feature/foundation (US-18);
      this API references already-stored media only
- [ ] AI-assisted building and file import — separate paid add-ons (US-19, US-20)
- [ ] Progress tracking, stats, and training — later phases
- [ ] Full-text, substring, and fuzzy search — v1 is exact/prefix (`match`)
- [ ] Managing known/learning languages (setup, add, archive) — `GET /profile` is read-only
      here; the settings feature owns writes
- [ ] Realtime/streaming reads — deferred (HLD §10); this contract is request/response only
- [ ] Optimistic concurrency (`ETag`/`If-Match`) on connection example edits — v1 is
      last-write-wins (OP-11); revisit if multi-device conflict proves real (US-23)
- [ ] Deleting the Firebase **identity** — OP-16 erases the caller's *data*; the account-deletion
      foundation deletes the identity after calling it (HLD §5.6)
- [ ] Bulk **import**, sharing, and any cross-learner or admin operations — self-service export and
      erasure of the caller's **own** data are in scope (OP-15/OP-16, GDPR)

---

## 14. Open Questions

*All resolved.*

1. **Sort defaults** — resolved: `GET /v1/meanings` defaults to `recency`;
   `GET /v1/translations` browse-by-language defaults to `alpha` (OP-3, OP-8).
2. **Media allow-list** — resolved: pictures `image/jpeg`/`image/png`/`image/webp` ≤ 5 MB,
   audio `audio/mpeg`/`audio/mp4`/`audio/ogg` ≤ 2 MB, enforced at `createUploadUrl` and on the
   signed URL (OP-13).
3. **`DELETE /connections/{id}`** — resolved: kept in v1 as "detach one shared pairing," with a
   `CANNOT_ORPHAN_TRANSLATION` guard on the translation's last connection (OP-12).

---

*This document is the contract. Implementation details — handler wiring, Firestore queries and
indexes, the BFF's token forwarding — belong in the low-level design. Architectural choices —
Cloud Run, Firestore, auth mechanism — are fixed in the high-level design.*
