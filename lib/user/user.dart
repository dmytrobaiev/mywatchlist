// ignore_for_file: constant_identifier_names

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mywatchlist/services/auth/anilist_authresp.dart';
import 'package:mywatchlist/services/auth/mal_authresp.dart';
import 'package:mywatchlist/user/accounts/account_manager.dart';
import 'package:mywatchlist/user/base_user.dart' show AuthStatus;
import 'package:mywatchlist/user/userpref.dart';

// One AuthStatus for the whole app (base_user.dart): a second enum of the same name made
// every comparison across the two files false.
export 'package:mywatchlist/user/base_user.dart' show AuthStatus;

//This class is used to save mal user info
class UserMal with ChangeNotifier {
  static final UserMal _instance = UserMal._internal();
  final FlutterSecureStorage secureStorage = const FlutterSecureStorage();
  AuthResponse? authResponse;
  String? username;
  String? profileImage;
  AuthStatus status = AuthStatus.UNAUTHENTICATED;
  /// Legacy in-memory holder of the background path, still written by
  /// `utils/sidebar_bg_manager.dart`. DailyAL preferences live in `PreferencesBloc`.
  final UserPreferences pref = UserPreferences();

  factory UserMal() {
    return _instance;
  }

  UserMal._internal();

  static UserMal get instance => _instance;

  void setAuthResponse(AuthResponse response) {
    authResponse = response;
    status = AuthStatus.AUTHENTICATED;
    _saveAuthResponse();
    notifyListeners(); // Notifiez les widgets en écoute
  }

  void setUserInfo(String name, String image) {
    username = name;
    profileImage = image;
    _saveUserInfo();
    notifyListeners();
  }

  void setStatus(AuthStatus authStatus) {
    status = authStatus;
  }

  AuthStatus getStatus() {
    return status;
  }

  Future<void> _saveAuthResponse() async {
    await secureStorage.write(
        key: 'mal_auth_response', value: json.encode(authResponse?.toJson()));
  }

  Future<void> _saveUserInfo() async {
    await secureStorage.write(key: 'mal_username', value: username ?? '');
    await secureStorage.write(
        key: 'mal_profile_image', value: profileImage ?? '');
  }

  Future<void> loadUserInfo() async {
    username = await secureStorage.read(key: 'mal_username');
    profileImage = await secureStorage.read(key: 'mal_profile_image');
    notifyListeners(); // Notifiez les widgets en écoute
  }

  Future<void> loadFromPreferences() async {
    final authResponseString =
        await secureStorage.read(key: 'mal_auth_response');
    if (authResponseString != null) {
      authResponse = AuthResponse.fromJson(json.decode(authResponseString));
      username = await secureStorage.read(key: 'mal_username');
      profileImage = await secureStorage.read(key: 'mal_profile_image');
      status = AuthStatus.AUTHENTICATED;
      notifyListeners(); // Notifiez les widgets en écoute
    }
  }

  void clear() {
    authResponse = null;
    username = null;
    profileImage = null;
    status = AuthStatus.UNAUTHENTICATED;
    // selectedAccountType = AccountType.none;
    AccountManager().clear();
    _clearPreferences();
    notifyListeners(); // Notifiez les widgets en écoute
  }

  Future<void> _clearPreferences() async {
    await secureStorage.delete(key: 'mal_auth_response');
    await secureStorage.delete(key: 'mal_username');
    await secureStorage.delete(key: 'mal_profile_image');
  }

  void notifyAccountChange() {
    notifyListeners();
  }
}

//This class is used to save anilist user info
class UserAnilist with ChangeNotifier {
  static final UserAnilist _instance = UserAnilist._internal();
  final FlutterSecureStorage secureStorage = const FlutterSecureStorage();
  AnilistAuthResponse? anilistAuthResponse;
  String? username;
  String? profileImage;
  AuthStatus status = AuthStatus.UNAUTHENTICATED;

  factory UserAnilist() {
    return _instance;
  }

  UserAnilist._internal();

  static UserAnilist get instance => _instance;

  void setAnilistAuthResponse(AnilistAuthResponse response) {
    anilistAuthResponse = response;
    status = AuthStatus.AUTHENTICATED;
    _saveAnilistAuthResponse();
    notifyListeners(); // Notifiez les widgets en écoute
  }

  void setUserInfo(String name, String image) {
    username = name;
    profileImage = image;
    _saveUserInfo();
    notifyListeners();
  }

  void setStatus(AuthStatus authStatus) {
    status = authStatus;
  }

  AuthStatus getStatus() {
    return status;
  }

  Future<void> _saveAnilistAuthResponse() async {
    await secureStorage.write(
        key: 'anilist_auth_response',
        value: json.encode(anilistAuthResponse?.toJson()));
  }

  Future<void> _saveUserInfo() async {
    await secureStorage.write(key: 'anilist_username', value: username ?? '');
    await secureStorage.write(
        key: 'anilist_profile_image', value: profileImage ?? '');
  }

  Future<void> loadUserInfo() async {
    username = await secureStorage.read(key: 'anilist_username');
    profileImage = await secureStorage.read(key: 'anilist_profile_image');
    notifyListeners(); // Notifiez les widgets en écoute
  }

  Future<void> loadFromPreferences() async {
    final anilistAuthResponseString =
        await secureStorage.read(key: 'anilist_auth_response');
    if (anilistAuthResponseString != null) {
      anilistAuthResponse =
          AnilistAuthResponse.fromJson(json.decode(anilistAuthResponseString));
      username = await secureStorage.read(key: 'anilist_username');
      profileImage = await secureStorage.read(key: 'anilist_profile_image');
      status = AuthStatus.AUTHENTICATED;
      notifyListeners(); // Notifiez les widgets en écoute
    }
  }

  void clear() {
    anilistAuthResponse = null;
    username = null;
    profileImage = null;
    status = AuthStatus.UNAUTHENTICATED;
    AccountManager().clear();
    _clearPreferences();
    notifyListeners(); // Notifiez les widgets en écoute
  }

  Future<void> _clearPreferences() async {
    await secureStorage.delete(key: 'anilist_auth_response');
    await secureStorage.delete(key: 'anilist_username');
    await secureStorage.delete(key: 'anilist_profile_image');
  }
}
