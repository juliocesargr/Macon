import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../models/models.dart';

/// Guarda o token JWT e o usuário autenticado durante a vida do app.
///
/// É um [ChangeNotifier] simples (sem dependências externas de state
/// management) para que as telas possam ouvir mudanças de sessão, por
/// exemplo ao fazer logout.
class AuthSession extends ChangeNotifier {
  AuthSession._();
  static final AuthSession instance = AuthSession._();

  final ApiClient _api = ApiClient();

  String? _token;
  Usuario? _currentUser;
  String? _selectedLojaId;

  String? get token => _token;
  Usuario? get currentUser => _currentUser;
  bool get isAuthenticated => _token != null && _currentUser != null;

  /// Só usuários sem loja fixa (administradores) precisam escolher um
  /// loja ao entrar; para os demais, `lojaId` do próprio usuário já
  /// resolve. Esse é o valor que todas as telas devem usar como "loja
  /// ativo da sessão".
  String? get effectiveLojaId => _currentUser?.lojaId ?? _selectedLojaId;

  /// Só faz sentido escolher/trocar loja quando o usuário não tem um
  /// loja fixa vinculado à própria conta.
  bool get precisaEscolherLoja => _currentUser?.lojaId == null;

  /// [login] aceita e-mail ou apelido (nickname) cadastrado do usuário.
  Future<void> login(String login, String senha) async {
    final data = await _api.login(login, senha);
    _token = data['access_token'] as String;
    _currentUser = Usuario.fromJson(data['usuario'] as Map<String, dynamic>);
    _selectedLojaId = null;
    notifyListeners();
  }

  void selectLoja(String lojaId) {
    _selectedLojaId = lojaId;
    notifyListeners();
  }

  /// Atualiza os dados do usuário logado em memória (ex.: após trocar a
  /// própria foto de perfil), sem precisar de um novo login.
  void updateCurrentUser(Usuario usuario) {
    _currentUser = usuario;
    notifyListeners();
  }

  void logout() {
    _token = null;
    _currentUser = null;
    _selectedLojaId = null;
    notifyListeners();
  }
}
