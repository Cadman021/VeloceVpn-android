import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'ms_icon.dart';

/// Veloce Carbon motion tokens.
class AppMotion {
  static const state = Duration(milliseconds: 120);
  static const enter = Duration(milliseconds: 220);
  static const exit = Duration(milliseconds: 150);
  static const enterCurve = Cubic(0.2, 0, 0, 1);
  static const stateCurve = Curves.easeOut;
}

/// Surface card: 16px radius, tonal fill, 1px hairline border.
class VCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Color? borderColor;
  final VoidCallback? onTap;
  final double radius;
  final bool clip;

  const VCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.borderColor,
    this.onTap,
    this.radius = AppRadii.lg,
    this.clip = true,
  });

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    final fill = color ?? c.card;
    final border = borderColor ?? c.border;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: border),
    );
    final content = Padding(padding: padding, child: child);
    if (onTap == null) {
      return DecoratedBox(
        decoration: ShapeDecoration(color: fill, shape: shape),
        child: content,
      );
    }
    return Material(
      color: fill,
      shape: shape,
      clipBehavior: clip ? Clip.antiAlias : Clip.none,
      child: InkWell(
        onTap: onTap,
        splashColor: c.primary.withValues(alpha: 0.10),
        highlightColor: c.primary.withValues(alpha: 0.05),
        child: content,
      ),
    );
  }
}

/// A grouped settings card with hairline dividers between rows.
class VGroup extends StatelessWidget {
  final List<Widget> children;
  final Color? color;

  const VGroup({super.key, required this.children, this.color});

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(Container(height: 1, color: c.border, margin: const EdgeInsets.symmetric(horizontal: 0)));
      }
      rows.add(children[i]);
    }
    return VCard(
      color: color ?? c.card,
      padding: EdgeInsets.zero,
      clip: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
    );
  }
}

/// Square hairline icon button (36×36, 12px radius).
class VIconButton extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final String? tooltip;
  final VoidCallback? onPressed;
  final double size;

  const VIconButton({
    super.key,
    required this.icon,
    this.color,
    this.tooltip,
    this.onPressed,
    this.size = 36,
  });

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    final fg = onPressed == null ? c.textMuted : (color ?? c.text);
    final btn = SizedBox(
      width: size,
      height: size,
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.md),
          side: BorderSide(color: c.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Center(child: MsIcon(icon, size: size * 0.5, color: fg)),
        ),
      ),
    );
    if (tooltip == null) return btn;
    return Tooltip(message: tooltip!, child: btn);
  }
}

/// Wide pill primary button (full-width or inline).
class VPrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool expand;
  final bool pill;
  final bool loading;

  const VPrimaryButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.expand = true,
    this.pill = true,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    final enabled = onPressed != null && !loading;
    final fg = enabled ? c.onAccent : c.onAccent.withValues(alpha: 0.5);
    final bg = enabled ? c.primaryContainer : c.primaryContainer.withValues(alpha: 0.4);
    final radius = pill ? AppRadii.full : AppRadii.md;
    final child = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2, color: fg),
          )
        else if (icon != null)
          MsIcon(icon!, size: 18, color: fg),
        if (loading || icon != null) const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.labelLg(fg),
          ),
        ),
      ],
    );
    return SizedBox(
      width: expand ? double.infinity : null,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onPressed : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Outlined secondary button (full-width or inline) in the Carbon style.
class VOutlineButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color? foreground;
  final bool expand;
  final bool pill;
  final bool loading;

  const VOutlineButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.foreground,
    this.expand = true,
    this.pill = true,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    final enabled = onPressed != null && !loading;
    final fg = enabled ? (foreground ?? c.text) : c.textMuted;
    final radius = pill ? AppRadii.full : AppRadii.md;
    return SizedBox(
      width: expand ? double.infinity : null,
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: c.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onPressed : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (loading)
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: fg),
                  )
                else if (icon != null)
                  MsIcon(icon!, size: 18, color: fg),
                if (loading || icon != null) const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.labelLg(fg),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Small pill/rounded tag (protocol badge, active badge…).
