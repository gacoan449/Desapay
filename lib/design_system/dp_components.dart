import 'package:flutter/material.dart';

import '../config/app_tokens.dart';

AppTokens _tokens(BuildContext context) =>
    Theme.of(context).extension<AppTokens>() ?? AppTokens.light;

/// Tombol standar dengan status loading dan dukungan ikon.
class DpButton extends StatelessWidget {
  const DpButton({
    super.key, required this.label, required this.onPressed,
    this.leading, this.trailing, this.loading = false, this.enabled = true,
    this.expand = true, this.variant = DpButtonVariant.primary,
  });
  final String label;
  final VoidCallback? onPressed;
  final Widget? leading, trailing;
  final bool loading, enabled, expand;
  final DpButtonVariant variant;

  @override
  Widget build(BuildContext context) {
    final t = _tokens(context);
    final child = Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center, children: [
        if (loading) ...[SizedBox.square(dimension: 18, child: CircularProgressIndicator(
          strokeWidth: 2, color: variant == DpButtonVariant.primary ? Colors.white : t.primary)),
          const SizedBox(width: 10)],
        if (!loading && leading != null) ...[leading!, const SizedBox(width: 8)],
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ]);
    final style = switch (variant) {
      DpButtonVariant.primary => ElevatedButton.styleFrom(
        backgroundColor: t.primary, foregroundColor: Colors.white),
      DpButtonVariant.secondary => ElevatedButton.styleFrom(
        backgroundColor: t.field, foregroundColor: t.textMain),
      DpButtonVariant.outline => OutlinedButton.styleFrom(
        foregroundColor: t.primary, side: BorderSide(color: t.border)),
      DpButtonVariant.text => TextButton.styleFrom(foregroundColor: t.primary),
    };
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.radiusMedium));
    final button = switch (variant) {
      DpButtonVariant.primary => ElevatedButton(
        onPressed: enabled && !loading ? onPressed : null, style: style.copyWith(shape: WidgetStatePropertyAll(shape)),
        child: child),
      DpButtonVariant.secondary => ElevatedButton(
        onPressed: enabled && !loading ? onPressed : null, style: style.copyWith(shape: WidgetStatePropertyAll(shape), elevation: const WidgetStatePropertyAll(0)),
        child: child),
      DpButtonVariant.outline => OutlinedButton(
        onPressed: enabled && !loading ? onPressed : null, style: style.copyWith(shape: WidgetStatePropertyAll(shape)),
        child: child),
      DpButtonVariant.text => TextButton(
        onPressed: enabled && !loading ? onPressed : null, style: style.copyWith(shape: WidgetStatePropertyAll(shape)),
        child: child),
    };
    return SizedBox(width: expand ? double.infinity : null, height: 48, child: button);
  }
}

enum DpButtonVariant { primary, secondary, outline, text }

/// Kartu standar yang mengikuti surface, radius, dan bayangan tema aktif.
class DpCard extends StatelessWidget {
  const DpCard({super.key, required this.child, this.padding, this.margin,
    this.onTap, this.elevated = false});
  final Widget child;
  final EdgeInsetsGeometry? padding, margin;
  final VoidCallback? onTap;
  final bool elevated;
  @override
  Widget build(BuildContext context) {
    final t = _tokens(context);
    return Card(color: t.surface, margin: margin ?? EdgeInsets.zero,
      elevation: 0, shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(t.radiusCard),
        side: BorderSide(color: t.border.withValues(alpha: .65))),
      child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(t.radiusCard),
        child: Padding(padding: padding ?? EdgeInsets.all(t.spaceMd), child: child)));
  }
}

/// Input standar; validasi form tetap dapat dilakukan dengan Form/validator di layar pemanggil.
class DpInput extends StatelessWidget {
  const DpInput({super.key, this.controller, this.initialValue, this.label,
    this.hint, this.prefixIcon, this.suffixIcon, this.keyboardType,
    this.obscureText = false, this.enabled = true, this.onChanged,
    this.maxLines = 1, this.textInputAction});
  final TextEditingController? controller;
  final String? initialValue, label, hint;
  final Widget? prefixIcon, suffixIcon;
  final TextInputType? keyboardType;
  final bool obscureText, enabled;
  final ValueChanged<String>? onChanged;
  final int maxLines;
  final TextInputAction? textInputAction;
  @override
  Widget build(BuildContext context) => TextField(
    controller: controller, enabled: enabled, keyboardType: keyboardType,
    obscureText: obscureText, maxLines: obscureText ? 1 : maxLines,
    onChanged: onChanged, textInputAction: textInputAction,
    decoration: InputDecoration(labelText: label, hintText: hint,
      prefixIcon: prefixIcon, suffixIcon: suffixIcon));
}

