import 'package:connected_relief/app/app.dart';
import 'package:connected_relief/app/router.dart';
import 'package:connected_relief/core/permissions/permission_providers.dart';
import 'package:connected_relief/core/permissions/permission_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakePermissionService implements PermissionService {
  FakePermissionService(this.outcomes);
  final Map<AppPermission, PermissionOutcome> outcomes;
  int settingsOpened = 0;

  @override
  Future<PermissionOutcome> request(AppPermission p) async =>
      outcomes[p] ?? PermissionOutcome.granted;

  @override
  Future<void> openSettings() async => settingsOpened++;
}

Future<void> pumpPermissions(
    WidgetTester tester, FakePermissionService fake) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [permissionServiceProvider.overrideWithValue(fake)],
    child: ConnectedReliefApp(
        router: createAppRouter(initialLocation: '/permissions')),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('happy path: location -> wifi -> bluetooth(unsupported) -> registration',
      (tester) async {
    await pumpPermissions(
        tester,
        FakePermissionService(
            {AppPermission.bluetooth: PermissionOutcome.unsupported}));
    expect(find.text('Step 1 of 3'), findsOneWidget);

    await tester.tap(find.text('Allow Location'));
    await tester.pumpAndSettle();
    expect(find.text('Wi-Fi Access'), findsOneWidget);
    expect(find.text('Allowed'), findsOneWidget);

    await tester.tap(find.text('Allow Wi-Fi'));
    await tester.pumpAndSettle();
    expect(find.text('Bluetooth Access'), findsOneWidget);

    await tester.tap(find.text('Allow Bluetooth'));
    await tester.pumpAndSettle();
    expect(find.text('1. Personal Information'), findsOneWidget);
  });

  testWidgets('denied location shows error and can continue without it',
      (tester) async {
    await pumpPermissions(tester,
        FakePermissionService({AppPermission.location: PermissionOutcome.denied}));

    await tester.tap(find.text('Allow Location'));
    await tester.pumpAndSettle();
    expect(find.textContaining('permission was denied'), findsOneWidget);
    expect(find.text('Denied'), findsOneWidget);

    await tester.tap(find.text('Continue without this permission'));
    await tester.pumpAndSettle();
    expect(find.text('Wi-Fi Access'), findsOneWidget);
  });

  testWidgets('permanently denied location offers app settings',
      (tester) async {
    final fake = FakePermissionService(
        {AppPermission.location: PermissionOutcome.permanentlyDenied});
    await pumpPermissions(tester, fake);

    await tester.tap(find.text('Allow Location'));
    await tester.pumpAndSettle();
    expect(find.text('Open app settings'), findsOneWidget);

    await tester.tap(find.text('Open app settings'));
    await tester.pumpAndSettle();
    expect(fake.settingsOpened, 1);
  });
}
