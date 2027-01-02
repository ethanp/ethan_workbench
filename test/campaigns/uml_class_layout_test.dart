import 'dart:math';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/campaigns/uml_class_layout.dart';
import 'package:workbench/feedback_service/uml_diagram.dart';

void main() {
  test('whatever the diagram, no class overlaps another, no relation crosses '
      'one, and all fits the width', () {
    for (var seed = 0; seed < 400; seed++) {
      final random = Random(seed);
      final List<String> names = [
        for (var index = 0; index <= random.nextInt(8); index++) 'Class$index',
      ];
      final diagram = UmlClassDiagram(
        classes: [for (final name in names) UmlClass(name: name)],
        relations: [
          for (var index = 0; index < random.nextInt(11); index++)
            UmlRelation(
              from: names[random.nextInt(names.length)],
              to: names[random.nextInt(names.length)],
              kind: UmlRelationKind
                  .values[random.nextInt(UmlRelationKind.values.length)],
            ),
        ],
      );
      final double width = random.nextBool() ? 318 : 520;
      final double widest = min(
        190,
        UmlClassLayout.maxClassWidth(diagram, width),
      );
      final layout = UmlClassLayout(
        diagram: diagram,
        classSizes: {
          for (final name in names)
            name: Size(
              72 + random.nextDouble() * (widest - 72),
              28 + random.nextDouble() * 80,
            ),
        },
        width: width,
      );
      final Rect drawing = Offset.zero & Size(width, layout.height);
      final List<Rect> boxes = layout.classRects.values.toList();
      expect(boxes, hasLength(names.length));
      for (final (int index, Rect box) in boxes.indexed) {
        expect(drawing.expandToInclude(box), drawing, reason: 'seed $seed');
        for (final other in boxes.skip(index + 1)) {
          expect(box.overlaps(other), isFalse, reason: 'seed $seed');
        }
      }
      for (final placed in layout.relations) {
        for (var index = 1; index < placed.route.length; index++) {
          final stretch = Rect.fromPoints(
            placed.route[index - 1],
            placed.route[index],
          );
          expect(
            stretch.left >= 0 &&
                stretch.right <= width &&
                stretch.top >= 0 &&
                stretch.bottom <= layout.height,
            isTrue,
            reason: 'seed $seed',
          );
          for (final box in boxes) {
            expect(
              box.deflate(.5).overlaps(stretch.inflate(.1)),
              isFalse,
              reason: 'seed $seed: ${placed.relation.toJson()} crosses a class',
            );
          }
        }
      }
    }
  });
}
