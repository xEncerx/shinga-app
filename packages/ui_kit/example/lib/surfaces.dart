import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';
import 'package:ui_kit_catalog/samples.dart';

/// Independent and grouped list rows.
const Widget listsPage = _Lists();

/// Interactive notebook and action cards.
const Widget surfacesPage = _Surfaces();

/// Local image sizing and rich text.
const Widget contentPage = _Content();

/// Loading, progress and recoverable state messages.
const Widget indicatorsPage = _Indicators();

enum _Frequency {
  daily,
  weekly,
  monthly;

  String get label => switch (this) {
    daily => 'Daily',
    weekly => 'Weekly',
    monthly => 'Monthly',
  };
}

class _Lists extends StatefulWidget {
  const _Lists();

  @override
  State<_Lists> createState() => _ListsState();
}

class _ListsState extends State<_Lists> {
  bool _enabled = true;
  bool _summary = true;
  _Frequency _frequency = _Frequency.weekly;

  @override
  Widget build(BuildContext context) => SampleStack([
    SaSection(
      title: const SaText('Connected rows'),
      child: SaListGroup(
        children: [
          SaSwitchListTile(
            leading: const SaIcon(icon: AppIcons.book),
            title: const SaText('Reading digest'),
            value: _enabled,
            onChanged: (value) => setState(() => _enabled = value),
          ),
          SaEnumPickerTile(
            values: _Frequency.values,
            labelBuilder: (value) => value.label,
            value: _frequency,
            dialogTitle: const SaText('Frequency'),
            cancelLabel: 'Cancel',
            leading: const SaIcon(icon: AppIcons.settings),
            title: const SaText('Frequency'),
            enabled: _enabled,
            onChanged: (value) => setState(() => _frequency = value),
          ),
          SaCheckboxListTile(
            checkboxAlignment: IconAlignment.end,
            leading: const SaIcon(icon: AppIcons.info),
            title: const SaText('Include summary'),
            enabled: _enabled,
            value: _summary,
            onChanged: (value) => setState(() => _summary = value == true),
          ),
        ],
      ),
    ),
    SaSection(
      title: const SaText('Scrolling connected rows'),
      child: SizedBox(
        height: 184,
        child: CustomScrollView(
          primary: false,
          slivers: [
            SaSliverListGroup(
              itemCount: _Frequency.values.length,
              itemBuilder: (context, index) {
                final item = _Frequency.values[index];
                return SaListTile(
                  title: SaText(item.label),
                  trailing: item == _frequency ? const SaIcon(icon: AppIcons.check) : null,
                  onTap: () => setState(() => _frequency = item),
                );
              },
            ),
          ],
        ),
      ),
    ),
    SaSection(
      title: const SaText('Standalone'),
      child: SaExpansionTile(
        title: const SaText('Digest preview'),
        subtitle: SaText(_enabled ? _frequency.label : 'Off'),
        children: [
          SaListTile(
            leading: const SaIcon(icon: AppIcons.book),
            title: const SaText('Winter light'),
            subtitle: _summary ? const SaText('A walk through the northern hills.') : null,
          ),
        ],
      ),
    ),
    const Sample(
      'Plain rows',
      SampleStack([
        SaListTile(
          leading: SaIcon(icon: AppIcons.home),
          title: SaText('Library'),
          subtitle: SaText('On this device'),
        ),
        SaDivider(),
        SaListTile(
          leading: SaIcon(icon: AppIcons.book),
          title: SaText('Saved titles'),
          trailing: SaText('12'),
        ),
      ], gap: AppSpacing.s4),
    ),
  ]);
}

class _Surfaces extends StatefulWidget {
  const _Surfaces();

  @override
  State<_Surfaces> createState() => _SurfacesState();
}

class _SurfacesState extends State<_Surfaces> {
  int _notes = 0;
  bool _working = false;

