import 'package:flutter/material.dart';

import 'core/constants/app_constants.dart';
import 'core/routes/app_routes.dart';
import 'core/theme/app_theme.dart';
import 'providers/app_state_provider.dart';
import 'services/api_service.dart';

/// Root widget configuring Material 3 themes, state controller, and routing.
class NeoAiApp extends StatefulWidget {
  const NeoAiApp({
    super.key,
    this.apiService,
    this.autoCheckHealth = true,
  });

  final ApiService? apiService;
  final bool autoCheckHealth;

  @override
  State<NeoAiApp> createState() => _NeoAiAppState();
}

class _NeoAiAppState extends State<NeoAiApp> {
  late final AppStateController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AppStateController(apiService: widget.apiService);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (BuildContext context, Widget? child) {
        return MaterialApp(
          title: AppConstants.appName,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: _controller.themeMode,
          initialRoute: AppRoutes.splash,
          onGenerateRoute: (RouteSettings settings) =>
              AppRoutes.onGenerateRoute(
                settings,
                _controller,
                autoCheckHealth: widget.autoCheckHealth,
              ),
        );
      },
    );
  }
}
