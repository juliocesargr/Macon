import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/session/auth_session.dart';
import '../account/account_info_sheet.dart';
import '../estudos/estudos_screen.dart';
import '../loja/loja_screen.dart';
import '../events/events_screen.dart';
import '../feed/feed_screen.dart';
import '../finance/financeiro_screen.dart';
import '../network/network_screen.dart';
import '../notifications/notifications_screen.dart';
import '../visitas/visitas_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  final ApiClient _api = ApiClient();
  late Future<int> _unreadFuture;

  final List<Widget> _screens = const [
    FeedScreen(),
    LojaScreen(),
    EventsScreen(),
    VisitasScreen(),
    NetworkScreen(),
    FinanceiroScreen(),
    EstudosScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _unreadFuture = _api.getUnreadNotificationCount(AuthSession.instance.token!);
  }

  Future<void> _openNotifications() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const NotificationsScreen()),
    );
    setState(() {
      _unreadFuture = _api.getUnreadNotificationCount(AuthSession.instance.token!);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Conecta Maçon'),
        actions: [
          FutureBuilder<int>(
            future: _unreadFuture,
            builder: (context, snapshot) {
              final total = snapshot.data ?? 0;
              return IconButton(
                icon: Badge(
                  isLabelVisible: total > 0,
                  label: Text('$total'),
                  child: const Icon(Icons.notifications),
                ),
                tooltip: 'Notificações',
                onPressed: _openNotifications,
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.person),
            tooltip: 'Minha conta',
            onPressed: () => showAccountInfo(context),
          ),
        ],
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: _screens,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        // Com 7 abas e rótulos longos ("Financeiro"), mostrar todos os
        // rótulos ao mesmo tempo espreme demais em telas estreitas — só o
        // selecionado mostra o texto, os demais ficam só com o ícone.
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        onDestinationSelected: (int index) {
          setState(() {
            _selectedIndex = index;
          });
        },
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.groups_outlined),
            selectedIcon: Icon(Icons.groups),
            label: 'Conecta',
          ),
          NavigationDestination(
            icon: Icon(Icons.shield_outlined),
            selectedIcon: Icon(Icons.shield),
            label: 'Loja',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_today_outlined),
            selectedIcon: Icon(Icons.calendar_today),
            label: 'Agenda',
          ),
          NavigationDestination(
            icon: Icon(Icons.travel_explore_outlined),
            selectedIcon: Icon(Icons.travel_explore),
            label: 'Visita',
          ),
          NavigationDestination(
            icon: Icon(Icons.handshake_outlined),
            selectedIcon: Icon(Icons.handshake),
            label: 'Network',
          ),
          NavigationDestination(
            icon: Icon(Icons.attach_money_outlined),
            selectedIcon: Icon(Icons.attach_money),
            label: 'Financeiro',
          ),
          // O Perfil saiu da barra por ser conteúdo duplicado: a tela dele é
          // o mesmo AccountInfoContent que o ícone de conta na AppBar abre.
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book),
            label: 'Estudos',
          ),
        ],
      ),
    );
  }
}
