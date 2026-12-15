import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/app_state.dart';
import '../../theme/app_typography.dart';
import '../../theme/tokens.dart';

Future<void> showReadingAppearance(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => const _ReadingAppearanceSheet(),
  );
}

class _ReadingAppearanceSheet extends StatelessWidget {
  const _ReadingAppearanceSheet();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(Tokens.screenMargin),
        children: [
          Text(
            'Reading appearance',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: Tokens.space16),
          Wrap(
            spacing: Tokens.relatedSpacing,
            children: [
              for (final font in [
                'crimsonPro',
                'ebGaramond',
                'lora',
                'spectral',
              ])
                ChoiceChip(
                  label: Text(AppTypography.fontDisplayNames[font] ?? font),
                  selected: app.preferredFont == font,
                  onSelected: (_) => app.setPreferredFont(font),
                ),
            ],
          ),
          Text('Text size · ${app.readingSize.round()}'),
          Slider(
            value: app.readingSize,
            min: 14,
            max: 28,
            divisions: 14,
            label: app.readingSize.round().toString(),
            onChanged: (value) => app.setReadingLayout(size: value),
          ),
          const Text('Line spacing'),
          Wrap(
            spacing: Tokens.relatedSpacing,
            children: [
              for (final value in [1.4, 1.65, 1.9])
                ChoiceChip(
                  label: Text('$value'),
                  selected: app.readingLineHeight == value,
                  onSelected: (_) => app.setReadingLayout(lineHeight: value),
                ),
            ],
          ),
          const Text('Margins'),
          Wrap(
            spacing: Tokens.relatedSpacing,
            children: [
              for (final value in [16.0, 24.0, 32.0])
                ChoiceChip(
                  label: Text('${value.round()}'),
                  selected: app.readingMargin == value,
                  onSelected: (_) => app.setReadingLayout(margin: value),
                ),
            ],
          ),
          const SizedBox(height: Tokens.space16),
          TextButton(
            onPressed: () async {
              await app.setPreferredFont('crimsonPro');
              await app.setReadingLayout(
                size: 19,
                lineHeight: 1.65,
                margin: 24,
              );
            },
            child: const Text('Reset to default'),
          ),
        ],
      ),
    );
  }
}
