import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/constants/constants.dart' show HomePageTileSize;
import 'package:mywatchlist/services/api/SimKl/simkl_api.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/user/Simkl/simkl_home_preferences.dart';
import 'package:mywatchlist/user/Simkl/simkl_home_preferences_cubit.dart';
import 'package:mywatchlist/user/Simkl/simkl_quick_add.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('S12 the sync and search client is the one of the Simkl pages', () {
    expect(identical(SimklApi.sessionClient, SimklClient.instance), isTrue);
  });

  test('S16 a layout change made while the saved one is read is kept', () async {
    SharedPreferences.setMockInitialValues({
      SimklHomePreferences.storageKey: jsonEncode(SimklHomePreferences(tileSize: HomePageTileSize.xs).toJson()),
    });
    final cubit = SimklHomePreferencesCubit();
    addTearDown(cubit.close);
    final loading = cubit.ensureLoaded();
    await cubit.update(SimklHomePreferences(tileSize: HomePageTileSize.xl));
    await loading;
    expect(cubit.state.preferences.tileSize, HomePageTileSize.xl);
  });

  test('S16 a quick add choice made while the saved one is read is kept', () async {
    SharedPreferences.setMockInitialValues({SimklQuickAdd.prefKey: SimklQuickAddAction.addToList.name});
    SimklQuickAdd.reset();
    addTearDown(SimklQuickAdd.reset);
    final loading = SimklQuickAdd.load();
    SimklQuickAdd.set(SimklQuickAddAction.openSheet);
    await loading;
    expect(SimklQuickAdd.current, SimklQuickAddAction.openSheet);
  });
}
