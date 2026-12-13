/// The one catalogue of what can be done with a photo of a grid (issue
/// #290): every surface showing tiles — the album in its view, edit and
/// select modes, a saved search, the search view, the view of an
/// entry of the bell, the inbox — and the viewer choose which of these actions
/// they present and how (a tile's menu, a toolbar, a selection bar), but take
/// the decision whether an action is there, its words and what it does from
/// here.
///
/// An action has two predicates: [PhotoAction.appliesTo] asks the photo
/// (a file that cannot be read has no picture to turn or crop, a reference
/// whose photo is gone has nothing to open), [PhotoAction.allowedFor] the
/// view it is shown in ([PhotoFacts]: which view, which mode, the rights, the
/// session). What it does is the surface's own operation, reached through
/// [PhotoActionHost], which every surface implements for the actions it can
/// be allowed. An action either works on the selection
/// ([PhotoAction.onSelection], in a mode that has one) or on the one photo
/// whose tile was asked.
///
/// The photo's menu ([photoMenuEntries], issue #322) is the one menu of a
/// photo — the ⋮ of the edit tile, the secondary click on any tile, the ⋮ of
/// the viewer: the actions that apply and are allowed, in the order and the
/// groups of [photoActionGroups], an entry under the key `<prefix>-<id>` the
/// surface has always given its entries, a row ([PhotoAction.isRow]) its
/// buttons under `<prefix>-<id>-<choice>`. What concerns photos is in the
/// photo's menu, what concerns the album in the album's.
library;

import 'package:flutter/material.dart' hide Orientation;

import 'album_edit.dart'
    show
        OrientationOps,
        isActiveRating,
        privacyMembers,
        privacyOf,
        privacyPrivate,
        privacyPublic,
        selectSameCameraLabel;
import 'album_view.dart' show privacyControlIcon, selectSameCameraIcon;
import 'app.dart';
import 'broken.dart';
import 'collections.dart';
import 'crop.dart' show posterMillisOf;
import 'l10n/app_localizations.dart';
import 'menu_rows.dart';
import 'move_view.dart' show ImageSubject;
import 'resource.dart';
import 'rights.dart';
import 'routes.dart';
import 'search_query.dart';

/// The views a photo of a grid is shown in.
///
/// A collection is an album (issue #307): it is shown as one, its references
/// beside the files of other albums alike.
enum PhotoView {
  /// An album: its files, and its references to photos of other albums
  /// (#221, #307).
  album,

  /// A saved search (#227).
  savedSearch,

  /// The unsaved results of the search view (#243).
  search,

  /// The photographs of an entry of the bell (#268).
  news,

  /// An inbox, always selecting, writing at once (#136, #160).
  inbox,

  /// The viewer of one photo.
  viewer,
}

/// What a tap on a tile of the view means, see [PhotoFacts.mode].
enum PhotoMode {
  /// A tap opens the viewer.
  view,

  /// The album's edit mode: a tap selects, edits go into the buffer.
  edit,

  /// The select mode (#209), or the inbox: a tap selects.
  select,
}

/// Whether "Add to album (as reference)…" may be asked of photographs of a
/// folder, the rule of the server (`ImageServlet.collect`): never through a
/// share link, and otherwise by a signed-in member of the space or whoever
/// may contribute to the folder the photographs are taken from. Whether the
/// album chosen takes them is the picker's question (`contribute` on the
/// target).
bool mayCollectFrom({
  required bool shareLink,
  required bool signedIn,
  required Rights rights,
}) =>
    !shareLink && (signedIn || rights.mayContribute);

/// Where a photo lies (issue #294): the album whose sidecar holds what is
/// written about it, and the name of its file there.
@immutable
class PhotoSource {
  /// The path of the album, in the coordinates of the view (`~owner/…` where
  /// the view reaches into another space).
  final List<String> folder;

  /// The name of the photo's file in [folder].
  final String name;

  const PhotoSource(this.folder, this.name);

  @override
  bool operator ==(Object other) =>
      other is PhotoSource &&
      other.name == name &&
      other.folder.join("/") == folder.join("/");

  @override
  int get hashCode => Object.hash(folder.join("/"), name);

  @override
  String toString() => "${folder.join("/")}/$name";
}

/// The album the photo [image] of the view showing [album] at [folder] lies
/// in, the one rule of where the viewer writes (issue #294) — the rule of the
/// server, which writes a crop, a poster or a face asked through a reference
/// or a search into the photo's own album, under the rights of that album
/// (#292). A description of a reference is the album's own (#307): it is
/// written with the album shown, see [isReference].
///
///  * A photo found by a search or referenced by an album names its album
///    itself ([ImagePart.ref], answered to a member alone): that album, in
///    the space the view stands in, and the file's own name there.
///  * Without that name such a photo has no album the app could write to —
///    nobody is told where it lies who could write there.
///  * Every other photo — of an album, of an inbox, of the copy of an album
///    an entry of the bell shows — lies in [folder] under its own name.
///
/// `null` where nothing is known: no folder, or no reference.
PhotoSource? photoSourceOf(
  ImagePart image, {
  AlbumInfo? album,
  List<String>? folder,
}) {
  var ref = image.ref;
  if (ref != null && ref.path.isNotEmpty) {
    var segments = ref.path.split("/");
    var space = folder != null && spaceOwnerOf(folder) != null
        ? [folder.first]
        : const <String>[];
    return PhotoSource(
      [...space, ...segments.sublist(0, segments.length - 1)],
      segments.last,
    );
  }
  var kind = album?.kind;
  if (kind == AlbumKind.collection || kind == AlbumKind.search) {
    return null;
  }
  return folder == null ? null : PhotoSource(folder, image.name);
}

