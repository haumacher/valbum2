/// The one write of what is said about one photo (issues #80, #294, #322,
/// #327): its description, rating, visibility, turn, labels, recording
/// time, album picture, crop and poster, its move and its removal — the same
/// wherever the photo's menu was opened, the viewer's or a tile's outside a
/// mode with a selection.
///
/// A [PhotoWriter] stands for the view a photo is shown in: the album on the
/// screen ([PhotoWriter.album]), whose parts are the objects drawn, and where
/// it is written to. Every change is applied to the photo shown first and
/// then written:
///
///  * into the edit session's buffer where one is on ([PhotoWriter.buffer]),
///    written by the album's Save;
///  * otherwise at once: the view's album where it is a sidecar of its own
///    ([PhotoWriter.sidecar]), written whole — by the server into the album
///    a photo of a collection or a saved search lies in (#221, #227);
///  * or, where the view shows no sidecar of its own (a search, the copy of
///    an album an entry of the bell shows), the album the photo lies in
///    ([PhotoWriter.sourceOf]) as the caller is answered it, the change
///    applied to the photo there (#294, #296).
///
/// A write that is refused — offline, or by the server — puts the old value
/// back and says why, in the server's own words: the screen never shows what
/// the server does not hold.
library;

import 'package:flutter/material.dart' hide Orientation;

import 'action_guard.dart';
import 'album_edit.dart'
    show
        adjustRecordingTime,
        indexPictureOf,
        offsetFor,
        setPrivacyOf,
        syncIndexPictureOrientation,
        toggleRating;
import 'album_labels.dart'
    show addLabel, albumLabels, imagesOfPart, labelsOf, removeLabel;
import 'album_model.dart' show AlbumInitializer;
import 'album_view.dart'
    show
        AdjustRecordingTimeDialog,
        confirmTrashing,
        ShiftToTime,
        TimeCorrection,
        UseNameDates,
        differingNameDate;
import 'app.dart';
import 'client.dart';
import 'collections.dart' show isReference, removeReferencesFromAlbum;
import 'crop.dart' show turnImage;
import 'crop_editor.dart' show cropPhoto, imagesOfAlbum;
import 'form_dialog.dart';
import 'image_properties.dart';
import 'kept_photos.dart';
import 'l10n/app_localizations.dart';
import 'label_dialog.dart';
import 'move_view.dart' show ImageSubject, earliestTaken, moveWithPicker;
import 'photo_actions.dart' show PhotoSource, PhotoTile, photoSourceOf;
import 'resource.dart';
import 'trash_view.dart' show trashRating;

/// How a write of a [PhotoWriter] ended.
enum PhotoWrite {
  /// Written, or put into the edit session's buffer.
  done,

  /// Refused by the server, which said why.
  refused,

  /// Not sent: asked nothing, offline, or nowhere to write to.
  notSent,
}

/// The order of an album's parts and of its groups, to be put back after a
/// refused write that refiled a photo (see [PhotoWriter.adjustTime]).
class _AlbumOrder {
  final AlbumInfo album;
  final List<AlbumPart> parts;
  final List<(ImageGroup, List<ImagePart>, int)> groups;

  _AlbumOrder.of(this.album)
      : parts = [...album.parts],
        groups = [
          for (var part in album.parts)
            if (part is ImageGroup)
              (part, [...part.images], part.representative),
        ];

  void restore() {
    album.parts = parts;
    for (var (group, images, representative) in groups) {
      group.images = images;
      group.representative = representative;
    }
  }
}

/// Writes what is said about one photo of the view it stands for, see the
/// library comment. Cheap: a view makes one for every action, from what it
/// stands on at that moment.
class PhotoWriter {
  /// Where the dialogs open and a refusal is said.
  final BuildContext context;

  /// Applies a change of the photo shown and draws the view anew — the
  /// view's `setState`, or the change alone where the view is gone.
  final void Function(VoidCallback change) redraw;

  final VAlbumClient client;

