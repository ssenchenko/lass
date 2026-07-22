# LASS - General Requirements

> **What this document is.** The product-level requirements for LASS, written in
> user-story and UX terms. It describes what the app does for the learner and how
> it should feel — not how it is built. A non-technical reader should be able to
> review this and say "I like this," "this feels missing," or "I'd expect it to
> work differently."
>
> **How it is used.** Reviewed at the start of every new feature and extended when
> a feature reveals a new product-level need. Technical detail (data models, APIs,
> platforms) lives in the per-feature requirements and the design documents, not
> here.

## 1. What LASS is

LASS is a personal app for learning languages. You use it in your web browser on
any device — there is nothing to install, and you sign in with your email. Your
vocabulary and progress are stored in the cloud under your account, so they are
there for you on whatever device you sign in from. The learner uses one language
they already know — their **known language** — as the reference for learning one
or more **learning languages**. The learner builds up their own collection of
words and phrases, with each meaning able to hold versions in every language they
study, and then practices them — either one language at a time, or all of their
languages at once.

On top of the core app, LASS offers a few optional **paid add-ons** — AI-assisted
vocabulary building and importing vocabulary from a file — that the learner can
switch on when they want them.

## 2. The people

LASS is a single-learner app: each person has their own private account, their own
private collection of vocabulary, and their own progress. There is one role —
**the learner**. Every learner has an account from the very first use: they sign
in with their email (see US-22), and everything they do is scoped to that account.
The paid add-ons are billed against the same account.

## 3. Key ideas (in the learner's words)

- **Account** — the learner's identity in LASS, tied to their email address. All of
  the learner's vocabulary, pictures, and progress belong to their account and are
  private to it.
- **Known language** — the one language the learner already speaks and learns
  from. The learner picks it once, when they first set up LASS, and it cannot be
  changed afterwards.
- **Learning language** — a language the learner is studying. They can have as
  many as they like and add more over time.
- **Meaning** — a single thing the learner wants to remember, shown as a word or
  phrase in their known language, optionally with a picture. A meaning can hold a
  translation in each of the learner's languages.
- **Translation** — a word or phrase in a learning language that expresses a
  meaning.
- **Paid add-on** — an optional capability that costs money to run (it calls a
  paid service). Add-ons are off by default; the learner activates any, all, or
  none of them, and pays only for the ones they turn on.

## 4. What the learner can do

### Getting in

- **US-22 — Sign in with my email.** As a learner, I sign in with my email address:
  I enter my email and LASS emails me a one-time sign-in link (passwordless, the way
  many modern apps sign you in) — I open the link and I'm in. There is no password
  to remember. On my first sign-in LASS creates my account; on later sign-ins it
  recognizes me and restores my vocabulary and progress. I stay signed in on a
  device until I sign out.
- **US-27 — Sign out.** As a learner, I can sign out on any device. After signing
  out, my vocabulary and progress are no longer accessible on that device until I
  sign in again; nothing is lost — it is safe in my account.

### Setting up and managing languages

- **US-1 — First-time setup.** As a new learner, I choose my known language and at
  least one language to learn, so LASS is ready for me. After setup, my known
  language is fixed; my learning languages I can keep changing.
- **US-2 — Add a language to learn.** As a learner, I can add another learning
  language at any time in settings, so I can grow into new languages.
- **US-3 — Archive a language.** As a learner, I can archive a learning language I
  no longer want to actively study (say I drop Polish to take up Hungarian).
  Archiving hides that language everywhere in active use — single-language
  practice, all-languages practice, and browsing my meanings across languages —
  but keeps all the vocabulary I built in it. Nothing is lost.
- **US-4 — Bring a language back.** As a learner, I can un-archive a language in
  settings; its vocabulary reappears and it becomes available again in both
  practice modes and in browsing.
- **US-5 — Choose the app's language.** As a learner, I can set the language the
  app's interface is shown in, and change it whenever I like, choosing from the
  languages LASS offers for its interface. This is independent of what I know or
  am learning.

### Building vocabulary

- **US-6 — Add a word or phrase.** As a learner, I can add a word or phrase in one
  of my learning languages together with what it means in my known language, so I
  can remember it later.
