use std::{cmp::Ordering, collections::HashMap, sync::Arc};

use serde_json::Value;

use crate::{
    config::Config,
    model::{AnimeLink, AnimeQuery, ApiError},
};
use futures::lock::Mutex;

const DEFAULT_PAGE: usize = 1;
const DEFAULT_PAGE_SIZE: usize = 20;
const MAX_PAGE_SIZE: usize = 100;

pub struct AnimeLinkService {
    pub config: Config,
    pub link_map: Arc<Mutex<HashMap<String, AnimeLink>>>,
}

impl AnimeLinkService {
    async fn get_anime_db(&self) -> Option<Value> {
        let anime_db_url = self.config.secrets.anime_db_url.clone();
        if anime_db_url.is_empty() {
            println!("ANIME_DB_URL not configured, skipping anime DB fetch");
            return None;
        }
        println!("Fetching anime DB from: {}", anime_db_url);

        match reqwest::get(&anime_db_url).await {
            Ok(res) => match res.text().await {
                Ok(body) => match serde_json::from_str(&body) {
                    Ok(value) => {
                        println!("Anime DB loaded ({} bytes)", body.len());
                        Some(value)
                    }
                    Err(e) => {
                        eprintln!("Failed to parse anime DB JSON: {}", e);
                        None
                    }
                },
                Err(e) => {
                    eprintln!("Failed to read anime DB response: {}", e);
                    None
                }
            },
            Err(e) => {
                eprintln!("Failed to fetch anime DB: {}", e);
                None
            }
        }
    }

    fn extract_sources(&self, anime: &Value) -> Option<(String, AnimeLink)> {
        anime.get("sources").and_then(|f| f.as_array())?;
        let anime_link: AnimeLink = anime.clone().into();
        let mal_id = anime_link.mal_id.clone()?;
        Some((mal_id, anime_link))
    }

    fn parse_db_links(&self, anime_db: Value) -> Result<HashMap<String, AnimeLink>, ApiError> {
        let data = anime_db
            .get("data")
            .and_then(|v| v.as_array())
            .ok_or_else(|| {
                ApiError::Upstream("Anime DB payload missing 'data' array".to_string())
            })?;

        let sources: HashMap<String, AnimeLink> = data
            .iter()
            .filter_map(|anime| self.extract_sources(anime))
            .collect();
        Ok(sources)
    }

    pub(crate) async fn setup_links(&self) {
        let anime_db = match self.get_anime_db().await {
            Some(db) => db,
            None => {
                println!("Anime DB captured at time: {}", chrono::Local::now());
                println!("Failed to fetch anime DB");
                return;
            }
        };
        println!("Anime DB captured at time: {}", chrono::Local::now());

        let links = match self.parse_db_links(anime_db) {
            Ok(links) => links,
            Err(e) => {
                eprintln!("Failed to parse anime DB links: {}", e);
                return;
            }
        };

        let link_map = self.link_map.clone();
        let mut link_map = link_map.lock().await;

        for (mal_id, sources) in links {
            link_map.insert(mal_id, sources);
        }

        println!("Inserted {} links into link map", link_map.len());
    }

    pub(crate) async fn search(
        &self,
        anime_query: &AnimeQuery,
    ) -> Result<Vec<AnimeLink>, ApiError> {
        let query = anime_query
            .query
            .as_deref()
            .ok_or_else(|| ApiError::BadRequest("Missing 'query' header".to_string()))?;
        let link_map = self.link_map.lock().await;
        let mut results = search_in_links_map(query, &link_map);
        results.sort_by(compare_anime_links);
        Ok(paginate(&results, anime_query.page, anime_query.size))
    }

    pub(crate) async fn get_link_by_id(&self, mal_id: &str) -> AnimeLink {
        let link_map = self.link_map.lock().await;
        match link_map.get(mal_id) {
            Some(l) => l.clone(),
            None => AnimeLink {
                mal_id: Some(mal_id.to_string()),
                title: None,
                anilist_id: None,
                kitsu_id: None,
                anime_planet: None,
                picture: None,
                year: None,
                synonyms: None,
                mean: 0.0,
            },
        }
    }