/// What a view says about itself to the catalogue, see [PhotoAction.allowedFor].
@immutable
class PhotoFacts {
  /// The view the photos are shown in.
  final PhotoView view;

  /// What a tap on a tile means there.
  final PhotoMode mode;

  /// The rights on the folder shown, as offered to this caller.
  final Rights rights;

  /// Whether the server named the caller: a signed-in member of the space.
  final bool signedIn;

  /// Whether the view is seen through a share link.
  final bool shareLink;

  /// Whether the view is a "view as" preview, on which nothing is done.
  final bool previewing;

  /// Whether the view offers its select mode (#209), its own rule.
  final bool maySelect;

  /// Whether the view offers its edit mode, its own rule.
  final bool mayEnterEdit;

  /// Whether the view knows the album the photo of the menu lies in
  /// ([photoSourceOf]), where what is done to the photo outside a mode with
  /// a selection is written at once (issues #294, #327): set by the viewer
  /// for the photo shown, by a grid in its view mode for the photo of the
  /// tile asked ([PhotoActionHost.photoFactsOn]). [rights] are the rights on
  /// that album — the album's own where the photo lies in the album shown,
  /// and otherwise those of a member (the only caller told where a photo
  /// lies), which are the same in every folder of the space.
  final bool knowsSource;

  /// Whether the view shows a sidecar of its own — an album, a collection,
  /// a saved search — out of which a reference is taken; not the answer of
  /// a search, nor the copy of an album an entry of the bell shows.
  final bool showsSidecar;

  /// Whether the space looks for faces, so that faces can be named (#147).
  final bool findsFaces;

  /// Whether the photo lies in an inbox, which keeps no description (#136).
  final bool inInbox;

  /// Whether the space has content search on (issue #257), so that "More
  /// like this" can be asked: `?type=auth` says it, see
  /// `CallerInfo.contentOf`.
  final bool searchesContent;

  const PhotoFacts({
    required this.view,
    required this.mode,
    required this.rights,
    this.signedIn = false,
    this.shareLink = false,
    this.previewing = false,
    this.maySelect = false,
    this.mayEnterEdit = false,
    this.knowsSource = false,
    this.showsSidecar = false,
    this.findsFaces = false,
    this.inInbox = false,
    this.searchesContent = false,
  });

  /// Whether the caller may search the space: a member, or an editor of the
  /// folder, never through a link — the rule of the search icon of a
  /// folder's app bar (issue #243) and of the server (members only).
  bool get maySearch => !shareLink && (signedIn || rights.mayEdit);

  /// Whether the actions on several photos act on the selection: in a mode
  /// that has one.
  bool get onSelection => mode != PhotoMode.view;

  /// Whether the photographs shown lie in other albums: a search, saved or
  /// not. An album's references lie elsewhere one by one, see [isReference].
  bool get showsOtherAlbums =>
      view == PhotoView.savedSearch || view == PhotoView.search;

  /// Whether the sidecar of the folder may be written: `edit`, no link.
  bool get mayWrite => rights.mayEdit && !shareLink;

  /// Whether photographs may be taken out of an inbox: `edit` or
  /// `contribute`, no link (#135).
  bool get mayTakeOut => (rights.mayEdit || rights.mayContribute) && !shareLink;

  /// See [mayCollectFrom].
  bool get mayCollect => mayCollectFrom(
        shareLink: shareLink,
        signedIn: signedIn,
        rights: rights,
      );

  /// Whether the edits of a tile's tools are allowed: the album's edit mode,
  /// or an inbox to whoever may write it.
  bool get edits =>
      (mode == PhotoMode.edit && view != PhotoView.inbox) ||
      (view == PhotoView.inbox && mayWrite);

  /// Whether what is done to the one photo of the menu is written into the
  /// album it lies in, at once (issues #294, #327): wherever the view shows
  /// one photo's menu outside a mode with a selection — the viewer, a tile
  /// of an album in its view mode, of a saved search, of the search, of an
  /// entry of the bell —, knows that album ([knowsSource]) and may write
  /// it. In the viewer whether or not the album's edit session is on: the
  /// session decides only where the change goes, see `photo_writer.dart`.
  bool get writesSource => mode == PhotoMode.view && knowsSource && mayWrite;

  /// Whether the properties dialog may change the photo's description and
  /// labels (#323) — offers "Edit", or opens editing from the edit tile —
  /// rather than only showing what the photo is: outside a mode with a
  /// selection whoever [writesSource], in the edit mode of a grid always;
  /// never in an inbox (#136).
  bool get editsProperties => mode == PhotoMode.view
      ? writesSource && !inInbox
      : mode == PhotoMode.edit && view != PhotoView.inbox;
}

