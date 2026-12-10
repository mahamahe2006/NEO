import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/neo_router.dart';
import '../../core/theme/neo_spacing.dart';
import '../../shared/widgets/neo_status_chip.dart';
import '../smart_widgets/smart_widget_models.dart';
import '../smart_widgets/smart_widget_renderer.dart';

/// Daily/weekly calendar and Google Meet scheduling screen.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  String _range = 'Daily';

  void _showCreateMeetingSheet() {
    final TextEditingController titleController = TextEditingController();
    final TextEditingController attendeesController = TextEditingController();
    bool includeMeet = true;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setModalState) {
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  4,
                  20,
                  20 + MediaQuery.viewInsetsOf(ctx).bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      'Create Meeting',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: titleController,
                      decoration: const InputDecoration(
                        labelText: 'Meeting Title',
                        hintText: 'Project sync',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: attendeesController,
                      decoration: const InputDecoration(
                        labelText: 'Attendees (comma-separated emails)',
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Attach Google Meet link'),
                      value: includeMeet,
                      onChanged: (bool v) => setModalState(() => includeMeet = v),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Calendar backend is not connected yet. No meeting was created.',
                            ),
                          ),
                        );
                      },
                      child: const Text('Confirm & Schedule'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      titleController.dispose();
      attendeesController.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Calendar & Meetings'),
        actions: <Widget>[
          const Padding(
            padding: EdgeInsets.only(right: 12),
            child: NeoStatusChip(
              label: 'Not Connected',
              tone: NeoStatusTone.warning,
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showCreateMeetingSheet,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New Meeting'),
      ),
      body: SafeArea(
        child: ListView(
          padding: NeoSpacing.pagePadding,
          children: <Widget>[
            SegmentedButton<String>(
              segments: const <ButtonSegment<String>>[
                ButtonSegment<String>(value: 'Daily', label: Text('Daily')),
                ButtonSegment<String>(value: 'Weekly', label: Text('Weekly')),
              ],
              selected: <String>{_range},
              onSelectionChanged: (Set<String> s) {
                setState(() => _range = s.first);
              },
            ),
            const SizedBox(height: 16),
            SmartWidgetRenderer(
              data: CalendarWidgetData(
                isConnected: false,
                unconnectedReason:
                    '$_range schedule is empty because Google Calendar is not authorized yet.',
              ),
              onConnectTap: () => context.go(NeoRoutes.automations),
            ),
          ],
        ),
      ),
    );
  }
}
