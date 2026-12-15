import 'package:drift/drift.dart';
import 'package:practice_janpanese/core/database/app_database.dart';
import 'package:practice_janpanese/features/library/domain/content_kind.dart';
import 'package:practice_janpanese/features/library/domain/kanji_compound_item.dart';
import 'package:practice_janpanese/features/library/domain/study_item.dart';
import 'package:practice_janpanese/features/library/domain/unit_progress.dart';

/// Repository for browsing books, units, and items in the library.
class LibraryRepository {
  const LibraryRepository(this._db);

  final AppDatabase _db;

  /// Watches sources for the given [kind] and [level].
  Stream<List<Source>> watchSources(ContentKind kind, String level) {
    final query = _db.select(_db.sources)
      ..where(
        (tbl) =>
            tbl.type.equalsValue(kind.sourceType) &
            (tbl.jlptLevel.equals(level) | tbl.jlptLevel.isNull()),
      )
      ..orderBy([
        (tbl) =>
            OrderingTerm(expression: tbl.sortOrder, mode: OrderingMode.asc),
        (tbl) => OrderingTerm(expression: tbl.id, mode: OrderingMode.asc),
      ]);
    return query.watch();
  }

  /// Fetches a single source by [id].
  Future<Source?> getSource(int id) =>
      (_db.select(_db.sources)..where((tbl) => tbl.id.equals(id)))
          .getSingleOrNull();

  /// Fetches a single source by exact [name].
  Future<Source?> getSourceByName(String name) =>
      (_db.select(_db.sources)..where((tbl) => tbl.name.equals(name)))
          .getSingleOrNull();

  /// Fetches a single unit by [id].
  Future<Unit?> getUnit(int id) =>
      (_db.select(_db.units)..where((tbl) => tbl.id.equals(id)))
          .getSingleOrNull();

  /// Watches units for a [sourceId] with aggregated item count and mastered count.
  Stream<List<UnitProgress>> watchUnits(int sourceId, ContentKind kind) {
    TableInfo itemTable;
    switch (kind) {
      case ContentKind.kanji:
        itemTable = _db.kanjiSourceItems;
      case ContentKind.vocab:
        itemTable = _db.vocabSourceItems;
      case ContentKind.grammar:
        itemTable = _db.grammarSourceItems;
    }

    final query = '''
      SELECT 
        u.id AS unit_id,
        u.name AS unit_name,
        u.order_no AS unit_order_no,
        COUNT(DISTINCT item.${kind.itemIdColumn}) AS total_items,
        COUNT(DISTINCT CASE WHEN p.streak >= 3 THEN item.${kind.itemIdColumn} END) AS mastered_items
      FROM units u
      LEFT JOIN ${kind.itemTableName} item 
        ON item.unit_id = u.id AND item.source_id = :sourceId
      LEFT JOIN progress p 
        ON p.item_id = item.${kind.itemIdColumn} 
       AND p.item_type = :itemType
      WHERE u.source_id = :sourceId
      GROUP BY u.id, u.name, u.order_no
      ORDER BY u.order_no ASC, u.id ASC
    ''';

    return _db
        .customSelect(
          query,
          variables: [
            Variable.withInt(sourceId),
            Variable.withInt(kind.itemType.index),
          ],
          readsFrom: {
            _db.units,
            itemTable,
            _db.progress,
          },
        )
        .watch()
        .map((rows) {
          return rows.map((row) {
            return UnitProgress(
              id: row.read<int>('unit_id'),
              name: row.read<String>('unit_name'),
              orderNo: row.read<int>('unit_order_no'),
              total: row.read<int>('total_items'),
              mastered: row.read<int>('mastered_items'),
            );
          }).toList();
        });
  }

