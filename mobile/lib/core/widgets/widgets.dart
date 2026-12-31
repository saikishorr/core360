import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import '../utils/formatters.dart';

/// Bordered surface card used across all modules.
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(Spacing.lg), this.onTap, this.accent});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  /// Optional module colour shown as a thin leading bar.
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: padding, child: child);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: accent == null
            ? content
            : IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Container(width: 4, color: accent),
                  Expanded(child: content),
                ]),
              ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action, this.onAction, this.icon});

  final String title;
  final String? action;
  final VoidCallback? onAction;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(Spacing.xs, Spacing.lg, Spacing.xs, Spacing.sm),
        child: Row(children: [
          if (icon != null) ...[Icon(icon, size: 18, color: context.mutedText), const SizedBox(width: Spacing.sm)],
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ]),
      );
}

/// Key metric tile (dashboard, finance, career summaries).
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.icon, this.color, this.caption, this.onTap});

  final String label;
  final String value;
  final IconData? icon;
  final Color? color;
  final String? caption;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    final text = Theme.of(context).textTheme;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(Spacing.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          if (icon != null)
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(Radii.sm)),
              child: Icon(icon, size: 16, color: c),
            ),
          if (icon != null) const SizedBox(width: Spacing.sm),
          Expanded(child: Text(label, style: text.labelMedium?.copyWith(color: context.mutedText), maxLines: 1, overflow: TextOverflow.ellipsis)),
        ]),
        const SizedBox(height: Spacing.sm),
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: text.titleLarge)),
        if (caption != null) Text(caption!, style: text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
      ]),
    );
  }
}

/// Responsive grid of [StatTile]s: 2 columns on phones, more on wider screens.
class StatGrid extends StatelessWidget {
  const StatGrid({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final columns = c.maxWidth > 900 ? 4 : c.maxWidth > 560 ? 3 : 2;
        final width = (c.maxWidth - (columns - 1) * Spacing.md) / columns;
        return Wrap(
          spacing: Spacing.md,
          runSpacing: Spacing.md,
          children: [for (final child in children) SizedBox(width: width, child: child)],
        );
      });
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.actionLabel, this.onAction});

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
        // Scrolls when the text does not fit, on small phones or with large text.
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Spacing.xxl),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.all(Spacing.lg),
              decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.08), shape: BoxShape.circle),
              child: Icon(icon, size: 36, color: Theme.of(context).colorScheme.primary),
            ),
            const SizedBox(height: Spacing.lg),
            Text(title, style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: Spacing.sm),
              Text(message!, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.mutedText), textAlign: TextAlign.center),
            ],
            if (actionLabel != null) ...[
              const SizedBox(height: Spacing.lg),
              FilledButton.icon(onPressed: onAction, icon: const Icon(Icons.add), label: Text(actionLabel!)),
            ],
          ]),
        ),
      );
}

class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.error, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(Spacing.xl),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline_rounded, size: 40, color: AppColors.danger),
            const SizedBox(height: Spacing.md),
            Text('Something went wrong', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: Spacing.xs),
            Text('$error', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
            if (onRetry != null) ...[const SizedBox(height: Spacing.md), OutlinedButton(onPressed: onRetry, child: const Text('Try again'))],
          ]),
        ),
      );
}

/// Pulsing placeholder used for skeleton loading states.
class SkeletonBox extends StatefulWidget {
  const SkeletonBox({super.key, this.height = 16, this.width = double.infinity, this.radius = Radii.sm});

  final double height;
  final double width;
  final double radius;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = context.borderColor;
    return FadeTransition(
      opacity: Tween(begin: 0.45, end: 1.0).animate(_c),
      child: Container(width: widget.width, height: widget.height, decoration: BoxDecoration(color: base, borderRadius: BorderRadius.circular(widget.radius))),
    );
  }
}

class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 6});

  final int count;

  @override
  Widget build(BuildContext context) => ListView.separated(
        padding: Spacing.page,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: count,
        separatorBuilder: (_, _) => const SizedBox(height: Spacing.md),
        itemBuilder: (_, _) => const AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SkeletonBox(width: 180),
            SizedBox(height: Spacing.sm),
            SkeletonBox(height: 12, width: 120),
          ]),
        ),
      );
}

