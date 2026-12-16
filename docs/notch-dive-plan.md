# Notch Dive: build plan

Agreed 2026-12-10. Source: the Notch Dive PRD, adjusted by the decisions below. Notch Dive is a game inside mynotch, not a standalone app.

## Decisions that change the PRD

| Topic | PRD | Decision |
| --- | --- | --- |
| Home | Standalone app, macOS 13, DynamicNotchKit | New game in mynotch (macOS 26+), using its notch window and key focus. No DynamicNotchKit. |
| Hotkey | Open question | Dedicated global hotkey, default ⌃⌥D, rebindable. Opens on the current round or the results. Pressing it again closes. |
| Focus | Not covered | Remember the frontmost app on open and reactivate it on close. |
| Hidden timer | Timer runs while hidden | A round that expires while hidden scores 0 m. The next round's 40 s starts only when the panel is opened. |
| Restart | Saved across restarts | Dive state saved after each answer. Relaunch the same day resumes. An expired round scores 0 m. |
| After the dive | Not covered | Hotkey shows results and streak only. No practice mode. |
| Day boundary | Not covered | Local calendar date. |
| Answer lists | At least 30 | 30 to 100 answers per prompt, ranked by popularity, ties broken alphabetically. |
| Off-list answers | Not covered | "Not in this dive's list" message, retry allowed. Nothing logged. |
| Streak | Not covered | Any finished dive (timeouts included) on consecutive local dates. |
| v1 extras | R10 to R12 optional | R10 streak and best depth, R11 dive animation and R12 copy share text are all in v1. |
| Content | 7 minimum, 70 target | 70 prompts. After 10 days the same order repeats. |
| Word prompts | Undefined | Words with a constraint, such as "5-letter word ending in -ight". Depth from wordfreq rank. |
| Data checking | Check every file by hand | Pipeline plus per-prompt override files plus a flagged-issues report. You review the report and spot-check. |
| Licence | Open question | mynotch is MIT and public. Wikidata and Wikipedia pageviews are CC0. wordfreq data is CC BY-SA 4.0, so word prompts ship with credit in the README and Settings. |
| Build order | Notch window first | Data pipeline first. The notch window risk is already solved by mynotch. |

## Layout

```
tools/notchdive/
  prompts.yaml            prompt definitions: id, type, text, source params
  overrides/<id>.json     manual additions, alias fixes, depth overrides, removals
  build.py                fetch, rank, apply overrides, write JSON and report
  report/                 generated flagged-issues report (not shipped)
Sources/MyNotch/Games/NotchDive/
  Prompts/<id>.json       generated, bundled
  Prompts/order.json      prompt IDs, shuffled once and saved
  DiveModels.swift        Prompt, Answer, Tier, RoundResult, Dive
  AnswerMatcher.swift     normalization and lookup
  DiveEngine.swift        pure state machine, injected clock
  DiveStore.swift         UserDefaults persistence, streak, best depth
  PromptStore.swift       loads JSON, picks the day's 7
  DiveView.swift          panel UI and results
  DiveHotkey.swift        global shortcut and focus restore
Tests/MyNotchTests/NotchDive*Tests.swift
```

### Prompt file schema

```json
{
  "id": "countries",
  "prompt": "Name a country",
  "type": "factual",
  "answers": [{ "name": "Japan", "aliases": ["Nippon"], "depth": 112 }]
}
```

`depth = round(rank / (count − 1) × 1000)`, with `count` capped at 100. Overrides can set `depth` directly.

## Milestones

Each one ends with something you can run or a test that passes.

### 0. Spike (small)
- Find how ⌃⌥N and ⌃⌥R are registered, and how the Game tab holds the panel open and takes key focus.
- Fix the JSON schema above and the order file format.
- Check the current Wikidata SPARQL endpoint and the Wikimedia pageviews API before writing the script, since Wikidata is moving to a new backend.
- Done when: the three facts are written down in this file.

