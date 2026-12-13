/// The URL grammar of the app: the [VAlbumRoute] a location denotes, and the
/// location a route is shown at.
///
/// This library is pure: it knows nothing about widgets, the `Navigator` or
/// the album model, so the mapping can be unit-tested on its own. The router
/// wiring lives in `app.dart`.
///
/// ## The grammar
///
/// The routes are the views the retired GWT client addressed in its URL hash
/// (`App`, `ResourcePath`, `ToPath`), written as real paths instead:
///
/// | location                                    | route                                     |
/// | ------------------------------------------- | ----------------------------------------- |
/// | `/`                                          | [ListingOrAlbumRoute] of the root         |
/// | `/2005-08-24 Blumen/`                        | [ListingOrAlbumRoute] (`[2005-08-24 Blumen]`) |
/// | `/2005-08-24 Blumen/IMG_0417.JPG`            | [ImageRoute]                              |
/// | `/2005-08-24 Blumen/IMG_0417.JPG/alternatives/` | [AlternativesRoute]                    |
/// | `/2005-08-24 Blumen/IMG_0417.JPG/alternatives/IMG_0418.JPG` | [MemberRoute]          |
/// | `/.duplicates/`                              | [DuplicatesRoute]                         |
/// | `/2005-08-24 Blumen/.search/?q=…`            | [SearchRoute], the criteria in `q`        |
/// | `/2005/.search/2005-08-24 Blumen/`            | [ListingOrAlbumRoute] opened from the search of `2005` |
/// | `/.duplicates/2005-08-24 Blumen/IMG_0417.JPG` | [ImageRoute] seen from the overview     |
/// | `/.duplicates/2005-08-24 Blumen/IMG_0417.JPG/alternatives/` | [AlternativesRoute] seen from the overview |
/// | `/.duplicates/2005-08-24 Blumen/IMG_0417.JPG/alternatives/IMG_0418.JPG` | [MemberRoute] seen from the overview |
/// | `/.similar/`                                 | [SimilarRoute]                            |
/// | `/.status/`                                  | [StatusRoute]                             |
/// | `/.similar/2005-08-24 Blumen/IMG_0417.JPG`    | [ImageRoute] seen from that overview      |
/// | `/2005-08-24 Blumen/.news/<key>/`             | [NewsRoute], an entry of the bell        |
/// | `/2005-08-24 Blumen/.news/<key>/IMG_0417.JPG` | [ImageRoute] paging through that entry   |
///
/// A folder or album is therefore addressed **with** a trailing slash and an
/// image **without** one, exactly as the GWT client did. The segment
/// [alternativesSegment] is reserved: a folder of that name is not
/// addressable.
///
/// ## The base path
///
/// A route path is relative to the *app base*, the directory the app was
/// loaded from — the same derivation `urls.dart` uses for the data URL, and
/// the value the Flutter web build writes into `<base href="...">` of
/// `index.html`. Served under the context path `/valbum/`, the album
/// `2005-08-24 Blumen` therefore lives at
/// `/valbum/2005-08-24%20Blumen/`, and [parseRoute] with `basePath: "/valbum/"`
/// maps that location back to `ListingOrAlbumRoute(["2005-08-24 Blumen"])`.
///
/// On the web the base is stripped by Flutter's path URL strategy before the
/// location reaches the app (see `usePathUrlStrategy` in `main.dart`), so the
/// router itself works with `basePath: "/"`; [parseRoute] and [routeToUri] still take
/// the base explicitly, so that a full browser location can be mapped
/// directly.
library;

import 'package:flutter/foundation.dart';

/// The reserved path segment introducing the "alternatives" view of a group.
const String alternativesSegment = "alternatives";

/// The reserved path segment introducing the face editor of an album (#126).
///
/// Like [alternativesSegment]: an album of that name is not addressable. The
/// editor is a level of its own rather than a dialog over the album, so that
/// the album stays mounted beneath it (issue #93), the way back is the app
/// bar's `leading` (issue #100) and the browser's back button leads out of it
/// through the router's leave guard (issue #99).
const String personsSegment = "persons";

/// The reserved path segment introducing the trash of an album (#152).
///
/// Like [personsSegment]: an album of that name is not addressable, and the
/// page is a level of its own on the album (issue #93), left by the app bar's
/// `leading` (issue #100). It buffers nothing — every restore is written at
/// once — so no leave guard is registered for it.
const String trashSegment = "trash";