/// Chip pilihan sederhana.
class DpChip extends StatelessWidget {
  const DpChip({super.key, required this.label, this.selected = false, this.onSelected});
  final String label;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  @override
  Widget build(BuildContext context) {
    final t = _tokens(context);
    return FilterChip(label: Text(label), selected: selected, onSelected: onSelected,
      selectedColor: t.primary.withValues(alpha: .12),
      checkmarkColor: t.primary, side: BorderSide(color: selected ? t.primary : t.border));
  }
}

/// Badge kecil untuk jumlah, label, atau penanda fitur.
class DpBadge extends StatelessWidget {
  const DpBadge({super.key, required this.label, this.color, this.textColor});
  final String label;
  final Color? color, textColor;
  @override
  Widget build(BuildContext context) {
    final t = _tokens(context);
    return Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: color ?? t.primary.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(999)),
      child: Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: textColor ?? t.primary, fontWeight: FontWeight.w700)));
  }
}

/// Helper bottom sheet dengan bentuk dan safe area yang konsisten.
class DpBottomSheet {
  const DpBottomSheet._();
  static Future<T?> show<T>({required BuildContext context, required Widget child,
    bool isScrollControlled = false, bool useSafeArea = true}) {
    final t = _tokens(context);
    return showModalBottomSheet<T>(context: context, isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea, backgroundColor: t.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(
        top: Radius.circular(t.radiusCard))),
      builder: (_) => child);
  }
}

/// Tampilan kosong dengan ikon, deskripsi, dan aksi opsional.
class DpEmptyState extends StatelessWidget {
  const DpEmptyState({super.key, required this.title, this.description,
    this.icon = Icons.inbox_outlined, this.action});
  final String title, iconDescription = '';
  final String? description;
  final IconData icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final t = _tokens(context);
    return Center(child: Padding(padding: EdgeInsets.all(t.spaceXl),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 52, color: t.textSub),
        SizedBox(height: t.spaceMd),
        Text(title, textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium),
        if (description != null) ...[SizedBox(height: t.spaceXs),
          Text(description!, textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: t.textSub))],
        if (action != null) ...[SizedBox(height: t.spaceLg), action!],
      ])));
  }
}

/// Placeholder loading ringan tanpa dependency tambahan.
class DpSkeleton extends StatelessWidget {
  const DpSkeleton({super.key, this.width = double.infinity, this.height = 16,
    this.radius = 8});
  final double width, height, radius;
  @override
  Widget build(BuildContext context) {
    final t = _tokens(context);
    return Container(width: width, height: height,
      decoration: BoxDecoration(color: t.border.withValues(alpha: .65),
        borderRadius: BorderRadius.circular(radius)));
  }
}

/// Status transaksi yang dibatasi ke pending, sukses, atau gagal.
class DpStatusPill extends StatelessWidget {
  const DpStatusPill({super.key, required this.status});
  final String status;
  @override
  Widget build(BuildContext context) {
    final t = _tokens(context);
    final normalized = status.trim().toLowerCase();
    final isSuccess = const {'sukses','success','berhasil','completed'}.contains(normalized);
    final isFailure = const {'gagal','failed','failure','error','dibatalkan'}.contains(normalized);
    final color = isSuccess ? t.success : isFailure ? t.danger : t.warning;
    final label = isSuccess ? 'Sukses' : isFailure ? 'Gagal' : 'Pending';
    return DpBadge(label: label, color: color.withValues(alpha: .12), textColor: color);
  }
}

/// AppBar standar yang tetap mendukung seluruh properti AppBar Flutter.
class DpAppBar extends StatelessWidget implements PreferredSizeWidget {
  const DpAppBar({super.key, required this.title, this.actions, this.leading,
    this.backgroundColor, this.centerTitle = true, this.bottom});
  final String title;
  final List<Widget>? actions;
  final Widget? leading;
  final Color? backgroundColor;
  final bool centerTitle;
  final PreferredSizeWidget? bottom;
  @override
  Size get preferredSize => Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));
  @override
  Widget build(BuildContext context) => AppBar(title: Text(title), actions: actions,
    leading: leading, centerTitle: centerTitle, backgroundColor: backgroundColor,
    bottom: bottom);
}
