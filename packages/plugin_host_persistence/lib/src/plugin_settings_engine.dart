import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:plugin_host_persistence/src/device_secret_vault.dart';
import 'package:plugin_host_persistence/src/plugin_database.dart';
import 'package:plugin_host_persistence/src/plugin_host_failure.dart';
import 'package:plugin_host_persistence/src/plugin_host_work_cancelled.dart';
import 'package:plugin_host_persistence/src/plugin_installation_store.dart';
import 'package:plugin_host_persistence/src/plugin_log_store.dart';
import 'package:plugin_host_persistence/src/plugin_setting_change.dart';
import 'package:plugin_host_persistence/src/plugin_settings_dao.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';

/// Immutable definitions and ordinary values, without secret plaintext.
final class PluginSettingsView {
  PluginSettingsView._owned(
    this.definitions,
    this.values,
    this.overrideIds,
    this.secretsPresent,
    this.revision,
    this.migratedIds,
  );

  /// Effective ordinary value after a setting is reset, or null when unset.
  static Object? resetValue(PluginSettingDefinition definition) =>
      definition.declaredDefault ??
      switch (definition) {
        SelectPluginSettingDefinition(:final options) => options.first.value,
        MultiSelectPluginSettingDefinition() => const <String>[],
        _ => null,
      };

  /// Manifest declarations in original order.
  final List<PluginSettingDefinition> definitions;

  /// Ordinary saved or default values.
  final Map<String, Object?> values;

  /// Ordinary values backed by a reconciled row, even when equal to a default.
  final Set<String> overrideIds;

  /// IDs of configured secrets; never secret contents.
  final Set<String> secretsPresent;

  /// Settings compare-and-swap revision.
  final int revision;

  /// IDs changed by reconciliation, retained until explicitly acknowledged.
  final Set<String> migratedIds;
}

/// Owns reconciliation, captured patches and secret-effect admission.
final class PluginSettingsEngine {
  /// Uses the canonical installation, device-key and diagnostic owners.
  PluginSettingsEngine(this._store, this._vault, this._logs);

  final PluginInstallationStore _store;
  final DeviceSecretVault _vault;
  final PluginLogStore _logs;
  final _active = <Future<void>>{};
  Future<void>? _disposal;
  final _migrationNotices = <String, Map<String, int>>{};

  /// Acknowledges only notices included in a view actually presented by the UI.
  ///
  /// Later reconciliation revisions remain pending.
  void acknowledgeMigration(String id, int revision) {
    final pending = _migrationNotices[id];
    pending?.removeWhere((_, changedAt) => changedAt <= revision);
    if (pending?.isEmpty ?? false) _migrationNotices.remove(id);
  }

  void _retainMigration(String id, PluginSettingsView view) {
    if (view.migratedIds.isEmpty) return;
    final pending = _migrationNotices.putIfAbsent(id, () => {});
    for (final field in view.migratedIds) {
      pending[field] = view.revision;
    }
  }

  PluginSettingsView _withNotices(String id, PluginSettingsView view) => PluginSettingsView._owned(
    view.definitions,
    view.values,
    view.overrideIds,
    view.secretsPresent,
    view.revision,
    Set.unmodifiable(_migrationNotices[id]?.keys ?? const <String>[]),
  );

  /// Reads a non-sensitive view after applying any local manifest migration.
  ///
  /// Removing stale or retyped ciphertext waits for vault authority but does
  /// not read the device key. Genuinely secret-free reconciliation stays local
  /// to its installation and does not wait for another installation's recovery.
  Future<PluginSettingsView> read(String id, PluginManifest manifest) {
    if (_disposal != null) return Future.error(StateError('Settings engine is disposed'));
    final schema = _SettingsSchema(manifest.settings);
    return _withSettings(
      id,
      schema,
      needsVault: (_) => false,
      effect: (_, plan) => _withNotices(id, plan.view),
    );
  }

