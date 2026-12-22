# Aram TV — Batch 35: Real titles, live/Arabic search, assistant icon, reply notice, assistant freedom

Base: `f312b39` (v1.0.27+35) on `feature/anisfm-commentary`.
New version: **v1.0.28+36**.

## Items

1. **Fake collection titles replaced by the real inner name** — root cause:
   «البرامج الآسيوية 2025» was not recognised as a generic collection
   title, and the real name («مجرد مكياج JUST MAKEUP», «قصة حب أشقائي
   My Sibling's Romance», «الشيف وثلاجتي Chef & My Fridge») only exists
   inside the work's details. Fix: generic detection expanded with
   hamza/taa normalisation (programs/asian/cartoon/documentary and
   origin adjectives in every spelling); a persistent learned-titles
   registry records the real name from the details page itself
   (details screen, assistant verification, and a bounded background
   enrichment of the first fake-titled cards in cinema/search lists,
   concurrency 3, one attempt per card per session), so the card shows
   its real name in every list and search afterwards. Real titles are
   never overwritten, and no name is invented without details proof.
2. **Live search while typing** — 500 ms debounce from two characters,
   progressive partial results, newer generations discard stale ones,
   submit/clear/category change behave as before.
3. **Arabic search recognises an English original title** — the query
   expands to the original name from the shared alias table
   («هجوم العمالقة» → attack on titan, even mid-typing «هجوم العما»)
   plus a phonetic transliteration («ديكستر» → dexter), searched across
   all connectors in parallel; results are ranked by title similarity
   to what the user typed, health/Shabakaty order breaking ties.
4. **Professional assistant icon** — redrawn golden emblem: gradient
   disc with top light, double ring with sweep gradient, laurel leaves,
   almond eyes with pupils and highlights, brows, forehead diamond,
   sparkle; bold features stay readable at bottom-bar size, used in
   header, bottom bar, TV rail, and the popup banner.
5. **Assistant keeps writing after leaving the chat** — the reply
   completes in place naturally; its result is published as an in-app
   notice at the top of the screen for exactly 10 seconds (same banner
   idea as the lost-user nudge, phone and TV), and tapping it returns
   to the assistant tab where the full reply waits. No notice while
   already inside the assistant tab.
6. **Higher assistant level, more reply freedom** — general chat no
   longer returns a cached canned text for a repeated question, and
   generates at temperature 0.85 with a freer prompt: own opinion and
   taste, light humour, explanation when asked, length matched to the
   user, no forced redirect of every ordinary message to the app, one
   smart clarifying question instead of guessing, immediate correction
   when corrected. Guards unchanged: Iraqi dialect only, no secrets,
   no invented channels/features/actions, developer is Aram Aoyal,
   no ESPN mention. Short social replies stay local and varied to
   protect the user's key quota; locally settled answers still never
   call Gemini.

7. **Assistant understands the meant work (added during execution)** —
   root cause of the live failure: «ابحث لي عن انمي هجوم العمالقة»
   kept «ابحث عن» inside the extracted title, so the work was never
   recognised. Command remnants are stripped, a known Arabic name
   inside a longer phrase is recognised by its original name, and
   for ANY film/series/anime asked by an Arabic (meaning-translated)
   name the assistant resolves the real work and its original
   English title semantically, searches the library with it, and
   only presents a strict verified match — no restriction to a
   saved alias list, no different work presented as the requested.
8. **No ads, content only (added during execution, mostly
   WitAnime)** — ad streams (BC.GAME, ad networks, casino/betting
   promos, preroll paths) are rejected during extraction itself,
   filtered again in every playback-resolution path and in the
   player's candidate list, and any media shorter than 45 seconds
   that still reaches the player is rejected as an ad and the next
   source is tried, so an episode shows its real content only. If
   every source of a work is an ad, playback fails honestly instead
   of showing the ad.

9. **Anime order (added during execution)** — Shabakaty 100% first
   in anime, then the other working anime connectors (health order),
   and Anime Slayer results last of all in anime lists, anime
   search, and the assistant's copy choice, because it usually does
   not work as it should.

## Verification

- Dart analysis: no errors in `lib` (pre-existing info/warnings only).
- Full local test suite: **731 passed, 0 failed** (14 new batch-35
  tests including items 7–9 added during execution), after updating
  one old cache expectation to the new no-canned-cache behaviour
  and keeping short social replies local for quota discipline.
- CI on the exact new head: see the delivery report for the run link
  and artifact size as actually observed; nothing is claimed beyond
  what the run page showed.

## Honest limits

- A fake-titled card whose details page itself returns no real name
  (or times out) keeps its collection title until a later successful
  open/enrichment; enrichment covers the first 9 fake cards per list
  view, once per card per session, to protect browsing speed.
- Live search still depends on source sites and the user's network;
  partial-name results are the closest matches the sources return.
- Assistant freedom depends on the injected Gemini keys and network;
  without them the varied local fallback answers.
- Live proof is the user's phone: fake titles correcting in place,
  live/Arabic search, the new icon, the 10-second reply notice after
  leaving the chat, and freer general replies.
