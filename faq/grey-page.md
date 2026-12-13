# A grey page is a build error

In a release build Flutter draws a plain grey box where a widget's `build` threw; the debug build's red
screen is the same error. The app replaces that box with `AppErrorBox` ("Something went wrong here." and
"Reload") and writes every uncaught error into the diagnostics log (issue #337, `lib/app_errors.dart`).

- The hooks (`FlutterError.onError`, `PlatformDispatcher.instance.onError`, `ErrorWidget.builder`) are
  installed by `installAppErrorHooks()` in `main()` and nowhere else. Under test the binding owns
  `FlutterError.onError` per test; a hook installed at import time would swallow what `takeException`
  must see.
- Each hook keeps the handler it replaced and calls it besides writing the log. A hook that stops calling
  it hides the console report and makes failing tests pass.
- A test that installs them restores them inside the test body: the binding checks `ErrorWidget.builder`
  before any tear-down runs (see `test/app_errors_test.dart`).
- "Reload" in the box rebuilds the router's pages under a new key (`AppRestart`/`AppRestartBoundary`). A
  part that failed above the router's pages shows the message without the button.
