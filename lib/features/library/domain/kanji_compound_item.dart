import 'package:flutter/foundation.dart';

/// Compound vocabulary item associated with a Kanji (熟語).
@immutable
class KanjiCompoundItem {
  const KanjiCompoundItem({
    required this.id,
    required this.word,
    required this.reading,
    this.meaning,
  });

  final int id;
  final String word;
  final String reading;
  final String? meaning;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KanjiCompoundItem &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          word == other.word &&
          reading == other.reading &&
          meaning == other.meaning;

  @override
  int get hashCode => Object.hash(id, word, reading, meaning);
}
