# CLAUDE.md

VAlbum2 — a self-hosted photo/video album. A Java backend (Jetty) serves a folder tree of photos as a
JSON API and never modifies the originals. The only front end is the Flutter app in `valbum_ui/`
(web, mobile, desktop). Direction and decisions: `ROADMAP.md`. Public build instructions: `CONTRIBUTING.md`.

## Build

- Backend (Maven, Java 21): `mvn clean install` from the repo root. Format: `mvn spotless:apply`.
- Demo server: `mvn exec:java@test-server -pl :image-server` → http://localhost:9090/valbum/
- App (Flutter SDK in `~/flutter`): in `valbum_ui/` — `flutter pub get`, `flutter analyze`, `flutter test`.

## Rules

- `model.proto` generates the Java model and `valbum_ui/lib/resource.dart` — edit the proto, never the output.
- Strings: edit only `valbum_ui/lib/l10n/app_en.arb`, then translate and `flutter gen-l10n` (see `faq/localization.md`).
- New dependencies must be compatible with AGPL-3.0-or-later.
- Commit directly to `master` and push after each reviewed, gated change.

## Working method

The method is the personal skills `dev-workflow` and `spec-round` (`~/.claude/skills/`); the
repository has no skills of its own. What they take from this project:

- Work queue: the issues of `haumacher/valbum2` (labels `status:in-progress`, `priority:p0`);
  direction-level decisions go into the decisions log of `ROADMAP.md`.
- Gate: `mvn spotless:apply`, `mvn clean install`, then in `valbum_ui/` `flutter analyze && flutter test`
  — both toolchains even when one side changed (`model.proto` couples them).
- Release without asking when no issue is actionable and CI is green (`RELEASE.md`, "Cutting a release").
- The server writes only sidecar files beside the originals; a sidecar is a persisted format (a
  compatible read path and a fixture written by the older build). The fixture album gets only tiny
  generated images (`GenerateTestAlbum`).
- While the user is still testing the last release, the next one waits for their go; patch releases for
  what they find do not.
- A tap on a photo tile opens the viewer, a long press starts the edit mode, whatever else the tile shows.
  A new feature gets a target of its own; name the gestures in the brief, and ask where the design leaves
  them open.
- Android is the only mobile platform supported; the iOS build only has to compile.
- README and RELEASE are for the ordinary user: short sentences, no internals, developers last.
- A quoted screen text is found through `valbum_ui/lib/l10n/app_de.arb`.

## Talking to the user

Every text the app shows is written for someone who wants to see their photos and knows nothing of
servers or of how the app works.

- Say what happens, in the positive; not what does not happen.
- No mechanism and no justification ("the search uses…", "this link was already opened…"): ask or
  state, do not explain why.
- Do not repeat what the control already shows. A label beats a sentence, one sentence beats two.
- One word per thing: "library" / "Bibliothek" (never "space" / "Bereich" in a text), "AI search" /
  "KI-Suche".
- Rather remove what needs an explanation (do not list what cannot be chosen) than explain it.
- Keep what the reader must know to decide: what is lost, and what leaves the server.

## Knowledge

Non-obvious facts live in `faq/`, one file each. Do **not** document features in this file —
behaviour belongs in code, tests, issues and `ROADMAP.md`. Add a `faq/` file only for a pitfall or
decision a reader could not derive from the code.
