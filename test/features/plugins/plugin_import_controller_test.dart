import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/features/plugins/presentation/state/plugin_library/plugin_library_controller.dart';

final class _Manager implements PluginManagerApi {
  @override
  List<InstalledPlugin> get installed => const [];
  @override
  Stream<List<InstalledPlugin>> watchInstalled() => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Candidate implements PluginInstallDecision {
  bool discarded = false;
  @override
  void discard() => discarded = true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _DelayedAcquisition implements PluginPackageAcquisition {
  final pending = Completer<PluginInstallDecision>();
  int closes = 0;
  @override
  PluginPackageOpenState get state => PluginPackageOpenState.passwordRequired;
  @override
  Future<PluginInstallDecision> prepare({String? password}) => pending.future;
  @override
  void close() => closes++;
}

final class _Acquisition implements PluginPackageAcquisition {
  _Acquisition();
  int attempts = 0;
  int closes = 0;
  final candidate = _Candidate();
  @override
  PluginPackageOpenState get state => PluginPackageOpenState.passwordRequired;
  @override
  Future<PluginInstallDecision> prepare({String? password}) async {
    attempts++;
    if (attempts == 1) throw const PluginArchiveDecryptionFailed();
    return candidate;
  }

  @override
  void close() => closes++;
}

void main() {
  test('cancelling preparation releases the package and discards a late candidate', () async {
    final owner = PluginLibraryController(_Manager());
    final acquisition = _DelayedAcquisition();
    await owner.begin(() async => acquisition);
    final work = owner.prepare(password: 'private-password');
    owner.cancel();
    final candidate = _Candidate();
    acquisition.pending.complete(candidate);
    await work;
    expect(acquisition.closes, 1);
    expect(candidate.discarded, isTrue);
    expect(owner.state.interaction, isA<PluginImport$Idle>());
    await owner.close();
  });

  test('wrong password remains retryable without publishing the secret', () async {
    final owner = PluginLibraryController(_Manager());
    final acquisition = _Acquisition();
    final observed = <PluginLibraryState>[];
    final subscription = owner.stream.listen(observed.add);
    await owner.begin(() async => acquisition);
    expect(owner.state.interaction, isA<PluginImport$Password>());
    await owner.prepare(password: 'private-password');
    expect(owner.state.interaction, isA<PluginImport$PasswordFailure>());
    await owner.prepare(password: 'private-password');
    expect(
      (owner.state.interaction as PluginImport$Candidate).candidate,
      same(acquisition.candidate),
    );
    expect(observed.join(), isNot(contains('private-password')));
    owner.cancel();
    expect(acquisition.closes, 1);
    await subscription.cancel();
    await owner.close();
  });

  test('cancelling acquisition closes a package that arrives late', () async {
    final owner = PluginLibraryController(_Manager());
    final incoming = Completer<PluginPackageAcquisition?>();
    final work = owner.begin(() => incoming.future);
    owner.cancel();
    final acquisition = _Acquisition();
    incoming.complete(acquisition);
    await work;
    expect(acquisition.closes, 1);
    expect(owner.state.interaction, isA<PluginImport$Idle>());
    await owner.close();
  });
}
