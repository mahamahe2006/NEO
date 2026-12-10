import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/neo_router.dart';
import '../../core/theme/neo_spacing.dart';
import '../../shared/widgets/neo_creature.dart';

class _OnboardingSlide {
  const _OnboardingSlide({
    required this.icon,
    required this.eyebrow,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String eyebrow;
  final String title;
  final String description;
}

/// Introduces NEO's multilingual voice, smart widgets, and just-in-time permissions.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  static const List<_OnboardingSlide> _slides = <_OnboardingSlide>[
    _OnboardingSlide(
      icon: Icons.auto_awesome_rounded,
      eyebrow: 'PERSONAL ASSISTANT',
      title: 'Think, search, and act with NEO',
      description:
          'Ask questions naturally, explore cited web summaries, and get context-aware widgets for weather, calendar, and reminders.',
    ),
    _OnboardingSlide(
      icon: Icons.translate_rounded,
      eyebrow: 'MULTILINGUAL VOICE',
      title: 'Speak in Tamil, English, or both',
      description:
          'Switch seamlessly between English, தமிழ், and Tamil-English conversations with responsive voice states and read-aloud support.',
    ),
    _OnboardingSlide(
      icon: Icons.verified_user_outlined,
      eyebrow: 'PRIVACY FIRST',
      title: 'Permissions only when you need them',
      description:
          'Microphone, contacts, calendar, and health access are requested only when you trigger a specific feature—with explicit confirmation.',
    ),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _nextOrFinish() {
    if (_currentPage < _slides.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    } else {
      context.go(NeoRoutes.login);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isLast = _currentPage == _slides.length - 1;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: NeoSpacing.pagePadding,
          child: Column(
            children: <Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const NeoCreature(size: 30, mood: CreatureMood.idle),
                      const SizedBox(width: 8),
                      Text('NEO', style: textTheme.titleLarge),
                    ],
                  ),
                  TextButton(
                    onPressed: () => context.go(NeoRoutes.login),
                    child: const Text('Skip'),
                  ),
                ],
              ),
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: _slides.length,
                  onPageChanged: (int index) {
                    setState(() => _currentPage = index);
                  },
                  itemBuilder: (BuildContext context, int index) {
                    final _OnboardingSlide slide = _slides[index];
                    return Center(
                      child: SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Container(
                                width: 84,
                                height: 84,
                                decoration: BoxDecoration(
                                  color: colorScheme.primary.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(
                                    color: colorScheme.primary.withValues(alpha: 0.25),
                                  ),
                                ),
                                child: Icon(
                                  slide.icon,
                                  size: 38,
                                  color: colorScheme.primary,
                                ),
                              ),
                              const SizedBox(height: 24),
                              Text(
                                slide.eyebrow,
                                style: textTheme.labelMedium?.copyWith(
                                  color: colorScheme.primary,
                                  letterSpacing: 1.1,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                slide.title,
                                textAlign: TextAlign.center,
                                style: textTheme.headlineSmall,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                slide.description,
                                textAlign: TextAlign.center,
                                style: textTheme.bodyLarge?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List<Widget>.generate(_slides.length, (int index) {
                  final bool active = index == _currentPage;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: active ? 22 : 7,
                    height: 7,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: active
                          ? colorScheme.primary
                          : colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _nextOrFinish,
                  child: Text(isLast ? 'Get Started' : 'Continue'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
