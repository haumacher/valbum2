/// The face editor of an album, the app half of issue #126.
///
/// The server finds faces (issue #124) and stores what somebody decided about
/// them (issue #125); this screen is where that deciding happens. Every face
/// of the album stands in a group — the person it is, the cluster the server
/// believes it to be, or "Not a face" — and the groups are named, corrected
/// and merged here.
///
/// ## A level of its own
///
/// It is a page level of issue #93 (`<album>/persons`, see [PersonsRoute]),
/// not a dialog: the album stays mounted beneath it with its scroll offset
/// and its thumbnails, the way back is the app bar's `leading` (issue #100),
/// and the browser's back button leads out of it through the very guard the
/// album's edit mode passes (issue #99).
///
/// ## Two kinds of change, two ways of writing them
///
/// A **person** is space-level: creating, renaming and merging one changes
/// the register of the space and no album at all, so it is posted at once —
/// there is nothing about it that a Cancel of this screen could take back.
///
/// An **assignment** — this face is Anna, this face is not Anna, this is no
/// face — belongs to the album, and is buffered exactly as the album's edit
/// mode buffers a reordering: [PersonsContentState.placement] holds where
/// every face stands *now*, [PersonsContentState.stored] where the server put
/// it, and Save posts the difference as one `tag-faces`. A face that did not
/// change is not in the request.
///
/// ## What the difference says
///
/// The wire knows four states and the editor maps its groups onto them:
///
///  * a face standing in a **person** group is `CONFIRMED` for that person —
///    whether it was dragged there, whether its cluster was named, or whether
///    a suggestion of issue #127 was confirmed;
///  * a face dragged **out** of a person's group is `REJECTED` *for the person
///    it stood under*, which is what keeps the suggestion from coming back;
///  * a face in "Not a face" is `NOT_A_FACE`;
///  * a face moved between two unknown groups says nothing the server stores:
///    a cluster is the server's own guess and there is no decision to write.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'action_guard.dart';
import 'album_edit.dart' show PlaneTransform;
import 'album_view.dart' show LeaveEdit, dragFeedbackScale, dragHandleSize;
import 'app.dart';
import 'caller.dart';
import 'client.dart';
import 'dialog_style.dart';
import 'drag_scroll.dart';
import 'filter_list.dart';
import 'foreground_timer.dart';
import 'form_dialog.dart';
import 'key_guard.dart';
import 'l10n/app_localizations.dart';
import 'loadable.dart';
import 'not_ready.dart';
import 'offline.dart';
import 'oriented_thumbnail.dart';
import 'person_names.dart';
import 'resource.dart';
import 'rights.dart';
import 'selectable.dart';
import 'share_session.dart';
import 'thumbnails.dart';
import 'page_insets.dart';
import 'page_app_bar.dart';

/// How often the editor asks again while the server is still detecting.
///
/// Injectable so that a test does not wait ten seconds, see
/// [PersonsContent.pendingInterval].
const Duration personsPendingInterval = Duration(seconds: 10);

/// The side of a face tile, in logical pixels.
const double faceTileSize = 96;

/// The prefix of the group of the faces confirmed as one person.
const String personGroupPrefix = "person:";

/// The prefix of the group of the faces *suggested* to be one person.
///
/// A group of its own although it is drawn under the person: a suggestion is
/// not a confirmation, and confirming it has to be a change the buffer can
/// see, see [PersonsContentState.delta].
const String suggestedGroupPrefix = "suggest:";

/// The prefix of the group of one cluster of the server's own guess.
const String clusterGroupPrefix = "cluster:";

/// The prefix of a group this editor made, see "New group".
const String newGroupPrefix = "new:";

/// The group of everything somebody said is no face at all.
const String notAFaceGroup = "notAFace";

/// The browser's own context menu, which must not open over a tile that has
/// a menu of its own (issues #144, #290).
///
/// On the web a secondary click shows the browser's menu unless the app takes
/// it away, and it would cover the tile's own menu. [BrowserMenuClaim] says
/// which state is wanted; this brings the browser there.
///
/// Switching is asynchronous and Flutter's `BrowserContextMenu.enabled` flips
/// only once a call has completed (issue #331, `faq/browser-context-menu.md`).
/// So the state applied is kept here, set after each awaited call, and one
/// loop alone talks to the browser: while the applied state differs from the
/// wanted one it awaits the matching call and looks again — at most one call
/// is on its way, and the last wish always wins. Off the web there is no
/// channel and nothing happens.
class BrowserMenu {
  final BrowserMenuChannel? _channel;

  /// The given [channel], or the browser's own on the web.
  BrowserMenu({BrowserMenuChannel? channel})
      : _channel = channel ?? (kIsWeb ? BrowserMenuChannel.web : null);

  bool _wanted = false;
  bool _applied = false;
  bool _running = false;

  /// Whether the browser's menu is away, as far as completed calls say.
  bool get disabled => _applied;

  /// Brings the browser's menu into the given state, after whatever call is
  /// on its way now.
  void want({required bool disabled}) {
    _wanted = disabled;
    var channel = _channel;
    if (channel != null && !_running) {
      _apply(channel);
    }
  }

  Future<void> _apply(BrowserMenuChannel channel) async {
    _running = true;
    try {
      while (_applied != _wanted) {
        var target = _wanted;
        try {
          await (target ? channel.disable() : channel.enable());
        } catch (_) {
          // The state the browser is in is unknown: the next wish tries again
          // rather than this loop forever.
          break;
        }
        _applied = target;
      }
    } finally {
      _running = false;
    }
  }
}

/// The two calls that switch the browser's context menu: the browser's own
/// on the web, one a test answers by hand under the test binding, where
/// `kIsWeb` is false.
class BrowserMenuChannel {
  final Future<void> Function() disable;
  final Future<void> Function() enable;

  const BrowserMenuChannel({required this.disable, required this.enable});

  /// The browser's own.
  static const BrowserMenuChannel web = BrowserMenuChannel(
      disable: BrowserContextMenu.disableContextMenu,
      enable: BrowserContextMenu.enableContextMenu);
}

/// The browser's context menu as this app reaches it (issue #144).
///
/// A seam: a test replaces it with one on a [BrowserMenuChannel] of its own.
BrowserMenu browserMenu = BrowserMenu();

/// One claim on the browser's context menu (issues #144, #290): every page
/// whose tiles have a menu of their own holds one while it needs the
/// browser's menu away — the album, the inbox, the persons editor, a listing.
///
/// The claims are counted: the menu is taken away when the first is taken
/// and given back when the last is given back, and nothing else calls
/// [browserMenu]. So a page that leaves never gives the menu back while the
/// page it went to — built before the old one is disposed — still needs it.
/// Taking a claim already held, or giving back one not held, is nothing.
class BrowserMenuClaim {
  /// How many claims are held, app-wide.
  static int _held = 0;

  /// How many claims are held, app-wide; for tests.
  static int get held => _held;

  bool _holds = false;

  /// Whether this claim is held.
  bool get holds => _holds;

  /// Takes this claim; the first one held takes the menu away.
  void acquire() {
    if (_holds) {
      return;
    }
    _holds = true;
    _held++;
    browserMenu.want(disabled: _held > 0);
  }

  /// Gives this claim back; the last one held gives the menu back.
  void release() {
    if (!_holds) {
      return;
    }
    _holds = false;
    _held--;
    browserMenu.want(disabled: _held > 0);
  }

  /// Holds the claim exactly while [wanted]: for a page whose need is a
  /// derived state, asked on every build.
  void hold(bool wanted) => wanted ? acquire() : release();
}

/// Holds a [BrowserMenuClaim] while [hold] is true and it is mounted: the
/// claim of a page without a state of its own, a listing's tiles (#290).
class BrowserMenuHold extends StatefulWidget {
  final bool hold;
  final Widget child;

  const BrowserMenuHold({super.key, this.hold = true, required this.child});

  @override
  State<BrowserMenuHold> createState() => _BrowserMenuHoldState();
}

class _BrowserMenuHoldState extends State<BrowserMenuHold> {
  final BrowserMenuClaim _claim = BrowserMenuClaim();

  @override
  void initState() {
    super.initState();
    _claim.hold(widget.hold);
  }

  @override
  void didUpdateWidget(BrowserMenuHold oldWidget) {
    super.didUpdateWidget(oldWidget);
    _claim.hold(widget.hold);
  }

