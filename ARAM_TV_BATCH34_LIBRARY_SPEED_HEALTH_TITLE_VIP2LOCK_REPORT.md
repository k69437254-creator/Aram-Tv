# Aram TV — Batch 34: Library fix, cinema speed, health ranking, smart titles, VIP2 lock

Base: `80e21de` (v1.0.26+34) on `feature/anisfm-commentary`.
New version: **v1.0.27+35**.

## Items

1. **«تعذّر جلب المكتبة» / Illegal percent encoding** — root cause: a source
   URL carrying a stray `%` reached `Uri.decodeComponent` in
   `workTitleFromUrl`, throwing `ArgumentError` inside catalog merging and
   dropping/hanging the whole library. Fix: `safeDecodeUriComponent` and
   `repairCinemaUrl` (stray `%` → `%25`, raw spaces encoded) applied to work
   and poster URLs in `cleanCinemaWorks` and stored-work parsing; the loader
   also guards merge/emit so one bad card can never drop the section.
2. **Cinema load/browse speed** — catalog concurrency 6→12, connector
   timeout 8s→6s (CloudStream browse 70s→14s), progress throttle
   200ms→120ms, cache TTL 10→30 min, other categories prefetched in
   parallel in the background.
3. **Smart health ranking** — `CinemaHealthRegistry` records real outcomes
   (connector browse/search, details open, playback extraction, assistant
   verification) with time decay, persisted in Hive. Ordering everywhere
   (cinema lists, search, assistant recommendation): proven-working first,
   unknown next, broken at the very end; Shabakaty priority preserved inside
   each tier. No per-card network probing (slow and false-negative prone).
4. **Details speed** — instant shell (poster + smart title) on selection
   instead of a blank spinner; library init runs in parallel, not before;
   CloudStream details timeout 45s→20s, connector 16s→12s.
5. **Playback speed** — staggered extraction race: CloudStream keeps a
   1.5s primary grace, then the source connector launches in parallel and
   the first valid result wins; immediate connector launch on fast
   CloudStream failure. Timeouts 98s→45s / 35s→20s.
6. **Search speed** — all connectors in parallel (concurrency 16) with
   progressive results as each source answers; timeouts 55s→15s / 8s→6s.
7. **Smart work titles** — generic collection titles («الأفلام اليابانية
   2026», «الدراما الأجنبية») are replaced by the real name extracted from
   the description, work URL slug, or poster filename; real titles are
   untouched, and no replacement is invented when nothing proves a name.
8. **VIP2 locked** — same lock and same maintenance message as
   «قنوات آرام» («تم قفل هذا القسم مؤقتًا من قبل المطور لغرض الصيانة،
   يُفتح لاحقًا»), content preserved, assistant knowledge updated.

## Verification

- `flutter analyze lib` + new test: no errors (pre-existing infos/warnings
  only).
- New regression tests: 9 in
  `test/batch34_library_speed_health_title_vip2lock_test.dart`.
- Full suite first run: 715 passed, 2 failed (playback-primary contract and
  Image.network site count); both fixed at root (staggered race; count
  updated for the capped loading-shell poster) and their files re-run green.
- CI on the exact new head: see the delivery report; not claimed here.

## Honest limits

- Speed is bounded by source sites and the user's 3G network; first open
  with no cache still depends on source response times. No live device
  measurement was made from the check network.
- Health ranking learns from real use; a never-tried broken work starts in
  the unknown tier and sinks after its first recorded failures. Provider
  health from empty browse results can reflect regional blocking, which is
  why scores decay and recover.
- Smart titles need a name in the description/URL/poster filename; when
  none exists the generic title stays rather than inventing one.
- Source badges remain visible; `android/app/src/main/java/` untouched.