/// Renders loading / error / data for an [AsyncValue] with consistent states.
class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({super.key, required this.value, required this.builder, this.loading});

  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  final Widget? loading;

  @override
  Widget build(BuildContext context) => value.when(
        data: builder,
        loading: () => loading ?? const SkeletonList(),
        error: (e, _) => ErrorState(error: e),
      );
}

class AmountText extends StatelessWidget {
  const AmountText(this.minor, {super.key, this.style, this.colored = false, this.signed = false, this.compact = false});

  final int minor;
  final TextStyle? style;
  final bool colored;
  final bool signed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final color = !colored || minor == 0 ? null : context.readable(minor > 0 ? AppColors.success : AppColors.danger);
    return Text(MoneyFmt.format(minor, signed: signed, compact: compact), style: (style ?? const TextStyle()).copyWith(color: color, fontFeatures: const [FontFeature.tabularFigures()]));
  }
}

class ProgressLine extends StatelessWidget {
  const ProgressLine({super.key, required this.value, this.color, this.height = 8, this.label});

  final double value;
  final Color? color;
  final double height;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final clamped = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    final c = value > 1 ? AppColors.danger : color ?? Theme.of(context).colorScheme.primary;
    return Semantics(
      label: label,
      value: '${(clamped * 100).round()}%',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: LinearProgressIndicator(value: clamped, minHeight: height, color: c, backgroundColor: c.withValues(alpha: 0.12)),
      ),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color, this.icon});

  final String text;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final base = color ?? context.mutedText;
    final tint = Color.alphaBlend(base.withValues(alpha: 0.12), Theme.of(context).colorScheme.surface);
    final c = context.readable(base, on: tint);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(Radii.sm)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 12, color: c), const SizedBox(width: 4)],
        Text(text, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: c, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

Color priorityColor(String? p) => switch (p) {
      'urgent' => AppColors.danger,
      'high' => AppColors.warning,
      'medium' => AppColors.info,
      'low' => AppColors.success,
      _ => AppColors.mutedLight,
    };

/// Confirmation for destructive actions.
Future<bool> confirmDestructive(BuildContext context, {required String title, required String message, String confirm = 'Delete'}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirm),
          ),
        ],
      ),
    ) ??
    false;

/// Disposes text controllers used by a dialog once its closing animation has finished (disposing right after
/// `showDialog` returns would still be read by the fading dialog).
void disposeAfterDialog(Iterable<ChangeNotifier> controllers) {
  final list = controllers.toList();
  Future<void>.delayed(const Duration(seconds: 1), () {
    for (final c in list) {
      c.dispose();
    }
  });
}

void showSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), backgroundColor: error ? AppColors.danger : null));
}

/// Header strip coloured by module, used at the top of module hubs.
class ModuleHeader extends StatelessWidget {
  const ModuleHeader({super.key, required this.module, required this.title, this.subtitle});

  final AppModule module;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.accentOf(module);
    return Row(children: [
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(Radii.md)),
        child: Icon(module.icon, color: c),
      ),
      const SizedBox(width: Spacing.md),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: Theme.of(context).textTheme.headlineSmall),
          if (subtitle != null) Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
        ]),
      ),
    ]);
  }
}

/// Grid of navigation tiles inside module hubs.
class HubTile extends StatelessWidget {
  const HubTile({super.key, required this.icon, required this.label, required this.onTap, this.color, this.caption});

  final IconData icon;
  final String label;
  final String? caption;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(Spacing.md),
      child: Row(children: [
        Icon(icon, color: c),
        const SizedBox(width: Spacing.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: Theme.of(context).textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (caption != null) Text(caption!, style: Theme.of(context).textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
      ]),
    );
  }
}

/// Watches a provider and shows its sync indicator in an app bar.
class RefreshableList extends ConsumerWidget {
  const RefreshableList({super.key, required this.children, this.onRefresh, this.padding = Spacing.page});

  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ListView(padding: padding, physics: const AlwaysScrollableScrollPhysics(), children: children);
    return onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}

/// Standard page padding that keeps content at a readable width on tablets and desktop windows.
EdgeInsets pagePadding(BuildContext context, {double maxWidth = 840}) {
  final side = (MediaQuery.sizeOf(context).width - maxWidth) / 2;
  return EdgeInsets.symmetric(horizontal: side > 16 ? side : 16, vertical: 12);
}
