import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';
import 'package:ui_kit_catalog/sample_data.dart';
import 'package:ui_kit_catalog/samples.dart';

/// Modal edits, decisions and adaptive settings.
const Widget dialogsPage = _Dialogs();

/// Responsive navigation rail and bar.
const Widget navigationPage = _Navigation();

class _Dialogs extends StatefulWidget {
  const _Dialogs();

  @override
  State<_Dialogs> createState() => _DialogsState();
}

class _DialogsState extends State<_Dialogs> {
  static const _original = 'Field notes';
  String _name = _original;
  List<String> _topicsSelected = const [];
  String _topic = sampleTopics.first;
  Map<Object, SaSelectionIntent> _filters = const {};
  _Options _options = const (compact: false, images: true);

  Future<void> _select() async {
    final result = await showDialog<List<String>>(
      context: context,
      builder: (_) => SaSearchableMultiSelectDialog(
        items: sampleTopics,
        itemIdBuilder: (item) => item,
        itemLabelBuilder: (item) => item,
        initialSelectedItems: _topicsSelected,
        selectedLabel: 'Selected',
        title: 'Topics',
        searchHint: 'Search topics',
        allLabel: 'All',
        emptyLabel: 'No matching options',
        applyText: 'Done',
        resetText: 'Reset',
        closeLabel: 'Close',
      ),
    );
    if (mounted && result != null) {
      setState(() => _topicsSelected = result);
    }
  }

  Future<void> _filter() async {
    final result = await showDialog<Map<Object, SaSelectionIntent>>(
      context: context,
      builder: (_) => SaSearchableIntentDialog(
        items: sampleTopics,
        itemIdBuilder: (item) => item,
        itemLabelBuilder: (item) => item,
        initialSelection: _filters,
        title: 'Filters',
        searchHint: 'Search topics',
        allLabel: 'All',
        emptyLabel: 'No matching options',
        applyText: 'Done',
        resetText: 'Reset',
        closeLabel: 'Close',
        includedLabel: 'Included',
        excludedLabel: 'Excluded',
        includeLabel: 'Include',
        excludeLabel: 'Exclude',
      ),
    );
    if (mounted && result != null) {
      setState(() => _filters = result);
    }
  }

  Future<void> _display() async {
    final result = await showSaAdaptiveSurface<_Options>(
      context: context,
      barrierLabel: 'Dismiss display settings',
      builder: (_) => _DisplaySheet(initial: _options),
    );
    if (mounted && result != null) {
      setState(() => _options = result);
    }
  }

  @override
  Widget build(BuildContext context) => SampleStack([
    Sample(
      'Input & confirmation',
      SampleStack([
        SaText(_name, style: AppTextStyle.titleLarge),
        SampleRow([
          SaButton.tonal(
            icon: AppIcons.edit,
            label: const SaText('Rename'),
            onPressed: () => showDialog<bool>(
              context: context,
              builder: (_) => SaTextFieldDialog(
                title: 'Rename',
                initialText: _name,
                textFieldBuilder: (_, controller) =>
                    SaTextField(controller: controller, labelText: 'Title', autofocus: true),
                cancelText: 'Cancel',
                confirmText: 'Save',
                onConfirm: (value) =>
                    setState(() => _name = value.trim().isEmpty ? 'Untitled' : value.trim()),
              ),
            ),
          ),
          SaButton.outlined(
            label: const SaText('Reset'),
            onPressed: () => showDialog<bool>(
              context: context,
              builder: (_) => SaConfirmationDialog(
                title: 'Reset title?',
                description: 'Restore the original title, “$_original”.',
                cancelText: 'Cancel',
                confirmText: 'Reset',
                onConfirm: () => setState(() => _name = _original),
              ),
            ),
          ),
          SaButton.text(
            label: const SaText('About'),
            onPressed: () => showInfoDialog(
              context,
              'About this sample',
              'Edits stay in this example until you leave the page.',
              closeText: 'Close',
            ),
          ),
        ]),
      ], gap: AppSpacing.s12),
    ),
    SaSection(
      title: const SaText('Choices'),
      child: SaListGroup(
        children: [
          SaListTile(
            title: const SaText('Primary topic'),
            subtitle: SaText(_topic),
            trailing: const SaIcon(icon: AppIcons.forward),
            onTap: () async {
              final result = await showDialog<String>(
                context: context,
                builder: (_) => SaRadioDialog<String>(
                  title: 'Primary topic',
                  items: sampleTopics,
                  label: (topic) => topic,
                  value: _topic,
                  cancelLabel: 'Cancel',
                ),
              );
              if (mounted && result != null) setState(() => _topic = result);
            },
          ),
          SaListTile(
            title: const SaText('Topics'),
            subtitle: SaText(_topicsSelected.isEmpty ? 'None' : _topicsSelected.join(', ')),
            trailing: const SaIcon(icon: AppIcons.forward),
            onTap: _select,
          ),
          SaListTile(
            title: const SaText('Filter intent'),
            subtitle: SaText(
              _filters.isEmpty
                  ? 'Any'
                  : _filters.entries.map((entry) => '${entry.key}: ${entry.value.name}').join(', '),
            ),
            trailing: const SaIcon(icon: AppIcons.forward),
            onTap: _filter,
          ),
        ],
      ),
    ),
    SaSection(
      title: const SaText('Adaptive surface'),
      child: SaListTile.standalone(
        title: const SaText('Display settings'),
        subtitle: SaText(
          '${_options.compact ? 'Compact' : 'Comfortable'} · ${_options.images ? 'With images' : 'Text only'}',
        ),
        leading: const SaIcon(icon: AppIcons.settings),
        trailing: const SaIcon(icon: AppIcons.forward),
        onTap: _display,
      ),
    ),
  ]);
}