/// The path segment of the space-level overview of the photographs lying in
/// more than one album (#220), addressed at the root as `/.duplicates/`.
///
/// A leading dot, unlike [personsSegment] and [trashSegment]: no folder of a
/// library can carry one (the server ignores every such name, issue #173), so
/// this address shadows no album a library could hold, and a page load of it
/// is a deep link like any other (its last segment is the trailing slash's).
const String duplicatesSegment = ".duplicates";

/// The path segment of the space-level overview of the shots of the same
/// scenery in several albums (#257), addressed at the root as `/.similar/`,
/// beside [duplicatesSegment] and shadowing nothing for the same reason.
const String similarSegment = ".similar";

/// The path segment of the status page of issue #305, addressed at the root
/// as `/.status/`, beside [duplicatesSegment] and shadowing nothing for the
/// same reason.
const String statusSegment = ".status";

/// The segment of the search view below a folder (`/<folder>/.search/`), see
/// issue #227 and [SearchRoute]. No folder of a library carries a leading dot,
/// so it shadows nothing.
const String searchSegment = ".search";

/// The segment of the view of an entry of the bell below its album
/// (`/<album>/.news/<key>/`), see issue #268 and [NewsRoute]. No folder of a
/// library carries a leading dot, so it shadows nothing.
const String newsSegment = ".news";

/// The parameter of the location carrying the criteria of the search view,
/// see [SearchRoute.query] (issue #243).
const String searchQueryParameter = "q";

/// One addressable view of the app.
///
/// Every route names the enclosing listing or album by its [albumPath] (the
/// folder names below the album root) and, where it shows something inside an
/// album, the image by its file name.
@immutable
sealed class VAlbumRoute {
  const VAlbumRoute();

  /// The path of the listing or album the route lives in.
  List<String> get albumPath;

  /// The route reached by the "up" action, `null` at the root.
  ///
  /// The image returns to its album, and so does everything a group is looked
  /// at through: the alternatives view and a group member both go straight
  /// back to the album (issue #79). A group is one thing in the album, and
  /// climbing out of it through the alternatives and then through the
  /// representative made three steps out of one. A listing or album returns to
  /// its parent folder.
  VAlbumRoute? get up;

  /// The path segments of this route below the app base.
  ///
  /// A trailing empty segment marks the trailing slash of a folder location.
  List<String> get segments;

  /// The same view of the listing or album at [path].
  ///
  /// What is shown *within* the album — the image, the group, the member — is
  /// kept; only the path of the album itself is exchanged. This is how a
  /// canonical `~owner/…` route is re-spelled in the viewer's own coordinates
  /// when a link leads to the same album, see issue #50.
  VAlbumRoute withAlbumPath(List<String> path);

  /// Whether this view of an image was reached from the overview of the
  /// photographs in several albums and leads back there, see
  /// [DuplicatesRoute] (issues #228, #231).
  ///
  /// Only the views of an image carry it — the viewer ([ImageRoute]), the
  /// alternatives of its group ([AlternativesRoute]) and one of their members
  /// ([MemberRoute]) — and a step from one of them to another passes it on.
  bool get fromDuplicates => false;

  /// Whether this view of an image was reached from the overview of the
  /// shots of the same scenery and leads back there, see [SimilarRoute]
  /// (issue #257) — passed on exactly as [fromDuplicates] is.
  bool get fromSimilar => false;

  /// Whether this view of an image was opened from the search view below
  /// [albumPath] and returns there, see [SearchRoute] (issue #227).
  bool get fromSearch => false;

  /// The folder whose search view this view was opened from and returns to,
  /// `null` for a view that leads elsewhere: [albumPath] for a photo
  /// [fromSearch], and the folder searched for a listing or album opened
  /// from the albums a search found (issue #332), see
  /// [ListingOrAlbumRoute.searchedFrom].
  List<String>? get searchedFrom => null;

  /// The key of the entry of the bell this view shows the photographs of,
  /// `null` for any other view, see [NewsRoute] (issue #268).
  String? get newsKey => null;

  /// The location of this route below the app base, e.g. `/a/b.jpg`.
  String get path => "/${Uri(pathSegments: segments).path}";
}

/// A folder listing or an album, addressed with a trailing slash.
///
/// One opened from the albums a search found ([searchedFrom], issue #332) is
/// the same listing or album, but it sits on that search, as a photo opened
/// from the search does ([ImageRoute.fromSearch]): it is addressed below the
/// search's segment (`/2005/.search/2005-08-24 Blumen/`), and its way [up]
/// (the app bar, `Escape`, the system's and the browser's back button) leads
/// back to the search, which stays mounted beneath it.
class ListingOrAlbumRoute extends VAlbumRoute {
  @override
  final List<String> albumPath;