  /// The album the view shows, whose parts are the photos drawn.
  final AlbumInfo album;

  /// The path of the sidecar [album] is, written whole; `null` where the
  /// view shows none of its own (a search, the copy of an album an entry of
  /// the bell shows).
  final List<String>? sidecar;

  /// The path of the folder the view stands on, from which the album a photo
  /// lies in is found, see [photoSourceOf].
  final List<String>? folder;

  /// The router, which forgets an album written elsewhere; `null` where
  /// there is none.
  final VAlbumRouterDelegate? delegate;

  /// Told of a change that went into the album's edit buffer instead of to
  /// the server; `null` where no edit session is on: then it is written at
  /// once.
  final VoidCallback? buffer;

  const PhotoWriter({
    required this.context,
    required this.redraw,
    required this.client,
    required this.album,
    required this.sidecar,
    required this.folder,
    required this.delegate,
    this.buffer,
  });

  /// The album [image] lies in, where what is said about it goes; `null`
  /// where the view does not know it.
  PhotoSource? sourceOf(ImagePart image) =>
      photoSourceOf(image, album: album, folder: folder);

  /// Whether the album [image] lies in is the sidecar the view shows, whose
  /// parts are the very objects written about — or another one, which the
  /// router must fetch anew after a write, see [forgetSource].
  bool showsSource(ImagePart image) {
    var path = sidecar;
    var self = sourceOf(image);
    return self != null &&
        path != null &&
        self.name == image.name &&
        self.folder.join("/") == path.join("/");
  }

  /// Forgets what the router holds for the album [image] lies in after a
  /// write there, unless that is the album shown (whose part was changed in
  /// place): it must show the change when it is opened next.
  void forgetSource(ImagePart image) {
    var self = sourceOf(image);
    var router = delegate;
    if (self != null && router != null && !showsSource(image)) {
      router.forgetTree(self.folder);
    }
  }

  /// Applies [change] to [image], the photo shown, and writes it where it
  /// belongs, see the library comment; [intoSource] applies it to the photo
  /// in the album it lies in, [loaded] where that was loaded already. A
  /// refusal applies [undo] and is said, keyed [refusalKey]; [onStored] is
  /// told the server's answer.
  Future<PhotoWrite> write(
    ImagePart image, {
    required VoidCallback change,
    required VoidCallback undo,
    required void Function(AlbumInfo album, ImagePart image) intoSource,
    AlbumInfo? loaded,
    Key? refusalKey,
    void Function(CreateResult stored)? onStored,
  }) async {
    var path = sidecar;
    var target = sourceOf(image);
    if (path == null && target == null) {
      // Guarded by the catalogue ([PhotoFacts.writesSource]); for the reader.
      return PhotoWrite.notSent;
    }
    redraw(change);
    var buffered = buffer;
    if (buffered != null) {
      // The album is being edited: this belongs in the same buffer as every
      // other edit, and is written when the album is saved.
      buffered();
      return PhotoWrite.done;
    }
    var refused = false;
    var written = await writeAction(
      context,
      () async {
        var stored = path != null
            ? await client.saveAlbum(path, album)
            : await client.saveAlbum(
                target!.folder,
                await _sourceWith(target, intoSource, loaded: loaded),
              );
        forgetSource(image);
        return stored;
      },
      refusalKey: refusalKey,
      onRefused: (_) => refused = true,
    );
    if (written != null) {
      onStored?.call(written.value);
      return PhotoWrite.done;
    }
    // Nothing was stored, so nothing has changed: the screen says what the
    // server holds, not what was attempted.
    redraw(undo);
    return refused ? PhotoWrite.refused : PhotoWrite.notSent;
  }

