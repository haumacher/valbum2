/// The "alternatives" view of an [ImageGroup]: all images of a group in the
/// row layout, and the single image viewer navigating within the group.
///
/// This is the retired GWT `GroupDisplay`. The album shows a group by its
/// representative; opening that image and pressing the "down" chevron (or
/// `ArrowDown`, or swiping up) lands here, where every image of the group is
/// shown, no matter how it is rated. Tapping one of them opens the viewer in
/// "detail mode": its previous/next follow the group's own image order (the
/// links [AlbumInitializer] built inside the group), "up" returns here, and
/// there is no "down" any more.
///
/// The burst of an album is shown here the same way (issue #314): it is a
/// group the author never made, see `album_stacks.dart`. Whoever may edit the
/// album chooses the picture of either here — on a tile of this view, or in
/// the viewer of one member — in the view mode as well as in the edit mode.
library;

import 'package:flutter/material.dart';
import 'package:valbum_ui/album_layout.dart' as layouter;

import 'album_edit.dart';
import 'album_model.dart';
import 'album_view.dart';
import 'app.dart';
import 'client.dart';
import 'image_view.dart';
import 'key_guard.dart';
import 'keyboard_scroll.dart';
import 'l10n/app_localizations.dart';
import 'oriented_thumbnail.dart';
import 'resource.dart';
import 'routes.dart';
import 'page_insets.dart';
import 'selectable.dart';
import 'page_app_bar.dart';
import 'tile_keys.dart';

/// The height a row of the group layout aims at, as in the album view.
const double _maxRowHeight = 250;

/// Lists all images of an [ImageGroup].
///
/// The keyboard walks its tiles as it walks the album's (issue #325, see
/// `tile_keys.dart`): the arrows move the highlight, `Enter` opens the
/// highlighted photo in the viewer ([onShowDetail]), `Space` makes it the
/// group's picture where that is offered ([onSetRepresentative]); `Escape`
/// is the way back ([WayBackButton]), to the photo the page was opened from.
class GroupView extends StatefulWidget {
  /// The transport to the album server.
  final VAlbumClient client;

  /// The URL of the album the group belongs to.
  final String baseUrl;

  /// The group whose images are shown.
  final ImageGroup group;

  /// Leaves the alternatives view, back to the image it was opened from.
  final VoidCallback onUp;

  /// Opens the given member of the group in the viewer ("detail mode").
  final void Function(ImagePart image) onShowDetail;

  /// What the way [onUp] is called where it does not lead to the album —
  /// back to the overview of the photographs in several albums (#231).
  final String? upTooltip;

  /// Makes the given member the picture of the group, `null` where the
  /// choice is not offered (issue #314): a check mark to tap on every other
  /// member's tile.
  final void Function(ImagePart image)? onSetRepresentative;

  const GroupView({
    super.key,
    required this.client,
    required this.baseUrl,
    required this.group,
    required this.onUp,
    required this.onShowDetail,
    this.upTooltip,
    this.onSetRepresentative,
  });

  /// The title of the album the group belongs to, as in the GWT client.
  String get title => group.owner?.title ?? "";

  @override
  State<GroupView> createState() => GroupViewState();
}

class GroupViewState extends State<GroupView> {
  /// The tile the keyboard stands on (issue #325), see [TileHighlight].
  final TileHighlight<AbstractImage> tileHighlight =
      TileHighlight<AbstractImage>(idOf: AlbumContentState.tileIdOf);

  /// The member the viewer above this page showed last, while the page is
  /// beneath it.
  String? _memberAbove;

