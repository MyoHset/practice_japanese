import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:practice_janpanese/features/library/domain/content_kind.dart';
import 'package:practice_janpanese/features/library/domain/study_item.dart';
import 'package:practice_janpanese/features/library/presentation/screens/study_item_detail_screen.dart';
import 'package:practice_janpanese/features/library/presentation/widgets/study_item_card.dart';

void main() {
  const sampleItemWithBookNo = StudyItem(
    id: 27,
    primary: '友人',
    secondary: 'ゆうじん',
    meaning: 'သူငယ်ချင်း',
    exampleJp: '友人と映画を見に行った。',
    exampleMy: 'သူငယ်ချင်းနှင့် ရုပ်ရှင်သွားကြည့်ခဲ့သည်။',
    bookNumber: 27,
  );

  const sampleItemWithoutBookNo = StudyItem(
    id: 2,
    primary: '約束',
    secondary: 'やくそく',
    meaning: 'ကတိ',
    exampleJp: '約束を守る。',
    exampleMy: 'ကတိကို စောင့်ထိန်းသည်။',
  );

  testWidgets('StudyItemCard displays item index, No. bookNumber, and exampleMy',
      (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  StudyItemCard(
                    item: sampleItemWithBookNo,
                    index: 1,
                    kind: ContentKind.vocab,
                  ),
                  StudyItemCard(
                    item: sampleItemWithoutBookNo,
                    index: 2,
                    kind: ContentKind.vocab,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('1'), findsOneWidget);
    expect(find.text('No. 27'), findsOneWidget);
    expect(find.text('友人と映画を見に行った。'), findsOneWidget);
    expect(find.text('သူငယ်ချင်းနှင့် ရုပ်ရှင်သွားကြည့်ခဲ့သည်။'), findsOneWidget);

    expect(find.text('2'), findsOneWidget);
    expect(find.text('約束'), findsOneWidget);
  });

  testWidgets(
      'StudyItemDetailScreen displays #index, No. bookNumber, and exampleMy',
      (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: StudyItemDetailScreen(
            items: [sampleItemWithBookNo],
            initialIndex: 0,
            kind: ContentKind.vocab,
            title: 'Ch.1 Sec.2',
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('#1'), findsOneWidget);
    expect(find.text('No. 27'), findsOneWidget);
    expect(find.text('友人と映画を見に行った。'), findsOneWidget);
    expect(find.text('သူငယ်ချင်းနှင့် ရုပ်ရှင်သွားကြည့်ခဲ့သည်။'), findsOneWidget);
  });
}