  /// The album [target] — [loaded] where it was loaded already, as the
  /// caller is answered it otherwise — with [apply] done to its photo, to be
  /// written where the view shows no sidecar of its own (#294): the server
  /// keeps whatever it did not answer this caller (#296).
  Future<AlbumInfo> _sourceWith(
    PhotoSource target,
    void Function(AlbumInfo album, ImagePart image) apply, {
    AlbumInfo? loaded,
  }) async {
    var l10n = AppLocalizations.of(context)!;
    var source = loaded ?? await loadSource(target);
    ImagePart? stored = source == null ? null : _storedIn(source, target);
    if (source == null || stored == null) {
      throw VAlbumException(l10n.noSuchImage(target.name));
    }
    apply(source, stored);
    return source;
  }

  /// The album [target] names, as the caller is answered it; `null` where
  /// the answer is no album.
  Future<AlbumInfo?> loadSource(PhotoSource target) async {
    var loaded = await client.loadResource(target.folder);
    if (loaded is! AlbumInfo) {
      return null;
    }
    AlbumInitializer().init(loaded);
    return loaded;
  }

  /// The photo [target] names in [album], `null` where it is not there.
  static ImagePart? _storedIn(AlbumInfo album, PhotoSource target) {
    ImagePart? stored;
    for (var image in imagesOfAlbum(album)) {
      if (image.name == target.name) {
        stored = image;
      }
    }
    return stored;
  }

  // --- The actions of the photo's menu. ---

  /// Rates the photo of [tile] by the button for [value] ([toggleRating]).
  /// One photo is asked nothing before it goes into the trash, except where
  /// other albums still show it, which the question says (#307).
  Future<PhotoWrite> rate(PhotoTile tile, int value) =>
      setRating(tile, toggleRating(tile.image.rating, value));

  /// Gives the photo of [tile] the [rating], toggling nothing — the keys of
  /// the viewer (issue #325). Into the trash it asks where other albums
  /// still show the photo (#307), and with [ask] — the `Delete` key — for
  /// this one photo in any case. Nothing is written where the photo has the
  /// rating already.
  Future<PhotoWrite> setRating(
    PhotoTile tile,
    int rating, {
    bool ask = false,
  }) async {
    var image = tile.image;
    if (image.rating == rating) {
      return PhotoWrite.notSent;
    }
    if (rating == trashRating && !await _confirmTrashing(image, ask: ask)) {
      return PhotoWrite.notSent;
    }
    if (!context.mounted) {
      return PhotoWrite.notSent;
    }
    var before = image.rating;
    var messenger = ScaffoldMessenger.of(context);
    var l10n = AppLocalizations.of(context)!;
    return write(
      image,
      change: () => image.rating = rating,
      undo: () => image.rating = before,
      intoSource: (_, stored) => stored.rating = rating,
      onStored: (stored) =>
          showKeptReport(messenger, keptReport(l10n, stored.kept)),
    );
  }

  /// Puts the photo of [tile] into the trash: rated as trash, see [rate];
  /// nothing where it is there already.
  Future<PhotoWrite> delete(PhotoTile tile) => tile.image.rating == trashRating
      ? Future.value(PhotoWrite.notSent)
      : rate(tile, trashRating);

  /// Asks before [image] goes into the trash where other albums still show
  /// it (#307), the album's question; nothing otherwise — but with [ask],
  /// the question of one photo ([confirmTrashing]).
  Future<bool> _confirmTrashing(ImagePart image, {bool ask = false}) async {
    var path = sidecar;
    var target = sourceOf(image);
    if (isReference(image) || image.missing) {
      return !ask || await confirmTrashing(context, 1, always: true);
    }
    var kept = path != null
        ? await keptOnDelete(context, client, path, [image.name])
        : target != null
            ? await keptOnDelete(context, client, target.folder, [target.name])
            : const <KeptPhoto>[];
    if (!context.mounted) {
      return false;
    }
    var l10n = AppLocalizations.of(context)!;
    var question = keptQuestion(l10n, kept, 1);
    if (question == null) {
      return !ask || await confirmTrashing(context, 1, always: true);
    }
    return confirmKeeping(context,
        question: question, confirm: l10n.moveToTrash);
  }

