/// The one dialog showing what an image is and editing its description,
/// see issue #122.
///
/// There were two: the album tile's tool composed the description field with
/// the file name, the recording time and the camera, while the viewer's
/// description button composed the same field with the attribution alone — two
/// call sites building one thing by hand, which is why they had drifted apart.
/// The composition lives here now, and both open it: the location line of
/// issue #112 was added here once and is thereby in both places.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import 'album_labels.dart'
    show addLabel, carriesLabel, labelsOf, normalizedLabel, removeLabel;
import 'album_view.dart' show TextInputDialog;
import 'dialog_style.dart';
import 'form_dialog.dart';
import 'attribution.dart';
import 'caller.dart';
import 'collections.dart';
import 'l10n/app_localizations.dart';
import 'label_dialog.dart' show LabelChoice;
import 'resource.dart';

/// How the recording time is spelled in the details block.
final DateFormat imagePropertyTimeFormat = DateFormat("yyyy-MM-dd HH:mm:ss");

/// One read-only line of the details block, addressed by [key].
///
/// Selectable, so that a file name can be copied out of the dialog. The style
/// is the one the dialog puts around its details block.
Widget imagePropertyLine(Key key, String text) =>
    SelectableText(text, key: key);

/// What the album knows about [image] and does not edit here.
///
/// Each line only where there is something to say: the name the file carries
/// (issue #103), the recording time it is sorted by — the sidecar's, which the
/// adjustment of issue #77 may have corrected — the camera that took it
/// (issue #78), the raw file shot beside it (issue #191) and, where the file
/// said so, where it was taken (issue #112).
///
/// [mapUrl] is the template of the space, which the location line opens; an
/// empty one is [defaultMapUrl], so a caller that has no server to ask still
/// gets a map.
List<Widget> imagePropertyLines(
  AppLocalizations l10n,
  ImagePart image, {
  String mapUrl = "",
}) =>
    [
      imagePropertyLine(
        const Key("property-file"),
        l10n.propertyFile(image.name),
      ),
      if (image.date != 0)
        imagePropertyLine(
          const Key("property-time"),
          l10n.propertyTaken(
            imagePropertyTimeFormat.format(
              DateTime.fromMillisecondsSinceEpoch(image.date),
            ),
          ),
        ),
      // Where a reference or a photograph of a search lies (#221, #307).
      if (sourceFolderLabel(image) != null)
        imagePropertyLine(
          const Key("property-source"),
          l10n.propertySource(sourceFolderLabel(image)!),
        ),
      if (image.camera.isNotEmpty)
        imagePropertyLine(
          const Key("property-camera"),
          l10n.propertyCamera(image.camera),
        ),
      // The raw shot beside the photograph, which is the same photograph
      // (issue #191).
      if (image.raw.isNotEmpty)
        imagePropertyLine(
          const Key("property-raw"),
          l10n.propertyRaw(image.raw),
        ),
      // Where it was taken: the place the server named (issue #234) with the
      // map a tap away; the coordinates and the map from a server that names
      // none.
      if (hasPosition(image.location) && hasPlaceLine(image.places))
        ImagePlaceLine(
          image.places!,
          image.location!,
          mapUrl: mapUrl.isEmpty ? defaultMapUrl : mapUrl,
        )
      else if (hasPosition(image.location))
        ImageLocationLine(
          image.location!,
          mapUrl: mapUrl.isEmpty ? defaultMapUrl : mapUrl,
        ),
    ];

/// Whether [places] has anything to show: tags, or the sentence why there are
/// none yet.
bool hasPlaceLine(PlaceInfo? places) =>
    places != null && (places.tags.isNotEmpty || places.pending.isNotEmpty);

/// Whether the server named the place of [image]: a position, and the names
/// of the places it lies in (issue #234) — not the sentence why there are
/// none yet.
bool hasNamedPlace(ImagePart image) =>
    hasPosition(image.location) &&
    image.places != null &&
    placeLineText(image.places!.tags).isNotEmpty;