/// The tile a menu was opened on: the part it stands for (a group or one
/// photo) and the photo it shows.
@immutable
class PhotoTile {
  final AbstractImage part;
  final ImagePart image;

  const PhotoTile(this.part, this.image);
}

/// What a surface does for the actions of the catalogue, see the library
/// comment. An operation a surface is never allowed (by its [photoFacts])
/// is never called; the defaults say so where it would be.
abstract mixin class PhotoActionHost {
  /// The context the actions open their dialogs in.
  BuildContext get photoContext;

  /// What the view says about itself.
  PhotoFacts get photoFacts;

  /// What the view says about itself for the menu of the photo of [tile]:
  /// [photoFacts], and where the view knows it, the album that photo lies in
  /// ([PhotoFacts.knowsSource], issue #327).
  PhotoFacts photoFactsOn(PhotoTile tile) => photoFacts;

  /// How many photos an action on the selection acts on, asked by its label.
  int get actedOnCount;

  /// The router, for "Show in album".
  VAlbumRouterDelegate? get photoDelegate;

  /// The album the photo of [tile] lies in, in the coordinates of the view
  /// ([photoSourceOf]): where "Show in album" goes (issue #301); `null` where
  /// the view does not know it.
  PhotoSource? sourceOfPhoto(PhotoTile tile) => null;

  /// What an operation never called answers, see the class comment.
  Never _unsupported() => throw UnimplementedError();

  void openPhoto(PhotoTile tile) => _unsupported();

  void selectPhoto(PhotoTile tile) => _unsupported();

  void editPhoto(PhotoTile tile) => _unsupported();

  Future<void> movePhotos(PhotoTile tile) => _unsupported();

  Future<void> deletePhotos(PhotoTile tile) => _unsupported();

  Future<void> labelPhotos(PhotoTile tile) => _unsupported();

  Future<void> collectPhotos(PhotoTile? tile) => _unsupported();

  Future<void> removeReferences(PhotoTile tile) => _unsupported();

  Future<void> downloadPhotos(PhotoTile? tile) => _unsupported();

  Future<void> adjustPhotoTime(PhotoTile tile) => _unsupported();

  Future<void> showPhotoProperties(PhotoTile tile) => _unsupported();

  Future<void> cropPhotoOf(PhotoTile tile) => _unsupported();

  Future<void> usePhotoAsPoster(PhotoTile tile) => _unsupported();

  Future<void> resetPhotoPoster(PhotoTile tile) => _unsupported();

  Future<void> namePersonsOf(PhotoTile tile) => _unsupported();

  /// Rates by the button for [value] ([toggleRating]): the selection where
  /// the mode has one and [tile] is part of it, the photo alone otherwise
  /// ([ratingTargets]); several asked first before they go into the trash.
  Future<void> ratePhotos(PhotoTile tile, int value) => _unsupported();

  /// Sets the visibility [level], on the photos [ratePhotos] would rate.
  Future<void> setPhotoPrivacy(PhotoTile tile, int level) => _unsupported();

  /// Turns by [operation], the photos [ratePhotos] would rate.
  Future<void> turnPhotos(
    PhotoTile tile,
    Orientation Function(Orientation) operation,
  ) =>
      _unsupported();

  /// Makes the photo of [tile] the picture of the album it lies in.
  Future<void> usePhotoAsAlbumPicture(PhotoTile tile) => _unsupported();

  /// Adds every photo of the camera of [tile] to the selection (#78, #274).
  Future<void> selectSameCameraAs(PhotoTile tile) => _unsupported();
}

/// One button of a row of the photo's menu ([PhotoAction.isRow]).
@immutable
class PhotoChoice {
  /// The last part of its key, `<prefix>-<action>-<name>`.
  final String name;

  final IconData icon;

  final String Function(AppLocalizations l10n) _tooltip;

  final bool Function(PhotoTile tile) _active;

  final Future<void> Function(PhotoActionHost host, PhotoTile tile) _run;

  const PhotoChoice._(
    this.name,
    this.icon, {
    required String Function(AppLocalizations l10n) tooltip,
    required bool Function(PhotoTile tile) active,
    required Future<void> Function(PhotoActionHost host, PhotoTile tile) run,
  })  : _tooltip = tooltip,
        _active = active,
        _run = run;

  /// What the button is called, its tooltip.
  String tooltip(AppLocalizations l10n) => _tooltip(l10n);

  /// Whether it is the choice the photo of [tile] stands at.
  bool activeOn(PhotoTile tile) => _active(tile);

  /// Does it, for [tile].
  Future<void> run(PhotoActionHost host, PhotoTile tile) => _run(host, tile);
}

/// One action of the catalogue, see the library comment.
class PhotoAction {
  /// The name of the action, the last part of its menu entry's key.
  final String id;

  /// Its icon, where a surface shows one.
  final IconData icon;

  /// Whether it acts on the selection in a mode that has one; otherwise on
  /// the photo of the tile alone.
  final bool onSelection;

  final String Function(AppLocalizations l10n, PhotoFacts facts, int count)
      _label;

  final bool Function(ImagePart image) _applies;

  final bool Function(PhotoFacts facts) _allowed;

  final Future<void> Function(PhotoActionHost host, PhotoTile tile) _run;

