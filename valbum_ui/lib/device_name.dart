/// The name this device announces itself with when it signs in (issue #346).
///
/// Nobody edited the name field the sign-in and the invitation once had, so
/// every device in "My devices" was called the same. The device now names
/// itself: a browser by browser and system ("Firefox (Windows)"), the Android
/// app by its maker and model ("Samsung SM-G991B"), a desktop by the
/// computer's name; where nothing can be read, the generic name of its
/// platform. A device that signed in before keeps the name it stored. The
/// name goes only to the library's own server, which stores what it is given.
///
/// What a platform says about itself is read in `platform_web.dart` and
/// `platform_io.dart` ([platformDeviceName]); the naming itself is made of
/// pure functions here, so that a test can give them any input.
library;

import 'package:flutter/foundation.dart';

import 'l10n/app_localizations.dart';
import 'platform.dart';

/// The generic name of this platform, where the device says nothing better
/// about itself.
String genericDeviceName(AppLocalizations l10n) {
  if (kIsWeb) {
    return l10n.deviceNameThisBrowser;
  }
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => l10n.deviceNameAndroid,
    TargetPlatform.iOS => l10n.deviceNameIPhone,
    TargetPlatform.macOS => l10n.deviceNameMac,
    TargetPlatform.windows => l10n.deviceNameWindows,
    TargetPlatform.linux => l10n.deviceNameLinux,
    TargetPlatform.fuchsia => l10n.deviceNameOther,
  };
}

/// Whether [name] is one of the generic names, in any language of the app:
/// "This browser", "Android phone", … — see [genericDeviceName].
bool isGenericDeviceName(String name) {
  for (var locale in AppLocalizations.supportedLocales) {
    var l10n = lookupAppLocalizations(locale);
    if ({
      l10n.deviceNameThisBrowser,
      l10n.deviceNameAndroid,
      l10n.deviceNameIPhone,
      l10n.deviceNameMac,
      l10n.deviceNameWindows,
      l10n.deviceNameLinux,
      l10n.deviceNameOther,
    }.contains(name)) {
      return true;
    }
  }
  return false;
}

/// Reads what this device says its name is, `null` where it says nothing
/// usable; a test replaces it, see [deviceNameReader].
Future<String?> Function() _reader = platformDeviceName;

/// The answer of [_reader], once it was read: asked once per run and kept.
///
/// The answer itself and not its future: a future completes in the zone it
/// was made in, which in a widget test is the test's, and the next test
/// would wait on it forever.
({String? name})? _known;

/// The question to [_reader] while it is being answered.
Future<String?>? _asking;

/// What reads this device's own name: the platform's by default.
///
/// A test replaces it; replacing it forgets the name read before, so that
/// each test sees its own.
Future<String?> Function() get deviceNameReader => _reader;

set deviceNameReader(Future<String?> Function() reader) {
  _reader = reader;
  _known = null;
  _asking = null;
}

/// The name this device signs in under: the [stored] one where the device
/// has one of its own (its entry in "My devices" keeps its name), else the
/// one the device gives itself, else the generic name of its platform.
Future<String> thisDeviceName(AppLocalizations l10n, {String? stored}) async {
  var kept = stored?.trim() ?? "";
  // A generic name is what the name field was pre-filled with before issue
  // #346 and nobody edited: no name of the device's own, so not kept.
  if (kept.isNotEmpty && !isGenericDeviceName(kept)) {
    return kept;
  }
  var known = _known;
  if (known == null) {
    String? read;
    try {
      read = await (_asking ??= _reader());
    } catch (_) {
      // A platform that cannot be asked is a platform that said nothing.
      read = null;
    } finally {
      _asking = null;
    }
    known = _known = (name: read);
  }
  var derived = known.name;
  return derived == null || derived.trim().isEmpty
      ? genericDeviceName(l10n)
      : derived.trim();
}

