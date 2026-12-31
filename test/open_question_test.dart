import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/feedback/open_question.dart';

void main() {
  test('the last sentence is asked, and what leads to it is background', () {
    for (final (question, background, asked) in const [
      ('Where should it go?', '', 'Where should it go?'),
      (
        'Step 1 is done. About 3,600 lines remain.\n\nHow is the rest handled?',
        'Step 1 is done. About 3,600 lines remain.',
        'How is the rest handled?',
      ),
      (
        'The build passed. Use a serif, e.g. Fraunces, in open_question.dart?',
        'The build passed.',
        'Use a serif, e.g. Fraunces, in open_question.dart?',
      ),
    ]) {
      final prompt = QuestionPrompt(question: question);
      expect(prompt.background, background, reason: question);
      expect(prompt.askedSentence, asked, reason: question);
    }
  });

  test('a recommendation is a mark, not part of the name', () {
    const option = QuestionOption(label: 'Ship now (Recommended)');
    expect(option.isRecommended, isTrue);
    expect(option.name, 'Ship now');
    // What is answered stays what the session offered.
    expect(option.label, 'Ship now (Recommended)');
  });
}
