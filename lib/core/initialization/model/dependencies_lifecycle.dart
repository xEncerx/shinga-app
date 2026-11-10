import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shinga/core/initialization/model/dependencies.dart';
import 'package:shinga/features/settings/presentation/state/app_settings_controller.dart';

/// Owns application dependencies until the application subtree is removed.
final class DependenciesLifecycle extends StatefulWidget {
  /// Creates a lifecycle owner for [dependencies].
  const DependenciesLifecycle({
    required this.dependencies,
    required this.child,
    super.key,
  });

  /// The long-lived dependencies to release.
  final Dependencies dependencies;

  /// The application widget tree.
  final Widget child;

  @override
  State<DependenciesLifecycle> createState() => _DependenciesLifecycleState();
}

final class _DependenciesLifecycleState extends State<DependenciesLifecycle> {
  late AppSettingsCubit _settings;

  @override
  void initState() {
    super.initState();
    _settings = AppSettingsCubit(widget.dependencies.appSettingsRepository);
  }

  void _releaseAfterConsumers(Dependencies dependencies, AppSettingsCubit settings) {
    scheduleMicrotask(() async {
      try {
        await settings.close();
      } on Object catch (error, stack) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            context: ErrorDescription('while disposing application settings'),
          ),
        );
      }
      try {
        await dependencies.dispose();
      } on Object catch (error, stack) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            context: ErrorDescription('while disposing application dependencies'),
          ),
        );
      }
    });
  }

  @override
  void didUpdateWidget(DependenciesLifecycle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.dependencies, widget.dependencies)) {
      final oldSettings = _settings;
      _settings = AppSettingsCubit(widget.dependencies.appSettingsRepository);
      _releaseAfterConsumers(oldWidget.dependencies, oldSettings);
    }
  }

  @override
  void dispose() {
    _releaseAfterConsumers(widget.dependencies, _settings);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KeyedSubtree(
    key: ObjectKey(widget.dependencies),
    child: BlocProvider.value(value: _settings, child: widget.child),
  );
}
