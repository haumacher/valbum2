# Flutter test notes

- Run with `TZ=UTC` (CI does); never assert a literal clock time.
- Browser-only tests (`browser_*_test.dart`) need `flutter test --platform chrome <file>`; the VM run skips them.
- `kIsWeb` is false under the test binding — web-only paths go through injectable seams
  (`isWeb`, `browserMenu`, `downloadSaver`, `mediaPicker`, …).
- Under the test binding every real `HttpClient` request answers 400 and nothing is sent: inject a
  client or test the widget below the fetch.
- A decoded image frame never arrives under the fake clock (`ui.Codec.getNextFrame()` completes on
  the engine's real event queue): `pumpAndSettle` waits for ever, only a `tester.runAsync` round
  lets it land — the viewer harness's `letImagesDecode`/`pageViewer` do that (#149).
- Request paths in a `MockClient` handler are percent-encoded (`2002-03-03%20Schlosspark…`): match
  on `Uri.decodeComponent(path)`, or the handler serves its fallback.
- A widget test that hands the app a loaded `ServerSettings` or an injected client skips the
  bootstrap: a change to start-up, session or client bootstrap is checked in a real browser
  (`flutter build web`, the jar with `--webroot valbum_ui/build/web`) before the commit (#51).
- `flutter build apk` runs detached with an exit marker (the harness stops it under memory
  pressure); `org.gradle.jvmargs` stays at 2 GB.