  /// The folder whose search this listing or album was opened from and
  /// returns to, `null` for one reached any other way; [albumPath] lies
  /// below it.
  @override
  final List<String>? searchedFrom;

  const ListingOrAlbumRoute(this.albumPath, {this.searchedFrom});

  /// The root listing.
  static const ListingOrAlbumRoute root = ListingOrAlbumRoute([]);

  @override
  VAlbumRoute? get up {
    var search = searchedFrom;
    if (search != null) {
      return SearchRoute(search);
    }
    return albumPath.isEmpty
        ? null
        : ListingOrAlbumRoute(albumPath.sublist(0, albumPath.length - 1));
  }

  @override
  List<String> get segments {
    var search = searchedFrom;
    if (search == null) {
      return [...albumPath, ""];
    }
    return [
      ...search,
      searchSegment,
      ...albumPath.sublist(search.length),
      "",
    ];
  }

  @override
  VAlbumRoute withAlbumPath(List<String> path) => ListingOrAlbumRoute(path);

  @override
  bool operator ==(Object other) =>
      other is ListingOrAlbumRoute &&
      listEquals(albumPath, other.albumPath) &&
      listEquals(searchedFrom, other.searchedFrom);

  @override
  int get hashCode => Object.hash(Object.hashAll(albumPath),
      searchedFrom == null ? null : Object.hashAll(searchedFrom!));

  @override
  String toString() => "ListingOrAlbumRoute($path)";
}

/// A single image of an album, shown in the viewer.
///
/// If the image belongs to an `ImageGroup`, the viewer shows the group (and
/// offers the way down to its [AlternativesRoute]), as the GWT client did.
///
/// A viewer opened from the overview of the photographs in several albums
/// ([fromDuplicates], issue #228) is the same viewer of the same album — it
/// loads that album and pages through it — but it sits on the overview rather
/// than on its album: it is addressed below `/.duplicates/`
/// (`/.duplicates/2023 Trip/IMG_1.jpg`), and its way [up] (the app bar, the
/// `Escape` key, the system's and the browser's back button) leads back to the
/// overview, which stays mounted beneath it.
class ImageRoute extends VAlbumRoute {
  @override
  final List<String> albumPath;

  /// The file name of the image within its album.
  final String name;

  /// Whether the viewer was opened from the overview of the photographs in
  /// several albums and returns there, see [DuplicatesRoute].
  @override
  final bool fromDuplicates;

  /// Whether the viewer was opened from the overview of the shots of the
  /// same scenery and returns there, see [SimilarRoute].
  @override
  final bool fromSimilar;

  /// Whether the viewer pages through the results of the search view below
  /// [albumPath] and returns there (issue #227): [name] is then the
  /// photograph's path below that folder, see [SearchRoute].
  @override
  final bool fromSearch;

  /// The key of the entry of the bell whose photographs the viewer pages
  /// through and returns to (issue #268), `null` for any other viewer: [name]
  /// is the photograph's name in its album, see [NewsRoute].
  final String? news;

  @override
  List<String>? get searchedFrom => fromSearch ? albumPath : null;

  const ImageRoute(this.albumPath, this.name,
      {this.fromDuplicates = false,
      this.fromSimilar = false,
      this.fromSearch = false,
      this.news});

  @override
  String? get newsKey => news;

  /// Another image of the same album, seen from where this one is: paging in
  /// a viewer opened from the overview keeps its way back to the overview.
  ImageRoute withName(String other) => ImageRoute(albumPath, other,
      fromDuplicates: fromDuplicates,
      fromSimilar: fromSimilar,
      fromSearch: fromSearch,
      news: news);

  @override
  VAlbumRoute? get up => fromDuplicates
      ? const DuplicatesRoute()
      : fromSimilar
          ? const SimilarRoute()
          : fromSearch
              ? SearchRoute(albumPath)
              : news != null
                  ? NewsRoute(albumPath, news!)
                  : ListingOrAlbumRoute(albumPath);

  @override
  List<String> get segments => [
        if (fromDuplicates) duplicatesSegment,
        if (fromSimilar) similarSegment,
        ...albumPath,
        if (fromSearch) searchSegment,
        if (news != null) ...[newsSegment, news!],
        name,
      ];