typedef _Options = ({bool compact, bool images});

class _DisplaySheet extends StatefulWidget {
  const _DisplaySheet({required this.initial});

  final _Options initial;

  @override
  State<_DisplaySheet> createState() => _DisplaySheetState();
}

class _DisplaySheetState extends State<_DisplaySheet> {
  late bool _compact = widget.initial.compact;
  late bool _images = widget.initial.images;

  @override
  Widget build(BuildContext context) => SaAdaptiveSurface(
    title: 'Display',
    closeLabel: 'Close',
    content: SampleStack([
      SampleToggle('Compact', _compact, (value) => setState(() => _compact = value)),
      SampleToggle('Images', _images, (value) => setState(() => _images = value)),
      SaCard(
        child: SampleStack([
          if (_images)
            const SaImage(
              image: SaImageSource.asset('assets/dusk.png'),
              excludeFromSemantics: true,
              height: 112,
            ),
          const SaText('Field notes', style: AppTextStyle.titleMedium),
          if (!_compact) const SaText('Evening on the ridge.'),
        ], gap: AppSpacing.s8),
      ),
    ], gap: AppSpacing.s8),
    actions: [
      SaButton.filled(
        label: const SaText('Apply'),
        onPressed: () => Navigator.of(context).pop((compact: _compact, images: _images)),
      ),
    ],
  );
}

class _Navigation extends StatefulWidget {
  const _Navigation();

  @override
  State<_Navigation> createState() => _NavigationState();
}

class _NavigationState extends State<_Navigation> {
  static const List<SaNavigationItem> _items = [
    SaNavigationItem(icon: AppIcons.home, label: 'Home'),
    SaNavigationItem(icon: AppIcons.book, label: 'My library'),
    SaNavigationItem(icon: AppIcons.search, label: 'Find'),
  ];
  int _index = 0;
  SaNavigationRailMode _mode = SaNavigationRailMode.labeled;
  bool _label = true;
  bool _scrim = true;

  void _select(int index) => setState(() => _index = index);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final rail = box.maxWidth >= AppBreakpoints.tablet;
      return SampleStack([
        SaSection(
          title: SaText(rail ? 'Navigation rail' : 'Navigation bar'),
          child: SizedBox(
            height: 360,
            child: SaCard(
              padding: EdgeInsets.zero,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.r20),
                child: Row(
                  children: [
                    if (rail)
                      SaNavigationRail(
                        items: _items,
                        selectedIndex: _index,
                        onSelected: _select,
                        mode: _mode,
                      ),
                    Expanded(
                      child: Stack(
                        children: [
                          SaNavigationInset(
                            bottom: rail ? 0 : 80,
                            leading: 0,
                            child: SaNavigationScaffold(
                              body: SafeArea(
                                child: Center(
                                  child: SampleStack([
                                    Center(
                                      child: SaMotif(
                                        size: 80,
                                        child: SaIcon(icon: _items[_index].icon),
                                      ),
                                    ),
                                    SaText(
                                      _items[_index].label,
                                      textAlign: TextAlign.center,
                                      style: AppTextStyle.titleLarge,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Visibility(
                                      visible: _index != 0,
                                      maintainSize: true,
                                      maintainAnimation: true,
                                      maintainState: true,
                                      child: Center(
                                        child: SaBackButton(onPressed: () => _select(0)),
                                      ),
                                    ),
                                  ], gap: AppSpacing.s8),
                                ),
                              ),
                            ),
                          ),
                          if (!rail)
                            Align(
                              alignment: Alignment.bottomCenter,
                              child: SaNavigationBar(
                                items: _items,
                                selectedIndex: _index,
                                onSelected: _select,
                                showSelectedLabel: _label,
                                showScrim: _scrim,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (rail)
          SampleChoice(
            'Rail mode',
            const {
              SaNavigationRailMode.compact: 'Compact',
              SaNavigationRailMode.labeled: 'Labeled',
              SaNavigationRailMode.expanded: 'Expanded',
            },
            _mode,
            (value) => setState(() => _mode = value),
          )
        else ...[
          SampleToggle('Selected label', _label, (value) => setState(() => _label = value)),
          SampleToggle('Bottom scrim', _scrim, (value) => setState(() => _scrim = value)),
        ],
      ], gap: AppSpacing.s12);
    },
  );
}