/// The name of a browser: "Browser (System)", read from its user agent
/// [userAgent].
///
/// [platform] is `navigator.userAgentData.platform` where the browser has it
/// (Chromium's), the system where the user agent names none; [touchPoints]
/// is `navigator.maxTouchPoints`, which tells an iPad from a Mac: Safari on
/// an iPad says "Macintosh" in its user agent, and no Mac has a touch screen.
///
/// The browser alone where the system is unknown, `null` where the browser
/// is: the caller then takes the generic name. Names of browsers and systems
/// are names and not translated.
String? browserDeviceName(String userAgent,
    {String platform = "", int touchPoints = 0}) {
  var system = _systemOf(userAgent, platform, touchPoints);
  var browser = _browserOf(userAgent, system);
  if (browser == null) {
    return null;
  }
  return system == null ? browser : "$browser ($system)";
}

/// The browser a user agent names.
///
/// The order matters: every Chromium browser also says "Chrome" and "Safari",
/// Chrome and Firefox on an iPhone say "Safari" with their own token
/// ("CriOS", "FxiOS") beside it, and Safari is only Safari on Apple's systems.
String? _browserOf(String agent, String? system) {
  bool has(String token) => agent.contains(token);
  if (has("Edg/") || has("EdgA/") || has("EdgiOS/") || has("Edge/")) {
    return "Edge";
  }
  if (has("OPR/") || has("OPiOS/") || has("OPT/") || has("Opera")) {
    return "Opera";
  }
  if (has("SamsungBrowser/")) {
    return "Samsung Internet";
  }
  if (has("Firefox/") || has("FxiOS/")) {
    return "Firefox";
  }
  if (has("Chromium/")) {
    return "Chromium";
  }
  if (has("Chrome/") || has("CriOS/")) {
    return "Chrome";
  }
  if (has("Safari/") &&
      (system == "Mac" || system == "iPhone" || system == "iPad")) {
    return "Safari";
  }
  return null;
}

/// The system a user agent names, else the one [platform] names.
///
/// Android says "Linux" too, and an iPhone "like Mac OS X": the specific
/// names are asked first.
String? _systemOf(String agent, String platform, int touchPoints) {
  bool has(String token) => agent.contains(token);
  if (has("iPad")) {
    return "iPad";
  }
  if (has("iPhone")) {
    return "iPhone";
  }
  if (has("iPod")) {
    return "iPod";
  }
  if (has("Android")) {
    return "Android";
  }
  if (has("CrOS")) {
    return "ChromeOS";
  }
  if (has("Windows")) {
    return "Windows";
  }
  if (has("Macintosh") || has("Mac OS X")) {
    return touchPoints > 1 ? "iPad" : "Mac";
  }
  if (has("Linux") || has("X11")) {
    return "Linux";
  }
  return switch (platform.trim()) {
    "Windows" => "Windows",
    "macOS" => "Mac",
    "Linux" => "Linux",
    "Android" => "Android",
    "Chrome OS" || "ChromeOS" => "ChromeOS",
    _ => null,
  };
}

/// The name of an Android phone: its [model] as its [maker] names it, the
/// maker in front unless the model already starts with it ("Samsung
/// SM-G991B", "Xiaomi 13"); `null` where neither says anything.
String? androidDeviceName(String maker, String model) {
  var make = _said(maker);
  var kind = _said(model);
  if (make.isEmpty) {
    return kind.isEmpty ? null : kind;
  }
  var named = make[0].toUpperCase() + make.substring(1);
  if (kind.isEmpty) {
    return named;
  }
  if (kind.toLowerCase().startsWith(make.toLowerCase())) {
    return kind;
  }
  return "$named $kind";
}

/// [value] trimmed, empty where the platform answered "unknown".
String _said(String value) {
  var trimmed = value.trim();
  return trimmed.toLowerCase() == "unknown" ? "" : trimmed;
}

/// The name of a computer from its host name: the name without its domain,
/// `null` where it has none ("localhost").
String? computerName(String hostName) {
  var name = hostName.trim();
  if (RegExp(r"^[0-9.:]*$").hasMatch(name)) {
    // An address names no computer.
    return null;
  }
  var dot = name.indexOf(".");
  if (dot > 0) {
    name = name.substring(0, dot);
  }
  if (name.isEmpty || name.toLowerCase() == "localhost") {
    return null;
  }
  return name;
}
