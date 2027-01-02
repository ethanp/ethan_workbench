import 'dart:async';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_trigger.dart';
import '../factory/factory_report.dart';
import '../factory/factory_vitals_strip.dart';
import 'dashboard_report.dart';
import 'dashboard_style.dart';
import 'test_temp_files_cards.dart';

const _log = ELogger('MacVitals');

/// The Mac's tiles and what test runs hold on its disk, read when shown and every half minute while on screen.
class const MacVitals({
  super.key,
  required final DeployTrigger trigger,
  required final List<DashboardSession> sessions,
}) extends StatefulWidget {
  @override
  State<MacVitals> createState() => _MacVitalsState();
}

class _MacVitalsState() extends State<MacVitals> {
  FactoryReport? _report;
  bool _isUnread = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) {
      if (TickerMode.valuesOf(context).enabled) unawaited(_load());
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    FactoryReport? report;
    try {
      report = await widget.trigger.fetchFactoryReport();
    } on Exception catch (error, stackTrace) {
      _log.warn('Could not read the Mac', error, stackTrace);
    }
    if (!mounted) return;
    setState(() {
      _isUnread = report == null;
      _report = report ?? _report;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_report case final report?) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: ELayout.spaceSm,
        children: [
          FactoryVitalsStrip(report: report),
          if (report.testTempFiles case final files?)
            TestTempFilesCards(files: files, sessions: widget.sessions),
        ],
      );
    }
    return Text(
      _isUnread ? 'The Mac cannot be read now.' : 'Reading the Mac',
      style: DashboardText.note,
    );
  }
}
