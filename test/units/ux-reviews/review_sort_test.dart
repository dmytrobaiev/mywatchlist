import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/widgets/MAL/review/review_filter_bar.dart';
import 'package:mywatchlist/widgets/MAL/review/review_logic.dart';

void main() {
  setUpAll(() => S.load(const Locale('en')));

  test('reviews open on the helpful sort', () {
    expect(const ReviewFilters().sort, ReviewSort.helpful);
  });
}
