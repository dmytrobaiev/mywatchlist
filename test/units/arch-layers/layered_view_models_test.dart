import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/data/repositories/home_feed_repository.dart';
import 'package:mywatchlist/data/repositories/media_detail_repository.dart';
import 'package:mywatchlist/data/repositories/user_list_repository.dart';
import 'package:mywatchlist/data/repositories/work_identity_repository.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/domain/models/media_detail_snapshot.dart';
import 'package:mywatchlist/ui/features/detail/view_models/media_detail_view_model.dart';
import 'package:mywatchlist/ui/features/home/view_models/home_feed_view_model.dart';
import 'package:mywatchlist/ui/features/library/view_models/library_view_model.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
  });

  group('Layered Architecture Layout Verification', () {
    test('lib/ contains only canonical 3-layer directories plus Flutter config/generated dirs', () {
      final dirs = Directory('lib')
          .listSync()
          .whereType<Directory>()
          .map((d) => d.uri.pathSegments.where((s) => s.isNotEmpty).last)
          .toSet();
      const allowed = <String>{'data', 'domain', 'ui', 'l10n', 'generated'};
      expect(dirs.difference(allowed), isEmpty);
      expect(dirs, containsAll(<String>['data', 'domain', 'ui']));
    });
  });

  group('Feature MVVM ViewModels', () {
    test('HomeFeedSectionViewModel, LibraryListViewModel, and MediaDetailViewModel load via SWR',
        () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      final cache = QueryCache(database: db);
      final identity = WorkIdentityRepository(database: db);

      final homeVm = HomeFeedSectionViewModel<List<String>>(
        repository: HomeFeedRepository(cache: cache),
        tracker: AccountType.myanimelist,
        sectionKey: 'trending',
        fetcher: () async => const <String>['Frieren', 'Dandadan'],
        encode: jsonEncode,
        decode: (raw) => (jsonDecode(raw) as List).cast<String>(),
      );
      addTearDown(homeVm.dispose);
      homeVm.load();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(homeVm.data, const <String>['Frieren', 'Dandadan']);
      expect(homeVm.loading, isFalse);

      final libVm = LibraryListViewModel(
        repository: UserListRepository(cache: cache),
        tracker: AccountType.myanimelist,
        kind: MediaKind.anime,
        fetcher: () async => const <CachedLibraryItem>[
          CachedLibraryItem(
            siteId: '52991',
            title: 'Frieren',
            kind: MediaKind.anime,
            progress: 14,
          ),
        ],
      );
      addTearDown(libVm.dispose);
      libVm.load();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(libVm.items, hasLength(1));
      expect(libVm.items.single.title, 'Frieren');

      final detailVm = MediaDetailViewModel(
        repository: MediaDetailRepository(cache: cache, identity: identity),
        primaryTracker: AccountType.myanimelist,
        kind: MediaKind.anime,
        primarySiteId: '52991',
        primaryFetcher: () async => const MediaDetailSnapshot(
          source: AccountType.myanimelist,
          kind: MediaKind.anime,
          siteId: '52991',
          title: 'Frieren',
          meanScore: 9.3,
        ),
      );
      addTearDown(detailVm.dispose);
      detailVm.load();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(detailVm.detail?.title, 'Frieren');
      expect(detailVm.loading, isFalse);
    });
  });
}
