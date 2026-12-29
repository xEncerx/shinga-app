import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';
import 'package:ui_kit_catalog/sample_data.dart';
import 'package:ui_kit_catalog/samples.dart';

/// Validated entry creation and reset.
const Widget entryFormPage = _EntryForm();

/// Paged list and grid with empty and retry scenarios.
const Widget pagingPage = _Paging();

class _EntryForm extends StatefulWidget {
  const _EntryForm();

  @override
  State<_EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<_EntryForm> {
  final _form = GlobalKey<FormState>();
  String _name = '';
  bool _saving = false;
  bool _saved = false;

  Future<void> _submit() async {
    final form = _form.currentState!;
    if (!form.validate()) {
      return;
    }
    form.save();
    setState(() => _saving = true);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    if (mounted) {
      setState(() {
        _saving = false;
        _saved = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: SaCard(
        child: _saved
            ? SampleStack([
                SaStateMessage.success(title: 'Entry saved', description: _name),
                Center(
                  child: SaButton.tonal(
                    onPressed: () => setState(() => _saved = false),
                    label: const SaText('New entry'),
                  ),
                ),
              ])
            : Form(
                key: _form,
                child: SampleStack([
                  const Center(
                    child: SaMotif(size: 96, child: SaIcon(icon: AppIcons.book)),
                  ),
                  SaFormTextField(
                    labelText: 'Entry title',
                    enabled: !_saving,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (value) =>
                        value == null || value.trim().isEmpty ? 'Enter a title' : null,
                    onSaved: (value) => _name = value!.trim(),
                  ),
                  const SaText('Demo code: 1234', textAlign: TextAlign.center),
                  SaFormPinField(
                    length: 4,
                    enabled: !_saving,
                    validator: (value) => value == '1234' ? null : 'Enter 1234',
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                  ),
                  SaButtonGroup(
                    children: [
                      SaButton.text(
                        onPressed: _saving ? null : () => _form.currentState!.reset(),
                        label: const SaText('Reset'),
                      ),
                      SaButton.filled(
                        onPressed: _submit,
                        isLoading: _saving,
                        label: const SaText('Save entry'),
                      ),
                    ],
                  ),
                ], gap: AppSpacing.s16),
              ),
      ),
    ),
  );
}

enum _Source { entries, empty, failure }

class _Paging extends StatefulWidget {
  const _Paging();

  @override
  State<_Paging> createState() => _PagingState();
}

class _PagingState extends State<_Paging> {
  _Source _source = _Source.entries;
  bool _grid = false;

  @override
  Widget build(BuildContext context) => SampleStack([
    SampleChoice(
      'Source',
      const {
        _Source.entries: '36 entries',
        _Source.empty: 'Empty',
        _Source.failure: 'Fail first request',
      },
      _source,
      (value) => setState(() => _source = value),
    ),
    SampleToggle('Grid', _grid, (value) => setState(() => _grid = value)),
    _Collection(key: ValueKey(_source), source: _source, grid: _grid),
  ], gap: AppSpacing.s12);
}

class _Collection extends StatefulWidget {
  const _Collection({required this.source, required this.grid, super.key});

  final _Source source;
  final bool grid;

  @override
  State<_Collection> createState() => _CollectionState();
}

class _CollectionState extends State<_Collection> {
  static const _messages = SaPagingMessages(
    emptyTitle: 'No entries',
    errorTitle: 'Load failed',
    retryLabel: 'Retry',
  );
  List<int> _items = const [];
  bool _loading = false;
  String? _error;
  late bool _fail = widget.source == _Source.failure;

  Future<void> _load() async {
    if (_loading) {
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted) {
      return;
    }
    setState(() {
      _loading = false;
      if (_fail) {
        _error = 'Unavailable';
        _fail = false;
      } else {
        _items = [..._items, for (var i = 1; i <= 12; i++) _items.length + i];
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final more = widget.source != _Source.empty && _items.length < 36;
    return SaSection(
      title: SaText('${_items.length} loaded'),
      child: SizedBox(
        height: 420,
        child: PrimaryScrollController.none(
          child: widget.grid
              ? CustomScrollView(
                  slivers: [
                    SaPagedSliver.grid(
                      items: _items,
                      isLoading: _loading,
                      hasNextPage: more,
                      onLoadMore: _load,
                      error: _error,
                      messages: _messages,
                      prefetchItemCount: 1,
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 180,
                        mainAxisExtent: 128,
                        crossAxisSpacing: AppSpacing.s8,
                        mainAxisSpacing: AppSpacing.s8,
                      ),
                      itemBuilder: (_, item, _) => SaCard(
                        child: Center(child: SaText('#$item', style: AppTextStyle.titleLarge)),
                      ),
                    ),
                  ],
                )
              : SaPagedView.list(
                  items: _items,
                  isLoading: _loading,
                  hasNextPage: more,
                  onLoadMore: _load,
                  error: _error,
                  messages: _messages,
                  prefetchItemCount: 1,
                  itemBuilder: (_, item, _) => SaListTile(
                    leading: const SaIcon(icon: AppIcons.book),
                    title: SaText('Entry $item'),
                    subtitle: SaText(sampleTopics[(item - 1) % sampleTopics.length]),
                  ),
                  separatorBuilder: (_, _) => const SaDivider(),
                ),
        ),
      ),
    );
  }
}
