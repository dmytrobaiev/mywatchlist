use std::collections::{HashMap, HashSet, VecDeque};
use std::error::Error;
use std::fmt::Write as _;
use std::future::Future;

use chrono::{DateTime, Utc};
use futures::{stream, StreamExt};
use sha2::{Digest, Sha256};

use crate::config::Config;
use crate::model::{
    Anime, AnimeLink, AnimeQuery, ApiError, Edge, RelatedAnime, RelationType, ReviewResponse,
    ReviewResponseData,
};
use crate::model_dto::{ContentGraphDTO, ContentNodeDTO};

const REVIEW_SYSTEM: &str = r#"You are an anime/manga review critic. Go through all the user reviews and provide a concise review under 500 words. Pros and cons are optional, with at least one item total and at most 3 items each, along with a final verdict. Do not hallucinate and do not contradict yourself in pros/cons. Respond with valid JSON only (no markdown code fences) in the exact format: {"data":{"pros":[{"title":"...","description":"..."}],"cons":[{"title":"...","description":"..."}],"verdict":"..."}}"#;

pub(crate) const MAX_GRAPH_NODES: usize = 120;
const GRAPH_FETCH_CONCURRENCY: usize = 5;
const ANIME_CACHE_TTL_SECS: i64 = 60 * 60 * 24;

pub struct AnimeService {
    pub config: Config,
    pub mal_api: crate::mal_api::MalAPI,
    pub cache_service: crate::cache_service::CacheService,
    pub ai_service: crate::llm_client::LLMClient,
    pub anime_link_service: crate::anime_link_service::AnimeLinkService,
}

impl AnimeService {
    pub async fn get_related_anime(
        &self,
        id: i64,
    ) -> Result<ContentGraphDTO, Box<dyn Error + Send + Sync>> {
        build_related_anime_graph(id, MAX_GRAPH_NODES, |anime_id, from_cache| async move {
            self.get_anime_by_id(anime_id, from_cache).await
        })
        .await
    }

    async fn get_anime_by_id(
        &self,
        id: i64,
        from_cache: bool,
    ) -> Result<Anime, Box<dyn Error + Send + Sync>> {
        let now = chrono::Utc::now();
        let result: Option<Anime> = if from_cache {
            self.cache_service
                .get_cache_by_id("anime", id.to_string())
                .await
        } else {
            None
        };

        if let Some(anime) = result {
            let then = chrono::Utc::now();
            self.log_anime(&anime, "Cache hit", then, now);
            Ok(anime)
        } else {
            println!(
                "{}: Cache miss anime: {}",
                now.format("%d/%m/%Y %H:%M:%S"),
                id
            );
            let anime = self.mal_api.get_anime_details(id).await?;

            self.cache_service
                .set_cache_by_id("anime", id.to_string(), &anime, Some(ANIME_CACHE_TTL_SECS))
                .await;
            let then = chrono::Utc::now();
            self.log_anime(&anime, "Saved", then, now);
            Ok(anime)
        }
    }

    fn log_anime(&self, anime: &Anime, hit_or_miss: &str, then: DateTime<Utc>, now: DateTime<Utc>) {
        println!(
            "{}: {} anime: {} and {} in {}ms",
            then.format("%d/%m/%Y %H:%M:%S"),
            hit_or_miss,
            anime.id,
            anime.title,
            then.timestamp_millis() - now.timestamp_millis()
        );
    }

    pub fn hash_str(&self, s: &str) -> String {
        sha256_hex(s)
    }

    pub async fn summarize_review(
        &self,
        reviews: &str,
    ) -> Result<ReviewResponse, Box<dyn Error + Send + Sync>> {
        println!("Summarizing review {}", reviews.len());

        let hash_str = self.hash_str(reviews);

        println!("Using hash_key: {}", hash_str);

        let cached_review: Option<ReviewResponse> = self
            .cache_service
            .get_cache_by_id("reviews", hash_str.clone())
            .await;

        if let Some(review) = cached_review {
            return Ok(review);
        }

        println!("Cache miss for {}", hash_str);
        let json_str = self.ai_service.talk(REVIEW_SYSTEM, reviews).await?;
        let review_response = parse_review_response(&json_str)?;

        self.cache_service
            .set_cache_by_id("reviews", hash_str, &review_response, Some(3600 * 24 * 30))
            .await;
        Ok(review_response)
    }

