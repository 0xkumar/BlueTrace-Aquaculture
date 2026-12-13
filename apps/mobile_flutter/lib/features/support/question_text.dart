/// A short heading for existing question lists, derived from the one text box.
String questionTitleFromText(String question) {
  final words = question.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (words.length <= 160) return words;
  final prefix = words.substring(0, 160);
  final wordEnd = prefix.lastIndexOf(' ');
  return prefix.substring(0, wordEnd >= 80 ? wordEnd : 160).trimRight();
}

String questionText({required String title, required String body}) {
  final content = body.trim();
  final heading = title.trim();
  if (content.isEmpty) return heading;
  String normalized(String value) => value.replaceAll(RegExp(r'\s+'), ' ');
  if (heading.isEmpty || normalized(content).startsWith(normalized(heading))) {
    return content;
  }
  return '$heading\n\n$content';
}
