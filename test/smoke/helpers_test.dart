import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/utils/url_formatter.dart';

void main() {
  group('String.formatForUrl', () {
    test('turns a title into a MAL URL slug', () {
      expect('Re:Zero kara Hajimeru'.formatForUrl(), 'Re_Zero_kara_Hajimeru');
      expect('Fate/stay night'.formatForUrl(), 'Fate_stay_night');
      expect('Dr. Stone'.formatForUrl(), 'Dr_Stone');
    });

    test('keeps hyphens and drops other punctuation', () {
      expect('Spy x Family - Part 2!'.formatForUrl(), 'Spy_x_Family_-_Part_2');
    });

    test('collapses repeated separators', () {
      expect('a :  b'.formatForUrl(), 'a_b');
    });

    test('maps an ellipsis placeholder to a dash', () {
      expect(' ... '.formatForUrl(), '-');
    });
  });

  group('constants helpers', () {
    test('nullOrEmpty handles null, Strings, Iterables, and Maps', () {
      expect(nullOrEmpty(null), isTrue);
      expect(nullOrEmpty(''), isTrue);
      expect(nullOrEmpty('   '), isTrue);
      expect(nullOrEmpty('text'), isFalse);
      expect(nullOrEmpty(<int>[]), isTrue);
      expect(nullOrEmpty([1]), isFalse);
      expect(nullOrEmpty(<String, int>{}), isTrue);
      expect(nullOrEmpty({'a': 1}), isFalse);
      expect(nullOrEmpty(42), isTrue);
    });

    test('formatText flattens every kind of line break', () {
      expect(formatText('a\nb\r\nc\rd'), 'a b c d');
    });

    test('getUserImage builds the MAL CDN avatar URL', () {
      expect(
        getUserImage(42),
        'https://cdn.myanimelist.net/images/userimages/42.jpg',
      );
    });
  });
}
