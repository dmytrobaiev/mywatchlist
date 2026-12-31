import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/screens/settings/download_settings.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/utils/file_service.dart';
import 'package:mywatchlist/utils/gallery_saver.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const gallery = MethodChannel('com.teen.mywatchlist/gallery');
  late List<MethodCall> calls;
  late PreferencesBloc bloc;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    bloc = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(gallery, (call) async {
      calls.add(call);
      return call.method == 'saveImage' ? true : 'content://media/1';
    });
    GallerySaver.isAndroid = () => true;
    GallerySaver.androidSdkInt = () async => 33;
    FileStorage.isAndroid = () => true;
    FileStorage.androidSdkInt = () async => 33;
  });

  tearDown(() async {
    await bloc.close();
    GallerySaver.isAndroid = () => !Platform.isLinux && Platform.isAndroid;
    GallerySaver.androidSdkInt = () async => null;
    FileStorage.isAndroid = () => !Platform.isLinux && Platform.isAndroid;
    FileStorage.androidSdkInt = () async => null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(gallery, null);
  });

  Future<void> choose(DownloadLocation location, String folder) async {
    bloc.add(GeneralPreferencesChanged((p) => p.copyWith(downloadLocation: location, downloadFolder: folder)));
    await bloc.stream.firstWhere((s) => s.general.downloadLocation == location && s.general.downloadFolder == folder);
  }

  test('the gallery keeps Pictures/<folder>', () async {
    await choose(DownloadLocation.pictures, 'Anime');
    expect(await GallerySaver.saveImageBytes(Uint8List.fromList([1]), 'cover.jpg'), isTrue);
    expect(calls.single.method, 'saveImage');
    expect((calls.single.arguments as Map)['album'], 'Anime');
  });

  test('Downloads sends the picture to Download/<folder>', () async {
    await choose(DownloadLocation.downloads, 'Anime');
    expect(await GallerySaver.saveImageBytes(Uint8List.fromList([1]), 'cover.jpg'), isTrue);
    expect(calls.single.method, 'saveFile');
    final args = calls.single.arguments as Map;
    expect(args['subfolder'], 'Anime');
    expect(args['name'], 'cover.jpg');
    expect(args['mimeType'], 'image/jpeg');
  });

  test('an explicit album still wins', () async {
    await choose(DownloadLocation.downloads, 'Anime');
    await GallerySaver.saveImageBytes(Uint8List.fromList([1]), 'graph.png', album: 'Graphs');
    expect(calls.single.method, 'saveImage');
    expect((calls.single.arguments as Map)['album'], 'Graphs');
  });

  test('paths and folder names', () {
    expect(DownloadSettings.pathOf(DownloadLocation.pictures, ''), 'Pictures/MyWatchList');
    expect(DownloadSettings.pathOf(DownloadLocation.downloads, 'Anime'), 'Download/Anime');
    expect(DownloadSettings.isValidFolder('My Anime_2026-x'), isTrue);
    expect(DownloadSettings.isValidFolder('アニメ'), isTrue);
    expect(DownloadSettings.isValidFolder('../etc'), isFalse);
  });
}