/// Whether [image] shows its place as its caption where it has no
/// description: its own word ([ImagePart.placeCaption]) where it said one,
/// else its album's ([AlbumInfo.placeCaption]), where nothing said means
/// shown.
///
/// [album] is `null` where the image is shown without one; it is then shown
/// as an album that said nothing shows it.
bool placeCaptionShown(ImagePart image, AlbumInfo? album) =>
    switch (image.placeCaption) {
      PlaceCaption.shown => true,
      PlaceCaption.hidden => false,
      PlaceCaption.unset => album?.placeCaption != PlaceCaption.hidden,
    };

/// What is written under a picture, see [captionOf].
class ImageCaption {
  /// The text: the description, or the [placeLineText] of the place.
  final String text;

  /// Whether [text] is the place and not a description: the viewer then puts
  /// the map marker behind it.
  final bool isPlace;

  const ImageCaption(this.text, {this.isPlace = false});
}

/// The caption of [image] in [album], `null` where there is none.
///
/// The one rule every display of a picture follows — the caption under the
/// viewer's picture and the tooltip of the album's tile: the description
/// where there is one; else, where the place is shown as caption
/// ([placeCaptionShown]) and the server named it ([hasNamedPlace]), the
/// place line; else nothing.
ImageCaption? captionOf(ImagePart image, AlbumInfo? album) {
  if (image.comment.trim().isNotEmpty) {
    return ImageCaption(image.comment);
  }
  if (placeCaptionShown(image, album) && hasNamedPlace(image)) {
    return ImageCaption(placeLineText(image.places!.tags), isPlace: true);
  }
  return null;
}

/// The place line of [tags], from the most specific name to the country.
///
/// Three groups, separated by a middle dot, each only where it has a name:
///
///  1. the named feature close by (a palace, a park, a lake);
///  2. the part of town and the town — or, where the photo lies in no town,
///     the most local administrative division GeoNames knows there;
///  3. the state (the first administrative level) and the country.
///
/// Within a group the names are separated by a comma, and a name already said
/// is not repeated (Berlin the city and Berlin the state are "Berlin ·
/// Germany"). The divisions between the town and the state (district,
/// county) are left out: they are what a person would not say.
///
/// `Karlsruhe Schloss · Innenstadt, Karlsruhe · Baden-Württemberg, Germany`
///
/// What a search answers of a photograph ([ImagePart.partial], issue #243)
/// carries exactly the tags this reads — of each kind the first with a name,
/// of the town's fallbacks the first there is — with name and kind alone:
/// `PhotoSearch.placeLine` on the server is tied to this function, and the
/// two change together.
String placeLineText(List<PlaceTag> tags) {
  String? of(PlaceKind kind) {
    for (var tag in tags) {
      if (tag.kind == kind && tag.name.isNotEmpty) {
        return tag.name;
      }
    }
    return null;
  }

  var local = of(PlaceKind.place) ??
      of(PlaceKind.adm4) ??
      of(PlaceKind.adm3) ??
      of(PlaceKind.adm2);
  var groups = [
    [of(PlaceKind.feature)],
    [of(PlaceKind.district), local],
    [of(PlaceKind.adm1), of(PlaceKind.country)],
  ];
  var said = <String>{};
  var parts = <String>[];
  for (var group in groups) {
    var names = <String>[];
    for (var name in group) {
      if (name != null && said.add(name.toLowerCase())) {
        names.add(name);
      }
    }
    if (names.isNotEmpty) {
      parts.add(names.join(", "));
    }
  }
  return parts.join(" · ");
}

/// Where a photo was taken, as a place: the [placeLineText] of its tags, or
/// the server's sentence why there are none yet (shown as it stands, like
/// every server message), followed by the marker opening the position on the
/// map (issue #234). The coordinates themselves are not shown: the place says
/// where, the map shows where exactly.
class ImagePlaceLine extends StatelessWidget {
  /// What the server said about the place.
  final PlaceInfo places;

  /// Where the photo was taken.
  final GeoLocation location;

  /// The template of the space, see [mapUrlFor].
  final String mapUrl;

  const ImagePlaceLine(
    this.places,
    this.location, {
    super.key,
    this.mapUrl = "",
  });

