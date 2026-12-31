# Fiche anime MAL : sources de données et appels réseau

État de la branche `feat/pr557-restore` (PR #557 et ses corrections), le 31 décembre 2026.
Ce document liste chaque appel fait par la fiche d'un anime avec un compte MyAnimeList, la
section qui le déclenche, et la source de secours quand la première échoue.

## 1. Les sources

| Source | Adresse | Ce qu'elle fournit à la fiche |
|---|---|---|
| **API MAL** (officielle, v2) | `api.myanimelist.net/v2` | Détails du titre (synopsis, en-tête, genres, images, recommandations, relations directes, infos), ton entrée de liste ; parcours de la franchise pour Watch order et le graphe |
| **Site MAL** (scraping) | `myanimelist.net`, lu par `mwl-api` dans l'app | Page du titre (personnages, staff, adaptations, Interest Stacks, liens officiels, bande-annonce), page des clubs, secours des épisodes, statistiques, critiques, sujets de forum et articles |
| **Session web MAL** | `myanimelist.net` avec tes cookies | Activité de tes amis (User Updates > Friends) |
| **Tenrai** | `api.tenrai.org/v1` | Source principale du catalogue : vidéos, épisodes (titres, dates, synopsis), critiques, actualités, sujets de forum d'épisode, articles, statistiques ; secours pour la page MAL |
| **jikan-edge** (tiers) | `jikan.lucashdo.com/v1` | Secours de Tenrai quand Tenrai est en panne confirmée ; source unique pour `/userupdates` et les forums hors épisodes |
| **meta.mywatchlist** (notre serveur) | `meta.mywatchlist.goddivor.dev` | `/art` : logos et bannière (TMDB, TheTVDB, Cinemeta) ; `/themes` : openings et endings (AnimeThemes, pochettes Deezer et iTunes) ; `/episodes` : vignettes, titres et résumés d'épisodes (TMDB, Cinemeta) |
| **Calendrier de diffusion** | `mwl-api` (LiveChart) + AniList GraphQL | Compte à rebours du prochain épisode, liens de streaming de la saison (une requête par session, partagée avec l'accueil) |

## 2. Ce qui part à l'ouverture de la fiche

```mermaid
flowchart TD
    open([Ouverture de la fiche]) --> kept{Copie gardée<br/>dans la session ?}
    kept -- oui --> entry[API MAL : ton entrée de liste seule]
    kept -- non --> details[API MAL : détails du titre]
    entry -- l'entrée a changé --> details

    open --> page[Site MAL : page du titre]
    page -- réussite --> pageok[Personnages · Staff · Adaptations ·<br/>Interest Stacks · Liens · Bande-annonce]
    page -- pas de distribution --> supp1[Tenrai : supplément<br/>/full + /characters + /staff]
    page -- pas d'Interest Stacks --> st1[Tenrai : /stacks]
    page -- échec --> supp2[Tenrai : supplément] & st2[Tenrai : /stacks]

    open --> videos[Tenrai : /videos]
    videos -- échec --> trailer[Bande-annonce de la page MAL]
    open --> art[meta : /art → logos, bannière]
    open --> themes[meta : /themes → openings, endings]
    open --> featured[Tenrai : /articles]
    featured -- échec --> featmal[Site MAL : articles]
    open --> sched[Calendrier : saison LiveChart + AniList<br/>compte à rebours, liens de streaming]
```

## 3. Ce qui part quand une section apparaît à l'écran

Les sections sont construites à la demande : leur requête ne part que lorsqu'elles arrivent
près de l'écran. Une section masquée (réglages) n'est jamais construite, donc jamais demandée.

```mermaid
flowchart LR
    subgraph Sans_requete[Aucune requête en plus]
      syn[Synopsis] & rel[Related] & rec[Recommendations] & pic[Pictures] & info[More Info]
      cha[Characters] & sta[Staff] & ada[Adaptations] & stk[Interest Stacks] & media[Media]
    end
    syn -. API MAL .-> d((Détails MAL))
    rel -. API MAL .-> d
    rec -. API MAL .-> d
    pic -. API MAL .-> d
    info -. API MAL .-> d
    cha -. scraping .-> p((Page MAL))
    sta -. scraping .-> p
    ada -. scraping .-> p
    stk -. scraping .-> p
    media -. Tenrai .-> v((/videos))

    ep[Episodes] --> te[Tenrai : /episodes] -- échec --> me[Site MAL : tableau des épisodes]
    ep --> mep[meta : /episodes]
    rv[Reviews] --> tr[Tenrai : /reviews] -- échec --> mr[Site MAL : critiques] -- échec --> jr[jikan-edge]
    nw[News] --> tn[Tenrai : /news] -- échec --> jn[jikan-edge]
    fo[Forums] --> tf[Tenrai/jikan-edge : /forum] -- lent ou échec --> mf[Site MAL : forum du titre]
    cl[Clubs] --> mc[Site MAL : /_/clubs]
    uu[User Updates] --> fr[Session MAL : amis]
    uu --> ju[jikan-edge : /userupdates]
    ss[Stats + Score Stats] --> ts[Tenrai : /statistics] -- lent ou échec --> ms[Site MAL : page stats]
```

Les flèches « lent ou échec » sont des courses : la source de secours ne démarre que si la
première n'a pas répondu au bout de 3 secondes (budget total : 12 secondes).

## 4. Tableau section par section

| Section | Données | Appel | Secours |
|---|---|---|---|
| En-tête (titre, score, rang, infos) | Détails | API MAL (1, à l'ouverture) | Copie gardée dans la session |
| En-tête (logo, bannière) | Art | meta `/art` (1) | Affiche du titre |
| Bouton de statut, édition | Ton entrée | Comprise dans les détails ; vérifiée seule si copie gardée | Aucun |
| Synopsis | Détails | Aucun (déjà chargés) | Aucun |
| Media : vidéos | Vidéos | Tenrai `/videos` (1) | Bande-annonce de la page MAL |
| Media : openings, endings | Thèmes | meta `/themes` (1) | Aucun |
| Media : plateformes | Liens | Page MAL + calendrier (déjà chargés) | Aucun |
| Related | Relations directes | Aucun (détails MAL) | Tenrai `/relations` si MAL n'en donne aucune |
| Adaptations | Adaptations | Aucun (page MAL) | Supplément Tenrai |
| Episodes | Liste, synopsis | Tenrai `/episodes` (1) + meta `/episodes` (1) | Site MAL (tableau) |
| Reviews | Critiques | Tenrai `/reviews` (1) | Site MAL, puis jikan-edge |
| Recommendations | Recommandations | Aucun (détails MAL) | Aucun |
| Interest Stacks | Piles | Aucun (page MAL) | Tenrai `/stacks` |
| Characters, Staff | Distribution | Aucun (page MAL) | Supplément Tenrai |
| Forums | Sujets | `/forum` (1) | Site MAL |
| Clubs | Clubs | Site MAL `/_/clubs` (1) | Aucun |
| Pictures | Images | Aucun (détails MAL) | Aucun |
| News | Actualités | Tenrai `/news` (1) | jikan-edge |
| Featured Articles | Articles | Tenrai `/articles` (1, partagé avec l'ouverture) | Site MAL |
| User Updates | Activité | Session MAL (amis) ou jikan-edge `/userupdates` (1 selon l'onglet) | Aucun |
| Stats, Score Stats | Statistiques | Tenrai `/statistics` (1, partagé entre les deux sections) | Site MAL (page stats) |
| More Info | Infos | Aucun (détails MAL) | Aucun |

## 5. Combien d'appels

Cas courant (compte MAL, Tenrai et MAL en bonne santé, première ouverture du titre) :

| Moment | Appels |
|---|---|
| À l'ouverture | API MAL détails 1 · page MAL 1 · Tenrai `/videos` 1 · meta `/art` 1 · meta `/themes` 1 · Tenrai `/articles` 1 · calendrier 0 à 2 (une fois par session) → **6 à 8** |
| En faisant défiler toute la fiche | Episodes 2 · Reviews 1 · Forums 1 · News 1 · Clubs 1 · User Updates 1 · Stats 1 → **8** |
| **Total, fiche entière** | **14 à 16** |
| Fiche rouverte dans la session | **1** (ton entrée de liste) ; le reste vient de la mémoire |
| Watch order | API MAL : un appel par titre de la franchise (5 à la fois, gardés 3 jours) |
| Graphe des relations après Watch order | **0** : il reprend les réponses de Watch order |

### Doublons supprimés pendant la reprise de la PR

| Avant | Maintenant |
|---|---|
| Page MAL **et** Tenrai `/full` + `/characters` + `/staff` en parallèle pour les mêmes listes | Page MAL seule ; Tenrai seulement si la page échoue ou n'a pas de distribution (**−3 appels**) |
| Tenrai `/stacks` alors que la page MAL contient les Interest Stacks avec leurs couvertures | Tenrai `/stacks` seulement si la page n'en a pas (**−1**) |
| Tenrai `/relations` alors que les détails MAL contiennent déjà toutes les relations | Détails MAL ; Tenrai seulement si MAL n'en donne aucune (**−1**) |
| Graphe : nouveau parcours complet de la franchise après Watch order | Réutilise les réponses de Watch order (**−N**, N = taille de la franchise) |
| Synopsis d'épisode lu sur la page de l'épisode (scraping) | Fourni par Tenrai avec la liste des épisodes ; le scraping n'est plus appelé |

## 6. Bascule Tenrai → jikan-edge

```mermaid
flowchart LR
    req[Requête catalogue] --> active{Source active}
    active -- Tenrai --> t[Tenrai]
    t -- réponse --> ok([Affichage])
    t -- erreur sur cette requête --> j1[jikan-edge pour cette requête seulement]
    t -- erreur --> probe{Sonde Tenrai<br/>/genres/anime}
    probe -- Tenrai répond --> keep[Tenrai reste la source]
    probe -- Tenrai en panne --> mute[Tenrai coupé :<br/>jikan-edge devient la source]
    active -- jikan-edge --> j2[jikan-edge]
    j2 -- panne réseau --> t2[Tenrai, s'il n'est pas coupé]
```
