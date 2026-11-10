import 'package:flutter_test/flutter_test.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/search/presentation/state/search_controller.dart';

void main() {
  test('search snapshots compare applied values and do not expose mutable collections', () {
    const selected = CatalogBooleanValue(false);
    final values = <String, CatalogSearchValue>{'available': selected};
    final first = SearchViewState(appliedValues: Map.of(values));
    final same = SearchViewState(appliedValues: Map.of(values));
    final changed = SearchViewState(
      appliedValues: {...values, 'available': const CatalogBooleanValue(true)},
    );
    expect(first, same);
    expect(first, isNot(changed));
    expect(() => first.appliedValues.clear(), throwsUnsupportedError);
    expect(() => first.results.clear(), throwsUnsupportedError);
  });
}
