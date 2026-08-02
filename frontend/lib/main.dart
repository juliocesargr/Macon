import 'package:flutter/material.dart';
import 'features/auth/invite_register_screen.dart';
import 'features/auth/login_screen.dart';
import 'core/theme/app_theme.dart';

void main() {
  runApp(const ConectaMaconApp());
}

class ConectaMaconApp extends StatelessWidget {
  const ConectaMaconApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Link de convite (`?convite=TOKEN`, compartilhado por e-mail/WhatsApp):
    // abre direto na tela pública de cadastro em vez do login. Usar a
    // query string (em vez de uma rota) evita depender de configurar
    // roteamento — o link funciona com ou sem estratégia de URL por hash.
    final inviteToken = Uri.base.queryParameters['convite'];

    return MaterialApp(
      title: 'Conecta Maçon',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.system,
      home: inviteToken != null
          ? InviteRegisterScreen(inviteToken: inviteToken)
          : const LoginScreen(),
      debugShowCheckedModeBanner: false,
    );
  }
}
