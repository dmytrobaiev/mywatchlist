use std::time::Duration;

use crate::config::Config;
use crate::model::Anime;

const MAL_REQUEST_TIMEOUT: Duration = Duration::from_secs(15);

#[derive(Debug, Clone)]
pub struct MalAPI {
    pub config: Config,
    pub client: reqwest::Client,
}

impl MalAPI {
    pub async fn get_anime_details(
        &self,
        id: i64,
    ) -> Result<Anime, Box<dyn std::error::Error + Send + Sync>> {
        let fields = "?fields=alternative_titles,mean,media_type,status,start_season,related_anime";
        let url = format!("{}/anime/{}{}", self.config.mal_api_url, id, fields);
        let response = self
            .client
            .get(&url)
            .timeout(MAL_REQUEST_TIMEOUT)
            .header("X-MAL-Client-ID", &self.config.secrets.mal_client_id)
            .send()
            .await?;

        let status = response.status();
        let body = response.text().await?;
        if !status.is_success() {
            return Err(format!(
                "MAL API request for anime {} failed with status {}: {}",
                id, status, body
            )
            .into());
        }

        let anime: Anime = serde_json::from_str(&body)?;
        Ok(anime)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::Secrets;
    use crate::model::RelationType;
    use axum::{http::StatusCode, routing::get, Router};

    fn test_config(base_url: String) -> Config {
        Config {
            base_url: "http://127.0.0.1:8001".to_string(),
            mal_api_url: base_url,
            secrets: Secrets {
                mal_client_id: "test-client".to_string(),
                bearer_secret: "secret".to_string(),
                imagekit_private_key: String::new(),
                llm_api_key: String::new(),
                llm_model_name: "gpt-4".to_string(),
                llm_api_url: String::new(),
                anime_db_url: String::new(),
            },
        }
    }

    #[tokio::test]
    async fn get_anime_details_rejects_non_2xx_and_parses_optional_fields() {
        let app = Router::new()
            .route(
                "/anime/1",
                get(|| async {
                    (
                        StatusCode::OK,
                        r#"{
                            "id": 1,
                            "title": "Cowboy Bebop",
                            "main_picture": {"medium": "https://img/m.jpg"},
                            "related_anime": [
                                {
                                    "node": {"id": 5, "title": "Movie"},
                                    "relation_type": "brand_new_relation",
                                    "relation_type_formatted": "Brand New"
                                }
                            ]
                        }"#,
                    )
                }),
            )
            .route(
                "/anime/404",
                get(|| async { (StatusCode::NOT_FOUND, r#"{"error":"not_found"}"#) }),
            );

        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let server = tokio::spawn(async move {
            let _ = axum::serve(listener, app).await;
        });

        let api = MalAPI {
            config: test_config(format!("http://{}", addr)),
            client: reqwest::Client::new(),
        };

        let anime = api.get_anime_details(1).await.unwrap();
        assert_eq!(anime.id, 1);
        assert_eq!(anime.main_picture.as_ref().unwrap().large, None);
        let related = anime.related_anime.unwrap();
        assert!(related[0].node.main_picture.is_none());
        assert_eq!(related[0].relation_type, RelationType::Unknown);

        let err = api.get_anime_details(404).await.unwrap_err();
        assert!(err.to_string().contains("404"));

        server.abort();
    }
}
