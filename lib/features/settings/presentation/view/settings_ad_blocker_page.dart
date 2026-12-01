import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';
import 'package:webview_guardian/webview_guardian.dart';

class _FilterField {
  _FilterField({required this.id, this.initialValue = ''});
  final String id;
  final String initialValue;
}

/// A settings page for managing the WebView ad blocker and filter subscriptions.
@RoutePage()
class SettingsAdBlockerPage extends StatefulWidget {
  /// Creates the ad blocker settings page.
  const SettingsAdBlockerPage({super.key});

  @override
  State<SettingsAdBlockerPage> createState() => _SettingsAdBlockerPageState();
}

class _SettingsAdBlockerPageState extends State<SettingsAdBlockerPage> {
  final _formKey = GlobalKey<FormState>();
  final List<_FilterField> _fields = [];
  final Map<String, String?> _savedValues = {};
  int _nextId = 0;
  bool _isInitialized = false;
  bool _clearingCache = false;
  AppSettingsCubit? _settingsCubit;
  StreamSubscription<AppSettingsState>? _settingsSubscription;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cubit = context.read<AppSettingsCubit>();
    if (identical(cubit, _settingsCubit)) return;
    _cancelSettingsSubscription();
    _settingsCubit = cubit;
    if (!_isInitialized) _initializeDraft(cubit.state);
    _settingsSubscription = cubit.stream.listen((state) {
      if (!mounted || _isInitialized || !state.hasLoaded) return;
      setState(() => _initializeDraft(state));
    });
  }

  void _initializeDraft(AppSettingsState state) {
    if (_isInitialized || !state.hasLoaded) return;
    for (final sub in state.settings.adBlockerFilterSubscriptions) {
      _fields.add(_FilterField(id: 'filter_$_nextId', initialValue: sub.url));
      _nextId++;
    }
    _isInitialized = true;
  }

  @override
  void dispose() {
    final cancellation = _settingsSubscription?.cancel();
    if (cancellation != null) _observeCancellation(cancellation);
    super.dispose();
  }

  void _cancelSettingsSubscription() {
    final cancellation = _settingsSubscription?.cancel();
    _settingsSubscription = null;
    if (cancellation != null) _observeCancellation(cancellation);
  }

  void _observeCancellation(Future<void> cancellation) {
    unawaited(
      cancellation.catchError((Object error, StackTrace stack) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            context: ErrorDescription('while cancelling settings observation'),
          ),
        );
      }),
    );
  }

  void _addField() {
    setState(() {
      _fields.add(_FilterField(id: 'filter_$_nextId'));
      _nextId++;
    });
  }

  void _removeField(String id) {
    setState(() {
      _fields.removeWhere((f) => f.id == id);
      _savedValues.remove(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colors;
    final adBlockerT = Translations.of(context).settings.reader.adBlocker;
    final isAdBlockerEnabled = context.select(
      /// Type need here to set the correct state of the cubit.
      // ignore: avoid_types_on_closure_parameters
      (AppSettingsCubit cubit) => cubit.state.settings.isAdBlockerEnabled,
    );
    final adBlocker = context.deps.adBlocker;
    final failure = context.select<AppSettingsCubit, AppFailure?>((cubit) => cubit.state.failure);
    final failureMessage = failure?.toMessage(Translations.of(context));
    final toggleWrite = context.select<AppSettingsCubit, AdBlockerWrite>(
      (cubit) => cubit.state.toggleWrite,
    );
    final filtersWrite = context.select<AppSettingsCubit, AdBlockerWrite>(
      (cubit) => cubit.state.filtersWrite,
    );

    return MultiBlocListener(
      listeners: [
        BlocListener<AppSettingsCubit, AppSettingsState>(
          listenWhen: (previous, current) =>
              previous.toggleWrite != current.toggleWrite &&
              current.toggleWrite is AdBlockerWrite$Failure,
          listener: (context, state) =>
              _writeFailure((state.toggleWrite as AdBlockerWrite$Failure).failure),
        ),
        BlocListener<AppSettingsCubit, AppSettingsState>(
          listenWhen: (previous, current) =>
              previous.filtersWrite != current.filtersWrite &&
              current.filtersWrite is AdBlockerWrite$Failure,
          listener: (context, state) =>
              _writeFailure((state.filtersWrite as AdBlockerWrite$Failure).failure),
        ),
      ],
      child: Scaffold(
        appBar: AppBar(
          title: SaText(adBlockerT.title),
          leading: const SaBackButton(),
        ),
        body: StreamListener(
          stream: context.deps.webViewObserver.errors,
          onData: (context, error) {
            final failure = switch (error) {
              FilterFetchFailed() => const FilterFetchFailure(),
              CacheRestoreFailed() => const CacheRestoreFailure(),
              EngineBuildFailed() => const EngineBuildFailure(),
              EngineInitFailed() => const EngineInitFailure(),
              IsolateCrashError() => const WebViewIsolateCrashFailure(),
            };
            final message = failure.toMessage(Translations.of(context));
            ScaffoldMessengerHelper.showError(
              context: context,
              title: message.title,
              subtitle: message.description,
            );
          },
          child: !_isInitialized
              ? failureMessage == null
                    ? const Center(child: CircularProgressIndicator())
                    : Center(
                        child: SaStateMessage.error(
                          title: failureMessage.title,
                          description: failureMessage.description,
                        ),
                      )
              : SafeArea(
                  child: Form(
                    key: _formKey,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(AppSpacing.s),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SaSwitchListTile(
                            value: isAdBlockerEnabled,
                            title: SaText(
                              isAdBlockerEnabled ? adBlockerT.disable : adBlockerT.enable,
                            ),
                            subtitle: isAdBlockerEnabled
                                ? StreamBuilder(
                                    stream: adBlocker.ruleCountStream,
                                    builder: (_, snapshot) => SaText(
                                      '${adBlockerT.filters}: ${_fields.length} | ${adBlockerT.rules}: ${snapshot.data ?? adBlocker.ruleCount}',
                                    ),
                                  )
                                : null,
                            onChanged: toggleWrite is AdBlockerWrite$Pending
                                ? null
                                : (value) => unawaited(
                                    context.read<AppSettingsCubit>().changeAdBlockerStatus(value),
                                  ),
                          ),
                          SaAnimatedClipRect(
                            open: isAdBlockerEnabled,
                            alignment: Alignment.topCenter,
                            child: Column(
                              spacing: AppSpacing.s,
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SaListTile(
                                  title: SaText(adBlockerT.filterSubscriptions),
                                  tileColor: Colors.transparent,
                                  trailing: SaIconButton(
                                    icon: const SaIcon(
                                      icon: SaIconSource.huge(HugeIconsStrokeRounded.add01),
                                    ),
                                    onPressed: _addField,
                                  ),
                                ),
                                for (final field in _fields)
                                  Row(
                                    key: ValueKey(field.id),
                                    spacing: AppSpacing.s,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: SaFormTextField(
                                          initialValue: field.initialValue,
                                          hintText: 'https://example.com/filter.txt',
                                          // TODO: add url validator later
                                          onSaved: (value) => _savedValues[field.id] = value,
                                        ),
                                      ),
                                      SaIconButton(
                                        icon: SaIcon(
                                          icon: const SaIconSource.huge(
                                            HugeIconsStrokeRounded.delete01,
                                          ),
                                          color: colorScheme.error,
                                        ),
                                        onPressed: () => _removeField(field.id),
                                      ),
                                    ],
                                  ),
                                const SaDivider(),
                                ValueListenableBuilder<bool>(
                                  valueListenable: adBlocker.isReady,
                                  builder: (_, isReady, _) => SaPrimaryButton(
                                    onPressed: filtersWrite is AdBlockerWrite$Pending
                                        ? null
                                        : _onSave,
                                    isLoading: !isReady || filtersWrite is AdBlockerWrite$Pending,
                                    child: SaText(adBlockerT.saveFilters.title),
                                  ),
                                ),
                                SaOpacityButton(
                                  onPressed: _clearingCache ? null : _onClearCache,
                                  backgroundColor: colorScheme.error,
                                  child: SaText(adBlockerT.clearCache.title),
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
      ),
    );
  }

  void _writeFailure(AppFailure failure) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final message = failure.toMessage(Translations.of(context));
    ScaffoldMessengerHelper.showError(
      context: context,
      title: message.title,
      subtitle: message.description,
    );
  }

  void _onSave() {
    final formState = _formKey.currentState;
    if (formState == null || !formState.validate()) return;

    _savedValues.clear();
    formState.save();
    final newSubs = <AdBlockerFilterSubscription>[];

    for (final field in _fields) {
      final url = _savedValues[field.id]?.trim();
      if (url != null && url.isNotEmpty) {
        newSubs.add(AdBlockerFilterSubscription(url: url));
      }
    }

    unawaited(context.read<AppSettingsCubit>().changeAdBlockerFilterSubscriptions(newSubs));
  }

  Future<void> _onClearCache() async {
    final t = Translations.of(context);
    final adBlockerT = t.settings.reader.adBlocker;

    await showDialog<void>(
      context: context,
      builder: (context) => SaConfirmationDialog(
        title: adBlockerT.clearCache.title,
        description: adBlockerT.clearCache.description,
        confirmText: t.common.yes,
        cancelText: t.common.no,
        onConfirm: () => unawaited(_clearCache()),
      ),
    );
  }

  Future<void> _clearCache() async {
    if (_clearingCache) return;
    final adBlocker = context.deps.adBlocker;
    if (!adBlocker.isReady.value) return;
    setState(() => _clearingCache = true);
    try {
      await adBlocker.clearCache();
      if (!mounted) return;
      ScaffoldMessengerHelper.showMessage(
        context: context,
        title: Translations.of(context).settings.reader.adBlocker.clearCache.success,
      );
    } on Object catch (error, stack) {
      FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack));
      if (mounted) {
        final message = const UnknownFailure().toMessage(Translations.of(context));
        ScaffoldMessengerHelper.showError(
          context: context,
          title: message.title,
          subtitle: message.description,
        );
      }
    } finally {
      if (mounted) setState(() => _clearingCache = false);
    }
  }
}
