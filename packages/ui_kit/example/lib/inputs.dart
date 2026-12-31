import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';
import 'package:ui_kit_catalog/sample_data.dart';
import 'package:ui_kit_catalog/samples.dart';

/// Text, numeric, PIN and color editors.
const Widget inputsPage = _Inputs();

/// Single, multiple and three-state choices.
const Widget selectionPage = _Selection();

class _Inputs extends StatefulWidget {
  const _Inputs();

  @override
  State<_Inputs> createState() => _InputsState();
}

class _InputsState extends State<_Inputs> {
  bool _disabled = false;
  bool _readOnly = false;
  bool _error = false;
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  bool _password = false;
  int _digits = 0;
  static const _initial = ['History', 'Writing, editing'];
  List<String> _values = _initial;

  @override
  Widget build(BuildContext context) => SampleStack([
    Playground.split(
      preview: SaTextField(
        labelText: 'Sample text',
        hintText: 'Write a note',
        enabled: !_disabled,
        readOnly: _readOnly,
        errorText: _error ? 'A note is required' : null,
        isPassword: _password,
        passwordToggleLabel: (visible) => visible ? 'Hide text' : 'Show text',
        prefixIcon: const SaIcon(icon: AppIcons.edit),
      ),
      controls: [
        SampleToggle('Obscure', _password, (value) => setState(() => _password = value)),
        SampleToggle('Error', _error, (value) => setState(() => _error = value)),
        SampleToggle('Read only', _readOnly, (value) => setState(() => _readOnly = value)),
        SampleToggle('Disabled', _disabled, (value) => setState(() => _disabled = value)),
      ],
    ),
    Sample(
      'Search and multiline editing',
      SampleStack([
        SaTextField(
          controller: _query,
          hintText: 'Search notes',
          clearLabel: 'Clear search',
          prefixIcon: const SaIcon(icon: AppIcons.search),
          textInputAction: TextInputAction.search,
        ),
        SaTextField(
          labelText: 'Description',
          hintText: 'Write several lines',
          minLines: 2,
          maxLines: 6,
          enabled: !_disabled,
          readOnly: _readOnly,
          errorText: _error ? 'A description is required' : null,
        ),
      ]),
    ),
    Sample(
      'Chip input',
      SampleStack([
        SaChipInput(
          values: _values,
          enabled: !_disabled,
          addLabel: 'Add a topic',
          editLabel: 'Edit topic',
          submitLabel: 'Accept topic',
          removeLabel: (value) => 'Remove $value',
          onChanged: (values) => setState(() => _values = values),
        ),
        SaText(_values.join(' · ')),
        SampleToggle('Disabled', _disabled, (value) => setState(() => _disabled = value)),
        SaButton.text(
          label: const SaText('Reset topics'),
          onPressed: () => setState(() => _values = _initial),
        ),
      ]),
    ),
    Sample(
      'PIN',
      SampleStack([
        Center(
          child: SaPinField(
            length: 4,
            onChanged: (value) => setState(() => _digits = value.length),
          ),
        ),
        SaText(
          _digits == 4 ? 'Entry complete' : '$_digits of 4 entered',
          textAlign: TextAlign.center,
        ),
      ], gap: AppSpacing.s12),
    ),
    const _Range(),
    const _ColorEditor(),
  ]);
}

class _Range extends StatefulWidget {
  const _Range();

  @override
  State<_Range> createState() => _RangeState();
}

class _RangeState extends State<_Range> {
  final _form = GlobalKey<FormState>();
  SaNumericDraft _lower = SaNumericDraft.parse('');
  SaNumericDraft _upper = SaNumericDraft.parse('');

  @override
  Widget build(BuildContext context) => Sample(
    'Numeric range',
    Form(
      key: _form,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: SampleStack([
        SaNumericRange(
          lower: SaNumericField(
            label: 'From',
            invalidText: 'Enter a number',
            onChanged: (draft) => setState(() => _lower = draft),
          ),
          upper: SaNumericField(
            label: 'To',
            invalidText: 'Enter a number',
            onChanged: (draft) => setState(() => _upper = draft),
            validator: (draft) {
              final low = _lower.value;
              final high = draft.value;
              return low != null && high != null && high < low ? 'Below minimum' : null;
            },
          ),
        ),
        SaText(
          'From: ${_lower.value ?? _lower.status.name} · To: ${_upper.value ?? _upper.status.name}',
        ),
      ], gap: AppSpacing.s12),
    ),
  );
}

class _ColorEditor extends StatefulWidget {
  const _ColorEditor();

  @override
  State<_ColorEditor> createState() => _ColorEditorState();
}

class _ColorEditorState extends State<_ColorEditor> {
  Color? _color;
  bool _alpha = true;