  /// Watches all items within a unit formatted as [StudyItem]s for List mode.
  Stream<List<StudyItem>> watchUnitItems(
    int unitId,
    ContentKind kind, {
    bool onlyWeak = false,
  }) {
    final weakClause = onlyWeak
        ? 'AND (p.is_bookmarked = 1 OR p.wrong_count > 0 OR (p.streak == 0 AND p.last_reviewed IS NOT NULL))'
        : '';

    switch (kind) {
      case ContentKind.vocab:
        final query = '''
          SELECT 
            v.id AS item_id,
            v.word AS item_primary,
            v.reading AS item_secondary,
            v.meaning_my AS item_meaning,
            NULL AS item_connection,
            v.example_jp AS item_example_jp,
            v.example_my AS item_example_my,
            CASE WHEN s.name LIKE 'Tango%' THEN vsi.position ELSE NULL END AS item_book_number,
            COALESCE(p.streak, 0) AS item_streak,
            COALESCE(p.wrong_count, 0) AS item_wrong_count,
            COALESCE(p.is_bookmarked, 0) AS item_is_bookmarked
          FROM vocab_source_items vsi
          JOIN vocabularies v ON v.id = vsi.vocab_id
          JOIN sources s ON s.id = vsi.source_id
          LEFT JOIN progress p ON p.item_id = v.id AND p.item_type = 1
          WHERE vsi.unit_id = :unitId $weakClause
          ORDER BY ${onlyWeak ? 'COALESCE(p.is_bookmarked, 0) DESC, COALESCE(p.wrong_count, 0) DESC, COALESCE(p.streak, 0) ASC, ' : ''}vsi.position ASC, v.id ASC
        ''';
        return _db
            .customSelect(
              query,
              variables: [Variable.withInt(unitId)],
              readsFrom: {
                _db.vocabSourceItems,
                _db.vocabularies,
                _db.sources,
                _db.progress,
              },
            )
            .watch()
            .map((rows) => rows.map(_mapStudyItem).toList());

      case ContentKind.kanji:
        final query = '''
          SELECT 
            k.id AS item_id,
            k.character AS item_primary,
            (SELECT GROUP_CONCAT(reading, '、') FROM kanji_readings WHERE kanji_id = k.id AND type = 0) AS on_readings,
            (SELECT GROUP_CONCAT(reading, '、') FROM kanji_readings WHERE kanji_id = k.id AND type = 1) AS kun_readings,
            k.meaning_my AS item_meaning,
            NULL AS item_connection,
            k.mnemonic AS item_mnemonic,
            COALESCE(p.streak, 0) AS item_streak,
            COALESCE(p.wrong_count, 0) AS item_wrong_count,
            COALESCE(p.is_bookmarked, 0) AS item_is_bookmarked
          FROM kanji_source_items ksi
          JOIN kanjis k ON k.id = ksi.kanji_id
          LEFT JOIN progress p ON p.item_id = k.id AND p.item_type = 0
          WHERE ksi.unit_id = :unitId $weakClause
          ORDER BY ${onlyWeak ? 'COALESCE(p.is_bookmarked, 0) DESC, COALESCE(p.wrong_count, 0) DESC, COALESCE(p.streak, 0) ASC, ' : ''}ksi.position ASC, k.id ASC
        ''';
        return _db
            .customSelect(
              query,
              variables: [Variable.withInt(unitId)],
              readsFrom: {
                _db.kanjiSourceItems,
                _db.kanjis,
                _db.kanjiReadings,
                _db.progress,
              },
            )
            .watch()
            .map((rows) => rows.map(_mapStudyItem).toList());

      case ContentKind.grammar:
        final query = '''
          SELECT 
            g.id AS item_id,
            g.pattern AS item_primary,
            g.connection AS item_secondary,
            g.meaning_my AS item_meaning,
            g.connection AS item_connection,
            g.note AS item_mnemonic,
            g.example_jp AS item_example_jp,
            g.example_my AS item_example_my,
            COALESCE(p.streak, 0) AS item_streak,
            COALESCE(p.wrong_count, 0) AS item_wrong_count,
            COALESCE(p.is_bookmarked, 0) AS item_is_bookmarked
          FROM grammar_source_items gsi
          JOIN grammar_points g ON g.id = gsi.grammar_id
          LEFT JOIN progress p ON p.item_id = g.id AND p.item_type = 2
          WHERE gsi.unit_id = :unitId $weakClause
          ORDER BY ${onlyWeak ? 'COALESCE(p.is_bookmarked, 0) DESC, COALESCE(p.wrong_count, 0) DESC, COALESCE(p.streak, 0) ASC, ' : ''}gsi.position ASC, g.id ASC
        ''';
        return _db
            .customSelect(
              query,
              variables: [Variable.withInt(unitId)],
              readsFrom: {
                _db.grammarSourceItems,
                _db.grammarPoints,
                _db.progress,
              },
            )
            .watch()
            .map((rows) => rows.map(_mapStudyItem).toList());
    }
  }

