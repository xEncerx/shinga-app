---
name: flutter-testing-guide
description: Write unit and integration tests using mocktail, bloc_test, and flutter_test. Use when creating new logic or ensuring regression safety.
---
# Testing Guide (Unit, BLoC, Integration)

## Contents
- [Testing Principles](#testing-principles)
- [Evidence Matrix](#evidence-matrix)
- [Boundaries And Ownership](#boundaries-and-ownership)
- [Unit Testing & Mocking](#unit-testing--mocking)
- [Testing BLoC / Cubit](#testing-bloc--cubit)
- [Integration Testing](#integration-testing)
- [Execution & Coverage](#execution--coverage)

## Testing Principles
*   **Behavior first:** Assert observable contracts and invariants, not private decomposition or the mere existence of classes, constants, and calls.
*   **AAA Pattern:** Organize tests into `Arrange` (setup), `Act` (execute behavior), and `Assert` (verify observable outcome).
*   **Regression power:** Every material test must have a named realistic defect that would make it fail. A test without such a defect is not acceptance evidence.
*   **Production path:** Integration claims must enter through the same composition and public entrypoint used by production. A direct constructor, validator, fake artifact, or legacy helper proves only that lower-level path.
*   **Naming:** Use names that describe the triggering condition and observable outcome. Prefer domain meaning over generic `inputX` and `expectedX` when it improves clarity.
*   **Suffixes:** Unit, widget, and BLoC tests must end with `_test.dart` and mirror the `lib` folder structure inside `test/`. End-to-end tests belong under `integration_test/`.

## Evidence Matrix

The approved Implementation Plan establishes one living Acceptance Evidence Matrix. Before
implementation, verify and refine that same matrix by mapping every acceptance criterion and
material risk to:

*   the production entrypoint under test;
*   the input or state transition;
*   the independently defined oracle;
*   the observable assertion;
*   the realistic regression the test detects;
*   the chosen test level and why a narrower level cannot prove the claim;
*   an explicit reason for every intentionally omitted boundary.

A round trip using the same encoder and decoder, an expectation generated from the same source as
production, a copied literal compared with its origin, or an assertion that execution merely does
not throw is not sufficient evidence by itself. These tests may supplement, but never replace, an
independent golden, negative corpus, separately owned contract, reference behavior, or externally
observable state transition.

An independent golden must be derived from an external or versioned contract, independently
authored as a contract corpus, or produced by a separately implemented reference. A fixture emitted
by the implementation under test and accepted in the same change is not independent merely because
it is stored in a file.

Do not let test-only consumers justify production APIs, compatibility paths, abstractions, or
configuration. Tests adapt to the required production contract; production surface is not created
to make tests convenient.

## Boundaries And Ownership

For every affected trust, serialization, persistence, isolate, platform, or lifecycle boundary,
select tests from the risks that actually apply:

*   valid, empty, malformed, unknown, duplicate, minimum, maximum, exact-limit, and one-over input;
*   encode/decode symmetry and frozen-version behavior using an independent corpus;
*   external mutation before and after construction when immutable ownership is claimed;
*   rejection before the component's first additional proportional full-content copy, encoding,
    materialization, or unbounded traversal when a hard resource limit is claimed;
*   aggregate work and nested fan-out, not only per-field limits;
*   acquisition, caller completion, physical termination, timeout, late completion, cancellation,
    and exactly-once release for asynchronous resources;
*   stable public error category, safe payload, and cleanup for each reachable failure source;
*   semantic parity across every production implementation of the same interface using a shared
    conformance corpus;
*   deterministic regeneration and availability of every production dependency from a clean
    materialized candidate.

One ownership boundary should create at most one retained immutable copy unless another current
consumer, lifetime, snapshot, or process boundary requires a second representation. Tests should
mutate accessible aliases to prove required ownership, but must not encode repeated defensive
copying as expected behavior when no alias can modify the retained value.

## Unit Testing & Mocking
*   Use `package:mocktail` for mocking dependencies. It does NOT require code generation.
*   Register fallback values in `setUpAll` if mocking methods that take custom classes or types as arguments.
*   Mock external or architectural boundaries, not every internal collaborator.
*   Use `verify` only when the interaction itself is observable contract behavior, such as no
    operation after cancellation or exactly-once persistence. Prefer result and state assertions
    over implementation-order assertions.

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shinga/core/types/types.dart';

class MockUserRepository extends Mock implements UserRepository {}

void main() {
  group('UserService', () {
    late MockUserRepository mockRepo;
    late UserService service;

    setUp(() {
      mockRepo = MockUserRepository();
      service = UserService(mockRepo);
    });

    test('should return user when repo succeeds', () async {
      // Arrange
      when(() => mockRepo.getUser(any())).thenAnswer((_) async => Right(testUser));
      
      // Act
      final result = await service.fetchUser('123');
      
      // Assert
      expect(result.isRight, isTrue);
      result.fold(
        (failure) => fail('Expected success, got $failure'),
        (user) => expect(user, testUser),
      );
    });
  });
}
```

## Testing BLoC / Cubit
*   Use `package:bloc_test` for all BLoC and Cubit logic.
*   Use the `blocTest` function.
*   Cover overlapping events, late completion, cancellation, retry, and disposal whenever the
    state owner can observe them. Assert that stale operations cannot overwrite newer state.

```dart
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shinga/core/types/types.dart';

void main() {
  group('UserCubit', () {
    late MockUserRepository mockRepo;

    setUp(() {
      mockRepo = MockUserRepository();
    });

    blocTest<UserCubit, UserState>(
      'emits [UserLoading, UserLoaded] on successful fetch',
      build: () {
        when(() => mockRepo.getUser('123'))
            .thenAnswer((_) async => Right(testUser));
        return UserCubit(mockRepo);
      },
      act: (cubit) => cubit.fetchUser('123'),
      expect: () => [
        const UserLoading(),
        const UserLoaded(testUser),
      ],
    );
  });
}
```

## Integration Testing
*   Place tests in the `integration_test/` directory.
*   Initialize the binding: `IntegrationTestWidgetsFlutterBinding.ensureInitialized();`
*   Do NOT use hardcoded text strings (like `find.text('Login')`) because the project is localized using `slang`. Tests will fail if the language changes.
*   Use `find.byKey(ValueKey('identifier'))` to find widgets.
*   Reuse production dependency composition. Inline substitute implementations are appropriate
    only when the test explicitly targets the boundary being substituted.
*   Exercise the complete user or system interaction claimed by the acceptance criterion, not
    only application startup or the first successful method in a larger contract.

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shinga/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('App launch and button tap test', (tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    final buttonFinder = find.byKey(const ValueKey('login_button'));
    expect(buttonFinder, findsOneWidget);

    await tester.tap(buttonFinder);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('authenticated_home')), findsOneWidget);
  });
}
```

## Execution & Coverage

Coverage is evidence of exercised code, not proof of correct behavior. Numeric coverage cannot
replace missing failure, boundary, lifecycle, allocation, parity, or independent-oracle cases.
Follow the command protocol and complete-suite requirements from `implementing-dart-features` when
that skill orchestrates the work.

Run tests using Flutter CLI:
```bash
# Run all tests
flutter test

# Run tests and generate coverage
flutter test --coverage

# Run integration tests
flutter test integration_test
```