  /// Opens the map of [location], doing nothing where nothing can show it.
  Future<void> open() => openMap(mapUrl, location);

  @override
  Widget build(BuildContext context) {
    var l10n = AppLocalizations.of(context)!;
    var pending = places.tags.isEmpty;
    var text = pending
        ? places.pending
        : l10n.propertyPlace(placeLineText(places.tags));
    return Row(
      key: const Key("property-place"),
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SelectableText(
            text,
            key:
                Key(pending ? "property-place-pending" : "property-place-text"),
          ),
        ),
        IconButton(
          key: const Key("property-place-map"),
          icon: const Icon(mapMarkerIcon),
          iconSize: 18,
          visualDensity: VisualDensity.compact,
          tooltip: l10n.showOnMap,
          onPressed: open,
        ),
      ],
    );
  }
}

/// The icon of the button opening a position on the map: the map marker, the
/// inverted drop every map draws, on the place line and the coordinates line
/// alike.
const IconData mapMarkerIcon = Icons.location_on;

/// Opens [location] on the map [mapUrl] names, see [mapUrlFor], with whatever
/// the device shows maps with — a browser opens a tab, a phone its map
/// application.
Future<void> openMap(String mapUrl, GeoLocation location) async {
  var url = Uri.parse(mapUrlFor(mapUrl, location));
  await launchUrl(url, mode: LaunchMode.externalApplication);
}

/// Whether [location] names a place at all, see issue #161.
///
/// A pair of zeroes is what a camera with geotagging on and no fix writes;
/// the server no longer answers it, but an older server stored and still
/// answers it, and "0.000000, 0.000000" is no place anybody was.
bool hasPosition(GeoLocation? location) =>
    location != null && (location.latitude != 0 || location.longitude != 0);

/// How many decimals a coordinate is spelled with.
///
/// Six of them are about ten centimetres at the equator — finer than any
/// camera knows where it stood, and coarse enough to read at a glance.
const int mapCoordinateDecimals = 6;

/// One coordinate as the location line spells it.
///
/// A dot as the decimal separator and no thousands separator, **whatever the
/// locale of the device** (issue #112): this number is read by a map, not by a
/// person alone, and `48,123456` is a different number to every map there is.
/// So this does not go through [NumberFormat], which would spell a German
/// device's comma.
String mapCoordinate(double value) =>
    value.toStringAsFixed(mapCoordinateDecimals);

/// Where [location] is on a map, as the template [mapUrl] spells it.
///
/// `{lat}` and `{lon}` are substituted with the decimal degrees, each of them
/// a [mapCoordinate]; a template may name either of them as often as it likes,
/// as OpenStreetMap's does.
String mapUrlFor(String mapUrl, GeoLocation location) =>
    (mapUrl.isEmpty ? defaultMapUrl : mapUrl)
        .replaceAll("{lat}", mapCoordinate(location.latitude))
        .replaceAll("{lon}", mapCoordinate(location.longitude));

/// What the location line reads, the coordinates and nothing else.
String mapLocationText(AppLocalizations l10n, GeoLocation location) =>
    l10n.propertyLocation(
      mapCoordinate(location.latitude),
      mapCoordinate(location.longitude),
    );

/// Where a photo was taken: the coordinates, and a tap opening them on a map.
///
/// The text is selectable like every other line of the block, so the numbers
/// can be copied out of the dialog; the button beside it hands [mapUrlFor] to
/// whatever the device shows maps with — a browser opens a tab, a phone its
/// map application.
class ImageLocationLine extends StatelessWidget {
  /// Where the photo was taken.
  final GeoLocation location;

  /// The template of the space, see [mapUrlFor].
  final String mapUrl;

  const ImageLocationLine(this.location, {super.key, this.mapUrl = ""});

  /// Opens the map of [location], doing nothing where nothing can show it.
  Future<void> open() => openMap(mapUrl, location);

  @override
  Widget build(BuildContext context) {
    var l10n = AppLocalizations.of(context)!;
    return Row(
      key: const Key("property-location"),
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: SelectableText(mapLocationText(l10n, location))),
        IconButton(
          key: const Key("property-location-map"),
          icon: const Icon(mapMarkerIcon),
          iconSize: 18,
          visualDensity: VisualDensity.compact,
          tooltip: l10n.showOnMap,
          onPressed: open,
        ),
      ],
    );
  }
}