  @override
  VAlbumRoute withAlbumPath(List<String> path) => ImageRoute(path, name,
      fromDuplicates: fromDuplicates,
      fromSimilar: fromSimilar,
      fromSearch: fromSearch,
      news: news);

  @override
  bool operator ==(Object other) =>
      other is ImageRoute &&
      name == other.name &&
      fromDuplicates == other.fromDuplicates &&
      fromSimilar == other.fromSimilar &&
      fromSearch == other.fromSearch &&
      news == other.news &&
      listEquals(albumPath, other.albumPath);

  @override
  int get hashCode => Object.hash(Object.hashAll(albumPath), name,
      fromDuplicates, fromSimilar, fromSearch, news);

  @override
  String toString() => "ImageRoute($path)";
}

/// The "alternatives" view of the group represented by an image.
///
/// Reached from a viewer opened from the overview of the photographs in
/// several albums ([fromDuplicates], issue #231), it is addressed below
/// `/.duplicates/` like that viewer and leads back to the overview.
class AlternativesRoute extends VAlbumRoute {
  @override
  final List<String> albumPath;

  /// The file name of the image whose group is shown.
  final String name;

  @override
  final bool fromDuplicates;

  @override
  final bool fromSimilar;

  const AlternativesRoute(this.albumPath, this.name,
      {this.fromDuplicates = false, this.fromSimilar = false});

  /// One member of this group, seen from where the group is.
  MemberRoute member(String member) => MemberRoute(albumPath, name, member,
      fromDuplicates: fromDuplicates, fromSimilar: fromSimilar);

  /// The album, not the image the group is shown for (issue #79) — or the
  /// overview it was reached from (issue #231).
  ///
  /// The group overview is still reached from the album's tile; it is only no
  /// longer on the way *out*, where it used to add a stop nobody asked for.
  @override
  VAlbumRoute? get up => fromDuplicates
      ? const DuplicatesRoute()
      : fromSimilar
          ? const SimilarRoute()
          : ListingOrAlbumRoute(albumPath);

  @override
  List<String> get segments => [
        if (fromDuplicates) duplicatesSegment,
        if (fromSimilar) similarSegment,
        ...albumPath,
        name,
        alternativesSegment,
        "",
      ];

  @override
  VAlbumRoute withAlbumPath(List<String> path) => AlternativesRoute(path, name,
      fromDuplicates: fromDuplicates, fromSimilar: fromSimilar);

  @override
  bool operator ==(Object other) =>
      other is AlternativesRoute &&
      name == other.name &&
      fromDuplicates == other.fromDuplicates &&
      fromSimilar == other.fromSimilar &&
      listEquals(albumPath, other.albumPath);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(albumPath), name, fromDuplicates, fromSimilar);

  @override
  String toString() => "AlternativesRoute($path)";
}

/// One image of a group, shown in the viewer in "detail mode".
///
/// Like [AlternativesRoute], it keeps the way back to the overview of the
/// photographs in several albums where it was reached from there
/// ([fromDuplicates], issue #231).
class MemberRoute extends VAlbumRoute {
  @override
  final List<String> albumPath;

  /// The file name of the image the group is addressed by.
  final String name;

  /// The file name of the group member shown.
  final String member;

  @override
  final bool fromDuplicates;

  @override
  final bool fromSimilar;

  const MemberRoute(this.albumPath, this.name, this.member,
      {this.fromDuplicates = false, this.fromSimilar = false});

  /// Another member of the same group, seen from where this one is.
  MemberRoute withMember(String other) => MemberRoute(albumPath, name, other,
      fromDuplicates: fromDuplicates, fromSimilar: fromSimilar);

  /// The alternatives view of the group this member belongs to.
  AlternativesRoute get alternatives => AlternativesRoute(albumPath, name,
      fromDuplicates: fromDuplicates, fromSimilar: fromSimilar);

  /// The album, in one step (issue #79) — or the overview it was reached
  /// from (issue #231).
  ///
  /// Looking at one shot of a scene and leaving it means leaving the group:
  /// the way out used to lead through the alternatives view and the
  /// representative's own viewer before the album appeared.
  @override
  VAlbumRoute? get up => fromDuplicates
      ? const DuplicatesRoute()
      : fromSimilar
          ? const SimilarRoute()
          : ListingOrAlbumRoute(albumPath);

