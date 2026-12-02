use crate::{
    config::Config,
    model::{ApiError, File},
};
use reqwest::{multipart, Response, Url};
use serde::{Deserialize, Serialize};

pub struct FileStorageService {
    pub config: Config,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SignedURLResponse {
    #[serde(rename(serialize = "signedURL", deserialize = "signedURL"))]
    pub signed_url: String,
}

pub(crate) fn validate_image_file(file: &File) -> Result<&'static str, ApiError> {
    let mime = file
        .content_type
        .split(';')
        .next()
        .unwrap_or("")
        .trim()
        .to_ascii_lowercase();

    let (canonical_mime, matches_magic) = match mime.as_str() {
        "image/jpeg" => (
            "image/jpeg",
            file.content.len() >= 3 && file.content[..3] == [0xFF, 0xD8, 0xFF],
        ),
        "image/png" => (
            "image/png",
            file.content.len() >= 8
                && file.content[..8] == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
        ),
        "image/webp" => (
            "image/webp",
            file.content.len() >= 12
                && &file.content[..4] == b"RIFF"
                && &file.content[8..12] == b"WEBP",
        ),
        _ => {
            return Err(ApiError::BadRequest(
                "Unsupported image MIME type; allowed: image/jpeg, image/png, image/webp"
                    .to_string(),
            ));
        }
    };

    if !matches_magic {
        return Err(ApiError::BadRequest(
            "Image content does not match declared MIME type".to_string(),
        ));
    }

    Ok(canonical_mime)
}

pub(crate) fn find_matching_file<'a>(
    files: &'a [serde_json::Value],
    expected_path: &str,
) -> Option<&'a serde_json::Value> {
    files.iter().find(|file| {
        file.get("filePath")
            .and_then(|v| v.as_str())
            .is_some_and(|fp| fp == expected_path)
    })
}

pub(crate) fn find_matching_file_id<'a>(
    files: &'a [serde_json::Value],
    expected_path: &str,
) -> Option<&'a str> {
    find_matching_file(files, expected_path)?
        .get("fileId")
        .and_then(|v| v.as_str())
        .filter(|id| {
            !id.is_empty()
                && !id.contains('/')
                && !id.contains('?')
                && !id.contains('#')
                && !id.contains("..")
        })
}

impl FileStorageService {
    fn is_configured(&self) -> bool {
        !self.config.secrets.imagekit_private_key.is_empty()
    }

    async fn search_files(&self, expected_path: &str) -> Result<Vec<serde_json::Value>, ApiError> {
        let private_key = &self.config.secrets.imagekit_private_key;
        let client = reqwest::Client::new();
        let search_response = client
            .get("https://api.imagekit.io/v1/files")
            .query(&[("path", expected_path)])
            .basic_auth(private_key, Some(""))
            .send()
            .await
            .map_err(|e| ApiError::Upstream(format!("ImageKit search request failed: {}", e)))?;

        if !search_response.status().is_success() {
            let status = search_response.status();
            let text = search_response.text().await.unwrap_or_default();
            return Err(ApiError::Upstream(format!(
                "ImageKit search failed with status {}: {}",
                status, text
            )));
        }

        search_response
            .json::<Vec<serde_json::Value>>()
            .await
            .map_err(|e| ApiError::Upstream(format!("Failed to parse ImageKit search response: {}", e)))
    }

    pub async fn get_image_url(
        &self,
        image_type: String,
        image_path: String,
        _expiry: i64,
    ) -> Result<SignedURLResponse, ApiError> {
        if !self.is_configured() {
            return Ok(SignedURLResponse {
                signed_url: String::new(),
            });
        }

        let expected_path = format!("/{}/{}", image_type, image_path);
        let files = self.search_files(&expected_path).await?;
        let Some(matched_file) = find_matching_file(&files, &expected_path) else {
            return Ok(SignedURLResponse {
                signed_url: String::new(),
            });
        };

        let url = matched_file
            .get("url")
            .and_then(|v| v.as_str())
            .filter(|u| !u.is_empty())
            .map(ToString::to_string)
            .unwrap_or_else(|| format!("https://ik.imagekit.io/mwl/{}/{}", image_type, image_path));

        Ok(SignedURLResponse { signed_url: url })
    }

    pub async fn save_image(
        &self,
        image_type: String,
        image_path: String,
        file: File,
    ) -> Result<(), ApiError> {
        let canonical_mime = validate_image_file(&file)?;

        if !self.is_configured() {
            println!("ImageKit not configured, skipping save");
            return Ok(());
        }

        let private_key = &self.config.secrets.imagekit_private_key;
        let folder = format!("/{}", image_type);

        let part = multipart::Part::bytes(file.content)
            .file_name(file.file_name)
            .mime_str(canonical_mime)
            .map_err(|e| ApiError::BadRequest(format!("Invalid MIME type: {}", e)))?;

        let form = multipart::Form::new()
            .text("fileName", image_path)
            .text("folder", folder)
            .text("useUniqueFileName", "false")
            .part("file", part);

        let url = "https://upload.imagekit.io/api/v1/files/upload";
        println!("Uploading to ImageKit: {}", url);

        let client = reqwest::Client::new();
        let response = client
            .post(url)
            .basic_auth(private_key, Some(""))
            .multipart(form)
            .send()
            .await
            .map_err(|e| ApiError::Upstream(format!("ImageKit upload request failed: {}", e)))?;
        validate_response(response).await?;
        Ok(())
    }