  final bool Function(ImagePart image, PhotoFacts facts) _fits;

  /// The buttons of a row, `null` for an entry.
  final List<PhotoChoice>? choices;

  /// The icon and the words where they follow the photo, see [iconOf].
  final IconData Function(ImagePart image)? _iconOf;

  final String Function(AppLocalizations l10n, ImagePart image)? _labelOf;

  static bool _always(ImagePart image, PhotoFacts facts) => true;

  static Future<void> _none(PhotoActionHost host, PhotoTile tile) async {}

  static String _unlabeled(AppLocalizations l10n, PhotoFacts facts, int n) =>
      "";

  const PhotoAction._({
    required this.id,
    required this.icon,
    required this.onSelection,
    required String Function(AppLocalizations, PhotoFacts, int) label,
    required bool Function(ImagePart) applies,
    required bool Function(PhotoFacts) allowed,
    required Future<void> Function(PhotoActionHost, PhotoTile) run,
    bool Function(ImagePart, PhotoFacts) fits = _always,
    this.choices,
    IconData Function(ImagePart image)? iconOf,
    String Function(AppLocalizations l10n, ImagePart image)? labelOf,
  })  : _label = label,
        _applies = applies,
        _allowed = allowed,
        _run = run,
        _fits = fits,
        _iconOf = iconOf,
        _labelOf = labelOf;

  /// Whether the action is a row of buttons ([choices]) rather than an entry.
  bool get isRow => choices != null;

  /// Its icon on the tile of [image].
  IconData iconOf(ImagePart image) => _iconOf?.call(image) ?? icon;

  /// Its words on the tile of [image], for [count] photos acted on.
  String labelOn(
    AppLocalizations l10n,
    PhotoFacts facts,
    int count,
    ImagePart image,
  ) =>
      _labelOf?.call(l10n, image) ?? _label(l10n, facts, count);

  /// Whether the action means something for [image].
  bool appliesTo(ImagePart image) => _applies(image);

  /// Whether the view described by [facts] offers the action; never on a
  /// "view as" preview.
  bool allowedFor(PhotoFacts facts) => !facts.previewing && _allowed(facts);

  /// Whether a tile showing [image] in the view of [facts] offers it: the
  /// action applies to the photo, the view allows it, and — for the few
  /// actions that ask both — the photo fits the view.
  bool offeredOn(ImagePart image, PhotoFacts facts) =>
      appliesTo(image) && allowedFor(facts) && _fits(image, facts);

  /// The words of the entry, for [count] photos acted on.
  String label(AppLocalizations l10n, PhotoFacts facts, int count) =>
      _label(l10n, facts, count);

  /// Does it, for the tile [tile].
  Future<void> run(PhotoActionHost host, PhotoTile tile) => _run(host, tile);

  /// The key of its entry in a menu of the surface keyed by [prefix].
  Key keyIn(String prefix) => Key("$prefix-$id");

  // --- The catalogue. ---

  /// Opens the viewer on the photo.
  static final PhotoAction open = PhotoAction._(
    id: "open",
    icon: Icons.open_in_full,
    onSelection: false,
    label: (l10n, _, __) => l10n.open,
    applies: (image) => !image.missing,
    // The viewer shows the photo already.
    allowed: (facts) =>
        facts.mode != PhotoMode.edit && facts.view != PhotoView.viewer,
    run: (host, tile) async => host.openPhoto(tile),
  );

  /// Enters the select mode with the photo selected (#209, #243).
  static final PhotoAction select = PhotoAction._(
    id: "select",
    icon: Icons.check_circle_outline,
    onSelection: false,
    label: (l10n, _, __) => l10n.select,
    applies: (_) => true,
    allowed: (facts) => facts.mode == PhotoMode.view && facts.maySelect,
    run: (host, tile) async => host.selectPhoto(tile),
  );

  /// Enters the edit mode with the photo selected.
  static final PhotoAction edit = PhotoAction._(
    id: "edit",
    icon: Icons.edit,
    onSelection: false,
    label: (l10n, _, __) => l10n.tileEditAction,
    applies: (_) => true,
    allowed: (facts) => facts.mode == PhotoMode.view && facts.mayEnterEdit,
    run: (host, tile) async => host.editPhoto(tile),
  );

  /// Moves the selection into another album (#47, #121) — a reference moves
  /// as a reference (#307); never the selection of a search, whose photos lie
  /// elsewhere. Outside a mode with a selection the photo of the menu moves
  /// out of the album it lies in, at once (#322, #327).
  static final PhotoAction move = PhotoAction._(
    id: "move",
    icon: Icons.drive_file_move,
    onSelection: true,
    label: (l10n, _, count) =>
        l10n.moveSubjectTo(ImageSubject(count).asked(l10n)),
    applies: (_) => true,
    allowed: (facts) => facts.view == PhotoView.inbox
        ? facts.mayTakeOut
        : (facts.view == PhotoView.album && facts.mode == PhotoMode.edit) ||
            facts.writesSource,
    run: (host, tile) => host.movePhotos(tile),
  );