  @override
  List<String> get segments => [
        if (fromDuplicates) duplicatesSegment,
        if (fromSimilar) similarSegment,
        ...albumPath,
        name,
        alternativesSegment,
        member,
      ];

  @override
  VAlbumRoute withAlbumPath(List<String> path) =>
      MemberRoute(path, name, member,
          fromDuplicates: fromDuplicates, fromSimilar: fromSimilar);

  @override
  bool operator ==(Object other) =>
      other is MemberRoute &&
      name == other.name &&
      member == other.member &&
      fromDuplicates == other.fromDuplicates &&
      fromSimilar == other.fromSimilar &&
      listEquals(albumPath, other.albumPath);

  @override
  int get hashCode => Object.hash(
      Object.hashAll(albumPath), name, member, fromDuplicates, fromSimilar);

  @override
  String toString() => "MemberRoute($path)";
}

/// The face editor of an album, see issue #126.
///
/// One more level on the album, addressed with a trailing slash: the faces the
/// server found in the album's photographs, grouped by the person they are —
/// or by the cluster the server believes them to be — named and corrected
/// here and written back as tags of the album.
class PersonsRoute extends VAlbumRoute {
  @override
  final List<String> albumPath;

  const PersonsRoute(this.albumPath);

  @override
  VAlbumRoute? get up => ListingOrAlbumRoute(albumPath);

  @override
  List<String> get segments => [...albumPath, personsSegment, ""];

  @override
  VAlbumRoute withAlbumPath(List<String> path) => PersonsRoute(path);

  @override
  bool operator ==(Object other) =>
      other is PersonsRoute && listEquals(albumPath, other.albumPath);

  @override
  int get hashCode => Object.hash("persons", Object.hashAll(albumPath));

  @override
  String toString() => "PersonsRoute($path)";
}

/// The trash of an album, see issue #152.
///
/// One more level on the album, addressed with a trailing slash: the
/// photographs of the album rated as trash (−2), to be restored one by one or
/// purged into the trash folder of the space all at once.
class TrashRoute extends VAlbumRoute {
  @override
  final List<String> albumPath;

  const TrashRoute(this.albumPath);

  @override
  VAlbumRoute? get up => ListingOrAlbumRoute(albumPath);

  @override
  List<String> get segments => [...albumPath, trashSegment, ""];

  @override
  VAlbumRoute withAlbumPath(List<String> path) => TrashRoute(path);

  @override
  bool operator ==(Object other) =>
      other is TrashRoute && listEquals(albumPath, other.albumPath);

  @override
  int get hashCode => Object.hash("trash", Object.hashAll(albumPath));

  @override
  String toString() => "TrashRoute($path)";
}

/// The overview of the photographs lying in more than one album, see issue
/// #220.
///
/// A level on the root listing, like the face editor and the trash are on an
/// album (issue #93): the listing stays mounted beneath it, and the way back
/// is the app bar's `leading` (issue #100). It changes nothing, so no leave
/// guard is registered for it.
class DuplicatesRoute extends VAlbumRoute {
  const DuplicatesRoute();

  /// It lives at the root of the space.
  @override
  List<String> get albumPath => const [];

  @override
  VAlbumRoute? get up => ListingOrAlbumRoute.root;

  @override
  List<String> get segments => const [duplicatesSegment, ""];

  /// The overview belongs to the space, not to a folder: re-spelling the path
  /// of a folder leaves it what it is.
  @override
  VAlbumRoute withAlbumPath(List<String> path) => this;

  @override
  bool operator ==(Object other) => other is DuplicatesRoute;

  @override
  int get hashCode => duplicatesSegment.hashCode;

  @override
  String toString() => "DuplicatesRoute($path)";
}

/// The overview of the shots of the same scenery in several albums, see
/// issue #257: beside [DuplicatesRoute], a level on the root listing like it,
/// read-only, with no leave guard. A photograph opened from it is an
/// [ImageRoute] with [ImageRoute.fromSimilar], addressed
/// `/.similar/<album>/<name>`, which pages through its album and returns here.
class SimilarRoute extends VAlbumRoute {
  const SimilarRoute();

  /// It lives at the root of the space.
  @override
  List<String> get albumPath => const [];

  @override
  VAlbumRoute? get up => ListingOrAlbumRoute.root;

  @override
  List<String> get segments => const [similarSegment, ""];

  /// The overview belongs to the space, not to a folder.
  @override
  VAlbumRoute withAlbumPath(List<String> path) => this;

  @override
  bool operator ==(Object other) => other is SimilarRoute;

