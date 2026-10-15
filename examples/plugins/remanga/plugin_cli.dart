import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:plugin_protocol/plugin_http.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime/plugin_runtime_testing.dart';
import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';

const _methods = ['getHome', 'getSearchSchema', 'search', 'getTitle', 'getInitialReadUrl'];
const _usage = '''
Usage:
  dart run plugin_cli.dart
  dart run plugin_cli.dart <method> [params-json]

Loads index.dart and manifest.json next to this script.
Methods: getHome, getSearchSchema, search, getTitle, getInitialReadUrl
Title methods accept a JSON string ID; search accepts a Plugin API search request.
Optional settings: SHINGA_PLUGIN_SETTINGS environment variable (JSON object).
The CLI grants the manifest's network hosts. Run only trusted plugins.
Settings are read-only and storage is unavailable; nothing is persisted.''';

const _platform = 'windows';

/// Runs author-written plugins through the same interpreter and HTTP host as the app.
Future<void> main(List<String> args) async {
  if (args.contains('--help') || args.contains('-h')) {
    stdout.writeln(_usage);
    return;
  }
  if (args.length > 2 || (args.isNotEmpty && !_methods.contains(args[0]))) {
    stderr.writeln(_usage);
    exitCode = 64;
    return;
  }
  final network = PluginNetworkService();
  final bindings = PluginInstallationBindings();
  try {
    final catalog = PluginProfileCatalog(
      apiRegistry: PluginApiRegistry(adapters: const [D4rtPluginApiV1Profile()]),
      runtimeAdapters: PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]),
    );
    final inspected =
        await PluginPackageInspector(
          manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
          catalog: catalog,
        ).inspect(
          MemoryPluginPackageReader(
            files: {
              pluginManifestPath: await File.fromUri(
                Platform.script.resolve('manifest.json'),
              ).readAsBytes(),
              'index.dart': await File.fromUri(Platform.script.resolve('index.dart')).readAsBytes(),
            },
          ),
        );
    if (inspected is! ValidPluginPackage) {
      for (final diagnostic in inspected.diagnostics) {
        stderr.writeln('${diagnostic.code}: ${diagnostic.message}');
      }
      exitCode = 1;
      return;
    }
    final settings = jsonDecode(Platform.environment['SHINGA_PLUGIN_SETTINGS'] ?? '{}');
    if (settings is! Map<String, dynamic>) {
      throw const FormatException('SHINGA_PLUGIN_SETTINGS must be a JSON object.');
    }
    if (settings.keys.any(
      (id) => !inspected.manifest.settings.any((setting) => setting.id == id),
    )) {
      throw const FormatException('SHINGA_PLUGIN_SETTINGS contains an undeclared setting.');
    }
    final session = _CliSession(
      PluginHostSnapshot(
        settings: {
          for (final definition in inspected.manifest.settings)
            definition.id: PluginSettingSnapshot(
              definition,
              settings.containsKey(definition.id)
                  ? settings[definition.id]
                  : definition.declaredDefault,
            ),
        },
        platform: _platform,
        locale: LocaleTag.tryParse('ru')!,
      ),
    );
    final host =
        PluginHostComposition(
          bindings: bindings,
          network: network,
          prepareStorage: (_, _) async => session,
        )..bind(
          inspected.artifact,
          inspected.manifest,
          'c' * 32,
          platform: _platform,
          grantedHosts: inspected.manifest.permissions.network?.hosts ?? const [],
        );
    final executor = PluginRuntimeExecutor(
      catalog: catalog,
      scheduler: PluginInvocationScheduler(),
      currentLocale: () => session.snapshot.locale,
      hostCapabilities: host,
    );
    var invocation = 0;
    Future<PluginInvocationResponse> invoke(String method, Object? params) async {
      final response = await executor.invoke(
        artifact: inspected.artifact,
        invocationId: 'cli-${++invocation}',
        method: method,
        params: params,
        limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 30)),
      );
      if (response.isSuccess) {
        stdout.writeln(const JsonEncoder.withIndent('  ').convert(response.result));
      } else {
        stderr.writeln('Error: ${response.error!.code}');
      }
      return response;
    }

    if (args.isNotEmpty) {
      final response = await invoke(args[0], args.length == 2 ? jsonDecode(args[1]) : null);
      if (!response.isSuccess) exitCode = 1;
      return;
    }
    stdout
      ..writeln('Plugin: ${inspected.manifest.id.value}')
      ..writeln('Network access granted to the hosts declared in manifest.json.');
    final input = StreamIterator(stdin.transform(utf8.decoder).transform(const LineSplitter()));
    try {
      await _interactive(input, invoke);
    } finally {
      await input.cancel();
    }
  } on FormatException {
    stderr.writeln('Invalid JSON or parameters. Use --help for the input format.');
    exitCode = 64;
  } on Object catch (error) {
    stderr.writeln('CLI failed (${error.runtimeType}).');
    exitCode = 1;
  } finally {
    await bindings.dispose();
    await network.dispose();
    await network.deferredCleanup;
  }
}