  /// Puts the selection into the trash (#152, #160): rated as trash by an
  /// editor, into the trash folder by a contributor of an inbox. Never in a
  /// search, which has no trash of its own, and never a reference, whose
  /// photo is put into the trash of its own album: a reference is removed
  /// from the album ([removeReference], #307). Outside a mode with a
  /// selection the photo of the menu is rated as trash in the album it lies
  /// in (#322, #327).
  static final PhotoAction delete = PhotoAction._(
    id: "delete",
    icon: Icons.delete_outline,
    onSelection: true,
    label: (l10n, _, count) =>
        l10n.deleteSubjectAction(ImageSubject(count).asked(l10n)),
    applies: (image) => !image.missing && !isReference(image),
    allowed: (facts) => facts.view == PhotoView.inbox
        ? facts.mayTakeOut
        : (facts.view == PhotoView.album && facts.mode == PhotoMode.edit) ||
            facts.writesSource,
    run: (host, tile) => host.deletePhotos(tile),
  );

  /// Labels the selection (#213), into the edit buffer; outside a mode with a
  /// selection the photo of the menu, in the album it lies in (#322, #327).
  /// An inbox keeps no label.
  static final PhotoAction labels = PhotoAction._(
    id: "label",
    icon: Icons.label_outline,
    onSelection: true,
    label: (l10n, _, __) => l10n.labelSelectionAction,
    applies: (_) => true,
    allowed: (facts) =>
        (facts.mode == PhotoMode.edit && facts.view != PhotoView.inbox) ||
        (facts.writesSource && !facts.inInbox),
    run: (host, tile) => host.labelPhotos(tile),
  );

  /// Adds the selection, or the photo, to another album as a reference (#221,
  /// #307), see [mayCollectFrom].
  static final PhotoAction collect = PhotoAction._(
    id: "collect",
    icon: Icons.add_link,
    onSelection: true,
    label: (l10n, facts, count) => facts.onSelection
        ? l10n.addCountToAlbumAsReference(count)
        : l10n.addToAlbumAsReference,
    applies: (image) => image.hasPicture,
    // The viewer collects from the album the photo lies in (#294).
    allowed: (facts) =>
        (facts.view != PhotoView.viewer || facts.knowsSource) &&
        facts.mayCollect,
    run: (host, tile) => host.collectPhotos(tile),
  );

  /// Takes the references of the selection out of the album (#221, #307):
  /// the photos stay in their own albums. Offered on a reference, where
  /// [delete] is not; outside a mode with a selection on the reference of
  /// the menu (#322, #327).
  static final PhotoAction removeReference = PhotoAction._(
    id: "remove-from-collection",
    icon: Icons.link_off,
    onSelection: true,
    label: (l10n, _, __) => l10n.removeReference,
    applies: (image) => isReference(image),
    // Out of the sidecar shown, which holds it.
    allowed: (facts) =>
        (facts.view == PhotoView.album && facts.mode == PhotoMode.edit) ||
        (facts.writesSource && facts.showsSidecar),
    run: (host, tile) => host.removeReferences(tile),
  );

  /// Downloads the originals of the selection, or of the photo (#164, #209).
  static final PhotoAction download = PhotoAction._(
    id: "download",
    icon: Icons.download,
    onSelection: true,
    label: (l10n, facts, count) =>
        facts.onSelection ? l10n.downloadSelection(count) : l10n.viewerDownload,
    applies: (image) => !image.missing,
    allowed: (facts) => facts.rights.mayDownload,
    run: (host, tile) => host.downloadPhotos(tile),
  );

  /// Opens the album the photo lies in, with the photo in view and marked
  /// (#289): for a reference or a photo of a search, whose source the server
  /// names to a member alone ([ImagePart.ref]) — whoever is not told where it
  /// lies is not offered the way there.
  static final PhotoAction showInAlbum = PhotoAction._(
    id: "show-in-album",
    icon: Icons.photo_album_outlined,
    onSelection: false,
    label: (l10n, _, __) => l10n.showInAlbum,
    applies: (image) => !image.missing && sourceFolderOf(image) != null,
    allowed: (facts) =>
        !facts.shareLink &&
        (facts.showsOtherAlbums ||
            facts.view == PhotoView.viewer ||
            facts.view == PhotoView.album),
    run: (host, tile) async {
      var delegate = host.photoDelegate;
      var source = host.sourceOfPhoto(tile);
      if (delegate != null && source != null) {
        showPhotoInAlbum(delegate, source);
      }
    },
  );

  /// Shows what the photo is (#122), to everybody; its description and
  /// labels are edited there where [PhotoFacts.editsProperties] (#294, #323).
  static final PhotoAction properties = PhotoAction._(
    id: "properties",
    icon: Icons.notes,
    onSelection: false,
    label: (l10n, _, __) => l10n.imageProperties,
    applies: (image) => !image.missing,
    allowed: (_) => true,
    run: (host, tile) => host.showPhotoProperties(tile),
  );

