# The browser's context menu is switched asynchronously

- Flutter's `BrowserContextMenu.disableContextMenu()` / `enableContextMenu()` return futures, and
  `BrowserContextMenu.enabled` flips only when the call has completed.
- Deciding "is a call needed?" from that flag loses a release directly followed by an acquire
  (pointer from one tile straight onto its neighbour): the second call sees the stale flag and is
  skipped, and the browser's menu ends up on under a held claim (issue #331).
- So `BrowserMenu` (`persons_view.dart`) keeps the applied state itself, set after each awaited call,
  and runs one loop with at most one call in flight until applied equals wanted. Never call the two
  Flutter methods from anywhere else.
- Tests reach the loop through `BrowserMenuChannel`; `kIsWeb` is false under the test binding.
