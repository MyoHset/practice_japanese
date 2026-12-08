import 'package:practice_janpanese/core/database/app_database.dart';

enum ExamCategory {
  all,
  jlpt,
  natTest,
}

class ExamSession {
  const ExamSession(this.year, this.month);
  final int year;
  final int month;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExamSession && year == other.year && month == other.month;

  @override
  int get hashCode => Object.hash(year, month);

  @override
  String toString() => '$year $monthလပိုင်း';
}

/// Immutable filter state for Past Exam List screen.
class PastExamFilter {
  const PastExamFilter({
    this.examCategory = ExamCategory.all,
    this.selectedSourceIds = const {},
    this.selectedSessions = const {},
    this.selectedMondaiTypes = const {},
    this.questionFrom,
    this.questionTo,
  });

  /// Selected exam category (All / JLPT / NAT-TEST & Mock).
  final ExamCategory examCategory;

  /// Selected specific exam source IDs (e.g. Mock 1, Mock 2). Empty = all.
  final Set<int> selectedSourceIds;

  /// Selected exam sessions. Empty = all sessions.
  final Set<ExamSession> selectedSessions;

  /// Selected mondai types. Empty = all types.
  final Set<MondaiType> selectedMondaiTypes;

  /// Start question index (1-based)
  final int? questionFrom;

  /// End question index (1-based)
  final int? questionTo;

  bool get hasAnyFilter =>
      examCategory != ExamCategory.all ||
      selectedSourceIds.isNotEmpty ||
      selectedSessions.isNotEmpty ||
      selectedMondaiTypes.isNotEmpty ||
      questionFrom != null ||
      questionTo != null;

  int get totalActiveFilters =>
      (examCategory != ExamCategory.all ? 1 : 0) +
      selectedSourceIds.length +
      selectedSessions.length +
      selectedMondaiTypes.length +
      (questionFrom != null || questionTo != null ? 1 : 0);

  PastExamFilter copyWith({
    ExamCategory? examCategory,
    Set<int>? selectedSourceIds,
    Set<ExamSession>? selectedSessions,
    Set<MondaiType>? selectedMondaiTypes,
    int? questionFrom,
    int? questionTo,
    bool clearFromTo = false,
  }) {
    return PastExamFilter(
      examCategory: examCategory ?? this.examCategory,
      selectedSourceIds: selectedSourceIds ?? this.selectedSourceIds,
      selectedSessions: selectedSessions ?? this.selectedSessions,
      selectedMondaiTypes: selectedMondaiTypes ?? this.selectedMondaiTypes,
      questionFrom: clearFromTo ? null : (questionFrom ?? this.questionFrom),
      questionTo: clearFromTo ? null : (questionTo ?? this.questionTo),
    );
  }

  PastExamFilter clear() => const PastExamFilter();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PastExamFilter &&
          examCategory == other.examCategory &&
          _setEquals(selectedSourceIds, other.selectedSourceIds) &&
          _setEquals(selectedSessions, other.selectedSessions) &&
          _setEquals(selectedMondaiTypes, other.selectedMondaiTypes) &&
          questionFrom == other.questionFrom &&
          questionTo == other.questionTo;

  @override
  int get hashCode => Object.hash(
        examCategory,
        selectedSourceIds.toString(),
        selectedSessions.toString(),
        selectedMondaiTypes.toString(),
        questionFrom,
        questionTo,
      );

  static bool _setEquals<T>(Set<T> a, Set<T> b) =>
      a.length == b.length && a.containsAll(b);
}