  /// Opens the search with the photo as its query (issue #257): the photos
  /// that look like it, the most similar first. A read, so offered to every
  /// member who may search, view-only ones too — where the space has content
  /// search on, and the view knows where the photo lies (the viewer from
  /// the album it lies in, a tile of a search or a collection by the path
  /// the server answers a member).
  static final PhotoAction moreLikeThis = PhotoAction._(
    id: "more-like-this",
    icon: Icons.image_search,
    onSelection: false,
    label: (l10n, _, __) => l10n.moreLikeThis,
    applies: (image) => !image.missing && image.hasPicture,
    allowed: (facts) =>
        facts.searchesContent &&
        facts.maySearch &&
        (facts.view != PhotoView.viewer || facts.knowsSource),
    // A photo shown where it does not lie is compared with where the server
    // says it lies, to a member alone.
    fits: (image, facts) =>
        !facts.showsOtherAlbums || sourceFolderOf(image) != null,
    run: (host, tile) async {
      var delegate = host.photoDelegate;
      var source = host.sourceOfPhoto(tile);
      if (delegate != null && source != null) {
        searchLikePhoto(delegate, source);
      }
    },
  );

  /// Corrects the recording time of the selection (#77), outside a mode with
  /// a selection of the photo of the menu (#322, #327); a file that cannot
  /// be read has none (#253).
  static final PhotoAction time = PhotoAction._(
    id: "time",
    icon: Icons.more_time,
    onSelection: true,
    label: (l10n, _, __) => l10n.adjustRecordingTimeAction,
    applies: (image) => image.hasPicture,
    allowed: (facts) => facts.edits || facts.writesSource,
    run: (host, tile) => host.adjustPhotoTime(tile),
  );

  /// Crops the photo, whatever is selected (#212): on a tile in the edit
  /// mode, and wherever the view [PhotoFacts.writesSource] (#294, #327).
  static final PhotoAction crop = PhotoAction._(
    id: "crop",
    icon: Icons.crop,
    onSelection: false,
    label: (l10n, _, __) => l10n.cropMenu,
    applies: (image) => image.kind == ImageKind.image && image.hasPicture,
    allowed: (facts) => facts.edits || facts.writesSource,
    run: (host, tile) => host.cropPhotoOf(tile),
  );

  // --- The rows (issue #322). ---

  /// Rates the photos: very good, good, poor, trash, the rating standing
  /// highlighted, a tap on it resetting to unrated ([toggleRating]).
  static final PhotoAction rate = PhotoAction._(
    id: "rate",
    icon: Icons.star,
    onSelection: true,
    label: _unlabeled,
    applies: (image) => !image.missing,
    allowed: (facts) => facts.edits || facts.writesSource,
    run: _none,
    choices: [
      for (var (name, icon, value) in [
        ("very-good", Icons.star, 2),
        ("good", Icons.add, 1),
        ("poor", Icons.remove, -1),
        ("trash", Icons.delete, -2),
      ])
        PhotoChoice._(
          name,
          icon,
          tooltip: (l10n) => switch (value) {
            2 => l10n.ratingVeryGood,
            1 => l10n.ratingGood,
            -1 => l10n.ratingPoor,
            _ => l10n.ratingTrash,
          },
          active: (tile) => isActiveRating(tile.image.rating, value),
          run: (host, tile) => host.ratePhotos(tile, value),
        ),
    ],
  );

  /// Sets who sees the photos (#46): everybody, the members, the owner.
  static final PhotoAction privacy = PhotoAction._(
    id: "privacy",
    icon: Icons.public,
    onSelection: true,
    label: _unlabeled,
    applies: (image) => !image.missing,
    allowed: (facts) => facts.edits || facts.writesSource,
    run: _none,
    choices: [
      for (var (name, level) in [
        ("public", privacyPublic),
        ("members", privacyMembers),
        ("private", privacyPrivate),
      ])
        PhotoChoice._(
          name,
          privacyControlIcon(level),
          tooltip: (l10n) => switch (level) {
            privacyPublic => l10n.privacyPublicName,
            privacyMembers => l10n.privacyMembersName,
            _ => l10n.privacyPrivateName,
          },
          active: (tile) => privacyOf(tile.part) == level,
          run: (host, tile) => host.setPhotoPrivacy(tile, level),
        ),
    ],
  );

  /// Turns the photos: left, flipped, right; a file that cannot be read has
  /// no picture to turn (#253).
  static final PhotoAction turn = PhotoAction._(
    id: "turn",
    icon: Icons.rotate_right,
    onSelection: true,
    label: _unlabeled,
    applies: (image) => image.hasPicture,
    allowed: (facts) => facts.edits || facts.writesSource,
    run: _none,
    choices: [
      PhotoChoice._(
        "left",
        Icons.rotate_left,
        tooltip: (l10n) => l10n.turnLeft,
        active: (_) => false,
        run: (host, tile) => host.turnPhotos(tile, OrientationOps.rotL),
      ),
      PhotoChoice._(
        "flip",
        Icons.swap_vert,
        tooltip: (l10n) => l10n.flipVertically,
        active: (_) => false,
        run: (host, tile) => host.turnPhotos(tile, OrientationOps.flipV),
      ),
      PhotoChoice._(
        "right",
        Icons.rotate_right,
        tooltip: (l10n) => l10n.turnRight,
        active: (_) => false,
        run: (host, tile) => host.turnPhotos(tile, OrientationOps.rotR),
      ),
    ],
  );

