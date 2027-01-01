<div align="center">

<img src="assets/images/mwl-black-bg.png" alt="MyWatchList" title="MyWatchList" width="90"/>

# MyWatchList

[![Flutter](https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=fff&style=flat)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-0175C2?logo=dart&logoColor=fff&style=flat)](https://dart.dev)
[![Android](https://img.shields.io/badge/Android-3DDC84?logo=android&logoColor=fff&style=flat)](https://developer.android.com)
[![License: MIT](https://img.shields.io/badge/License-MIT-F7DF1E?style=flat)](LICENSE)

[![MyAnimeList](https://img.shields.io/badge/MyAnimeList-2E51A2?logo=myanimelist&logoColor=fff&style=flat)](https://myanimelist.net/apiconfig/references/api/v2)
[![AniList](https://img.shields.io/badge/AniList-02A9FF?logo=anilist&logoColor=fff&style=flat)](https://docs.anilist.co)
[![Kitsu](https://img.shields.io/badge/Kitsu-FD755C?logo=kitsu&logoColor=fff&style=flat)](https://kitsu.docs.apiary.io)
[![Simkl](https://img.shields.io/badge/Simkl-0B0F10?style=flat)](https://simkl.docs.apiary.io)
[![Jikan](https://img.shields.io/badge/Jikan-2E51A2?style=flat)](https://jikan.moe)

[![Discord](https://img.shields.io/discord/1575766269708337193?logo=discord&logoColor=fff&label=Discord&labelColor=333&color=5865F2&style=flat)](https://discord.gg/5fzwYWYdS5)
[![Downloads](https://img.shields.io/github/downloads/goddivor/mywatchlist/total?logo=github&logoColor=fff&label=Downloads&labelColor=333&color=3FB950&style=flat)](https://github.com/goddivor/mywatchlist/releases)
[![Stars](https://img.shields.io/github/stars/goddivor/mywatchlist?logo=github&logoColor=fff&label=Stars&labelColor=333&color=E3B341&style=flat)](https://github.com/goddivor/mywatchlist/stargazers)

A **Flutter** client for **MyAnimeList**, **AniList**, **Kitsu**, and **Simkl** in one app, inspired by [DailyAL](https://github.com/JICA98/DailyAL).
Browse anime, manga, movies, and series, keep your lists up to date, follow your friends, and talk with
the community through forums, clubs, and private messages.

</div>

## 🎖️ Features

- **Four trackers in one app**: MyAnimeList, AniList, Kitsu, and Simkl, each with its own screens, plus Jikan for fast MyAnimeList data. Switching account switches the whole app.
- **Anime, manga, movies, and series**: seasonal and upcoming titles, top rankings, all-time favorites, synopses, related titles, recommendations, reviews, and statistics.
- **Your lists**: update a title in a few taps, sort and filter by title, score, start date, or update date, and change, add, or remove several titles at once.
- **Your status everywhere**: every card shows whether a title is in your list, with your status and score, including on other users' lists, with a filter to compare both lists.
- **Relation graph**: a whole franchise drawn as a graph, in release order or from the selected title, saved to the gallery or shared as an image.
- **Private messages like a chat app**: one conversation per person, messages that show at once with delivery ticks, pictures, and nothing lost when a send fails.
- **Notifications**: airing episodes of the anime in your lists, MyAnimeList notifications, new messages, and the titles your friends started, completed, or dropped.
- **Community**: forums, clubs, profiles with badges and statistics charts, and studio pages.
- **Advanced search**: search from the search bar with `@` and `#`, with cached results for fast loading.
- **Themes**: four seasonal dark themes (Spring, Summer, Autumn, and Winter), with more to come.

## 📸 Screenshots

One app, four trackers: each connected account works as its own app, with its own screens and data.

<div align="center">

**Every tracker in one app**

| Switch account | MyAnimeList home | MyAnimeList profile |
| :---: | :---: | :---: |
| <img src="docs/screenshots/switcher.jpg" alt="The account switcher with MyAnimeList, AniList, Kitsu and Simkl" width="250"/> | <img src="docs/screenshots/mal-home.jpg" alt="MyAnimeList home page" width="250"/> | <img src="docs/screenshots/mal-profile.jpg" alt="A MyAnimeList profile with an animated avatar frame and a banner" width="250"/> |

**MyAnimeList**

| Anime details | My list |
| :---: | :---: |
| <img src="docs/screenshots/anime-detail.jpg" alt="Anime details page" width="250"/> | <img src="docs/screenshots/my-list.jpg" alt="My list as a grid" width="250"/> |

**AniList**

| Profile | Anime list |
| :---: | :---: |
| <img src="docs/screenshots/anilist-profile.jpg" alt="An AniList profile with its stats" width="250"/> | <img src="docs/screenshots/anilist-list.jpg" alt="The AniList anime list with progress bars" width="250"/> |

**Kitsu**

| Library | Profile |
| :---: | :---: |
| <img src="docs/screenshots/kitsu-library.jpg" alt="The Kitsu library" width="250"/> | <img src="docs/screenshots/kitsu-profile.jpg" alt="A Kitsu profile with its stats" width="250"/> |

**Simkl**: TV shows and movies too

| TV shows | Show page |
| :---: | :---: |
| <img src="docs/screenshots/simkl-home.jpg" alt="Simkl TV shows: up next and trending" width="250"/> | <img src="docs/screenshots/simkl-title.jpg" alt="The Simkl page of Hannibal" width="250"/> |

**Messages and more**

| Conversations | A conversation | Voice actor collage |
| :---: | :---: | :---: |
| <img src="docs/screenshots/messages-list.jpg" alt="MyAnimeList conversations, names blurred" width="250"/> | <img src="docs/screenshots/messages-chat.jpg" alt="A MyAnimeList conversation shown as a chat" width="250"/> | <img src="docs/screenshots/voice-actor-collage.jpg" alt="Every character of a voice actor around her picture" width="250"/> |

| Relation graph |
| :---: |
| <img src="docs/screenshots/relation-graph.jpg" alt="The relation graph of the Monogatari franchise" width="250"/> |

</div>

## 📚 Documentation

- [MAL anime page: data sources and network requests](docs/anime-detail-data-sources.md): every request the anime page makes, the section behind it, the source tried first and its fallbacks (MAL API, MAL website, Tenrai, jikan-edge, the meta server, the airing schedule).
- [Simkl tracker: data sources and network requests](docs/simkl-data-sources.md): every request of the Simkl app (home, list and writes, title page, episodes, Watch order, search, explore, calendar, profile), its cache and its fallback (Simkl API, Simkl CDN, simkl.com, TMDB through the meta server).
- [AniList tracker: data sources and network requests](docs/anilist-data-sources.md): every request of the AniList app (home, list and edits, title page, watch order, search, explore, profile), its cache on the device and the rate limit it follows (AniList GraphQL, the meta server for logos).
- [Kitsu tracker: data sources and network requests](docs/kitsu-data-sources.md): every request of the Kitsu app (home, list and edits, title page, watch order, search, explore, profile, social), its cache on the device and the gaps of Kitsu's API (Kitsu GraphQL and JSON:API only).

## 🤝 Contributing

Issues and pull requests are welcome. Please do not suggest another state management solution: the
project keeps its Provider and BLoC setup.