- **US-7 — One meaning, many languages.** As a learner, when the meaning I'm
  adding already exists, LASS connects the new translation to that same meaning —
  so one meaning gathers its versions across every language I study or used to
  study. Some meanings will have many languages, some just one.
- **US-8 — Words don't map one-to-one.** As a learner, I understand a meaning can
  be expressed by more than one word or phrase in the same language, and that the
  same word or phrase can carry more than one meaning. LASS lets me capture this,
  and usage examples help me keep these cases clear and distinct. When I add a
  translation, LASS helps me connect it to an existing meaning — whether that
  meaning already has versions in other languages or in this same language — or
  start a new one.
- **US-9 — Add a picture to a meaning.** As a learner, I can give a meaning a
  picture to make it more memorable. I can upload a picture I already have, or use
  LASS's picture search (US-18) to find one. The picture is stored in my account. I
  pick none if I prefer, and the meaning simply has no picture. I can change or
  remove the picture later. A picture is always optional.
- **US-10 — Enrich a translation.** As a learner, I can give a translation
  optional extras — a pronunciation audio, usage examples, and my own notes — so
  my vocabulary is richer when I review it.
- **US-11 — Browse and find.** As a learner, I can browse and search my
  vocabulary. If I browse by a learning language, I see what I have in that
  language. If I browse by my known language, I see my meanings with all of their
  translations across every active language at once. Archived languages do not
  appear in browsing or search until I bring them back.
- **US-12 — Manage links, translations, and meanings.** As a learner, I can:
  - change which meaning a translation is connected to (re-link it);
  - remove a translation entirely, which unlinks it from every meaning it was
    attached to;
  - remove a meaning once it has no translations left.

  A meaning that still has translations cannot be deleted directly — I clear its
  translations first. This keeps me from accidentally wiping a meaning that is
  still in use.

### Adding vocabulary faster (optional helpers)

- **US-18 — Search for a picture.** As a learner, when adding or editing a
  meaning, I can search for a picture instead of supplying my own. LASS searches
  image sources and shows me the results, and I manually pick the one I want — or
  none. I choose which words I want a picture for; nothing is fetched
  automatically. LASS does not check or guarantee that a picture is free of
  copyright — choosing what to use is up to me (US-26 covers how copyright claims
  are handled). *Picture search is free today. If running it ever incurs a cost, it
  may become a paid add-on.* The same picture search is used both when adding a
  single word and during import (US-20).
- **US-19 — Let LASS help build my vocabulary.** *(paid add-on)* As a learner, I
  can turn on AI assistance that fills in the parts of a new entry for me —
  suggesting the meaning, translations, and usage examples — so I capture richer
  vocabulary with less typing. I review and accept what it suggests before it is
  saved. This add-on calls a paid service, so it is billed to my account, is off by
  default, and I switch it on when I want it.
- **US-20 — Import vocabulary from a file.** *(paid add-on)* As a learner, I can
  import vocabulary from a plain-text or Markdown file. The file's layout is not
  fixed — LASS reads it, works out the words, meanings, translations and examples,
  fills in the gaps, and adds them to my collection the same way I would by hand
  (optionally searching for pictures on the words I choose, via US-18). This
  add-on calls a paid service to read the file, so it is billed to my account and
  is off by default.

### Using LASS on my devices

- **US-21 — Use LASS on any device.** As a learner, I can use LASS on my computer
  and on my phone, in any modern web browser — there is nothing to install. The
  interface adapts to the screen I'm on. Because my vocabulary lives in my account,
  I get the same collection and progress wherever I sign in.
- **US-23 — My vocabulary follows me across devices.** As a learner with more than
  one device, my vocabulary — including my pictures — is available on every device
  I sign in to, kept current automatically by the cloud. There is nothing to back
  up or copy by hand: I sign in on another device and my latest vocabulary is
  simply there.
- **US-26 — Copyright claims on stored pictures.** As a learner, if a copyright
  owner objects to a picture I have stored in my account, LASS notifies me and
  removes that picture from cloud storage. LASS does not vet pictures for copyright
  up front; this takedown ability is how claims are resolved.

### My data and privacy

- **US-28 — Delete my account and all my data.** As a learner, I can permanently
  delete my account. When I do, LASS erases everything tied to it — my vocabulary,
  my pictures and audio, my progress, and my sign-in identity — so nothing of mine
  remains in the running system. LASS confirms the deletion clearly, and warns me
  that it cannot be undone. (This is the GDPR "right to erasure.")
