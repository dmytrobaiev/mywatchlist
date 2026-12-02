use std::fmt;

#[derive(Clone)]
pub struct Secrets {
    pub mal_client_id: String,
    pub bearer_secret: String,
    pub imagekit_private_key: String,
    pub llm_api_key: String,
    pub llm_model_name: String,
    pub llm_api_url: String,
    pub anime_db_url: String,
}

impl fmt::Debug for Secrets {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Secrets")
            .field("mal_client_id", &"[REDACTED]")
            .field("bearer_secret", &"[REDACTED]")
            .field("imagekit_private_key", &"[REDACTED]")
            .field("llm_api_key", &"[REDACTED]")
            .field("llm_model_name", &self.llm_model_name)
            .field("llm_api_url", &"[REDACTED]")
            .field("anime_db_url", &"[REDACTED]")
            .finish()
    }
}

#[derive(Debug, Clone)]
pub struct Config {
    pub base_url: String,
    pub mal_api_url: String,
    pub secrets: Secrets,
}

pub(crate) fn validate_bearer_secret(secret: String) -> Result<String, &'static str> {
    if secret.trim().is_empty() {
        return Err("BEARER_SECRET must not be empty");
    }
    Ok(secret)
}

impl Config {
    pub fn init() -> Config {
        let bearer_secret = std::env::var("BEARER_SECRET")
            .expect("BEARER_SECRET must be set");
        let bearer_secret = validate_bearer_secret(bearer_secret)
            .expect("BEARER_SECRET must not be empty");
        let mal_client_id =
            std::env::var("MAL_CLIENT_ID").expect("missing MAL_CLIENT_ID");
        let base_url =
            std::env::var("BASE_URL").unwrap_or_else(|_| "http://0.0.0.0:8001".to_string());
        let mal_api_url = std::env::var("MAL_API_URL")
            .unwrap_or_else(|_| "https://api.myanimelist.net/v2".to_string());
        let imagekit_private_key =
            std::env::var("IMAGEKIT_PRIVATE_KEY").unwrap_or_default();
        let llm_api_key = std::env::var("LLM_API_KEY").unwrap_or_default();
        let llm_model_name =
            std::env::var("LLM_MODEL_NAME").unwrap_or_else(|_| "gpt-4".to_string());
        let llm_api_url = std::env::var("LLM_API_URL").unwrap_or_default();
        let anime_db_url = std::env::var("ANIME_DB_URL").unwrap_or_default();

        let secrets = Secrets {
            mal_client_id,
            bearer_secret,
            imagekit_private_key,
            llm_api_key,
            llm_model_name,
            llm_api_url,
            anime_db_url,
        };

        Config {
            secrets,
            base_url,
            mal_api_url,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_empty_and_whitespace_bearer_secret() {
        assert!(validate_bearer_secret(String::new()).is_err());
        assert!(validate_bearer_secret("   \t\n ".to_string()).is_err());
        assert_eq!(
            validate_bearer_secret("super-secret-token".to_string()).unwrap(),
            "super-secret-token"
        );
    }

    #[test]
    fn secrets_debug_redacts_sensitive_fields() {
        let secrets = Secrets {
            mal_client_id: "mal-id-123".to_string(),
            bearer_secret: "bearer-secret-456".to_string(),
            imagekit_private_key: "ik-private-789".to_string(),
            llm_api_key: "sk-llm-secret-000".to_string(),
            llm_model_name: "gpt-4".to_string(),
            llm_api_url: "https://llm.example/v1?key=abc".to_string(),
            anime_db_url: "https://db.example/anime.json?token=xyz".to_string(),
        };

        let rendered = format!("{:?}", secrets);
        assert!(!rendered.contains("mal-id-123"));
        assert!(!rendered.contains("bearer-secret-456"));
        assert!(!rendered.contains("ik-private-789"));
        assert!(!rendered.contains("sk-llm-secret-000"));
        assert!(!rendered.contains("key=abc"));
        assert!(!rendered.contains("token=xyz"));
        assert!(rendered.contains("[REDACTED]"));
        assert!(rendered.contains("gpt-4"));
    }
}