  /// Captures input before awaiting, then migrates before comparing revisions.
  ///
  /// Ordinary values (including selection lists) are owned before admission.
  /// Reconciliation is durable even if the subsequent revision check fails.
  /// Patch steps retain caller order for validation and key-error precedence;
  /// all row replacements and the patch revision commit together or not at all.
  Future<PluginSettingsView> patch(
    String id,
    PluginManifest manifest, {
    required int expectedRevision,
    required List<PluginSettingChange> changes,
  }) {
    if (_disposal != null) return Future.error(StateError('Settings engine is disposed'));
    final schema = _SettingsSchema(manifest.settings);
    final patch = _SettingsPatch.capture(schema, changes);
    return _withSettings(
      id,
      schema,
      needsVault: (plan) => plan.view.revision == expectedRevision && patch.needsVault(plan.view),
      effect: (handle, plan) async {
        final current = plan.view;
        if (current.revision != expectedRevision) throw const PluginSettingsConflict();
        final values = Map<String, Object?>.of(current.values);
        final secrets = Set<String>.of(current.secretsPresent);
        final writes = <PluginSettingsWrite>[];
        final plaintexts = <String>[];
        for (final step in patch.steps) {
          switch (step) {
            case _OrdinaryPatchStep(:final write):
              values[write.id] = write.value;
              writes.add(write);
            case _UnsetPatchStep(:final definition):
              if (definition.kind == PluginSettingKind.secret && secrets.contains(definition.id)) {
                await _vault.key(create: false);
              }
              values.remove(definition.id);
              secrets.remove(definition.id);
              writes.add(PluginDeleteSettingWrite(definition.id));
            case _SecretPatchStep(:final definition, :final value):
              final sealed = await _vault.seal(id, definition.id, value);
              writes.add(PluginSecretSettingWrite(definition.id, sealed));
              secrets.add(definition.id);
              plaintexts.add(value);
            case _InvalidPatchStep():
              throw const PluginSettingsInvalid();
          }
        }
        for (final rule in schema.byId.values) {
          final definition = rule.definition;
          if (definition.required &&
              (definition.kind == PluginSettingKind.secret
                  ? !secrets.contains(definition.id)
                  : !values.containsKey(definition.id) && rule.defaultWrite == null)) {
            throw const PluginSettingsInvalid();
          }
        }
        await handle.settings.replace(writes, current.revision + 1);
        _logs.retainSecrets(id, plaintexts);
        return _withNotices(id, (await _ReconciliationPlan.read(handle.settings, schema)).view);
      },
    );
  }

  /// Captures coherent settings for the environment already fixed at admission.
  Future<PluginHostSnapshot?> capture(
    String id,
    PluginManifest manifest, {
    required String platform,
    required LocaleTag locale,
    PluginCancellationToken? cancellationToken,
  }) async {
    if (_disposal != null || (cancellationToken?.isCancelled ?? false)) return null;
    final schema = _SettingsSchema(manifest.settings);
    try {
      return await _withSettings<PluginHostSnapshot?>(
        id,
        schema,
        cancellationToken: cancellationToken,
        needsVault: (plan) {
          for (final definition in schema.definitions) {
            if (definition.kind != PluginSettingKind.secret) continue;
            if (plan.view.secretsPresent.contains(definition.id)) return true;
            if (definition.required) return false;
          }
          return false;
        },
        effect: (handle, plan) async {
          final settings = <String, PluginSettingSnapshot>{};
          final plaintexts = <String>[];
          var ordinaryRequiredMissing = false;
          for (final definition in schema.definitions) {
            _checkCancellation(cancellationToken);
            if (definition.kind == PluginSettingKind.secret) {
              String? value;
              if (plan.view.secretsPresent.contains(definition.id)) {
                final sealed = await handle.settings.readSecret(definition.id);
                _checkCancellation(cancellationToken);
                value = await _vault.unseal(id, definition.id, sealed);
                _checkCancellation(cancellationToken);
                plaintexts.add(value);
              }
              if (definition.required && value == null) return null;
              settings[definition.id] = PluginSettingSnapshot(definition, value);
            } else {
              final setting = plan.ordinary[definition.id]?.setting;
              if (definition.required && setting == null) ordinaryRequiredMissing = true;
              settings[definition.id] = setting ?? PluginSettingSnapshot(definition, null);
            }
          }
          if (ordinaryRequiredMissing) return null;
          _checkCancellation(cancellationToken);
          final snapshot = PluginHostSnapshot(
            settings: settings,
            platform: platform,
            locale: locale,
            settingsRevision: plan.view.revision,
          );
          _logs.retainSecrets(id, plaintexts);
          return snapshot;
        },
      );
    } on PluginHostWorkCancelled {
      return null;
    }
  }

