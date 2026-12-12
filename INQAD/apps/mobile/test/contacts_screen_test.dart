import 'package:connected_relief/app/app.dart';
import 'package:connected_relief/app/router.dart';
import 'package:connected_relief/features/contacts/contacts_providers.dart';
import 'package:connected_relief/features/contacts/domain/contacts_repository.dart';
import 'package:connected_relief/features/contacts/presentation/contacts_screen.dart';
import 'package:connected_relief/features/profile/profile_providers.dart';
import 'package:connected_relief/shared/widgets/placeholder_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_contacts_repository.dart';
import 'support/fake_profile_repository.dart';

Future<void> _pump(WidgetTester tester, FakeContactsRepository repo) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [contactsRepositoryProvider.overrideWithValue(repo)],
    child:
        ConnectedReliefApp(router: createAppRouter(initialLocation: '/contacts')),
  ));
  await tester.pumpAndSettle();
}

EmergencyContact _karim() => EmergencyContact(
    id: 'k1',
    name: 'Karim Benali',
    phone: '+213555019341',
    relationship: 'Brother',
    createdAt: DateTime.utc(2026, 1, 1));

Future<void> _fill(WidgetTester tester, String name, String phone,
    [String rel = '']) async {
  await tester.enterText(find.byKey(const Key('contact_name')), name);
  await tester.enterText(find.byKey(const Key('contact_phone')), phone);
  await tester.enterText(find.byKey(const Key('contact_relationship')), rel);
  await tester.tap(find.byKey(const Key('contact_save')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('empty state, official services honest, no fake contacts',
      (tester) async {
    await _pump(tester, FakeContactsRepository());
    expect(find.text('Emergency Contacts'), findsOneWidget);
    for (final s in ['Police', 'Civil Protection', 'Municipality']) {
      expect(find.text(s), findsOneWidget);
    }
    expect(find.text('Number not configured yet'), findsNWidgets(3));
    expect(find.byKey(const Key('contacts_empty')), findsOneWidget);
    final call = tester.widget<FilledButton>(
        find.descendant(
            of: find.byKey(const Key('call_Police')),
            matching: find.byWidgetPredicate((w) => w is FilledButton)));
    expect(call.onPressed, isNull);
  });

  testWidgets('lists saved contacts', (tester) async {
    await _pump(tester, FakeContactsRepository([_karim()]));
    expect(find.text('Karim Benali'), findsOneWidget);
    expect(find.text('Brother'), findsOneWidget);
    expect(find.text('+213 555 019 341'), findsOneWidget);
    expect(find.byKey(const Key('contacts_empty')), findsNothing);
  });

  testWidgets('adds a contact; invalid input is rejected', (tester) async {
    final repo = FakeContactsRepository();
    await _pump(tester, repo);
    await tester.tap(find.byKey(const Key('contact_add')));
    await tester.pumpAndSettle();
    await _fill(tester, '', '123');
    expect(repo.items, isEmpty);
    expect(find.text('Enter a name.'), findsOneWidget);

    await _fill(tester, 'Fatima Mansouri', '0555 812 784', 'Neighbor');
    expect(repo.items.single.phone, '+213555812784');
    expect(find.text('Fatima Mansouri'), findsOneWidget);
    expect(find.text('Neighbor'), findsOneWidget);
  });

  testWidgets('edits a contact', (tester) async {
    final repo = FakeContactsRepository([_karim()]);
    await _pump(tester, repo);
    await tester.tap(find.byKey(const Key('contact_edit_k1')));
    await tester.pumpAndSettle();
    await _fill(tester, 'Karim B.', '0555019341', 'Brother');
    expect(repo.items.single.name, 'Karim B.');
    expect(find.text('Karim B.'), findsOneWidget);
  });

  testWidgets('delete asks for confirmation, then removes', (tester) async {
    final repo = FakeContactsRepository([_karim()]);
    await _pump(tester, repo);
    await tester.tap(find.byKey(const Key('contact_delete_k1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repo.items, hasLength(1));

    await tester.tap(find.byKey(const Key('contact_delete_k1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact_delete_confirm')));
    await tester.pumpAndSettle();
    expect(repo.items, isEmpty);
    expect(find.byKey(const Key('contacts_empty')), findsOneWidget);
  });

  testWidgets('tapping the Contacts tab opens the real Contacts screen',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        contactsRepositoryProvider.overrideWithValue(FakeContactsRepository()),
        profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
      ],
      child: ConnectedReliefApp(
          router: createAppRouter(initialLocation: '/home')),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(NavigationBar), matching: find.text('Contacts')));
    await tester.pumpAndSettle();
    expect(find.byType(ContactsScreen), findsOneWidget);
    expect(find.byType(PlaceholderScreen), findsNothing);
    expect(find.text('Personal Emergency Contacts'), findsOneWidget);
    expect(find.byKey(const Key('contact_add')), findsOneWidget);
  });
}
