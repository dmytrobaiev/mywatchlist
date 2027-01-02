import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_actions.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_people_service.dart';

// Trimmed from real anonymous answers of graphql.anilist.co (2026-10-29).
const _media = {
  'id': 1,
  'type': 'ANIME',
  'format': 'TV',
  'status': 'FINISHED',
  'seasonYear': 1998,
  'startDate': {'year': 1998},
  'title': {'userPreferred': 'Cowboy Bebop'},
  'coverImage': {'large': null},
  'mediaListEntry': {'status': 'COMPLETED'},
};

const _manga = {
  'id': 30,
  'type': 'MANGA',
  'format': 'MANGA',
  'status': 'FINISHED',
  'seasonYear': null,
  'startDate': {'year': 1997},
  'title': {'userPreferred': 'Shooting Star Bebop'},
  'coverImage': {'large': null},
  'mediaListEntry': null,
};

const _undated = {
  'id': 2,
  'type': 'ANIME',
  'format': 'TV',
  'seasonYear': null,
  'startDate': {'year': null},
  'title': {'userPreferred': 'Upcoming'},
  'coverImage': {'large': null},
  'mediaListEntry': null,
};

const _actor = {
  'id': 95011,
  'name': {'userPreferred': 'Koichi Yamadera', 'full': 'Koichi Yamadera', 'native': null},
  'image': {'medium': null},
  'languageV2': 'Japanese',
};

const _character = {
  'id': 1,
  'name': {
    'userPreferred': 'Spike Spiegel',
    'full': 'Spike Spiegel',
    'native': 'スパイク・スピーゲル',
    'alternative': ['Spike'],
    'alternativeSpoiler': ['Fearless'],
  },
  'image': {'large': null},
  'description': '<p><strong>Height:</strong> 185 cm<br>\n'
      "<strong>Status:</strong> <span class='markdown_spoiler'><span>Unknown</span></span></p>\n"
      '<p>A bounty hunter.</p>',
  'gender': 'Male',
  'age': '27',
  'bloodType': 'O',
  'dateOfBirth': {'year': null, 'month': 6, 'day': 26},
  'favourites': 1234,
  'isFavourite': false,
};

const _staff = {
  'id': 95011,
  'name': {'userPreferred': 'Koichi Yamadera', 'native': '山寺宏一'},
  'languageV2': 'Japanese',
  'image': {'large': null},
  'description': null,
  'primaryOccupations': ['Voice Actor'],
  'gender': 'Male',
  'age': 63,
  'dateOfBirth': {'year': 1961, 'month': 6, 'day': 17},
  'dateOfDeath': {'year': null, 'month': null, 'day': null},
  'yearsActive': [1984],
  'homeTown': 'Sendai',
  'favourites': 900,
  'isFavourite': true,
};

const _voice = {
  'pageInfo': {'hasNextPage': true},
  'edges': [
    {
      'characterRole': 'MAIN',
      'node': _media,
      'characters': [
        {
          'id': 1,
          'name': {'userPreferred': 'Spike Spiegel'},
          'image': {'medium': null},
        },
      ],
    },
  ],
};

const _production = {
  'pageInfo': {'hasNextPage': false},
  'edges': [
    {'staffRole': 'Director', 'node': _media},
    {'staffRole': 'Script', 'node': _media},
  ],
};

const _appearances = {
  'pageInfo': {'hasNextPage': false},
  'edges': [
    {
      'characterRole': 'MAIN',
      'node': _media,
      'voiceActors': [_actor],
    },
  ],
};

const _works = {
  'pageInfo': {'hasNextPage': false},
  'edges': [
    {'isMainStudio': true, 'node': _undated},
    {'isMainStudio': false, 'node': _media},
  ],
};

Map<String, dynamic> _studio(Object? id) =>
    {'id': id, 'name': 'Sunrise', 'isAnimationStudio': true, 'favourites': 500, 'isFavourite': false};

