/// Pure-Dart ALL-CAPS video caption detector and sentence-case normalizer.
///
/// Preserves common acronyms (`CNN`, `FBI`, `USA`, ...) and pronoun `I`, and
/// keeps inline WebVTT tags (such as `<X-word-ms ...>` and their byte/character
/// ranges) aligned 1:1 with the normalized display text.
class CaptionNormalizer {
  CaptionNormalizer._();

  static final RegExp _vttTagPattern = RegExp(r'<[^>]+>');
  static final RegExp _upperLetterPattern = RegExp(r'[A-Z]');
  static final RegExp _lowerLetterPattern = RegExp(r'[a-z]');
  static final RegExp _alphaWordPattern = RegExp(r"[A-Za-z]+(?:'[A-Za-z]+)?");
  static final RegExp _vttTagSplitPattern = RegExp(r'(<[^>]+>)');

  static const Set<String> preservedAcronyms = {
    'CNN', 'BBC', 'NBC', 'CBS', 'ABC', 'FOX', 'MSNBC', 'CNBC', 'HBO', 'ESPN',
    'NPR', 'PBS', 'FBI', 'CIA', 'NSA', 'DOJ', 'DHS', 'FDA', 'EPA', 'FCC',
    'SEC', 'IRS', 'GDP', 'CEO', 'CFO', 'CTO', 'COO', 'VIP', 'NYC', 'USA',
    'UK', 'EU', 'UN', 'NATO', 'WHO', 'IMF', 'NASA', 'SWAT', 'NYPD', 'LAPD',
    'AI', 'API', 'SDK', 'CLI', 'UI', 'UX', 'URL', 'HTTP', 'HTTPS', 'HTML',
    'CSS', 'JSON', 'SQL', 'CPU', 'GPU', 'RAM', 'USB', 'PDF', 'GPS', 'TV',
    'DVD', 'HD', 'RIP', 'FAQ', 'ETA', 'DIY', 'ASAP', 'FYI', 'LOL', 'OMG',
  };

  /// Returns true when [plainText] is written entirely in uppercase ASCII
  /// letters (excluding standalone short acronyms like `"OK"` or `"TV"`).
  static bool isAllCapsCaption(String plainText) {
    if (_lowerLetterPattern.hasMatch(plainText)) return false;
    final upperCount = _upperLetterPattern.allMatches(plainText).length;
    if (upperCount < 4) return false;
    final words = _alphaWordPattern.allMatches(plainText).toList();
    if (words.isEmpty) return false;
    if (words.length == 1) {
      final only = words.first.group(0)!.toUpperCase();
      if (preservedAcronyms.contains(only) || upperCount < 5) {
        return false;
      }
    }
    return true;
  }

  static String _sentenceCaseSegment(
    String segment, {
    required bool startAtSentence,
  }) {
    final chars = segment.toLowerCase().split('');
    var capNext = startAtSentence;
    var i = 0;

    while (i < chars.length) {
      final ch = segment[i];
      if (ch == '.' || ch == '!' || ch == '?' || ch == '\n' || ch == '—' || ch == '–') {
        capNext = true;
        i++;
        continue;
      }
      if (ch == '>' && i + 1 < segment.length && segment[i + 1] == '>') {
        capNext = true;
        i += 2;
        continue;
      }

      final code = ch.codeUnitAt(0);
      final isLetter = (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
      if (isLetter) {
        var end = i;
        while (end < segment.length) {
          final c = segment.codeUnitAt(end);
          if ((c >= 65 && c <= 90) || (c >= 97 && c <= 122)) {
            end++;
          } else {
            break;
          }
        }
        final wordUpper = segment.substring(i, end).toUpperCase();
        final prevChar = i > 0 ? segment[i - 1] : '';
        final nextChar = end < segment.length ? segment[end] : '';
        final isPronounI = wordUpper == 'I' &&
            prevChar != "'" &&
            (nextChar.isEmpty ||
                nextChar == ' ' ||
                nextChar == "'" ||
                nextChar == ',' ||
                nextChar == '.' ||
                nextChar == '!' ||
                nextChar == '?' ||
                nextChar == '\n');

        if (preservedAcronyms.contains(wordUpper)) {
          for (var k = i; k < end; k++) {
            chars[k] = wordUpper[k - i];
          }
          capNext = false;
        } else if (isPronounI) {
          chars[i] = 'I';
          capNext = false;
        } else if (capNext) {
          chars[i] = segment[i].toUpperCase();
          capNext = false;
        }
        i = end;
        continue;
      }
      i++;
    }
    return chars.join();
  }

  /// Converts ALL-CAPS plain caption text into readable sentence case,
  /// preserving common acronyms and pronoun `I`. Leaves mixed-case untouched.
  static String normalizeCaptionCase(String text) {
    if (!isAllCapsCaption(text)) return text;
    return _sentenceCaseSegment(text, startAtSentence: true);
  }

  /// Converts ALL-CAPS text inside raw WebVTT cues while keeping inline tags
  /// (such as `<X-word-ms ...>` and their `character_ranges=`) intact.
  static String normalizeVttCueCase(String raw) {
    final plain = raw.replaceAll(_vttTagPattern, '');
    if (!isAllCapsCaption(plain)) return raw;

    final out = StringBuffer();
    var sentenceStart = true;
    var cursor = 0;
    for (final match in _vttTagSplitPattern.allMatches(raw)) {
      if (match.start > cursor) {
        final seg = raw.substring(cursor, match.start);
        final normalized = _sentenceCaseSegment(seg, startAtSentence: sentenceStart);
        out.write(normalized);
        final trimmed = seg.trimRight();
        if (trimmed.isNotEmpty) {
          final last = trimmed[trimmed.length - 1];
          sentenceStart = last == '.' || last == '!' || last == '?' || last == '\n';
        }
      }
      out.write(match.group(0));
      cursor = match.end;
    }
    if (cursor < raw.length) {
      out.write(
        _sentenceCaseSegment(raw.substring(cursor), startAtSentence: sentenceStart),
      );
    }
    return out.toString();
  }
}
