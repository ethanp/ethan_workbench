import 'package:material_ui/material_ui.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/homescreen_layout.dart';
import 'package:workbench/projects/project_list_entry.dart';
import 'package:workbench/projects/workbench_row_columns.dart';
import 'package:workbench/projects/workbench_row_cell.dart';
import 'package:workbench/projects/workbench_row_layout.dart';

/// Renders isolated rows and headers under the same sizing policy as the screen.
class const WorkbenchTestList({
  required final List<ProjectListEntry> entries,
  required final List<Widget> children,
  final bool showSource = true,
}) extends StatelessWidget {
  static const platforms = [DeployPlatform.ios, DeployPlatform.macos];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final layout = HomescreenLayout.of(
        screenWidth: constraints.maxWidth,
        columns: WorkbenchRowColumns(
          platforms: platforms,
          canRunLocally: true,
          showSource: showSource,
          entries: entries,
          minimumTargetSize: WorkbenchRowCell.minimumTargetOf(context),
        ),
        compact: true,
        textScaler: MediaQuery.textScalerOf(context),
        sidePanelWidths: const BoxConstraints.tightFor(width: 0),
        detailOpen: false,
      );
      return WorkbenchRowLayoutScope(
        layout: layout.rows,
        child: SizedBox(
          width: layout.listWidth,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal:
                  WorkbenchRowLayout.listPadH(compact: true) +
                  WorkbenchRowLayout.panelBorderWidth,
            ),
            child: Column(children: children),
          ),
        ),
      );
    },
  );
}
