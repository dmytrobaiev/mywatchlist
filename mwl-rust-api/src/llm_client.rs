use std::time::Duration;

use serde_json::{json, Value};

use crate::{config::Config, model::OpenAIResponse};

const LLM_REQUEST_TIMEOUT: Duration = Duration::from_secs(60);

#[derive(Debug, Clone)]
pub struct LLMClient {
    pub config: Config,
    pub client: reqwest::Client,
}

impl LLMClient {
    pub(crate) fn build_request_body(&self, system: &str, prompt: &str) -> Value {
        json!({
            "model": self.config.secrets.llm_model_name,
            "messages": [
                {"role": "system", "content": system},
                {"role": "user", "content": prompt}
            ],
            "response_format": { "type": "json_object" },
            "temperature": 0.6,
            "top_p": 0.7,
            "max_tokens": 4096,
            "stream": false
        })
    }

    pub async fn talk(
        &self,
        system: &str,
        prompt: &str,
    ) -> Result<String, Box<dyn std::error::Error + Send + Sync>> {
        let llm_api_key = self.config.secrets.llm_api_key.as_str();
        let api_url = self.config.secrets.llm_api_url.as_str();

        if api_url.is_empty() || llm_api_key.is_empty() {
            return Err("LLM API not configured (LLM_API_URL or LLM_API_KEY is empty)".into());
        }

        println!("Calling LLM...");

        let request_body = self.build_request_body(system, prompt);

        let res = self
            .client
            .post(api_url)
            .timeout(LLM_REQUEST_TIMEOUT)
            .header("Authorization", format!("Bearer {}", llm_api_key))
            .header("Content-Type", "application/json")
            .json(&request_body)
            .send()
            .await?;

        let status = res.status();
        let text = res.text().await?;

        if !status.is_success() {
            println!("LLM API failed with status {}: {}", status, text);
            return Err(format!("LLM API failed with status {}: {}", status, text).into());
        }

        let response: OpenAIResponse = serde_json::from_str(&text)
            .map_err(|e| format!("Failed to parse JSON: {} | Response Text: '{}'", e, text))?;

        if let Some(content) = response
            .choices
            .first()
            .and_then(|choice| choice.message.content.as_deref())
            .filter(|c| !c.trim().is_empty())
        {
            Ok(content.to_string())
        } else {
            Err(format!("LLM API returned empty or missing content! Response: {}", text).into())
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::Secrets;
    use axum::{routing::post, Json, Router};

    fn test_client(api_url: String) -> LLMClient {
        LLMClient {
            config: Config {
                base_url: "http://127.0.0.1:8001".to_string(),
                mal_api_url: "https://api.myanimelist.net/v2".to_string(),
                secrets: Secrets {
                    mal_client_id: "mal".to_string(),
                    bearer_secret: "secret".to_string(),
                    imagekit_private_key: String::new(),
                    llm_api_key: "sk-test".to_string(),
                    llm_model_name: "gpt-4o-mini".to_string(),
                    llm_api_url: api_url,
                    anime_db_url: String::new(),
                },
            },
            client: reqwest::Client::new(),
        }
    }

    #[test]
    fn request_body_sets_json_object_response_format() {
        let client = test_client("http://127.0.0.1/v1".to_string());
        let body = client.build_request_body("sys", "usr");
        assert_eq!(body["response_format"], json!({ "type": "json_object" }));
        assert_eq!(body["model"], json!("gpt-4o-mini"));
    }

    #[tokio::test]
    async fn talk_rejects_null_message_content_gracefully() {
        let app = Router::new().route(
            "/chat",
            post(|Json(payload): Json<Value>| async move {
                assert_eq!(payload["response_format"], json!({ "type": "json_object" }));
                Json(json!({
                    "choices": [
                        {
                            "index": 0,
                            "message": { "role": "assistant", "content": null },
                            "finish_reason": "content_filter"
                        }
                    ]
                }))
            }),
        );

        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let server = tokio::spawn(async move {
            let _ = axum::serve(listener, app).await;
        });

        let client = test_client(format!("http://{}/chat", addr));
        let err = client.talk("sys", "prompt").await.unwrap_err();
        assert!(err.to_string().contains("empty or missing content"));

        server.abort();
    }
}
