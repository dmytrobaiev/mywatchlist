import 'package:flutter/material.dart';
import 'package:mywatchlist/screens/Kitsu/person/kitsu_character_screen.dart';
import 'package:mywatchlist/screens/Kitsu/person/kitsu_company_screen.dart';
import 'package:mywatchlist/screens/Kitsu/person/kitsu_person_screen.dart';
import 'package:mywatchlist/utils/app_routes.dart';

/// Opens the Kitsu character [id] (MyAnimeList's character page, fed by Kitsu).
Future<void> openKitsuCharacter(BuildContext context, String id) =>
    AppRoutes.push<void>(context, KitsuCharacterScreen(characterId: id));

/// Opens the Kitsu person (voice actor, staff) [id] (MyAnimeList's person page, fed by Kitsu).
Future<void> openKitsuPerson(BuildContext context, String id) =>
    AppRoutes.push<void>(context, KitsuPersonScreen(personId: id));

/// Opens the Kitsu company (studio, producer, licensor, magazine) [id] with its titles.
Future<void> openKitsuCompany(BuildContext context, String id) =>
    AppRoutes.push<void>(context, KitsuCompanyScreen(companyId: id));
