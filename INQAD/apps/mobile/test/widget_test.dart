import 'package:connected_relief/features/contacts/presentation/contacts_screen.dart';
import 'package:connected_relief/features/profile/presentation/profile_screen.dart';
import 'package:connected_relief/app/app.dart';
import 'package:connected_relief/app/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:connected_relief/features/profile/profile_providers.dart';

import 'support/fake_profile_repository.dart';

Finder _tab(String label) => find.descendant(
    of: find.byType(NavigationBar), matching: find.text(label));

void main() {
  testWidgets('shell shows 3 tabs, starts on Home, switches tabs',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
        overrides: [
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository())
        ],
        child: ConnectedReliefApp(
            router: createAppRouter(initialLocation: '/home'))));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationDestination), findsNWidgets(3));
    expect(find.byKey(const Key('home_welcome')), findsOneWidget);

    await tester.tap(_tab('Profile'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget);

    await tester.tap(_tab('Contacts'));
    await tester.pumpAndSettle();
    expect(find.byType(ContactsScreen), findsOneWidget);
  });
}
