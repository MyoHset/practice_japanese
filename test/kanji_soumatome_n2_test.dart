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

  test('kanji_soumatome_n2.json has valid structure, 48 lessons, and mnemonics',
      () {
    final file = File('assets/data/kanji_soumatome_n2.json');
    expect(file.existsSync(), isTrue);

    final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(data['book'], 'Nihongo Soumatome N2 漢字');
    expect(data['level'], 'N2');

    final chapters = data['chapters'] as List<dynamic>;
    expect(chapters.length, 48);

    final uniqueChars = <String>{};
    for (var i = 0; i < chapters.length; i++) {
      final ch = chapters[i] as Map<String, dynamic>;
      expect(ch['chapter'], i + 1);
      expect(ch['title'], isNotEmpty);

      final kanjis = ch['kanjis'] as List<dynamic>;
      expect(kanjis, isNotEmpty);

      for (final k in kanjis) {
        final kMap = k as Map<String, dynamic>;
        final char = kMap['character'] as String;
        expect(char, isNotEmpty);
        expect(
          uniqueChars.add(char),
          isTrue,
          reason: 'Duplicate kanji $char found',
        );
        expect(kMap['meaning'], isNotEmpty);
        expect(kMap['mnemonic'], isNotEmpty);

        final vocabList = (kMap['vocab'] as List<dynamic>?) ?? [];
        expect(vocabList, isNotEmpty);
        for (final v in vocabList) {
          final vMap = v as Map<String, dynamic>;
          expect(vMap['word'], isNotEmpty);
          expect(vMap['reading'], isNotEmpty);
          expect(vMap['meaning'], isNotEmpty);
        }
      }
    }

    expect(uniqueChars.length, 341);
  });

  test('Nihongo Soumatome N2 seeds with mnemonics and groups into 8 weeks',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await seedDevData(db);

    final kanjiSource = await (db.select(db.sources)
          ..where((s) => s.name.equals('Nihongo Soumatome N2 漢字')))
        .getSingle();

    final repo = LibraryRepository(db);
    final units =
        await repo.watchUnits(kanjiSource.id, ContentKind.kanji).first;
    expect(units.length, 48);

    final groups = ChapterGroup.fromUnits(units);
    expect(groups.length, 8);
    expect(groups.first.sections.length, 6);

    final day1Items =
        await repo.watchUnitItems(units.first.id, ContentKind.kanji).first;
    expect(day1Items.length, 13);
    expect(day1Items.first.primary, '禁');
    expect(day1Items.first.mnemonic, isNotNull);
    expect(day1Items.first.mnemonic, isNotEmpty);

    final week1Items = await repo
        .watchMultiChapterItems(kanjiSource.id, [1], ContentKind.kanji).first;
    expect(week1Items.length, greaterThanOrEqualTo(40));
    expect(
      week1Items.every((item) => item.mnemonic != null && item.mnemonic!.isNotEmpty),
      isTrue,
    );

    final compoundsScoped = await repo.getKanjiCompounds(
      day1Items.first.id,
      sourceId: kanjiSource.id,
    );
    expect(compoundsScoped.length, greaterThanOrEqualTo(2));
    expect(compoundsScoped.any((v) => v.word == '禁止'), isTrue);
    expect(compoundsScoped.any((v) => v.word == '禁煙'), isTrue);

    final compoundsAll = await repo.getKanjiCompounds(day1Items.first.id);
    expect(compoundsAll.length, greaterThanOrEqualTo(compoundsScoped.length));
  });
}
