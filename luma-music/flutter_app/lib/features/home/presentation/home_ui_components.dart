import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/luma_theme.dart';
import '../../catalog/domain/search_result.dart';

class StaggerReveal extends StatefulWidget {
  final int index;
  final Widget child;

  const StaggerReveal({super.key, required this.index, required this.child});

  @override
  State<StaggerReveal> createState() => _StaggerRevealState();
}

class _StaggerRevealState extends State<StaggerReveal> {
  Timer? _timer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(
      Duration(
        milliseconds: min(widget.index, 7) * LumaMotion.stagger.inMilliseconds,
      ),
      () {
        if (mounted) setState(() => _visible = true);
      },
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedSlide(
      offset: _visible ? Offset.zero : const Offset(0, .025),
      duration: LumaMotion.duration(context, LumaMotion.ui),
      curve: LumaMotion.enterCurve,
      child: AnimatedOpacity(
        opacity: _visible ? 1 : 0,
        duration: LumaMotion.duration(context, LumaMotion.ui),
        curve: LumaMotion.enterCurve,
        child: widget.child,
      ),
    );
  }
}

class PressScale extends StatefulWidget {
  final VoidCallback onTap;
  final Widget child;

  const PressScale({super.key, required this.onTap, required this.child});

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: LumaMotion.press);
    _scale = Tween<double>(begin: 1, end: LumaMotion.pressScale).animate(
      CurvedAnimation(parent: _controller, curve: LumaMotion.enterCurve),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller.duration = LumaMotion.duration(context, LumaMotion.press);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _setPressed(bool pressed) {
    if (pressed) {
      unawaited(_controller.forward());
    } else {
      unawaited(_controller.reverse());
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () {
      unawaited(HapticFeedback.selectionClick());
      widget.onTap();
    },
    onTapDown: (_) => _setPressed(true),
    onTapCancel: () => _setPressed(false),
    onTapUp: (_) => _setPressed(false),
    child: ScaleTransition(scale: _scale, child: widget.child),
  );
}

class LumaMark extends StatelessWidget {
  final double size;
  final ValueListenable<Color> accent;
  const LumaMark({super.key, required this.size, required this.accent});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Color>(
    valueListenable: accent,
    builder: (context, color, _) => SizedBox(
      width: size,
      height: size,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          _bar(color, size * .34),
          const SizedBox(width: 3),
          _bar(color, size * .66),
          const SizedBox(width: 3),
          _bar(color, size * .48),
        ],
      ),
    ),
  );

  Widget _bar(Color color, double height) => Container(
    width: 3.5,
    height: height,
    margin: EdgeInsets.only(bottom: size * .16),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(3),
    ),
  );
}

class LoadingRows extends StatelessWidget {
  const LoadingRows({super.key});

  @override
  Widget build(BuildContext context) => Column(
    children: List.generate(
      4,
      (index) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: Colors.white10,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 11,
                    width: double.infinity,
                    color: Colors.white10,
                  ),
                  const SizedBox(height: 9),
                  Container(height: 9, width: 130, color: Colors.white10),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class LoadingCardRail extends StatefulWidget {
  const LoadingCardRail({super.key});

  @override
  State<LoadingCardRail> createState() => _LoadingCardRailState();
}

class _LoadingCardRailState extends State<LoadingCardRail>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMotion());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  void _syncMotion() {
    if (!mounted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
      _pulse.value = .5;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 204,
    child: AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) => ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: 3,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) => Opacity(
          opacity: .62 + _pulse.value * .22,
          child: SizedBox(
            width: 148,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: LumaColors.surfaceRaised,
                      borderRadius: BorderRadius.circular(LumaRadii.card),
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
                const SizedBox(height: 9),
                Container(
                  width: 112,
                  height: 12,
                  decoration: BoxDecoration(
                    color: LumaColors.surfaceRaised,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(height: 7),
                Container(
                  width: 76,
                  height: 10,
                  decoration: BoxDecoration(
                    color: LumaColors.surface,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class GenreLoadingFooter extends StatelessWidget {
  const GenreLoadingFooter({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(vertical: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(
          minHeight: 2,
          color: Theme.of(context).colorScheme.primary,
          backgroundColor: LumaColors.border,
        ),
        SizedBox(height: 10),
        Text(
          'Finding the next tracks for your mix…',
          style: TextStyle(color: LumaColors.muted, fontSize: 12),
        ),
      ],
    ),
  );
}

class SearchSectionLabel extends StatelessWidget {
  const SearchSectionLabel({super.key, required this.label, this.count});

  final String label;
  final int? count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 20, 14, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: LumaColors.ink,
              fontSize: 15,
              fontWeight: FontWeight.w700,
              letterSpacing: -.2,
            ),
          ),
        ),
        if (count != null)
          Text(
            '$count',
            style: const TextStyle(color: LumaColors.muted, fontSize: 11),
          ),
      ],
    ),
  );
}

class SearchEntityCover extends StatelessWidget {
  const SearchEntityCover({
    super.key,
    required this.entity,
    required this.circular,
    this.size = 44,
  });

  final SearchEntity entity;
  final bool circular;
  final double size;

