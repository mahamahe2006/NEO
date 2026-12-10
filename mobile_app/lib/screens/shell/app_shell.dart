import 'package:flutter/material.dart';

import '../../providers/app_state_provider.dart';
import '../chat/chat_screen.dart';
import '../history/history_screen.dart';
import '../home/home_screen.dart';
import '../settings/settings_screen.dart';
import '../voice/voice_screen.dart';

/// Main application shell hosting the five primary Material 3 navigation tabs.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.controller,
    this.autoCheckHealth = true,
  });

  final AppStateController controller;
  final bool autoCheckHealth;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  @override
  void initState() {
    super.initState();
    if (widget.autoCheckHealth) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.controller.checkBackendHealth();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, Widget? child) {
        final int currentIndex = widget.controller.currentTab.index;

        return Scaffold(
          body: IndexedStack(
            index: currentIndex,
            children: <Widget>[
              HomeScreen(controller: widget.controller),
              ChatScreen(controller: widget.controller),
              VoiceScreen(controller: widget.controller),
              HistoryScreen(controller: widget.controller),
              SettingsScreen(controller: widget.controller),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: currentIndex,
            onDestinationSelected: (int index) {
              widget.controller.selectTab(AppTab.values[index]);
            },
            destinations: const <NavigationDestination>[
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: 'Home',
              ),
              NavigationDestination(
                icon: Icon(Icons.chat_bubble_outline_rounded),
                selectedIcon: Icon(Icons.chat_bubble_rounded),
                label: 'Chat',
              ),
              NavigationDestination(
                icon: Icon(Icons.mic_none_rounded),
                selectedIcon: Icon(Icons.mic_rounded),
                label: 'Voice',
              ),
              NavigationDestination(
                icon: Icon(Icons.history_rounded),
                selectedIcon: Icon(Icons.history_rounded),
                label: 'History',
              ),
              NavigationDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings_rounded),
                label: 'Settings',
              ),
            ],
          ),
        );
      },
    );
  }
}
