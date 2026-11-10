import 'package:flutter_test/flutter_test.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';

void main() {
  test('search inputs retain captured selections after caller mutation', () {
    final included = <String>['first'];
    final selection = CatalogMultiChoiceValue(
      positiveMode: CatalogPositiveMode.any,
      included: included,
    );
    final values = <String, CatalogSearchValue>{'genre': selection};
    final input = CatalogSearchInput(values: values);
    included.add('later');
    values.clear();
    expect((input.values['genre']! as CatalogMultiChoiceValue).included, ['first']);
    expect(input.values.clear, throwsUnsupportedError);
  });

  test('source and title identities include the installation', () {
    const first = SourceReference(pluginId: 'plugin', installationId: 'first');
    const same = SourceReference(pluginId: 'plugin', installationId: 'first');
    const replacement = SourceReference(pluginId: 'plugin', installationId: 'replacement');
    expect(first, same);
    expect(const SourceTitleReference(first, 'title'), const SourceTitleReference(same, 'title'));
    expect(
      const SourceTitleReference(first, 'title'),
      isNot(const SourceTitleReference(replacement, 'title')),
    );
  });
}