  /// Sets who sees the photo of [tile], a group as a whole ([setPrivacyOf]).
  Future<PhotoWrite> setPrivacy(PhotoTile tile, int level) {
    var shown = tile.part;
    var before = {
      for (var image in imagesOfPart(shown)) image: image.privacy,
    };
    return write(
      tile.image,
      change: () => setPrivacyOf(shown, level),
      undo: () => before.forEach((image, was) => image.privacy = was),
      intoSource: (_, stored) => setPrivacyOf(stored.group ?? stored, level),
    );
  }

  /// Turns the photo of [tile] by [operation], the crop and the album
  /// picture's frame carried along (#115, #212).
  Future<PhotoWrite> turn(
    PhotoTile tile,
    Orientation Function(Orientation) operation,
  ) {
    var image = tile.image;
    var orientation = image.orientation;
    var crop = image.crop;
    var shown = showsSource(image);
    var cover = album.indexPicture?.orientation;
    return write(
      image,
      change: () {
        turnImage(image, operation(image.orientation));
        if (shown) {
          syncIndexPictureOrientation(album, image);
        }
      },
      undo: () {
        image.orientation = orientation;
        image.crop = crop;
        var picture = album.indexPicture;
        if (picture != null && cover != null && shown) {
          picture.orientation = cover;
        }
      },
      intoSource: (source, stored) {
        turnImage(stored, operation(stored.orientation));
        syncIndexPictureOrientation(source, stored);
      },
    );
  }

  /// Makes the photo of [tile] the picture of the album it lies in: of the
  /// view's album where that is a sidecar of its own, of the album it lies
  /// in otherwise. The listing above, which shows the album by its picture,
  /// is fetched anew.
  Future<PhotoWrite> useAsAlbumPicture(PhotoTile tile) async {
    var image = tile.image;
    var path = sidecar;
    var before = album.indexPicture;
    var written = await write(
      image,
      change: () {
        if (path != null) {
          album.indexPicture = indexPictureOf(image);
        }
      },
      undo: () {
        if (path != null) {
          album.indexPicture = before;
        }
      },
      intoSource: (source, stored) =>
          source.indexPicture = indexPictureOf(stored),
    );
    var router = delegate;
    if (written == PhotoWrite.done &&
        buffer == null &&
        router != null &&
        path != null &&
        path.isNotEmpty) {
      router.forget(path.sublist(0, path.length - 1));
    }
    return written;
  }

  /// The labels offered for [image]: those of the album it lies in — the
  /// view's own where it is a sidecar, the album loaded otherwise, which is
  /// answered beside them to be written without asking again
  /// ([write]'s `loaded`). `null` where it could not be loaded, which was
  /// said.
  Future<(List<String>, AlbumInfo?)?> labelsFor(ImagePart image) async {
    var target = sourceOf(image);
    if (sidecar != null || target == null) {
      return ([for (var entry in albumLabels(album.parts)) entry.label], null);
    }
    var answer = await writeAction(context, () => loadSource(target));
    if (answer == null || !context.mounted) {
      return null;
    }
    var loaded = answer.value;
    return (
      [for (var entry in albumLabels(loaded?.parts ?? const [])) entry.label],
      loaded,
    );
  }

  /// Gives the photo of [tile] labels or takes them off it (#213), offered
  /// the labels of the album it lies in ([labelsFor]).
  Future<PhotoWrite> label(PhotoTile tile) async {
    var image = tile.image;
    var offered = await labelsFor(image);
    if (offered == null || !context.mounted) {
      return PhotoWrite.notSent;
    }
    var (labels, loaded) = offered;
    var changes = await askLabels(context, labels: labels, parts: [image]);
    if (changes == null || changes.isEmpty || !context.mounted) {
      return PhotoWrite.notSent;
    }
    var before = [...image.labels];
    void apply(ImagePart into) => changes.forEach((label, carry) =>
        carry ? addLabel([into], label) : removeLabel([into], label));
    return write(
      image,
      change: () => apply(image),
      undo: () => image.labels = before,
      intoSource: (_, stored) => apply(stored),
      loaded: loaded,
    );
  }