    pub(crate) async fn get_all_anime(&self, anime_query: &AnimeQuery) -> Vec<AnimeLink> {
        let link_map = self.link_map.lock().await;
        let mut links: Vec<AnimeLink> = link_map.values().cloned().collect();
        links.sort_by(compare_anime_links);
        paginate(&links, anime_query.page, anime_query.size)
    }
}

pub(crate) fn paginate<T: Clone>(
    items: &[T],
    page: Option<usize>,
    size: Option<usize>,
) -> Vec<T> {
    let page = page.unwrap_or(DEFAULT_PAGE).max(1);
    let size = size.unwrap_or(DEFAULT_PAGE_SIZE).clamp(1, MAX_PAGE_SIZE);
    let start = (page - 1).saturating_mul(size);
    if start >= items.len() {
        return Vec::new();
    }
    let end = start.saturating_add(size).min(items.len());
    items[start..end].to_vec()
}

fn compare_anime_links(a: &AnimeLink, b: &AnimeLink) -> Ordering {
    let score_ord = match (a.mean.is_nan(), b.mean.is_nan()) {
        (true, true) => Ordering::Equal,
        (true, false) => Ordering::Greater,
        (false, true) => Ordering::Less,
        (false, false) => b.mean.total_cmp(&a.mean),
    };
    score_ord
        .then_with(|| a.mal_id.cmp(&b.mal_id))
        .then_with(|| a.title.cmp(&b.title))
}

