import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'app_service_symbol.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';

/// Equal-weight directory controls. Static surfaces avoid per-entry blur.
class AppServiceTile extends StatelessWidget {
  const AppServiceTile({
    super.key,
    required this.title,
    required this.description,
    required this.icon,
    required this.onPressed,
    this.compact = false,
    this.showDescription = true,
    this.trailing,
    this.tone = AppServiceTone.primary,
  });
  final String title, description;
  final IconData icon;
  final VoidCallback onPressed;

  /// Horizontal directory entry (e.g. wide 2-column sub-directories).
  final bool compact;
  final bool showDescription;

  /// Optional live summary / KPI readout placed beside the entry cue.
  final Widget? trailing;
  final AppServiceTone tone;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final radius = BorderRadius.circular(AppRadii.service);
    final touch = AppMobileUi.useTouchChrome(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final symbolSize = touch ? 40.0 : 36.0;
    final symbol = AppServiceSymbol(
      key: const ValueKey('service-symbol'),
      icon: icon,
      size: symbolSize,
      tone: tone,
    );
    final label = Text(
      title,
      maxLines: compact || scale <= 1.2 ? 1 : 2,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        fontSize: touch && !showDescription ? 15 : (touch ? 16 : 15),
        height: 1.25,
        fontWeight: FontWeight.w600,
        color: p.ink,
      ),
    );
    final detail = Text(
      description,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        fontSize: 12,
        color: p.muted,
        height: 1.35,
      ),
    );
    final entryCue = ExcludeSemantics(
      child: Icon(AppIcons.right, size: 15, color: p.subtle),
    );
    return Semantics(
      button: true,
      child: AppGlassSurface(
        blur: 0,
        opacity: 1,
        cacheShadows:
            !kIsWeb && defaultTargetPlatform == TargetPlatform.windows,
        borderRadius: radius,
        child: AppHoverSurface(
          outlined: false,
          backgroundColor: Colors.transparent,
          borderRadius: radius,
          padding: compact
              ? EdgeInsets.symmetric(
                  horizontal: AppSpace.md,
                  vertical: touch ? 12 : 14,
                )
              : touch
              ? EdgeInsets.all(showDescription ? AppSpace.md : 14)
              : const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          onTap: onPressed,
          child: compact
              ? ConstrainedBox(
                  constraints: BoxConstraints(minHeight: touch ? 48 : 54),
                  child: Row(
                    children: [
                      symbol,
                      const SizedBox(width: AppSpace.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            label,
                            if (showDescription) ...[
                              const SizedBox(height: 3),
                              detail,
                            ],
                          ],
                        ),
                      ),
                      if (trailing != null) ...[
                        const SizedBox(width: AppSpace.sm),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: trailing!,
                          ),
                        ),
                      ],
                      const SizedBox(width: AppSpace.sm),
                      entryCue,
                    ],
                  ),
                )
              : ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: showDescription
                        ? (touch ? 94 : 84)
                        : symbolSize +
                              12 +
                              MediaQuery.textScalerOf(context).scale(16) *
                                  1.25 *
                                  (scale > 1.2 ? 2 : 1),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(minHeight: symbolSize),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            symbol,
                            if (trailing != null) ...[
                              const SizedBox(width: AppSpace.sm),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerRight,
                                    child: trailing!,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      SizedBox(height: touch ? AppSpace.sm : 10),
                      label,
                      if (showDescription) ...[
                        const SizedBox(height: 3),
                        detail,
                      ],
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