/// What the [ImagePropertiesDialog] answers after editing: the description,
/// whether the place stands in for a missing one, and the labels.
class ImagePropertiesResult {
  /// The description as typed.
  final String description;

  /// The picture's own word on its place caption, see [ImagePart.placeCaption].
  final PlaceCaption placeCaption;

  /// Every label the photo carries afterwards, see [ImagePart.labels]
  /// (issue #323): those it carried and are still ticked in their order,
  /// then those ticked anew.
  final List<String> labels;

  const ImagePropertiesResult(
    this.description,
    this.placeCaption, {
    this.labels = const [],
  });

  /// What [image] holds now.
  ImagePropertiesResult.of(ImagePart image)
      : this(image.comment, image.placeCaption, labels: labelsOf(image));

  /// The labels [image] carries and this does not.
  List<String> removedFrom(ImagePart image) => [
        for (var label in labelsOf(image))
          if (!labels.contains(label)) label,
      ];

  /// The labels this carries and [image] does not.
  List<String> addedTo(ImagePart image) => [
        for (var label in labels)
          if (!carriesLabel(image, label)) label,
      ];

  /// Whether this says anything else than [image] holds.
  bool changes(ImagePart image) =>
      description != image.comment ||
      placeCaption != image.placeCaption ||
      removedFrom(image).isNotEmpty ||
      addedTo(image).isNotEmpty;

  /// Writes this into [image]: the description and the place caption as
  /// they stand, the labels by what changed against [shown] — the photo the
  /// dialog was opened on, [image] itself by default —, so that a label the
  /// photo where it lies carries and the shown one does not stays untouched.
  void applyTo(ImagePart image, {ImagePart? shown}) {
    var from = shown ?? image;
    var removed = removedFrom(from);
    var added = addedTo(from);
    image.comment = description;
    image.placeCaption = placeCaption;
    for (var label in removed) {
      removeLabel([image], label);
    }
    for (var label in added) {
      addLabel([image], label);
    }
  }
}

/// The properties of one image, in two states (issue #323).
///
/// **Reading** ([Key] `image-properties-read-only`): the details block, the
/// description, the labels of the photo as chips, the attribution note; OK,
/// and "Edit" where [mayEdit]. **Editing**: the description field, — where
/// the server named the image's place — whether that place stands in as
/// caption where there is no description, the labels of the album to tick
/// and a field for a new one, the details and the note; Cancel and Save.
///
/// "Edit" switches the open dialog from reading to editing in place: the
/// state ([ImagePropertiesDialogState.editing]) changes, nothing closes, and
/// [onEditing] is told, so that the route's barrier becomes deaf.
///
/// Answers an [ImagePropertiesResult] from editing, `null` when it was
/// cancelled or only read. What is done with the answer is the caller's own
/// business, see `PhotoWriter.editProperties`.
class ImagePropertiesDialog extends StatefulWidget {
  /// The image the dialog shows and whose description it edits.
  final ImagePart image;

  /// The text the field starts with, the image's own description by default.
  ///
  /// The text of a refused write is handed back in, so that a retry costs no
  /// typing.
  final String? initial;

  /// The place caption the choice starts with, the image's own by default;
  /// handed back in with [initial].
  final PlaceCaption? initialPlaceCaption;

  /// The labels ticked when editing starts, the image's own by default;
  /// handed back in with [initial].
  final List<String>? initialLabels;

  /// The labels of the album the photo lies in, offered to tick.
  final List<String> albumLabels;

  /// Whether the photo may be changed here: "Edit" is offered.
  ///
  /// Never for an image lying in an **inbox**, see issue #136: an inbox is a
  /// heap of photographs waiting to be sorted, and what is written about a
  /// photograph is written in the album it ends up in.
  final bool mayEdit;

  /// Whether the dialog opens editing; only where [mayEdit].
  final bool startEditing;

  /// Whether the labels of the photo are shown while reading: never to the
  /// visitor of a link, who is answered none.
  final bool showLabels;

