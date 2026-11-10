import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/search/presentation/state/search_schema_controller.dart';

void main() {
  testWidgets('unsupported schema can be retried without losing its outcome', (tester) async {
    final requests = <Completer<SourceResult<CatalogSearchSchema>>>[];
    final controller = SearchSchemaController(() {
      final request = Completer<SourceResult<CatalogSearchSchema>>();
      requests.add(request);
      return request.future;
    })..reload();
    final unsupported = controller.stream.firstWhere((state) => !state.loading);
    requests.single.complete(const SourceUnsupported<CatalogSearchSchema>());
    expect((await unsupported).result, isA<SourceUnsupported<CatalogSearchSchema>>());
    await tester.pump();
    controller.reload();
    final ready = controller.stream.firstWhere((state) => !state.loading);
    const source = SourceReference(pluginId: 'source', installationId: 'one');
    final schema = CatalogSearchSchema(sections: [], sorts: []);
    requests.last.complete(
      SourceSuccess(
        schema,
        SourceEnvironment(
          source: source,
          digest: 'digest',
          settingsRevision: 0,
          locale: LocaleTag.tryParse('en')!,
        ),
      ),
    );
    expect((await ready).result, isA<SourceSuccess<CatalogSearchSchema>>());
    await controller.close();
  });
}