    pub async fn get_anime(
        &self,
        query: AnimeQuery,
    ) -> Result<Vec<HashMap<String, String>>, ApiError> {
        let link = if query.query.is_some() {
            self.get_anime_by_query(&query).await?
        } else if let Some(ref mal_id) = query.mal_id {
            self.get_anime_by_mal_id(mal_id).await
        } else {
            self.get_all_anime(&query).await
        };
        Ok(create_map_using_fields(link, &query.fields))
    }

    async fn get_all_anime(&self, query: &AnimeQuery) -> Vec<AnimeLink> {
        self.anime_link_service.get_all_anime(query).await
    }

    async fn get_anime_by_mal_id(&self, mal_id: &str) -> Vec<AnimeLink> {
        let anime_link = self.anime_link_service.get_link_by_id(mal_id).await;
        vec![anime_link]
    }

    async fn get_anime_by_query(&self, query: &AnimeQuery) -> Result<Vec<AnimeLink>, ApiError> {
        self.anime_link_service.search(query).await
    }
}

pub(crate) fn sha256_hex(input: &str) -> String {
    let digest = Sha256::digest(input.as_bytes());
    let mut hex = String::with_capacity(digest.len() * 2);
    for byte in digest {
        let _ = write!(&mut hex, "{:02x}", byte);
    }
    hex
}

pub(crate) fn strip_markdown_json_fences(raw: &str) -> &str {
    let trimmed = raw.trim();
    if let Some(rest) = trimmed.strip_prefix("```") {
        let rest = rest.trim_start();
        let rest = if let Some(newline_idx) = rest.find('\n') {
            let first_line = &rest[..newline_idx];
            if !first_line.contains('{') && !first_line.contains('[') {
                &rest[newline_idx + 1..]
            } else {
                rest
            }
        } else if let Some(stripped) = rest
            .strip_prefix("json")
            .or_else(|| rest.strip_prefix("JSON"))
        {
            stripped
        } else {
            rest
        };
        let rest = rest.trim();
        let rest = rest.strip_suffix("```").unwrap_or(rest);
        rest.trim()
    } else {
        trimmed
    }
}

pub(crate) fn parse_review_response(raw: &str) -> Result<ReviewResponse, serde_json::Error> {
    let cleaned = strip_markdown_json_fences(raw);
    let review_response_data: ReviewResponseData = serde_json::from_str(cleaned)?;
    Ok(review_response_data.data)
}

pub(crate) fn valid_relation(relation_type: &RelationType, include_others: bool) -> bool {
    match relation_type {
        RelationType::AlternativeSetting
        | RelationType::Sequel
        | RelationType::Prequel
        | RelationType::AlternativeVersion
        | RelationType::SideStory
        | RelationType::ParentStory
        | RelationType::Summary
        | RelationType::FullStory
        | RelationType::SpinOff => true,
        RelationType::Character | RelationType::Unknown => false,
        RelationType::Other => include_others,
    }
}

fn extract_valid_edges(
    source_id: i64,
    related_anime: Option<&[RelatedAnime]>,
    include_others: bool,
) -> Vec<Edge> {
    let Some(related) = related_anime else {
        return Vec::new();
    };
    related
        .iter()
        .filter(|ra| ra.node.id != source_id && valid_relation(&ra.relation_type, include_others))
        .map(|ra| Edge {
            source: source_id,
            target: ra.node.id,
            relation_type: ra.relation_type.clone(),
        })
        .collect()
}