  /// Corrects the recording time of the photo of [tile] (#77, #102): the
  /// album's dialog for the one photo. The photo is filed where its new date
  /// belongs in the album it lies in.
  Future<PhotoWrite> adjustTime(PhotoTile tile) async {
    var image = tile.image;
    var l10n = AppLocalizations.of(context)!;
    var answer = await showFormDialog<TimeCorrection>(
      context: context,
      builder: (context) =>
          AdjustRecordingTimeDialog(reference: image, images: [image]),
    );
    if (answer == null || !context.mounted) {
      return PhotoWrite.notSent;
    }
    var offset = switch (answer) {
      UseNameDates() => switch (differingNameDate(image)) {
          var named? => offsetFor(image, named),
          null => null,
        },
      ShiftToTime(corrected: var corrected) => offsetFor(image, corrected),
    };
    if (offset == null || offset == Duration.zero || image.date == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.nothingToAdjust)),
      );
      return PhotoWrite.notSent;
    }
    var shown = sidecar != null;
    var snapshot = _AlbumOrder.of(album);
    var date = image.date;
    return write(
      image,
      change: () {
        if (shown) {
          adjustRecordingTime(album, Set.identity()..add(image), offset);
          AlbumInitializer().init(album);
        } else {
          image.date += offset.inMilliseconds;
        }
      },
      undo: () {
        image.date = date;
        if (shown) {
          snapshot.restore();
          AlbumInitializer().init(album);
        }
      },
      intoSource: (source, stored) =>
          adjustRecordingTime(source, Set.identity()..add(stored), offset),
    );
  }

  /// Opens the properties of [image] (issues #122, #323): reading, with
  /// "Edit" where [mayEdit], or editing from the start where
  /// [startEditing]. The description, the place caption and the labels
  /// entered are written together — the labels offered and written are those
  /// of the album the photo lies in ([labelsFor]). A refused write opens the
  /// dialog again, editing, holding everything that was entered ([initial]):
  /// a retry costs no typing. [showLabels] is `false` for the visitor of a
  /// link, who is answered none.
  Future<PhotoWrite> editProperties(
    ImagePart image, {
    bool mayEdit = true,
    bool startEditing = false,
    bool showLabels = true,
    ImagePropertiesResult? initial,
  }) async {
    var labels = const <String>[];
    AlbumInfo? loaded;
    // The labels the photo carries where it lies: the loaded album's, which
    // a photo shown elsewhere may not say.
    var carried = labelsOf(image);
    if (mayEdit) {
      var offered = await labelsFor(image);
      if (!context.mounted) {
        return PhotoWrite.notSent;
      }
      if (offered == null) {
        // Not loaded, which was said: what the photo is is still shown.
        if (startEditing || initial != null) {
          return PhotoWrite.notSent;
        }
        mayEdit = false;
      } else {
        (labels, loaded) = offered;
        var target = sourceOf(image);
        var stored =
            loaded == null || target == null ? null : _storedIn(loaded, target);
        if (stored != null) {
          carried = labelsOf(stored);
        }
      }
    }
    var answer = await showImageProperties(
      context,
      image,
      initialDescription: initial?.description,
      initialPlaceCaption: initial?.placeCaption,
      initialLabels: initial?.labels ?? carried,
      albumLabels: labels,
      mayEdit: mayEdit,
      startEditing: mayEdit && (startEditing || initial != null),
      showLabels: showLabels,
    );
    // What the dialog started from; the labels are written by what changed
    // against it.
    var base = ImagePart(
      comment: image.comment,
      placeCaption: image.placeCaption,
      labels: [for (var label in carried) LabelName(name: label)],
    );
    if (answer == null || !context.mounted || !answer.changes(base)) {
      return PhotoWrite.notSent;
    }
    var before = image.labels;
    var written = await write(
      image,
      change: () => answer.applyTo(image, shown: base),
      undo: () {
        image.comment = base.comment;
        image.placeCaption = base.placeCaption;
        image.labels = before;
      },
      intoSource: (_, stored) => answer.applyTo(stored, shown: base),
      loaded: loaded,
      refusalKey: const Key("image-description-failed"),
    );
    if (written == PhotoWrite.refused && context.mounted) {
      return editProperties(
        image,
        showLabels: showLabels,
        initial: answer,
      );
    }
    return written;
  }

  /// Opens the crop editor on [image], drawn from [imageUrl], and writes what
  /// it answers at once into the album the photo lies in (#212, #294) — a
  /// crop has its own request and never goes into the buffer. Answers
  /// whether anything changed.
  Future<bool> crop(ImagePart image, {required String imageUrl}) async {
    var target = sourceOf(image);
    if (target == null) {
      return false;
    }
    var changed = await cropPhoto(
      context,
      client: client,
      albumPath: target.folder,
      name: target.name,
      imageUrl: imageUrl,
      image: image,
      // The album picture is the album's whose answer it is.
      album: showsSource(image) ? album : null,
    );
    if (changed) {
      forgetSource(image);
    }
    return changed;
  }

  /// Writes the moment [millis] as the poster of the video [image], `0`
  /// taking it away, at once (#285). What the server stored is put into the
  /// part, and into the album picture's moment where the video is the
  /// album's picture. Answers whether it was written.
  Future<bool> storePoster(ImagePart image, int millis) async {
    var target = sourceOf(image);
    if (target == null) {
      return false;
    }
    // The album picture is the album's whose answer it is.
    var shown = showsSource(image) ? album : null;
    var written = await writeAction(
      context,
      () => client.posterVideo(target.folder, target.name, millis),
      refusalKey: const Key("poster-failed"),
    );
    if (written == null) {
      return false;
    }
    var answer = written.value;
    VideoPoster? stored = millis > 0 ? VideoPoster(millis: millis) : null;
    ThumbnailInfo? cover;
    if (answer != null) {
      for (var answered in imagesOfAlbum(answer)) {
        if (answered.name == target.name) {
          stored = answered.poster;
        }
      }
      cover = answer.indexPicture;
    }
    redraw(() {
      image.poster = stored;
      if (shown != null && cover != null && cover.image == image.name) {
        shown.indexPicture = cover;
      }
    });
    // A video found elsewhere has its poster in its own album (#221, #294).
    forgetSource(image);
    return true;
  }

  /// Moves the photo of [tile] out of the album it lies in, at once (#322):
  /// the folder picker of the album's move ([moveWithPicker]); a reference
  /// moves as a reference (#307), a group with its alternatives. [onMoved]
  /// is told once it moved.
  Future<void> move(PhotoTile tile, {required VoidCallback onMoved}) async {
    var image = tile.image;
    var path = sidecar;
    var target = sourceOf(image);
    List<String> from;
    String name;
    if (path != null) {
      from = path;
      name = image.name;
    } else if (target != null) {
      from = target.folder;
      name = target.name;
    } else {
      return;
    }
    await moveWithPicker(
      context: context,
      client: client,
      source: from,
      names: [name],
      subject: const ImageSubject(1),
      delegate: delegate,
      // An album created in the picker is dated by the photo that goes into
      // it (#114); the photo covers an album made for it (#273).
      takenOn: earliestTaken([image]),
      cover: name,
      onMoved: onMoved,
    );
  }

  /// Takes the reference [image] out of the sidecar the view shows, after
  /// asking (#307); the photo stays in its own album. Answers whether it was
  /// taken out.
  Future<bool> removeReference(ImagePart image) async {
    var path = sidecar;
    if (path == null) {
      return false;
    }
    return removeReferencesFromAlbum(
      context: context,
      client: client,
      path: path,
      names: [image.name],
    );
  }
}
