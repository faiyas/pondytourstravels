import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pondy_tours_app/app.dart';
import 'package:pondy_tours_app/core/widgets/server_error_dialog.dart';

void main() {
  testWidgets('PondyToursApp transitions from SplashScreen to unified LoginScreen',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const ProviderScope(child: PondyToursApp()));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(find.text('PONDY TOURS & TRAVELS'), findsOneWidget);
    expect(find.text('Mobile Number or Admin Username'), findsOneWidget);
    expect(find.text('Sign In'), findsNWidgets(2));
    expect(find.text('New Customer? Register'), findsOneWidget);
    expect(find.text('63740 70342'), findsOneWidget);
    expect(find.text('90252 32453'), findsOneWidget);
  });

  testWidgets('Global serverErrorProvider opens Contact Admin dialog',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const PondyToursApp(),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    container.read(serverErrorProvider.notifier).report(
          statusLabel: 'HTTP 503',
          message: 'Database connection unavailable.',
        );
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Server Connection Issue'), findsOneWidget);
    expect(find.text('Status: HTTP 503'), findsOneWidget);
    expect(find.text('Call Admin: 63740 70342'), findsOneWidget);
    expect(find.text('Dispatch Support: 90252 32453'), findsOneWidget);
  });
}