  Future<void> _add(int count) async {
    setState(() => _working = true);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    if (mounted) {
      setState(() {
        _notes += count;
        _working = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => SampleStack([
    SaSection(
      title: const SaText('Action cards'),
      child: SampleRow([
        SaActionCard(
          icon: AppIcons.add,
          label: const SaText('New note'),
          onPressed: _working ? null : () => setState(() => _notes++),
        ),
        SaActionCard(
          icon: AppIcons.book,
          label: const SaText('Import three'),
          isLoading: _working,
          onPressed: () => _add(3),
        ),
      ]),
    ),
    SaSection(
      title: const SaText('Notebook'),
      icon: const SaIcon(icon: AppIcons.book),
      action: SaIconButton.standard(
        tooltip: 'Clear notebook',
        icon: AppIcons.delete,
        tone: SaButtonTone.destructive,
        onPressed: _notes == 0 || _working ? null : () => setState(() => _notes = 0),
      ),
      child: SaCard(
        child: SampleStack([
          if (_notes == 0)
            const SaStateMessage.empty(title: 'No notes')
          else
            SaListTile(title: SaText('Note $_notes'), subtitle: const SaText('Most recent')),
          const SaDivider(),
          SampleRow([
            SaStatisticBox(value: '$_notes', description: 'Notes', icon: AppIcons.edit),
            SaStatisticBox(
              value: '${_notes * 2} min',
              description: 'Reading time',
              icon: AppIcons.book,
            ),
          ]),
        ], gap: AppSpacing.s16),
      ),
    ),
  ]);
}

class _Content extends StatefulWidget {
  const _Content();

  @override
  State<_Content> createState() => _ContentState();
}

class _ContentState extends State<_Content> {
  BoxFit _fit = BoxFit.cover;

  @override
  Widget build(BuildContext context) => SampleStack([
    Sample(
      'Local image',
      SampleStack([
        SaImage(
          image: const SaImageSource.asset('assets/dusk.png'),
          semanticLabel: 'Sunset over layered purple hills',
          fit: _fit,
          height: 212,
          borderRadius: BorderRadius.circular(AppRadius.r12),
        ),
        SampleChoice(
          'Fit',
          const {BoxFit.cover: 'Cover', BoxFit.contain: 'Contain', BoxFit.fill: 'Fill'},
          _fit,
          (value) => setState(() => _fit = value),
        ),
      ], gap: AppSpacing.s12),
    ),
    const Sample(
      'Expandable text · Plain',
      SaExpandableText(
        'At dusk the last light touched the far ridge.\n'
        'Below, the valley filled with shadow.\n'
        'The first lamps lit the path back to town.\n'
        'We reached the station just before dark.',
        expandLabel: 'Show more',
        collapseLabel: 'Show less',
      ),
    ),
    const Sample(
      'Expandable text · Last-line fade',
      SaExpandableText(
        'The morning train followed the river north.\n'
        'Mist hung low over the water.\n'
        'Beyond the bend, a heron unfolded its wings.\n'
        'We watched it glide across the reeds.',
        fade: true,
        expandLabel: 'Show more',
        collapseLabel: 'Show less',
      ),
    ),
    const Sample(
      'Markdown',
      SaMarkdown(
        text: '## Field notes\n\nWalk to the **western ridge** before sunset.\n\n- A small sketchbook\n- One soft pencil\n\n> Look for the last band of light.',
      ),
    ),
  ]);
}

class _Indicators extends StatefulWidget {
  const _Indicators();

  @override
  State<_Indicators> createState() => _IndicatorsState();
}

class _IndicatorsState extends State<_Indicators> {
  int _done = 2;
  bool _gradient = false;
  bool _compact = false;
  SaStateMessageType _type = SaStateMessageType.error;

  @override
  Widget build(BuildContext context) => SampleStack([
    const Sample(
      'Loading',
      SampleStack([
        Center(child: SaLoadingIndicator()),
        SaProgressIndicator(),
        SizedBox(height: 32, child: SaShimmer()),
      ], gap: AppSpacing.s16),
    ),
    Sample(
      'Determinate progress',
      SampleStack([
        SaText('$_done of 5 complete'),
        SaProgressIndicator(
          value: _done / 5,
          shouldAnimateValue: true,
          animationDuration: AppMotion.feedback(context),
          height: 8,
          color: _gradient
              ? SaProgressColor.gradient(
                  LinearGradient(colors: [context.colors.primary, context.colors.tertiary]),
                )
              : null,
        ),
        SampleRow([
          SaButton.tonal(
            onPressed: _done == 5 ? null : () => setState(() => _done++),
            label: const SaText('Advance'),
          ),
          SaButton.text(
            onPressed: _done == 0 ? null : () => setState(() => _done = 0),
            label: const SaText('Reset'),
          ),
        ]),
        SampleToggle('Gradient', _gradient, (value) => setState(() => _gradient = value)),
      ], gap: AppSpacing.s12),
    ),
    Playground.split(
      preview: switch (_type) {
        SaStateMessageType.empty => SaStateMessage.empty(title: 'No drafts', compact: _compact),
        SaStateMessageType.info => SaStateMessage.info(title: 'Local draft', compact: _compact),
        SaStateMessageType.warning => SaStateMessage.warning(
          title: 'Unsaved edits',
          compact: _compact,
        ),
        SaStateMessageType.error => SaStateMessage.error(
          title: 'Save failed',
          compact: _compact,
          buttonText: 'Retry',
          onPressed: () => setState(() => _type = SaStateMessageType.success),
        ),
        SaStateMessageType.success => SaStateMessage.success(
          title: 'Draft saved',
          compact: _compact,
        ),
      },
      controls: [
        SampleChoice(
          'Message',
          const {
            SaStateMessageType.empty: 'Empty',
            SaStateMessageType.info: 'Info',
            SaStateMessageType.warning: 'Warning',
            SaStateMessageType.error: 'Error',
            SaStateMessageType.success: 'Success',
          },
          _type,
          (value) => setState(() => _type = value),
        ),
        SampleToggle('Compact', _compact, (value) => setState(() => _compact = value)),
      ],
    ),
    Sample(
      'Transient feedback',
      SampleRow([
        SaButton.tonal(
          label: const SaText('Message'),
          onPressed: () => ScaffoldMessengerHelper.showMessage(
            context: context,
            title: 'Draft saved',
            icon: AppIcons.success,
          ),
        ),
        SaButton.outlined(
          label: const SaText('Error'),
          onPressed: () => ScaffoldMessengerHelper.showError(
            context: context,
            title: 'Save failed',
            actionLabel: 'Retry',
            onAction: () =>
                ScaffoldMessengerHelper.showMessage(context: context, title: 'Draft saved'),
          ),
        ),
      ]),
    ),
  ]);
}