    pub async fn delete_image(
        &self,
        image_type: String,
        image_path: String,
    ) -> Result<(), ApiError> {
        if !self.is_configured() {
            println!("ImageKit not configured, skipping delete");
            return Ok(());
        }

        let private_key = &self.config.secrets.imagekit_private_key;
        let expected_path = format!("/{}/{}", image_type, image_path);

        let files = self.search_files(&expected_path).await?;
        if let Some(file_id) = find_matching_file_id(&files, &expected_path) {
            let mut delete_url = Url::parse("https://api.imagekit.io/v1/files")
                .map_err(|e| ApiError::Internal(format!("Invalid ImageKit base URL: {}", e)))?;
            delete_url
                .path_segments_mut()
                .map_err(|_| {
                    ApiError::Internal("Failed to construct ImageKit delete URL".to_string())
                })?
                .push(file_id);

            println!("Deleting from ImageKit: {}", delete_url);
            let client = reqwest::Client::new();
            let response = client
                .delete(delete_url)
                .basic_auth(private_key, Some(""))
                .send()
                .await
                .map_err(|e| {
                    ApiError::Upstream(format!("ImageKit delete request failed: {}", e))
                })?;
            validate_response(response).await?;
        } else {
            println!("File not found on ImageKit: {}", expected_path);
        }
        Ok(())
    }
}

async fn validate_response(response: Response) -> Result<String, ApiError> {
    let status = response.status();
    let text = response
        .text()
        .await
        .map_err(|e| ApiError::Upstream(format!("Failed to read ImageKit response body: {}", e)))?;
    println!("Status: {:?}", status);
    if status.is_success() {
        Ok(text)
    } else {
        Err(ApiError::Upstream(format!(
            "ImageKit operation failed with status {}: {}",
            status, text
        )))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn validate_image_file_accepts_valid_jpeg_png_webp() {
        let jpeg = File {
            content: vec![0xFF, 0xD8, 0xFF, 0xE0, 0x00],
            content_type: "image/jpeg".to_string(),
            file_name: "a.jpg".to_string(),
        };
        assert_eq!(validate_image_file(&jpeg).unwrap(), "image/jpeg");

        let png = File {
            content: vec![0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00],
            content_type: "IMAGE/PNG; charset=binary".to_string(),
            file_name: "a.png".to_string(),
        };
        assert_eq!(validate_image_file(&png).unwrap(), "image/png");

        let webp = File {
            content: b"RIFF\x24\x00\x00\x00WEBPVP8 ".to_vec(),
            content_type: "image/webp".to_string(),
            file_name: "a.webp".to_string(),
        };
        assert_eq!(validate_image_file(&webp).unwrap(), "image/webp");
    }

    #[test]
    fn validate_image_file_rejects_disallowed_mime_and_mismatched_magic() {
        let svg = File {
            content: b"<svg onload=alert(1)></svg>".to_vec(),
            content_type: "image/svg+xml".to_string(),
            file_name: "x.svg".to_string(),
        };
        assert!(matches!(
            validate_image_file(&svg),
            Err(ApiError::BadRequest(_))
        ));

        let spoofed_png = File {
            content: b"<html>not a png</html>".to_vec(),
            content_type: "image/png".to_string(),
            file_name: "fake.png".to_string(),
        };
        assert!(matches!(
            validate_image_file(&spoofed_png),
            Err(ApiError::BadRequest(_))
        ));

        let empty_jpeg = File {
            content: Vec::new(),
            content_type: "image/jpeg".to_string(),
            file_name: "empty.jpg".to_string(),
        };
        assert!(matches!(
            validate_image_file(&empty_jpeg),
            Err(ApiError::BadRequest(_))
        ));
    }

    #[test]
    fn find_matching_file_id_requires_exact_file_path_match() {
        let files = vec![
            json!({"fileId": "wrong-1", "filePath": "/user-bgs/public/other.image"}),
            json!({"fileId": "wrong-prefix", "filePath": "/user-bgs/public/abc.image.bak"}),
            json!({"fileId": "exact-id", "filePath": "/user-bgs/public/abc.image"}),
        ];

        assert_eq!(
            find_matching_file_id(&files, "/user-bgs/public/abc.image"),
            Some("exact-id")
        );
        assert_eq!(
            find_matching_file_id(&files, "/user-bgs/public/missing.image"),
            None
        );

        let unsafe_id_files = vec![
            json!({"fileId": "../evil", "filePath": "/user-bgs/public/abc.image"}),
        ];
        assert_eq!(
            find_matching_file_id(&unsafe_id_files, "/user-bgs/public/abc.image"),
            None
        );
    }
}