  /// Watches all items across multiple chapters (or all chapters if [chapterNumbers] is empty) for a source.
  Stream<List<StudyItem>> watchMultiChapterItems(
    int sourceId,
    List<int> chapterNumbers,
    ContentKind kind, {
    bool onlyWeak = false,
  }) {
    final String chapterClause;
    if (chapterNumbers.isEmpty) {
      chapterClause = '';
    } else {
      final conditions = chapterNumbers
          .map((c) => "(u.name LIKE 'Ch.$c %' OR u.name LIKE 'Ch.$c:%')")
          .join(' OR ');
      chapterClause = 'AND ($conditions)';
    }

    final weakClause = onlyWeak
        ? 'AND (p.is_bookmarked = 1 OR p.wrong_count > 0 OR (p.streak == 0 AND p.last_reviewed IS NOT NULL))'
        : '';

    switch (kind) {
      case ContentKind.vocab:
        final query = '''
          SELECT 
            v.id AS item_id,
            v.word AS item_primary,
            v.reading AS item_secondary,
            v.meaning_my AS item_meaning,
            NULL AS item_connection,
            v.example_jp AS item_example_jp,
            v.example_my AS item_example_my,
            CASE WHEN s.name LIKE 'Tango%' THEN vsi.position ELSE NULL END AS item_book_number,
            COALESCE(p.streak, 0) AS item_streak,
            COALESCE(p.wrong_count, 0) AS item_wrong_count,
            COALESCE(p.is_bookmarked, 0) AS item_is_bookmarked
          FROM vocab_source_items vsi
          JOIN vocabularies v ON v.id = vsi.vocab_id
          JOIN units u ON u.id = vsi.unit_id
          JOIN sources s ON s.id = u.source_id
          LEFT JOIN progress p ON p.item_id = v.id AND p.item_type = 1
          WHERE u.source_id = :sourceId $chapterClause $weakClause
          ORDER BY ${onlyWeak ? 'COALESCE(p.is_bookmarked, 0) DESC, COALESCE(p.wrong_count, 0) DESC, COALESCE(p.streak, 0) ASC, ' : ''}u.order_no ASC, vsi.position ASC, v.id ASC
        ''';
        return _db
            .customSelect(
              query,
              variables: [
                Variable.withInt(sourceId),
              ],
              readsFrom: {
                _db.vocabSourceItems,
                _db.vocabularies,
                _db.units,
                _db.sources,
                _db.progress,
              },
            )
            .watch()
            .map((rows) => rows.map(_mapStudyItem).toList());

      case ContentKind.kanji:
        final query = '''
          SELECT 
            k.id AS item_id,
            k.character AS item_primary,
            (SELECT GROUP_CONCAT(reading, '、') FROM kanji_readings WHERE kanji_id = k.id AND type = 0) AS on_readings,
            (SELECT GROUP_CONCAT(reading, '、') FROM kanji_readings WHERE kanji_id = k.id AND type = 1) AS kun_readings,
            k.meaning_my AS item_meaning,
            NULL AS item_connection,
            k.mnemonic AS item_mnemonic,
            COALESCE(p.streak, 0) AS item_streak,
            COALESCE(p.wrong_count, 0) AS item_wrong_count,
            COALESCE(p.is_bookmarked, 0) AS item_is_bookmarked
          FROM kanji_source_items ksi
          JOIN kanjis k ON k.id = ksi.kanji_id
          JOIN units u ON u.id = ksi.unit_id
          LEFT JOIN progress p ON p.item_id = k.id AND p.item_type = 0
          WHERE u.source_id = :sourceId $chapterClause $weakClause
          ORDER BY ${onlyWeak ? 'COALESCE(p.is_bookmarked, 0) DESC, COALESCE(p.wrong_count, 0) DESC, COALESCE(p.streak, 0) ASC, ' : ''}u.order_no ASC, ksi.position ASC, k.id ASC
        ''';
        return _db
            .customSelect(
              query,
              variables: [
                Variable.withInt(sourceId),
              ],
              readsFrom: {
                _db.kanjiSourceItems,
                _db.kanjis,
                _db.kanjiReadings,
                _db.units,
                _db.progress,
              },
            )
            .watch()
            .map((rows) => rows.map(_mapStudyItem).toList());

      case ContentKind.grammar:
        final query = '''
          SELECT 
            g.id AS item_id,
            g.pattern AS item_primary,
            g.connection AS item_secondary,
            g.meaning_my AS item_meaning,
            g.connection AS item_connection,
            g.note AS item_mnemonic,
            g.example_jp AS item_example_jp,
            g.example_my AS item_example_my,
            COALESCE(p.streak, 0) AS item_streak,
            COALESCE(p.wrong_count, 0) AS item_wrong_count,
            COALESCE(p.is_bookmarked, 0) AS item_is_bookmarked
          FROM grammar_source_items gsi
          JOIN grammar_points g ON g.id = gsi.grammar_id
          JOIN units u ON u.id = gsi.unit_id
          LEFT JOIN progress p ON p.item_id = g.id AND p.item_type = 2
          WHERE u.source_id = :sourceId $chapterClause $weakClause
          ORDER BY ${onlyWeak ? 'COALESCE(p.is_bookmarked, 0) DESC, COALESCE(p.wrong_count, 0) DESC, COALESCE(p.streak, 0) ASC, ' : ''}u.order_no ASC, gsi.position ASC, g.id ASC
        ''';
        return _db
            .customSelect(
              query,
              variables: [
                Variable.withInt(sourceId),
              ],
              readsFrom: {
                _db.grammarSourceItems,
                _db.grammarPoints,
                _db.units,
                _db.progress,
              },
            )
            .watch()
            .map((rows) => rows.map(_mapStudyItem).toList());
    }
  }

