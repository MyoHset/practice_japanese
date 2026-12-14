import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:practice_janpanese/core/database/app_database.dart';
import 'package:practice_janpanese/core/database/dev_seed.dart';
import 'package:practice_janpanese/features/library/data/library_repository.dart';
import 'package:practice_janpanese/features/library/domain/chapter_group.dart';
import 'package:practice_janpanese/features/library/domain/content_kind.dart';
// ignore: depend_on_referenced_packages
import 'package:sqlite3/open.dart';

void main() {
  setUpAll(() {
    if (Platform.isLinux) {
      open.overrideFor(OperatingSystem.linux, () {
        final paths = [
          '/usr/lib/x86_64-linux-gnu/libsqlite3.so.0',
          '/usr/lib/x86_64-linux-gnu/libsqlite3.so',
          'libsqlite3.so',
        ];
        for (final p in paths) {
          try {
            return DynamicLibrary.open(p);
          } catch (_) {}
        }
        return DynamicLibrary.process();
      });
    }
  });

  test('tango_2500_n2.json has valid 12x5 chapter-section structure and clean Burmese',
      () {
    final file = File('assets/data/tango_2500_n2.json');
    expect(file.existsSync(), isTrue);

    final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(data['book'], 'Tango 2500');
    expect(data['level'], 'N2');
    expect(data['totalSections'], 60);
    expect(data['totalWords'], 1546);

    final sections = data['sections'] as List<dynamic>;
    expect(sections.length, 60);

    final zawgyiRegex = RegExp(r'[\u1060-\u1097\u1033\u1034\u105a\u107d-\u1084\u108a]');
    final kanjiRegex = RegExp(r'[\u4e00-\u9fff\u3400-\u4dbf]');

    var expectedNo = 1;
    for (var idx = 0; idx < sections.length; idx++) {
      final sec = sections[idx] as Map<String, dynamic>;
      final expectedChapter = (idx ~/ 5) + 1;
      final expectedSectionNum = (idx % 5) + 1;

      expect(sec['chapter'], expectedChapter);
      expect(sec['section_num'], expectedSectionNum);
      final title = sec['title'] as String;
      expect(title.startsWith('Ch.$expectedChapter Sec.$expectedSectionNum: '), isTrue);

      final words = sec['words'] as List<dynamic>;
      expect(words, isNotEmpty);

      for (final w in words) {
        final wordMap = w as Map<String, dynamic>;
        expect(wordMap['no'], expectedNo);
        expectedNo++;

        final word = (wordMap['word'] as String).trim();
        final reading = (wordMap['reading'] as String).trim();
        final meaning = (wordMap['meaning'] as String).trim();
        final meaningEn = (wordMap['meaningEn'] as String).trim();
        final partOfSpeech = (wordMap['partOfSpeech'] as String).trim();
        final exampleJp = (wordMap['exampleJp'] as String).trim();

        expect(word, isNotEmpty);
        expect(reading, isNotEmpty);
        expect(meaning, isNotEmpty);
        expect(meaningEn, isNotEmpty);
        expect(partOfSpeech, isNotEmpty);
        expect(exampleJp, isNotEmpty);

        expect(word.contains('〈') || word.contains('〉'), isFalse);
        expect(word.contains('［') || word.contains('］'), isFalse);
        expect(kanjiRegex.hasMatch(reading), isFalse, reason: 'Kanji in reading for $word');
        expect(zawgyiRegex.hasMatch(meaning), isFalse, reason: 'Zawgyi char in $meaning');
      }
    }

    expect(expectedNo - 1, 1546);
  });

  test('Tango 2500 N2 seeds cleanly into 12 chapters and 60 sections', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await seedDevData(db);
    // Verify idempotency on second run
    await seedDevData(db);

    final tangoSources = await (db.select(db.sources)
          ..where((s) => s.name.equals('Tango 2500')))
        .get();
    expect(tangoSources.length, 1);
    final tangoSource = tangoSources.single;
    expect(tangoSource.type, SourceType.vocabBook);
    expect(tangoSource.jlptLevel, 'N2');

    final repo = LibraryRepository(db);
    final units =
        await repo.watchUnits(tangoSource.id, ContentKind.vocab).first;
    expect(units.length, 60);

    final groups = ChapterGroup.fromUnits(units);
    expect(groups.length, 12);
    for (var i = 0; i < groups.length; i++) {
      expect(groups[i].chapterNumber, i + 1);
      expect(groups[i].sections.length, 5);
    }

    final totalUnitWords = units.fold<int>(0, (sum, u) => sum + u.total);
    expect(totalUnitWords, 1546);

    final sec1Items =
        await repo.watchUnitItems(units.first.id, ContentKind.vocab).first;
    expect(sec1Items.length, 26);
    expect(sec1Items.first.primary, '一家');
    expect(sec1Items.first.secondary, 'いっか');
    expect(sec1Items.first.meaning, isNotEmpty);
    expect(sec1Items.first.exampleJp, isNotEmpty);

    final ch1Items = await repo
        .watchMultiChapterItems(tangoSource.id, [1], ContentKind.vocab).first;
    expect(ch1Items.length, 131);

    final ch12Items = await repo
        .watchMultiChapterItems(tangoSource.id, [12], ContentKind.vocab).first;
    expect(ch12Items.length, 112);
  });
}
