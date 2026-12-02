use std::{collections::HashMap, sync::Arc};

use crate::{
    file_storage_service::SignedURLResponse,
    model::{AnimeQuery, ApiError, File, ReviewResponse},
    model_dto::ContentGraphDTO,
    AppState,
};

use axum::{
    extract::{Multipart, Path, State},
    http::HeaderMap,
    Json,
};
use serde_json::{json, Value};

/// Handle GET requests at /health (mounted outside auth middleware in routes.rs)
pub async fn health() -> Json<Value> {
    Json(json!({"status": "ok"}))
}

/// Handle GET requests at /anime/{id}/related
pub async fn get_related_anime(
    Path(mal_id): Path<i64>,
    State(data): State<Arc<AppState>>,
) -> Result<Json<ContentGraphDTO>, ApiError> {
    if mal_id <= 0 {
        return Err(ApiError::BadRequest(
            "Invalid anime id: must be positive".to_string(),
        ));
    }
    let graph = data
        .anime_service
        .get_related_anime(mal_id)
        .await
        .map_err(|e| ApiError::Upstream(format!("get_related_anime({}): {}", mal_id, e)))?;
    Ok(Json(graph))
}

/// Handle GET requests at /anime
pub async fn get_anime(
    headers: HeaderMap,
    State(data): State<Arc<AppState>>,
) -> Result<Json<Vec<HashMap<String, String>>>, ApiError> {
    let anime_query = AnimeQuery::from_headers(&headers)?;
    let results = data.anime_service.get_anime(anime_query).await?;
    Ok(Json(results))
}

/// Handle GET requests for image signed URLs
pub async fn get_image_url(
    Path((image_type, image_id)): Path<(String, String)>,
    State(data): State<Arc<AppState>>,
) -> Result<Json<SignedURLResponse>, ApiError> {
    let signed_url = data
        .image_service
        .get_image_url(image_type, image_id)
        .await?;
    Ok(Json(signed_url))
}

/// Handle POST requests to save an image
pub async fn save_image(
    State(data): State<Arc<AppState>>,
    Path((image_type, image_id)): Path<(String, String)>,
    mut multipart: Multipart,
) -> Result<String, ApiError> {
    let field = multipart
        .next_field()
        .await
        .map_err(|e| ApiError::BadRequest(format!("Invalid multipart payload: {}", e)))?
        .ok_or_else(|| ApiError::BadRequest("Missing 'image' multipart field".to_string()))?;
    validate_field("image", &field)?;
    let file = field_to_file(field).await?;
    data.image_service
        .save_image(image_type, image_id, file)
        .await?;
    Ok("ok".to_string())
}

/// Handle DELETE requests for images
pub async fn delete_image(
    State(data): State<Arc<AppState>>,
    Path((image_type, image_id)): Path<(String, String)>,
) -> Result<String, ApiError> {
    data.image_service
        .delete_image(image_type, image_id)
        .await?;
    Ok("ok".to_string())
}

/// Handle POST requests for review summaries via LLM
pub async fn get_review_summary(
    State(data): State<Arc<AppState>>,
    body: String,
) -> Result<Json<ReviewResponse>, ApiError> {
    if body.trim().is_empty() {
        return Err(ApiError::BadRequest(
            "Review body must not be empty".to_string(),
        ));
    }
    match data.anime_service.summarize_review(body.as_str()).await {
        Ok(response) => Ok(Json(response)),
        Err(e) => Err(ApiError::Internal(format!(
            "Error in get_review_summary: {:?}",
            e
        ))),
    }
}

/// Handle POST requests to sync the anime database
pub async fn start_schedules(State(data): State<Arc<AppState>>) -> Json<Value> {
    data.anime_service.anime_link_service.setup_links().await;
    Json(json!({"status": "ok"}))
}

async fn field_to_file(field: axum::extract::multipart::Field<'_>) -> Result<File, ApiError> {
    let content_type = field
        .content_type()
        .ok_or_else(|| ApiError::BadRequest("Missing Content-Type on image field".to_string()))?
        .to_string();
    let file_name = field
        .file_name()
        .filter(|name| !name.trim().is_empty())
        .ok_or_else(|| ApiError::BadRequest("Missing file name on image field".to_string()))?
        .to_string();
    let content: Vec<u8> = field
        .bytes()
        .await
        .map_err(|e| ApiError::BadRequest(format!("Failed to read image bytes: {}", e)))?
        .into();
    Ok(File {
        content,
        content_type,
        file_name,
    })
}

