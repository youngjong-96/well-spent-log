import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:well_spent_log/src/shared/category_icon.dart';
import 'package:well_spent_log/src/shared/category_palette.dart';
import 'package:well_spent_log/src/shared/formatters.dart';
import 'package:well_spent_log/src/shared/widgets/category_icon_badge.dart';

const groups = {
  '식비': (Icons.restaurant_outlined, 0xfff47621),
  '카페/간식': (Icons.local_cafe_outlined, 0xffb76a31),
  '교통': (Icons.directions_bus_outlined, 0xff2389ee),
  '차량유지비': (Icons.directions_car_outlined, 0xff009b98),
  '생활': (Icons.shopping_basket_outlined, 0xff87ab21),
  '쇼핑': (Icons.shopping_bag_outlined, 0xffe74988),
  '구독/고정비': (Icons.subscriptions_outlined, 0xff9c46dc),
  '건강': (Icons.medical_services_outlined, 0xff10a867),
  '기타': (Icons.account_balance_wallet_outlined, 0xff64748b),
  '주거/통신': (Icons.home_outlined, 0xff5269da),
  '문화/여가': (Icons.movie_outlined, 0xff7951e6),
  '경조사': (Icons.card_giftcard_outlined, 0xfff46056),
  '교육': (Icons.school_outlined, 0xffe4a310),
  '여행': (Icons.flight_outlined, 0xff08a8ce),
  '반려동물': (Icons.pets_outlined, 0xffbd8859),
};
void main() {
  for (final brightness in Brightness.values) {
    CategoryBadgeColors colors(String name, [String? hex]) =>
        categoryBadgeColors(name: name, colorHex: hex, brightness: brightness);
    test('$brightness 카테고리별 아이콘과 색상, 대비', () {
      for (final entry in groups.entries) {
        expect(categoryIconFor(entry.key), entry.value.$1);
        final pair = colors(entry.key);
        expect(pair.accent, Color(entry.value.$2));
        expect(
          contrastRatio(pair.background, pair.foreground),
          greaterThanOrEqualTo(4.5),
        );
        for (final hex in ['#84b6E2', '#294761', '#d8e8f5']) {
          expect(colors(entry.key, hex), pair);
        }
      }
      for (final hex in ['#ffffff', '#000000', '#fef101', '#bb3388']) {
        final custom = colors('식비', hex);
        expect(custom.accent, colorFromHex(hex));
        expect(
          contrastRatio(custom.background, custom.foreground),
          greaterThanOrEqualTo(4.5),
        );
      }
    });
    test('$brightness 새 이름의 색상은 일정해요', () {
      final names = ['A', 'B', 'C'];
      expect(names.map((n) => colors(n).accent).toSet(), hasLength(3));
      for (final n in names) {
        expect(colors(n), colors(n, '#84B6E2'));
        expect(categoryIconFor(n), Icons.account_balance_wallet_outlined);
      }
    });
    testWidgets('$brightness 기본 배지와 환불 아이콘', (tester) async {
      final names = groups.keys.where((name) => name != '차량유지비').take(8);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Scaffold(
            body: ListView(
              children: [
                for (final name in names)
                  Center(
                    child: CategoryIconBadge(name: name, colorHex: '#84B6E2'),
                  ),
                const CategoryIconBadge(
                  name: null,
                  iconOverride: Icons.replay_outlined,
                  semanticLabel: '환불',
                ),
              ],
            ),
          ),
        ),
      );
      final backgrounds = <Color>{};
      for (final name in names) {
        final badge = find.byWidgetPredicate(
          (w) => w is CategoryIconBadge && w.name == name,
        );
        expect(
          find.descendant(of: badge, matching: find.byIcon(groups[name]!.$1)),
          findsOneWidget,
        );
        final container = tester.widget<Container>(
          find.descendant(of: badge, matching: find.byType(Container)),
        );
        backgrounds.add((container.decoration! as BoxDecoration).color!);
      }
      expect(backgrounds.length, greaterThanOrEqualTo(6));
      expect(find.byIcon(Icons.replay_outlined), findsOneWidget);
      expect(find.bySemanticsLabel('환불'), findsOneWidget);
    });
  }
}