  /// Watches all items across all units in a given chapter for a source.
  Stream<List<StudyItem>> watchChapterItems(
    int sourceId,
    int chapterNumber,
    ContentKind kind, {
    bool onlyWeak = false,
  }) {
    return watchMultiChapterItems(
      sourceId,
      [chapterNumber],
      kind,
      onlyWeak: onlyWeak,
    );
  }

  /// Watches the total count of weak items for a source and optional chapters.
  Stream<int> watchWeakItemsCount(
    int sourceId,
    ContentKind kind, {
    List<int>? chapterNumbers,
  }) {
    return watchMultiChapterItems(
      sourceId,
      chapterNumbers ?? const [],
      kind,
      onlyWeak: true,
    ).map((items) => items.length);
  }

  /// Toggles whether an item is bookmarked as weak / easily forgotten.
  Future<bool> toggleBookmark({
    required ContentKind kind,
    required int itemId,
  }) async {
    final itemType = kind.itemType;
    final existing = await (_db.select(_db.progress)
          ..where(
            (p) => p.itemType.equalsValue(itemType) & p.itemId.equals(itemId),
          ))
        .getSingleOrNull();

    if (existing == null) {
      await _db.into(_db.progress).insert(
            ProgressCompanion.insert(
              itemType: itemType,
              itemId: itemId,
              direction: const Value(Direction.none),
              isBookmarked: const Value(true),
            ),
          );
      return true;
    } else {
      final newValue = !existing.isBookmarked;
      await (_db.update(_db.progress)
            ..where(
              (p) => p.itemType.equalsValue(itemType) & p.itemId.equals(itemId),
            ))
          .write(
        ProgressCompanion(
          isBookmarked: Value(newValue),
        ),
      );
      return newValue;
    }
  }