/// Iterative bounded BFS for related anime.
///
/// - Fetches at most `max_nodes` nodes (default 120).
/// - Preserves sibling and back edges between all fetched nodes.
/// - Drops any dangling edges whose source or target failed to fetch or exceeded the node cap.
pub(crate) async fn build_related_anime_graph<F, Fut>(
    root_id: i64,
    max_nodes: usize,
    fetch: F,
) -> Result<ContentGraphDTO, Box<dyn Error + Send + Sync>>
where
    F: Fn(i64, bool) -> Fut,
    Fut: Future<Output = Result<Anime, Box<dyn Error + Send + Sync>>>,
{
    if max_nodes == 0 {
        return Ok(ContentGraphDTO {
            nodes: HashSet::new(),
            edges: Vec::new(),
        });
    }

    let root = fetch(root_id, false).await?;
    let mut nodes: HashSet<ContentNodeDTO> = HashSet::new();
    let mut present_ids: HashSet<i64> = HashSet::new();
    let mut seen_ids: HashSet<i64> = HashSet::new();
    let mut queue: VecDeque<i64> = VecDeque::new();
    let mut candidate_edges: Vec<Edge> = Vec::new();

    seen_ids.insert(root_id);
    seen_ids.insert(root.id);
    present_ids.insert(root.id);

    for edge in extract_valid_edges(root.id, root.related_anime.as_deref(), true) {
        if seen_ids.insert(edge.target) {
            queue.push_back(edge.target);
        }
        candidate_edges.push(edge);
    }
    nodes.insert(root.into());

    while !queue.is_empty() && nodes.len() < max_nodes {
        let remaining = max_nodes - nodes.len();
        let mut batch = Vec::with_capacity(remaining.min(queue.len()));
        while batch.len() < remaining {
            match queue.pop_front() {
                Some(next_id) => batch.push(next_id),
                None => break,
            }
        }

        let results: Vec<_> = stream::iter(batch)
            .map(|id| {
                let fut = fetch(id, true);
                async move { (id, fut.await) }
            })
            .buffered(GRAPH_FETCH_CONCURRENCY)
            .collect()
            .await;

        for (id, result) in results {
            match result {
                Ok(anime) => {
                    if nodes.len() >= max_nodes {
                        break;
                    }
                    let anime_id = anime.id;
                    present_ids.insert(anime_id);
                    for edge in extract_valid_edges(anime_id, anime.related_anime.as_deref(), false)
                    {
                        if seen_ids.insert(edge.target) {
                            queue.push_back(edge.target);
                        }
                        candidate_edges.push(edge);
                    }
                    nodes.insert(anime.into());
                }
                Err(e) => {
                    eprintln!("Failed to get anime {}: {}", id, e);
                }
            }
        }
    }

    let mut dedup_edges: HashSet<Edge> = HashSet::new();
    let edges = candidate_edges
        .into_iter()
        .filter(|edge| present_ids.contains(&edge.source) && present_ids.contains(&edge.target))
        .filter(|edge| dedup_edges.insert(edge.clone()))
        .map(Into::into)
        .collect();

    Ok(ContentGraphDTO { nodes, edges })
}

