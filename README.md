# Contacts Manager (offline-first Flutter app)

An offline-first contacts app for the Flutter take-home assignment. Browse a
paginated list, search, view, create, edit and delete contacts. The local
SQLite database is the single source of truth; changes made offline are queued
and synced automatically when connectivity returns.

Data source: <https://dummyjson.com/users> (writes are simulated by the server,
so every change is reflected in the local store and sync queue instead).

> **Read this first (honest status).** This project was written without access
> to a Flutter SDK, so **I could not run `flutter analyze` or `flutter test`
> before submitting, and the demo APK/recording were not produced.** The code
> was reviewed carefully, but please run the commands in "Run it" and treat any
> compile error as a bug I will fix immediately. See "Known issues".

## Run it

Flutter version: **fill in the output of `flutter --version` here before
submitting** (the project requires Flutter >= 3.22 / Dart >= 3.3; CI uses the
`stable` channel).

```bash
./tool/bootstrap.sh     # one time: generates android/ios folders, adds INTERNET permission, pub get
flutter run             # run on a device/emulator
flutter test            # run ALL tests (single command)
flutter test --coverage && dart run tool/coverage_summary.dart   # coverage per layer
flutter analyze
flutter build apk --debug   # build/outputs/flutter-apk/app-debug.apk
```

The generated platform folders are git-ignored on purpose; `bootstrap.sh`
recreates them. (Equivalent manual step: `flutter create --platforms=android,ios .`
then add `INTERNET` + `ACCESS_NETWORK_STATE` to the main `AndroidManifest.xml`.)

## Architecture

```
presentation  ->  domain  ->  data
(widgets,         (entities,    (repository impl, remote (Dio), local (sqflite),
 controllers)      use cases,    sync engine, mutation planner)
                   repository
                   interface)
```

```
lib/
  core/            config, typed failures, connectivity, DI composition root,
                   router, theme, small utils (AsyncLock, watchQuery, ...)
  features/contacts/
    domain/        Contact, ContactDraft, ContactValidator,
                   ContactRepository (interface), use cases
    data/
      datasources/ ContactsRemoteDataSource (+Dio impl),
                   ContactsLocalDataSource (+sqflite impl)
      local/       StoredContact, PendingOperation, LocalWrite
      sync/        MutationPlanner (pure rules), SyncEngine, SyncConfig
      repositories/ContactRepositoryImpl
    presentation/  list/detail/form pages, controllers (Riverpod), widgets
```


```mermaid
flowchart LR
  UI[Pages and widgets] --> C[Riverpod controllers]
  C --> UC[Use cases]
  UC --> R[(ContactRepository interface)]
  R --> RI[ContactRepositoryImpl]
  RI -->|reads, writes| L[(SQLite: contacts, pending_ops, meta)]
  RI -->|enqueue + nudge| S[SyncEngine]
  S -->|drain queue| API[DummyJSON via Dio]
  RI -->|page / search fetch| API
  API -->|upsert, never clobbers local edits| L
  L -->|change stream| UI
```

Sync loop: user action -> `MutationPlanner` -> one DB transaction (row + queue
entry) -> UI updates instantly from the DB -> `SyncEngine` sends when online ->
success marks `synced`, failure backs off, then parks as `failed`.

Rules that keep the layers honest:

* Widgets never touch Dio or sqflite; they call use cases through providers.
* `ContactRepository` is an interface; `ContactRepositoryImpl` is wired in the
  composition root (`core/di/injection.dart`) and can be overridden in tests.
* **Reads only come from the local DB.** Network calls (`refresh`,
  `fetchNextPage`, `searchRemote`) write into the DB and the UI streams re-emit.
* Dependency injection is Riverpod providers; there are no global singletons.
  The DB and SharedPreferences are created in `main()` and injected through
  `ProviderScope` overrides.

### Choices and reasoning

* **State management: Riverpod (Notifier).** Compile-safe DI and state in one
  tool, trivial provider overrides for tests, and no `BuildContext` needed to
  reach controllers.
* **Database: sqflite.** A real SQL store that gives transactions (a contact
  row and its queue entry commit atomically), indexes, and `LIKE` search, with
  no code generation, so the project builds with a plain `flutter pub get`.
* **Networking: Dio** with connect/send/receive timeouts; every error is mapped
  to a typed `AppFailure` (offline, timeout, server, parse, cancelled).
  Connectivity is checked via `connectivity_plus` *and* transport errors are
  handled, because "connected" does not mean "reachable".
* **Models:** immutable, hand-written JSON + `equatable` (no codegen).
* **Routing:** `go_router` with named routes.

## Offline-first behaviour

* The list is a live query of SQLite (`watchQuery`), windowed by `limit`.
* **Pagination** has two steps: reveal more cached rows; when cached rows run
  out, fetch the next API page (`limit`/`skip`), which inserts rows and makes
  them appear. The cursor is persisted so it survives restarts.
* **Search** is debounced (350 ms). It always queries SQLite immediately
  (works offline) and, if online, also fetches server results into the DB.
  Each query has a generation number and a cancellation token: a slow response
  for `al` can never overwrite `alice` (stale responses are cancelled and
  ignored).
* **First launch with no internet and an empty cache** ends in an explicit
  "You're offline" screen with *Try again* (not a spinner, not a crash).