  Future<T> _withSettings<T>(
    String id,
    _SettingsSchema schema, {
    required bool Function(_ReconciliationPlan) needsVault,
    required FutureOr<T> Function(PluginInstallationHandle, _ReconciliationPlan) effect,
    PluginCancellationToken? cancellationToken,
  }) async {
    if (_disposal != null) throw StateError('Settings engine is disposed');
    final finished = Completer<void>();
    _active.add(finished.future);
    try {
      final admission = await _store.execute<_SettingsAdmission<T>>(
        id,
        (handle) async {
          final plan = await _ReconciliationPlan.read(handle.settings, schema);
          _checkCancellation(cancellationToken);
          if (plan.affectsCiphertext || needsVault(plan)) return _RequiresVault<T>();
          await plan.apply(handle.settings, cancellationToken);
          _retainMigration(id, plan.view);
          _checkCancellation(cancellationToken);
          return _SettingsCompleted(await effect(handle, plan));
        },
        cancellationToken: cancellationToken,
      );
      switch (admission) {
        case _SettingsCompleted<T>(:final value):
          return value;
        case _RequiresVault<T>():
          // Discovery had no secret effect. Its installation scope is already
          // released before authority is acquired; execute a fresh coherent plan.
          return await _vault.admit<T>(
            () => _store.execute<T>(
              id,
              (handle) async {
                final plan = await _ReconciliationPlan.read(handle.settings, schema);
                _checkCancellation(cancellationToken);
                await plan.apply(handle.settings, cancellationToken);
                _retainMigration(id, plan.view);
                _checkCancellation(cancellationToken);
                return await effect(handle, plan);
              },
              cancellationToken: cancellationToken,
            ),
            cancellationToken: cancellationToken,
          );
      }
    } finally {
      _active.remove(finished.future);
      finished.complete();
    }
  }

  /// Stops new admission and waits for already accepted settings operations.
  Future<void> dispose() => _disposal ??= _drain();

  Future<void> _drain() async {
    while (_active.isNotEmpty) {
      await _active.first;
    }
  }
}

final class _SettingsSchema {
  _SettingsSchema(this.definitions) {
    for (final definition in definitions) {
      byId[definition.id] = _SettingRule(definition);
    }
  }

  final List<PluginSettingDefinition> definitions;
  final byId = <String, _SettingRule>{};
}

final class _SettingRule {
  _SettingRule(this.definition)
    : allowed = switch (definition) {
        MultiSelectPluginSettingDefinition(:final options) => {
          for (final option in options) option.value,
        },
        _ => null,
      } {
    final value = PluginSettingsView.resetValue(definition);
    defaultWrite = PluginOrdinarySettingWrite.tryCreate(definition, value);
  }

  final PluginSettingDefinition definition;
  late final PluginOrdinarySettingWrite? defaultWrite;
  final Set<String>? allowed;
}

final class _ReconciliationPlan {
  _ReconciliationPlan(this.view, this.ordinary, this.writes, this.affectsCiphertext);

  final PluginSettingsView view;
  final Map<String, PluginOrdinarySettingWrite> ordinary;
  final List<PluginSettingsWrite> writes;
  final bool affectsCiphertext;

  static Future<_ReconciliationPlan> read(
    PluginSettingsDao settings,
    _SettingsSchema schema,
  ) async {
    final state = await settings.read();
    final stored = <String, PluginSetting>{for (final row in state.rows) row.id: row};
    final ordinary = <String, PluginOrdinarySettingWrite>{};
    final migrated = <String>{};
    for (final row in state.rows) {
      if (!schema.byId.containsKey(row.id)) migrated.add(row.id);
    }
    for (final id in state.secrets) {
      if (schema.byId[id]?.definition.kind != PluginSettingKind.secret) migrated.add(id);
    }
    for (final rule in schema.byId.values) {
      final definition = rule.definition;
      final row = stored[definition.id];
      if (definition.kind == PluginSettingKind.secret) {
        if (row != null) migrated.add(definition.id);
        continue;
      }
      if (state.secrets.contains(definition.id)) migrated.add(definition.id);
      Object? saved;
      if (row != null && row.kind == PluginSettingsDao.storageKind(definition.kind)) {
        try {
          saved = jsonDecode(row.value);
        } on FormatException {
          // A malformed retained value follows the existing default migration.
        }
      }
      if (saved is List && rule.allowed != null) {
        final selected = <String>[];
        for (final item in saved) {
          if (item is String && rule.allowed!.contains(item)) selected.add(item);
        }
        saved = selected.isEmpty && saved.isNotEmpty ? rule.defaultWrite?.value : selected;
      }
      final replacement =
          PluginOrdinarySettingWrite.tryCreate(definition, saved) ?? rule.defaultWrite;
      if (replacement != null) ordinary[definition.id] = replacement;
      if (row != null &&
          (row.kind != PluginSettingsDao.storageKind(definition.kind) ||
              replacement == null ||
              replacement.encodedValue != row.value)) {
        migrated.add(definition.id);
      }
    }
    final writes = <PluginSettingsWrite>[
      for (final id in migrated) ordinary[id] ?? PluginDeleteSettingWrite(id),
    ];
    final view = PluginSettingsView._owned(
      schema.definitions,
      UnmodifiableMapView<String, Object?>({
        for (final entry in ordinary.entries) entry.key: entry.value.value,
      }),
      UnmodifiableSetView({
        for (final id in ordinary.keys)
          if (stored.containsKey(id) || migrated.contains(id)) id,
      }),
      UnmodifiableSetView(state.secrets.difference(migrated)),
      state.revision + (migrated.isEmpty ? 0 : 1),
      UnmodifiableSetView(migrated),
    );
    return _ReconciliationPlan(view, ordinary, writes, migrated.any(state.secrets.contains));
  }

