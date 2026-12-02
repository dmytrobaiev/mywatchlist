use std::collections::HashMap;

use serde::{Deserialize, Serialize};
use serde_json::Value;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Anime {
    pub id: i64,
    pub title: String,
    pub main_picture: Option<MainPicture>,
    pub mean: Option<f64>,
    pub media_type: Option<String>,
    pub status: Option<String>,
    pub start_season: Option<Season>,
    pub related_anime: Option<Vec<RelatedAnime>>,
    pub alternative_titles: Option<AlternateTitles>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AlternateTitles {
    pub en: Option<String>,
    pub ja: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MainPicture {
    pub medium: String,
    pub large: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RelatedAnime {
    pub node: Node,
    pub relation_type: RelationType,
    pub relation_type_formatted: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Node {
    pub id: i64,
    pub title: String,
    pub main_picture: Option<MainPicture>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Season {
    pub year: i64,
    pub season: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Edge {
    pub source: i64,
    pub target: i64,
    pub relation_type: RelationType,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum RelationType {
    #[serde(rename = "sequel")]
    Sequel,
    #[serde(rename = "prequel")]
    Prequel,
    #[serde(rename = "alternative_setting")]
    AlternativeSetting,
    #[serde(rename = "alternative_version")]
    AlternativeVersion,
    #[serde(rename = "side_story")]
    SideStory,
    #[serde(rename = "parent_story")]
    ParentStory,
    #[serde(rename = "summary")]
    Summary,
    #[serde(rename = "full_story")]
    FullStory,
    #[serde(rename = "spin_off")]
    SpinOff,
    #[serde(rename = "character")]
    Character,
    #[serde(rename = "other")]
    Other,
    #[serde(other)]
    Unknown,
}

#[derive(Debug)]
pub enum ApiError {
    BadRequest(String),
    Upstream(String),
    Internal(String),
}

impl std::fmt::Display for ApiError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            ApiError::BadRequest(msg) => write!(f, "Bad request: {}", msg),
            ApiError::Upstream(msg) => write!(f, "Upstream error: {}", msg),
            ApiError::Internal(msg) => write!(f, "Internal error: {}", msg),
        }
    }
}

impl std::error::Error for ApiError {}

impl axum::response::IntoResponse for ApiError {
    fn into_response(self) -> axum::response::Response {
        let (status, client_message) = match self {
            ApiError::BadRequest(msg) => (axum::http::StatusCode::BAD_REQUEST, msg),
            ApiError::Upstream(detail) => {
                eprintln!("Upstream error: {}", detail);
                (
                    axum::http::StatusCode::BAD_GATEWAY,
                    "Upstream service error".to_string(),
                )
            }
            ApiError::Internal(detail) => {
                eprintln!("Internal error: {}", detail);
                (
                    axum::http::StatusCode::INTERNAL_SERVER_ERROR,
                    "Internal server error".to_string(),
                )
            }
        };

        let body = serde_json::json!({
            "status": "error",
            "message": client_message,
        });
        (status, axum::Json(body)).into_response()
    }
}

#[derive(Debug, Clone)]
pub struct AnimeQuery {
    pub mal_id: Option<String>,
    pub query: Option<String>,
    pub size: Option<usize>,
    pub page: Option<usize>,
    pub fields: Vec<String>,
}

impl AnimeQuery {
    pub fn from_headers(headers: &axum::http::HeaderMap) -> Result<AnimeQuery, ApiError> {
        let mal_id = parse_optional_header_str(headers, "mal_id")?;
        let query = parse_optional_header_str(headers, "query")?;
        let size = parse_optional_header_usize(headers, "size")?;
        let page = parse_optional_header_usize(headers, "page")?;
        let fields = extract_fields(headers)?.unwrap_or_else(default_fields);
        Ok(AnimeQuery {
            mal_id,
            query,
            size,
            page,
            fields,
        })
    }
}

fn parse_optional_header_str(
    headers: &axum::http::HeaderMap,
    name: &str,
) -> Result<Option<String>, ApiError> {
    match headers.get(name) {
        Some(value) => value
            .to_str()
            .map(|s| Some(s.to_string()))
            .map_err(|_| ApiError::BadRequest(format!("Invalid '{}' header encoding", name))),
        None => Ok(None),
    }
}

fn parse_optional_header_usize(
    headers: &axum::http::HeaderMap,
    name: &str,
) -> Result<Option<usize>, ApiError> {
    match parse_optional_header_str(headers, name)? {
        Some(raw) => raw
            .trim()
            .parse::<usize>()
            .map(Some)
            .map_err(|_| {
                ApiError::BadRequest(format!(
                    "Invalid '{}' header: expected unsigned integer",
                    name
                ))
            }),
        None => Ok(None),
    }
}

fn default_fields() -> Vec<String> {
    vec![
        "title".to_string(),
        "picture".to_string(),
        "year".to_string(),
        "synonyms".to_string(),
        "malId".to_string(),
        "anilistId".to_string(),
        "kitsuId".to_string(),
        "animePlanet".to_string(),
        "mean".to_string(),
    ]
}

fn extract_fields(headers: &axum::http::HeaderMap) -> Result<Option<Vec<String>>, ApiError> {
    match headers.get("fields") {
        Some(value) => {
            let raw = value
                .to_str()
                .map_err(|_| ApiError::BadRequest("Invalid 'fields' header encoding".to_string()))?;
            let fields: Vec<String> = raw
                .split(',')
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty())
                .collect();
            if fields.is_empty() {
                Ok(None)
            } else {
                Ok(Some(fields))
            }
        }
        None => Ok(None),
    }
}

pub struct File {
    pub content: Vec<u8>,
    pub content_type: String,
    pub file_name: String,
}

fn deserialize_null_default<'de, D, T>(deserializer: D) -> Result<T, D::Error>
where
    T: Default + Deserialize<'de>,
    D: serde::Deserializer<'de>,
{
    Ok(Option::<T>::deserialize(deserializer)?.unwrap_or_default())
}

#[derive(Clone, Deserialize, Serialize, Debug, PartialEq, Eq)]
pub struct ReviewResponse {
    #[serde(default, deserialize_with = "deserialize_null_default")]
    pub pros: Vec<ReviewItem>,
    #[serde(default, deserialize_with = "deserialize_null_default")]
    pub cons: Vec<ReviewItem>,
    pub verdict: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ReviewResponseData {
    pub data: ReviewResponse,
}

#[derive(Clone, Deserialize, Serialize, Debug, PartialEq, Eq)]
pub struct ReviewItem {
    pub title: String,
    pub description: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AnimeLink {
    pub title: Option<String>,
    pub picture: Option<String>,
    pub year: Option<String>,
    pub synonyms: Option<Vec<String>>,
    pub mean: f64,
    #[serde(rename(serialize = "malId", deserialize = "malId"))]
    pub mal_id: Option<String>,
    #[serde(rename(serialize = "anilistId", deserialize = "anilistId"))]
    pub anilist_id: Option<String>,
    #[serde(rename(serialize = "kitsuId", deserialize = "kitsuId"))]
    pub kitsu_id: Option<String>,
    #[serde(rename(serialize = "animePlanet", deserialize = "animePlanet"))]
    pub anime_planet: Option<String>,
}

impl From<HashMap<String, String>> for AnimeLink {
    fn from(map: HashMap<String, String>) -> AnimeLink {
        AnimeLink {
            title: map.get("title").cloned(),
            mal_id: map.get("malId").cloned(),
            anilist_id: map.get("anilistId").cloned(),
            kitsu_id: map.get("kitsuId").cloned(),
            anime_planet: map.get("animePlanet").cloned(),
            mean: 0.0,
            picture: None,
            year: None,
            synonyms: None,
        }
    }
}

impl From<Value> for AnimeLink {
    fn from(anime: Value) -> AnimeLink {
        let empty_sources = Vec::new();
        let sources = anime
            .get("sources")
            .and_then(|v| v.as_array())
            .unwrap_or(&empty_sources);
        let map: HashMap<String, String> = sources
            .iter()
            .filter_map(|source| source.as_str().and_then(parse_link))
            .collect();
        let mut anime_link: AnimeLink = map.into();
        let title = anime.get("title").and_then(|f| f.as_str());
        let picture = anime.get("picture").and_then(|f| f.as_str());
        anime_link.synonyms = get_synonyms(&anime);
        anime_link.title = title.map(|f| f.to_string());
        anime_link.picture = picture.map(|f| f.to_string());
        anime_link.year = get_year(&anime);
        anime_link.mean = get_score(&anime);
        anime_link
    }
}

fn parse_link(link: &str) -> Option<(String, String)> {
    let trimmed = link.trim();
    let (host, id) = if let Ok(url) = reqwest::Url::parse(trimmed) {
        let host = url.host_str()?.to_ascii_lowercase();
        let id = url
            .path_segments()?
            .rev()
            .find(|segment| !segment.is_empty())?
            .to_string();
        (host, id)
    } else {
        let without_query = trimmed
            .split(['?', '#'])
            .next()
            .unwrap_or("")
            .trim_end_matches('/');
        let (_, id) = without_query.rsplit_once('/')?;
        let id = id.trim();
        if id.is_empty() {
            return None;
        }
        (trimmed.to_ascii_lowercase(), id.to_string())
    };

    if host.contains("myanimelist") {
        Some(("malId".to_string(), id))
    } else if host.contains("anilist") {
        Some(("anilistId".to_string(), id))
    } else if host.contains("kitsu") {
        Some(("kitsuId".to_string(), id))
    } else if host.contains("anime-planet") {
        Some(("animePlanet".to_string(), id))
    } else {
        None
    }
}

fn get_synonyms(anime: &Value) -> Option<Vec<String>> {
    anime
        .get("synonyms")
        .and_then(|f| f.as_array())
        .map(|arr| {
            arr.iter()
                .filter_map(|f| f.as_str())
                .map(|f| f.to_string())
                .collect()
        })
}

fn get_year(anime: &Value) -> Option<String> {
    let year = anime
        .get("animeSeason")
        .and_then(|f| f.as_object())
        .and_then(|f| f.get("year"))?;
    if let Some(n) = year.as_i64() {
        Some(n.to_string())
    } else if let Some(n) = year.as_u64() {
        Some(n.to_string())
    } else {
        year.as_str()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(ToString::to_string)
    }
}

fn get_score(anime: &Value) -> f64 {
    anime
        .get("score")
        .and_then(|f| f.as_object())
        .and_then(|f| f.get("median"))
        .and_then(|f| {
            f.as_f64()
                .or_else(|| f.as_str().and_then(|s| s.parse::<f64>().ok()))
        })
        .unwrap_or(0.0)
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OpenAIResponse {
    pub id: Option<String>,
    pub object: Option<String>,
    pub created: Option<i64>,
    pub model: Option<String>,
    pub choices: Vec<Choice>,
    pub usage: Option<Usage>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Choice {
    pub index: i64,
    pub message: Message,
    pub finish_reason: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Message {
    pub role: String,
    #[serde(default)]
    pub content: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Usage {
    pub prompt_tokens: i64,
    pub completion_tokens: i64,
    pub total_tokens: i64,
}

#[cfg(test)]
mod tests {
    use super::*;
    use axum::{
        body::to_bytes,
        http::{HeaderMap, HeaderValue, StatusCode},
        response::IntoResponse,
    };

    #[test]
    fn from_headers_parses_valid_headers() {
        let mut headers = HeaderMap::new();
        headers.insert("query", HeaderValue::from_static("naruto"));
        headers.insert("page", HeaderValue::from_static("2"));
        headers.insert("size", HeaderValue::from_static("15"));
        headers.insert("fields", HeaderValue::from_static("title, malId , mean"));

        let parsed = AnimeQuery::from_headers(&headers).unwrap();
        assert_eq!(parsed.query.as_deref(), Some("naruto"));
        assert_eq!(parsed.page, Some(2));
        assert_eq!(parsed.size, Some(15));
        assert_eq!(parsed.fields, vec!["title", "malId", "mean"]);
    }

    #[test]
    fn from_headers_rejects_malformed_numbers_and_non_utf8_headers() {
        let mut bad_size = HeaderMap::new();
        bad_size.insert("size", HeaderValue::from_static("not-a-number"));
        assert!(matches!(
            AnimeQuery::from_headers(&bad_size),
            Err(ApiError::BadRequest(_))
        ));

        let mut bad_page = HeaderMap::new();
        bad_page.insert("page", HeaderValue::from_static("-5"));
        assert!(matches!(
            AnimeQuery::from_headers(&bad_page),
            Err(ApiError::BadRequest(_))
        ));

        let mut bad_bytes = HeaderMap::new();
        bad_bytes.insert("fields", HeaderValue::from_bytes(&[0xFF, 0xFE]).unwrap());
        assert!(matches!(
            AnimeQuery::from_headers(&bad_bytes),
            Err(ApiError::BadRequest(_))
        ));
    }

    #[tokio::test]
    async fn api_error_maps_status_and_redacts_internal_details() {
        let bad = ApiError::BadRequest("Invalid field".to_string()).into_response();
        assert_eq!(bad.status(), StatusCode::BAD_REQUEST);
        let bad_body = to_bytes(bad.into_body(), 4096).await.unwrap();
        let bad_text = String::from_utf8(bad_body.to_vec()).unwrap();
        assert!(bad_text.contains("Invalid field"));

        let upstream =
            ApiError::Upstream("secret-upstream-token-leak".to_string()).into_response();
        assert_eq!(upstream.status(), StatusCode::BAD_GATEWAY);
        let upstream_body = to_bytes(upstream.into_body(), 4096).await.unwrap();
        let upstream_text = String::from_utf8(upstream_body.to_vec()).unwrap();
        assert!(!upstream_text.contains("secret-upstream-token-leak"));

        let internal =
            ApiError::Internal("raw debug error with stack".to_string()).into_response();
        assert_eq!(internal.status(), StatusCode::INTERNAL_SERVER_ERROR);
        let internal_body = to_bytes(internal.into_body(), 4096).await.unwrap();
        let internal_text = String::from_utf8(internal_body.to_vec()).unwrap();
        assert!(!internal_text.contains("raw debug error"));
    }

    #[test]
    fn get_year_parses_numeric_and_string_values() {
        let numeric = serde_json::json!({
            "title": "Cowboy Bebop",
            "sources": ["https://myanimelist.net/anime/1"],
            "animeSeason": { "season": "SPRING", "year": 1998 }
        });
        let link = AnimeLink::from(numeric);
        assert_eq!(link.year.as_deref(), Some("1998"));

        let string_year = serde_json::json!({
            "title": "Test",
            "sources": ["https://myanimelist.net/anime/2"],
            "animeSeason": { "year": "2024" }
        });
        assert_eq!(AnimeLink::from(string_year).year.as_deref(), Some("2024"));

        let null_year = serde_json::json!({
            "title": "Test",
            "sources": ["https://myanimelist.net/anime/3"],
            "animeSeason": { "year": null }
        });
        assert_eq!(AnimeLink::from(null_year).year, None);
    }

    #[test]
    fn parse_link_handles_trailing_slashes_and_query_strings() {
        let entry = serde_json::json!({
            "title": "FMA:B",
            "sources": [
                "https://myanimelist.net/anime/5114/",
                "https://anilist.co/anime/5114///",
                "https://kitsu.app/anime/3936/?ref=test",
                "https://anime-planet.com/anime/fullmetal-alchemist-brotherhood/"
            ]
        });
        let link = AnimeLink::from(entry);
        assert_eq!(link.mal_id.as_deref(), Some("5114"));
        assert_eq!(link.anilist_id.as_deref(), Some("5114"));
        assert_eq!(link.kitsu_id.as_deref(), Some("3936"));
        assert_eq!(
            link.anime_planet.as_deref(),
            Some("fullmetal-alchemist-brotherhood")
        );
    }

    #[test]
    fn review_response_allows_missing_or_null_pros_and_cons() {
        let missing_cons: ReviewResponse =
            serde_json::from_str(r#"{"pros":[{"title":"Art","description":"Great"}],"verdict":"Watch"}"#)
                .expect("missing cons should default to empty vec");
        assert_eq!(missing_cons.pros.len(), 1);
        assert!(missing_cons.cons.is_empty());
        assert_eq!(missing_cons.verdict, "Watch");

        let null_pros: ReviewResponse =
            serde_json::from_str(r#"{"pros":null,"cons":[],"verdict":"Okay"}"#)
                .expect("null pros should default to empty vec");
        assert!(null_pros.pros.is_empty());
        assert!(null_pros.cons.is_empty());
    }

    #[test]
    fn relation_type_deserializes_unrecognized_values_to_unknown() {
        let known: RelationType = serde_json::from_str(r#""sequel""#).unwrap();
        assert_eq!(known, RelationType::Sequel);

        let unknown_adaptation: RelationType = serde_json::from_str(r#""adaptation""#).unwrap();
        assert_eq!(unknown_adaptation, RelationType::Unknown);

        let unknown_future: RelationType = serde_json::from_str(r#""some_new_relation""#).unwrap();
        assert_eq!(unknown_future, RelationType::Unknown);
    }

    #[test]
    fn node_and_main_picture_accept_missing_optional_fields() {
        let node_no_pic: Node =
            serde_json::from_str(r#"{"id": 42, "title": "No Picture"}"#).unwrap();
        assert_eq!(node_no_pic.id, 42);
        assert!(node_no_pic.main_picture.is_none());

        let node_no_large: Node = serde_json::from_str(
            r#"{"id": 43, "title": "Medium Only", "main_picture": {"medium": "https://img/m.jpg"}}"#,
        )
        .unwrap();
        let pic = node_no_large.main_picture.unwrap();
        assert_eq!(pic.medium, "https://img/m.jpg");
        assert_eq!(pic.large, None);
    }

    #[test]
    fn openai_message_accepts_null_and_missing_content() {
        let null_msg: Message =
            serde_json::from_str(r#"{"role": "assistant", "content": null}"#).unwrap();
        assert_eq!(null_msg.content, None);

        let missing_msg: Message = serde_json::from_str(r#"{"role": "assistant"}"#).unwrap();
        assert_eq!(missing_msg.content, None);

        let some_msg: Message =
            serde_json::from_str(r#"{"role": "assistant", "content": "hello"}"#).unwrap();
        assert_eq!(some_msg.content.as_deref(), Some("hello"));
    }

    #[test]
    fn parse_link_ignores_domain_without_id_segment() {
        assert_eq!(parse_link("https://myanimelist.net/"), None);
        assert_eq!(parse_link("https://example.com/anime/123"), None);
    }
}