  /// Makes the photo the picture of the album it lies in, the one standing
  /// for it in the listing above: on a tile of the edit mode, and wherever
  /// the view [PhotoFacts.writesSource]. An inbox has none.
  static final PhotoAction albumPicture = PhotoAction._(
    id: "album-picture",
    icon: Icons.photo_album,
    onSelection: false,
    label: (l10n, _, __) => l10n.useAsAlbumPicture,
    applies: (image) => image.hasPicture,
    allowed: (facts) =>
        (facts.mode == PhotoMode.edit && facts.view != PhotoView.inbox) ||
        (facts.writesSource && !facts.inInbox),
    run: (host, tile) => host.usePhotoAsAlbumPicture(tile),
  );

  /// Adds every photo of the photo's camera to the selection (#78, #274) —
  /// where there is a selection to add to.
  static final PhotoAction sameCamera = PhotoAction._(
    id: "same-camera",
    icon: Icons.photo_camera,
    onSelection: false,
    label: (l10n, _, __) => l10n.selectAllFromCamera,
    applies: (image) => image.hasPicture,
    allowed: (facts) =>
        facts.mode != PhotoMode.view && facts.view != PhotoView.viewer,
    run: (host, tile) => host.selectSameCameraAs(tile),
    iconOf: selectSameCameraIcon,
    labelOf: selectSameCameraLabel,
  );

  // --- What concerns the picture on the screen (issue #327). ---

  /// Makes the moment the player shows the poster of the video (#285): the
  /// viewer's alone — a thumbnail has no player, and so no moment.
  static final PhotoAction usePoster = PhotoAction._(
    id: "use-as-poster",
    icon: Icons.photo_size_select_actual_outlined,
    onSelection: false,
    label: (l10n, _, __) => l10n.posterUse,
    applies: (image) => image.kind != ImageKind.image && image.hasPicture,
    allowed: (facts) => facts.view == PhotoView.viewer && facts.writesSource,
    run: (host, tile) => host.usePhotoAsPoster(tile),
  );

  /// Takes the chosen poster of the video away (#285).
  static final PhotoAction resetPoster = PhotoAction._(
    id: "reset-poster",
    icon: Icons.restart_alt,
    onSelection: false,
    label: (l10n, _, __) => l10n.posterReset,
    applies: (image) =>
        image.kind != ImageKind.image &&
        image.hasPicture &&
        posterMillisOf(image) > 0,
    allowed: (facts) => facts.writesSource,
    run: (host, tile) => host.resetPhotoPoster(tile),
  );

  /// Names the faces of the photo (#147), in the album it lies in (#294): on
  /// the faces drawn over the photo in the viewer, which a tile opens on it
  /// in that mode (#327).
  static final PhotoAction namePersons = PhotoAction._(
    id: "edit-persons",
    icon: Icons.people_outline,
    onSelection: false,
    label: (l10n, _, __) => l10n.viewerEditPersons,
    applies: (image) => image.kind == ImageKind.image && image.hasPicture,
    allowed: (facts) => facts.writesSource && facts.findsFaces,
    run: (host, tile) => host.namePersonsOf(tile),
  );
}

/// The actions of the photo's menu in their groups, in their order (issue
/// #322): the rows; the ways into the viewer and the modes; what is done to
/// the photo; where it goes; what it leads to. A divider stands between two
/// groups.
final List<List<PhotoAction>> photoActionGroups = [
  [PhotoAction.rate, PhotoAction.privacy, PhotoAction.turn],
  [PhotoAction.open, PhotoAction.select, PhotoAction.edit],
  [
    PhotoAction.crop,
    PhotoAction.properties,
    PhotoAction.time,
    PhotoAction.labels,
    PhotoAction.albumPicture,
    PhotoAction.namePersons,
    PhotoAction.usePoster,
    PhotoAction.resetPoster,
  ],
  [
    PhotoAction.move,
    PhotoAction.collect,
    PhotoAction.removeReference,
    PhotoAction.download,
    PhotoAction.delete,
  ],
  [PhotoAction.sameCamera, PhotoAction.showInAlbum, PhotoAction.moreLikeThis],
];

/// Every action of the catalogue, in the order the photo's menu lists them.
final List<PhotoAction> photoActions = [
  for (var group in photoActionGroups) ...group,
];

