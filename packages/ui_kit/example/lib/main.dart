import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';
import 'package:ui_kit_catalog/actions.dart';
import 'package:ui_kit_catalog/foundations.dart';
import 'package:ui_kit_catalog/inputs.dart';
import 'package:ui_kit_catalog/overlays.dart';
import 'package:ui_kit_catalog/patterns.dart';
import 'package:ui_kit_catalog/surfaces.dart';

/// Runs the standalone Shinga UI catalog.
void main() => runApp(const _Catalog());

final Map<double, String> _scales = {
  0.85: '85%',
  1.0: '100%',
  1.25: '125%',
  1.5: '150%',
  2.0: '200%',
};
final Map<double, String> _widths = {
  double.infinity: 'Auto',
  360.0: '360 px',
  600.0: '600 px',
  840.0: '840 px',
};
const Map<FlexScheme, String> _palettes = {
  FlexScheme.shadBlue: 'Blue',
  FlexScheme.shadGreen: 'Green',
  FlexScheme.shadNeutral: 'Neutral',
  FlexScheme.shadOrange: 'Orange',
  FlexScheme.shadRed: 'Red',
  FlexScheme.shadRose: 'Rose',
  FlexScheme.shadViolet: 'Violet',
  FlexScheme.shadYellow: 'Yellow',
};

enum _Group {
  foundations('Foundations'),
  components('Components'),
  patterns('Patterns');

  _Group(this.label);
  final String label;
}

enum _Page {
  colors(_Group.foundations, 'Colors', colorsPage),
  typography(_Group.foundations, 'Typography', typographyPage),
  spacing(_Group.foundations, 'Spacing', spacingPage),
  shapes(_Group.foundations, 'Shapes', shapesPage),
  icons(_Group.foundations, 'Icons', iconsPage),
  buttons(_Group.components, 'Buttons', buttonsPage),
  inputs(_Group.components, 'Inputs', inputsPage),
  selection(_Group.components, 'Selection', selectionPage),
  lists(_Group.components, 'Lists', listsPage),
  surfaces(_Group.components, 'Surfaces', surfacesPage),
  content(_Group.components, 'Text & images', contentPage),
  indicators(_Group.components, 'Indicators', indicatorsPage),
  dialogs(_Group.components, 'Dialogs', dialogsPage),
  navigation(_Group.components, 'Navigation', navigationPage),
  form(_Group.patterns, 'Entry form', entryFormPage),
  paging(_Group.patterns, 'Paged collection', pagingPage);

  _Page(this.group, this.label, this.sample);

  final _Group group;
  final String label;
  final Widget sample;
}

class _Catalog extends StatefulWidget {
  const _Catalog();

  @override
  State<_Catalog> createState() => _CatalogState();
}

class _CatalogState extends State<_Catalog> {
  final _navigator = GlobalKey<NavigatorState>();
  _Page _page = _Page.buttons;

  void _select(_Page page) {
    if (_page == page) return;
    _navigator.currentState!.popUntil((route) => route.isFirst);
    setState(() => _page = page);
  }

  FlexScheme _palette = FlexScheme.shadViolet;
  bool _dark = false;
  double _scale = 1;
  late ThemeData _theme = _buildTheme();

  ThemeData _buildTheme() =>
      _dark ? AppTheme.darkTheme(scheme: _palette) : AppTheme.lightTheme(scheme: _palette);

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Shinga UI',
    debugShowCheckedModeBanner: false,
    theme: _theme,
    navigatorKey: _navigator,
    home: _Preview(key: ValueKey(_page), page: _page),
    // Keep catalog menus outside the sample's root navigator and its modal barriers.
    builder: (context, navigator) => Overlay.wrap(
      child: _Workspace(
        page: _page,
        onSelect: _select,
        navigator: navigator!,
        appearance: _Appearance(
          dark: _dark,
          palette: _palette,
          scale: _scale,
          onDark: () => setState(() {
            _dark = !_dark;
            _theme = _buildTheme();
          }),
          onPalette: (value) => setState(() {
            _palette = value;
            _theme = _buildTheme();
          }),
          onScale: (value) => setState(() => _scale = value),
        ),
      ),
    ),
  );
}

class _Appearance {
  const _Appearance({
    required this.dark,
    required this.palette,
    required this.scale,
    required this.onDark,
    required this.onPalette,
    required this.onScale,
  });

  final bool dark;
  final FlexScheme palette;
  final double scale;
  final VoidCallback onDark;
  final ValueChanged<FlexScheme> onPalette;
  final ValueChanged<double> onScale;
}

class _Workspace extends StatefulWidget {
  const _Workspace({
    required this.appearance,
    required this.page,
    required this.onSelect,
    required this.navigator,
  });

  final _Page page;
  final ValueChanged<_Page> onSelect;
  final Widget navigator;
  final _Appearance appearance;