fn create_map_using_fields(
    link: Vec<AnimeLink>,
    fields: &[String],
) -> Vec<HashMap<String, String>> {
    let mut map: Vec<HashMap<String, String>> = Vec::new();
    for anime in &link {
        let mut hash_map: HashMap<String, String> = HashMap::new();
        for field in fields.iter() {
            match field.as_str() {
                "title" => {
                    if let Some(ref title) = anime.title {
                        hash_map.insert("title".to_string(), title.clone());
                    }
                }
                "malId" => {
                    if let Some(ref mal_id) = anime.mal_id {
                        hash_map.insert("malId".to_string(), mal_id.clone());
                    }
                }
                "anilistId" => {
                    if let Some(ref anilist_id) = anime.anilist_id {
                        hash_map.insert("anilistId".to_string(), anilist_id.clone());
                    }
                }
                "kitsuId" => {
                    if let Some(ref kitsu_id) = anime.kitsu_id {
                        hash_map.insert("kitsuId".to_string(), kitsu_id.clone());
                    }
                }
                "animePlanet" => {
                    if let Some(ref anime_planet) = anime.anime_planet {
                        hash_map.insert("animePlanet".to_string(), anime_planet.clone());
                    }
                }
                "picture" => {
                    if let Some(ref picture) = anime.picture {
                        hash_map.insert("picture".to_string(), picture.clone());
                    }
                }
                "synonyms" => {
                    if let Some(ref synonyms) = anime.synonyms {
                        hash_map.insert("synonyms".to_string(), synonyms.join(","));
                    }
                }
                "year" => {
                    if let Some(ref year) = anime.year {
                        hash_map.insert("year".to_string(), year.clone());
                    }
                }
                "mean" => {
                    hash_map.insert("mean".to_string(), anime.mean.to_string());
                }
                _ => {}
            }
        }
        map.push(hash_map);
    }
    map
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::{Node, RelationType};
    use crate::model_dto::{EdgeDTO, RelationTypeDTO};

    fn make_anime(id: i64, relations: Vec<(i64, RelationType)>) -> Anime {
        Anime {
            id,
            title: format!("Anime {}", id),
            main_picture: None,
            mean: Some(8.0),
            media_type: Some("tv".to_string()),
            status: Some("finished_airing".to_string()),
            start_season: None,
            alternative_titles: None,
            related_anime: Some(
                relations
                    .into_iter()
                    .map(|(target_id, relation_type)| RelatedAnime {
                        node: Node {
                            id: target_id,
                            title: format!("Anime {}", target_id),
                            main_picture: None,
                        },
                        relation_type,
                        relation_type_formatted: String::new(),
                    })
                    .collect(),
            ),
        }
    }

    #[tokio::test]
    async fn graph_bfs_preserves_sibling_and_back_edges() {
        let mut fixture: HashMap<i64, Anime> = HashMap::new();
        fixture.insert(
            1,
            make_anime(
                1,
                vec![(2, RelationType::Sequel), (3, RelationType::SideStory)],
            ),
        );
        fixture.insert(
            2,
            make_anime(
                2,
                vec![
                    (1, RelationType::Prequel), // back edge
                    (3, RelationType::SpinOff), // sibling edge
                ],
            ),
        );
        fixture.insert(
            3,
            make_anime(
                3,
                vec![
                    (1, RelationType::ParentStory),        // back edge
                    (2, RelationType::AlternativeVersion), // sibling edge
                ],
            ),
        );

        let graph = build_related_anime_graph(1, MAX_GRAPH_NODES, |id, _| {
            let item = fixture.get(&id).cloned();
            async move { item.ok_or_else(|| format!("missing {}", id).into()) }
        })
        .await
        .unwrap();

        let node_ids: HashSet<i64> = graph.nodes.iter().map(|n| n.id).collect();
        assert_eq!(node_ids, HashSet::from([1, 2, 3]));

        assert!(graph.edges.contains(&EdgeDTO {
            source: 1,
            target: 2,
            relation_type: RelationTypeDTO::Sequel,
        }));
        assert!(graph.edges.contains(&EdgeDTO {
            source: 1,
            target: 3,
            relation_type: RelationTypeDTO::SideStory,
        }));
        // Back edges preserved
        assert!(graph.edges.contains(&EdgeDTO {
            source: 2,
            target: 1,
            relation_type: RelationTypeDTO::Prequel,
        }));
        assert!(graph.edges.contains(&EdgeDTO {
            source: 3,
            target: 1,
            relation_type: RelationTypeDTO::ParentStory,
        }));
        // Sibling edges preserved
        assert!(graph.edges.contains(&EdgeDTO {
            source: 2,
            target: 3,
            relation_type: RelationTypeDTO::SpinOff,
        }));
        assert!(graph.edges.contains(&EdgeDTO {
            source: 3,
            target: 2,
            relation_type: RelationTypeDTO::AlternativeVersion,
        }));
        assert_eq!(graph.edges.len(), 6);
    }

    #[tokio::test]
    async fn graph_bfs_omits_dangling_edges_when_neighbor_fetch_fails() {
        let mut fixture: HashMap<i64, Anime> = HashMap::new();
        fixture.insert(
            1,
            make_anime(
                1,
                vec![
                    (2, RelationType::Sequel),
                    (999, RelationType::SideStory), // fails to fetch
                ],
            ),
        );
        fixture.insert(2, make_anime(2, vec![(1, RelationType::Prequel)]));

        let graph = build_related_anime_graph(1, MAX_GRAPH_NODES, |id, _| {
            let item = fixture.get(&id).cloned();
            async move { item.ok_or_else(|| format!("HTTP 500 for {}", id).into()) }
        })
        .await
        .unwrap();

        let node_ids: HashSet<i64> = graph.nodes.iter().map(|n| n.id).collect();
        assert_eq!(node_ids, HashSet::from([1, 2]));
        assert!(graph
            .edges
            .iter()
            .all(|e| node_ids.contains(&e.source) && node_ids.contains(&e.target)));
        assert!(!graph.edges.iter().any(|e| e.target == 999));
    }

    #[tokio::test]
    async fn graph_bfs_enforces_120_node_cap_without_dangling_edges() {
        let mut fixture: HashMap<i64, Anime> = HashMap::new();
        for i in 1..=150 {
            let mut rels = Vec::new();
            if i < 150 {
                rels.push((i + 1, RelationType::Sequel));
            }
            if i > 1 {
                rels.push((i - 1, RelationType::Prequel));
            }
            fixture.insert(i, make_anime(i, rels));
        }

        let graph = build_related_anime_graph(1, MAX_GRAPH_NODES, |id, _| {
            let item = fixture.get(&id).cloned();
            async move { item.ok_or_else(|| format!("missing {}", id).into()) }
        })
        .await
        .unwrap();

        assert_eq!(graph.nodes.len(), MAX_GRAPH_NODES);
        let node_ids: HashSet<i64> = graph.nodes.iter().map(|n| n.id).collect();
        assert!(graph
            .edges
            .iter()
            .all(|e| node_ids.contains(&e.source) && node_ids.contains(&e.target)));
        assert!(!node_ids.contains(&121));
    }

    #[tokio::test]
    async fn graph_bfs_skips_character_unknown_and_non_root_other_relations() {
        let mut fixture: HashMap<i64, Anime> = HashMap::new();
        fixture.insert(
            1,
            make_anime(
                1,
                vec![
                    (2, RelationType::Other),     // allowed from root
                    (3, RelationType::Character), // always skipped
                    (4, RelationType::Unknown),   // always skipped
                ],
            ),
        );
        fixture.insert(
            2,
            make_anime(
                2,
                vec![(5, RelationType::Other)], // skipped from non-root
            ),
        );
        fixture.insert(3, make_anime(3, vec![]));
        fixture.insert(4, make_anime(4, vec![]));
        fixture.insert(5, make_anime(5, vec![]));

        let graph = build_related_anime_graph(1, MAX_GRAPH_NODES, |id, _| {
            let item = fixture.get(&id).cloned();
            async move { item.ok_or_else(|| format!("missing {}", id).into()) }
        })
        .await
        .unwrap();

        let node_ids: HashSet<i64> = graph.nodes.iter().map(|n| n.id).collect();
        assert_eq!(node_ids, HashSet::from([1, 2]));
    }

    #[test]
    fn parse_review_response_strips_markdown_fences_and_handles_optional_pros_cons() {
        let fenced_json = "```json\n{\"data\":{\"pros\":[{\"title\":\"Pacing\",\"description\":\"Tight\"}],\"verdict\":\"Recommended\"}}\n```";
        let parsed = parse_review_response(fenced_json).unwrap();
        assert_eq!(parsed.pros.len(), 1);
        assert!(parsed.cons.is_empty());
        assert_eq!(parsed.verdict, "Recommended");

        let plain_fenced = "```\n{\"data\":{\"cons\":[{\"title\":\"Ending\",\"description\":\"Rushed\"}],\"verdict\":\"Mixed\"}}\n```";
        let parsed2 = parse_review_response(plain_fenced).unwrap();
        assert!(parsed2.pros.is_empty());
        assert_eq!(parsed2.cons.len(), 1);
        assert_eq!(parsed2.verdict, "Mixed");

        let upper_fenced = "  ```JSON\n{\"data\":{\"verdict\":\"Short\"}}\n```  ";
        let parsed3 = parse_review_response(upper_fenced).unwrap();
        assert!(parsed3.pros.is_empty());
        assert!(parsed3.cons.is_empty());
        assert_eq!(parsed3.verdict, "Short");
    }

    #[test]
    fn review_system_prompt_contains_valid_json_example() {
        let json_start = REVIEW_SYSTEM.find("{\"data\":").expect("JSON example missing");
        let example = &REVIEW_SYSTEM[json_start..];
        let parsed: ReviewResponseData =
            serde_json::from_str(example).expect("REVIEW_SYSTEM example must be valid JSON");
        assert!(!parsed.data.pros.is_empty());
        assert!(!parsed.data.cons.is_empty());
        assert!(!parsed.data.verdict.is_empty());
    }

    #[test]
    fn sha256_hex_matches_known_digest() {
        assert_eq!(
            sha256_hex("hello"),
            "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"
        );
    }
}
