import 'package:flutter/material.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';

/// Subpages use a crisp fade-scale transition on desktop (no horizontal sweep)
/// and retain a fluid directional slide on mobile touch layouts.
abstract final class AppPageRoutes {
  static const _slideFraction = 0.08;

  static Future<T?> push<T extends Object?>(BuildContext context, Widget page) {
    AppShellSelect.closeAll();
    return Navigator.of(context).push<T>(
      build<T>(
        page,
        reduceMotion: MediaQuery.disableAnimationsOf(context),
        touch: AppMobileUi.useTouchChrome(context),
      ),
    );
  }

  static Route<T> build<T extends Object?>(
    Widget page, {
    bool reduceMotion = false,
    bool? touch,
  }) {
    final forward = reduceMotion
        ? Duration.zero
        : (touch == false ? AppMotion.desktopPage : AppMotion.page);
    final reverse = reduceMotion
        ? Duration.zero
        : (touch == false ? AppMotion.desktopPageReverse : AppMotion.page);
    return PageRouteBuilder<T>(
      transitionDuration: forward,
      reverseTransitionDuration: reverse,
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          _SubpageTransition(
            animation: animation,
            reduceMotion: reduceMotion,
            touch: touch,
            child: child,
          ),
    );
  }
}

class _SubpageTransition extends StatefulWidget {
  const _SubpageTransition({
    required this.animation,
    required this.reduceMotion,
    this.touch,
    required this.child,
  });
  final Animation<double> animation;
  final bool reduceMotion;
  final bool? touch;
  final Widget child;

  @override
  State<_SubpageTransition> createState() => _SubpageTransitionState();
}

class _SubpageTransitionState extends State<_SubpageTransition> {
  // Retain the curve's direction when a user reverses before arrival; switching
  // to a fresh reverse curve mid-flight would jump to another visual position.
  late CurvedAnimation _curved;

  void _bindAnimation() {
    _curved = CurvedAnimation(
      parent: widget.animation,
      curve: AppMotion.pageCurve,
      reverseCurve: Curves.easeInCubic,
    );
  }

  @override
  void initState() {
    super.initState();
    _bindAnimation();
  }

  @override
  void didUpdateWidget(covariant _SubpageTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animation != oldWidget.animation) {
      _curved.dispose();
      _bindAnimation();
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.reduceMotion || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    final isTouch = widget.touch ?? AppMobileUi.useTouchChrome(context);
    if (isTouch) {
      final direction = Directionality.of(context);
      return FadeTransition(
        opacity: _curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(AppPageRoutes._slideFraction, 0),
            end: Offset.zero,
          ).animate(_curved),
          textDirection: direction,
          child: widget.child,
        ),
      );
    }
    // Desktop: instant-feeling micro-scale + clean fade without horizontal sweep.
    return FadeTransition(
      opacity: _curved,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.988, end: 1.0).animate(_curved),
        child: widget.child,
      ),
    );
  }
}
