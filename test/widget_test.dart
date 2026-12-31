import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:teamflow/app.dart';
import 'package:teamflow/core/di/service_locator.dart';

void main() {
  testWidgets('App bootstrap smoke test', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await configureDependencies();

    await tester.pumpWidget(const MyApp());

    await tester.pumpAndSettle();

    expect(find.text('Iniciar sesión'), findsWidgets);
    expect(
      find.text('Inicia sesión para acceder a tu espacio de trabajo'),
      findsOneWidget,
    );
  });
}
