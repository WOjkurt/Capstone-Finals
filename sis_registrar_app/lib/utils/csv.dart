import 'dart:convert';
import 'dart:typed_data';

/// Characters that make Excel, LibreOffice and Google Sheets read a cell as a formula
/// rather than as text. The tab and carriage return are here because a spreadsheet
/// strips leading whitespace before it decides, so "\t=cmd..." is still a formula.
const _formulaStarters = {'=', '+', '-', '@', '\t', '\r'};

/// Whether a cell would be taken for a formula by a spreadsheet opening this file.
///
/// A name or a remark typed by a person can begin with any of these characters, and
/// the office opens every export in Excel. `=1+1` is only arithmetic, but the same
/// slot takes `=cmd|'/c calc'!A1` and `=WEBSERVICE(...)`, which reach outside the
/// sheet -- so what goes in a cell must not be able to decide what the cell is.
bool _looksLikeFormula(String s) {
  if (s.isEmpty || !_formulaStarters.contains(s[0])) return false;
  // A real number keeps its sign: -3 and +1.5 are values, not formulas.
  if (num.tryParse(s) != null) return false;
  // A lone - or + is the placeholder these reports use for "nothing here". One
  // character cannot carry a payload, so leave it looking like itself.
  return s.length > 1;
}

/// Quotes a CSV cell when it contains a comma, quote or line break, and defuses a
/// cell a spreadsheet would otherwise run as a formula.
String csvCell(Object? value) {
  final raw = value?.toString() ?? '';
  // A leading apostrophe is the spreadsheet's own "treat this as text" marker. Excel
  // and Google Sheets both hide it, so the cell still reads as what the person typed.
  final s = _looksLikeFormula(raw) ? "'$raw" : raw;
  if (s.contains(RegExp(r'[",\r\n]'))) {
    return '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

/// Builds a CSV file. Starts with a UTF-8 byte order mark so Excel shows names like "Peña" correctly.
Uint8List buildCsv(List<String> headers, List<List<Object?>> rows) {
  final lines = [
    headers.map(csvCell).join(','),
    for (final r in rows) r.map(csvCell).join(','),
  ];
  return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode('${lines.join('\r\n')}\r\n')]);
}