fn validate_field(
    field_name: &str,
    field: &axum::extract::multipart::Field<'_>,
) -> Result<(), ApiError> {
    match field.name() {
        Some(name) if name == field_name => Ok(()),
        _ => Err(ApiError::BadRequest(format!(
            "Invalid multipart field name: expected '{}'",
            field_name
        ))),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        anime_link_service::AnimeLinkService,
        anime_service::AnimeService,
        cache_service::CacheService,
        config::{Config, Secrets},
        file_storage_service::FileStorageService,
        image_service::ImageService,
        llm_client::LLMClient,
        mal_api::MalAPI,
    };
    use axum::{
        body::{to_bytes, Body},
        http::{header, Request, StatusCode},
        routing::{delete, get, post},
        Router,
    };
    use tokio::sync::RwLock;
    use tower::ServiceExt;

    async fn build_handler_router() -> Router {
        let config = Config {
            base_url: "http://127.0.0.1:8001".to_string(),
            mal_api_url: "https://api.myanimelist.net/v2".to_string(),
            secrets: Secrets {
                mal_client_id: "mal-client".to_string(),
                bearer_secret: "secret".to_string(),
                imagekit_private_key: String::new(),
                llm_api_key: String::new(),
                llm_model_name: "gpt-4".to_string(),
                llm_api_url: String::new(),
                anime_db_url: String::new(),
            },
        };
        let cache_service = CacheService::new(config.clone()).await;
        let http_client = reqwest::Client::new();
        let state = Arc::new(AppState {
            config: config.clone(),
            image_service: ImageService {
                storage_service: FileStorageService {
                    config: config.clone(),
                },
                cache_service: cache_service.clone(),
            },
            anime_service: AnimeService {
                config: config.clone(),
                mal_api: MalAPI {
                    config: config.clone(),
                    client: http_client.clone(),
                },
                anime_link_service: AnimeLinkService {
                    config: config.clone(),
                    client: http_client.clone(),
                    link_map: Arc::new(RwLock::new(Arc::new(HashMap::new()))),
                },
                cache_service,
                ai_service: LLMClient {
                    config,
                    client: http_client,
                },
            },
        });

        Router::new()
            .route("/health", get(health))
            .route("/anime", get(get_anime))
            .route("/anime/{id}/related", get(get_related_anime))
            .route("/types/{image_type}/images/{image_id}", get(get_image_url))
            .route("/types/{image_type}/images/{image_id}", post(save_image))
            .route(
                "/types/{image_type}/images/{image_id}",
                delete(delete_image),
            )
            .route("/reviews", post(get_review_summary))
            .with_state(state)
    }

    #[tokio::test]
    async fn malformed_headers_return_400_instead_of_panicking() {
        let app = build_handler_router().await;

        let bad_size_req = Request::builder()
            .uri("/anime")
            .header("size", "abc")
            .body(Body::empty())
            .unwrap();
        let resp = app.clone().oneshot(bad_size_req).await.unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

        let bad_page_req = Request::builder()
            .uri("/anime")
            .header("page", "-1")
            .body(Body::empty())
            .unwrap();
        let resp = app.oneshot(bad_page_req).await.unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
    }

    #[tokio::test]
    async fn invalid_image_type_and_id_return_400() {
        let app = build_handler_router().await;

        let bad_type = Request::builder()
            .uri("/types/evil/images/valid_id")
            .body(Body::empty())
            .unwrap();
        let resp = app.clone().oneshot(bad_type).await.unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

        let bad_id = Request::builder()
            .uri("/types/user-bgs/images/..%2Fsecret")
            .body(Body::empty())
            .unwrap();
        let resp = app.clone().oneshot(bad_id).await.unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

        let bad_delete = Request::builder()
            .method("DELETE")
            .uri("/types/user-bgs/images/id.with.dots")
            .body(Body::empty())
            .unwrap();
        let resp = app.oneshot(bad_delete).await.unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
    }

    #[tokio::test]
    async fn save_image_rejects_wrong_multipart_field_name_with_400() {
        let app = build_handler_router().await;
        let boundary = "X-TEST-BOUNDARY";
        let mut payload = Vec::new();
        payload.extend_from_slice(
            format!(
                "--{b}\r\nContent-Disposition: form-data; name=\"wrong\"; filename=\"a.png\"\r\nContent-Type: image/png\r\n\r\n",
                b = boundary
            )
            .as_bytes(),
        );
        payload.extend_from_slice(&[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
        payload.extend_from_slice(format!("\r\n--{b}--\r\n", b = boundary).as_bytes());

        let req = Request::builder()
            .method("POST")
            .uri("/types/user-bgs/images/user_1")
            .header(
                header::CONTENT_TYPE,
                format!("multipart/form-data; boundary={}", boundary),
            )
            .body(Body::from(payload))
            .unwrap();

        let resp = app.oneshot(req).await.unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
    }

    #[tokio::test]
    async fn get_review_summary_hides_internal_debug_errors() {
        let app = build_handler_router().await;
        let req = Request::builder()
            .method("POST")
            .uri("/reviews")
            .body(Body::from("Great anime review text"))
            .unwrap();

        let resp = app.oneshot(req).await.unwrap();
        assert_eq!(resp.status(), StatusCode::INTERNAL_SERVER_ERROR);
        let body = to_bytes(resp.into_body(), 4096).await.unwrap();
        let text = String::from_utf8(body.to_vec()).unwrap();
        assert!(!text.contains("LLM_API_KEY"));
        assert!(!text.contains("LLM_API_URL"));
        assert!(text.contains("Internal server error"));
    }

    #[tokio::test]
    async fn health_handler_returns_200_ok() {
        let app = build_handler_router().await;
        let req = Request::builder()
            .uri("/health")
            .body(Body::empty())
            .unwrap();
        let resp = app.oneshot(req).await.unwrap();
        assert_eq!(resp.status(), StatusCode::OK);
    }
}
