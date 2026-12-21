# Aram TV — Reader, Image Intent, Iraqi Dialect, Club Notifications Batch

Branch: `feature/anisfm-commentary` over `40bda20`. Version: **1.0.14+22**.

## What changed, item by item

1. **News reader**: source name/logo no longer repeated inside the article body
   (header only, plus the existing footer attribution), and the heart is gone
   from the reader header (bottom-of-reader and card hearts remain). A source
   name appearing alone or as a `Source - …` prefix at the start of the body
   is stripped.
2. **Assistant images**: last app topic is remembered, so «كيف اربطه علمني
   ارسل صورة» after pairing talk designs a «ربط الهاتف بالتلفاز» card with
   the real numbered steps, never the request text. Same for other app
   features, results, works, channels, news and sections with their real
   data. Gemini generation uses the resolved subject; otherwise a rich local
   card carries the real steps/data. Requests outside the app are politely
   refused in Iraqi with an app alternative, without spending generation quota.
3. **Iraqi dialect only**: all local assistant replies and the Gemini prompts
   speak sound Iraqi Arabic, no dialect mixing; work/channel names unchanged.
4. **Exact content**: root cause of «ارسل لي فلم افتار» returning a different
   work was request verbs left in the search title, a low similarity threshold
   matching the stopword «لي», and no افتار=Avatar alias. Fixed with verb
   stripping, expanded aliases (sequel numbers preserved), and strict title
   matching. A close different work is only ever offered as a named
   alternative; not-found is honest, with no button for a different work.
5. **Recommendations**: «رشح لي فلم/أنمي» and similar browse the requested
   library section, rank by requested genre/mood then rating/poster/year, and
   verify each candidate's link live before attaching it. Dead links are
   skipped; nothing outside the library is recommended.
6. **Match notifications** default to nine clubs only: Real Madrid, Barcelona,
   Manchester City, Arsenal, Manchester United, Newcastle, Chelsea, Bayern
   Munich, Paris Saint-Germain. Filtering is enforced in the notification
   check itself. Users add/remove clubs from a professional settings card that
   names no source. Legacy «no teams = all» migrates to the nine; an explicit
   previous choice is kept.
7. **News notifications** read «خبر: نص الخبر» only, with no source name.
   Enabled by default for Barcelona and Real Madrid only; users add clubs in
   settings. Anti-flood: max 3 per batch, same headline from several sources
   deduplicated, stale items older than 6 hours ignored.
8. **Assistant intelligence/quota**: wider intent classification, follow-up
   pronouns resolved from context, locally settled answers no longer call
   Gemini, and bounded caches for ambiguous classification, repeated general
   questions, and generated images. Secrets guard and developer answer
   (Aram Aoyal) unchanged.
9. **Reader duplication**: the opening summary card stays as-is; the repeated
   first body paragraph is removed on exact/high similarity after Arabic
   normalization, keeping any real continuation. Consecutive duplicate body
   paragraphs merge into one (numbers are part of the comparison).

## Verification

- `flutter analyze`: 0 errors (pre-existing infos/warnings only).
- `flutter test`: **477/477 passed**, including 39 new batch tests
  (17 news/match-notification clubs, 22 assistant image/dialect/recommend).
- CI: see the build on the pushed head of `feature/anisfm-commentary`.

## Honest limits

- An explicitly saved opt-out of news notifications is respected; the new
  default applies to users who never saved one.
- Club adding is from a catalog of 31 major clubs, not free-text entry.
- Recommendation genre depends on catalog metadata; when the library does not
  confirm the requested genre the assistant says so instead of guessing.
- Link verification is a live check at answer time; it cannot guarantee the
  link stays alive afterwards.
- Generated images carry no written text by design; real steps/data appear on
  the card itself.
- Not yet live-tested on Aram's phone with his real keys; tests use injected
  fakes. No secrets in code or this report.
