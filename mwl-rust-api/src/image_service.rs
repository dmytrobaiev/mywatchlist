use crate::{
    cache_service::CacheService,
    file_storage_service::{validate_image_file, FileStorageService, SignedURLResponse},
    model::{ApiError, File},
};

pub struct ImageService {
    pub storage_service: FileStorageService,
    pub cache_service: CacheService,
}

impl ImageService {
    pub async fn get_image_url(
        &self,
        image_type: String,
        image_id: String,
    ) -> Result<SignedURLResponse, ApiError> {
        validate_image_type(&image_type)?;
        validate_image_id(&image_id)?;

        let cached_image: Option<SignedURLResponse> = self
            .cache_service
            .get_cache_by_id(image_type.as_str(), image_id.clone())
            .await;

        if let Some(response) = cached_image {
            if !response.signed_url.is_empty() {
                return Ok(response);
            }
        }

        let expiry = 3600 * 24 * 30;
        let image_path = public_image(&image_id);
        let signed_url_response = self
            .storage_service
            .get_image_url(image_type.clone(), image_path, expiry)
            .await?;

        if !signed_url_response.signed_url.is_empty() {
            self.cache_service
                .set_cache_by_id(&image_type, image_id, &signed_url_response, Some(expiry))
                .await;
        }
        Ok(signed_url_response)
    }

    pub async fn save_image(
        &self,
        image_type: String,
        image_id: String,
        file: File,
    ) -> Result<(), ApiError> {
        validate_image_type(&image_type)?;
        validate_image_id(&image_id)?;
        validate_image_file(&file)?;

        let image_path = public_image(&image_id);
        self.storage_service
            .save_image(image_type.clone(), image_path, file)
            .await?;
        self.cache_service
            .delete_by_id(image_type.as_str(), image_id)
            .await;
        Ok(())
    }

    pub async fn delete_image(
        &self,
        image_type: String,
        image_id: String,
    ) -> Result<(), ApiError> {
        validate_image_type(&image_type)?;
        validate_image_id(&image_id)?;

        let image_path = public_image(&image_id);
        self.storage_service
            .delete_image(image_type.clone(), image_path)
            .await?;
        self.cache_service
            .delete_by_id(image_type.as_str(), image_id)
            .await;
        Ok(())
    }
}

pub(crate) fn validate_image_type(image_type: &str) -> Result<(), ApiError> {
    if image_type == "user-bgs" {
        Ok(())
    } else {
        Err(ApiError::BadRequest("Invalid image type".to_string()))
    }
}

pub(crate) fn validate_image_id(image_id: &str) -> Result<(), ApiError> {
    if image_id.is_empty()
        || image_id.len() > 128
        || !image_id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
    {
        return Err(ApiError::BadRequest("Invalid image id".to_string()));
    }
    Ok(())
}

fn public_image(image_id: &str) -> String {
    format!("public/{}.image", image_id)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::{Config, Secrets};

    fn test_config() -> Config {
        Config {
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
        }
    }

    #[test]
    fn validate_image_type_accepts_only_user_bgs() {
        assert!(validate_image_type("user-bgs").is_ok());
        assert!(matches!(
            validate_image_type("other"),
            Err(ApiError::BadRequest(_))
        ));
        assert!(matches!(
            validate_image_type("../user-bgs"),
            Err(ApiError::BadRequest(_))
        ));
        assert!(matches!(
            validate_image_type(""),
            Err(ApiError::BadRequest(_))
        ));
    }

    #[test]
    fn validate_image_id_rejects_traversal_and_injection() {
        assert!(validate_image_id("user_123-ABC").is_ok());
        assert!(validate_image_id(&"a".repeat(128)).is_ok());

        for bad in [
            "",
            "../secret",
            "..%2fsecret",
            "dir/file",
            "dir\\file",
            "id?path=/",
            "id&limit=100",
            "id#fragment",
            "name.png",
            "has space",
            "null\0byte",
            &"a".repeat(129),
        ] {
            assert!(
                matches!(validate_image_id(bad), Err(ApiError::BadRequest(_))),
                "expected '{}' to be rejected",
                bad
            );
        }
    }

    #[tokio::test]
    async fn get_image_url_does_not_cache_empty_signed_url() {
        let config = test_config();
        let cache = CacheService::new(config.clone()).await;
        let service = ImageService {
            storage_service: FileStorageService { config },
            cache_service: cache.clone(),
        };

        let resp = service
            .get_image_url("user-bgs".to_string(), "valid_user_1".to_string())
            .await
            .unwrap();
        assert!(resp.signed_url.is_empty());

        let cached: Option<SignedURLResponse> = cache
            .get_cache_by_id("user-bgs", "valid_user_1".to_string())
            .await;
        assert!(cached.is_none());
    }

    #[tokio::test]
    async fn save_image_rejects_invalid_type_id_and_mime_without_panicking() {
        let config = test_config();
        let cache = CacheService::new(config.clone()).await;
        let service = ImageService {
            storage_service: FileStorageService { config },
            cache_service: cache,
        };

        let png_bytes = vec![0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00];
        let err = service
            .save_image(
                "invalid-type".to_string(),
                "valid_id".to_string(),
                File {
                    content: png_bytes.clone(),
                    content_type: "image/png".to_string(),
                    file_name: "a.png".to_string(),
                },
            )
            .await
            .unwrap_err();
        assert!(matches!(err, ApiError::BadRequest(_)));

        let err = service
            .save_image(
                "user-bgs".to_string(),
                "../escape".to_string(),
                File {
                    content: png_bytes,
                    content_type: "image/png".to_string(),
                    file_name: "a.png".to_string(),
                },
            )
            .await
            .unwrap_err();
        assert!(matches!(err, ApiError::BadRequest(_)));

        let err = service
            .save_image(
                "user-bgs".to_string(),
                "valid_id".to_string(),
                File {
                    content: b"<svg></svg>".to_vec(),
                    content_type: "image/svg+xml".to_string(),
                    file_name: "x.svg".to_string(),
                },
            )
            .await
            .unwrap_err();
        assert!(matches!(err, ApiError::BadRequest(_)));
    }
}
