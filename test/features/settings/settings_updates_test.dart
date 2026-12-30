import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/core/failures/storage_failure.dart';
import 'package:shinga/core/storage/app_database.dart';
import 'package:shinga/core/types/either.dart';
import 'package:shinga/features/settings/data/repositories/app_settings_repository_impl.dart';
import 'package:shinga/features/settings/domain/domain.dart';
import 'package:shinga/features/settings/presentation/state/state.dart';

final class _PendingSettings implements AppSettingsRepository {
  final result = Completer<Either<AppFailure, void>>();

  @override
  Stream<AppSettings> watchSettings() => const Stream.empty();

  @override
  Future<Either<AppFailure, void>> updateSettings(AppSettings Function(AppSettings) update) =>
      result.future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _QueuedSettings implements AppSettingsRepository {
  final pending = <Completer<Either<AppFailure, void>>>[];
  @override
  Stream<AppSettings> watchSettings() => const Stream.empty();
  @override
  Future<Either<AppFailure, void>> updateSettings(AppSettings Function(AppSettings) update) {
    final result = Completer<Either<AppFailure, void>>();
    pending.add(result);
    return result.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _RecoveringSettings implements AppSettingsRepository {
  int attempts = 0;
  final updates = StreamController<AppSettings>();

  @override
  Stream<AppSettings> watchSettings() =>
      ++attempts == 1 ? Stream.error(const StorageReadFailure()) : updates.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('initial read retry resubscribes once and continues observing durable changes', () async {
    final repository = _RecoveringSettings();
    final owner = AppSettingsCubit(repository);
    addTearDown(repository.updates.close);
    addTearDown(owner.close);
    final failure = await owner.stream.firstWhere((state) => state.failure != null);
    expect(failure.hasLoaded, isFalse);
    await Future.wait([owner.retryLoading(), owner.retryLoading()]);
    expect(owner.state.hasLoaded, isFalse);
    expect(owner.state.failure, isNull);
    repository.updates.add(AppSettings.defaults.copyWith(language: AppLanguage.ru));
    expect((await owner.stream.first).settings.language, AppLanguage.ru);
    repository.updates.add(AppSettings.defaults.copyWith(language: AppLanguage.en));
    expect((await owner.stream.first).settings.language, AppLanguage.en);
    expect(repository.attempts, 2);
  });

  test('adblock failure belongs only to its own queued write', () async {
    final repository = _QueuedSettings();
    final controller = AppSettingsCubit(repository);
    final unrelated = controller.changeThemeMode(AppThemeMode.dark);
    final filters = controller.changeAdBlockerFilterSubscriptions(
      [const AdBlockerFilterSubscription(url: 'https://example.org/filter')],
    );
    final duplicate = controller.changeAdBlockerFilterSubscriptions(const []);
    final toggle = controller.changeAdBlockerStatus(true);
    expect(controller.state.filtersWrite, isA<AdBlockerWrite$Pending>());
    expect(controller.state.toggleWrite, isA<AdBlockerWrite$Pending>());
    await Future<void>.delayed(Duration.zero);
    repository.pending.single.complete(const Left(StorageWriteFailure()));
    await unrelated;
    await Future<void>.delayed(Duration.zero);
    expect(controller.state.filtersWrite, isA<AdBlockerWrite$Pending>());
    expect(repository.pending, hasLength(2));
    repository.pending.last.complete(const Left(StorageWriteFailure()));
    await filters;
    expect(controller.state.filtersWrite, isA<AdBlockerWrite$Failure>());
    expect(controller.state.toggleWrite, isA<AdBlockerWrite$Pending>());
    await Future<void>.delayed(Duration.zero);
    expect(repository.pending, hasLength(3));
    repository.pending.last.complete(const Right(null));
    await toggle;
    await duplicate;
    expect(controller.state.toggleWrite, isA<AdBlockerWrite$Idle>());
    await controller.close();
  });

  test('settings diagnostic representation excludes header names and values', () {
    final settings = AppSettings.defaults.copyWith(
      pluginHeaders: {'private-header': 'private-value'},
    );
    expect(settings.toString(), isNot(contains('private-header')));
    expect(settings.toString(), isNot(contains('private-value')));
    expect(
      settings,
      AppSettings.defaults.copyWith(pluginHeaders: {'private-header': 'private-value'}),
    );
  });

  test('concurrent settings changes preserve unrelated committed fields', () async {
    final database = AppDatabase(NativeDatabase.memory());
    final repository = AppSettingsRepositoryImpl(database.appSettingsDao);
    final controller = AppSettingsCubit(repository);
    try {
      await Future.wait([
        controller.changeThemeMode(AppThemeMode.dark),
        controller.changeLanguage(AppLanguage.ru),
        repository.updateSettings(
          (current) => current.copyWith(pluginHeaders: {'x-client': 'shinga'}),
        ),
        controller.changeAdBlockerFilterSubscriptions([
          const AdBlockerFilterSubscription(url: 'https://example.org/first.txt'),
          const AdBlockerFilterSubscription(url: 'https://example.org/second.txt'),
        ]),
      ]);
      final settings = await repository.watchSettings().first;
      expect(settings.themeMode, AppThemeMode.dark);
      expect(settings.pluginHeaders, {'x-client': 'shinga'});
      expect(settings.language, AppLanguage.ru);
      expect(settings.adBlockerFilterSubscriptions.map((item) => item.url), [
        'https://example.org/first.txt',
        'https://example.org/second.txt',
      ]);
    } finally {
      await controller.close();
      await database.close();
    }
  });

  test('admitted write failure is reported during shutdown without late state', () async {
    final repository = _PendingSettings();
    final controller = AppSettingsCubit(repository);
    final reports = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = reports.add;
    try {
      final write = controller.changeThemeMode(AppThemeMode.dark);
      final closing = controller.close();
      repository.result.complete(const Left(StorageWriteFailure()));
      await write;
      await closing;
      expect(reports.single.exception, isA<StorageWriteFailure>());
      expect(controller.isClosed, isTrue);
    } finally {
      FlutterError.onError = previous;
    }
  });
}