  Future<void> apply(PluginSettingsDao settings, PluginCancellationToken? cancellationToken) async {
    if (writes.isNotEmpty) {
      await settings.replace(writes, view.revision, cancellationToken: cancellationToken);
    }
  }
}

sealed class _SettingsAdmission<T> {}

final class _SettingsCompleted<T> extends _SettingsAdmission<T> {
  _SettingsCompleted(this.value);

  final T value;
}

final class _RequiresVault<T> extends _SettingsAdmission<T> {}

final class _SettingsPatch {
  _SettingsPatch(this.steps);

  factory _SettingsPatch.capture(_SettingsSchema schema, List<PluginSettingChange> changes) {
    final steps = <_PatchStep>[];
    final ids = <String>{};
    final length = changes.length;
    for (final change in changes) {
      final definition = schema.byId[change.id]?.definition;
      if (steps.length >= length ||
          changes.length != length ||
          !ids.add(change.id) ||
          definition == null) {
        steps.add(const _InvalidPatchStep());
        break;
      }
      switch (change) {
        case SetPluginSetting(:final value):
          final write = PluginOrdinarySettingWrite.tryCreate(definition, value);
          if (write == null) {
            steps.add(const _InvalidPatchStep());
          } else {
            steps.add(_OrdinaryPatchStep(write));
          }
        case RemovePluginSetting():
          steps.add(_UnsetPatchStep(definition));
        case ReplacePluginSecret(:final value):
          steps.add(
            definition is SecretPluginSettingDefinition
                ? _SecretPatchStep(definition, value)
                : const _InvalidPatchStep(),
          );
      }
      if (steps.last is _InvalidPatchStep) break;
    }
    if ((steps.length != length || changes.length != length) &&
        (steps.isEmpty || steps.last is! _InvalidPatchStep)) {
      steps.add(const _InvalidPatchStep());
    }
    return _SettingsPatch(steps);
  }

  final List<_PatchStep> steps;

  bool needsVault(PluginSettingsView view) {
    for (final step in steps) {
      switch (step) {
        case _SecretPatchStep():
          return true;
        case _UnsetPatchStep(:final definition):
          if (definition.kind == PluginSettingKind.secret &&
              view.secretsPresent.contains(definition.id)) {
            return true;
          }
        case _OrdinaryPatchStep():
          break;
        case _InvalidPatchStep():
          return false;
      }
    }
    return false;
  }
}

sealed class _PatchStep {
  const _PatchStep();
}

final class _OrdinaryPatchStep extends _PatchStep {
  const _OrdinaryPatchStep(this.write);

  final PluginOrdinarySettingWrite write;
}

final class _UnsetPatchStep extends _PatchStep {
  const _UnsetPatchStep(this.definition);

  final PluginSettingDefinition definition;
}

final class _SecretPatchStep extends _PatchStep {
  const _SecretPatchStep(this.definition, this.value);

  final SecretPluginSettingDefinition definition;
  final String value;
}

final class _InvalidPatchStep extends _PatchStep {
  const _InvalidPatchStep();
}

void _checkCancellation(PluginCancellationToken? token) {
  if (token?.isCancelled ?? false) throw const PluginHostWorkCancelled();
}
