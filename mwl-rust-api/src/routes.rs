use std::collections::HashMap;
use std::sync::Arc;
use std::time::Duration;

use crate::{
    anime_link_service, anime_service, auth,
    cache_service::CacheService,
    config::Config,
    file_storage_service::FileStorageService,
    handlers, image_service,
    llm_client::LLMClient,
    mal_api::MalAPI,
    AppState,
};
use axum::{
    http::{
        header::{HeaderName, ACCEPT, AUTHORIZATION, CONTENT_TYPE},
        HeaderValue, Method,
    },
    middleware,
    routing::{delete, get, post},
    Router,
};
use tokio::sync::RwLock;
use tower_http::cors::{AllowOrigin, CorsLayer};

const HTTP_CONNECT_TIMEOUT: Duration = Duration::from_secs(10);
const HTTP_REQUEST_TIMEOUT: Duration = Duration::from_secs(30);
const DEFAULT_ALLOWED_ORIGIN: &str = "http://localhost:3000";

pub fn build_http_client() -> reqwest::Client {
    reqwest::Client::builder()
        .connect_timeout(HTTP_CONNECT_TIMEOUT)
        .timeout(HTTP_REQUEST_TIMEOUT)
        .build()
        .expect("Failed to build shared reqwest::Client")
}

pub async fn setup_state(config: Config) -> Arc<AppState> {
    let cache_service = CacheService::new(config.clone()).await;
    let _ = cache_service.check_health().await;

    let http_client = build_http_client();

    let mal_api = MalAPI {
        config: config.clone(),
        client: http_client.clone(),
    };

    let image_service = image_service::ImageService {
        storage_service: FileStorageService {
            config: config.clone(),
        },
        cache_service: cache_service.clone(),
    };

    let anime_link_service = anime_link_service::AnimeLinkService {
        config: config.clone(),
        client: http_client.clone(),
        link_map: Arc::new(RwLock::new(Arc::new(HashMap::new()))),
    };

    Arc::new(AppState {
        config: config.clone(),
        image_service,
        anime_service: anime_service::AnimeService {
            config: config.clone(),
            mal_api,
            anime_link_service,
            cache_service,
            ai_service: LLMClient {
                config,
                client: http_client,
            },
        },
    })
}

pub fn build_router(state: Arc<AppState>) -> Router {
    let allowed_origin = std::env::var("ALLOWED_ORIGIN").ok();
    build_router_with_cors(state, build_cors_layer(allowed_origin.as_deref()))
}

pub(crate) fn build_router_with_cors(state: Arc<AppState>, cors: CorsLayer) -> Router {
    let protected_routes = Router::new()
        .route("/anime", get(handlers::get_anime))
        .route("/anime/{id}/related", get(handlers::get_related_anime))
        .route(
            "/types/{image_type}/images/{image_id}",
            get(handlers::get_image_url),
        )
        .route(
            "/types/{image_type}/images/{image_id}",
            post(handlers::save_image),
        )
        .route(
            "/types/{image_type}/images/{image_id}",
            delete(handlers::delete_image),
        )
        .route("/schedules", post(handlers::start_schedules))
        .route("/reviews", post(handlers::get_review_summary))
        .route_layer(middleware::from_fn_with_state(state.clone(), auth::auth));

    Router::new()
        .route("/health", get(handlers::health))
        .merge(protected_routes)
        .with_state(state)
        .layer(cors)
}