  @override
  int get hashCode => similarSegment.hashCode;

  @override
  String toString() => "SimilarRoute($path)";
}

/// The status page of issue #305: what runs, waits or fails, on the server
/// and on this device. A level on the root listing like [DuplicatesRoute],
/// read-only, with no leave guard.
class StatusRoute extends VAlbumRoute {
  const StatusRoute();

  /// It lives at the root of the space.
  @override
  List<String> get albumPath => const [];

  @override
  VAlbumRoute? get up => ListingOrAlbumRoute.root;

  @override
  List<String> get segments => const [statusSegment, ""];

  /// The page belongs to the space, not to a folder.
  @override
  VAlbumRoute withAlbumPath(List<String> path) => this;

  @override
  bool operator ==(Object other) => other is StatusRoute;

  @override
  int get hashCode => statusSegment.hashCode;

  @override
  String toString() => "StatusRoute($path)";
}

/// The search view below a folder, see issue #227: the photographs of the
/// folder and everything below it that match the criteria chosen there.
///
/// A level on the folder's own listing or album, like the trash is on an
/// album: the folder stays mounted beneath it. A photograph opened from it is
/// an [ImageRoute] with [ImageRoute.fromSearch], addressed
/// `/<folder>/.search/<path below the folder>`, which pages through the
/// results and returns here.
///
/// The criteria chosen travel in the location as its [searchQueryParameter]
/// (issue #243), `/<folder>/.search/?q=<query>`: the stored query of a saved
/// search (`SearchQuery` as JSON), so that a reload or a bookmark shows the
/// same search. Without it the view shows what the router holds for the
/// folder — nothing after a reload. The router keeps the route it shows
/// without the [query] and writes the criteria it holds into the location,
/// see `VAlbumRouterDelegate.currentConfiguration`.
class SearchRoute extends VAlbumRoute {
  /// The folder searched below; empty for the whole space.
  @override
  final List<String> albumPath;

  /// The query of the location as it was written, `null` for none: the JSON
  /// of a `SearchQuery`, read by the search view — which says so where it
  /// cannot show what this says.
  final String? query;

  const SearchRoute(this.albumPath, {this.query});

  @override
  VAlbumRoute? get up => ListingOrAlbumRoute(albumPath);

  @override
  List<String> get segments => [...albumPath, searchSegment, ""];

  @override
  VAlbumRoute withAlbumPath(List<String> path) =>
      SearchRoute(path, query: query);

  @override
  bool operator ==(Object other) =>
      other is SearchRoute &&
      query == other.query &&
      listEquals(albumPath, other.albumPath);

  @override
  int get hashCode =>
      Object.hash(searchSegment, Object.hashAll(albumPath), query);

  @override
  String toString() => "SearchRoute($path)";
}

/// The photographs of one entry of the bell (issue #268), a level on their
/// album: only them, in the album's order; a photograph opened here is an
/// [ImageRoute] with [ImageRoute.news], which pages through them alone and
/// returns here, and the way up leads to the album itself, see `news.dart`.
class NewsRoute extends VAlbumRoute {
  /// The album the photographs arrived in.
  @override
  final List<String> albumPath;

  /// The key of the entry, see `NewsEntry.key`.
  final String key;

  const NewsRoute(this.albumPath, this.key);

  @override
  String? get newsKey => key;

  @override
  VAlbumRoute? get up => ListingOrAlbumRoute(albumPath);

  @override
  List<String> get segments => [...albumPath, newsSegment, key, ""];

  @override
  VAlbumRoute withAlbumPath(List<String> path) => NewsRoute(path, key);

  @override
  bool operator ==(Object other) =>
      other is NewsRoute &&
      key == other.key &&
      listEquals(albumPath, other.albumPath);

  @override
  int get hashCode => Object.hash(newsSegment, Object.hashAll(albumPath), key);

  @override
  String toString() => "NewsRoute($path)";
}

