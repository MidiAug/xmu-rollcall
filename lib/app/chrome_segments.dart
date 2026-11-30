part of 'chrome.dart';

/// One option in the shared, single-selection segmented control.
class AppSegment<T> {
  const AppSegment({required this.value, required this.label, this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

/// Compact icon + label choices on one neutral track. Supports touch, keyboard
/// traversal and radio-group semantics without changing the surrounding layout.
class AppSegmentedControl<T> extends StatefulWidget {
  const AppSegmentedControl({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.expanded = false,
    this.compact = false,
    this.enabled = true,
    this.trackOnTouch = false,
  });

  final List<AppSegment<T>> segments;
  final T value;
  final ValueChanged<T> onChanged;
  final bool expanded;

  /// Embedded desktop choices use a 32px target without the raised 44px track.
  /// Touch tabs retain 48px targets; touch tracks use at least 44px per choice.
  final bool compact;
  final bool enabled;
  /// Explicit filled track for GPA, calendar and exam filters on touch pages.
  final bool trackOnTouch;

  @override
  State<AppSegmentedControl<T>> createState() => _AppSegmentedControlState<T>();
}

class _AppSegmentedControlState<T> extends State<AppSegmentedControl<T>> {
  final _nodes = <FocusNode>[];

  void _syncNodes() {
    while (_nodes.length < widget.segments.length) {
      _nodes.add(FocusNode());
    }
    while (_nodes.length > widget.segments.length) {
      _nodes.removeLast().dispose();
    }
  }

  @override
  void initState() {
    super.initState();
    _syncNodes();
  }

  @override
  void didUpdateWidget(covariant AppSegmentedControl<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncNodes();
  }

  @override
  void dispose() {
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (!widget.enabled || event is! KeyDownEvent || widget.segments.isEmpty) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final focused = _nodes.indexWhere((node) => node.hasFocus);
    if (focused < 0) return KeyEventResult.ignored;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final int next;
    if (key == LogicalKeyboardKey.arrowRight) {
      next = (focused + (rtl ? -1 : 1)) % _nodes.length;
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      next = (focused + (rtl ? 1 : -1)) % _nodes.length;
    } else if (key == LogicalKeyboardKey.home) {
      next = 0;
    } else if (key == LogicalKeyboardKey.end) {
      next = _nodes.length - 1;
    } else {
      return KeyEventResult.ignored;
    }
    _nodes[next].requestFocus();
    _select(next);
    return KeyEventResult.handled;
  }

  void _select(int index) {
    if (!widget.enabled) return;
    final next = widget.segments[index].value;
    if (next != widget.value) widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final style = Theme.of(context).textTheme.labelLarge!.copyWith(
      fontWeight: widget.compact ? FontWeight.w600 : null,
    );
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    var segmentWidth = 0.0;
    for (final segment in widget.segments) {
      painter.text = TextSpan(text: segment.label, style: style);
      painter.layout();
      final width = painter.width + (segment.icon == null ? 0 : 24) + 20;
      if (width > segmentWidth) segmentWidth = width;
    }
    painter.dispose();
    final touch = AppMobileUi.useTouchChrome(context);
    if (touch) {
      segmentWidth =
          (segmentWidth - (widget.segments.any((s) => s.icon != null) ? 24 : 0))
              .clamp(48.0, double.infinity);
    }
    final selected = widget.segments.indexWhere((s) => s.value == widget.value);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final x = widget.segments.length < 2
        ? 0.0
        : (selected.clamp(0, widget.segments.length - 1) /
                      (widget.segments.length - 1) *
                      2 -
                  1) *
              (rtl ? -1 : 1);
    final highContrast = MediaQuery.highContrastOf(context);
    if (widget.expanded && widget.segments.isNotEmpty) {
      return LayoutBuilder(
        builder: (context, bounds) {
          if (bounds.maxWidth.isFinite &&
              bounds.maxWidth < segmentWidth * widget.segments.length + 6) {
            // Keep the complete range names at large text sizes. Balance the
            // rows while retaining one focus group and its original key order.
            final available = (bounds.maxWidth - 6).clamp(0.0, double.infinity);
            final maxColumns = ((available + 4) / (segmentWidth + 4))
                .floor()
                .clamp(1, widget.segments.length);
            final rows = (widget.segments.length / maxColumns).ceil();
            final columns = (widget.segments.length / rows).ceil();
            final width = (available - (columns - 1) * 4) / columns;
            return Focus(
              canRequestFocus: false,
              includeSemantics: false,
              onKeyEvent: _handleKey,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: p.track,
                  borderRadius: BorderRadius.circular(AppRadii.segmentTrack),
                ),
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (var i = 0; i < widget.segments.length; i++)
                      SizedBox(
                        width: width,
                        child: DecoratedBox(
                          key: i == selected
                              ? const ValueKey('segment-selection')
                              : null,
                          decoration: i == selected
                              ? _segmentThumbDecoration(
                                  p,
                                  highContrast: highContrast,
                                  radius: AppRadii.segmentThumb,
                                )
                              : const BoxDecoration(),
                          child: _segment(i),
                        ),
                      ),
                  ],
                ),
              ),
            );
          }
          return _track(context, p, touch, selected, x, segmentWidth);
        },
      );
    }
    return _track(context, p, touch, selected, x, segmentWidth);
  }

  BoxDecoration _segmentThumbDecoration(
    AppPalette p, {
    required bool highContrast,
    required double radius,
  }) => BoxDecoration(
    color: p.isDark ? const Color(0xFF343946) : p.surface,
    borderRadius: BorderRadius.circular(radius),
    border: highContrast
        ? Border.all(color: p.primary)
        : Border.all(color: p.surfaceBorder),
    boxShadow: highContrast
        ? null
        : [
            BoxShadow(
              color: Colors.black.withValues(alpha: p.isDark ? .26 : .08),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: p.isDark ? .14 : .04),
              blurRadius: 1,
              offset: const Offset(0, 0.5),
            ),
          ],
  );

  Widget _track(
    BuildContext context,
    AppPalette p,
    bool touch,
    int selected,
    double x,
    double segmentWidth,
  ) {
    if (touch && !widget.trackOnTouch) {
      return Focus(
        canRequestFocus: false,
        includeSemantics: false,
        onKeyEvent: _handleKey,
        child: SizedBox(
          height: widget.compact ? null : AppMobileUi.target,
          child: Stack(
            children: [
              if (selected >= 0)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 2,
                  child: AnimatedAlign(
                    alignment: Alignment(x, 0),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : AppMotion.fast,
                    child: FractionallySizedBox(
                      widthFactor: 1 / widget.segments.length,
                      heightFactor: 1,
                      child: ColoredBox(
                        key: const ValueKey('segment-selection'),
                        color: p.primary,
                      ),
                    ),
                  ),
                ),
              Row(
                mainAxisSize: widget.expanded
                    ? MainAxisSize.max
                    : MainAxisSize.min,
                children: [
                  for (var i = 0; i < widget.segments.length; i++)
                    if (widget.expanded)
                      Expanded(child: _segment(i))
                    else
                      SizedBox(width: segmentWidth, child: _segment(i)),
                ],
              ),
            ],
          ),
        ),
      );
    }
    final highContrast = MediaQuery.highContrastOf(context);
    const thumbRadius = AppRadii.segmentThumb;
    return Focus(
      canRequestFocus: false,
      includeSemantics: false,
      onKeyEvent: _handleKey,
      child: Container(
        padding: widget.compact
            ? const EdgeInsets.symmetric(horizontal: 2)
            : const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: p.track,
          border: widget.compact
              ? null
              : Border.all(color: highContrast ? p.muted : p.trackRim),
          borderRadius: BorderRadius.circular(AppRadii.segmentTrack),
        ),
        foregroundDecoration: widget.compact
            ? BoxDecoration(
                border: Border.all(color: highContrast ? p.muted : p.trackRim),
                borderRadius: BorderRadius.circular(AppRadii.segmentTrack),
              )
            : null,
        child: Stack(
          children: [
            if (selected >= 0)
              Positioned.fill(
                child: AnimatedAlign(
                  key: const ValueKey('segment-selection'),
                  alignment: Alignment(x, 0),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: AppMotion.springCurve,
                  child: FractionallySizedBox(
                    widthFactor: 1 / widget.segments.length,
                    heightFactor: 1,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: widget.compact ? 2 : 0,
                      ),
                      child: DecoratedBox(
                        decoration: _segmentThumbDecoration(
                          p,
                          highContrast: highContrast,
                          radius: thumbRadius,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Row(
              mainAxisSize: widget.expanded
                  ? MainAxisSize.max
                  : MainAxisSize.min,
              children: [
                for (var i = 0; i < widget.segments.length; i++)
                  if (widget.expanded)
                    Expanded(child: _segment(i))
                  else
                    SizedBox(width: segmentWidth, child: _segment(i)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _segment(int index) {
    final s = widget.segments[index];
    return _SegmentButton(
      key: ValueKey(s.value),
      label: s.label,
      icon: s.icon,
      selected: s.value == widget.value,
      focusNode: _nodes[index],
      onTap: () => _select(index),
      compact: widget.compact,
      enabled: widget.enabled,
      touchTrack: widget.trackOnTouch && AppMobileUi.useTouchChrome(context),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.focusNode,
    required this.onTap,
    required this.compact,
    required this.enabled,
    required this.touchTrack,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final FocusNode focusNode;
  final VoidCallback onTap;
  final bool compact;
  final bool enabled;
  final bool touchTrack;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    if (AppMobileUi.useTouchChrome(context) && !touchTrack) {
      final foreground = (selected ? p.primary : p.muted).withValues(
        alpha: enabled ? 1 : .55,
      );
      return Semantics(
        selected: selected,
        enabled: enabled,
        inMutuallyExclusiveGroup: true,
        child: TextButton(
          focusNode: focusNode,
          onPressed: enabled ? onTap : null,
          style: TextButton.styleFrom(
            minimumSize: const Size(AppMobileUi.target, AppMobileUi.target),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            foregroundColor: foreground,
            shape: const RoundedRectangleBorder(),
            textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      );
    }

    return _AppSurfaceInteraction(
      onTap: enabled ? onTap : null,
      focusNode: focusNode,
      builder: (context, states) {
        final hovered = states.contains(WidgetState.hovered);
        final pressed = states.contains(WidgetState.pressed);
        final focused = states.contains(WidgetState.focused);
        final foreground =
            (selected
                    ? p.ink
                    : (hovered || pressed)
                    ? Color.lerp(p.muted, p.ink, .65)!
                    : p.muted)
                .withValues(alpha: enabled ? 1 : .55);
        final overlayBase = p.isDark ? Colors.white : p.ink;
        final overlayAlpha = pressed
            ? (selected ? .05 : (p.isDark ? .10 : .08))
            : hovered
            ? (selected ? .03 : (p.isDark ? .06 : .045))
            : 0.0;
        final radius = BorderRadius.circular(AppRadii.segmentThumb);
        return Semantics(
          button: true,
          selected: selected,
          enabled: enabled,
          inMutuallyExclusiveGroup: true,
          child: _AppFocusOutline(
            focused: focused,
            inset: 2.5,
            radius: compact ? AppRadii.input - 4 : AppRadii.input - 5,
            child: ClipRRect(
              borderRadius: radius,
              child: AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : AppMotion.instant,
                curve: AppMotion.instantCurve,
                constraints: BoxConstraints(
                  minHeight: touchTrack
                      ? 38
                      : compact
                      ? 32
                      : 30,
                ),
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 6 : 8,
                  vertical: compact ? 2 : 3,
                ),
                decoration: BoxDecoration(
                  color: overlayBase.withValues(alpha: overlayAlpha),
                  borderRadius: radius,
                  border: Border.all(color: AppPalette.clearOf(p.focus)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 18, color: foreground),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: foreground,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