Spike results (2026-12-10):
- Hotkeys are Carbon `RegisterEventHotKey` calls in `Sources/MyNotch/System/GlobalShortcut.swift`, all fixed to ⌃⌥ plus a key. They are not rebindable today, so a rebind setting is new work.
- ⌃⌥D is already taken by the agent Deny shortcut (also used: N, Y, Space, arrows, R, S). The default for Notch Dive needs a new key.
- Wikidata SPARQL (`query.wikidata.org/sparql`) and the Wikimedia pageviews REST API both answer on 2026-12-10. The pageviews API rate-limits fast loops, so the script sleeps and caches.
- Python 3.13 with a venv in `tools/notchdive/.venv` (wordfreq 3.1.1, PyYAML, requests). Word dictionary: `Games/SpellingBee/enable.txt`.

### 1. Pipeline on 3 prompts (riskiest)
- One prompt per source type: countries (Wikidata, linked wiki pages), a word-constraint prompt (wordfreq), a messy category such as animals (hand-checked list with Wikipedia pageviews).
- `build.py` writes the JSON, applies overrides, caps at 100, breaks ties alphabetically.
- Report flags: alias used by two answers, aliases that collide after normalization, fewer than 30 answers, many ties, obvious outliers (a popular answer deeper than 500 m).
- Done when: for countries, "Japan" lands in Surface, an obscure country lands in Abyss, and the report runs clean after overrides.

### 2. Matching and engine
- `AnswerMatcher`: fold case, accents and punctuation, collapse whitespace, exact match on names and aliases. No typo tolerance, so "Niger" never matches "Nigeria".
- `DiveEngine`: rounds, wrong-answer retry, first accepted answer locks, timeout scores 0, stored end time, round not started until the panel opens, tier from depth.
- Swift Testing coverage: matching (accents, punctuation, aliases, Niger vs Nigeria), tier boundaries (199/200, 449/450, 699/700, 899/900), timer with a fake clock including expiry while hidden, full 7-round total.
- Done when: all tests pass with the 3 prompt files.

### 3. UI, hotkey and focus
- Dive screen: prompt, timer, round number, total depth, focused text field, short wrong-answer message, depth and tier after each accepted answer (R2, R3, R5).
- Results screen with all 7 rounds (R6).
- ⌃⌥D opens the notch on the Dive screen and closes it again. Frontmost app saved on open, reactivated on close. Setting to rebind it.
- Also reachable from the Game picker.
- Done when: with Safari in front you press ⌃⌥D, type an answer, press Return, press ⌃⌥D, and keep typing in Safari.

### 4. Daily set and persistence
- `PromptStore`: dayIndex counted from a fixed epoch date in local time, `set = dayIndex mod (promptCount / 7)`, the 7 IDs are that slice of `order.json`.
- `DiveStore`: one scored dive per day, in-progress dive saved after each answer, streak, best depth, resume on relaunch (an expired round scores 0 m).
- Finished day: hotkey shows results and streak.
- Done when: quit mid-round, relaunch, and the dive resumes; changing the system date gives a different set and a continuing or reset streak as expected.

### 5. Content: 70 prompts
- Fill `prompts.yaml` and `overrides/` for about 25 factual, 20 word, 25 category prompts.
- Shuffle once into `order.json`.
- Review the report, fix by override, spot-check a sample of each type, especially depth outliers and missing common answers.
- Done when: 70 files, zero blocking report issues, and you have played a few days' sets.

### 6. Polish and release notes
- Dive animation (R11), copy share text (R12), streak and best depth on results (R10).
- Credit wordfreq, Wikidata and Wikipedia in the README and Settings.
- Update README and SPEC.md.
- Done when: the acceptance test below passes.

## Acceptance

With Wi-Fi off, open by the hotkey from another app, play all 7 prompts, see the total depth and tiers on the results screen, quit and relaunch to see the result kept, and see today's streak and best depth.

## Risks

| Risk | Response |
| --- | --- |
| Wikidata endpoint or backend changes | Check in milestone 0. The script reads the endpoint from one constant. |
| wordfreq is unmaintained and CC BY-SA | Pin the version, ship attribution. Fall back to another list only if install breaks. |
| Rank-based depth misjudges obscurity | Per-answer depth overrides in the override files. |
| Missing or odd answers | Manual additions in overrides, kept as a list. |
| Text field loses focus when the notch opens from another app | mynotch's key catcher already does this for games. Verify in milestone 3 and fall back to a custom key panel if not. |
| System date changes alter the set | Accepted. The set follows the local date. |
