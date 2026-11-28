import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

import '../theme/app_theme.dart';

/// Days, hours and minutes until [to]. Refreshes once a minute.
class ClassCountdown extends StatelessWidget {
  const ClassCountdown({super.key, required this.to});

  final DateTime to;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<void>(
      stream: Stream.periodic(const Duration(minutes: 1)),
      builder: (context, _) {
        final muted = Theme.of(context).brightness == Brightness.dark
            ? AppColors.darkMutedForeground
            : AppColors.mutedForeground;
        final left = to.difference(DateTime.now());
        final safe = left.isNegative ? Duration.zero : left;
        final parts = [
          ('${safe.inDays}', 'days'),
          (safe.inHours.remainder(24).toString().padLeft(2, '0'), 'hrs'),
          (safe.inMinutes.remainder(60).toString().padLeft(2, '0'), 'min'),
        ];
        return Row(
          children: [
            for (final (value, unit) in parts) ...[
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.teal.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      Text(
                        value,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        unit,
                        style: Theme.of(context).textTheme.labelSmall
                            ?.copyWith(color: muted),
                      ),
                    ],
                  ),
                ),
              ),
              if (unit != 'min') const Gap(8),
            ],
          ],
        );
      },
    );
  }
}