fn search_in_links_map(query: &str, link_map: &HashMap<String, AnimeLink>) -> Vec<AnimeLink> {
    let query_lower = query.to_lowercase();
    link_map
        .values()
        .filter(|anime| {
            let Some(title) = anime.title.as_deref() else {
                return false;
            };
            title.to_lowercase().contains(&query_lower)
                || anime
                    .synonyms
                    .as_deref()
                    .unwrap_or(&[])
                    .iter()
                    .any(|synonym| synonym.to_lowercase().contains(&query_lower))
        })
        .cloned()
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::Secrets;
    use serde_json::json;

    fn make_service(entries: Vec<AnimeLink>) -> AnimeLinkService {
        let mut map = HashMap::new();
        for entry in entries {
            if let Some(id) = entry.mal_id.clone() {
                map.insert(id, entry);
            }
        }
        AnimeLinkService {
            config: Config {
                base_url: "http://127.0.0.1:8001".to_string(),
                mal_api_url: "https://api.myanimelist.net/v2".to_string(),
                secrets: Secrets {
                    mal_client_id: "mal".to_string(),
                    bearer_secret: "secret".to_string(),
                    imagekit_private_key: String::new(),
                    llm_api_key: String::new(),
                    llm_model_name: "gpt-4".to_string(),
                    llm_api_url: String::new(),
                    anime_db_url: String::new(),
                },
            },
            link_map: Arc::new(Mutex::new(map)),
        }
    }

    fn sample_anime(id: &str, title: &str, mean: f64) -> AnimeLink {
        AnimeLink {
            title: Some(title.to_string()),
            picture: None,
            year: None,
            synonyms: None,
            mean,
            mal_id: Some(id.to_string()),
            anilist_id: None,
            kitsu_id: None,
            anime_planet: None,
        }
    }

    fn query_with(q: Option<&str>, page: Option<usize>, size: Option<usize>) -> AnimeQuery {
        AnimeQuery {
            mal_id: None,
            query: q.map(ToString::to_string),
            size,
            page,
            fields: vec!["malId".to_string(), "title".to_string()],
        }
    }

    #[tokio::test]
    async fn pagination_handles_page_zero_page_two_and_oob_page_999() {
        let service = make_service(vec![
            sample_anime("1", "Alpha Show", 9.0),
            sample_anime("2", "Alpha Two", 8.0),
            sample_anime("3", "Alpha Three", 7.0),
            sample_anime("4", "Alpha Four", 6.0),
            sample_anime("5", "Alpha Five", 5.0),
        ]);

        // page=0 clamps to page 1 without underflow
        let p0 = service
            .search(&query_with(Some("alpha"), Some(0), Some(2)))
            .await
            .unwrap();
        let p0_ids: Vec<_> = p0.iter().filter_map(|a| a.mal_id.as_deref()).collect();
        assert_eq!(p0_ids, vec!["1", "2"]);

        // page=2 returns second slice, not page 1
        let p2 = service
            .search(&query_with(Some("alpha"), Some(2), Some(2)))
            .await
            .unwrap();
        let p2_ids: Vec<_> = p2.iter().filter_map(|a| a.mal_id.as_deref()).collect();
        assert_eq!(p2_ids, vec!["3", "4"]);

        // page=999 returns empty slice without panic
        let p999 = service
            .search(&query_with(Some("alpha"), Some(999), Some(2)))
            .await
            .unwrap();
        assert!(p999.is_empty());

        // usize::MAX saturates safely
        let pmax = service
            .search(&query_with(Some("alpha"), Some(usize::MAX), Some(100)))
            .await
            .unwrap();
        assert!(pmax.is_empty());
    }

    #[tokio::test]
    async fn pagination_is_deterministic_on_tied_scores_and_paginates_get_all_anime() {
        let entries = vec![
            sample_anime("30", "Anime C", 8.0),
            sample_anime("10", "Anime A", 8.0),
            sample_anime("20", "Anime B", 8.0),
            sample_anime("40", "Anime D", 8.0),
        ];

        // Different insertion orders must yield identical paginated order
        let service_a = make_service(entries.clone());
        let mut reversed = entries;
        reversed.reverse();
        let service_b = make_service(reversed);

        let a_p1 = service_a.get_all_anime(&query_with(None, Some(1), Some(2))).await;
        let b_p1 = service_b.get_all_anime(&query_with(None, Some(1), Some(2))).await;
        let a_p2 = service_a.get_all_anime(&query_with(None, Some(2), Some(2))).await;
        let b_p2 = service_b.get_all_anime(&query_with(None, Some(2), Some(2))).await;

        let ids = |v: &[AnimeLink]| -> Vec<String> {
            v.iter().filter_map(|a| a.mal_id.clone()).collect()
        };
        assert_eq!(ids(&a_p1), vec!["10", "20"]);
        assert_eq!(ids(&a_p1), ids(&b_p1));
        assert_eq!(ids(&a_p2), vec!["30", "40"]);
        assert_eq!(ids(&a_p2), ids(&b_p2));
    }

    #[tokio::test]
    async fn search_returns_error_instead_of_panicking_when_query_missing() {
        let service = make_service(vec![]);
        let err = service.search(&query_with(None, Some(1), Some(10))).await.unwrap_err();
        assert!(matches!(err, ApiError::BadRequest(_)));
    }

    #[test]
    fn parse_db_links_returns_err_on_malformed_payload_instead_of_panicking() {
        let service = make_service(vec![]);
        assert!(service.parse_db_links(json!({})).is_err());
        assert!(service.parse_db_links(json!({"data": "not-an-array"})).is_err());

        let parsed = service
            .parse_db_links(json!({
                "data": [
                    {
                        "title": "Cowboy Bebop",
                        "sources": ["https://myanimelist.net/anime/1"]
                    }
                ]
            }))
            .unwrap();
        assert!(parsed.contains_key("1"));
    }

    #[test]
    fn paginate_clamps_size_bounds() {
        let items: Vec<usize> = (0..150).collect();
        assert_eq!(paginate(&items, Some(1), Some(0)).len(), 1);
        assert_eq!(paginate(&items, Some(1), Some(500)).len(), MAX_PAGE_SIZE);
    }
}
