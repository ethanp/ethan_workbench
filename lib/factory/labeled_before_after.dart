import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback/feedback_before_after.dart';
import 'factory_style.dart';

/// A fix's pictures side by side under **Before** and **After**, each showing
/// its top [pictureHeight].
class const LabeledBeforeAfter({
  super.key,
  required final FeedbackBeforeAfter beforeAfter,
  required final Color afterOutline,
  required final double pictureHeight,
  required final VoidCallback onSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onSelected,
    borderRadius: BorderRadius.circular(10),
    child: Row(
      spacing: ELayout.spaceSm,
      children: [
        if (beforeAfter.before case final before?)
          _picture('Before', before, outline: EColors.border),
        if (beforeAfter.after case final after?)
          _picture('After', after, outline: afterOutline),
      ],
    ),
  );

  Widget _picture(
    String label,
    Future<Uint8List> png, {
    required Color outline,
  }) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        Text(label, style: FactoryText.note),
        Container(
          height: pictureHeight,
          width: double.infinity,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: EColors.background,
            borderRadius: BorderRadius.circular(10),
          ),
          foregroundDecoration: BoxDecoration(
            border: Border.all(color: outline),
            borderRadius: BorderRadius.circular(10),
          ),
          child: FutureBuilder(
            future: png,
            builder: (context, fetch) => switch (fetch.data) {
              null => const SizedBox(),
              final bytes => Image.memory(
                bytes,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                filterQuality: FilterQuality.medium,
              ),
            },
          ),
        ),
      ],
    ),
  );
}
