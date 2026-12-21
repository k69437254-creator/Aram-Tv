# Aram TV — Flash autoplay, covers, carateen, speed, pairing, assistant (v1.0.23+31)

Base: `ad21715` (v1.0.22+30) on `feature/anisfm-commentary`.
All existing functions preserved; surgical changes only.

## 1) Flash one-tap autoplay — done (live playback unverified)
- Tapping a match now plays inside Aram directly: no details/server
  panel, no manual "open broadcast page" step. Servers are fetched
  and tried in order automatically (`FlashAutoplayPolicy`); if direct
  extraction yields nothing or every server fails to open, the
  internal web resolver opens automatically and its extracted link is
  handed to Aram's player. A small spinner sits on the tapped card
  only; failure shows one small line on the card and tapping retries.
- Re-tapping the same match after returning from the player starts
  from the next server, so a dead server is not retried first.
- Honest limit: streams are probe-verified during extraction and a
  server that fails *before* the player opens is skipped
  automatically; a stream that dies *inside* the player is not
  auto-switched (back + tap tries the next server). No live match
  was played from the check network, so on-phone playback remains
  Aram's live test.

## 2) Resolver silent wait — done
- Removed «تم العثور على رابط، يجري فتح المشغّل» and its explanation
  (and «جارٍ فحص روابط البث»): silent small spinner only while
  resolving; text appears only on a real error with retry/back.
- Candidate processing is immediate; the 450 ms debounce that could
  keep resetting while candidates streamed in is gone.

## 3) Flash rises to fill the top gap — done
- Root cause: Flash is embedded under the sports header, and its own
  `SafeArea` consumed the status-bar inset a second time, leaving
  the large empty band in the screenshot. Now `SafeArea(top: false)`
  plus tighter top paddings (16→6 header, section row 14→10), so
  the Flash header sits directly under the sports header and more
  match cards are visible complete.

## 4) Covers for works without posters (animerco et al.) — done, with named limits
- `CinemaPosterResolver` rewritten: (a) the work page's own
  `og:image`/`twitter:image` only (previously the first image on the
  page, which could be a related work/logo); (b) verified open
  sources with no key — AniList GraphQL then Jikan/MyAnimeList for
  anime/cartoon, TVMaze for series/asian drama. The old generic
  Bing image search (no identity check) is removed.
- Identity check (`cinema_cover_identity.dart`): normalized title
  must match the candidate's title or a declared synonym (season/
  part/number suffixes tolerated, e.g. Naruto ≠ Naruto Shippuden),
  and year must match within one year when both are known. No match
  ⇒ no image, never another work's cover.
- Throttling: existing in-flight dedup + persistent cache kept;
  external cover APIs are additionally serialized to one call per
  700 ms; in-memory cache capped at 400 entries. Arabic-only titles
  are not searched externally (unreliable identity).
- Honest limits: from the check network AniList returned 403 and
  Jikan was unreachable, and animerco itself answered Cloudflare
  403 (the phone clearly received its catalogue, so its network
  differs); TVMaze answered live. Cover fetching therefore could
  not be live-verified for anime here — Aram's phone is the judge.
  Some source years are addition/season years (e.g. a 2018 anime
  listed as 2025), so those cards stay coverless rather than risk a
  wrong image. Movies get the work-page og:image only (no reliable
  keyless movie-cover source was verified).

## 5) carateen anime not playing — root cause fixed, live playback unverified
- Live diagnosis with the app's headers: `carateen.tv` answered 200
  (Nuxt SSR). A show page (`/watch/1121`) lists episodes as
  `a.episode-row` → `/watch/1121/15435`, but the provider profile's
  episode selectors (`.episode-card a`, `a.ep-link`,
  `a[href*="episode"]`) matched none of them, so details returned
  zero episodes and nothing could play. Selectors now include
  `a.episode-row[href]`; related shows stay excluded by the
  same-show path filter (now trailing-slash safe).
- Episode number was parsed from anchor+parent text, so every
  episode inherited the last number in the container and ordering
  broke; the anchor's own text is parsed first now.
- Details fetching now uses the same desktop-UA retry as
  browse/search.
- The episode page carries `<video class="vod-video" preload="none">`
  with no `src`; the media URL is fetched by JS after a play tap.
  The internal resolver now clicks an empty-src video and its play
  control so that request fires and is captured (fetch/XHR payload
  inspection already existed). No login/paywall/protection was
  bypassed and no client identity was mimicked.
- Honest limit: the final media request/playback could not be
  executed from the check network (needs the in-app WebView), so
  carateen playback on Aram's phone is the real test.

## 6) Speed/smoothness — done (code-level, measurable)
- Resolver: −450 ms artificial delay per resolution (item 2).
- Flash list: `cacheExtent: 720`, `RepaintBoundary` per card,
  stale day-load responses ignored via a generation counter.
- Cinema poster: fallback lookup scheduled once instead of a fresh
  post-frame callback on every rebuild; `gaplessPlayback` +
  medium filter quality on poster images; cover-API throttling and
  memory cap (item 4) keep scrolling from hammering the network.
- No function or feature removed.

## 7) TV pairing font/underline — done
- Root cause: the pairing screen had no `Scaffold`/`Material`
  ancestor, so Flutter's default text style (yellow, underlined)
  applied to every text outside buttons/fields — exactly the
  screenshot. It is now wrapped in `Scaffold` +
  `DefaultTextStyle.merge(decoration: none)`, inheriting the app's
  Arabic font (IBM Plex Sans Arabic theme; Cairo is not used in
  this app). QR scanning, LAN discovery and manual IP/code entry
  are untouched.

## 8) Assistant intelligence — done (incremental)
- App knowledge updated: Flash one-tap autoplay (catalogue, topic
  card, direct answer incl. pronoun follow-up «واذا ما تشتغل؟»
  after Flash talk), verified-cover behaviour, settings without
  studio already present. Comparison questions («الفرق بين VIP2
  وFlash») still get the seven-sections answer, not Flash help.
- Typo fixes added (الفلاش/فلاشش/flach/falsh, كارايتين, انيميركو).
- Anti-repeat strengthened from exact-text to normalized comparison
  (punctuation/diacritic/short-lead differences no longer count as
  a new reply), and a concatenated-options bug in the pairing
  reply (one option ⇒ guaranteed repeat) is fixed.
- No claims without evidence; sensitive internals remain undisclosed.

## Tests
- New: `test/flash_autoplay_covers_carateen_batch_test.dart`
  (autoplay order/resolver/rotation, silent-wait contract, cover
  identity incl. wrong-year rejection, carateen episode-row parsing
  with related-show exclusion, pairing Scaffold contract, assistant
  Flash answer + follow-up + typo).
- Updated: `test/web_stream_resolver_fallback_contract_test.dart`
  (Flash autoplay contract replaces the manual-button expectation).
- `flutter analyze --no-pub`: no errors (pre-existing infos/warnings
  only, as CI allows).
- Full `flutter test`: 689 passed, 0 failed (local, 2026-12-22).
