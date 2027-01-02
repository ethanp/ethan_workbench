import 'package:material_ui/material_ui.dart';

import '../feedback_service/uml_diagram.dart';
import 'uml_class_diagram_view.dart';
import 'uml_sequence_diagram_view.dart';

/// Draws [diagram] to fill the width it is given. A screen reader hears it as
/// text.
class const UmlDiagramView({super.key, required final UmlDiagram diagram})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    label: diagram.asText,
    child: switch (diagram) {
      final UmlClassDiagram classes => UmlClassDiagramView(diagram: classes),
      final UmlSequenceDiagram sequence => UmlSequenceDiagramView(
        diagram: sequence,
      ),
    },
  );
}