/// The entries of the menu of the photo of [tile] of [host] (issue #322):
/// the actions it offers — [PhotoAction.offeredOn] its photo, or [offers]
/// where the surface asks more — in the order and the groups of
/// [photoActionGroups], each acting on the selection where the mode has one
/// (the caller has made the tile part of it beforehand), on the photo alone
/// otherwise. An entry is keyed [entryKey] (`<keyPrefix>-<id>` by default),
/// a button of a row `<keyPrefix>-<id>-<choice>`; [after] adds the
/// surface's own entries behind an action (the viewer's raw file behind the
/// download).
List<PopupMenuEntry<void Function(BuildContext)>> photoMenuEntries({
  required PhotoActionHost host,
  required PhotoTile tile,
  required String keyPrefix,
  Key Function(PhotoAction action)? entryKey,
  bool Function(PhotoAction action)? offers,
  List<PopupMenuEntry<void Function(BuildContext)>> Function(
    PhotoAction action,
  )? after,
}) {
  var context = host.photoContext;
  var facts = host.photoFactsOn(tile);
  var l10n = AppLocalizations.of(context)!;
  var count = host.actedOnCount;
  var image = tile.image;
  var result = <PopupMenuEntry<void Function(BuildContext)>>[];
  for (var group in photoActionGroups) {
    var entries = <PopupMenuEntry<void Function(BuildContext)>>[
      for (var action in group)
        if (offers?.call(action) ?? action.offeredOn(image, facts)) ...[
          if (action.choices case var choices?)
            MenuButtonRow(
              key: Key("$keyPrefix-${action.id}"),
              buttons: [
                for (var choice in choices)
                  MenuRowButton(
                    key: Key("$keyPrefix-${action.id}-${choice.name}"),
                    icon: choice.icon,
                    tooltip: choice.tooltip(l10n),
                    active: choice.activeOn(tile),
                    action: (_) => choice.run(host, tile),
                  ),
              ],
            )
          else
            PopupMenuItem<void Function(BuildContext)>(
              key: entryKey?.call(action) ?? action.keyIn(keyPrefix),
              value: (_) => action.run(host, tile),
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: Icon(action.iconOf(image), color: Colors.blueAccent),
                  ),
                  Flexible(
                    child: Text(
                      action.labelOn(
                        l10n,
                        facts,
                        action.onSelection && facts.onSelection ? count : 1,
                        image,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ...?after?.call(action),
        ],
    ];
    if (entries.isEmpty) {
      continue;
    }
    if (result.isNotEmpty) {
      result.add(const PopupMenuDivider());
    }
    result.addAll(entries);
  }
  return result;
}

/// Shows [entries] — a photo's menu, see [photoMenuEntries] — in the context
/// of [host], at [anchor] (the pointer, `position & Size.zero`, or the ⋮
/// button that opened it), and runs what is chosen.
Future<void> showPhotoMenuAt({
  required BuildContext context,
  required List<PopupMenuEntry<void Function(BuildContext)>> entries,
  required Rect anchor,
}) async {
  if (entries.isEmpty) {
    return;
  }
  var overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  var chosen = await showMenu<void Function(BuildContext)>(
    context: context,
    position: RelativeRect.fromRect(anchor, Offset.zero & overlay.size),
    items: entries,
  );
  if (chosen == null || !context.mounted) {
    return;
  }
  chosen(context);
}

/// The menu of the photo of the tile [tile] of [host], at [anchor] (issues
/// #156, #222, #243, #290, #322), see [photoMenuEntries].
Future<void> showPhotoMenu({
  required PhotoActionHost host,
  required PhotoTile tile,
  required Rect anchor,
  required String keyPrefix,
}) =>
    showPhotoMenuAt(
      context: host.photoContext,
      entries: photoMenuEntries(host: host, tile: tile, keyPrefix: keyPrefix),
      anchor: anchor,
    );

/// The rectangle [context]'s widget covers on the screen: where the menu its
/// button opens is anchored.
Rect globalRectOf(BuildContext context) {
  var box = context.findRenderObject() as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// Opens the album [source] names — where a photo lies, [photoSourceOf] —
/// with the photo brought into view and marked, see
/// [VAlbumRouterDelegate.markIn] (issue #289); in the space the view stands
/// in, its `~owner` prefix kept (issue #301).
void showPhotoInAlbum(VAlbumRouterDelegate delegate, PhotoSource source) {
  delegate.markIn(source.folder, source.name);
  delegate.go(ListingOrAlbumRoute(source.folder));
}

/// Opens the search of the whole space [source] lies in with that photo as
/// its query — "More like this" of issue #257 — unordered by date: the
/// photos that look most like it first, the photo itself not among them.
void searchLikePhoto(VAlbumRouterDelegate delegate, PhotoSource source) {
  var space = spaceOwnerOf(source.folder) != null
      ? [source.folder.first]
      : const <String>[];
  var path = [...source.folder.sublist(space.length), source.name].join("/");
  var criteria = SearchCriteria(similar: path);
  // The album it was asked from stays beneath the search and is where the
  // way back leads, as for a search widened from it (issue #259).
  var here = delegate.route;
  if (here is! SearchRoute &&
      !here.fromSearch &&
      here.albumPath.join("/") != space.join("/")) {
    delegate.searchSession(space).origin = [...here.albumPath];
  }
  delegate.go(SearchRoute(space, query: criteria.toAddress()));
}

/// The gestures of every photo tile (issue #290): what a tap means is the
/// mode's ([onTap]); a long press is the mode's switch or toggle where
/// [onLongPress] is given, and otherwise opens the menu; a secondary click
/// always opens the menu ([onMenu], at the pointer).
class PhotoTileGestures extends StatelessWidget {
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final void Function(Offset globalPosition)? onMenu;
  final HitTestBehavior? behavior;
  final Widget child;

  const PhotoTileGestures({
    super.key,
    required this.onTap,
    required this.onLongPress,
    required this.onMenu,
    this.behavior,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    var menu = onMenu;
    return GestureDetector(
      behavior: behavior,
      onTap: onTap,
      onLongPress: onLongPress,
      onLongPressStart: onLongPress == null && menu != null
          ? (details) => menu(details.globalPosition)
          : null,
      onSecondaryTapUp:
          menu == null ? null : (details) => menu(details.globalPosition),
      child: child,
    );
  }
}