/// The route the given location denotes.
///
/// [basePath] is the app base the location is relative to (see the library
/// documentation); a location outside that base is read as if it were the
/// root; the empty location is the root listing.
VAlbumRoute parseRoute(Uri uri, {String basePath = "/"}) {
  var segments = [...uri.pathSegments];

  // Strip the app base.
  for (var base in _baseSegments(basePath)) {
    if (segments.isNotEmpty && segments.first == base) {
      segments.removeAt(0);
    } else {
      break;
    }
  }

  // `/a/b/` yields a trailing empty segment, `/a/b` does not. Empty segments
  // in the middle (a `//` in the location) carry no meaning.
  var folder = segments.isNotEmpty && segments.last.isEmpty;
  segments.removeWhere((segment) => segment.isEmpty);

  // `/.duplicates/<album>/<image>[/alternatives/[<member>]]`: a view of an
  // image reached from the overview of the photographs in several albums,
  // see issues #228 and #231. No folder of a library carries a leading dot,
  // so this shadows no image.
  // The same below `/.similar/`, the overview of the shots of the same
  // scenery (issue #257).
  if (segments.length >= 2 &&
      (segments.first == duplicatesSegment ||
          segments.first == similarSegment)) {
    var duplicates = segments.first == duplicatesSegment;
    var similar = !duplicates;
    var rest = segments.sublist(1);
    if (folder) {
      if (rest.length >= 2 && rest.last == alternativesSegment) {
        return AlternativesRoute(
          rest.sublist(0, rest.length - 2),
          rest[rest.length - 2],
          fromDuplicates: duplicates,
          fromSimilar: similar,
        );
      }
    } else if (rest.length >= 3 &&
        rest[rest.length - 2] == alternativesSegment) {
      return MemberRoute(
        rest.sublist(0, rest.length - 3),
        rest[rest.length - 3],
        rest.last,
        fromDuplicates: duplicates,
        fromSimilar: similar,
      );
    } else {
      return ImageRoute(
        rest.sublist(0, rest.length - 1),
        rest.last,
        fromDuplicates: duplicates,
        fromSimilar: similar,
      );
    }
  }

  // `/<folder>/.search/<path below the folder>`: a photograph opened from the
  // search view of issue #227. The path below the folder is one segment of
  // the location (its slashes encoded), so it is the last one.
  if (!folder &&
      segments.length >= 2 &&
      segments[segments.length - 2] == searchSegment) {
    return ImageRoute(
      segments.sublist(0, segments.length - 2),
      segments.last,
      fromSearch: true,
    );
  }

  // `/<album>/.news/<key>/<name>`: a photograph of an entry of the bell, see
  // issue #268.
  if (!folder &&
      segments.length >= 3 &&
      segments[segments.length - 3] == newsSegment) {
    return ImageRoute(
      segments.sublist(0, segments.length - 3),
      segments.last,
      news: segments[segments.length - 2],
    );
  }

  if (folder) {
    // `/<folder>/.search/<path below it>/`: a listing or album opened from the
    // albums the search of the folder found, see issue #332.
    var search = segments.lastIndexOf(searchSegment);
    if (search >= 0 && search < segments.length - 1) {
      var scope = segments.sublist(0, search);
      return ListingOrAlbumRoute(
        [...scope, ...segments.sublist(search + 1)],
        searchedFrom: scope,
      );
    }
    // `/<album>/.news/<key>/`, an entry of the bell of issue #268.
    if (segments.length >= 2 && segments[segments.length - 2] == newsSegment) {
      return NewsRoute(
        segments.sublist(0, segments.length - 2),
        segments.last,
      );
    }
    // `/<folder>/.search/`, the search view of issue #227.
    if (segments.isNotEmpty && segments.last == searchSegment) {
      return SearchRoute(
        segments.sublist(0, segments.length - 1),
        query: uri.queryParameters[searchQueryParameter],
      );
    }
    // `/.duplicates/`, at the root only.
    if (segments.length == 1 && segments.single == duplicatesSegment) {
      return const DuplicatesRoute();
    }
    // `/.similar/`, at the root only (issue #257).
    if (segments.length == 1 && segments.single == similarSegment) {
      return const SimilarRoute();
    }
    // `/.status/`, at the root only (issue #305).
    if (segments.length == 1 && segments.single == statusSegment) {
      return const StatusRoute();
    }
    // `.../<album>/persons/`
    if (segments.isNotEmpty && segments.last == personsSegment) {
      return PersonsRoute(segments.sublist(0, segments.length - 1));
    }
    // `.../<album>/trash/`
    if (segments.isNotEmpty && segments.last == trashSegment) {
      return TrashRoute(segments.sublist(0, segments.length - 1));
    }
    // `.../<image>/alternatives/`
    if (segments.length >= 2 && segments.last == alternativesSegment) {
      var name = segments[segments.length - 2];
      return AlternativesRoute(segments.sublist(0, segments.length - 2), name);
    }
    return ListingOrAlbumRoute(segments);
  }

  if (segments.isEmpty) {
    return ListingOrAlbumRoute.root;
  }

  // `.../<image>/alternatives/<member>`
  if (segments.length >= 3 &&
      segments[segments.length - 2] == alternativesSegment) {
    return MemberRoute(
      segments.sublist(0, segments.length - 3),
      segments[segments.length - 3],
      segments.last,
    );
  }

  return ImageRoute(
    segments.sublist(0, segments.length - 1),
    segments.last,
  );
}

