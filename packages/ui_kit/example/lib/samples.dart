import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Vertical layout for full-width samples.
class SampleStack extends StatelessWidget {
  /// Separates [children] with a uniform [gap].
  const SampleStack(this.children, {this.gap = AppSpacing.s24, super.key});

  /// Samples in reading order.
  final List<Widget> children;

  /// Vertical space between samples.
  final double gap;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: gap,
    children: children,
  );
}

/// A row of related examples that wraps on narrow screens.
class SampleRow extends StatelessWidget {
  /// Arranges [children] in reading order.
  const SampleRow(this.children, {super.key});

  /// Examples sized to their content.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpacing.s12,
    runSpacing: AppSpacing.s12,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: children,
  );
}

/// A named section with a neutral preview background.
class Sample extends StatelessWidget {
  /// Frames [child] under [title].
  const Sample(this.title, this.child, {super.key});

  /// Visible section heading.
  final String title;

  /// Live example.
  final Widget child;

  @override
  Widget build(BuildContext context) => SaSection(
    title: SaText(
      title,
      style: AppTextStyle.titleMedium.emphasized.copyWith(color: context.colors.onSurface),
    ),
    child: SizedBox(
      width: double.infinity,
      child: SaCard(child: child),
    ),
  );
}

/// Interactive specimen and its configuration.
class Playground extends StatelessWidget {
  /// Places [controls] alongside [preview] or below it on narrow screens.
  const Playground.split({required this.preview, required this.controls, super.key});

  /// Live specimen.
  final Widget preview;

  /// Controls that update the specimen.
  final List<Widget> controls;

  @override
  Widget build(BuildContext context) => Sample(
    'Playground',
    LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= AppBreakpoints.tablet;
        final panel = wide ? 264.0 : box.maxWidth;
        return Wrap(
          spacing: AppSpacing.s16,
          runSpacing: AppSpacing.s16,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: wide ? box.maxWidth - panel - AppSpacing.s16 : box.maxWidth,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 144),
                child: Center(child: preview),
              ),
            ),
            SizedBox(
              width: panel,
              child: SaCard(
                color: context.colors.surfaceContainerHigh,
                child: SampleStack(controls, gap: AppSpacing.s8),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// Required single choice for a playground setting.
class SampleChoice<T extends Object> extends StatelessWidget {
  /// Displays the active [value] from [options].
  const SampleChoice(this.label, this.options, this.value, this.onChanged, {super.key});

  /// Setting name.
  final String label;

  /// Display labels keyed by selection.
  final Map<T, String> options;

  /// Current selection.
  final T value;

  /// Reports a chosen option.
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => SaDropdown<T>(
    labelText: label,
    value: value,
    items: [
      for (final option in options.entries)
        SaDropdownItem(value: option.key, label: SaText(option.value)),
    ],
    onChanged: (next) {
      if (next != null) {
        onChanged(next);
      }
    },
  );
}

/// Compact binary setting for a playground.
class SampleToggle extends StatelessWidget {
  /// Displays the current [value] alongside [label].
  const SampleToggle(this.label, this.value, this.onChanged, {super.key});

  /// Setting name.
  final String label;

  /// Current switch position.
  final bool value;

  /// Reports the requested switch position.
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => SaSwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: SaText(label),
    value: value,
    onChanged: onChanged,
  );
}
