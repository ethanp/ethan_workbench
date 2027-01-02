import 'dart:async';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback_service/campaign.dart';
import '../feedback_service/win_design.dart';
import 'campaign_button.dart';
import 'campaign_requests.dart';
import 'campaign_style.dart';
import 'code_snippet_panel.dart';
import 'uml_diagram_view.dart';

const _log = ELogger('WinDesignScreen');

/// What the user decided on a design doc, with their words.
sealed class const WinDecision(final String words);

class const FileWin(super.words) extends WinDecision;

class const TakeWinOff(super.words) extends WinDecision;

/// The design doc of one win: what it is good for, how the code is and would
/// be, and what it costs. Pops with a [WinDecision] when the user makes one.
class const WinDesignScreen({
  super.key,
  required final FeedbackService service,
  required final String campaignId,
  required final String repo,

  /// As listed, without its design.
  required final Win win,

  /// Opens the feedback it was filed as.
  required final ValueChanged<String> onFeedbackSelected,
}) extends StatefulWidget {
  @override
  State<WinDesignScreen> createState() => _WinDesignScreenState();
}

class _WinDesignScreenState() extends State<WinDesignScreen> {
  /// Wider than this, how it is and how it would be stand side by side.
  static const _sideBySideFrom = 860.0;

  final TextEditingController _words = TextEditingController();
  WinDesign? _design;
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final Win win = await widget.service.fetchWin(
        widget.campaignId,
        widget.win.id,
      );
      if (!mounted) return;
      setState(() {
        _design = win.design;
        _loadError = null;
      });
    } catch (error, stackTrace) {
      _log.warn('Could not read the design doc', error, stackTrace);
      if (mounted) setState(() => _loadError = error);
    }
  }

  Future<void> _takeOff() async {
    final bool isConfirmed = await context.confirm(
      title: 'Not worth it?',
      message:
          'Takes "${widget.win.title}" off the list for good'
          '${_words.text.trim().isEmpty ? '' : ', with your words as the reason'}.',
      actionLabel: 'Take off',
      isDestructive: true,
    );
    if (!isConfirmed || !mounted) return;
    Navigator.pop(context, TakeWinOff(_words.text.trim()));
  }

  @override
  Widget build(BuildContext context) => EScaffoldShell(
    contentMaxWidth: 1120,
    appBar: EAppHeader(eyebrow: 'Design doc', title: widget.repo),
    body: Column(
      children: [
        Expanded(child: _body()),
        _decisionBar(),
      ],
    ),
  );

  Widget _body() {
    final WinDesign? design = _design;
    if (design == null) {
      if (_loadError == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return Center(
        child: CampaignButton.soft(
          label: 'Could not read the design doc. Try again',
          onPressed: () => unawaited(_load()),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => EPageScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.win.title, style: EText.serifTitle(20)),
            const SizedBox(height: 2),
            Text(widget.win.why, style: CampaignText.note),
            _section('Benefit', design.benefit),
            _section('Intention', design.intention),
            _section('Domain', design.domain),
            const SizedBox(height: 16),
            if (constraints.maxWidth >= _sideBySideFrom)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 16,
                children: [
                  Expanded(child: _side('Today', design.today)),
                  Expanded(child: _side('Proposed', design.proposed)),
                ],
              )
            else ...[
              _side('Today', design.today),
              const SizedBox(height: 14),
              _side('Proposed', design.proposed),
            ],
            _section('Cost', design.cost),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _section(String title, String text) => EReadableMeasure(
    child: Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 3,
        children: [
          Text(title, style: CampaignText.sectionTitle),
          Text(text, style: CampaignText.reading),
        ],
      ),
    ),
  );

  Widget _side(String title, DesignSide side) => ECard(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: CampaignText.sectionTitle),
        const SizedBox(height: 3),
        Text(side.summary, style: CampaignText.reading),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: const BoxDecoration(
            color: EColors.surfaceInset,
            borderRadius: ELayout.borderRadiusSm,
          ),
          child: UmlDiagramView(diagram: side.diagram),
        ),
        for (final snippet in side.snippets)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: CodeSnippetPanel(snippet: snippet),
          ),
      ],
    ),
  );

  Widget _decisionBar() {
    final Win win = widget.win;
    return Container(
      decoration: const BoxDecoration(
        color: EColors.backgroundLift,
        border: Border(top: BorderSide(color: EColors.borderStrong)),
      ),
      padding: EdgeInsets.fromLTRB(
        16,
        9,
        16,
        10 + MediaQuery.paddingOf(context).bottom,
      ),
      child: win.filedItemId == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                TextField(
                  controller: _words,
                  minLines: 1,
                  maxLines: 4,
                  style: CampaignText.reading,
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'Add words, if you like',
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  spacing: 8,
                  children: [
                    CampaignButton.soft(
                      label: 'Not worth it',
                      onPressed: () => unawaited(_takeOff()),
                    ),
                    CampaignButton.main(
                      label: 'File it',
                      onPressed: () =>
                          Navigator.pop(context, FileWin(_words.text.trim())),
                    ),
                  ],
                ),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: Text(
                    win.filedState!.said,
                    style: CampaignText.name.copyWith(
                      color: win.filedState!.color,
                    ),
                  ),
                ),
                CampaignButton.soft(
                  label: 'Open the feedback',
                  onPressed: () => widget.onFeedbackSelected(win.filedItemId!),
                ),
              ],
            ),
    );
  }
}
