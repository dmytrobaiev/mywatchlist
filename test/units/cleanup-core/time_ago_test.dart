import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/constants/constants.dart' show displayTimeAgo;
import 'package:mywatchlist/generated/l10n.dart';

void main() {
  final now = DateTime.now();
  DateTime ago(Duration d) => now.subtract(d);

  tearDown(() => S.load(const Locale('en')));

  test('the count sits inside the phrase of each language', () async {
    await S.load(const Locale('en'));
    expect(displayTimeAgo(ago(const Duration(minutes: 3))), '3 minutes ago');
    expect(displayTimeAgo(ago(const Duration(days: 800))), '2 years ago');

    await S.load(const Locale('fr', 'FR'));
    expect(displayTimeAgo(ago(const Duration(minutes: 3))), 'il y a 3 minutes');

    await S.load(const Locale('ja'));
    expect(displayTimeAgo(ago(const Duration(minutes: 3))), '3分前');

    await S.load(const Locale('ko', 'KR'));
    expect(displayTimeAgo(ago(const Duration(hours: 5))), '5시간 전');
  });

  test('Russian follows its plural forms', () async {
    await S.load(const Locale('ru', 'RU'));
    expect(displayTimeAgo(ago(const Duration(minutes: 3))), '3 минуты назад');
    expect(displayTimeAgo(ago(const Duration(minutes: 5))), '5 минут назад');
    expect(displayTimeAgo(ago(const Duration(minutes: 21))), '21 минуту назад');
  });

  test('the one-unit steps keep their own phrases', () async {
    await S.load(const Locale('en'));
    expect(displayTimeAgo(ago(const Duration(days: 1))), 'a day ago');
    expect(displayTimeAgo(ago(const Duration(days: 1)), numericDates: false), 'Yesterday');
    expect(displayTimeAgo(ago(const Duration(seconds: 1))), 'Just now');
  });
}
