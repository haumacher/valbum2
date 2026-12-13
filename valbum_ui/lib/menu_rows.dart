/// A row of buttons as one entry of a popup menu (issue #322): the rating,
/// the visibility and the turn of a photo's menu, the lowest rating shown
/// and the "view as" choice of the album's menu.
///
/// A button closes the menu and hands its action to the menu, as an entry
/// does: the menu's own `onSelected` (or whoever awaited [showMenu]) runs it.
library;

import 'package:flutter/material.dart';

/// One button of a [MenuButtonRow].
@immutable
class MenuRowButton {
  /// The key of the button, by which a test finds it.
  final Key key;

  /// Its icon.
  final IconData icon;

  /// Its tooltip, the name of what it chooses.
  final String tooltip;

  /// Whether it is the choice standing, which is highlighted.
  final bool active;

  /// What a tap does, run by the menu once it is closed.
  final void Function(BuildContext context) action;

  const MenuRowButton({
    required this.key,
    required this.icon,
    required this.tooltip,
    required this.action,
    this.active = false,
  });
}

/// A row of [buttons] as an entry of a popup menu, under [caption] where one
/// is given.
class MenuButtonRow extends PopupMenuEntry<void Function(BuildContext)> {
  /// The words above the buttons, `null` for none.
  final String? caption;

  /// The buttons, left to right.
  final List<MenuRowButton> buttons;

  const MenuButtonRow({super.key, this.caption, required this.buttons});

  @override
  double get height => caption == null ? kMinInteractiveDimension : 72;

  @override
  bool represents(void Function(BuildContext)? value) => false;

  @override
  State<MenuButtonRow> createState() => _MenuButtonRowState();
}

class _MenuButtonRowState extends State<MenuButtonRow> {
  @override
  Widget build(BuildContext context) {
    var scheme = Theme.of(context).colorScheme;
    var caption = widget.caption;
    var row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var button in widget.buttons)
          IconButton(
            key: button.key,
            isSelected: button.active,
            tooltip: button.tooltip,
            icon: Icon(button.icon),
            color: button.active ? null : Colors.blueAccent,
            style: button.active
                ? IconButton.styleFrom(
                    backgroundColor: scheme.secondaryContainer,
                    foregroundColor: scheme.onSecondaryContainer,
                  )
                : null,
            onPressed: () => Navigator.of(context)
                .pop<void Function(BuildContext)>(button.action),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: caption == null
          ? row
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                  child: Text(
                    caption,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                row,
              ],
            ),
    );
  }
}