pub(crate) fn build_cors_layer(allowed_origin: Option<&str>) -> CorsLayer {
    let origins: Vec<HeaderValue> = allowed_origin
        .unwrap_or("")
        .split(',')
        .map(str::trim)
        .filter(|origin| !origin.is_empty() && *origin != "*")
        .filter_map(|origin| match origin.parse::<HeaderValue>() {
            Ok(val) => Some(val),
            Err(e) => {
                eprintln!("Ignoring invalid ALLOWED_ORIGIN entry '{}': {}", origin, e);
                None
            }
        })
        .collect();

    let origins = if origins.is_empty() {
        vec![HeaderValue::from_static(DEFAULT_ALLOWED_ORIGIN)]
    } else {
        origins
    };

    CorsLayer::new()
        .allow_origin(AllowOrigin::list(origins))
        .allow_methods([Method::GET, Method::POST, Method::PATCH, Method::DELETE])
        .allow_credentials(true)
        .allow_headers([
            AUTHORIZATION,
            ACCEPT,
            CONTENT_TYPE,
            HeaderName::from_static("mal_id"),
            HeaderName::from_static("query"),
            HeaderName::from_static("size"),
            HeaderName::from_static("page"),
            HeaderName::from_static("fields"),
        ])
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::Secrets;
    use axum::{
        body::{to_bytes, Body},
        http::{header, Request, StatusCode},
    };
    use tower::ServiceExt;

    async fn test_state(bearer_secret: &str) -> Arc<AppState> {
        let config = Config {
            base_url: "http://127.0.0.1:8001".to_string(),
            mal_api_url: "https://api.myanimelist.net/v2".to_string(),
            secrets: Secrets {
                mal_client_id: "mal-client".to_string(),
                bearer_secret: bearer_secret.to_string(),
                imagekit_private_key: String::new(),
                llm_api_key: String::new(),
                llm_model_name: "gpt-4".to_string(),
                llm_api_url: String::new(),
                anime_db_url: String::new(),
            },
        };
        setup_state(config).await
    }

    #[tokio::test]
    async fn health_route_is_unauthenticated_while_api_routes_require_auth() {
        let state = test_state("super-secret-token").await;
        let app = build_router_with_cors(state, build_cors_layer(None));

        // /health must succeed with no Authorization header
        let health_req = Request::builder()
            .uri("/health")
            .body(Body::empty())
            .unwrap();
        let health_resp = app.clone().oneshot(health_req).await.unwrap();
        assert_eq!(health_resp.status(), StatusCode::OK);
        let body = to_bytes(health_resp.into_body(), 4096).await.unwrap();
        let json_body: serde_json::Value = serde_json::from_slice(&body).unwrap();
        assert_eq!(json_body["status"], "ok");

        // Protected route without Authorization header must return 401
        let unauth_req = Request::builder()
            .uri("/anime")
            .body(Body::empty())
            .unwrap();
        let unauth_resp = app.clone().oneshot(unauth_req).await.unwrap();
        assert_eq!(unauth_resp.status(), StatusCode::UNAUTHORIZED);

        // Protected route with valid Bearer token must return 200
        let auth_req = Request::builder()
            .uri("/anime")
            .header(header::AUTHORIZATION, "Bearer super-secret-token")
            .body(Body::empty())
            .unwrap();
        let auth_resp = app.oneshot(auth_req).await.unwrap();
        assert_eq!(auth_resp.status(), StatusCode::OK);
    }

    #[tokio::test]
    async fn cors_layer_respects_allowed_origin_and_custom_query_headers() {
        let state = test_state("secret").await;
        let cors = build_cors_layer(Some("https://mwl.example.com, https://admin.example.com"));
        let app = build_router_with_cors(state, cors);

        let preflight = Request::builder()
            .method(Method::OPTIONS)
            .uri("/anime")
            .header(header::ORIGIN, "https://mwl.example.com")
            .header(header::ACCESS_CONTROL_REQUEST_METHOD, "GET")
            .header(
                header::ACCESS_CONTROL_REQUEST_HEADERS,
                "authorization, mal_id, query, size, page, fields",
            )
            .body(Body::empty())
            .unwrap();
        let resp = app.clone().oneshot(preflight).await.unwrap();
        assert_eq!(resp.status(), StatusCode::OK);
        assert_eq!(
            resp.headers()
                .get(header::ACCESS_CONTROL_ALLOW_ORIGIN)
                .and_then(|v| v.to_str().ok()),
            Some("https://mwl.example.com")
        );
        assert_eq!(
            resp.headers()
                .get(header::ACCESS_CONTROL_ALLOW_CREDENTIALS)
                .and_then(|v| v.to_str().ok()),
            Some("true")
        );
        let allow_headers = resp
            .headers()
            .get(header::ACCESS_CONTROL_ALLOW_HEADERS)
            .and_then(|v| v.to_str().ok())
            .unwrap_or("")
            .to_ascii_lowercase();
        for expected in ["authorization", "mal_id", "query", "size", "page", "fields"] {
            assert!(
                allow_headers.contains(expected),
                "expected '{}' in allow-headers '{}'",
                expected,
                allow_headers
            );
        }

        // Unlisted origin must not be reflected
        let disallowed = Request::builder()
            .method(Method::OPTIONS)
            .uri("/anime")
            .header(header::ORIGIN, "https://evil.example.com")
            .header(header::ACCESS_CONTROL_REQUEST_METHOD, "GET")
            .body(Body::empty())
            .unwrap();
        let disallowed_resp = app.oneshot(disallowed).await.unwrap();
        assert!(disallowed_resp
            .headers()
            .get(header::ACCESS_CONTROL_ALLOW_ORIGIN)
            .is_none());
    }
}
