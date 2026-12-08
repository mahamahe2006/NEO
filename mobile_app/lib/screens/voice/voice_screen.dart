import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/app_state_provider.dart';
import '../../widgets/neo_brand_badge.dart';

/// Voice Assistant UI screen with interactive listening preview, waveform
/// animation placeholder, stop control, and language selector.
class VoiceScreen extends StatefulWidget {
  const VoiceScreen({
    super.key,
    required this.controller,
  });

  final AppStateController controller;

  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends State<VoiceScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveController;

  @override
  void initState() {
    super.initState();
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    widget.controller.addListener(_syncAnimation);
    _syncAnimation();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncAnimation);
    _waveController.dispose();
    super.dispose();
  }

  void _syncAnimation() {
    if (widget.controller.isVoiceListening) {
      if (!_waveController.isAnimating) {
        _waveController.repeat();
      }
    } else {
      _waveController.stop();
      _waveController.value = 0.0;
    }
  }

  void _showLanguagePicker() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext context) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Voice Language',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              ...AppConstants.supportedLanguages.map((String language) {
                final bool selected =
                    language == widget.controller.selectedLanguage;
                return ListTile(
                  title: Text(language),
                  trailing: selected
                      ? Icon(
                          Icons.check_circle_rounded,
                          color: Theme.of(context).colorScheme.primary,
                        )
                      : null,
                  onTap: () {
                    widget.controller.setLanguage(language);
                    Navigator.pop(context);
                  },
                );
              }),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isListening = widget.controller.isVoiceListening;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        child: Column(
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Voice Assistant',
                        style: textTheme.headlineSmall?.copyWith(
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Hands-free voice UI preview',
                        style: textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const ConnectionStatusPill(label: 'Voice Not Connected'),
              ],
            ),
            const SizedBox(height: 18),
            Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                avatar: const Icon(Icons.translate_rounded, size: 18),
                label: Text('Language: ${widget.controller.selectedLanguage}'),
                onPressed: _showLanguagePicker,
              ),
            ),
            const Spacer(),
            _buildWaveformCard(colorScheme, textTheme, isListening),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: isListening
                      ? widget.controller.stopVoiceListening
                      : null,
                  icon: const Icon(Icons.stop_rounded),
                  label: const Text('Stop'),
                ),
                const SizedBox(width: 18),
                GestureDetector(
                  onTap: widget.controller.toggleVoiceListening,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: 78,
                    height: 78,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: isListening
                            ? <Color>[
                                AppTheme.accentPurple,
                                AppTheme.primaryBlue,
                              ]
                            : <Color>[
                                AppTheme.primaryBlue,
                                AppTheme.accentIndigo,
                              ],
                      ),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: (isListening
                                  ? AppTheme.accentPurple
                                  : AppTheme.primaryBlue)
                              .withValues(alpha: 0.35),
                          blurRadius: isListening ? 24 : 14,
                        ),
                      ],
                    ),
                    child: Icon(
                      isListening ? Icons.graphic_eq_rounded : Icons.mic_rounded,
                      color: Colors.white,
                      size: 34,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              isListening
                  ? 'Listening UI preview active — speech & AI services are not connected yet.'
                  : 'Tap microphone to preview voice listening state.',
              textAlign: TextAlign.center,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWaveformCard(
    ColorScheme colorScheme,
    TextTheme textTheme,
    bool isListening,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        child: Column(
          children: <Widget>[
            Text(
              isListening ? 'Listening...' : 'Voice Ready (Offline)',
              style: textTheme.titleLarge?.copyWith(
                color: isListening
                    ? colorScheme.primary
                    : colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 22),
            SizedBox(
              height: 68,
              child: AnimatedBuilder(
                animation: _waveController,
                builder: (BuildContext context, Widget? child) {
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: List<Widget>.generate(15, (int index) {
                      final double baseHeight = 14 + ((index % 4) * 4);
                      final double wave = isListening
                          ? (math.sin(
                                    (_waveController.value * 2 * math.pi) +
                                        (index * 0.55),
                                  ) +
                                  1) /
                              2
                          : 0.0;
                      final double height =
                          isListening ? 14 + (wave * 48) : baseHeight;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        width: 6,
                        height: height,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: isListening
                                ? <Color>[
                                    AppTheme.primaryBlue,
                                    AppTheme.accentPurple,
                                  ]
                                : <Color>[
                                    colorScheme.outlineVariant,
                                    colorScheme.outlineVariant,
                                  ],
                          ),
                        ),
                      );
                    }),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
