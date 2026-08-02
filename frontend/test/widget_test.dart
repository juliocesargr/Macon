import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend/main.dart';

void main() {
  testWidgets('Tela de login exibe os campos de e-mail e senha', (WidgetTester tester) async {
    await tester.pumpWidget(const ConectaMaconApp());

    expect(find.text('Conecta Maçon'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'E-mail ou apelido'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Senha'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Entrar'), findsOneWidget);
  });
}
