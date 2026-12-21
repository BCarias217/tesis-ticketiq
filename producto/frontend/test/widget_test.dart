import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ticketiq_frontend/main.dart';

void main() {
  testWidgets('Muestra la pantalla de login al iniciar', (WidgetTester tester) async {
    await tester.pumpWidget(const TicketIQApp());

    expect(find.text('Ingresar'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));
  });
}
