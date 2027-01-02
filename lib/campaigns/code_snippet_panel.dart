import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../code/code_language.dart';
import '../code/code_token.dart';
import '../feedback_service/win_design.dart';
import 'campaign_style.dart';

/// Code under its caption, colored as Workbench colors a diff. Long lines are
/// reached by scrolling sideways, so that the indentation stays true.
class const CodeSnippetPanel({super.key, required final CodeSnippet snippet})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(snippet.caption, style: CampaignText.note),
      const SizedBox(height: 3),
      DecoratedBox(
        decoration: const BoxDecoration(
          color: CodeTokenKind.surface,
          borderRadius: ELayout.borderRadiusSm,
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Text.rich(
            TextSpan(style: CampaignText.code, children: _coloredLines()),
            softWrap: false,
          ),
        ),
      ),
    ],
  );

  List<TextSpan> _coloredLines() {
    final CodeLanguage? language = CodeLanguage.ofPath(
      'snippet.${snippet.language}',
    );
    if (language == null) return [TextSpan(text: snippet.code)];
    return [
      for (final (int index, List<CodeToken> line)
          in language.tokenizeLines(snippet.code.split('\n')).indexed) ...[
        if (index > 0) const TextSpan(text: '\n'),
        for (final token in line)
          TextSpan(text: token.text, style: token.kind.style),
      ],
    ];
  }
}