/// The location the given route is shown at, below [basePath].
///
/// The criteria of a [SearchRoute] are its query, see [SearchRoute.query].
Uri routeToUri(VAlbumRoute route, {String basePath = "/"}) {
  var segments = [..._baseSegments(basePath), ...route.segments];
  var uri = Uri.parse("/${Uri(pathSegments: segments).path}");
  var query = route is SearchRoute ? route.query : null;
  return query == null
      ? uri
      : uri.replace(queryParameters: {searchQueryParameter: query});
}

/// The non-empty segments of the app base, e.g. `[valbum]` for `/valbum/`.
List<String> _baseSegments(String basePath) =>
    basePath.split("/").where((segment) => segment.isNotEmpty).toList();

/// The app base of a web app loaded at [location] showing [routeName].
///
/// With the path URL strategy the document location no longer *is* the app
/// base: opening `/valbum/2005-08-24%20Blumen/IMG_0417.JPG` still loads the
/// app from `/valbum/`, but the directory part of the location is
/// `/valbum/2005-08-24%20Blumen/`. Deriving the data URL from the location
/// alone (as `deriveDataUrl` does by default) would therefore ask the wrong
/// server path.
///
/// The engine hands the app the location with the `<base href>` already
/// stripped ([routeName], normally
/// `PlatformDispatcher.defaultRouteName`), so the base is what remains of the
/// location when that route is cut off its end. Where the two do not fit
/// together (an unusual location, a route naming another folder), the
/// directory of the location is used, which is right for the app's start page.
///
/// The two are compared **decoded and segment by segment**: the browser hands
/// over the location percent-encoded (`/valbum/Haui's%20inbox/`) while the
/// engine hands over the route name decoded (`/Haui's inbox/`), and an
/// apostrophe may be encoded on one side and not on the other. A comparison of
/// the raw strings therefore fails exactly where the folder name is not plain
/// ASCII — and the app then asks a data URL that does not exist, see issue
/// #35. The result is the decoded base (`/valbum/`), which is what
/// [parseRoute] and `deriveDataUrl` want.
String appBasePath(String location, String routeName) {
  var locationSegments = _decodedSegments(location);
  var routeSegments = _decodedSegments(routeName);

  if (routeSegments.isNotEmpty && _endsWith(locationSegments, routeSegments)) {
    return _folderPath(
      locationSegments.sublist(
        0,
        locationSegments.length - routeSegments.length,
      ),
    );
  }

  // The directory of the location: its last segment is the file name (or the
  // empty segment of a trailing slash).
  return _folderPath(
    locationSegments.isEmpty
        ? locationSegments
        : locationSegments.sublist(0, locationSegments.length - 1),
  );
}

/// The decoded path segments of a location or a route name.
///
/// A trailing slash yields a trailing empty segment, as [Uri] does; a query or
/// fragment is dropped. A value [Uri] cannot read at all yields the segments
/// of its raw string, so that nothing throws on an exotic location.
List<String> _decodedSegments(String value) {
  var uri = Uri.tryParse(value);
  if (uri != null) {
    return uri.pathSegments;
  }
  var path = value.split("#").first.split("?").first;
  var segments = path.split("/");
  if (segments.isNotEmpty && segments.first.isEmpty) {
    segments.removeAt(0);
  }
  return segments;
}

/// Whether [segments] ends with [tail].
bool _endsWith(List<String> segments, List<String> tail) {
  if (tail.length > segments.length) {
    return false;
  }
  var offset = segments.length - tail.length;
  for (var index = 0; index < tail.length; index++) {
    if (segments[offset + index] != tail[index]) {
      return false;
    }
  }
  return true;
}

/// The path of the folder made of the given decoded segments, e.g.
/// `/valbum/` for `[valbum]` and `/` for the empty list.
String _folderPath(List<String> segments) {
  var named = segments.where((segment) => segment.isNotEmpty);
  return named.isEmpty ? "/" : "/${named.join("/")}/";
}
