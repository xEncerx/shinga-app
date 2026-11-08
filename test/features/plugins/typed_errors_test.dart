import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/domain/failures/app_failure.dart';
import 'package:shinga/features/plugins/data/plugin_application.dart';
import 'package:shinga/features/plugins/data/source_error_mapper.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';

final class _Diagnostic implements PluginDiagnostic {
  const _Diagnostic();
  @override
  String get code => 'fixture.invalid';
  @override
  String get message => 'Safe structural diagnostic.';
  @override
  DiagnosticSeverity get severity => DiagnosticSeverity.error;
}

/// Exercises consumer recovery and diagnostic trust at the application boundary.
void main() {
  test('transport category grants recovery authority, never diagnostic spelling', () {
    for (final code in [
      'search.schema_pending',
      'application.validation_rejected',
      'invocation.cancelled',
      'execution.timeout',
      'source.unavailable',
      'configuration-required',
      'unknown.provider_diagnostic',
    ]) {
      final result = SourceErrorMapper.fromTransport(
        PluginError(category: PluginErrorCategory.pluginException, code: code),
      );
      final reason = result!;
      expect(reason, isA<SourceProviderFailure>());
      expect(reason.diagnostic!.category, PluginErrorCategory.pluginException);
      expect(reason.diagnostic!.diagnosticCode, code);
      expect(reason.code, 'SourceProviderFailure');
      expect(reason, isA<AppFailure>());
      final event = PluginEditorSourceFailure(reason).terminal(7, 'run');
      expect(event, isA<PluginEditorRunFailed>());
      expect(event.revision, 7);
      expect(event.runId, 'run');
      expect((event as PluginEditorRunFailed).reason, isA<PluginEditorSourceFailure>());
    }
  });

  test('all frozen categories retain their own diagnostic and recovery state', () {
    final expected = <PluginErrorCategory, Matcher>{
      PluginErrorCategory.pluginException: isA<SourceProviderFailure>(),
      PluginErrorCategory.protocolViolation: isA<SourceProtocolFailure>(),
      PluginErrorCategory.hostDenied: isA<SourceHostDenied>(),
      PluginErrorCategory.timeout: isA<SourceTimedOut>(),
      PluginErrorCategory.executionLimit: isA<SourceResourceLimited>(),
      PluginErrorCategory.cancelled: isA<SourceCancelled>(),
      PluginErrorCategory.engineFailure: isA<SourceEngineFailure>(),
    };
    expect(expected.keys.toSet(), PluginErrorCategory.values.toSet());
    for (final entry in expected.entries) {
      final result = SourceErrorMapper.fromTransport(
        PluginError(category: entry.key, code: 'unknown.diagnostic'),
      );
      final reason = result!;
      expect(reason, entry.value);
      expect(reason.diagnostic!.category, entry.key);
      expect(reason.diagnostic!.diagnosticCode, 'unknown.diagnostic');
    }
  });

  test('known provider recovery and optional absence require provider category', () {
    final known = <String, Matcher>{
      'source.not_found': isA<SourceNotFound>(),
      'source.invalid_request': isA<SourceRequestRejected>(),
      'source.temporarily_unavailable': isA<SourceTemporarilyUnavailable>(),
      'source.rate_limited': isA<SourceRateLimited>(),
    };
    for (final entry in known.entries) {
      final result = SourceErrorMapper.fromTransport(
        PluginError(category: PluginErrorCategory.pluginException, code: entry.key),
      );
      expect(result, entry.value);
    }
    expect(
      SourceErrorMapper.fromTransport(
        PluginError(category: PluginErrorCategory.pluginException, code: 'source.unsupported'),
      ),
      isNull,
    );
    for (final category in PluginErrorCategory.values.where(
      (category) => category != PluginErrorCategory.pluginException,
    )) {
      expect(
        SourceErrorMapper.fromTransport(
          PluginError(category: category, code: 'source.unsupported'),
        ),
        isA<SourceFailureReason>(),
      );
    }
  });

  test('editor terminal outcomes are correlated and cancellation takes precedence', () {
    final timeout = SourceErrorMapper.fromTransport(
      PluginError(category: PluginErrorCategory.timeout, code: 'deadline.expired'),
    )!;
    final event = PluginEditorSourceFailure(timeout).terminal(12, 'deadline-run');
    expect(event, isA<PluginEditorRunTimedOut>());
    expect(event.revision, 12);
    expect(event.runId, 'deadline-run');
    expect((event as PluginEditorRunTimedOut).diagnostic!.diagnosticCode, 'deadline.expired');
    final cancelled = PluginEditorSourceFailure(timeout)
        .terminal(12, 'cancel-run', cancelled: true);
    expect(cancelled, isA<PluginEditorRunCancelled>());
    expect(cancelled.runId, 'cancel-run');
    final sourceCancelled = SourceErrorMapper.fromTransport(
      PluginError(category: PluginErrorCategory.cancelled, code: 'invocation.cancelled'),
    )!;
    expect(
      PluginEditorSourceFailure(sourceCancelled).terminal(13, 'trusted-cancel'),
      isA<PluginEditorRunCancelled>(),
    );
    final unsupported = const PluginEditorUnsupported().terminal(14, 'optional');
    expect((unsupported as PluginEditorRunFailed).reason, isA<PluginEditorUnsupported>());
  });

  test('preparation diagnostics are owned immutably and preserved by editor failure', () {
    final diagnostics = <PluginDiagnostic>[const _Diagnostic()];
    final rejection = PluginManifestRejected(PluginPreparationSubject.project, diagnostics);
    diagnostics.clear();
    expect(rejection.diagnostics.single.code, 'fixture.invalid');
    expect(rejection.diagnostics.clear, throwsUnsupportedError);
    final event = PluginEditorPreparationFailure(rejection).terminal(3, 'prepare');
    final reason = (event as PluginEditorRunFailed).reason as PluginEditorPreparationFailure;
    expect(reason.cause, same(rejection));
    expect(reason.code, 'PluginManifestRejected');
    expect(reason, isA<AppFailure>());
    expect((reason.cause as PluginManifestRejected).subject, PluginPreparationSubject.project);
    expect(event.revision, 3);
    expect(event.runId, 'prepare');
  });

  test('selection recovery retains identities through correlated editor failure', () {
    const selection = SearchUnknownOption('genre', 'removed-option');
    const source = SearchSelectionRejected(selection);
    const editor = PluginEditorSourceFailure(source);
    final terminal = editor.terminal(9, 'selection-run') as PluginEditorRunFailed;
    final failure = terminal.reason as PluginEditorSourceFailure;
    final cause = failure.cause as SearchSelectionRejected;
    expect(terminal.revision, 9);
    expect(terminal.runId, 'selection-run');
    expect(cause.cause, same(selection));
    expect(selection.fieldId, 'genre');
    expect(selection.optionId, 'removed-option');
    expect(failure.code, 'SearchUnknownOption');
    expect(failure, isA<AppFailure>());
  });
}