* **Delete** is optimistic: the row is tombstoned and disappears instantly.

## Sync queue and conflict handling

Every create/edit/delete is written in **one transaction** together with an
entry in the `pending_ops` outbox. Each row shows `synced` / `pending` /
`failed`; a banner shows offline state, pending count and a Retry for failures.

Operations carry no payload: when one runs, it sends the contact's *current*
row, so the server always receives the latest data and queued edits can be
merged safely. The pure `MutationPlanner` decides how a user action changes the
queue:

| Local action | Queue state | Result |
|---|---|---|
| create | - | row + `create` op |
| edit | `create`/`update` waiting | row rewritten, **same op reused** |
| edit | nothing, or only an in-flight op | row rewritten + new `update` op |
| delete, never synced | no request on the wire | row and all ops removed; **nothing is ever sent** |
| delete, synced | any | row tombstoned, waiting edits dropped, one `delete` op |

**Conflict case documented (as required): edit, then delete the same record
while offline.** The edit is merged into the row; when the delete arrives the
waiting `update` op is discarded and a single `delete` op remains. On
reconnect the server receives only `DELETE`. Related cases handled and tested:

* *Create offline, then edit* -> still one `create`, sent with the latest data.
* *Create offline, then delete* -> removed locally, the server never hears of it.
* *Edit while the create is on the wire* -> in-flight ops are never rewritten;
  a follow-up `update` op is queued and runs after the create (ops of one
  contact are strictly ordered).
* *Update answered with 404* (server lost the record) -> local intent wins, the
  contact is re-created. *Delete answered with 404* -> treated as success.

**Retries.** Transient failures (timeouts, 5xx, 408/429, connection errors)
retry with exponential backoff: 2 s, 4 s, 8 s, 16 s (cap 5 min); after 5
failed attempts the op is parked as `failed`, the contact shows a failed
icon, and the banner offers **Retry**. Permanent 4xx errors fail immediately.
If the device is offline when a request fails, no attempt is counted: the
queue just pauses and resumes on the next connectivity event. A request killed
by an app crash is recovered on the next launch (`in_flight` is reset;
delivery is at-least-once).

**Simulated server.** DummyJSON does not persist writes, so a later GET would
return old data. With `AppConfig.remoteIsSimulated = true` (default), rows the
user created/edited are never overwritten, and server ids the user deleted are
never re-imported. Set it to `false` for a real backend.

## Edge cases checklist

| Case | Handling |
|---|---|
| No internet on first run, empty cache | Offline error state + retry |
| Connection drops mid-pagination | Footer shows an error with *Try again*; cursor not advanced |
| Connection drops mid-sync | Op stays queued, attempt not counted, resumes on reconnect |
| Fast typing / in-flight search | Debounce + generation + cancellation token |
| Create offline then edit/delete | Planner rules above |
| Double-tap Save | Synchronous in-flight guard + disabled button |
| Very long names / unusual characters | Ellipsis in rows, wrapping in detail, rune-safe initials |
| Rotation / small screens / text scale | Scrollable layouts, constrained widths, widget test at 320x480 and 2x text |

## Tests

`flutter test` runs everything:

* `test/domain` - validator
* `test/data/mutation_planner_test.dart` - every queue/conflict rule (pure)
* `test/data/offline_sync_test.dart` - repository + real sync engine with a
  mocktail-mocked remote: offline create/edit/delete, reconnect flush, backoff,
  max-attempts failure, retry, mid-sync connection loss, in-flight ordering, 404 handling
* `test/data/contact_repository_test.dart` - pagination, single-flight,
  not clobbering local state, offline search, stale search discard
* `test/data/sqflite_local_data_source_test.dart` - real SQL on in-memory
  SQLite (skipped automatically when the native sqlite3 library is missing)
* `test/presentation` - list controller (debounce, stale search, paging),
  list page and form page widget tests (states, validation, double-submit,
  overflow)

Approximate coverage of the data/domain layers: **run
`flutter test --coverage && dart run tool/coverage_summary.dart` and paste the
numbers here** (I could not measure it without a Flutter SDK).

## Completed, skipped, known issues

Completed: all must-haves in sections 2-3 of the brief, plus bonus: persisted
sort options, light/dark theme, GitHub Actions CI (analyze + tests + coverage), skeleton
loading state.

Also added: sort options (default / name / city), done in SQL on the local table so they work offline.

Skipped: keyset pagination, golden tests, undo for delete,
conflict resolution UI.

Known issues / limitations:

* **Not compiled or run by me** (no SDK available); no APK or screen recording
  attached yet.
* A failed *delete* is hidden from the list (it is tombstoned); it is only
  visible through the banner's failed count and Retry.
* SQLite `LIKE` is only case-insensitive for ASCII; search keys are lower-cased
  in Dart, so non-ASCII case-insensitive matching works for typical scripts.
* Remote search merges server hits into the local table, so local results can
  include contacts fetched by earlier searches.

## Assumptions

* Name is a single field; it is split on the last space for the API
  (`firstName`/`lastName`) and re-joined when reading.
* Email and phone are both required; phone accepts `+`, digits, spaces,
  `-`, `.`, `()` with 7-15 digits.
* Locally created contacts are listed first (newest first), then server
  contacts by id.
