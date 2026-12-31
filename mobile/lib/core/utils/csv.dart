/// One cell of a CSV file. Text that a spreadsheet would run as a formula gets an apostrophe in front.
String csvCell(Object? value) {
  final text = '${value ?? ''}';
  final safe = value is! num && RegExp(r'^(\s*[=+\-@]|[\t\r])').hasMatch(text) ? "'$text" : text;
  return safe.contains(RegExp('[",\r\n]')) ? '"${safe.replaceAll('"', '""')}"' : safe;
}