- **US-29 — Export my data.** As a learner, I can download a copy of my own data —
  my vocabulary, meanings, translations, connections, notes, examples, and the list
  of my pictures/audio — in a common, machine-readable format, so I can keep it or
  move it elsewhere. (This is the GDPR "right of access and portability.")
- **US-30 — Know how my data is handled.** As a learner, I can read a plain-language
  privacy notice that tells me what data LASS holds (my email and the vocabulary I
  create), why, where it is stored, and my rights over it, before and while I use LASS.

### When something goes wrong

- **US-24 — Clear errors and error reports.** As a learner, when I make a mistake
  (bad input, a missing field), LASS tells me plainly what went wrong and how to
  fix it, right where it happened. If LASS itself hits a problem it cannot recover
  from, it stops cleanly rather than carrying on in a broken state, and offers to
  send an error report so the problem can be fixed — I decide whether to send it.
- **US-25 — Choose whether to share usage data.** As a learner, LASS collects no
  usage data by default. On my first sign-in, LASS asks me once whether I'd like to
  help improve it by sharing anonymous usage data; I can say yes or no, and change
  my mind later in settings.

### Practicing

- **US-13 — Practice one language.** As a learner, I can choose a single learning
  language and practice it against my known language in both directions — seeing
  the learning language and recalling my known language, and the reverse. Archived
  languages are not offered here.
- **US-14 — Practice all my languages at once.** As a learner, I can practice
  starting from my known language and recalling each active language I have for a
  meaning (all of them, or fewer when a meaning has fewer). Archived languages are
  not included. This tests how well I know a meaning everywhere, not just in one
  language. Whether meanings that currently have only one active language appear
  in this mode is a setting I control, on by default.
- **US-15 — Sessions are planned for me.** As a learner, when I start a session,
  LASS chooses what to include — balancing words I have never practiced with ones
  I should review — so I don't have to decide what to study.
- **US-16 — My progress is tracked.** As a learner, LASS keeps track of how well I
  know my vocabulary, tells new words apart from ones I've practiced, and updates
  my progress after each session, so practice adapts to me over time.
- **US-17 — An overall sense of a meaning.** As a learner, for meanings I have in
  several languages, LASS gives me an overall sense of how well I know that
  meaning across all of its languages — not just language by language.

> The exact way progress is measured and shown is intentionally not detailed here;
> it is worked out when the practice features are built.

## 5. How it should feel (non-functional, in user terms)

- **NFR-1 — Private to me.** Each learner can only see and change their own
  vocabulary and progress. My data is scoped to my account and is not shared with
  or visible to anyone else.
- **NFR-2 — Shown in my preferred language.** The app interface can be displayed
  in any of the languages LASS offers for its interface, set and changed in
  settings, independently of the languages I know or am learning.
- **NFR-3 — Quick to add.** Adding a word or phrase is fast and low-friction, so
  capturing vocabulary in the moment is effortless.
- **NFR-4 — Nothing lost.** Archiving a language never deletes the vocabulary I
  built in it; I can always bring it back.
- **NFR-5 — Trustworthy progress.** My progress reflects how I actually did —
  practicing well moves me forward, struggling brings a word back for review.
- **NFR-6 — Works in any browser, on any device.** LASS is a web app with nothing
  to install. The interface is responsive, so the same experience carries from a
  desktop browser to a phone browser with as little difference as possible.
- **NFR-7 — Cloud-backed, tied to my account.** My vocabulary, pictures, and
  progress live in the cloud under my account and are reached by signing in.
  Signing in on any device restores everything; there is nothing to install and no
  manual copying between devices.
- **NFR-8 — Honest, clear errors.** Mistakes the learner can fix are explained in
  plain language at the point they happen. Problems LASS cannot recover from end
  the session cleanly rather than leaving it in a broken state, and let the learner
  send a report. LASS never fails silently.
- **NFR-9 — Private by default, telemetry only by choice.** LASS gathers no
  analytics or telemetry unless the learner opts in to anonymous usage sharing;
  this is asked once at first sign-in and is changeable later. Error reports are
  only ever sent when the learner chooses to send them.
