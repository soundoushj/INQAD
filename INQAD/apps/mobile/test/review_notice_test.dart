import 'package:connected_relief/core/theme/app_theme.dart';
import 'package:connected_relief/features/registration/data/local_registration_repository.dart';
import 'package:connected_relief/features/registration/data/mock_registration_repository.dart';
import 'package:connected_relief/features/registration/domain/registration_models.dart';
import 'package:connected_relief/features/registration/domain/registration_repository.dart';
import 'package:connected_relief/features/registration/presentation/review_step.dart';
import 'package:connected_relief/features/registration/registration_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Behaves like the local repository (same notice) without touching a database.
class _FakeLocalRepo implements RegistrationRepository {
  _FakeLocalRepo({this.fail = false});
  final bool fail;
  int submits = 0;

  @override
  bool get isMock => false;

  @override
  String get reviewNotice => LocalRegistrationRepository.notice;

  @override
  Future<void> submit(RegistrationDraft draft) async {
    submits++;
    if (fail) throw StateError('disk full');
  }
}

void main() {
  var done = 0;

  Future<void> pumpReview(
      WidgetTester tester, RegistrationRepository repo) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    done = 0;
    await tester.pumpWidget(ProviderScope(
      overrides: [registrationRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: ReviewStep(
            onEdit: (_) {}, onBack: () {}, onDone: () => done++),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('local repository shows the "saved on this device" note',
      (tester) async {
    await pumpReview(tester, _FakeLocalRepo());
    expect(
        find.text(
            'Saved on this device only. Sending to relief teams is not connected yet.'),
        findsOneWidget);
    expect(find.textContaining('MOCK MODE'), findsNothing);
  });

  testWidgets('mock repository still shows the MOCK MODE banner',
      (tester) async {
    await pumpReview(tester, MockRegistrationRepository(delay: Duration.zero));
    expect(find.textContaining('MOCK MODE'), findsOneWidget);
    expect(find.textContaining('Saved on this device only'), findsNothing);
  });

  testWidgets('confirming saves through the repository and continues',
      (tester) async {
    final repo = _FakeLocalRepo();
    await pumpReview(tester, repo);
    await tester.tap(find.byKey(const Key('consent')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm Registration'));
    await tester.pumpAndSettle();
    expect(repo.submits, 1);
    expect(done, 1);
  });

  testWidgets('a failed save shows the error and does not continue',
      (tester) async {
    final repo = _FakeLocalRepo(fail: true);
    await pumpReview(tester, repo);
    await tester.tap(find.byKey(const Key('consent')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm Registration'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not save your registration'),
        findsOneWidget);
    expect(done, 0);
  });
}
