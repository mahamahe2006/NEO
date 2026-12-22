import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../services/authentication/auth_service.dart';
import '../../../services/profile/profile_service.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_pill_button.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../../../shared/widgets/neo_text_field.dart';

/// Displays and updates the signed-in user's MySQL personal info (`user_personal_info`)
/// and AI memories (`user_memories`), plus live MySQL activity counts.
class PersonalInfoScreen extends ConsumerStatefulWidget {
  const PersonalInfoScreen({super.key});

  @override
  ConsumerState<PersonalInfoScreen> createState() => _PersonalInfoScreenState();
}

class _PersonalInfoScreenState extends ConsumerState<PersonalInfoScreen> {
  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _nicknameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _cityController = TextEditingController();
  final TextEditingController _occupationController = TextEditingController();
  final TextEditingController _dobController = TextEditingController();
  final TextEditingController _emergencyController = TextEditingController();
  final TextEditingController _bioController = TextEditingController();
  final TextEditingController _memoryController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isAddingMemory = false;
  bool _requiresAuth = false;
  String? _statusMessage;
  bool _isErrorStatus = false;

  PersonalInfoModel? _profile;
  List<UserMemoryItem> _memories = <UserMemoryItem>[];
  DatabaseStatsModel _stats = const DatabaseStatsModel();

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_loadProfile);
  }

  @override
  void dispose() {
    _fullNameController.dispose();
    _nicknameController.dispose();
    _phoneController.dispose();
    _cityController.dispose();
    _occupationController.dispose();
    _dobController.dispose();
    _emergencyController.dispose();
    _bioController.dispose();
    _memoryController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _populateControllers(PersonalInfoModel profile) {
    _fullNameController.text = profile.fullName;
    _nicknameController.text = profile.nickname ?? '';
    _phoneController.text = profile.phone ?? '';
    _cityController.text = profile.city ?? '';
    _occupationController.text = profile.occupation ?? '';
    _dobController.text = profile.dateOfBirth ?? '';
    _emergencyController.text = profile.emergencyContact ?? '';
    _bioController.text = profile.bio ?? '';
  }

  Future<void> _loadProfile() async {
    setState(() {
      _isLoading = true;
      _statusMessage = null;
      _isErrorStatus = false;
    });

    final PersonalProfileResult res =
        await ref.read(profileServiceProvider).fetchProfile();
    if (!mounted) return;

    if (res.success && res.profile != null) {
      _populateControllers(res.profile!);
      setState(() {
        _isLoading = false;
        _requiresAuth = false;
        _profile = res.profile;
        _memories = res.memories;
        _stats = res.stats;
      });
      return;
    }

    setState(() {
      _isLoading = false;
      _requiresAuth = res.requiresAuth;
      _statusMessage = res.message;
      _isErrorStatus = true;
    });
  }

  Future<void> _saveProfile() async {
    final String fullName = _fullNameController.text.trim();
    if (fullName.length < 2) {
      setState(() {
        _statusMessage = 'Full name must be at least 2 characters.';
        _isErrorStatus = true;
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _statusMessage = null;
      _isErrorStatus = false;
    });

    final PersonalProfileResult res = await ref
        .read(profileServiceProvider)
        .updateProfile(
          fullName: fullName,
          nickname: _nicknameController.text,
          phone: _phoneController.text,
          city: _cityController.text,
          occupation: _occupationController.text,
          dateOfBirth: _dobController.text,
          emergencyContact: _emergencyController.text,
          bio: _bioController.text,
        );
    if (!mounted) return;

    if (res.success && res.profile != null) {
      _populateControllers(res.profile!);
      unawaited(
        ref
            .read(authSessionProvider.notifier)
            .updateUserFullName(res.profile!.fullName),
      );
      setState(() {
        _isSaving = false;
        _profile = res.profile;
        _memories = res.memories;
        _stats = res.stats;
        _statusMessage = res.message;
        _isErrorStatus = false;
      });
      return;
    }

    setState(() {
      _isSaving = false;
      _requiresAuth = res.requiresAuth;
      _statusMessage = res.message;
      _isErrorStatus = true;
    });
  }

  Future<void> _addMemory() async {
    final String text = _memoryController.text.trim();
    if (text.length < 2 || _isAddingMemory) {
      return;
    }

    setState(() => _isAddingMemory = true);
    final result = await ref.read(profileServiceProvider).addMemory(text);
    if (!mounted) return;

    if (result.success) {
      _memoryController.clear();
      await _loadProfile();
      if (!mounted) return;
      setState(() {
        _isAddingMemory = false;
        _statusMessage = result.message;
        _isErrorStatus = false;
      });
    } else {
      setState(() {
        _isAddingMemory = false;
        _statusMessage = result.message;
        _isErrorStatus = true;
      });
    }
  }

  Future<void> _deleteMemory(UserMemoryItem item) async {
    final result = await ref.read(profileServiceProvider).deleteMemory(item.id);
    if (!mounted) return;
    if (result.success) {
      setState(() {
        _memories = _memories
            .where((UserMemoryItem m) => m.id != item.id)
            .toList(growable: false);
        _statusMessage = result.message;
        _isErrorStatus = false;
      });
    } else {
      setState(() {
        _statusMessage = result.message;
        _isErrorStatus = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color accentText = NeoColors.accentTextFor(context);

    return NeoScaffoldFrame(
      useWarmLightGradient: true,
      padding: const EdgeInsets.symmetric(
        horizontal: NeoConstants.pageMargin,
        vertical: NeoConstants.gutterMd,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            children: <Widget>[
              Row(
                children: <Widget>[
                  NeoCircleIconButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: 'Back to Chat',
                    onPressed: () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        context.go(AppRoutes.chat);
                      }
                    },
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: NeoBrandPill(),
                    ),
                  ),
                  NeoCircleIconButton(
                    icon: Icons.refresh_rounded,
                    tooltip: 'Fetch latest from MySQL',
                    onPressed: () {
                      if (!_isLoading) {
                        unawaited(_loadProfile());
                      }
                    },
                  ),
                ],
              ),
          const SizedBox(height: NeoConstants.gutterMd),
          Expanded(
            child: _isLoading
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        CircularProgressIndicator(color: colorScheme.primary),
                        const SizedBox(height: 12),
                        Text(
                          'Fetching personal info from MySQL database...',
                          style: textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  )
                : _requiresAuth
                    ? Center(
                        child: Container(
                          padding: const EdgeInsets.all(22),
                          decoration: BoxDecoration(
                            color: colorScheme.surface,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: colorScheme.outlineVariant
                                  .withValues(alpha: 0.45),
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                Icons.person_pin_circle_outlined,
                                size: 42,
                                color: colorScheme.primary,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Connect Your Personal Info',
                                style: textTheme.titleMedium,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _statusMessage ??
                                    'Sign in to load your MySQL profile, memories, and database stats.',
                                style: textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 18),
                              NeoPrimaryPillButton(
                                label: 'Sign In to Connect',
                                leadingIcon: const Icon(Icons.login_rounded, size: 18),
                                onPressed: () => context.go(AppRoutes.login),
                              ),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadProfile,
                        child: SingleChildScrollView(
                          controller: _scrollController,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.only(bottom: 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              _DatabaseSummaryCard(
                                profile: _profile,
                                stats: _stats,
                                memoriesCount: _memories.length,
                                accentText: accentText,
                              ),
                              if (_statusMessage != null) ...<Widget>[
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: (_isErrorStatus
                                            ? colorScheme.error
                                            : colorScheme.primary)
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: (_isErrorStatus
                                              ? colorScheme.error
                                              : colorScheme.primary)
                                          .withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Text(
                                    _statusMessage!,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: _isErrorStatus
                                          ? colorScheme.error
                                          : accentText,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 16),
                              Text(
                                'Personal Information',
                                style: textTheme.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Stored in MySQL and automatically shared with NEO AI in Chat & Voice.',
                                style: textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 14),
                              NeoTextField(
                                label: 'Full Name',
                                hintText: 'Your full name',
                                prefixIcon: Icons.person_outline_rounded,
                                controller: _fullNameController,
                                textCapitalization: TextCapitalization.words,
                              ),
                              const SizedBox(height: 12),
                              NeoTextField(
                                label: 'Nickname / Call Me',
                                hintText: 'Optional preferred name',
                                prefixIcon: Icons.badge_outlined,
                                controller: _nicknameController,
                                textCapitalization: TextCapitalization.words,
                              ),
                              const SizedBox(height: 12),
                              NeoTextField(
                                label: 'Phone Number',
                                hintText: '+91 98765 43210',
                                prefixIcon: Icons.phone_outlined,
                                controller: _phoneController,
                                keyboardType: TextInputType.phone,
                              ),
                              const SizedBox(height: 12),
                              NeoTextField(
                                label: 'City / Location',
                                hintText: 'e.g. Coimbatore, Tamil Nadu',
                                prefixIcon: Icons.location_on_outlined,
                                controller: _cityController,
                                textCapitalization: TextCapitalization.words,
                              ),
                              const SizedBox(height: 12),
                              NeoTextField(
                                label: 'Occupation / Role',
                                hintText: 'e.g. Software Developer, Student',
                                prefixIcon: Icons.work_outline_rounded,
                                controller: _occupationController,
                                textCapitalization: TextCapitalization.sentences,
                              ),
                              const SizedBox(height: 12),
                              NeoTextField(
                                label: 'Date of Birth',
                                hintText: 'e.g. 15 May 2003',
                                prefixIcon: Icons.cake_outlined,
                                controller: _dobController,
                              ),
                              const SizedBox(height: 12),
                              NeoTextField(
                                label: 'Emergency Contact',
                                hintText: 'Name & phone number',
                                prefixIcon: Icons.contact_emergency_outlined,
                                controller: _emergencyController,
                              ),
                              const SizedBox(height: 12),
                              NeoTextField(
                                label: 'About / Bio',
                                hintText: 'Anything you want NEO AI to know about you',
                                prefixIcon: Icons.notes_rounded,
                                controller: _bioController,
                                textCapitalization: TextCapitalization.sentences,
                              ),
                              const SizedBox(height: 18),
                              NeoPrimaryPillButton(
                                label: 'Save Personal Info to Database',
                                isLoading: _isSaving,
                                leadingIcon: const Icon(
                                  Icons.cloud_done_outlined,
                                  size: 18,
                                ),
                                onPressed: _saveProfile,
                              ),
                              const SizedBox(height: 24),
                              Text(
                                'Saved Personal Memories (${_memories.length})',
                                style: textTheme.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'You can also say "Remember that..." in Voice or Chat.',
                                style: textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: <Widget>[
                                  Expanded(
                                    child: TextField(
                                      controller: _memoryController,
                                      textInputAction: TextInputAction.done,
                                      onSubmitted: (_) => _addMemory(),
                                      style: textTheme.bodyMedium,
                                      decoration: const InputDecoration(
                                        hintText:
                                            'Add personal fact (e.g. My favorite drink is filter coffee)',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  FilledButton.icon(
                                    onPressed:
                                        _isAddingMemory ? null : _addMemory,
                                    icon: const Icon(Icons.add_rounded, size: 18),
                                    label: const Text('Save'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              if (_memories.isEmpty)
                                Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: colorScheme.surface,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: colorScheme.outlineVariant
                                          .withValues(alpha: 0.4),
                                    ),
                                  ),
                                  child: Text(
                                    'No personal memories saved yet.',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                )
                              else
                                ..._memories.map(
                                  (UserMemoryItem item) => Container(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    padding: const EdgeInsets.fromLTRB(
                                      14,
                                      10,
                                      8,
                                      10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colorScheme.surface,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: colorScheme.outlineVariant
                                            .withValues(alpha: 0.45),
                                      ),
                                    ),
                                    child: Row(
                                      children: <Widget>[
                                        Icon(
                                          Icons.auto_awesome_rounded,
                                          size: 16,
                                          color: colorScheme.primary,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            item.memoryText,
                                            style: textTheme.bodySmall,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Delete memory',
                                          onPressed: () => _deleteMemory(item),
                                          icon: Icon(
                                            Icons.delete_outline_rounded,
                                            size: 18,
                                            color: colorScheme.error,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
          ),
        ],
      ),
    ),
      ),
    );
  }
}

class _DatabaseSummaryCard extends StatelessWidget {
  const _DatabaseSummaryCard({
    required this.profile,
    required this.stats,
    required this.memoriesCount,
    required this.accentText,
  });

  final PersonalInfoModel? profile;
  final DatabaseStatsModel stats;
  final int memoriesCount;
  final Color accentText;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.storage_rounded, size: 18, color: accentText),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  profile?.email ?? 'MySQL Connected',
                  style: textTheme.labelLarge?.copyWith(color: accentText),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'MySQL Live',
                  style: textTheme.labelSmall?.copyWith(
                    color: accentText,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: <Widget>[
              _StatChip(label: 'Chats', value: stats.conversationsCount),
              _StatChip(label: 'Messages', value: stats.messagesCount),
              _StatChip(label: 'Actions', value: stats.savedActionsCount),
              _StatChip(label: 'Memories', value: memoriesCount),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '$label: $value',
        style: textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }
}
