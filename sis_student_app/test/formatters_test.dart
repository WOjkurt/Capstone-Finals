import 'package:flutter_test/flutter_test.dart';
import 'package:sis_student_app/utils/formatters.dart';

void main() {
  group('formatTermLabel', () {
    test('spells the semester out rather than bracketing it', () {
      // "2026-2027 (1st Sem)" read as an aside about the school year rather than as the thing
      // being chosen between, which is what the term picker is for.
      expect(formatTermLabel('2026-2027', 1), '2026-2027 · 1st Semester');
      expect(formatTermLabel('2026-2027', 2), '2026-2027 · 2nd Semester');
      expect(formatTermLabel('2026-2027', 3), '2026-2027 · Summer');
    });

    test('includes the year level the student was in, when it is known', () {
      // What the students actually asked for: "2024-2025 - 1st Year - 1st Semester".
      expect(
        formatTermLabel('2024-2025', 1, yearLevel: 1),
        '2024-2025 · 1st Year · 1st Semester',
      );
      expect(
        formatTermLabel('2025-2026', 3, yearLevel: 2),
        '2025-2026 · 2nd Year · Summer',
      );
    });

    test('leaves the year level out rather than guessing at it', () {
      // A term labelled with the wrong year is worse than one labelled with none: only the
      // first of those can be mistaken for a fact.
      expect(formatTermLabel('2024-2025', 1), '2024-2025 · 1st Semester');
      expect(
        formatTermLabel('2024-2025', 1, yearLevel: null),
        '2024-2025 · 1st Semester',
      );
    });

    test('a school year with no semester is still a label', () {
      expect(formatTermLabel('2026-2027', null), '2026-2027');
      expect(formatTermLabel('2026-2027', 9), '2026-2027');
      expect(
        formatTermLabel('2026-2027', null, yearLevel: 4),
        '2026-2027 · 4th Year',
      );
    });
  });

  group('formatYearLevel', () {
    test('reads as an ordinal', () {
      expect(formatYearLevel(1), '1st Year');
      expect(formatYearLevel(2), '2nd Year');
      expect(formatYearLevel(3), '3rd Year');
      expect(formatYearLevel(4), '4th Year');
    });

    test('an unexpected year still says something', () {
      // A fifth year exists in practice; printing nothing would lose the information.
      expect(formatYearLevel(5), 'Year 5');
    });
  });
}
