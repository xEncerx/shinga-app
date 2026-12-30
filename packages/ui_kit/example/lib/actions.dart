import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';
import 'package:ui_kit_catalog/samples.dart';

/// Interactive action variants and button groups.
const Widget buttonsPage = _Buttons();

enum _Variant {
  filled,
  tonal,
  outlined,
  text;

  String get label => switch (this) {
    filled => 'Filled',
    tonal => 'Tonal',
    outlined => 'Outlined',
    text => 'Text',
  };

  SaButton action({
    required String title,
    required VoidCallback? onPressed,
    SaIconSource? icon,
    SaButtonSize size = SaButtonSize.small,
    bool busy = false,
    SaButtonTone tone = SaButtonTone.normal,
  }) {
    final create = switch (this) {
      filled => SaButton.filled,
      tonal => SaButton.tonal,
      outlined => SaButton.outlined,
      text => SaButton.text,
    };
    return create(
      label: SaText(title),
      onPressed: onPressed,
      icon: icon,
      isLoading: busy,
      size: size,
      tone: tone,
    );
  }
}

class _Buttons extends StatelessWidget {
  const _Buttons();

  static const _code = 'SHINGA-24';

  @override
  Widget build(BuildContext context) => SampleStack([
    Sample(
      'Variants',
      Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
        child: SampleRow([
          for (final variant in _Variant.values)
            variant.action(
              title: variant.label,
              onPressed: () => ScaffoldMessengerHelper.showMessage(
                context: context,
                title: '${variant.label} pressed',
              ),
            ),
        ]),
      ),
    ),
    const _ActionPlayground(),
    const _GroupDemo(),
    Sample(
      'Clipboard · Check on success',
      SampleRow([
        SaCopyButton(
          getTextToCopy: () => _code,
          copiedMessage: 'Code copied',
          copyFailedMessage: 'Clipboard unavailable',
          child: const SaText(_code),
        ),
        SaCopyButton.icon(
          label: const SaText('Copy code'),
          getTextToCopy: () => _code,
          copiedMessage: 'Code copied',
          copyFailedMessage: 'Clipboard unavailable',
        ),
      ]),
    ),
  ]);
}

class _ActionPlayground extends StatefulWidget {
  const _ActionPlayground();

  @override
  State<_ActionPlayground> createState() => _ActionPlaygroundState();
}

class _ActionPlaygroundState extends State<_ActionPlayground> {
  _Variant _variant = _Variant.filled;
  SaButtonSize _size = SaButtonSize.medium;
  bool _icon = true;
  bool _busy = false;
  bool _disabled = false;
  bool _danger = false;
  int _count = 1;

  @override
  Widget build(BuildContext context) => Playground.split(
    preview: SampleStack([
      Center(
        child: _variant.action(
          title: _danger ? 'Delete' : 'Create item',
          size: _size,
          busy: _busy,
          tone: _danger ? SaButtonTone.destructive : SaButtonTone.normal,
          icon: _icon ? (_danger ? AppIcons.delete : AppIcons.add) : null,
          onPressed: _disabled || (_danger && _count == 0)
              ? null
              : () => setState(() => _count += _danger ? -1 : 1),
        ),
      ),
      Semantics(
        liveRegion: true,
        child: SaText(
          '$_count ${_count == 1 ? 'item' : 'items'}',
          textAlign: TextAlign.center,
          style: AppTextStyle.bodySmall.copyWith(color: context.colors.onSurfaceVariant),
        ),
      ),
    ], gap: AppSpacing.s12),
    controls: [
      SampleChoice(
        'Variant',
        {for (final variant in _Variant.values) variant: variant.label},
        _variant,
        (value) => setState(() => _variant = value),
      ),
      SampleChoice(
        'Size',
        const {
          SaButtonSize.xSmall: 'Extra small',
          SaButtonSize.small: 'Small',
          SaButtonSize.medium: 'Medium',
          SaButtonSize.large: 'Large',
          SaButtonSize.xLarge: 'Extra large',
        },
        _size,
        (value) => setState(() => _size = value),
      ),
      SampleToggle('Icon', _icon, (value) => setState(() => _icon = value)),
      SampleToggle('Loading', _busy, (value) => setState(() => _busy = value)),
      SampleToggle('Disabled', _disabled, (value) => setState(() => _disabled = value)),
      SampleToggle('Destructive', _danger, (value) => setState(() => _danger = value)),
    ],
  );
}

class _GroupDemo extends StatefulWidget {
  const _GroupDemo();

  @override
  State<_GroupDemo> createState() => _GroupDemoState();
}

class _GroupDemoState extends State<_GroupDemo> {
  int _page = 1;
  final _saved = <int>{};

  @override
  Widget build(BuildContext context) {
    final saved = _saved.contains(_page);
    void add() {
      setState(() => _page++);
    }

    void back() {
      setState(() => _page--);
    }

    void toggle() {
      setState(() {
        if (saved) {
          _saved.remove(_page);
        } else {
          _saved.add(_page);
        }
      });
    }

    return SampleStack([
      Sample(
        'Icon buttons & groups',
        SampleStack([
          SaText('Page $_page${saved ? ' · Saved' : ''}', style: AppTextStyle.titleMedium),
          SampleRow([
            SaButtonGroup.connected(
              children: [
                SaIconButton.tonal(
                  tooltip: 'Previous page',
                  icon: AppIcons.back,
                  onPressed: _page > 1 ? back : null,
                ),
                SaIconButton.tonal(tooltip: 'Next page', icon: AppIcons.forward, onPressed: add),
              ],
            ),
            SaButtonGroup(
              children: [
                SaIconButton.outlined(
                  tooltip: 'Save page',
                  icon: AppIcons.book,
                  isSelected: saved,
                  onPressed: toggle,
                ),
                SaIconButton.filled(tooltip: 'New page', icon: AppIcons.add, onPressed: add),
                SaIconButton.standard(
                  tooltip: 'Clear saved pages',
                  icon: AppIcons.delete,
                  tone: SaButtonTone.destructive,
                  onPressed: _saved.isEmpty ? null : () => setState(_saved.clear),
                ),
              ],
            ),
          ]),
          SaText('Saved: ${_saved.isEmpty ? 'None' : _saved.join(', ')}'),
        ], gap: AppSpacing.s12),
      ),
      Sample(
        'Floating actions',
        SampleRow([
          SaFloatingActionButton(
            tooltip: 'New page',
            onPressed: add,
            child: const SaIcon(icon: AppIcons.add),
          ),
          SaFloatingActionMenu<bool>(
            tooltip: 'Page actions',
            closeTooltip: 'Close page actions',
            items: [
              (value: true, icon: AppIcons.add, label: 'New page'),
              (value: false, icon: AppIcons.book, label: saved ? 'Unsave page' : 'Save page'),
            ],
            onSelected: (create) => create ? add() : toggle(),
          ),
          SaFloatingActionButton.extended(
            icon: AppIcons.book,
            label: SaText(saved ? 'Unsave' : 'Save page'),
            onPressed: toggle,
          ),
        ]),
      ),
    ]);
  }
}
