# LASS Vocabulary - Feature Requirements

> **Feature scope.** Phase 1 vocabulary building and management: creating and
> managing meanings and their translations, connecting translations to meanings
> across and within languages (the find-or-link flow), and browsing/searching the
> collection. Derives its model from `general-requirements.md`.
>
> **Implementation-free.** This document states *what* must be true and *which
> invariants must hold* — never *how*. It names no storage engine, framework,
> vendor, or platform; it must survive a complete change of stack without edits.
> Technology and architecture choices (web framework, cloud database, auth
> provider, media storage) live in the design documents.
>
> **Not this feature** (dependencies / later phases): the first-time setup wizard
> and full language-settings UX, progress/stats, training, picture search, and the
> AI-assisted building and import add-ons (see `general-requirements.md`
> US-18–US-20). Email sign-in itself (US-22/US-27) is a foundation delivered
> alongside this feature; this document consumes the *authenticated learner
> identity* it provides but does not specify the sign-in flow. This document
> includes only the *minimal* user-language model it reads (known language +
> learning languages with active/archived status); the settings UX that maintains
> it is a separate feature.

## 1. Overview

This feature lets a signed-in learner capture vocabulary as **meanings** (a word or
phrase in the learner's known language, optionally with a picture) and
**translations** (a word or phrase in a learning language, optionally with
pronunciation audio). Meanings and translations form a **many-to-many**
relationship: a meaning can have several translations in the same language, and a
translation can belong to several meanings. Each meaning-translation **connection**
carries its own usage examples and notes. When the learner adds a translation, the
system helps them connect it to an existing meaning or creates a new one
automatically. Browsing works by a single learning language or by the known
language; archived languages are excluded everywhere. All vocabulary belongs to the
learner's account and is reached over the network under an authenticated identity.
The same capabilities must be usable by more than one kind of client (see §6.1).

## 2. Core Concepts

### 2.1 Terminology

| Term | Definition |
|------|------------|
| **Meaning** | A unit the learner wants to remember, shown as a word or phrase in the known language, optionally with a picture. Owned by one learner. |
| **Translation** | A word or phrase in one learning language, optionally with pronunciation audio. Owned by one learner. Reused across meanings rather than duplicated. |
| **Connection** | A link between one meaning and one translation. Carries the usage examples and notes specific to that pairing. |
| **Usage example** | An example sentence attached to a connection. There may be several per connection. |
| **Known language** | The learner's fixed reference language (set once at setup). The language a meaning's term is written in. |
| **Learning language** | A language the learner studies. Has a status of active or archived. |
| **Find-or-link** | The flow that, while adding a translation, surfaces existing meanings/translations to connect to, or creates a new meaning when none matches. |

### 2.2 Conceptual Data Model

> Conceptual only — entities, attributes, and relationships. Identity and
> uniqueness are stated below as attribute combinations. No storage keys, types, or
> paradigm are implied; the concrete model is a design decision.

```mermaid
erDiagram
    LEARNER ||--o{ MEANING : has
    LEARNER ||--o{ LEARNING_LANGUAGE : configures
    MEANING ||--o{ CONNECTION : "appears in"
    TRANSLATION ||--o{ CONNECTION : "appears in"
    CONNECTION ||--o{ USAGE_EXAMPLE : illustrated
    LEARNER {
        text known_language
    }
    LEARNING_LANGUAGE {
        text language
        text status
    }
    MEANING {
        text known_term
        reference picture "optional"
    }
    TRANSLATION {
        text language
        text text
        reference audio "optional"
    }
    CONNECTION {
        text notes "optional"
    }
    USAGE_EXAMPLE {
        text sentence
    }
```

**Uniqueness & identity:**

- A **learner** is identified by their authenticated account and has exactly one
  known language.
- A **learning language** is unique per (learner, language); its status is active
  or archived.
- A **meaning** is owned by a learner and is **not** unique by `known_term` — two
  meanings may share the same known-language word (homonyms), distinguished by
  picture, connections, and examples.
- A **translation** is unique per (learner, language, text) — the same word is
  reused, not duplicated, so it can connect to several meanings.
- A **connection** is unique per (meaning, translation).
- A **usage example** belongs to one connection; a connection may have several.

**Where each attribute lives:**

- **Picture** on the meaning; **audio** on the translation (pronunciation, shared
  across the meanings it connects to); **examples and notes** on the connection.
- Picture and audio are **media references** — the entity holds a reference to the
  stored media, not the binary itself.
- Stat/progress attributes are deferred to later phases and intentionally absent.

## 3. Functional Requirements

### 3.1 Meanings

#### FR-V-3.1.1 Create a meaning
- The system SHALL let a learner create a meaning with a required `known_term` and
  an optional picture, associated with the current learner.

#### FR-V-3.1.2 Picture on a meaning
- The system SHALL let a learner attach, replace, or remove a meaning's picture at
  any time. A meaning MAY exist without a picture.
- In this feature, a picture is supplied as an already-stored media reference. The
  picture-search workflow that produces it (US-18) is out of scope here (see
  `general-requirements.md` and §7).

#### FR-V-3.1.3 View a meaning
- The system SHALL return a meaning with its `known_term`, picture, and all of its
  connections to translations in **active** languages, including each connection's
  examples and notes.

#### FR-V-3.1.4 Edit a meaning
- The system SHALL let a learner edit a meaning's `known_term` and picture.

#### FR-V-3.1.5 Delete a meaning
- The system SHALL allow deleting a meaning only when it has **no connections**.
- The system SHALL NOT allow direct deletion of a meaning that still has
  connections; the learner removes or re-links its translations first (see 3.3).

### 3.2 Translations

#### FR-V-3.2.1 Add a translation
- The system SHALL let a learner add a translation by providing a learning
  language, the translation text, and the meaning it expresses, plus optional
  audio, examples, and notes.
- The system SHALL accept a new translation only in a learning language whose
  status is **active**.
- The system SHALL reuse an existing translation matching (learner, language,
  text) rather than creating a duplicate (see 3.4).

#### FR-V-3.2.2 Edit a translation
- The system SHALL let a learner edit a translation's text and audio; edits apply
  to every meaning the translation is connected to.

#### FR-V-3.2.3 Remove a translation
- The system SHALL let a learner remove a translation entirely. The translation and
  every connection it had (with those connections' examples and notes) SHALL be
  removed together, leaving no orphaned connections.

### 3.3 Connections

#### FR-V-3.3.1 Connection data
- The system SHALL store usage examples and notes per connection, independent of
  the same translation's connections to other meanings.

#### FR-V-3.3.2 Re-link a translation
- The system SHALL let a learner change which meaning a connection points to,
  preserving connection uniqueness per (meaning, translation).

#### FR-V-3.3.3 Edit connection details
- The system SHALL let a learner add, edit, and remove a connection's usage
  examples and notes.

#### FR-V-3.3.4 Duplicate connection
- The system SHOULD prevent a second connection between the same meaning and
  translation, surfacing the existing one instead.

### 3.4 Find-or-link flow

#### FR-V-3.4.1 Surface existing meanings, else create
- While adding a translation, the system SHALL search the learner's meanings whose
  `known_term` matches (case-insensitive, trimmed) and present them as candidates
  to connect to.
- When no meaning matches, the system SHALL create a new meaning automatically from
  the entered known term and connect the translation to it.

#### FR-V-3.4.2 Surface existing translation
- When the entered translation already exists for (learner, language, text), the
  system SHALL reuse it and connect it, rather than duplicating it.

#### FR-V-3.4.3 Matching scope
- v1 matching SHALL be exact (case-insensitive, trimmed). Fuzzy or semantic
  matching is out of scope.

```mermaid
flowchart TD
    A["Learner enters language, translation text, and meaning"] --> B{"Meaning term matches an existing meaning"}
    B -- "Yes" --> C["Offer matching meanings to connect to"]
    B -- "No" --> D["Create new meaning automatically"]
    C --> E{"Translation exists for this learner and language"}
    D --> E
    E -- "Yes" --> F["Reuse existing translation"]
    E -- "No" --> G["Create new translation"]
    F --> H["Create connection with examples and notes"]
    G --> H
    H --> I["Saved"]
```

### 3.5 Browse and search

#### FR-V-3.5.1 Browse by learning language
- The system SHALL let a learner browse translations in a single **active**
  learning language, each shown with the meanings it connects to.

#### FR-V-3.5.2 Browse by known language
- The system SHALL let a learner browse meanings, each shown with all of its
  translations across **active** languages.

#### FR-V-3.5.3 Search
- The system SHALL let a learner search across `known_term` and translation text.
- v1 search SHALL be exact/prefix match; full-text or substring search is deferred
  (see §7).

#### FR-V-3.5.4 Exclude archived languages
- Browsing and search SHALL exclude translations in archived languages.

#### FR-V-3.5.5 Pagination and sort
- The system SHALL paginate list results and SHOULD support sorting by recency and
  alphabetically.

### 3.6 Language configuration (minimal dependency)

#### FR-V-3.6.1 Read known language
- The system SHALL read the learner's fixed known language to label and validate
  meanings.

#### FR-V-3.6.2 Read learning languages
- The system SHALL read the learner's learning languages and active/archived
  status to populate choices and filter browsing, search, and adds.

> Maintaining known/learning languages (setup, add, archive, un-archive) is out of
> scope; see the settings/languages feature. For Phase 1 these may be seeded for a
> newly created account.

## 4. Operations

The logical operations clients need are below. These are capabilities and the
invariants they preserve — **not** an interface contract or a mechanism. The
concrete shape, and how each operation is realized, are defined in the design
documents.

| Operation | Purpose |
|-----------|---------|
| Create meaning | Create a meaning with known term and optional picture |
| Get meaning | Fetch a meaning with active-language connections, examples, notes |
| List meanings | Browse by known language, with search/filter/pagination/sort |
| Update meaning | Edit known term and picture |
| Delete meaning | Delete a meaning that has no connections |
| Add translation | Find-or-link: reuse/create translation, connect to a matched or newly created meaning |
| Update translation | Edit translation text and audio |
| Remove translation | Remove translation and all its connections together |
| List translations | Browse by a learning language, with search/filter/pagination/sort |
| Re-link connection | Point a connection at a different meaning |
| Edit connection | Manage a connection's examples and notes |
| Lookup meanings | Find existing meanings by known term for the find-or-link flow |
| Export vocabulary | Return the learner's full vocabulary in a machine-readable form (GDPR access/portability, §6.10) |
| Purge vocabulary | Permanently delete all of the learner's vocabulary and its media (GDPR erasure, §6.10; invoked by the account-deletion foundation) |

### 4.1 Add-a-word flow

```mermaid
sequenceDiagram
    participant Learner
    participant System

    Learner->>System: Submit language, text, meaning, extras
    System-->>Learner: Candidate meanings for the entered term
    Learner->>System: Choose a candidate, or proceed with none
    System->>System: Reuse or create translation; reuse chosen or create new meaning
    System->>System: Create connection with examples and notes
    System-->>Learner: Confirmation and updated list
```

## 5. Configuration Parameters

| Parameter | Description | Default |
|-----------|-------------|---------|
| `list_page_size` | Items per page in browse/search | 25 |
| `known_term_match` | Matching mode for find-or-link | exact, case-insensitive, trimmed |

## 6. Non-Functional Requirements

### 6.1 Client-agnostic access
- The same vocabulary capabilities and authorization model SHALL be usable by more
  than one kind of client (the current web client and future mobile or desktop
  clients); no capability may be tied to a single client such that another cannot
  reuse it.
- Vocabulary capabilities and their integrity rules SHALL be exposed through a
  client-agnostic interface that any client invokes over the network. They SHALL NOT
  be embedded in a single client's own server or presentation layer (for example, a
  web front end's server-side actions) in a way that another client would have to
  reimplement. A new client SHALL be able to deliver the full feature by consuming
  that interface and building only presentation.

### 6.2 User isolation
- Every read and write SHALL be scoped to the authenticated learner. No operation
  SHALL return or modify another learner's meanings, translations, or connections.

### 6.3 Authentication and identity
- Every operation SHALL act under a single authenticated learner identity,
  established by email sign-in (`general-requirements.md` US-22), and isolation
  (§6.2) SHALL be enforced from that identity on the server side, independent of any
  client.
- The system SHALL reject any vocabulary operation that is not carried out under a
  valid authenticated identity.

### 6.4 Media handling
- Pictures and audio SHALL be persisted as media references on their entities; the
  media binaries are not part of the entity record. A media reference SHALL be
  reachable only by its owning learner.

### 6.5 Internationalization
- All learner-facing strings SHALL be localizable, not hardcoded.

### 6.6 Testability
- Behavior SHALL be verifiable by automated tests, including integration tests that
  exercise real persistence and media handling and the data-integrity invariants
  (§6.8), and that enforce user isolation (§6.2) under authenticated identities. The
  picture search-and-acquire workflow is out of scope and not covered.

### 6.7 Validation
- `known_term` and translation `text` SHALL be required, trimmed, non-empty, and
  length-limited.
- A translation's language SHALL be one of the learner's active learning languages.
- A picture or audio reference, when present, SHALL point to stored media owned by
  the learner.

### 6.8 Data integrity
The following invariants SHALL hold consistently, however operations are realized:

- Translation uniqueness per (learner, language, text); the same word is reused,
  never duplicated.
- Connection uniqueness per (meaning, translation).
- A meaning is deletable only when it has no connections.
- Removing a translation removes all of its connections together, with no orphaned
  connections left behind.
- Re-linking a connection preserves connection uniqueness and leaves both affected
  meanings in a correct state.

### 6.9 Cloud-backed, per-account persistence
- Vocabulary SHALL be persisted in cloud-hosted storage under the learner's
  account, so that signing in on any device presents the same collection
  (`general-requirements.md` US-23). No client-local store is the system of record;
  the authoritative data lives server-side and is reached over the network.
- Operations MAY require connectivity. (Any client-side caching or offline
  affordance is a client concern and is not required by this feature.)

### 6.10 Data-subject rights (GDPR)
- **Erasure.** All of a learner's vocabulary — meanings, translations, connections,
  usage examples, notes, and the picture/audio media stored for them — SHALL be
  **completely and permanently deletable** on request, leaving no residual vocabulary
  data for that learner in the running system (`general-requirements.md` US-28,
  NFR-12). The account-deletion flow itself is a foundation (out of scope here, like
  sign-in); this feature SHALL provide the capability to purge a learner's entire
  vocabulary and its media so that flow can invoke it.
- **Access and portability.** A learner's full vocabulary SHALL be **exportable** in a
  common, machine-readable format (US-29): meanings, translations, connections, notes,
  examples, and references to their media, scoped to that learner.
- **Client-agnostic.** Both capabilities SHALL be exposed through the same
  client-agnostic interface as the rest of the feature (§6.1), not embedded in one
  client, so any client (and the account-deletion foundation) can invoke them.
- Erasure and export SHALL be scoped to the authenticated learner (§6.2) and SHALL NOT
  touch another learner's data.

## 7. Out of Scope (feature v1)

- The email sign-in flow itself (one-time email-link issuance, verification,
  sessions) — a foundation delivered alongside this feature; here it is only consumed
  as an authenticated identity (`general-requirements.md` US-22/US-27).
- First-time setup wizard and full known/learning-language settings UX.
- Progress tracking, stats, and training sessions.
- The picture **search** workflow (image search, picking, resizing, storing the
  result) — described at the product level in `general-requirements.md` US-18; this
  feature only references already-stored pictures. LASS does not vet pictures for
  copyright; copyright claims are handled per US-26.
- AI-assisted vocabulary building and file import — separate paid add-ons
  (`general-requirements.md` US-19, US-20).
- A defined audio-acquisition workflow (audio is referenced only).
- Full-text or substring search (v1 is exact/prefix match).
- Fuzzy or semantic meaning matching (exact match only).
- Tags and difficulty on meanings — deferred to the training feature, where the
  need will be concrete.
- Bulk **import** and sharing. (Self-service **export** and **erasure** of the
  learner's own data are in scope for GDPR — see §6.10.)
- The account-deletion **flow/UX** itself (confirmation, deleting the sign-in
  identity) — a foundation like sign-in; this feature provides the vocabulary
  purge/export capabilities it calls (§6.10).

## 8. System Context

> A boundary view only — actors and the system's responsibilities, no internal
> technology.

```mermaid
flowchart TB
    subgraph clients["Clients"]
        Web["Web client (browser)"]
        Future["Future client"]
    end

    subgraph system["Vocabulary system"]
        Auth["Authenticated learner identity"]
        Cap["Vocabulary capabilities and integrity rules"]
        Data["Vocabulary records (cloud-hosted, per account)"]
        Media["Stored media (per account)"]
    end

    Web --> Auth
    Future --> Auth
    Auth --> Cap
    Cap --> Data
    Cap --> Media
```

## 9. Glossary

See §2.1 Terminology and `general-requirements.md` §3.

---

## Assumptions Made

- A meaning's `known_term` is not unique; homonyms are separate meanings.
- Translations are deduplicated per (learner, language, text).
- Adding translations is allowed only in active languages; archived-language
  vocabulary is read-only until un-archived (handled in settings).
- The known language and learning languages are seeded for a newly created account
  until the settings feature exists.
- Tags and difficulty are intentionally absent; they are revisited with the
  training feature.
