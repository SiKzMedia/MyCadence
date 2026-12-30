import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../state/library_controller.dart';
import '../../state/navigation_controller.dart';
import '../../state/search_controller.dart';
import 'controls.dart';

/// Top bar with history buttons, search, rescan and folder actions.
class TopBar extends StatelessWidget {
  const TopBar({
    super.key,
    required this.searchController,
    required this.searchFocusNode,
    required this.query,
    required this.onQueryChanged,
    required this.onClearSearch,
    required this.onAddFolder,
    required this.onOpenSettings,
    this.onOpenMenu,
    this.onToggleMini,
    this.forceCompact = false,
  });

  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final String query;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onAddFolder;
  final VoidCallback onOpenSettings;

  /// Opens the navigation drawer on phone-width screens. Null on desktop.
  final VoidCallback? onOpenMenu;

  /// Switches to the small always-on-top player. Only set on Windows.
  final VoidCallback? onToggleMini;

  /// Uses the compact layout on phones, also in landscape where the screen
  /// is wider than the usual compact threshold.
  final bool forceCompact;

  @override
  Widget build(BuildContext context) {
    final navigation = context.watch<NavigationController>();
    final library = context.watch<LibraryController>();
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = forceCompact || constraints.maxWidth < 840;
        // Phone widths: the search field shares the row with the menu button,
        // so the forward button and the keyboard hint are left out.
        final tight = constraints.maxWidth < 480;
        final iconSize = tight ? 36.0 : 40.0;
        final iconGlyph = tight ? 18.0 : 20.0;
        final searchBox = _SearchBox(
          controller: searchController,
          focusNode: searchFocusNode,
          query: query,
          onChanged: onQueryChanged,
          onClear: onClearSearch,
          dense: tight,
        );
        return SizedBox(
          height: 72,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? (tight ? 10 : 18) : 28,
            ),
            child: Row(
              children: <Widget>[
                if (onOpenMenu != null) ...<Widget>[
                  AppIconButton(
                    icon: Icons.menu_rounded,
                    tooltip: tr('Open menu', 'Menü öffnen'),
                    size: 36,
                    iconSize: 20,
                    background: AppColors.surface,
                    onPressed: onOpenMenu,
                  ),
                  const SizedBox(width: 6),
                ],
                AppIconButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: tr('Back', 'Zurück'),
                  size: 36,
                  iconSize: 19,
                  background: AppColors.surface,
                  onPressed: navigation.canGoBack
                      ? () {
                          FocusManager.instance.primaryFocus?.unfocus();
                          context.read<LibrarySearchController>().clear();
                          navigation.goBack();
                        }
                      : null,
                ),
                if (!tight) ...<Widget>[
                  const SizedBox(width: 6),
                  AppIconButton(
                    icon: Icons.arrow_forward_rounded,
                    tooltip: tr('Forward', 'Vorwärts'),
                    size: 36,
                    iconSize: 19,
                    background: AppColors.surface,
                    onPressed: navigation.canGoForward
                        ? () {
                            FocusManager.instance.primaryFocus?.unfocus();
                            context.read<LibrarySearchController>().clear();
                            navigation.goForward();
                          }
                        : null,
                  ),
                ],
                if (!tight) const Spacer(),
                if (compact)
                  Expanded(child: searchBox)
                else
                  SizedBox(width: 320, child: searchBox),
                SizedBox(width: tight ? 6 : 10),
                if (onToggleMini != null) ...<Widget>[
                  AppIconButton(
                    icon: Icons.picture_in_picture_alt_rounded,
                    tooltip: tr('Open mini player', 'Mini-Player öffnen'),
                    size: iconSize,
                    iconSize: iconGlyph,
                    background: AppColors.surface,
                    onPressed: onToggleMini,
                  ),
                  SizedBox(width: tight ? 6 : 8),
                ],
                AppIconButton(
                  icon: Icons.tune_rounded,
                  tooltip: tr('Settings', 'Einstellungen'),
                  size: iconSize,
                  iconSize: iconGlyph,
                  background: AppColors.surface,
                  onPressed: onOpenSettings,
                ),
                SizedBox(width: tight ? 6 : 8),
                if (library.isScanning)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: tight ? 8 : 10),
                    child: SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.accent,
                      ),
                    ),
                  )
                else
                  AppIconButton(
                    icon: Icons.refresh_rounded,
                    tooltip: tr('Rescan library', 'Bibliothek neu einlesen'),
                    size: iconSize,
                    iconSize: iconGlyph,
                    background: AppColors.surface,
                    onPressed: library.hasFolders
                        ? () => unawaited(library.rescan())
                        : null,
                  ),
                SizedBox(width: tight ? 6 : 8),
                if (compact)
                  _AccentAddButton(onPressed: onAddFolder, size: iconSize)
                else
                  FilledButton.icon(
                    onPressed: onAddFolder,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(tr('Add folder', 'Ordner hinzufügen')),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      textStyle: const TextStyle(
                        fontFamily: AppText.family,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SearchBox extends StatefulWidget {
  const _SearchBox({
    required this.controller,
    required this.focusNode,
    required this.query,
    required this.onChanged,
    required this.onClear,
    this.dense = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String query;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  /// Short hint without the keyboard badge, for phone widths.
  final bool dense;

  @override
  State<_SearchBox> createState() => _SearchBoxState();
}

class _SearchBoxState extends State<_SearchBox> {
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant _SearchBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocusChanged);
      widget.focusNode.addListener(_onFocusChanged);
    }
  }

  void _onFocusChanged() {
    if (!mounted) return;
    if (_focused != widget.focusNode.hasFocus) {
      setState(() => _focused = widget.focusNode.hasFocus);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocusChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasQuery = widget.query.trim().isNotEmpty;
    return AnimatedContainer(
      duration: AppMotion.duration(160),
      height: 42,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(
          color: _focused
              ? AppColors.accent.withValues(alpha: 0.48)
              : AppColors.lineSoft,
        ),
      ),
      child: TextField(
        controller: widget.controller,
        focusNode: widget.focusNode,
        onChanged: widget.onChanged,
        style: const TextStyle(
          fontFamily: AppText.family,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: AppColors.text,
        ),
        cursorColor: AppColors.accent,
        cursorWidth: 1.6,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          isDense: true,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 11),
          hintText: widget.dense
              ? tr('Search', 'Suchen')
              : tr(
                  'Search tracks, albums, artists',
                  'Titel, Alben, Künstler suchen',
                ),
          hintStyle: AppText.small.copyWith(color: AppColors.faint),
          prefixIcon: const Icon(
            Icons.search_rounded,
            size: 19,
            color: AppColors.muted,
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 40,
            minHeight: 40,
          ),
          suffixIcon: hasQuery
              ? Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: AppIconButton(
                    icon: Icons.close_rounded,
                    tooltip: tr('Clear search', 'Suche leeren'),
                    size: 28,
                    iconSize: 15,
                    onPressed: widget.onClear,
                  ),
                )
              : widget.dense
              ? null
              : Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceHigh,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'Ctrl K',
                      style: TextStyle(
                        fontFamily: AppText.family,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                ),
          suffixIconConstraints: const BoxConstraints(
            minWidth: 0,
            minHeight: 0,
          ),
        ),
      ),
    );
  }
}

class _AccentAddButton extends StatelessWidget {
  const _AccentAddButton({required this.onPressed, this.size = 40});

  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tr('Add folder', 'Ordner hinzufügen'),
      child: Material(
        color: AppColors.accent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          hoverColor: Colors.white.withValues(alpha: 0.16),
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(
              Icons.add_rounded,
              size: size < 40 ? 19 : 21,
              color: AppColors.accentInk,
            ),
          ),
        ),
      ),
    );
  }
}
