import 'package:flutter/material.dart';

import '../../core/session/auth_session.dart';
import '../../core/widgets/content_width.dart';
import 'account_info_sheet.dart';

class PerfilScreen extends StatelessWidget {
  const PerfilScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = AuthSession.instance.currentUser;
    if (user == null) {
      return const Center(child: Text('Nenhum usuário conectado'));
    }
    return SingleChildScrollView(
      child: ContentWidth(
        maxWidth: 560,
        child: AccountInfoContent(user: user),
      ),
    );
  }
}
