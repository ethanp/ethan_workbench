import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'line_age_report.dart';
import 'line_age_directory_groups.dart';
import 'line_age_month_detail_panel.dart';

/// App-bar trailing slot: empty hint or selected-month summary + file-list popover.
class const LineAgeMonthDetailHeaderAction({
  required final LineAgeReport report,
  required final LineAgeDirectoryLegend legend,
  required final LineAgeMonth? month,
  required final String? focusedFile,
  required final String? emphasizedDirectory,
  required final ValueChanged<String?> onFocusFile,
  required final ValueChanged<String?> onHoverDirectory,
  required final VoidCallback onDismissed,
}) extends StatefulWidget {
  static const width = 200.0;

  @override
  State<LineAgeMonthDetailHeaderAction> createState() =>
      _LineAgeMonthDetailHeaderActionState();
}

class _LineAgeMonthDetailHeaderActionState()
    extends State<LineAgeMonthDetailHeaderAction> {
  final EPopoverController _fileBreakdownPopover = EPopoverController();

  @override
  void initState() {
    super.initState();
    _showFileBreakdownWhenMonthSelected();
  }

  @override
  void didUpdateWidget(covariant LineAgeMonthDetailHeaderAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    _showFileBreakdownWhenMonthSelected();
  }

  void _showFileBreakdownWhenMonthSelected() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.month == null) {
        _fileBreakdownPopover.hide();
        return;
      }
      _fileBreakdownPopover.show();
    });
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(
        maxWidth: LineAgeMonthDetailHeaderAction.width,
      ),
      child: EPopover(
        controller: _fileBreakdownPopover,
        triggerPaintsActive: true,
        width: LineAgeMonthFileList.width,
        onDismissed: widget.onDismissed,
        trigger: (open, toggle) => widget.month == null
            ? _titleCaption(
                title: 'File breakdown',
                caption: 'Click a bar to show',
              )
            : _titleCaption(
                title: widget.month!.month,
                caption: _selectedMonthCaption(widget.month!),
              ),
        panel: _fileBreakdownPanel(),
      ),
    );
  }

  Widget _fileBreakdownPanel() {
    final LineAgeMonth? month = widget.month;
    if (month == null) return const SizedBox.shrink();
    return Material(
      elevation: 8,
      color: Colors.transparent,
      shadowColor: Colors.black.withValues(alpha: 0.45),
      borderRadius: ELayout.borderRadiusMd,
      child: LineAgeMonthFileList(
        report: widget.report,
        legend: widget.legend,
        month: month,
        focusedFile: widget.focusedFile,
        emphasizedDirectory: widget.emphasizedDirectory,
        onFocusFile: widget.onFocusFile,
        onHoverDirectory: widget.onHoverDirectory,
        maxHeight: (MediaQuery.sizeOf(context).height * 0.55).clamp(
          240.0,
          560.0,
        ),
      ),
    );
  }

  String _selectedMonthCaption(LineAgeMonth month) {
    final projectSize = widget.report.projectSizeByMonth.at(month.month);
    final lastTouched =
        '${month.totalLines.asCompactCount} last-touched · '
        '${month.segments.length} files';
    if (projectSize == null) return lastTouched;
    return '$lastTouched · ${projectSize.asCompactCount} project size';
  }

  Widget _titleCaption({required String title, required String caption}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.right,
          style: EText.sectionTitle,
        ),
        const SizedBox(height: 2),
        Text(
          caption,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.right,
          style: EText.caption.copyWith(color: EColors.textMuted),
        ),
      ],
    );
  }
}