  @override
  void dispose() {
    _claim.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The prefix of the placement of a face whose decision was taken back.
///
/// "Forget" is issue #138: a stored decision — confirmed, rejected, no face at
/// all — can be removed again, and the face is then the plain detection it was
/// before anybody said anything about it. On the screen it simply falls back
/// into the group it would stand in without that decision, and *that* group
/// stands behind this prefix, so the buffer can tell "taken back" from "put
/// here" — a rejected face falls back into the very cluster group it already
/// stands in, and without the mark the difference would be invisible.
const String forgottenGroupPrefix = "forget:";

/// The group the given placement is shown in, [forgottenGroupPrefix] stripped.
String shownGroupOf(String placement) =>
    placement.startsWith(forgottenGroupPrefix)
        ? placement.substring(forgottenGroupPrefix.length)
        : placement;

/// One face of the album: the photograph it was found in, and what the server
/// says about it.
///
/// [FaceInfo.index] is the position in the answer the album was read from and
/// is stable for that answer alone — which is the lifetime of this object.
class AlbumFace {
  /// The photograph the face is in.
  final ImagePart image;

  /// What the server answered about it.
  final FaceInfo face;

  const AlbumFace(this.image, this.face);

  /// What identifies this face while the editor is open.
  String get key => "${image.name}#${face.index}";

  /// Whether somebody decided about this face, which is what "Forget" undoes.
  ///
  /// The state the *server* answered: a suggestion of issue #127 carries a
  /// person and no decision, so it is `UNDECIDED` and there is nothing here to
  /// take back. Only a stored tag — confirmed, rejected, no face at all — is.
  bool get decided => face.state != FaceState.undecided;

  /// Where this face stands when nothing is decided about it (issue #138).
  ///
  /// Its own cluster, or the plain "Who is this?" of a face the server never
  /// clustered — which is what the answer itself would put it in.
  String get undecidedGroup => "$clusterGroupPrefix${face.cluster}";

  /// Where this face stands when its decision is taken back, see
  /// [forgottenGroupPrefix].
  String get forgottenGroup => "$forgottenGroupPrefix$undecidedGroup";
}

/// What a drag of the face editor carries.
///
/// The [DraggedParts] of issue #94 for faces: a drag that picks up a face of
/// the current selection carries the whole selection, any other face carries
/// itself alone.
class DraggedFaces {
  /// The carried faces.
  final List<AlbumFace> faces;

  /// The face whose tile was picked up, one of [faces].
  final AlbumFace primary;

  const DraggedFaces(this.faces, this.primary);

  /// Whether the given face is one of the carried ones.
  bool contains(AlbumFace face) => faces.any((one) => one.key == face.key);

  /// Whether more than one face is carried.
  bool get isBlock => faces.length > 1;
}

/// One group of the editor: a heading and the faces standing under it.
class FaceGroup {
  /// What the group is, see [personGroupPrefix] and its siblings.
  final String key;

  /// The faces standing in it.
  final List<AlbumFace> faces;

  const FaceGroup(this.key, this.faces);

  /// Whether this is a person's own group.
  bool get named => key.startsWith(personGroupPrefix);

  /// Whether this is a group of faces only *suggested* to be somebody.
  bool get suggested => key.startsWith(suggestedGroupPrefix);

  /// The person this group is about, empty for an unknown one.
  String get person => named
      ? key.substring(personGroupPrefix.length)
      : suggested
          ? key.substring(suggestedGroupPrefix.length)
          : "";
}

/// Whether the given group takes a face that is dropped onto it.
///
/// Every group but a suggestion: a suggestion is the server's belief, and
/// nothing is dropped *into* a belief — it is confirmed or it is left.
bool takesDrops(String group) => !group.startsWith(suggestedGroupPrefix);

/// What a click left behind: the faces selected, and where the next range
/// starts from.
class FaceSelection {
  /// The selected faces, by [AlbumFace.key].
  final Set<String> keys;

  /// The face a following shift-click measures its range from, `null` where
  /// there is none.
  final String? anchor;

  const FaceSelection(this.keys, this.anchor);
}

/// What a click on a face does to the selection (issue #139).
///
/// The selection semantics every file manager has, written as a function of
/// what is on the screen so that it can be checked without a screen: [order]
/// is the display order of the page — every face as it is drawn, groups in
/// their order, so a range may span a group boundary — [clicked] the face the
/// click landed on, [anchor] the face of the last plain or toggling click.
///
///  * plain: the clicked face alone, whatever stood selected before;
///  * [toggle] (ctrl, and meta on a Mac): the clicked face joins or leaves
///    the selection, the rest untouched, and it becomes the new anchor;
///  * [range] (shift): everything from the anchor to the clicked face takes
///    **the anchor's own state** — selected from a selected anchor, and
///    deselected from one that was just toggled off — and the anchor stays
///    where it is, so the range can be redrawn from it.
///
/// A range without an anchor, or whose anchor is gone (the album was read
/// anew), is a plain click: there is nothing to measure from.
FaceSelection faceSelectionAfterClick({
  required List<String> order,
  required String clicked,
  required Set<String> selection,
  String? anchor,
  bool toggle = false,
  bool range = false,
}) {
  var from = anchor == null ? -1 : order.indexOf(anchor);
  var to = order.indexOf(clicked);
  if (range && from >= 0 && to >= 0) {
    var select = selection.contains(anchor);
    var result = Set<String>.from(selection);
    for (var i = min(from, to); i <= max(from, to); i++) {
      if (select) {
        result.add(order[i]);
      } else {
        result.remove(order[i]);
      }
    }
    return FaceSelection(result, anchor);
  }
  if (toggle) {
    var result = Set<String>.from(selection);
    if (!result.remove(clicked)) {
      result.add(clicked);
    }
    return FaceSelection(result, clicked);
  }
  return FaceSelection({clicked}, clicked);
}

/// Whether a click of the given pointer kind carries modifiers at all.
///
/// A phone has no ctrl and no shift, and a tap there keeps toggling as it did
/// before issue #139; a mouse and a trackpad get the regular semantics.
bool pointerSelects(PointerDeviceKind kind) =>
    kind == PointerDeviceKind.mouse || kind == PointerDeviceKind.trackpad;

/// The face editor of one album.
class PersonsContent extends StatefulWidget {
  /// The page this screen stands in, see [VAlbumState].
  final VAlbumState albumState;

  /// The album as the server answered it, with its faces.
  final AlbumInfo album;

  /// The URL of the album's folder, which an image URL is built from.
  final String baseUrl;

  /// How often the editor asks again while the detection is pending.
  final Duration pendingInterval;

  const PersonsContent(
    this.albumState,
    this.album,
    this.baseUrl, {
    super.key,
    this.pendingInterval = personsPendingInterval,
  });

  @override
  State<StatefulWidget> createState() => PersonsContentState();
}

class PersonsContentState extends State<PersonsContent>
    with TickerProviderStateMixin {
  /// This editor's claim on the browser's context menu, see
  /// [BrowserMenuClaim].
  final BrowserMenuClaim _browserMenu = BrowserMenuClaim();

  /// Where every face stands now, by [AlbumFace.key].
  final Map<String, String> placement = {};

  /// Where the server put every face, by [AlbumFace.key].
  final Map<String, String> stored = {};

  /// The people of the space by their id, loaded once per screen.
  final Map<String, Person> people = {};

  /// The register as the choosers wait for it (issue #291): [people] is what
  /// arrived, kept up to date with what this screen changes on the server.
  ///
  /// A failure is kept as one and asked again by the next chooser opened,
  /// which says it with a Retry; the groups stand meanwhile, and a person is
  /// named by their id until the register can be read.
  late final Loadable<List<Person>> _register =
      Loadable(() async => (await client.people()).people)
        ..addListener(_registerChanged);

  /// The faces selected, by [AlbumFace.key].
  final Set<String> selection = {};

  /// The faces a drag in progress carries, by [AlbumFace.key].
  final Set<String> carried = {};

  /// The face a shift-click measures its range from (issue #139), `null`
  /// before the first click and after the album was read anew.
  String? anchor;

  /// The face the last click landed on and when, so that the next one can be
  /// recognised as the second half of a double click, see [handleTap].
  String? _lastClickKey;
  DateTime _lastClickAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// The scroll view of the page, which the edge scrolling drives.
  final ScrollController _scroll = ScrollController();

  /// Scrolls the page while a carried face rests near the top or the bottom
  /// edge of the view, see [DragEdgeScroller] (issue #42, brought here by
  /// issue #139: a group heading below the fold used to be a dead end).
  late final DragEdgeScroller _dragScroller;

  /// The pointer of the gesture that is currently down on the page, and where
  /// it was seen last, see [_trackPointer].
  int? _pointerId;
  PointerDeviceKind _pointerKind = PointerDeviceKind.touch;
  Offset? _pointerPosition;

  /// How many groups this editor made, so the next one gets a fresh key.
  int _newGroups = 0;

  /// Whether "Not a face" is folded away, which it is until it is opened.
  bool _notAFaceOpen = false;

  /// Whether a Save is on its way to the server.
  bool _saving = false;

  /// The link session this screen stands in, `null` outside one.
  ShareSession? share;

  /// Asks the server again while it is still detecting, see [pending]; never
  /// while the app is in the background (issue #317).
  late final ForegroundTimer _poll = ForegroundTimer(_pollTick);

  /// This screen's answer to the router's question whether it may be left.
  late final Future<bool> Function() _leaveGuard = confirmLeave;

  AppLocalizations get _l10n => AppLocalizations.of(context)!;

  VAlbumClient get client => widget.albumState.client;

  List<String> get path => widget.albumState.path;

  @override
  void initState() {
    super.initState();
    // A right click belongs to the tile here, not to the browser (issue
    // #144); the claim is given back in [dispose].
    _browserMenu.acquire();
    _dragScroller = DragEdgeScroller(this, onScrolled: _followScrolledContent);
    _read(widget.album);
    widget.albumState.navigator.delegate
        .registerPersonsGuard(path, _leaveGuard);
    _loadPeople();
    _schedulePoll();
    if (!pending) {
      _fetchCandidates();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    share = ShareSession.of(context);
  }

  @override
  void didUpdateWidget(PersonsContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.album, widget.album)) {
      _read(widget.album);
      _schedulePoll();
      // A new answer of the album — a Save, the detection finishing — brings
      // faces whose guesses are asked for again; not while the detection still
      // runs and the album is asked again every few seconds.
      if (!pending) {
        _fetchCandidates();
      }
    }
  }

  /// The persons each face of the album looks most like (issue #340), by
  /// [AlbumFace.key], as the server answered them when they were asked for
  /// apart: a plain answer of the album carries none (issue #341). Empty
  /// while they are on their way; the suggestions alone stand meanwhile.
  Map<String, List<FaceCandidate>> _candidates = const {};

  /// The key of every face of the album shown, by identity, see [_candidates].
  final Map<FaceInfo, String> _faceKeys = Map.identity();

  /// Asks the server once for the candidates of the album's faces, see
  /// [_candidates]; offline, inside a link and with an older server nothing
  /// comes, and the suggestions stand alone.
  void _fetchCandidates() {
    var asked = widget.album;
    client.albumCandidates(path).then(
      (answer) {
        if (!mounted || !identical(asked, widget.album) || answer == null) {
          return;
        }
        setState(() {
          _candidates = {
            for (var face in facesOf(answer)) face.key: face.face.candidates,
          };
        });
      },
      onError: (Object _) {},
    );
  }

  /// The candidates of the given face of the album shown, see [_candidates];
  /// `null` where none were answered.
  List<FaceCandidate>? candidatesOf(FaceInfo face) {
    var key = _faceKeys[face];
    return key == null ? null : _candidates[key];
  }

  @override
  void dispose() {
    _browserMenu.release();
    _poll.dispose();
    widget.albumState.navigator.delegate
        .unregisterPersonsGuard(path, _leaveGuard);
    _dragScroller.dispose();
    _scroll.dispose();
    // Not disposed: an answer on its way would still arrive at it.
    _register.removeListener(_registerChanged);
    super.dispose();
  }

  /// Reads the album's faces, keeping what was changed about a face that is
  /// still there.
  ///
  /// A re-fetch — the detection finishing, a Save answering — brings faces
  /// that were not there before and may drop ones that were. What somebody
  /// decided about a face that is still in the answer stays in the buffer;
  /// everything else goes, because there is nothing left to say it about.
  void _read(AlbumInfo album) {
    // Only what is still unsaved is kept: a face whose place the server
    // already has takes the new answer, so a suggestion that names just
    // given make possible shows up at once (and a stale guess goes).
    var kept = {
      for (var entry in placement.entries)
        if (stored[entry.key] != entry.value) entry.key: entry.value,
    };
    stored.clear();
    placement.clear();
    selection.clear();
    anchor = null;
    _faceKeys.clear();
    for (var face in facesOf(album)) {
      _faceKeys[face.face] = face.key;
      var where = storedGroupOf(face.face);
      stored[face.key] = where;
      placement[face.key] = kept[face.key] ?? where;
    }
  }

  /// Every face of the album, the photographs in their own order.
  ///
  /// Every one of them has a crop since issue #155: a stored tag no detection
  /// matched is cut from the original by its own box, exactly as a detection
  /// is, so a tile no longer has to guess which of the two a face is.
  static List<AlbumFace> facesOf(AlbumInfo album) => [
        for (var image in imagesOf(album))
          for (var face in image.faces) AlbumFace(image, face),
      ];

  /// Every photograph of the album, the members of a group included.
  static List<ImagePart> imagesOf(AlbumInfo album) {
    var result = <ImagePart>[];
    for (var part in album.parts) {
      if (part is ImagePart) {
        result.add(part);
      } else if (part is ImageGroup) {
        result.addAll(part.images);
      }
    }
    return result;
  }

  /// Whether the album carries a face at all, see the album's menu entry.
  static bool hasFaces(AlbumInfo album) =>
      imagesOf(album).any((image) => image.faces.isNotEmpty);

  /// The group the server's answer puts the given face in.
  static String storedGroupOf(FaceInfo face) {
    if (face.state == FaceState.notAFace) {
      return notAFaceGroup;
    }
    if (face.person.isNotEmpty) {
      if (face.state == FaceState.confirmed) {
        return "$personGroupPrefix${face.person}";
      }
      if (face.state == FaceState.undecided) {
        // A suggestion of issue #127: somebody's name on a face nobody has
        // confirmed, shown under that person with a question mark.
        return "$suggestedGroupPrefix${face.person}";
      }
      // Rejected: the person stands in the answer so that the suggestion
      // stays away, but the face itself is unknown again.
    }
    return "$clusterGroupPrefix${face.cluster}";
  }

  /// Loads the people of the space once, so the groups can be named.
  void _loadPeople() => _register.load().ignore();

  /// Shows the register as it arrived.
  void _registerChanged() {
    var arrived = _register.value;
    if (!mounted || arrived == null) {
      return;
    }
    setState(() {
      // Replaced and not merged: a link is answered from both ends and can be
      // taken away elsewhere, so what is shown is the register as it *is*.
      people.clear();
      for (var person in arrived) {
        people[person.id] = person;
      }
    });
  }

  /// Gives the choosers what this screen changed in [people], once the
  /// register arrived; before, the register the server answers has it.
  void _syncRegister() {
    if (_register.hasValue) {
      _register.replace(people.values.toList());
    }
  }

  /// Whether the server is still looking for faces in this album.
  bool get pending => widget.album.facesPending;

  /// Asks the server again while it is still detecting, see [pending].
  ///
  /// Never while something is unsaved: a re-fetch rebuilds the groups, and
  /// doing that under somebody's hands while they are sorting faces is worse
  /// than waiting for them to finish.
  void _schedulePoll() {
    if (pending) {
      _poll.start(widget.pendingInterval);
    } else {
      _poll.stop();
    }
  }

  void _pollTick() {
    if (!mounted || dirty || _saving) {
      return;
    }
    widget.albumState.navigator.delegate.forget(path);
    widget.albumState.reload();
  }

  /// What this caller may do with the album, as the server answered it.
  Rights get rights => rightsOf(context, widget.album);

  /// The name the caller is signed in under, empty for an anonymous one.
  String get callerName => CallerInfo.maybeOf(context)?.userName ?? "";

  /// Whether this caller administers the space, who links anybody to anybody.
  bool get isAdmin => CallerInfo.permissionOf(context).role == roleAdmin;

  /// Whether some person of the register already is the caller (issue #128).
  ///
  /// One member is at most one person, so "This is me" is offered only while
  /// nobody carries that name — the server would refuse the second link with
  /// a 409, and an entry that is always refused is no entry.
  bool get callerLinked =>
      callerName.isNotEmpty &&
      people.values.any((person) => person.user == callerName);

  /// Whether this caller may name and correct faces.
  ///
  /// Never inside a share link — a link is not an account, and the server
  /// answers it no face at all, see issue #124 — which [rightsOf] says.
  bool get mayEdit => rights.mayEdit;

  /// Whether anything was changed that is not on the server yet.
  ///
  /// Exactly what Save would write, see [delta] — not whether the buffer
  /// differs from what was read (issue #151): a deferred group and the mark of
  /// a taken-back decision live in the buffer alone, the server stores neither,
  /// so after a Save they still differ from the stored state and the guard
  /// used to ask about changes that had nothing left to save.
  bool get dirty => delta().isNotEmpty;

  // -------------------------------------------------------------------------
  // The groups.
  // -------------------------------------------------------------------------

  /// The group the given face stands in on the screen.
  ///
  /// The placement of the buffer, the mark of a taken-back decision stripped
  /// off it (issue #138): "forgotten" is a statement about what will be
  /// *written*, and on the screen such a face is simply back among the
  /// undecided ones.
  String groupShown(AlbumFace face) =>
      shownGroupOf(placement[face.key] ?? stored[face.key] ?? "");

  /// The groups as they are shown: the people, the suggestions under them, the
  /// unknown groups, and "Not a face" last.
  List<FaceGroup> get groups {
    var faces = facesOf(widget.album);
    var byGroup = <String, List<AlbumFace>>{};
    for (var face in faces) {
      byGroup.putIfAbsent(groupShown(face), () => []).add(face);
    }
    // An empty group this editor made stays on the screen: it was made to be
    // filled, and it is filled by the very drop that made it.
    var heldOpen = <String>{};
    for (var n = 1; n <= _newGroups; n++) {
      heldOpen.add("$newGroupPrefix$n");
    }
    // And so does a person the buffer emptied: everything of theirs may have
    // been dragged away or forgotten (issue #138), and putting one face back
    // needs the heading to still be there to put it onto.
    for (var face in faces) {
      var was = stored[face.key] ?? "";
      if (was.startsWith(personGroupPrefix)) {
        heldOpen.add(was);
      }
    }
    for (var key in heldOpen) {
      byGroup.putIfAbsent(key, () => []);
    }

    var result = <FaceGroup>[];
    var seen = <String>{};

    void take(String key) {
      if (!seen.add(key)) {
        return;
      }
      result.add(FaceGroup(key, byGroup[key] ?? const []));
    }

    // The people, each followed by what is only suggested to be them; the
    // ones the buffer emptied stand where they stood.
    for (var face in faces) {
      for (var group in [groupShown(face), stored[face.key] ?? ""]) {
        if (group.startsWith(personGroupPrefix)) {
          take(group);
          take(
            "$suggestedGroupPrefix${group.substring(personGroupPrefix.length)}",
          );
        }
      }
    }
    for (var face in faces) {
      var group = groupShown(face);
      if (group.startsWith(suggestedGroupPrefix)) {
        take(
            "$personGroupPrefix${group.substring(suggestedGroupPrefix.length)}");
        take(group);
      }
    }
    // The unknown ones, the server's clusters first.
    var clusters = byGroup.keys
        .where((key) => key.startsWith(clusterGroupPrefix))
        .toList()
      ..sort();
    clusters.forEach(take);
    for (var n = 1; n <= _newGroups; n++) {
      take("$newGroupPrefix$n");
    }
    // And what is no face at all, last and folded away.
    if (byGroup.containsKey(notAFaceGroup)) {
      take(notAFaceGroup);
    }
    // Nothing is dropped silently: a group nobody named above is still shown.
    for (var key in byGroup.keys) {
      take(key);
    }
    return [
      for (var group in result)
        if (group.faces.isNotEmpty || heldOpen.contains(group.key)) group
    ];
  }

  /// What the heading of the given group reads, `null` for a group of faces
  /// nobody has decided about: its header is its guesses (issue #340).
  String? headingOf(FaceGroup group) {
    if (group.key == notAFaceGroup) {
      return _l10n.personsNotAFaceGroup;
    }
    if (group.named) {
      return labelOf(group.person);
    }
    return null;
  }

  /// Whether the given group is one of faces nobody has decided about: a
  /// suggestion, a cluster, a group made here.
  static bool isUndecidedGroup(FaceGroup group) =>
      !group.named && group.key != notAFaceGroup;

  /// Who the faces of the given group are guessed to be, at most two, best
  /// first (issue #340), see [groupGuesses]: a suggested group's own person
  /// first.
  List<String> guessesOfGroup(FaceGroup group) => groupGuesses(
        [for (var face in group.faces) face.face],
        first: group.suggested ? group.person : "",
        candidatesOf: candidatesOf,
      );

  /// Who the given face is guessed to be while it stands undecided on the
  /// screen, see [guessesOf]; none once it stands under a person or among
  /// the ignored ones.
  List<String> guessesOfFace(AlbumFace face) {
    var shown = groupShown(face);
    if (shown.startsWith(personGroupPrefix) || shown == notAFaceGroup) {
      return const [];
    }
    return guessesOf(face.face, candidatesOf(face.face));
  }

  /// What the person of the given id is called, the id itself where the
  /// register does not name them.
  ///
  /// The nickname where they have one (issue #146): a heading of this editor
  /// stands over photographs, and that is where a person is *called*
  /// something rather than identified.
  String nameOf(String id) {
    var person = people[id];
    return person == null ? id : displayName(person);
  }

  /// What the person of the given id is called among the people shown here.
  ///
  /// [nameOf], except where somebody else on this page is called the same: a
  /// nickname need not be unique, and two headings reading "Oma" would name
  /// nobody, so both of them name the person in full (issue #146).
  String labelOf(String id) => _labels[id] ?? nameOf(id);

  /// What each person shown is called, see [labelOf] and [disambiguate].
  ///
  /// Rebuilt from the groups on the screen at every build, because which
  /// people stand side by side is exactly what changes while faces are moved.
  Map<String, String> _labels = const {};

  // -------------------------------------------------------------------------
  // Selecting and dragging.
  // -------------------------------------------------------------------------

  bool isSelected(AlbumFace face) => selection.contains(face.key);

  void toggle(AlbumFace face) {
    if (!mayEdit) {
      return;
    }
    setState(() {
      if (!selection.remove(face.key)) {
        selection.add(face.key);
      }
      anchor = face.key;
    });
  }

  /// Forgets the click a double click would be counted from, see [handleTap].
  ///
  /// Called wherever something opens over the page — a context menu, the
  /// photograph — so that the click which dismisses it, or the one that comes
  /// after it, is a first click again and never the second half of something
  /// the reader has long stopped doing.
  void _forgetClick() => _lastClickKey = null;

  /// Every face of the page in the order it is drawn (issue #139).
  ///
  /// What a shift-click measures its range in: the groups as they stand, the
  /// faces inside a group in their own order — so a range runs across a group
  /// boundary as naturally as it runs inside one. "Not a face" counts only
  /// while it is open, because a face nobody can see is a face nobody meant
  /// to sweep over.
  List<AlbumFace> get displayOrder => [
        for (var group in groups)
          if (group.key != notAFaceGroup || _notAFaceOpen) ...group.faces,
      ];

  /// Handles a click on the tile of the given face.
  ///
  /// A finger has no modifiers, so a tap keeps toggling as it always did; a
  /// mouse gets the regular semantics of [faceSelectionAfterClick].
  void handleTap(AlbumFace face, PointerDeviceKind kind) {
    if (!mayEdit) {
      return;
    }
    if (!pointerSelects(kind)) {
      toggle(face);
      return;
    }
    var keyboard = HardwareKeyboard.instance;
    var toggles = keyboard.isControlPressed || keyboard.isMetaPressed;
    var ranges = keyboard.isShiftPressed;
    // The second click of a double click, counted here instead of through a
    // [GestureDetector.onDoubleTap] (issue #139): that one holds the gesture
    // arena open for [kDoubleTapTimeout] and would make *every* selecting
    // click of this page wait a third of a second — in the one editor where
    // clicking is the whole work. Selecting is idempotent for a plain click,
    // so acting at once and opening the photograph on the second click costs
    // nothing and delays nothing. A finger keeps its long press: there a
    // second tap means "deselect", which must not open anything.
    //
    // **Only a plain click counts**, on either side: a ctrl-click adds a face
    // and a shift-click draws a range, and neither is half of "show me this
    // photograph" — a modified click is therefore neither the first half nor
    // the second, and it forgets what stood before it, so the plain click
    // that follows selects rather than opening a dialog over the page.
    if (toggles || ranges) {
      _forgetClick();
    } else {
      // The gesture system's clock rather than [DateTime.now] (issue #281):
      // the same wall time in the app, but the one a widget test advances
      // with its fake clock, so two clicks the test makes back to back stay a
      // double click however long a loaded machine takes between them.
      var now = GestureBinding.instance.samplingClock.now();
      var again = _lastClickKey == face.key &&
          now.difference(_lastClickAt) < kDoubleTapTimeout;
      _lastClickKey = again ? null : face.key;
      _lastClickAt = now;
      if (again) {
        showPhoto(face);
        return;
      }
    }
    var next = faceSelectionAfterClick(
      order: [for (var one in displayOrder) one.key],
      clicked: face.key,
      selection: selection,
      anchor: anchor,
      toggle: toggles,
      range: ranges,
    );
    setState(() {
      selection
        ..clear()
        ..addAll(next.keys);
      anchor = next.anchor;
    });
  }

  /// What a drag started on the given face carries, see [DraggedFaces].
  DraggedFaces dragOf(AlbumFace face) {
    if (!isSelected(face) || selection.length < 2) {
      return DraggedFaces([face], face);
    }
    var faces = facesOf(widget.album)
        .where((one) => selection.contains(one.key))
        .toList();
    return DraggedFaces(faces, face);
  }

  void startCarry(DraggedFaces dragged) {
    // The page scrolls while the carried face rests near an edge, issue #42.
    _dragScroller.begin(
      _scroll.hasClients ? _scroll.position : null,
      _pointerPosition,
    );
    setState(() {
      carried
        ..clear()
        ..addAll(dragged.faces.map((face) => face.key));
    });
  }

  void endCarry() {
    _dragScroller.end();
    if (carried.isNotEmpty) {
      setState(carried.clear);
    }
  }

  bool isCarried(AlbumFace face) => carried.contains(face.key);

  /// Whether the page is scrolling under a carried face right now.
  ///
  /// Only the tests look at this: it is the proof that the scroller stops
  /// when the pointer leaves the edge band and when the drag ends.
  bool get dragScrolling => _dragScroller.scrolling;

  /// Remembers the pointer that is down on the page and where it is.
  ///
  /// The album does the same for the same reason: the drag machinery reports
  /// the pointer to the drop targets but not to the page, and the edge
  /// scrolling needs both its identity and its place.
  void _trackPointer(PointerEvent event) {
    if (event is PointerDownEvent && carried.isEmpty) {
      _pointerId = event.pointer;
    }
    if (event.pointer != _pointerId) {
      return;
    }
    _pointerKind = event.kind;
    _pointerPosition = event.position;
    if (carried.isNotEmpty) {
      _dragScroller.update(event.position);
    }
  }

  /// Ends the gesture the page was watching, see [_trackPointer].
  void _endGesture(PointerEvent event) {
    if (event.pointer != _pointerId) {
      return;
    }
    _pointerId = null;
    _pointerPosition = null;
    endCarry();
  }

  /// Lets the drop targets follow the page scrolling under a resting pointer.
  ///
  /// A [Draggable] hit tests for its targets only when the pointer moves, so
  /// a heading scrolling under a pointer that rests would neither take the
  /// highlight nor take the drop. A synthesized move of zero length, routed
  /// to the drag after the frame the new offset was laid out in, makes the
  /// drag look again — which is exactly what is needed and nothing more.
  void _followScrolledContent() {
    var pointer = _pointerId;
    var position = _pointerPosition;
    if (pointer == null || position == null) {
      return;
    }
    var kind = _pointerKind;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || carried.isEmpty) {
        return;
      }
      GestureBinding.instance.pointerRouter.route(
        PointerMoveEvent(
          pointer: pointer,
          kind: kind,
          position: position,
          delta: Offset.zero,
          synthesized: true,
        ),
      );
    });
  }

  /// Puts the carried faces into the given group.
  void drop(DraggedFaces dragged, String group) =>
      putInto(dragged.faces, group);

  /// Puts the given faces into the given group, clearing the selection.
  ///
  /// What a drop does, and what a menu entry acting on the selection does
  /// (issue #144) — one place, so the two can never mean different things.
  void putInto(Iterable<AlbumFace> faces, String group) {
    setState(() {
      for (var face in faces) {
        placement[face.key] = group;
      }
      selection.clear();
    });
  }

  /// Makes a group of the carried faces, to be named later.
  void dropIntoNewGroup(DraggedFaces dragged) => putIntoNewGroup(dragged.faces);

  /// Makes a group of the given faces, to be named later ("Defer").
  ///
  /// What dropping on "New group" does, reachable without a drag since issue
  /// #139: these faces belong together and who they are is a question for
  /// later.
  void putIntoNewGroup(Iterable<AlbumFace> faces) {
    if (!mayEdit) {
      return;
    }
    setState(() {
      _newGroups++;
      for (var face in faces) {
        placement[face.key] = "$newGroupPrefix$_newGroups";
      }
      selection.clear();
    });
  }

  /// Puts the given faces into "Not a face" (issue #144).
  ///
  /// Exactly what dropping them on that heading does — [drop] into
  /// [notAFaceGroup] — reachable without a drag: Save posts `NOT_A_FACE` for
  /// every one of them, see [delta].
  void markAsNoFace(Iterable<AlbumFace> faces) {
    if (!mayEdit) {
      return;
    }
    putInto(faces, notAFaceGroup);
  }

  /// Takes back what was decided about the given faces (issue #138).
  ///
  /// There are two things to take back, and this takes back both (issue
  /// #139):
  ///
  ///  * a **stored** decision — confirmed, rejected, no face at all — is
  ///    marked as forgotten, so that Save writes the `UNDECIDED` that removes
  ///    the tag; the face falls back into the group it would stand in without
  ///    it, its cluster or the plain "Who is this?";
  ///  * a placement that is only **in the buffer** — dragged somewhere, named
  ///    by a menu, deferred — is simply dropped, and the face stands where the
  ///    server put it again. Nothing is written for it, because nothing was.
  ///
  /// A face with neither is passed over: there is nothing to forget, and an
  /// `UNDECIDED` for it would be a request the server does nothing with.
  void forgetDecision(Iterable<AlbumFace> faces) {
    if (!mayEdit) {
      return;
    }
    setState(() {
      for (var face in faces) {
        if (face.decided) {
          placement[face.key] = face.forgottenGroup;
        } else if (canForget(face)) {
          placement[face.key] = stored[face.key] ?? face.undecidedGroup;
        }
      }
      selection.clear();
    });
  }

  /// Whether there is anything to take back about the given face.
  bool canForget(AlbumFace face) =>
      face.decided || placement[face.key] != stored[face.key];

  /// The selected faces, in the order the album answers them.
  List<AlbumFace> get selected => [
        for (var face in facesOf(widget.album))
          if (selection.contains(face.key)) face
      ];

  /// Whether anything selected carries something that could be taken back.
  bool get mayForget => mayEdit && selected.any(canForget);

  // -------------------------------------------------------------------------
  // The people of the space: created, renamed and merged at once.
  // -------------------------------------------------------------------------

  /// Who already carries a face of this album, see issue #150.
  ///
  /// A confirmation and a suggestion of issue #127 alike: both put a name on
  /// the screen here, and both make that person one of the few this album is
  /// about.
  Set<String> get personsOfAlbum => {
        for (var face in facesOf(widget.album))
          if (face.face.person.isNotEmpty) face.face.person,
      };

  /// Names the faces of the given group, asking who they are.
  ///
  /// Also what "Name person…" does on a suggestion (issue #139, #340): the
  /// guess is simply not confirmed and the chosen person is, which is one
  /// `CONFIRMED` and nothing else, see [delta]. On a person's own group it
  /// says that the faces of this album shown there are somebody else.
  Future<void> nameGroup(FaceGroup group) => nameFaces(group.faces);

  /// Names the selected faces, asking who they are (issue #139).
  Future<void> nameSelection() => nameFaces(selected);

  /// Asks who the given faces are and puts them into that person's group.
  Future<void> nameFaces(List<AlbumFace> faces) async {
    if (!mayEdit) {
      return;
    }
    var chosen = await showFormDialog<Person>(
      context: context,
      builder: (context) => PersonChooser(
        people: _register,
        onCreate: createPerson,
        // Who already has a face here stands at the top, see issue #150.
        inAlbum: personsOfAlbum,
      ),
    );
    if (chosen == null || !mounted) {
      return;
    }
    setState(() {
      people[chosen.id] = chosen;
      for (var face in faces) {
        placement[face.key] = "$personGroupPrefix${chosen.id}";
      }
      selection.clear();
    });
    _syncRegister();
  }

  /// Names all faces of the given group the given person: what a guess does
  /// on a tap (issues #127, #340).
  void confirmGroup(FaceGroup group, String person) =>
      confirmFaces(group.faces, person);

  /// Names the given faces the given person, clearing the selection.
  void confirmFaces(Iterable<AlbumFace> faces, String person) {
    if (!mayEdit) {
      return;
    }
    putInto(faces, "$personGroupPrefix$person");
  }

  /// Adds a person to the register of the space, `null` where it was refused.
  ///
  /// Posted at once: it is not a change to this album, so Cancel does not take
  /// it back and Save does not write it.
  Future<Person?> createPerson(String name) async => (await writeAction(
        context,
        () => client.createPerson(name),
        refusalKey: _refusal,
      ))
          ?.value;

  /// Renames the person of the given group, everywhere in the space.
  Future<void> renamePerson(FaceGroup group) async {
    var name = await showFormDialog<String>(
      context: context,
      builder: (context) => PersonNameDialog(
        title: _l10n.personsRenameTitle,
        notice: _l10n.personsRenameNotice,
        // Both halves, in the one field the server parses them out of: a round
        // trip keeps the nickname and deleting the bracket clears it (#146).
        initial: people[group.person] == null
            ? group.person
            : fullLabel(people[group.person]!),
      ),
    );
    if (name == null || !mounted) {
      return;
    }
    var written = await writeAction(
      context,
      () => client.renamePerson(group.person, name),
      refusalKey: _refusal,
    );
    if (written == null || !mounted) {
      return;
    }
    var renamed = written.value;
    setState(() => people[renamed.id] = renamed);
    _syncRegister();
  }

  /// Merges the person of the given group into another one.
  ///
  /// The merged-away id becomes an alias of the survivor and the server
  /// resolves it on every read (issue #125), so the editor does the same here:
  /// what stood under the old id now stands under the new one, and nothing of
  /// it is a change this album has to write.
  Future<void> mergePerson(FaceGroup group) async {
    var into = await showFormDialog<Person>(
      context: context,
      builder: (context) => PersonChooser(
        people: _register,
        excluded: {group.person},
        title: _l10n.personsMergeTitle,
        notice: _l10n.personsMergeNotice,
        inAlbum: personsOfAlbum,
      ),
    );
    if (into == null || !mounted) {
      return;
    }
    var written = await writeAction(
      context,
      () => client.mergePersons(into.id, group.person),
      refusalKey: _refusal,
    );
    if (written == null || !mounted) {
      return;
    }
    var survivor = written.value;
    setState(() {
      people.remove(group.person);
      people[survivor.id] = survivor;
      _rename(placement, group.person, survivor.id);
      _rename(stored, group.person, survivor.id);
    });
    _syncRegister();
  }

  // -------------------------------------------------------------------------
  // The member a person is (issue #128): posted at once, like a rename.
  // -------------------------------------------------------------------------

  /// Says that the person of the given group is the caller themselves.
  Future<void> linkToMe(FaceGroup group) => linkTo(group.person, callerName);

  /// Links the person of the given group to a member, for an administrator.
  ///
  /// The members are asked of the server here rather than kept: this editor
  /// is about faces, and the one moment it needs to know who is in the space
  /// is the moment somebody opens this chooser.
  Future<void> linkToMember(FaceGroup group) async {
    List<UserEntry> members;
    try {
      members = (await client.users()).users;
    } catch (error) {
      if (mounted) {
        _refused(error);
      }
      return;
    }
    if (!mounted) {
      return;
    }
    var chosen = await showAppDialog<UserEntry>(
      context: context,
      builder: (context) => MemberChooser(members: linkableMembers(members)),
    );
    if (chosen == null || !mounted) {
      return;
    }
    await linkTo(group.person, chosen.name);
  }

  /// Takes the link of the person of the given group back.
  Future<void> unlinkPerson(FaceGroup group) => linkTo(group.person, "");

  /// Posts the link and shows the register as the server then has it.
  Future<void> linkTo(String id, String user) async {
    var written = await writeAction(
      context,
      () => client.linkPerson(id, user),
      refusalKey: _refusal,
    );
    if (written == null || !mounted) {
      return;
    }
    var linked = written.value;
    setState(() => people[linked.id] = linked);
    _syncRegister();
    try {
      await _register.retry();
    } catch (_) {
      // The link is shown; the rest of the register stands as it was.
    }
  }

  /// The member the person of [id] is, empty where they are nobody.
  String memberOf(String id) => people[id]?.user ?? "";

  static void _rename(Map<String, String> groups, String from, String into) {
    for (var entry in groups.entries.toList()) {
      if (entry.value == "$personGroupPrefix$from") {
        groups[entry.key] = "$personGroupPrefix$into";
      } else if (entry.value == "$suggestedGroupPrefix$from") {
        groups[entry.key] = "$suggestedGroupPrefix$into";
      }
    }
  }

  // -------------------------------------------------------------------------
  // Saving.
  // -------------------------------------------------------------------------

  /// What Save posts: one decision per face that changed, and nothing else.
  List<FaceAssignment> delta() {
    var result = <FaceAssignment>[];
    for (var face in facesOf(widget.album)) {
      var now = placement[face.key];
      var before = stored[face.key];
      if (now == null || now == before) {
        continue;
      }
      if (now.startsWith(forgottenGroupPrefix)) {
        // Taken back (issue #138): the tag on that box is removed and the
        // face is a plain detection again. Only where there *was* a decision
        // — a face the server never stored anything about has nothing to
        // forget, and the request would say nothing.
        if (face.decided) {
          result.add(FaceAssignment(
            image: face.image.name,
            face: face.face.index,
            person: "",
            state: FaceState.undecided,
          ));
        }
      } else if (now.startsWith(personGroupPrefix)) {
        result.add(FaceAssignment(
          image: face.image.name,
          face: face.face.index,
          person: now.substring(personGroupPrefix.length),
          state: FaceState.confirmed,
        ));
      } else if (now == notAFaceGroup) {
        result.add(FaceAssignment(
          image: face.image.name,
          face: face.face.index,
          person: "",
          state: FaceState.notAFace,
        ));
      } else if (face.face.person.isNotEmpty &&
          face.face.state != FaceState.rejected) {
        // Taken out of somebody's group: what is stored is that this face is
        // *not* that person — which is what keeps the suggestion away.
        result.add(FaceAssignment(
          image: face.image.name,
          face: face.face.index,
          person: face.face.person,
          state: FaceState.rejected,
        ));
      }
      // Anything else is a move between two guesses of the server's own,
      // which is nothing the album stores.
    }
    return result;
  }

  /// Writes the decisions back, answering whether the server has them.
  Future<bool> save() async {
    if (refuseWhileOffline(context)) {
      return false;
    }
    var assignments = delta();
    if (assignments.isEmpty) {
      return true;
    }
    // The buffer stays where the write is refused: a refusal must not throw
    // away what was sorted.
    var written = await writeAction(
      context,
      () {
        setState(() => _saving = true);
        return client.tagFaces(path, assignments);
      },
      refusalKey: _refusal,
      onRefused: (_) {
        if (mounted) {
          setState(() => _saving = false);
        }
      },
    );
    if (written == null) {
      return false;
    }
    if (!mounted) {
      return true;
    }
    setState(() {
      _saving = false;
      stored
        ..clear()
        ..addAll(placement);
    });
    // The album carries the faces, so it is fetched anew — this screen and
    // the album beneath it then show what the server has.
    widget.albumState.navigator.delegate.forget(path);
    widget.albumState.reload();
    return true;
  }

  /// The key of the text saying what the server refused, see [_refused].
  static const Key _refusal = Key("persons-refusal");

  /// Says what the server refused, in the server's own words: the writes say
  /// it through [writeAction], under the same [_refusal].
  void _refused(Object error) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: _refusal,
          content: Text(
            error is VAlbumException ? error.message : "$error",
          ),
          backgroundColor: Colors.red.shade700,
          duration: const Duration(seconds: 8),
        ),
      );

  /// Leaves the editor, asking about unsaved changes first.
  Future<void> cancel() async {
    if (!dirty) {
      widget.albumState.navigator.up();
      return;
    }
    var discard = await showAppDialog<bool>(
      context: context,
      builder: (context) => AppAlertDialog(
        key: const Key("persons-discard-dialog"),
        title: Text(_l10n.personsDiscardTitle),
        content: Text(_l10n.personsDiscardMessage),
        actions: [
          TextButton(
            key: const Key("persons-keep-editing"),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(_l10n.keepEditing),
          ),
          ElevatedButton(
            key: const Key("persons-discard"),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(_l10n.discard),
          ),
        ],
      ),
    );
    if (discard != true || !mounted) {
      return;
    }
    setState(() {
      placement
        ..clear()
        ..addAll(stored);
    });
    widget.albumState.navigator.up();
  }

  /// Whether the app may leave this page, asked by the router (issue #99).
  Future<bool> confirmLeave() async {
    if (!mounted || !dirty) {
      return true;
    }
    var choice = await showAppDialog<LeaveEdit>(
      context: context,
      builder: (context) => AppAlertDialog(
        key: const Key("persons-leave-dialog"),
        title: Text(_l10n.personsSaveTitle),
        content: Text(_l10n.personsSaveMessage),
        actions: [
          TextButton(
            key: const Key("persons-stay"),
            onPressed: () => Navigator.of(context).pop(LeaveEdit.stay),
            child: Text(_l10n.stay),
          ),
          TextButton(
            key: const Key("persons-discard-and-leave"),
            onPressed: () => Navigator.of(context).pop(LeaveEdit.discard),
            child: Text(_l10n.discard),
          ),
          ElevatedButton(
            key: const Key("persons-save-and-leave"),
            onPressed: () => Navigator.of(context).pop(LeaveEdit.save),
            child: Text(_l10n.save),
          ),
        ],
      ),
    );
    if (!mounted) {
      return true;
    }
    switch (choice) {
      case null:
      case LeaveEdit.stay:
        return false;
      case LeaveEdit.discard:
        setState(() {
          placement
            ..clear()
            ..addAll(stored);
        });
        return true;
      case LeaveEdit.save:
        return save();
    }
  }

  // -------------------------------------------------------------------------
  // The screen.
  // -------------------------------------------------------------------------

  /// The screen, whose face crops not cut yet are asked for again by
  /// themselves, see [NotReadyReAsk] and issue #258.
  @override
  Widget build(BuildContext context) =>
      NotReadyReAsk(child: _buildScreen(context));

  Widget _buildScreen(BuildContext context) {
    var shown = groups;
    _labels = disambiguate({
      for (var group in shown) ...[
        if (group.named || group.suggested)
          if (people[group.person] != null) people[group.person]!,
        if (isUndecidedGroup(group))
          for (var id in guessesOfGroup(group))
            if (people[id] != null) people[id]!,
      ],
    });

    return Focus(
      autofocus: true,
      onKeyEvent: guardKeys((node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          cancel();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      }),
      child: Scaffold(
        appBar: PageAppBar(
          leading: WayBackButton(
            key: const Key("persons-up"),
            onPressed: widget.albumState.navigator.up,
          ),
          automaticallyImplyLeading: false,
          title: PageTitle(
            _l10n.personsTitle,
            subtitle: selection.isEmpty
                ? widget.album.title
                : _l10n.personsSelectedCount(selection.length),
            subtitleKey: const Key("persons-subtitle"),
          ),
          actions: [
            // What can be done to the faces standing selected, without
            // dragging any of them anywhere (issue #139): who they are, that
            // they belong together and are somebody yet to be named, and the
            // take-back of issue #138. "Forget" only where something selected
            // has anything to take back — a face nobody decided about and
            // nobody moved is not offered one.
            if (mayEdit && selection.isNotEmpty)
              PopupMenuButton<void Function()>(
                key: const Key("persons-selection-menu"),
                onSelected: (action) => action(),
                itemBuilder: (context) => selectionActions(
                  const [
                    "persons-name",
                    "persons-defer",
                    "persons-not-a-face",
                    "persons-forget",
                  ],
                ),
              ),
            if (mayEdit)
              IconButton(
                key: const Key("persons-save"),
                onPressed: _saving ? null : save,
                tooltip: _l10n.save,
                icon: const Icon(Icons.save),
              ),
            if (mayEdit)
              IconButton(
                key: const Key("persons-cancel"),
                onPressed: cancel,
                tooltip: _l10n.cancel,
                icon: const Icon(Icons.close),
              ),
          ],
        ),
        // Where the pointer of a drag is, and which one it is, see
        // [_trackPointer]: what the edge scrolling of issue #42 runs on.
        body: Listener(
          onPointerDown: _trackPointer,
          onPointerMove: _trackPointer,
          // The end of the gesture, whatever became of it: a [Draggable] whose
          // tile was disposed on the way no longer reports its own end, the
          // pointer does.
          onPointerUp: _endGesture,
          onPointerCancel: _endGesture,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OfflineBanner(onRetry: widget.albumState.reload),
              if (pending)
                _banner(_l10n.personsPendingNotice, "persons-pending"),
              if (!mayEdit)
                _banner(_l10n.personsReadOnlyNotice, "persons-read-only"),
              Expanded(
                child: shown.isEmpty && !pending
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            _l10n.personsEmptyNotice,
                            key: const Key("persons-empty"),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView(
                        controller: _scroll,
                        padding: pagePadding(
                          context,
                          const EdgeInsets.only(bottom: 32),
                        ),
                        children: [
                          for (var group in shown) _group(group),
                          if (mayEdit) _dropTargets(),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The things that can be done to a selection (issue #139, issue #144).
  ///
  /// One list, two places: the app bar's menu and the context menu of a tile,
  /// which must not drift apart — what a right click offers is what the menu
  /// offers, and both act on the very same faces.
  List<PopupMenuEntry<void Function()>> selectionActions(List<String> keys) => [
        PopupMenuItem<void Function()>(
          key: Key(keys[0]),
          value: nameSelection,
          child: Text(_l10n.personsNameEntry),
        ),
        PopupMenuItem<void Function()>(
          key: Key(keys[1]),
          value: () => putIntoNewGroup(selected),
          child: Text(_l10n.personsDeferEntry),
        ),
        PopupMenuItem<void Function()>(
          key: Key(keys[2]),
          value: () => markAsNoFace(selected),
          child: Text(_l10n.personsNotAFaceEntry),
        ),
        if (mayForget)
          PopupMenuItem<void Function()>(
            key: Key(keys[3]),
            value: () => forgetDecision(selected),
            child: Text(_l10n.personsForgetEntry),
          ),
      ];

  /// The context menu of a tile, opened by a secondary click (issue #139).
  ///
  /// It acts on the selection the face is part of; a face standing outside it
  /// *becomes* the selection first, which is what a right click does
  /// everywhere — nothing is ever done to something the pointer is not on.
  Future<void> showFaceMenu(AlbumFace face, Offset position) async {
    if (!mayEdit) {
      return;
    }
    _forgetClick();
    if (!isSelected(face)) {
      setState(() {
        selection
          ..clear()
          ..add(face.key);
        anchor = face.key;
      });
    }
    var overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    var action = await showMenu<void Function()>(
      context: context,
      position: RelativeRect.fromRect(
        position & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: [
        // Who this face is guessed to be (issue #340), each naming what the
        // menu acts on.
        for (var (n, id) in guessesOfFace(face).indexed)
          PopupMenuItem<void Function()>(
            key: Key("persons-context-candidate-$n"),
            value: () => confirmFaces(selected, id),
            child: Text(guessLabel(labelOf(id))),
          ),
        PopupMenuItem<void Function()>(
          key: const Key("persons-context-show"),
          value: () => showPhoto(face),
          child: Text(_l10n.personsShowPhoto),
        ),
        ...selectionActions(const [
          "persons-context-name",
          "persons-context-defer",
          "persons-context-not-a-face",
          "persons-context-forget",
        ]),
      ],
    );
    if (!mounted) {
      return;
    }
    action?.call();
  }

  Widget _banner(String text, String key) => Material(
        color: Colors.blueGrey.shade700,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            text,
            key: Key(key),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
        ),
      );

  /// One group: its heading and the faces standing under it.
  Widget _group(FaceGroup group) {
    var folded = group.key == notAFaceGroup && !_notAFaceOpen;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(group, folded),
        if (!folded)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var face in group.faces) _tile(face),
              ],
            ),
          ),
      ],
    );
  }

  /// The heading of a group, which is also what faces are dropped onto.
  Widget _heading(FaceGroup group, bool folded) {
    var text = headingOf(group);
    var member = group.named ? memberOf(group.person) : "";
    var row = Row(
      children: [
        if (group.key == notAFaceGroup)
          Icon(folded ? Icons.chevron_right : Icons.expand_more),
        Expanded(
          child: text != null
              ? Text(
                  text,
                  key: Key("persons-heading-${group.key}"),
                  style: Theme.of(context).textTheme.titleMedium,
                )
              // A group nobody has decided about is headed by what can be
              // said about it (issue #340): its guesses, each naming the
              // whole group on a tap, and the whole register.
              : _undecidedHeader(group),
        ),
        // Who of the space this person is (issue #128), said where the person
        // is named: a badge and not a line, because it belongs to the name.
        if (member.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Chip(
              key: const Key("persons-member-badge"),
              avatar: const Icon(Icons.account_circle, size: 18),
              label: Text(_l10n.personsMemberBadge(member)),
              visualDensity: VisualDensity.compact,
            ),
          ),
        if (mayEdit && group.named)
          PopupMenuButton<void Function()>(
            key: Key("persons-menu-${group.person}"),
            onSelected: (action) => action(),
            itemBuilder: (context) => [
              PopupMenuItem<void Function()>(
                key: const Key("persons-rename"),
                value: () => renamePerson(group),
                child: Text(_l10n.personsRenameEntry),
              ),
              PopupMenuItem<void Function()>(
                key: const Key("persons-merge"),
                value: () => mergePerson(group),
                child: Text(_l10n.personsMergeEntry),
              ),
              // Who this person is in the space (issue #128). A member says
              // it of themselves, an administrator of anybody; what is
              // already said is taken back by whoever may — the
              // administrator, and the member it is about.
              if (member.isEmpty && callerName.isNotEmpty && !callerLinked)
                PopupMenuItem<void Function()>(
                  key: const Key("persons-link-me"),
                  value: () => linkToMe(group),
                  child: Text(_l10n.personsLinkMeEntry),
                ),
              if (member.isEmpty && isAdmin)
                PopupMenuItem<void Function()>(
                  key: const Key("persons-link-member"),
                  value: () => linkToMember(group),
                  child: Text(_l10n.personsLinkMemberEntry),
                ),
              if (member.isNotEmpty && (isAdmin || member == callerName))
                PopupMenuItem<void Function()>(
                  key: const Key("persons-unlink"),
                  value: () => unlinkPerson(group),
                  child: Text(_l10n.personsUnlinkEntry),
                ),
              // The decision about the faces of this album shown here
              // (issue #340): they are somebody else, or nobody to name.
              // The person as a whole is the merge above.
              if (group.faces.isNotEmpty) ...[
                const PopupMenuDivider(),
                PopupMenuItem<void Function()>(
                  key: const Key("persons-group-name"),
                  value: () => nameGroup(group),
                  child: Text(_l10n.personsNameEntry),
                ),
                PopupMenuItem<void Function()>(
                  key: const Key("persons-group-ignore"),
                  value: () => markAsNoFace(group.faces),
                  child: Text(_l10n.personsNotAFaceEntry),
                ),
              ],
            ],
          ),
      ],
    );

    Widget heading = InkWell(
      key: Key("persons-header-${group.key}"),
      onTap: () {
        if (group.key == notAFaceGroup) {
          setState(() => _notAFaceOpen = !_notAFaceOpen);
        } else if (mayEdit && !group.named && !group.suggested) {
          nameGroup(group);
        }
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: row,
      ),
    );

    if (!mayEdit || !takesDrops(group.key)) {
      return heading;
    }
    return DragTarget<DraggedFaces>(
      onWillAcceptWithDetails: (details) => true,
      onAcceptWithDetails: (details) => drop(details.data, group.key),
      builder: (context, candidate, rejected) => Material(
        color: candidate.isEmpty
            ? Colors.transparent
            : Theme.of(context).colorScheme.primaryContainer,
        child: heading,
      ),
    );
  }

  /// The header of a group of faces nobody has decided about (issue #340):
  /// up to two guesses "Anna?", then "Name person…" — the same for a
  /// suggested group and for a cluster of unknown faces. Where nobody can
  /// edit, the guesses are said and nothing is offered.
  Widget _undecidedHeader(FaceGroup group) {
    var guesses = guessesOfGroup(group);
    var keys = [
      "persons-confirm-${group.key}",
      "persons-confirm-second-${group.key}",
    ];
    return Wrap(
      key: Key("persons-guesses-${group.key}"),
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var n = 0; n < guesses.length; n++)
          TextButton.icon(
            key: Key(keys[n]),
            onPressed: mayEdit ? () => confirmGroup(group, guesses[n]) : null,
            icon: people[guesses[n]] == null
                ? const Icon(Icons.person_outline)
                : PersonAvatar(
                    client: client, person: people[guesses[n]]!, size: 24),
            label: Text(guessLabel(labelOf(guesses[n]))),
          ),
        if (mayEdit)
          TextButton(
            key: Key("persons-name-${group.key}"),
            onPressed: () => nameGroup(group),
            child: Text(_l10n.personsNameEntry),
          ),
      ],
    );
  }

  /// The two targets at the foot of the page: a new group, and "Forget".
  ///
  /// Side by side because they are the two answers to "this face does not
  /// belong where it stands": it is somebody else (a group of its own), or
  /// nobody said anything about it after all (issue #138).
  Widget _dropTargets() => Row(
        children: [
          Expanded(child: _newGroupTarget()),
          Expanded(child: _forgetTarget()),
        ],
      );

  /// The target that makes a group of what is dropped onto it.
  Widget _newGroupTarget() => DragTarget<DraggedFaces>(
        onWillAcceptWithDetails: (details) => true,
        onAcceptWithDetails: (details) => dropIntoNewGroup(details.data),
        builder: (context, candidate, rejected) => _target(
          candidate,
          _l10n.personsNewGroup,
          const Key("persons-new-group"),
        ),
      );

  /// The target that takes back what was decided about what is dropped onto
  /// it (issue #138).
  Widget _forgetTarget() => DragTarget<DraggedFaces>(
        onWillAcceptWithDetails: (details) => true,
        onAcceptWithDetails: (details) => forgetDecision(details.data.faces),
        builder: (context, candidate, rejected) => _target(
          candidate,
          _l10n.personsForgetTarget,
          const Key("persons-forget-target"),
        ),
      );

  /// The frame both foot targets are drawn in.
  Widget _target(List<Object?> candidate, String label, Key key) => Padding(
        padding: const EdgeInsets.all(12),
        child: Material(
          color: candidate.isEmpty
              ? Colors.transparent
              : Theme.of(context).colorScheme.primaryContainer,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: Theme.of(context).dividerColor),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(label, key: key, textAlign: TextAlign.center),
          ),
        ),
      );

  /// One face: its crop, selectable, draggable and openable.
  /// A face is tapped, long-pressed and carried: a gesture surface of its
  /// own, see [SelectionExcluded].
  Widget _tile(AlbumFace face) => SelectionExcluded(child: _faceTile(face));

  Widget _faceTile(AlbumFace face) {
    var picture = FaceTile(
      client: client,
      baseUrl: widget.baseUrl,
      face: face,
      size: faceTileSize,
    );
    var selected = isSelected(face);
    Widget box = Container(
      width: faceTileSize,
      height: faceTileSize,
      decoration: BoxDecoration(
        border: Border.all(
          color: selected ? Colors.blueAccent : Colors.transparent,
          width: 3,
        ),
      ),
      child: Opacity(opacity: isCarried(face) ? 0.3 : 1, child: picture),
    );

    Widget tile = Tooltip(
      message: _l10n.personsShowPhoto,
      child: GestureDetector(
        key: Key("face-${face.key}"),
        // The pointer kind decides what a click means (issue #139): a finger
        // toggles, a mouse selects, adds and ranges — and a second click of a
        // mouse on the same face opens the photograph, see [handleTap].
        onTapUp: (details) => handleTap(face, details.kind),
        // Three ways to the photograph the crop was cut from, and one of them
        // a mouse finds: the double click above, the long press a finger
        // makes, and the first entry of the context menu.
        onLongPress: () => showPhoto(face),
        onSecondaryTapUp: (details) =>
            showFaceMenu(face, details.globalPosition),
        child: box,
      ),
    );

    if (!mayEdit) {
      return tile;
    }
    var dragged = dragOf(face);
    return SizedBox(
      width: faceTileSize,
      height: faceTileSize,
      child: Stack(
        children: [
          _carrier(dragged, affinity: Axis.horizontal, child: tile),
          Positioned(top: 0, right: 0, child: _handle(dragged)),
        ],
      ),
    );
  }

  /// A [Draggable] carrying the given faces, the [ReorderablePart] of the
  /// album's edit mode built for a face (issue #94).
  ///
  /// The same two ways up as there: the tile itself on a sideways pull, which
  /// is what a mouse does naturally, and a handle that lifts it in any
  /// direction, which is the only gesture a finger reliably makes.
  Widget _carrier(
    DraggedFaces dragged, {
    Axis? affinity,
    required Widget child,
  }) =>
      Draggable<DraggedFaces>(
        data: dragged,
        onDragStarted: () => startCarry(dragged),
        onDragEnd: (details) => endCarry(),
        onDraggableCanceled: (velocity, offset) => endCarry(),
        affinity: affinity,
        hitTestBehavior: HitTestBehavior.opaque,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: FractionalTranslation(
          key: const Key("drag-feedback"),
          translation: const Offset(-0.5, -0.5),
          child: Opacity(
            opacity: 0.75,
            child: Material(
              type: MaterialType.transparency,
              child: Transform.scale(
                scale: dragFeedbackScale,
                child: FaceTile(
                  client: client,
                  baseUrl: widget.baseUrl,
                  face: dragged.primary,
                  size: faceTileSize,
                ),
              ),
            ),
          ),
        ),
        child: child,
      );

  Widget _handle(DraggedFaces dragged) => _carrier(
        dragged,
        child: Tooltip(
          message: _l10n.personsDragToGroup,
          child: const SizedBox(
            key: Key("drag-handle"),
            width: dragHandleSize,
            height: dragHandleSize,
            child: Icon(
              Icons.drag_indicator,
              size: 22,
              color: Colors.white,
              shadows: [Shadow(color: Colors.black, blurRadius: 4)],
            ),
          ),
        ),
      );

  /// Shows the whole photograph a face was found in, the face marked on it.
  ///
  /// A dialog and not the viewer route: the viewer is a page level of the
  /// *album*, so opening it would take this page off the stack and the buffer
  /// with it. What is wanted here is only "let me see the whole picture" —
  /// and, since issue #139, *where in it*: the crop of a tile is a hundred
  /// pixels of a face and says nothing about the scene it was cut from, so
  /// the picture fills the screen and carries the very box the tile shows.
  ///
  /// Three gestures lead here (issue #139): a double click, the long press a
  /// finger makes, and the first entry of the tile's context menu — the
  /// tooltip promised the photograph long before anything but a long press
  /// delivered it.
  void showPhoto(AlbumFace face) {
    _forgetClick();
    showAppDialog<void>(
      context: context,
      builder: (context) => AppDialog(
        key: const Key("persons-photo"),
        child: Padding(
          padding: DialogSpacing.picture,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: markedPhoto(context, face)),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  face.image.name,
                  key: const Key("persons-photo-name"),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(_l10n.close),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The photograph as large as the screen allows, with [face] marked on it.
  ///
  /// The box of a face is normalised in the **raw raster of the file** — the
  /// frame before every turn, see issue #124 — which is exactly the frame the
  /// picture is drawn in here: the rendition at the file's own aspect ratio,
  /// the marker placed on it by the plain fractions it carries, and the two of
  /// them turned together by [ImagePart.orientation] through [orientedBox].
  /// That is the rule [FaceTile.clipped] follows for a tag without a crop, so
  /// what is marked here is the very area a tile shows.
  Widget markedPhoto(BuildContext context, AlbumFace face) {
    var info = face.face;
    var screen = MediaQuery.sizeOf(context);
    // What is left of the screen for the picture: the dialog's own margins,
    // the file name and the Close button stand beside it.
    var availableWidth = max(screen.width * 0.9 - 48, 120.0);
    var availableHeight = max(screen.height * 0.9 - 140, 120.0);

    var fileWidth = face.image.width > 0 ? face.image.width.toDouble() : 1.0;
    var fileHeight = face.image.height > 0 ? face.image.height.toDouble() : 1.0;
    var transform = PlaneTransform.of(face.image.orientation);
    var turnedWidth = transform.swapsDimensions ? fileHeight : fileWidth;
    var turnedHeight = transform.swapsDimensions ? fileWidth : fileHeight;
    var scale =
        min(availableWidth / turnedWidth, availableHeight / turnedHeight);
    var drawnWidth = fileWidth * scale;
    var drawnHeight = fileHeight * scale;

    return orientedBox(
      face.image.orientation,
      SizedBox(
        key: const Key("persons-photo-picture"),
        width: drawnWidth,
        height: drawnHeight,
        child: Stack(
          children: [
            Positioned.fill(
              child: thumbnail(
                client,
                "${widget.baseUrl}/${face.image.name}",
                width: drawnWidth,
                height: drawnHeight,
                displayHeight: drawnHeight,
                fit: BoxFit.fill,
              ),
            ),
            Positioned(
              left: info.x * drawnWidth,
              top: info.y * drawnHeight,
              width: max(info.w * drawnWidth, 2.0),
              height: max(info.h * drawnHeight, 2.0),
              child: Container(
                key: const Key("persons-photo-box"),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.blueAccent, width: 3),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The face a person is shown by, where the register has one (issue #340).
///
/// [Person.cover] names a photograph of the space and a face of it; its crop
/// is drawn round. Where the register names none, or the crop cannot be had,
/// a plain person icon stands in, so that the rows it leads stay aligned.
class PersonAvatar extends StatelessWidget {
  /// The transport the crop is fetched over.
  final VAlbumClient client;

  /// The person shown.
  final Person person;

  /// The diameter of the picture.
  final double size;

  const PersonAvatar({
    super.key,
    required this.client,
    required this.person,
    this.size = 32,
  });

  @override
  Widget build(BuildContext context) {
    var cover = person.cover;
    var placeholder = Icon(Icons.person_outline, size: size * 0.75);
    if (cover == null || cover.path.isEmpty) {
      return SizedBox(width: size, height: size, child: placeholder);
    }
    var url = client.baseUrl(cover.path.split("/"));
    return ClipOval(
      key: Key("person-avatar-${person.id}"),
      child: Image(
        image: FaceImage(client, url, cover.face),
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stack) =>
            SizedBox(width: size, height: size, child: placeholder),
      ),
    );
  }
}

/// The picture of one face: the server's crop, or the photograph's own
/// thumbnail clipped to the box.
///
/// A face the detector found has a crop of its own — cut from the preview with
/// a margin, see issue #124 — and that is what is shown. A face that is only a
/// **stored tag** (issue #125) has none: the server answers it behind the
/// detections, without a cluster and without a crop, and it is drawn here from
/// the picture and the box it carries. Nothing is requested for it, so nothing
/// 404s.
///
/// The box is normalised in the **raw raster of the file**. What the app can
/// put over it is [ImagePart.orientation], the turn stored beside the image,
/// which [orientedBox] applies to the finished tile; the EXIF orientation the
/// server baked into the thumbnail is not on the wire, so a file that carries
/// one is clipped in its own upright frame.
class FaceTile extends StatelessWidget {
  final VAlbumClient client;

  /// The URL of the album's folder.
  final String baseUrl;

  /// The face shown.
  final AlbumFace face;

  /// The side of the square tile.
  final double size;

  const FaceTile({
    super.key,
    required this.client,
    required this.baseUrl,
    required this.face,
    required this.size,
  });

  String get imageUrl => "$baseUrl/${face.image.name}";

  @override
  Widget build(BuildContext context) {
    // Every face has a crop since issue #155 — a tag without a detection is
    // cut from the original by its own box — so the clipped thumbnail is only
    // what stands in for a crop that cannot be had.
    // A crop not cut yet is asked for again by the page's re-ask (issue
    // #258), see [AskAgain].
    var crop = FaceImage(client, imageUrl, face.face.index);
    return AskAgain(
      provider: crop,
      builder: (context) => Image(
        image: crop,
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        // A crop the server does not have after all: the picture and the box
        // say the same thing, so nothing is left blank.
        errorBuilder: (context, error, stack) {
          if (isImageNotReady(error)) {
            NotReadyReAsk.remember(context, crop,
                retryAfter: error is ImageNotReady ? error.retryAfter : null);
          }
          return clipped();
        },
      ),
    );
  }

  /// The photograph's thumbnail, clipped to the face's box.
  Widget clipped() {
    var info = face.face;
    var width = face.image.width > 0 ? face.image.width.toDouble() : 1.0;
    var height = face.image.height > 0 ? face.image.height.toDouble() : 1.0;
    // The same quarter-box margin the server's crop leaves, so the two kinds
    // of tile show the face at the same size.
    var span = max(info.w * 1.5 * width, info.h * 1.5 * height);
    if (span <= 0) {
      span = max(width, height);
    }
    var scale = size / span;
    var drawnWidth = width * scale;
    var drawnHeight = height * scale;
    var centerX = (info.x + info.w / 2) * drawnWidth;
    var centerY = (info.y + info.h / 2) * drawnHeight;

    return orientedBox(
      face.image.orientation,
      ClipRect(
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned(
                left: size / 2 - centerX,
                top: size / 2 - centerY,
                width: drawnWidth,
                height: drawnHeight,
                child: thumbnail(
                  client,
                  imageUrl,
                  width: drawnWidth,
                  height: drawnHeight,
                  displayHeight: drawnHeight,
                  fit: BoxFit.fill,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The members an administrator may link a person to (issue #128).
///
/// A named member who has joined and whom no person claims yet: a pending
/// invitation is nobody yet, and one member is at most one person, so a member
/// the register already holds is not offered a second time.
List<UserEntry> linkableMembers(List<UserEntry> users) => [
      for (var user in users)
        if (!user.pending && user.name.trim().isNotEmpty && user.person.isEmpty)
          user
    ];

/// Which member a person is: the administrator's chooser of issue #128.
class MemberChooser extends StatelessWidget {
  /// The members offered, see [linkableMembers].
  final List<UserEntry> members;

  const MemberChooser({super.key, required this.members});

  @override
  Widget build(BuildContext context) {
    var l10n = AppLocalizations.of(context)!;
    return AppAlertDialog(
      key: const Key("persons-member-chooser"),
      title: Text(l10n.personsLinkChooseTitle),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (members.isEmpty)
              Text(
                l10n.personsLinkNobodyFree,
                key: const Key("persons-link-nobody"),
              ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (var member in members)
                    ListTile(
                      key: Key("persons-member-${member.name}"),
                      title: Text(member.name),
                      onTap: () => Navigator.of(context).pop(member),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key("persons-member-chooser-cancel"),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
      ],
    );
  }
}

/// Who a group of faces is: one of the people of the space, or a new one.
/// The given people in the order a chooser shows them, see issue #150.
///
/// By what is written on the line — the display name of issue #146, the
/// nickname where there is one — compared ignoring case, because a reader
/// looking for a name does not know how it is capitalised. The canonical name
/// breaks a tie, so two people called the same keep a fixed order (and are
/// shown by their full label anyway, see [disambiguate]).
List<Person> byDisplayName(List<Person> people) {
  var result = [...people];
  result.sort((one, other) {
    var byShown = displayName(one)
        .toLowerCase()
        .compareTo(displayName(other).toLowerCase());
    return byShown != 0 ? byShown : one.name.compareTo(other.name);
  });
  return result;
}

/// The height of the chooser's content below which its list no longer has
/// the room to scroll by itself, see [PersonChooser] and issue #178: the
/// search field, the "New person" entry and two or three names.
const double _roomyChooserHeight = 240;

/// Who somebody is: one of the people of the register, or a new person.
///
/// The register is a [Loadable] (issue #291): a chooser opened before it
/// arrived waits for it in its list — what is typed into the search field
/// meanwhile stays and filters it once it lands — and a failed register says
/// why, with a Retry, instead of "Nobody yet". A new person is offered only
/// over a register that arrived: one created over a register that is not
/// known would be a second person of a name the space already has.
class PersonChooser extends StatefulWidget {
  /// The people offered, asked again on opening where they failed.
  final Loadable<List<Person>> people;

  /// The ids of the people not offered among them: the one being merged.
  final Set<String> excluded;

  /// What the dialog is called; the naming of a group when nothing is said.
  final String? title;

  /// One line under the title, where there is something to say.
  final String? notice;

  /// Adds a person of the given name, `null` where the server refused;
  /// absent where a new person is not offered (the merge).
  final Future<Person?> Function(String name)? onCreate;

  /// Who of them is already in the album being named, see issue #150.
  ///
  /// The ids of the people who carry a confirmed face or a suggestion of issue
  /// #127 in the album at hand. They stand in a section of their own at the
  /// top, because naming a face of a family album means one of the handful of
  /// people that album is about far more often than it means one of the
  /// hundreds the space knows.
  final Set<String> inAlbum;

  const PersonChooser({
    super.key,
    required this.people,
    this.excluded = const {},
    this.title,
    this.notice,
    this.onCreate,
    this.inAlbum = const {},
  });

  @override
  State<StatefulWidget> createState() => _PersonChooserState();
}

class _PersonChooserState extends State<PersonChooser> {
  final TextEditingController _search = TextEditingController();

  /// Which of the remaining entries the keyboard stands on, see
  /// [PickHighlight] and issue #261.
  ///
  /// Counted over both sections in the order they are shown (issue #150): the
  /// keyboard walks what is on the screen, not what the register holds. It
  /// starts on nothing — a chooser that opened with somebody highlighted would
  /// pick that person on a stray `Enter` — and it is **reset by every change
  /// of the filter**, because a highlight left on an entry the filter removed
  /// would pick somebody nobody can see.
  late final PickHighlight<Person> _highlight =
      PickHighlight<Person>(idOf: (person) => person.id)
        ..addListener(_highlightMoved);

  void _highlightMoved() => setState(() {});

  @override
  void initState() {
    super.initState();
    widget.people.addListener(_registerChanged);
    // A register that failed is asked again when a chooser is opened over it
    // — after the build, which is no time to tell the others listening.
    scheduleMicrotask(() {
      if (mounted) {
        widget.people.load().ignore();
      }
    });
  }

  @override
  void didUpdateWidget(PersonChooser oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.people, widget.people)) {
      oldWidget.people.removeListener(_registerChanged);
      widget.people.addListener(_registerChanged);
    }
  }

  void _registerChanged() => setState(() {});

  @override
  void dispose() {
    widget.people.removeListener(_registerChanged);
    _highlight.dispose();
    _search.dispose();
    super.dispose();
  }

  /// Whether the register arrived, and so whether a person may be created.
  bool get _loaded => widget.people.hasValue;

  /// The people offered, nobody while the register has not arrived.
  List<Person> get _offered => [
        for (var person in widget.people.value ?? const <Person>[])
          if (!widget.excluded.contains(person.id)) person
      ];

  /// What `Enter` does: pick the highlighted person, or create the typed one.
  ///
  /// Where nothing is highlighted and the typed text matches nobody, typing a
  /// name and pressing `Enter` is the "New person…" entry with that name —
  /// which is what somebody who has just typed a name nobody carries means.
  void _enter() {
    var highlighted = _highlight.current;
    if (highlighted != null) {
      Navigator.of(context).pop(highlighted);
      return;
    }
    if (_highlight.shown.isEmpty &&
        widget.onCreate != null &&
        // Not over a register on its way: the name may well be in it.
        _loaded &&
        _search.text.trim().isNotEmpty) {
      _create();
    }
  }

  @override
  Widget build(BuildContext context) {
    var l10n = AppLocalizations.of(context)!;
    var needle = _search.text.trim().toLowerCase();
    var shown = [
      for (var person in _offered)
        if (needle.isEmpty ||
            person.name.toLowerCase().contains(needle) ||
            person.nickname.toLowerCase().contains(needle))
          person
    ];
    // Here a person is *chosen*, so both names are said: the one they are
    // called by as the line, the one they are identified by beneath it, and
    // two people called the same are told apart by the first line already
    // (issue #146).
    var labels = disambiguate(shown);
    // In this album first, everybody else behind them, each section in the
    // order of what is written on it (issue #150).
    var here = byDisplayName(
      [
        for (var person in shown)
          if (widget.inAlbum.contains(person.id)) person
      ],
    );
    var elsewhere = byDisplayName(
      [
        for (var person in shown)
          if (!widget.inAlbum.contains(person.id)) person
      ],
    );
    // What the keyboard walks: the two sections, in the order they are drawn.
    _highlight.shown = [...here, ...elsewhere];
    // `Escape` clears a filled filter and is the dialog's own otherwise, see
    // [FilterField].
    return PickKeys<Person>(
      highlight: _highlight,
      onEnter: (_) => _enter(),
      child: _dialog(context, l10n, labels, here, elsewhere),
    );
  }

  Widget _dialog(
    BuildContext context,
    AppLocalizations l10n,
    Map<String, String> labels,
    List<Person> here,
    List<Person> elsewhere,
  ) {
    return AppAlertDialog(
      key: const Key("persons-chooser"),
      title: Text(widget.title ?? l10n.personsChooseTitle),
      content: SizedBox(
        width: 360,
        child: LayoutBuilder(builder: (context, constraints) {
          // With room, the list scrolls by itself between the search field
          // and the button. Where a phone's keyboard leaves the dialog too
          // little for that, the list would be squeezed to nothing: then the
          // whole content scrolls and the list is laid out in full, so that
          // every person stays within reach (issue #178).
          var roomy = constraints.maxHeight >= _roomyChooserHeight;
          var list = ListView(
            shrinkWrap: true,
            physics: roomy ? null : const NeverScrollableScrollPhysics(),
            children: [
              // A section with nobody in it is no section: a heading over
              // an empty list says there is something there.
              if (here.isNotEmpty && elsewhere.isNotEmpty)
                _heading(
                  context,
                  l10n.personsChooserInAlbum,
                  const Key("persons-chooser-in-album"),
                ),
              for (var person in here) _pick(context, person, labels),
              if (here.isNotEmpty && elsewhere.isNotEmpty)
                _heading(
                  context,
                  l10n.personsChooserAll,
                  const Key("persons-chooser-all"),
                ),
              for (var person in elsewhere) _pick(context, person, labels),
            ],
          );
          var column = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.notice != null) Text(widget.notice!),
              FilterField(
                fieldKey: const Key("persons-search"),
                controller: _search,
                label: l10n.personsSearchLabel,
                // A changed filter leaves the highlight nowhere, see
                // [_highlight].
                highlight: _highlight,
                onChanged: (_) => setState(() {}),
                // On a phone too: naming a face is typing a name, see
                // issue #150 — the one chooser whose field is the point.
                autofocus: true,
                onSubmitted: (_) => _enter(),
              ),
              const SizedBox(height: 8),
              if (!_loaded)
                // Waiting for the register, or saying why it failed — never
                // "Nobody yet" of a register nobody has seen.
                LoadableStatus(
                  loadable: widget.people,
                  keyPrefix: "persons-register",
                )
              else ...[
                if (_offered.isEmpty)
                  Text(l10n.personsNobodyYet, key: const Key("persons-nobody")),
                if (roomy) Flexible(child: list) else list,
              ],
              if (widget.onCreate != null)
                TextButton.icon(
                  key: const Key("persons-new-person"),
                  onPressed: _loaded ? _create : null,
                  icon: const Icon(Icons.person_add),
                  label: Text(l10n.personsNewPersonEntry),
                ),
            ],
          );
          return CrampedScroll(
            roomy: roomy,
            maxHeight: constraints.maxHeight,
            child: column,
          );
        }),
      ),
      actions: [
        TextButton(
          key: const Key("persons-chooser-cancel"),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
      ],
    );
  }

  /// One person to pick, see issue #146 for the two names.
  Widget _pick(
          BuildContext context, Person person, Map<String, String> labels) =>
      _highlight.row(
        person,
        ListTile(
          selected: _highlight.isHighlighted(person),
          selectedTileColor: PickHighlight.color(context),
          key: Key("persons-pick-${person.id}"),
          title: Text(labels[person.id] ?? displayName(person)),
          subtitle: person.nickname.trim().isEmpty
              ? null
              : Text(
                  person.name,
                  key: Key("persons-pick-name-${person.id}"),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
          onTap: () => Navigator.of(context).pop(person),
        ),
      );

  /// What a section of the chooser is called, see issue #150.
  Widget _heading(BuildContext context, String text, Key key) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: Text(
          text,
          key: key,
          style: Theme.of(context).textTheme.labelMedium,
        ),
      );

  Future<void> _create() async {
    if (!_loaded) {
      return;
    }
    var l10n = AppLocalizations.of(context)!;
    var name = await showFormDialog<String>(
      context: context,
      builder: (context) => PersonNameDialog(
        title: l10n.personsNewPersonTitle,
        initial: _search.text.trim(),
      ),
    );
    if (name == null || !mounted) {
      return;
    }
    var created = await widget.onCreate!(name);
    if (created == null || !mounted) {
      return;
    }
    Navigator.of(context).pop(created);
  }
}

/// Asks for a person's name: the new one, and the renaming of an old one.
class PersonNameDialog extends StatefulWidget {
  /// What the dialog is called.
  final String title;

  /// One line under the title, where there is something to say.
  final String? notice;

  /// What the field starts with.
  final String initial;

  const PersonNameDialog({
    super.key,
    required this.title,
    this.notice,
    this.initial = "",
  });

  @override
  State<StatefulWidget> createState() => _PersonNameDialogState();
}

class _PersonNameDialogState extends State<PersonNameDialog> {
  late final TextEditingController _name =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var l10n = AppLocalizations.of(context)!;
    return AppAlertDialog(
      key: const Key("persons-name-dialog"),
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.notice != null) Text(widget.notice!),
          TextField(
            key: const Key("persons-name"),
            controller: _name,
            autofocus: true,
            decoration: InputDecoration(labelText: l10n.personsNameLabel),
            onSubmitted: (_) => _accept(),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const Key("persons-name-cancel"),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        ElevatedButton(
          key: const Key("persons-name-ok"),
          onPressed: _accept,
          child: Text(l10n.save),
        ),
      ],
    );
  }

  void _accept() {
    var name = _name.text.trim();
    if (name.isEmpty) {
      return;
    }
    Navigator.of(context).pop(name);
  }
}