  /// Sets whether an item is bookmarked as weak / easily forgotten.
  Future<void> setBookmark({
    required ContentKind kind,
    required int itemId,
    required bool isBookmarked,
  }) async {
    final itemType = kind.itemType;
    final existing = await (_db.select(_db.progress)
          ..where(
            (p) => p.itemType.equalsValue(itemType) & p.itemId.equals(itemId),
          ))
        .getSingleOrNull();

    if (existing == null) {
      await _db.into(_db.progress).insert(
            ProgressCompanion.insert(
              itemType: itemType,
              itemId: itemId,
              direction: const Value(Direction.none),
              isBookmarked: Value(isBookmarked),
            ),
          );
    } else {
      await (_db.update(_db.progress)
            ..where(
              (p) => p.itemType.equalsValue(itemType) & p.itemId.equals(itemId),
            ))
          .write(
        ProgressCompanion(
          isBookmarked: Value(isBookmarked),
        ),
      );
    }
  }

  /// Toggles whether an item is mastered (streak >= 3).
  Future<bool> toggleMastered({
    required ContentKind kind,
    required int itemId,
  }) async {
    final itemType = kind.itemType;
    final now = DateTime.now();

    final existing = await (_db.select(_db.progress)
          ..where(
            (p) => p.itemType.equalsValue(itemType) & p.itemId.equals(itemId),
          ))
        .getSingleOrNull();

    if (existing == null) {
      await _db.into(_db.progress).insert(
            ProgressCompanion.insert(
              itemType: itemType,
              itemId: itemId,
              direction: const Value(Direction.none),
              streak: const Value(3),
              correctCount: const Value(3),
              lastReviewed: Value(now),
              nextReview: Value(now.add(const Duration(days: 7))),
            ),
          );
      return true;
    } else {
      final isNowMastered = existing.streak < 3;
      final newStreak = isNowMastered ? 3 : 0;
      await (_db.update(_db.progress)
            ..where(
              (p) => p.itemType.equalsValue(itemType) & p.itemId.equals(itemId),
            ))
          .write(
        ProgressCompanion(
          streak: Value(newStreak),
          correctCount: Value(
            isNowMastered ? existing.correctCount + 1 : existing.correctCount,
          ),
          lastReviewed: Value(now),
          nextReview: Value(now.add(Duration(days: isNowMastered ? 7 : 0))),
        ),
      );
      return isNowMastered;
    }
  }

  /// Records a flashcard review for an item: increments streak if remembered,
  /// resets streak if forgotten, updates lastReviewed and nextReview.
  Future<void> recordReview({
    required ContentKind kind,
    required int itemId,
    required bool remembered,
  }) async {
    final itemType = kind.itemType;
    final now = DateTime.now();

    final existing = await (_db.select(_db.progress)
          ..where(
            (p) => p.itemType.equalsValue(itemType) & p.itemId.equals(itemId),
          ))
        .getSingleOrNull();

    if (existing == null) {
      final newStreak = remembered ? 1 : 0;
      final intervalDays = remembered ? 1 : 0;
      await _db.into(_db.progress).insert(
            ProgressCompanion.insert(
              itemType: itemType,
              itemId: itemId,
              direction: const Value(Direction.none),
              streak: Value(newStreak),
              correctCount: Value(remembered ? 1 : 0),
              wrongCount: Value(remembered ? 0 : 1),
              lastReviewed: Value(now),
              nextReview: Value(now.add(Duration(days: intervalDays))),
            ),
          );
    } else {
      final newStreak = remembered ? existing.streak + 1 : 0;
      final intervalDays = remembered
          ? (newStreak == 1
              ? 1
              : newStreak == 2
                  ? 3
                  : newStreak * 3)
          : 0;
      await (_db.update(_db.progress)
            ..where(
              (p) => p.itemType.equalsValue(itemType) & p.itemId.equals(itemId),
            ))
          .write(
        ProgressCompanion(
          streak: Value(newStreak),
          correctCount: Value(
            remembered ? existing.correctCount + 1 : existing.correctCount,
          ),
          wrongCount: Value(
            !remembered ? existing.wrongCount + 1 : existing.wrongCount,
          ),
          lastReviewed: Value(now),
          nextReview: Value(now.add(Duration(days: intervalDays))),
        ),
      );
    }
  }

