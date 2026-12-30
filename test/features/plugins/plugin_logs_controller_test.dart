import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_host_persistence/src/plugin_log_store.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/features/plugins/presentation/infrastructure/plugin_log_text.dart';
import 'package:shinga/features/plugins/presentation/state/plugin_logs/plugin_logs_controller.dart';

const reference = SourceReference(pluginId: 'test.plugin', installationId: 'one');

final class _Manager implements PluginManagerApi {
  final store = PluginLogStore();
  int reads = 0;
  @override
  PluginLogView readLogs(SourceReference reference, {String? level}) {
    reads++;
    return store.read(reference.installationId, level: level);
  }

  @override
  Stream<PluginLogEntry> watchLogs(SourceReference reference) =>
      store.watch(reference.installationId);
  @override
  void clearLogs(SourceReference reference) => store.clear(reference.installationId);
  void add(String message) => store.add(
    'one',
    'test.plugin',
    '1',
    'invocation',
    PluginHostLog.tryCreate(level: PluginHostLogLevel.info, message: message)!,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('active snapshots stay bounded, clear, and refresh after inactivity', () async {
    final manager = _Manager();
    final controller = PluginLogsController(manager, reference)..setActive(true);
    for (var i = 0; i < 300; i++) {
      manager.add('$i');
    }
    expect(controller.state.view!.entries.length, 256);
    expect(controller.state.view!.entries.first.message, '44');
    expect(manager.reads, 301);
    controller.setActive(false);
    manager.add('hidden');
    expect(controller.state.view!.entries.last.message, '299');
    controller.setActive(true);
    expect(controller.state.view!.entries.last.message, 'hidden');
    controller.clear();
    expect(controller.state.view!.entries, isEmpty);
    manager.add('new');
    expect(controller.state.view!.entries.single.message, 'new');
    await controller.close();
    manager.store.dispose();
  });

  test('search combines nested details with multi-level selection and admission order', () async {
    final manager = _Manager();
    manager.store.add(
      'one',
      'test.plugin',
      '1',
      'call',
      PluginHostLog.tryCreate(
        level: PluginHostLogLevel.info,
        message: 'first',
        details: {
          'nested': ['Needle'],
        },
      )!,
    );
    manager.store.add(
      'one',
      'test.plugin',
      '1',
      'call',
      PluginHostLog.tryCreate(level: PluginHostLogLevel.warn, message: 'second needle')!,
    );
    manager.add('third');
    final controller = (PluginLogsController(manager, reference)..setActive(true))
      ..search('NEEDLE');
    expect(controller.state.filtered.map((e) => e.message), ['second needle', 'first']);
    controller.toggleLevel('info');
    expect(controller.state.filtered.map((e) => e.message), ['first']);
    controller
      ..toggleLevel('warn')
      ..reverse();
    expect(controller.state.filtered.map((e) => e.message), ['first', 'second needle']);
    final copied = controller.state.filtered.map((entry) => entry.copyText).join('\n\n');
    expect(copied, contains('first\n{\n  "nested": [\n    "Needle"\n  ]\n}'));
    expect(copied, endsWith('[warn] second needle'));
    expect(copied, isNot(contains('third')));
    controller
      ..toggleLevel('info')
      ..toggleLevel('warn');
    expect(controller.state.filtered.length, 2);
    controller
      ..toggleLevel('error')
      ..showAllLevels();
    expect(controller.state.filtered.map((e) => e.message), ['first', 'second needle']);
    await controller.close();
    manager.store.dispose();
  });
}
