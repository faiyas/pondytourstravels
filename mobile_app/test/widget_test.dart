import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pondy_tours_app/app.dart';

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
}