- **NFR-10 — Paid helpers are optional and off by default.** Features that cost
  money to run — AI-assisted building and import — are independent add-ons. The
  learner can activate any, all, or none of them, and the core app is fully usable
  without any of them. Add-ons are billed to the learner's account.
- **NFR-11 — Secure sign-in.** Sign-in uses a one-time email link rather than a
  password. Sign-in links are single-use and expire; only the person with access to
  the email inbox can sign in.
- **NFR-12 — Data protection by design (GDPR).** LASS is built to be GDPR-compliant
  from day one. It collects only what it needs (the learner's email for sign-in and
  the vocabulary they create — data minimization), processes it on the lawful bases
  of performing the service and the learner's consent (telemetry only, NFR-9), and
  honors the learner's rights: **erasure** (US-28), **access and portability**
  (US-29), and **transparency** (US-30). Personal data is deleted promptly on request;
  any copies kept for backup are retained only for a bounded, stated period and then
  expire, so an erasure request also clears from backups within that window. LASS
  relies on its cloud provider under a data-processing agreement (the provider is a
  processor/sub-processor, not an independent controller of learner data).
- **NFR-13 — Data location.** Learner data is stored in a stated region. LASS starts
  in a single region and MAY add an EU storage location later so EU learners' data can
  reside in the EU; the choice of where a learner's data lives is a deliberate,
  documented decision, not an accident of defaults.
- **NFR-14 — Resilient to abuse and overload.** LASS stays available and does not run
  up unbounded cost under floods, scraping, or denial-of-service attempts. Abusive
  traffic is throttled or blocked before it degrades the service for real learners, and
  no single account can monopolize the system.

## 6. Roadmap (what comes when)

LASS has a core app that everyone signs in to, plus a set of optional paid add-ons.
The **foundations** below are true from the very first build; the **core features**
are delivered in phases; the **paid add-ons** are switched on by the learner when
wanted.

### Foundations (true from day one)

- A web app that runs in any modern browser, responsive across desktop and mobile,
  with nothing to install.
- Accounts from day one: the learner signs in with their email via a one-time email
  link (passwordless); every learner has an account and all data is scoped to it.
- Cloud-backed storage: vocabulary, pictures, and progress live in the cloud under
  the learner's account and are available on any device they sign in to.
- Honest error handling, error reports the learner chooses to send, and opt-in
  anonymous telemetry.
- Data protection by design (GDPR): the learner can delete their account and all
  their data (US-28) and export it (US-29), a privacy notice explains what is held
  and why (US-30), and only necessary data is collected.

### Core features

| Phase | What the learner gets |
|-------|------------------------|
| 1 | Setup, managing learning languages, and building/managing vocabulary by hand — *in progress* |
| 2 | LASS tracking how well I know my vocabulary |
| 3 | Practicing one language against my known language, both directions |
| 4 | Practicing all my languages at once |

> Picture search (US-18) is a free capability available alongside vocabulary
> building. It may move to a paid add-on if running it ever incurs a cost.

### Paid add-ons (optional, off by default, activated individually)

| Add-on | What the learner gets | Why it is paid |
|--------|------------------------|----------------|
| AI-assisted building | LASS fills in meanings, translations, and examples for new entries (US-19) | Calls a paid AI service |
| Import | Build vocabulary from a text or Markdown file (US-20) | Calls a paid AI service to read the file |

> Paid add-ons are billed to the learner's account; the core app is fully usable
> without turning any of them on. Phases 2–4 and the add-ons are described at the
> user-story level so the product is coherent; their detailed requirements and
> design come when each is built.

## 7. Not in scope

- Changing the known language after setup.
- Sharing vocabulary or competing with other learners.
- Passwords — sign-in is by one-time email link, not a password.
- A typed one-time code as an alternative to the link — v1 uses the email link only;
  a code may be added later.
- Natively installed desktop or mobile apps — LASS is a web app. (An installable
  progressive-web-app experience may be considered later; it is not a requirement
  here.)
- Vetting or guaranteeing that pictures are free of copyright — choosing pictures
  is the learner's responsibility; LASS only acts on copyright claims for stored
  pictures (US-26).

> **Note on accounts.** Every learner has an account from the first use and signs
> in with their email; all vocabulary and progress are scoped to that account.
> Turning on a paid add-on (AI-assisted building or import) changes only what the
> account is billed for, not the single-learner model or any user story above.
