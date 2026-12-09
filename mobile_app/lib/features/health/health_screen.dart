import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/neo_router.dart';
import '../../core/theme/neo_spacing.dart';
import '../../shared/widgets/neo_status_chip.dart';
import '../smart_widgets/smart_widget_models.dart';
import '../smart_widgets/smart_widget_renderer.dart';

/// Health Connect dashboard displaying only authorized measurements—never
/// inventing steps, sleep, heart rate, or medical conclusions.
class HealthScreen extends StatelessWidget {
  const HealthScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Health'),
        actions: const <Widget>[
          Padding(
            padding: EdgeInsets.only(right: 12),
            child: NeoStatusChip(
              label: 'Authorization Required',
              tone: NeoStatusTone.warning,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: NeoSpacing.pagePadding,
          children: <Widget>[
            SmartWidgetRenderer(
              data: const HealthWidgetData(
                isConnected: false,
                unconnectedReason:
                    'Health Connect has not been authorized on this device yet. NEO displays only real authorized measurements.',
              ),
              onConnectTap: () => context.go(NeoRoutes.automations),
            ),
            const SizedBox(height: 18),
            Text('Tracked Metrics (When Authorized)', style: textTheme.titleMedium),
            const SizedBox(height: 10),
            const _MetricPlaceholderTile(
              icon: Icons.directions_walk_rounded,
              title: 'Steps & Distance',
              status: 'Requires Health Connect permission',
            ),
            const SizedBox(height: 10),
            const _MetricPlaceholderTile(
              icon: Icons.bedtime_outlined,
              title: 'Sleep Duration & Stages',
              status: 'Requires Health Connect permission',
            ),
            const SizedBox(height: 10),
            const _MetricPlaceholderTile(
              icon: Icons.monitor_heart_outlined,
              title: 'Heart Rate & Activity Trends',
              status: 'Requires explicit Heart Rate authorization',
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricPlaceholderTile extends StatelessWidget {
  const _MetricPlaceholderTile({
    required this.icon,
    required this.title,
    required this.status,
  });

  final IconData icon;
  final String title;
  final String status;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: Text(title),
        subtitle: Text(status),
        trailing: const Text('--'),
      ),
    );
  }
}
