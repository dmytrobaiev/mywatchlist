use crate::AppState;
use axum::{
    body::Body,
    extract::State,
    http::{header, Request, StatusCode},
    middleware::Next,
    response::IntoResponse,
    Json,
};
use serde::Serialize;
use std::sync::Arc;
use subtle::ConstantTimeEq;

#[derive(Debug, Serialize)]
pub struct ErrorResponse {
    pub status: &'static str,
    pub message: String,
}

pub(crate) fn extract_bearer_token(header_value: &str) -> Option<&str> {
    header_value
        .strip_prefix("Bearer ")
        .filter(|token| !token.is_empty())
}

pub(crate) fn verify_bearer_token(provided: &str, expected: &str) -> bool {
    if expected.trim().is_empty() || provided.is_empty() {
        return false;
    }
    bool::from(provided.as_bytes().ct_eq(expected.as_bytes()))
}

pub async fn auth(
    State(data): State<Arc<AppState>>,
    req: Request<Body>,
    next: Next,
) -> Result<impl IntoResponse, (StatusCode, Json<ErrorResponse>)> {
    let token_opt = req
        .headers()
        .get(header::AUTHORIZATION)
        .and_then(|auth_header| auth_header.to_str().ok())
        .and_then(extract_bearer_token);

    let token = token_opt.ok_or_else(|| {
        let json_error = ErrorResponse {
            status: "fail",
            message: "No token found to validate".to_string(),
        };
        (StatusCode::UNAUTHORIZED, Json(json_error))
    })?;

    let secret = data.config.secrets.bearer_secret.as_str();
    if verify_bearer_token(token, secret) {
        Ok(next.run(req).await)
    } else {
        let json_error = ErrorResponse {
            status: "fail",
            message: "Provided token is invalid".to_string(),
        };
        Err((StatusCode::UNAUTHORIZED, Json(json_error)))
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
    use axum::{middleware, routing::get, Router};
    use std::collections::HashMap;
    use tokio::sync::RwLock;
    use tower::ServiceExt;

    async fn build_test_router(bearer_secret: &str) -> Router {
        let config = Config {
            base_url: "http://127.0.0.1:8001".to_string(),
            mal_api_url: "https://api.myanimelist.net/v2".to_string(),
            secrets: Secrets {
                mal_client_id: "test-mal-client".to_string(),
                bearer_secret: bearer_secret.to_string(),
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
            .route("/protected", get(|| async { "ok" }))
            .route_layer(middleware::from_fn_with_state(state.clone(), auth))
            .with_state(state)
    }

    #[test]
    fn extract_bearer_token_handles_edge_cases() {
        assert_eq!(extract_bearer_token("Bearer"), None);
        assert_eq!(extract_bearer_token("Bearer "), None);
        assert_eq!(extract_bearer_token("BearerXsecret"), None);
        assert_eq!(extract_bearer_token("Basic secret"), None);
        assert_eq!(extract_bearer_token("Bearer my-secret"), Some("my-secret"));
    }

    #[test]
    fn verify_bearer_token_uses_constant_time_and_rejects_empty() {
        assert!(verify_bearer_token("top-secret", "top-secret"));
        assert!(!verify_bearer_token("top-secrex", "top-secret"));
        assert!(!verify_bearer_token("top-secret-extra", "top-secret"));
        assert!(!verify_bearer_token("", ""));
        assert!(!verify_bearer_token("anything", ""));
        assert!(!verify_bearer_token("anything", "   "));
    }

    #[tokio::test]
    async fn middleware_rejects_bare_bearer_without_panic() {
        let app = build_test_router("correct-secret").await;
        let req = Request::builder()
            .uri("/protected")
            .header(header::AUTHORIZATION, "Bearer")
            .body(Body::empty())
            .unwrap();
        let resp = app.oneshot(req).await.unwrap();
        assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
    }

    #[tokio::test]
    async fn middleware_rejects_bearer_x_prefix_bypass() {
        let app = build_test_router("correct-secret").await;
        let req = Request::builder()
            .uri("/protected")
            .header(header::AUTHORIZATION, "BearerXcorrect-secret")
            .body(Body::empty())
            .unwrap();
        let resp = app.oneshot(req).await.unwrap();
        assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
    }

    #[tokio::test]
    async fn middleware_accepts_valid_and_rejects_invalid_token() {
        let app = build_test_router("correct-secret").await;

        let valid_req = Request::builder()
            .uri("/protected")
            .header(header::AUTHORIZATION, "Bearer correct-secret")
            .body(Body::empty())
            .unwrap();
        let valid_resp = app.clone().oneshot(valid_req).await.unwrap();
        assert_eq!(valid_resp.status(), StatusCode::OK);

        let invalid_req = Request::builder()
            .uri("/protected")
            .header(header::AUTHORIZATION, "Bearer wrong-secret")
            .body(Body::empty())
            .unwrap();
        let invalid_resp = app.oneshot(invalid_req).await.unwrap();
        assert_eq!(invalid_resp.status(), StatusCode::UNAUTHORIZED);
    }

    #[tokio::test]
    async fn middleware_rejects_all_requests_when_secret_is_empty() {
        let app = build_test_router("").await;
        let req = Request::builder()
            .uri("/protected")
            .header(header::AUTHORIZATION, "Bearer ")
            .body(Body::empty())
            .unwrap();
        let resp = app.oneshot(req).await.unwrap();
        assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
    }
}
