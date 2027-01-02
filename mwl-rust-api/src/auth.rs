use crate::AppState;
use axum::{
    body::Body,
    extract::State,
    http::{header, HeaderMap, Request, StatusCode},
    middleware::Next,
    response::IntoResponse,
    Json,
};
use serde::Serialize;
use std::sync::Arc;

#[derive(Debug, Serialize)]
pub struct ErrorResponse {
    pub status: &'static str,
    pub message: String,
}

fn extract_bearer_token(headers: &HeaderMap) -> Option<String> {
    headers
        .get(header::AUTHORIZATION)
        .and_then(|auth_header| auth_header.to_str().ok())
        .and_then(|token| token.strip_prefix("Bearer "))
        .map(str::trim)
        .filter(|t| !t.is_empty())
        .map(str::to_string)
}

pub async fn auth(
    State(data): State<Arc<AppState>>,
    req: Request<Body>,
    next: Next,
) -> Result<impl IntoResponse, (StatusCode, Json<ErrorResponse>)> {
    let token_opt = extract_bearer_token(req.headers());

    let token_result = token_opt.ok_or_else(|| {
        let json_error = ErrorResponse {
            status: "fail",
            message: "No token found to validate".to_string(),
        };
        (StatusCode::UNAUTHORIZED, Json(json_error))
    });

    let secret = data.config.secrets.bearer_secret.as_ref();
    match token_result {
        Ok(token) => {
            if token == secret {
                Ok(next.run(req).await)
            } else {
                let json_error = ErrorResponse {
                    status: "fail",
                    message: "Provided token is invalid".to_string(),
                };
                Err((StatusCode::UNAUTHORIZED, Json(json_error)))
            }
        }
        Err(err) => Err(err),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use axum::http::HeaderValue;

    #[test]
    fn extract_bearer_token_handles_short_and_malformed_headers_without_panicking() {
        for raw in ["Bearer", "Bearer ", "Bearer   ", "Basic abc", ""] {
            let mut headers = HeaderMap::new();
            headers.insert(header::AUTHORIZATION, HeaderValue::from_static(raw));
            assert_eq!(extract_bearer_token(&headers), None, "header={raw:?}");
        }
        assert_eq!(extract_bearer_token(&HeaderMap::new()), None);
    }

    #[test]
    fn extract_bearer_token_parses_valid_token() {
        let mut headers = HeaderMap::new();
        headers.insert(
            header::AUTHORIZATION,
            HeaderValue::from_static("Bearer  secret-token-123  "),
        );
        assert_eq!(
            extract_bearer_token(&headers),
            Some("secret-token-123".to_string())
        );
    }
}
