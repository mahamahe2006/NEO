import 'package:flutter/material.dart';

import '../../core/theme/neo_spacing.dart';

/// Subtle pulsing skeleton placeholder for loading search and widget states.
class NeoSkeleton extends StatefulWidget {
  const NeoSkeleton({
    super.key,
    this.width = double.infinity,
    this.height = 14,
    this.borderRadius = NeoSpacing.radiusSm,
  });

  final double width;
  final double height;
  final double borderRadius;

  @override
  State<NeoSkeleton> createState() => _NeoSkeletonState();
}

class _NeoSkeletonState extends State<NeoSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color base = Theme.of(context).colorScheme.surfaceContainerHighest;
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        final double alpha = 0.4 + (_controller.value * 0.45);
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: base.withValues(alpha: alpha),
            borderRadius: BorderRadius.circular(widget.borderRadius),
          ),
        );
      },
    );
  }
}

/// Standard skeleton card used while search or dashboard data loads.
class NeoSkeletonCard extends StatelessWidget {
  const NeoSkeletonCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: NeoSpacing.cardPadding,
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            NeoSkeleton(width: 140, height: 14),
            SizedBox(height: 10),
            NeoSkeleton(height: 12),
            SizedBox(height: 8),
            NeoSkeleton(width: 220, height: 12),
          ],
        ),
      ),
    );
  }
}