class VBadge extends StatelessWidget {
  final String label;
  final Color? color;
  final Color? background;
  final bool pill;
  final TextStyle? textStyle;

  const VBadge(
    this.label, {
    super.key,
    this.color,
    this.background,
    this.pill = false,
    this.textStyle,
  });

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    final fg = color ?? c.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background ?? c.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(pill ? AppRadii.full : AppRadii.sm),
        border: Border.all(color: c.border),
      ),
      child: Text(label, style: textStyle ?? AppText.monoSm(fg).copyWith(fontSize: 10.5)),
    );
  }
}

/// Carbon toggle: 44×24 pill track, 20px thumb, flat colors (no elevation).
class VToggle extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  const VToggle({super.key, required this.value, this.onChanged, this.semanticLabel});

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    final enabled = onChanged != null;
    final trackOn = c.primaryContainer;
    final trackOff = c.surfaceContainerHighest;
    final thumbOn = c.onAccent;
    final thumbOff = c.textSecondary;
    return Semantics(
      toggled: value,
      button: true,
      label: semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => onChanged!(!value) : null,
        child: Opacity(
          opacity: enabled ? 1 : 0.5,
          child: AnimatedContainer(
            duration: AppMotion.state,
            curve: AppMotion.stateCurve,
            width: 44,
            height: 24,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: value ? trackOn : trackOff,
              borderRadius: BorderRadius.circular(AppRadii.full),
              border: Border.all(color: value ? trackOn : c.border),
            ),
            child: AnimatedAlign(
              duration: AppMotion.state,
              curve: AppMotion.stateCurve,
              alignment: value
                  ? (Directionality.of(context) == TextDirection.rtl
                      ? Alignment.centerLeft
                      : Alignment.centerRight)
                  : (Directionality.of(context) == TextDirection.rtl
                      ? Alignment.centerRight
                      : Alignment.centerLeft),
              child: AnimatedContainer(
                duration: AppMotion.state,
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: value ? thumbOn : thumbOff,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 36×36 tonal icon tile used inside cards.
class VIconTile extends StatelessWidget {
  final IconData icon;
  final Color? foreground;
  final Color? background;
  final double size;

  const VIconTile({
    super.key,
    required this.icon,
    this.foreground,
    this.background,
    this.size = 36,
  });

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: background ?? c.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadii.md),
      ),
      child: Center(child: MsIcon(icon, size: size * 0.5, color: foreground ?? c.textSecondary)),
    );
  }
}

/// Text field matching the Carbon input-field-with-icon component.
class VSearchField extends StatelessWidget {
  final String hint;
  final ValueChanged<String>? onChanged;
  final TextEditingController? controller;
  final bool autofocus;

  const VSearchField({
    super.key,
    required this.hint,
    this.onChanged,
    this.controller,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    return TextField(
      controller: controller,
      autofocus: autofocus,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      style: AppText.bodyMd(c.text),
      cursorColor: c.primary,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: AppText.bodyMd(c.textSecondary),
        prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 44),
        prefixIcon: Padding(
          padding: const EdgeInsetsDirectional.only(start: 12),
          child: MsIcon(Ms.search, size: 18, color: c.textSecondary),
        ),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        filled: true,
        fillColor: c.card,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.md),
          borderSide: BorderSide(color: c.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.md),
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.md),
          borderSide: BorderSide(color: c.primary),
        ),
      ),
    );
  }
}

/// Standard box text input.
class VInput extends StatelessWidget {
  final TextEditingController? controller;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final int? minLines;
  final int? maxLines;
  final bool autofocus;
  final TextInputAction? textInputAction;
  final bool autocorrect;
  final Widget? suffix;