  @override
  Widget build(BuildContext context) {
    final color = _color ?? context.colors.primary;
    return Sample(
      'Color picker',
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: SampleStack([
            SampleRow([
              DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(color: context.colors.outline),
                ),
                child: const SizedBox.square(dimension: 40),
              ),
              SaText(argbLabel(color)),
            ]),
            SampleRow([
              for (final sample in [
                context.colors.primary,
                context.colors.secondary,
                context.colors.tertiary,
              ])
                SaColorSwatch(
                  color: sample,
                  label: argbLabel(sample),
                  selected: color == sample,
                  onTap: () => setState(() => _color = sample),
                ),
            ]),
            SaColorPicker(
              value: color,
              enableAlpha: _alpha,
              onChanged: (value) => setState(() => _color = value),
            ),
            SampleToggle('Alpha channel', _alpha, (value) => setState(() => _alpha = value)),
            Align(
              alignment: Alignment.centerLeft,
              child: SaButton.outlined(
                label: const SaText('Edit in dialog'),
                onPressed: () async {
                  final result = await showSaColorPickerDialog(
                    context: context,
                    initialColor: color,
                    title: 'Choose color',
                    cancelLabel: 'Cancel',
                    confirmLabel: 'Apply',
                    enableAlpha: _alpha,
                  );
                  if (mounted && result != null) {
                    setState(() => _color = result);
                  }
                },
              ),
            ),
          ], gap: AppSpacing.s12),
        ),
      ),
    );
  }
}

class _Selection extends StatefulWidget {
  const _Selection();

  @override
  State<_Selection> createState() => _SelectionState();
}

class _SelectionState extends State<_Selection> {
  bool? _available;
  bool _grid = true;
  String _topic = sampleTopics.first;
  SaSelectionIntent _include = SaSelectionIntent.neutral;
  SaSelectionIntent _filter = SaSelectionIntent.neutral;
  final _tags = <String>{};

  @override
  Widget build(BuildContext context) => SampleStack([
    Sample(
      'Single choice',
      SampleStack([
        SaChoiceCards<bool>(
          value: _grid,
          onChanged: (value) => setState(() => _grid = value),
          choices: const [
            (value: false, label: 'List', preview: SaIcon(icon: AppIcons.book)),
            (
              value: true,
              label: 'Grid',
              preview: SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.gridView)),
            ),
          ],
        ),
        SampleChoice(
          'Topic',
          {for (final topic in sampleTopics) topic: topic},
          _topic,
          (value) => setState(() => _topic = value),
        ),
        SaOptionalBooleanSelector(
          value: _available,
          unsetLabel: 'All',
          falseLabel: 'Unread',
          trueLabel: 'Read',
          onChanged: (value) => setState(() => _available = value),
        ),
        SaText(
          '$_topic · ${switch (_available) {
            null => 'All entries',
            true => 'Read only',
            false => 'Unread only',
          }}',
        ),
      ], gap: AppSpacing.s16),
    ),
    Sample(
      'Chips',
      SampleStack([
        SaChipGroup(
          maxVisibleChips: 3,
          expandButtonLabel: 'More',
          collapseButtonLabel: 'Less',
          chips: [
            for (final topic in sampleTopics)
              SaChip(
                label: topic,
                selected: _tags.contains(topic),
                leadingIcon: topic == sampleTopics.first ? AppIcons.book : null,
                negative: topic == sampleTopics.last,
                onTap: () => setState(() {
                  if (!_tags.add(topic)) {
                    _tags.remove(topic);
                  }
                }),
              ),
          ],
        ),
        Wrap(
          spacing: AppSpacing.s8,
          runSpacing: AppSpacing.s8,
          children: [
            const SaChip(label: 'Indexing', leadingIcon: AppIcons.info),
            const SaChip(label: 'Unavailable', selected: false),
            const SaChip(label: 'Disabled', selected: true),
            for (final tag in _tags)
              SaChip(
                label: tag,
                onRemove: () => setState(() => _tags.remove(tag)),
                removeLabel: 'Remove $tag',
              ),
          ],
        ),
      ], gap: AppSpacing.s12),
    ),
    Sample(
      'Filter intent',
      SampleStack([
        SaIntentSwitchListTile(
          title: 'Favorites',
          includeLabel: 'Required',
          value: _include,
          onChanged: (value) => setState(() => _include = value),
        ),
        const SaDivider(),
        SaIntentSwitchListTile(
          title: 'Archived',
          includeLabel: 'Required',
          excludeLabel: 'Excluded',
          value: _filter,
          onChanged: (value) => setState(() => _filter = value),
        ),
      ], gap: AppSpacing.s4),
    ),
  ]);
}