  /// Told when "Edit" switched the dialog to editing.
  final VoidCallback? onEditing;

  const ImagePropertiesDialog(
    this.image, {
    super.key,
    this.initial,
    this.initialPlaceCaption,
    this.initialLabels,
    this.albumLabels = const [],
    this.mayEdit = false,
    this.startEditing = false,
    this.showLabels = true,
    this.onEditing,
  }) : assert(!startEditing || mayEdit);

  @override
  State<ImagePropertiesDialog> createState() => ImagePropertiesDialogState();
}

class ImagePropertiesDialogState extends State<ImagePropertiesDialog> {
  /// Whether the dialog edits, rather than shows.
  late bool editing = widget.startEditing && widget.mayEdit;

  /// The description being typed.
  late final TextEditingController description =
      TextEditingController(text: widget.initial ?? image.comment);

  /// The place caption being chosen.
  late PlaceCaption placeCaption =
      widget.initialPlaceCaption ?? widget.image.placeCaption;

  /// The labels offered: the album's, those the photo carries besides, and
  /// those typed here.
  late final List<String> offered = [
    for (var label in {
      ...widget.albumLabels,
      ...labelsOf(image),
      ...?widget.initialLabels,
    })
      label,
  ];

  /// The labels ticked.
  late final Set<String> ticked = {
    ...(widget.initialLabels ?? labelsOf(image)),
  };

  /// The name of a new label being typed.
  final TextEditingController typed = TextEditingController();

  ImagePart get image => widget.image;

  @override
  void dispose() {
    description.dispose();
    typed.dispose();
    super.dispose();
  }

  /// Switches to editing, in place.
  void edit() {
    setState(() => editing = true);
    widget.onEditing?.call();
  }

  void _toggle(String label) => setState(() {
        if (!ticked.remove(label)) {
          ticked.add(label);
        }
      });

  /// Adds the label [typed], ticked; answers whether there was one.
  bool _takeTyped() {
    var label = normalizedLabel(typed.text);
    if (label.isEmpty) {
      return false;
    }
    if (!offered.contains(label)) {
      offered.add(label);
    }
    ticked.add(label);
    typed.clear();
    return true;
  }

  void _addTyped() => setState(_takeTyped);

  /// What Save answers: a label typed and not yet added is meant to be
  /// added.
  ImagePropertiesResult answer(String text) {
    _takeTyped();
    var carried = labelsOf(image);
    return ImagePropertiesResult(
      text,
      placeCaption,
      labels: [
        for (var label in carried)
          if (ticked.contains(label)) label,
        for (var label in offered)
          if (ticked.contains(label) && !carried.contains(label)) label,
      ],
    );
  }

  @override
  Widget build(BuildContext context) =>
      editing ? _editor(context) : _reader(context);