  const VInput({
    super.key,
    this.controller,
    this.hint,
    this.onChanged,
    this.onSubmitted,
    this.minLines,
    this.maxLines = 1,
    this.autofocus = false,
    this.textInputAction,
    this.autocorrect = true,
    this.suffix,
  });

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    return TextField(
      controller: controller,
      autofocus: autofocus,
      autocorrect: autocorrect,
      minLines: minLines,
      maxLines: maxLines,
      textInputAction: textInputAction,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      style: AppText.bodyMd(c.text),
      cursorColor: c.primary,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: AppText.bodyMd(c.textSecondary),
        suffixIcon: suffix,
        filled: true,
        fillColor: c.card,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.md),
          borderSide: BorderSide(color: c.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.md),
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.md),
          borderSide: BorderSide(color: c.primary),
        ),
      ),
    );
  }
}

/// Segmented horizontal tabs (rounded-full container, active pill).
class VSegmentedTabs<T> extends StatelessWidget {
  final List<T> values;
  final List<String> labels;
  final T selected;
  final ValueChanged<T> onChanged;

  const VSegmentedTabs({
    super.key,
    required this.values,
    required this.labels,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(AppRadii.full),
        border: Border.all(color: c.border),
      ),
      child: Row(
        children: [
          for (var i = 0; i < values.length; i++)
            Expanded(
              child: Semantics(
                selected: values[i] == selected,
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(values[i]),
                  child: AnimatedContainer(
                    duration: AppMotion.state,
                    curve: AppMotion.stateCurve,
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                    decoration: BoxDecoration(
                      color: values[i] == selected
                          ? c.surfaceContainerHighest
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(AppRadii.full),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      labels[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.labelLg(
                        values[i] == selected ? c.text : c.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Sub-page header: 36×36 back/close button, optional leading icon, title and
/// trailing actions. Matches the sub-page header in the design files.
class VPageHeader extends StatelessWidget {
  final String title;
  final IconData? leadingIcon;
  final IconData? closeIcon;
  final VoidCallback? onBack;
  final List<Widget> actions;

  const VPageHeader({
    super.key,
    required this.title,
    this.leadingIcon,
    this.closeIcon,
    this.onBack,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    final back = closeIcon ?? Ms.arrowBack;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          VIconButton(
            icon: back,
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: onBack ?? () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Row(
              children: [
                if (leadingIcon != null) ...[
                  MsIcon(leadingIcon!, size: 18, color: c.primary),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.headlineMd(c.text),
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            actions[i],
          ],
        ],
      ),
    );
  }
}

/// Section group label (`label-sm`, muted, 4px inset).
class VSectionLabel extends StatelessWidget {
  final String label;

  const VSectionLabel(this.label, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(label, style: AppText.labelSm(c.textSecondary)),
    );
  }
}

/// Dashed-outline empty-state panel.
class VEmptyPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double? radius;

  const VEmptyPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(24),
    this.radius = AppRadii.lg,
  });

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    return CustomPaint(
      painter: _DashedBorderPainter(
        color: c.border,
        radius: radius ?? AppRadii.lg,
      ),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: c.cardInset,
          borderRadius: BorderRadius.circular(radius ?? AppRadii.lg),
          border: Border.all(color: c.cardInset),
        ),
        child: child,
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double radius;

  _DashedBorderPainter({
    required this.color,
    required this.radius,
  });

  static const double dash = 6;
  static const double gap = 4;
  static const double stroke = 1;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = stroke
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(r);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + dash).clamp(0.0, metric.length).toDouble();
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

/// Small inline error/notice strip used for VPN and update notices.
class VNoticeStrip extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String message;
  final Widget? action;
  final VoidCallback? onDismiss;
  final String? dismissTooltip;

  const VNoticeStrip({
    super.key,
    required this.icon,
    required this.color,
    required this.message,
    this.action,
    this.onDismiss,
    this.dismissTooltip,
  });

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: color.withValues(alpha: 0.55)),
      ),
      child: Row(
        children: [
          MsIcon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: AppText.bodySm(c.textSecondary)),
          ),
          if (action != null) ...[const SizedBox(width: 8), action!],
          if (onDismiss != null)
            Tooltip(
              message: dismissTooltip ?? '',
              child: InkWell(
                onTap: onDismiss,
                borderRadius: BorderRadius.circular(AppRadii.sm),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: MsIcon(Ms.close, size: 16, color: c.textMuted),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