Future<String?> _prompt(StreamIterator<String> input, String label) async {
  stdout.write(label);
  return await input.moveNext() ? input.current.trim() : null;
}

Future<void> _interactive(
  StreamIterator<String> input,
  Future<PluginInvocationResponse> Function(String, Object?) invoke,
) async {
  Map<String, Object?>? lastSearch;
  Object? continuation;
  while (true) {
    stdout.writeln(
      '\n1 getHome\n2 getSearchSchema\n3 search\n4 getTitle\n5 getInitialReadUrl\n6 Next search page\n0 Exit',
    );
    final choice = await _prompt(input, '> ');
    if (choice == null || choice == '0') return;
    try {
      final index = int.tryParse(choice);
      if (index == null || index < 1 || index > 6) {
        stdout.writeln('Choose 0–6.');
        continue;
      }
      if (index == 6) {
        if (lastSearch == null || continuation == null) {
          stdout.writeln('No next page. Run search first.');
          continue;
        }
        final response = await invoke('search', {...lastSearch, 'continuation': continuation});
        if (response.isSuccess) continuation = (response.result! as Map)['nextContinuation'];
        continue;
      }
      final method = _methods[index - 1];
      Object? params;
      if (method == 'getTitle' || method == 'getInitialReadUrl') {
        final id = await _prompt(input, 'Title ID (dir/slug): ');
        if (id == null) return;
        if (id.isEmpty) {
          stdout.writeln('Title ID is required.');
          continue;
        }
        params = id;
      } else if (method == 'search') {
        final query = await _prompt(input, 'Query [empty = all]: ');
        if (query == null) return;
        final rawValues = await _prompt(
          input,
          'Filters as values JSON [empty = {}]; see getSearchSchema: ',
        );
        if (rawValues == null) return;
        final values = jsonDecode(rawValues.isEmpty ? '{}' : rawValues);
        if (values is! Map<String, dynamic>) {
          stdout.writeln('Filters must be a JSON object.');
          continue;
        }
        final sort = await _prompt(input, 'Sort ID [empty = source default]: ');
        if (sort == null) return;
        String? direction;
        if (sort.isNotEmpty) {
          direction = await _prompt(input, 'Direction [asc/desc, default desc]: ');
          if (direction == null) return;
          if (!['', 'asc', 'desc'].contains(direction)) {
            stdout.writeln('Direction must be asc or desc.');
            continue;
          }
        }
        params = <String, Object?>{
          if (query.isNotEmpty) 'query': query,
          'values': values,
          if (sort.isNotEmpty)
            'sort': {'id': sort, 'direction': direction == 'asc' ? 'ascending' : 'descending'},
        };
        // Starting a new search must not retain a previous search's continuation.
        lastSearch = null;
        continuation = null;
      }
      final response = await invoke(method, params);
      if (method == 'search' && response.isSuccess) {
        lastSearch = params! as Map<String, Object?>;
        continuation = (response.result! as Map)['nextContinuation'];
      }
    } on FormatException {
      stdout.writeln('Invalid JSON. No method was called.');
    }
  }
}

final class _CliSession implements PluginHostSession {
  const _CliSession(this.snapshot);

  @override
  final PluginHostSnapshot snapshot;

  @override
  Future<PluginStorageOutcome> call(
    PluginStorageCommand command,
    PluginCancellationToken? cancellationToken,
  ) async => const PluginStorageFailure(PluginStorageFailureCode.capabilityDenied);

  @override
  Future<PluginHttpOutcome> http(
    PluginHttpCommand command,
    PluginCancellationToken? cancellationToken,
  ) async => const PluginHttpFailure(PluginHttpErrorCode.denied);

  @override
  bool log(PluginHostLog entry, String invocationId, int callId) {
    stderr.writeln('[${entry.level.name}] ${entry.message} ${jsonEncode(entry.details)}');
    return true;
  }

  @override
  void dropLogs(int count) => stderr.writeln('Dropped $count plugin logs.');

  @override
  void capture(String code, String invocationId, [int? callId]) => stderr.writeln('Host: $code');
}