  StudyItem _mapStudyItem(QueryRow row) {
    String? secondary = row.readNullable<String>('item_secondary');
    if (secondary == null && row.data.containsKey('on_readings')) {
      final on = row.readNullable<String>('on_readings')?.trim();
      final kun = row.readNullable<String>('kun_readings')?.trim();
      final lines = <String>[];
      if (on != null && on.isNotEmpty) {
        lines.add('音読み: $on');
      }
      if (kun != null && kun.isNotEmpty) {
        lines.add('訓読み: $kun');
      }
      secondary = lines.isNotEmpty ? lines.join('\n') : null;
    }

    final rawBookmarked = row.data['item_is_bookmarked'];
    final bool isBookmarked = rawBookmarked is bool
        ? rawBookmarked
        : (row.readNullable<int>('item_is_bookmarked') ?? 0) == 1;

    return StudyItem(
      id: row.read<int>('item_id'),
      primary: row.read<String>('item_primary'),
      secondary: secondary,
      meaning: row.readNullable<String>('item_meaning'),
      connection: row.readNullable<String>('item_connection'),
      mnemonic: row.data.containsKey('item_mnemonic')
          ? row.readNullable<String>('item_mnemonic')
          : null,
      exampleJp: row.readNullable<String>('item_example_jp'),
      exampleMy: row.readNullable<String>('item_example_my'),
      bookNumber: row.data.containsKey('item_book_number')
          ? row.readNullable<int>('item_book_number')
          : null,
      streak: row.read<int>('item_streak'),
      wrongCount: row.readNullable<int>('item_wrong_count') ?? 0,
      isBookmarked: isBookmarked,
    );
  }

  /// Watches the number of due review items (progress with nextReview <= now).
  Stream<int> watchDueReviewCount() {
    final now = DateTime.now();
    final query = _db.selectOnly(_db.progress)
      ..addColumns([countAll()])
      ..where(
        _db.progress.nextReview.isNotNull() &
            _db.progress.nextReview.isSmallerOrEqual(Variable<DateTime>(now)),
      );

    return query.watchSingle().map((row) => row.read(countAll()) ?? 0);
  }

  /// Fetches compound vocabulary words (熟語) linked to a Kanji, optionally scoped to [sourceId].
  Future<List<KanjiCompoundItem>> getKanjiCompounds(
    int kanjiId, {
    int? sourceId,
  }) async {
    Future<List<KanjiCompoundItem>> runQuery(int? scopedSourceId) async {
      final sourceClause =
          scopedSourceId != null ? 'AND kc.source_id = :sourceId' : '';
      final sql = '''
        SELECT
          v.id AS vocab_id,
          v.word AS word,
          v.reading AS reading,
          COALESCE(v.meaning_my, v.meaning_en) AS meaning
        FROM kanji_compounds kc
        JOIN vocabularies v ON v.id = kc.vocab_id
        WHERE kc.kanji_id = :kanjiId $sourceClause
        ORDER BY kc.position ASC, kc.id ASC
      ''';
      final rows = await _db.customSelect(
        sql,
        variables: [
          Variable.withInt(kanjiId),
          if (scopedSourceId != null) Variable.withInt(scopedSourceId),
        ],
        readsFrom: {_db.kanjiCompounds, _db.vocabularies},
      ).get();

      final seen = <String>{};
      final items = <KanjiCompoundItem>[];
      for (final row in rows) {
        final word = row.read<String>('word');
        final reading = row.read<String>('reading');
        final key = '${word}_$reading';
        if (seen.add(key)) {
          items.add(
            KanjiCompoundItem(
              id: row.read<int>('vocab_id'),
              word: word,
              reading: reading,
              meaning: row.readNullable<String>('meaning'),
            ),
          );
        }
      }
      return items;
    }

    if (sourceId != null) {
      final scoped = await runQuery(sourceId);
      if (scoped.isNotEmpty) return scoped;
    }
    return runQuery(null);
  }
}