  @override
  Widget build(BuildContext context) {
    final pixelSize = (size * MediaQuery.devicePixelRatioOf(context)).round();
    final image = entity.cover.isEmpty
        ? const ColoredBox(
            color: LumaColors.surfaceRaised,
            child: Center(
              child: Icon(Icons.music_note_rounded, color: LumaColors.muted),
            ),
          )
        : Image.network(
            entity.cover,
            fit: BoxFit.cover,
            cacheWidth: pixelSize,
            cacheHeight: pixelSize,
            loadingBuilder: (_, child, progress) => progress == null
                ? child
                : const ColoredBox(color: LumaColors.surfaceRaised),
            errorBuilder: (context, error, stackTrace) => const ColoredBox(
              color: LumaColors.surfaceRaised,
              child: Center(
                child: Icon(Icons.music_note_rounded, color: LumaColors.muted),
              ),
            ),
          );
    return SizedBox.square(
      dimension: size,
      child: circular
          ? ClipOval(child: image)
          : ClipRRect(
              borderRadius: BorderRadius.circular((size * .11).clamp(4.0, 12.0)),
              child: image,
            ),
    );
  }
}

class SearchWelcomePanel extends StatelessWidget {
  const SearchWelcomePanel({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 22, 14, 12),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: LumaColors.surface,
        borderRadius: BorderRadius.circular(LumaRadii.card),
      ),
      child: const Padding(
        padding: EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.search_rounded, color: LumaColors.muted, size: 20),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Find your next listen',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  SizedBox(height: 5),
                  Text(
                    'Search songs, artists, and albums. Your recent plays and picks will show up here.',
                    style: TextStyle(
                      color: LumaColors.muted,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class SearchHintPanel extends StatelessWidget {
  const SearchHintPanel({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.fromLTRB(14, 12, 14, 4),
    child: Row(
      children: [
        Icon(Icons.search_rounded, color: LumaColors.muted, size: 19),
        SizedBox(width: 10),
        Expanded(
          child: Text(
            'Add a little more to search songs, artists, and albums.',
            style: TextStyle(color: LumaColors.muted, fontSize: 12),
          ),
        ),
      ],
    ),
  );
}

class SearchLoadingPanel extends StatefulWidget {
  const SearchLoadingPanel({super.key, required this.label});

  final String label;

  @override
  State<SearchLoadingPanel> createState() => _SearchLoadingPanelState();
}

class _SearchLoadingPanelState extends State<SearchLoadingPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shimmer;

  @override
  void initState() {
    super.initState();
    _shimmer = AnimationController(
      vsync: this,
      duration: LumaMotion.signalCycle,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMotion());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  void _syncMotion() {
    if (!mounted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _shimmer.stop();
      _shimmer.value = .5;
    } else if (!_shimmer.isAnimating) {
      _shimmer.repeat();
    }
  }

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skeleton = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const SearchSectionLabel(label: 'Songs'),
        const SearchSkeletonRow(featured: true),
        const SearchSkeletonRow(),
        const SearchSkeletonRow(),
        const SearchSectionLabel(label: 'Artists'),
        SizedBox(
          height: 84,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(
              5,
              (_) => const Column(
                children: [
                  SearchSkeletonBlock(width: 48, height: 48, radius: 24),
                  SizedBox(height: 7),
                  SearchSkeletonBlock(width: 38, height: 7, radius: 4),
                ],
              ),
            ),
          ),
        ),
        const SearchSectionLabel(label: 'Albums'),
        const SearchSkeletonRow(),
        const SearchSkeletonRow(),
      ],
    );
    return Semantics(
      label: widget.label,
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: LumaTokens.of(context).playbackAccent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.label,
                    style: const TextStyle(
                      color: LumaColors.muted,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            AnimatedBuilder(
              animation: _shimmer,
              child: ExcludeSemantics(child: skeleton),
              builder: (context, child) => ShaderMask(
                blendMode: BlendMode.srcATop,
                shaderCallback: (bounds) {
                  final edge = -1.35 + _shimmer.value * 2.7;
                  return LinearGradient(
                    begin: Alignment(edge, 0),
                    end: Alignment(edge + 1.2, 0),
                    colors: const [
                      LumaColors.surfaceRaised,
                      LumaColors.border,
                      LumaColors.surfaceRaised,
                    ],
                    stops: const [0, .5, 1],
                  ).createShader(bounds);
                },
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SearchSkeletonRow extends StatelessWidget {
  const SearchSkeletonRow({super.key, this.featured = false});

  final bool featured;

  @override
  Widget build(BuildContext context) {
    final coverSize = featured ? 62.0 : 48.0;
    final titleWidth = min(
      featured ? 172.0 : 140.0,
      MediaQuery.sizeOf(context).width * .42,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 5, 14, 9),
      child: Row(
        children: [
          SearchSkeletonBlock(width: coverSize, height: coverSize, radius: 6),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SearchSkeletonBlock(width: titleWidth, height: 12, radius: 5),
                const SizedBox(height: 8),
                const SearchSkeletonBlock(width: 112, height: 8, radius: 4),
              ],
            ),
          ),
          if (!featured) const SizedBox(width: 22),
        ],
      ),
    );
  }
}

class SearchSkeletonBlock extends StatelessWidget {
  const SearchSkeletonBlock({
    super.key,
    required this.width,
    required this.height,
    this.radius = 5,
  });

  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: LumaColors.surfaceRaised,
        borderRadius: BorderRadius.circular(radius),
      ),
    ),
  );
}

class SearchMessagePanel extends StatelessWidget {
  const SearchMessagePanel({
    super.key,
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 20, 14, 8),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: LumaColors.surface,
        borderRadius: BorderRadius.circular(LumaRadii.card),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: LumaColors.muted, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    detail,
                    style: const TextStyle(
                      color: LumaColors.muted,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