  /// The highlight follows the member the viewer above was paged to: the
  /// way back lands on its tile, as it does in the album.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    var route = VAlbumNavigator.maybeOf(context)?.route;
    if (!(ModalRoute.isCurrentOf(context) ?? true)) {
      if (route is MemberRoute) {
        _memberAbove = route.member;
      }
      return;
    }
    var member = _memberAbove;
    _memberAbove = null;
    if (member == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      for (var spot in tileHighlight.spots) {
        if (layouter.ToImage.toImage(spot.entry).name == member) {
          if (tileHighlight.follow(spot.entry)) {
            tileHighlight.showCurrent();
          }
          return;
        }
      }
    });
  }

  @override
  void dispose() {
    tileHighlight.dispose();
    super.dispose();
  }

  /// The keys of the tiles (issue #325): `Enter` opens the highlighted
  /// photo, `Space` makes it the group's picture where that is offered.
  KeyEventResult onKey(FocusNode node, KeyEvent event) {
    var choose = widget.onSetRepresentative;
    return tileKeyEvent(
      tileHighlight,
      node,
      event,
      TileKeyActions<AbstractImage>(
        onEnter: (image) =>
            showDetail(context, layouter.ToImage.toImage(image)),
        onToggle: choose == null
            ? null
            : (image) {
                var self = layouter.ToImage.toImage(image);
                if (!identical(
                    widget.group.images[widget.group.representative], self)) {
                  choose(self);
                }
              },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Black like the photographs under it (issue #310).
      appBar: PageAppBar.black(
        title: Text(widget.title),
        leading: WayBackButton(
          tooltip:
              widget.upTooltip ?? AppLocalizations.of(context)!.backToAlbum,
          onPressed: widget.onUp,
        ),
      ),
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, constraints) {
          // The rows are laid out in what is left between the side insets of
          // an edge-to-edge screen, and the last one ends above the
          // navigation bar (issue #171).
          var padding = pagePadding(context);
          var layout = layouter.AlbumLayout(
            constraints.maxWidth - padding.horizontal,
            _maxRowHeight,
            widget.group.images,
          );
          var pageWidth = layout.getPageWidth();
          var builder = ContentWidgetBuilder(
            (image, width, height) => tile(context, image, width, height),
            pageWidth,
          );
          // Where each tile lies, for the keyboard's highlight.
          var spots = <TileSpot<AbstractImage>>[];
          var top = 0.0;
          for (var (index, row) in layout.getRows().indexed) {
            if (index > 0) {
              top += tileSpacing;
            }
            row.visit(TileSpotVisitor(pageWidth, spots),
                (Offset(0, top), RowBox.page));
            top += rowExtent(row, pageWidth);
          }
          tileHighlight.spots = spots;
          return KeyboardScroll(
            onKeyEvent: guardKeys(onKey),
            child: SingleChildScrollView(
              padding: padding,
              child: Column(children: builder.buildRows(layout)),
            ),
          );
        },
      ),
    );
  }

  /// The tile of one group member; tapping it opens the viewer in detail mode.
  Widget tile(
    BuildContext context,
    AbstractImage image,
    double width,
    double height,
  ) {
    var self = layouter.ToImage.toImage(image);
    // A gesture surface of its own, see [SelectionExcluded].
    return SelectionExcluded(
      child: HighlightedTile<AbstractImage>(
        highlight: tileHighlight,
        entry: image,
        child: _tileOf(context, self, width, height),
      ),
    );
  }

  Widget _tileOf(
    BuildContext context,
    ImagePart self,
    double width,
    double height,
  ) {
    var group = widget.group;
    var onSetRepresentative = widget.onSetRepresentative;
    return GestureDetector(
      onTap: () => showDetail(context, self),
      child: Stack(
        children: [
          // A rendition is upright by the file; what is stored beside the
          // image is applied here, exactly as the album tile applies it,
          // see [orientedImageThumbnail] and issue #106.
          orientedImageThumbnail(
            widget.client,
            "${widget.baseUrl}/${self.name}",
            self,
            key: ValueKey("group-tile-${self.name}"),
            width: width,
            height: height,
          ),
          // The representative stands out, so that the choice can be checked
          // here, where all alternatives are seen side by side.
          if (!identical(group.images[group.representative], self) &&
              onSetRepresentative != null)
            Positioned(
              right: 0,
              top: 0,
              child: IconButton(
                key: ValueKey("group-choose-${self.name}"),
                tooltip: AppLocalizations.of(context)!.useAsGroupPicture,
                icon: const Icon(
                  Icons.check_circle_outline,
                  color: Colors.white,
                  shadows: [Shadow(color: Colors.black, blurRadius: 4)],
                ),
                onPressed: () => onSetRepresentative(self),
              ),
            ),
          if (identical(group.images[group.representative], self))
            Positioned(
              right: 8,
              top: 8,
              child: Tooltip(
                message: AppLocalizations.of(context)!.groupPicture,
                child: const Icon(
                  Icons.check_circle,
                  key: Key("group-representative"),
                  color: Colors.amberAccent,
                  shadows: [Shadow(color: Colors.black, blurRadius: 4)],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Opens the given image of the group in the single image viewer.
  void showDetail(BuildContext context, ImagePart image) =>
      widget.onShowDetail(image);
}

/// The single image viewer inside a group: previous/next stay in the group,
/// no image is filtered out and "down" does nothing.
class GroupDetailView extends StatelessWidget {
  final VAlbumClient client;
  final String baseUrl;
  final ImagePart image;

  /// Shows another member of the same group.
  final void Function(AbstractImage image) onShowImage;

  /// Leaves the detail view, back to the alternatives.
  final VoidCallback onUp;

  /// Whether [image] is the one representing its group in the album.
  final bool isRepresentative;

  /// Makes [image] the representative of its group; `null` where the choice
  /// is not offered — to a caller who may not edit the album (issue #314).
  ///
  /// Deciding which of several shots of one scene is the best is what the
  /// detail view is for: the shots are compared full-screen, one after the
  /// other, and the winner is picked where it is seen.
  final VoidCallback? onSetRepresentative;

  /// The path of the album the group lives in, for the description a long
  /// press edits here (issue #80).
  ///
  /// A group member has a description of its own, and it is written to the
  /// album's sidecar like every other one. This is *not* the viewer's
  /// `albumPath`, which stays unset here on purpose: a take-back moves a group
  /// as a whole and is offered in the album's viewer, not in this one.
  final List<String>? editPath;

  /// Whether the album is being edited, see [ImageView.editing].
  final bool editing;

  /// Marks the album dirty after an edit into its buffer, see
  /// [ImageView.onEdited].
  final VoidCallback? onEdited;

  /// Whether the album's edit session holds unsaved edits, see
  /// [ImageView.hasUnsavedEdits].
  final bool Function()? hasUnsavedEdits;

  /// See [ImageView.upTooltip].
  final String? upTooltip;

  const GroupDetailView({
    super.key,
    required this.client,
    required this.baseUrl,
    required this.image,
    required this.onShowImage,
    required this.onUp,
    this.isRepresentative = false,
    this.onSetRepresentative,
    this.editPath,
    this.editing = false,
    this.onEdited,
    this.hasUnsavedEdits,
    this.upTooltip,
  });

  @override
  Widget build(BuildContext context) {
    var onSetRepresentative = this.onSetRepresentative;
    var l10n = AppLocalizations.of(context)!;
    return ImageView(
      client: client,
      baseUrl: baseUrl,
      image: image,
      onShowImage: onShowImage,
      onUp: onUp,
      upTooltip: upTooltip,
      // No "down" out of the detail view, and no rating filter: the group
      // shows all of its alternatives.
      minRating: noMinRating,
      editPath: editPath,
      editing: editing,
      onEdited: onEdited,
      hasUnsavedEdits: hasUnsavedEdits,
      actions: [
        if (onSetRepresentative != null)
          imageOverlayButton(
            isRepresentative ? Icons.check_circle : Icons.check_circle_outline,
            isRepresentative ? l10n.groupPictureIsThis : l10n.useAsGroupPicture,
            onSetRepresentative,
            color: isRepresentative ? Colors.amberAccent : Colors.white,
          ),
      ],
    );
  }
}