/// The fake AniList answer of [body] (a GraphQL request of the people service).
Map<String, dynamic> peopleAnswer(Map<String, dynamic> body) {
  final q = body['query'] as String;
  final v = body['variables'] as Map<String, dynamic>? ?? {};
  if (q.contains('Media(id')) {
    if (q.contains('characters(')) {
      return {
        'Media': {
          'characters': {
            'pageInfo': {'hasNextPage': false},
            'edges': [
              {
                'role': 'MAIN',
                'node': {
                  'id': 1,
                  'name': {'userPreferred': 'Spike Spiegel'},
                  'image': {'medium': null},
                  'favourites': 40000,
                },
                'voiceActors': [_actor],
              },
            ],
          },
        },
      };
    }
    return {
      'Media': {
        'staff': {
          'pageInfo': {'hasNextPage': false},
          'edges': [
            {'role': 'Director', 'node': _actor},
            {'role': 'Sound Director', 'node': _actor},
            {
              'role': 'Original Creator',
              'node': {
                'id': 5,
                'name': {'userPreferred': 'Hajime Yatate'},
                'image': {'medium': null},
              },
            },
          ],
        },
      },
    };
  }
  if (q.contains('Character(id')) {
    if (q.contains('anime: media(')) {
      return {
        'Character': {
          ..._character,
          'anime': _appearances,
          'manga': {
            'pageInfo': {'hasNextPage': false},
            'edges': [
              {'characterRole': 'SUPPORTING', 'node': _manga},
            ],
          },
        },
      };
    }
    if (q.contains('media(')) return {'Character': {'media': _appearances}};
    return {'Character': _character};
  }
  if (q.contains('Staff(id')) {
    if (q.contains('voice: characterMedia')) {
      return {
        'Staff': {..._staff, 'voice': _voice, 'production': _production},
      };
    }
    if (q.contains('characterMedia')) return {'Staff': {'characterMedia': _voice}};
    if (q.contains('staffMedia')) return {'Staff': {'staffMedia': _production}};
    return {'Staff': _staff};
  }
  if (q.contains('Studio(id')) {
    if (q.contains('works: media(')) return {'Studio': {..._studio(v['id']), 'works': _works}};
    if (q.contains('media(')) return {'Studio': {'media': _works}};
    return {'Studio': _studio(v['id'])};
  }
  if (q.contains('ToggleFavourite')) return {'ToggleFavourite': {'__typename': 'Favourites'}};
  if (q.contains('Page(')) {
    return {
      'Page': {
        'pageInfo': {'hasNextPage': true},
        'characters': [
          {
            'id': 7,
            'name': {'userPreferred': 'Kuririn'},
            'image': {'medium': null},
            'favourites': 5000,
          },
        ],
        'staff': [
          {
            'id': 8,
            'name': {'userPreferred': 'Someone'},
            'image': {'medium': null},
            'favourites': 20,
          },
        ],
      },
    };
  }
  throw StateError('Unexpected query: $q');
}

http.Response _reply(Map<String, dynamic> decoded) => http.Response(
      jsonEncode({'data': peopleAnswer(decoded)}),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

/// A people service over [peopleAnswer]; [reads] and [writes] collect the requests.
AnilistPeopleService fakePeopleService({
  bool signedIn = false,
  List<Map<String, dynamic>>? reads,
  List<Map<String, dynamic>>? writes,
}) {
  final client = AnilistGraphql(
    sender: (body, {required auth}) async {
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      reads?.add(decoded);
      return _reply(decoded);
    },
    mutationSender: (body, {required auth}) async {
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      writes?.add(decoded);
      return _reply(decoded);
    },
  );
  return AnilistPeopleService(client: client, actions: AnilistActions(client: client), signedIn: signedIn);
}

Widget peopleApp(Widget home) => MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      locale: const Locale('en'),
      home: home,
    );