  @override
  State<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<_Workspace> {
  double _width = double.infinity;

  @override
  Widget build(BuildContext context) {
    final wide = context.isDesktop;
    final colors = context.colors;
    final navigation = _NavigationMenu(page: widget.page, onSelect: widget.onSelect);
    return Scaffold(
      backgroundColor: colors.surfaceContainerLow,
      drawer: wide ? null : Drawer(child: navigation),
      body: SafeArea(
        child: Row(
          children: [
            SizedBox(width: wide ? 224 : 0, child: wide ? navigation : null),
            Expanded(
              child: Column(
                children: [
                  _Toolbar(
                    page: widget.page,
                    appearance: widget.appearance,
                    width: _width,
                    onWidth: (value) => setState(() => _width = value),
                  ),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: _width),
                        child: LayoutBuilder(
                          builder: (context, box) {
                            return MediaQuery(
                              data: MediaQuery.of(context).copyWith(
                                size: box.biggest,
                                textScaler: TextScaler.linear(widget.appearance.scale),
                              ),
                              child: Material(
                                color: colors.surface,
                                borderRadius: BorderRadius.vertical(
                                  top: Radius.circular(wide ? AppRadius.r28 : AppRadius.r20),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: widget.navigator,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.page, super.key});

  final _Page page;

  @override
  Widget build(BuildContext context) => ScaffoldMessenger(
    child: Scaffold(
      backgroundColor: context.colors.surface,
      body: SingleChildScrollView(
        padding: EdgeInsets.all(context.isPhone ? AppSpacing.s16 : AppSpacing.s32),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.s24,
              children: [
                Semantics(
                  header: true,
                  child: SaText(page.label, style: AppTextStyle.headlineMedium.emphasized),
                ),
                page.sample,
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _NavigationMenu extends StatelessWidget {
  const _NavigationMenu({required this.page, required this.onSelect});

  final _Page page;
  final ValueChanged<_Page> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SafeArea(
      child: ListView(
        primary: false,
        padding: const EdgeInsets.all(AppSpacing.s12),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: AppSpacing.s4),
            child: Row(
              spacing: AppSpacing.s8,
              children: [
                SaMotif(
                  size: 36,
                  color: colors.primary,
                  child: SaIcon(icon: AppIcons.book, color: colors.onPrimary),
                ),
                Expanded(child: SaText('Shinga UI', style: AppTextStyle.titleLarge.emphasized)),
              ],
            ),
          ),
          for (final group in _Group.values) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.s16,
                AppSpacing.s20,
                AppSpacing.s8,
                AppSpacing.s6,
              ),
              child: SaText(
                group.label.toUpperCase(),
                style: AppTextStyle.labelSmall.emphasized.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
            for (final item in _Page.values.where((item) => item.group == group))
              Semantics(
                selected: item == page,
                child: SaListTile(
                  borderRadius: AppRadius.full,
                  constraints: const BoxConstraints(minHeight: 38),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s16,
                    vertical: AppSpacing.s6,
                  ),
                  tileColor: item == page ? colors.primaryContainer : null,
                  title: SaText(
                    item.label,
                    style: item == page
                        ? AppTextStyle.bodyMedium.emphasized.copyWith(
                            color: colors.onPrimaryContainer,
                          )
                        : AppTextStyle.bodyMedium,
                  ),
                  onTap: () {
                    Scaffold.of(context).closeDrawer();
                    onSelect(item);
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.page,
    required this.appearance,
    required this.width,
    required this.onWidth,
  });

  final _Page page;
  final _Appearance appearance;
  final double width;
  final ValueChanged<double> onWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final compact = box.maxWidth < MediaQuery.textScalerOf(context).scale(680);
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.s8),
        child: Row(
          spacing: AppSpacing.s4,
          children: [
            if (!context.isDesktop)
              SaIconButton.standard(
                icon: const SaIconSource.huge(HugeIconsStrokeRounded.menu01),
                tooltip: 'Browse catalog',
                onPressed: Scaffold.of(context).openDrawer,
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8),
                child: SaText(
                  compact ? page.label : '${page.group.label}  /  ${page.label}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.titleSmall,
                ),
              ),
            ),
            _Menu(
              label: 'Text scale',
              icon: const SaIconSource.huge(HugeIconsStrokeRounded.textFont),
              compact: compact,
              options: _scales,
              value: appearance.scale,
              onChanged: appearance.onScale,
            ),
            _Menu(
              label: 'Preview width',
              icon: const SaIconSource.huge(HugeIconsStrokeRounded.computer),
              compact: compact,
              options: _widths,
              value: width,
              onChanged: onWidth,
            ),
            _Menu(
              label: 'Palette',
              icon: const SaIconSource.huge(HugeIconsStrokeRounded.paintBoard),
              compact: compact,
              options: _palettes,
              value: appearance.palette,
              onChanged: appearance.onPalette,
            ),
            SaIconButton.tonal(
              tooltip: appearance.dark ? 'Light theme' : 'Dark theme',
              icon: appearance.dark
                  ? const SaIconSource.huge(HugeIconsStrokeRounded.sun03)
                  : const SaIconSource.huge(HugeIconsStrokeRounded.moon02),
              onPressed: appearance.onDark,
            ),
          ],
        ),
      );
    },
  );
}

class _Menu<T> extends StatelessWidget {
  const _Menu({
    required this.label,
    required this.icon,
    required this.options,
    required this.value,
    required this.onChanged,
    required this.compact,
  });

  final String label;
  final SaIconSource icon;
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final option in options.entries)
        MenuItemButton(
          leadingIcon: option.key == value
              ? const SaIcon(icon: AppIcons.check)
              : const SizedBox.square(dimension: 24),
          onPressed: () => onChanged(option.key),
          child: SaText(option.value),
        ),
    ],
    builder: (context, controller, child) {
      void toggle() {
        if (controller.isOpen) {
          controller.close();
        } else {
          controller.open();
        }
      }

      return compact
          ? SaIconButton.standard(
              tooltip: '$label: ${options[value]}',
              icon: icon,
              onPressed: toggle,
            )
          : Tooltip(
              message: label,
              child: SaButton.tonal(icon: icon, label: SaText(options[value]!), onPressed: toggle),
            );
    },
  );
}