  /// The caption of the labels, in both states.
  Widget _labelsCaption(BuildContext context, AppLocalizations l10n) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Text(
          l10n.imagePropertiesLabels,
          style: Theme.of(context).textTheme.labelLarge,
        ),
      );

  /// What the dialog shows where nothing is edited: the same lines, the
  /// description and the labels, no field.
  Widget _reader(BuildContext context) {
    var l10n = AppLocalizations.of(context)!;
    var note = attributionShown(l10n, image);
    var labels = widget.showLabels ? labelsOf(image) : const <String>[];
    return AppAlertDialog(
      key: const Key("image-properties-read-only"),
      title: Text(l10n.imageProperties),
      content: SingleChildScrollView(
        child: DefaultTextStyle.merge(
          style: Theme.of(context).textTheme.bodySmall,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Column(
                key: const Key("properties-details"),
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: imagePropertyLines(
                  l10n,
                  image,
                  mapUrl: CallerInfo.mapUrlOf(context),
                ),
              ),
              if (image.comment.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: SelectableText(
                    image.comment,
                    key: const Key("properties-description"),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              if (labels.isNotEmpty) ...[
                _labelsCaption(context, l10n),
                Wrap(
                  key: const Key("properties-labels"),
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (var label in labels)
                      Chip(
                        key: Key("properties-label-$label"),
                        label: Text(label),
                      ),
                  ],
                ),
              ],
              if (note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    note,
                    key: const Key("properties-contributor"),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.mayEdit)
          TextButton(
            key: const Key("image-properties-edit"),
            onPressed: edit,
            child: Text(l10n.imagePropertiesEdit),
          ),
        TextButton(
          key: const Key("image-properties-ok"),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.ok),
        ),
      ],
    );
  }

  Widget _editor(BuildContext context) {
    var l10n = AppLocalizations.of(context)!;
    return TextInputDialog(
      key: const Key("image-properties-editing"),
      title: l10n.imageProperties,
      label: l10n.commentLabel,
      text: description.text,
      controller: description,
      multiLine: true,
      confirm: l10n.save,
      confirmKey: const Key("image-properties-save"),
      cancelKey: const Key("image-properties-cancel"),
      fields: [
        // Edited with the description and only where there is a place to
        // show: a choice about nothing would be noise.
        if (hasNamedPlace(image)) _placeCaptionChoice(l10n),
        _labelsCaption(context, l10n),
        LabelChoice(
          key: const Key("properties-label-choice"),
          labels: offered,
          stateOf: ticked.contains,
          onToggle: _toggle,
          typed: typed,
          onAdd: _addTyped,
          // The description field has the focus.
          autofocus: false,
        ),
      ],
      answer: answer,
      details: imagePropertyLines(
        l10n,
        image,
        mapUrl: CallerInfo.mapUrlOf(context),
      ),
      // Who added this photo, the editor's own contributions included: the
      // screen saying what an image is says where it came from, see #53.
      note: attributionShown(l10n, image),
    );
  }

  /// Whether the place stands in for a missing description: as the album
  /// says, or the picture's own word either way.
  Widget _placeCaptionChoice(AppLocalizations l10n) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: DropdownButtonFormField<PlaceCaption>(
          key: const Key("image-place-caption-choice"),
          initialValue: placeCaption,
          // A phone's dialog is narrow: the option shrinks, the row never
          // overflows.
          isExpanded: true,
          decoration: InputDecoration(label: Text(l10n.displayLocation)),
          items: [
            DropdownMenuItem(
              value: PlaceCaption.unset,
              child: Text(
                l10n.placeCaptionAsAlbum,
                key: const Key("place-caption-unset"),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            DropdownMenuItem(
              value: PlaceCaption.shown,
              child: Text(
                l10n.placeCaptionShown,
                key: const Key("place-caption-shown"),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            DropdownMenuItem(
              value: PlaceCaption.hidden,
              child: Text(
                l10n.placeCaptionHidden,
                key: const Key("place-caption-hidden"),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
          onChanged: (value) {
            if (value != null) {
              setState(() => placeCaption = value);
            }
          },
        ),
      );
}

/// Opens the [ImagePropertiesDialog] on [image] and answers what was edited,
/// `null` where it was only read or cancelled.
///
/// Reading, a tap beside closes it; editing — from the start or after
/// "Edit" — it is typed input and closed by Cancel, Save or Escape only
/// (issue #178): the one route's barrier follows the dialog's state.
Future<ImagePropertiesResult?> showImageProperties(
  BuildContext context,
  ImagePart image, {
  String? initialDescription,
  PlaceCaption? initialPlaceCaption,
  List<String>? initialLabels,
  List<String> albumLabels = const [],
  bool mayEdit = false,
  bool startEditing = false,
  bool showLabels = true,
}) {
  // Not disposed: the barrier listens to it until the route is gone, after
  // the answer.
  var form = ValueNotifier<bool>(startEditing && mayEdit);
  return showFormDialog<ImagePropertiesResult>(
    context: context,
    isForm: form,
    builder: (context) => ImagePropertiesDialog(
      image,
      initial: initialDescription,
      initialPlaceCaption: initialPlaceCaption,
      initialLabels: initialLabels,
      albumLabels: albumLabels,
      mayEdit: mayEdit,
      startEditing: startEditing && mayEdit,
      showLabels: showLabels,
      onEditing: () => form.value = true,
    ),
  );
}
