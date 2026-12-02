use std::collections::HashMap;
use std::fmt;
use std::sync::Arc;
use std::time::Duration;

use serde::{de::DeserializeOwned, Serialize};
use tokio::sync::Mutex;

use crate::config::Config;

const REDIS_CONNECT_TIMEOUT: Duration = Duration::from_secs(5);
const REDIS_OP_TIMEOUT: Duration = Duration::from_secs(2);
pub(crate) const DEFAULT_MEMORY_CACHE_MAX_ENTRIES: usize = 2_048;

#[derive(Clone)]
pub struct CacheService {
    pub config: Config,
    redis: Option<redis::aio::MultiplexedConnection>,
    memory: Arc<Mutex<MemoryCache>>,
}

impl fmt::Debug for CacheService {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("CacheService")
            .field("config", &self.config)
            .field("redis_connected", &self.redis.is_some())
            .finish()
    }
}

#[derive(Debug, Clone)]
struct MemoryCacheEntry {
    data: String,
    expires_at: Option<i64>,
    last_accessed: u64,
}

#[derive(Debug)]
struct MemoryCache {
    entries: HashMap<String, MemoryCacheEntry>,
    max_entries: usize,
    access_counter: u64,
}

impl MemoryCache {
    fn new(max_entries: usize) -> Self {
        Self {
            entries: HashMap::new(),
            max_entries,
            access_counter: 0,
        }
    }

    fn next_tick(&mut self) -> u64 {
        self.access_counter = self.access_counter.saturating_add(1);
        self.access_counter
    }

    fn get(&mut self, key: &str, now: i64) -> Option<String> {
        let is_expired = self
            .entries
            .get(key)
            .and_then(|entry| entry.expires_at)
            .is_some_and(|exp| now >= exp);
        if is_expired {
            self.entries.remove(key);
            return None;
        }
        let tick = self.next_tick();
        let entry = self.entries.get_mut(key)?;
        entry.last_accessed = tick;
        Some(entry.data.clone())
    }

    fn insert(&mut self, key: String, data: String, expires_at: Option<i64>, now: i64) {
        if self.max_entries == 0 {
            return;
        }
        let tick = self.next_tick();
        if let Some(existing) = self.entries.get_mut(&key) {
            existing.data = data;
            existing.expires_at = expires_at;
            existing.last_accessed = tick;
            return;
        }

        if self.entries.len() >= self.max_entries {
            self.entries
                .retain(|_, entry| !entry.expires_at.is_some_and(|exp| now >= exp));
        }

        while self.entries.len() >= self.max_entries {
            let lru_key = self
                .entries
                .iter()
                .min_by_key(|(_, entry)| entry.last_accessed)
                .map(|(k, _)| k.clone());
            match lru_key {
                Some(evict_key) => {
                    self.entries.remove(&evict_key);
                }
                None => break,
            }
        }

        self.entries.insert(
            key,
            MemoryCacheEntry {
                data,
                expires_at,
                last_accessed: tick,
            },
        );
    }

    fn remove(&mut self, key: &str) {
        self.entries.remove(key);
    }

    #[cfg(test)]
    fn len(&self) -> usize {
        self.entries.len()
    }
}

pub(crate) fn redact_redis_url(raw: &str) -> String {
    let Ok(mut url) = reqwest::Url::parse(raw.trim()) else {
        return "[REDACTED_REDIS_URL]".to_string();
    };
    if url.password().is_some() {
        let _ = url.set_password(Some("REDACTED"));
    }
    if url.query().is_some() {
        let pairs: Vec<(String, String)> = url
            .query_pairs()
            .map(|(k, v)| {
                let lower = k.to_ascii_lowercase();
                if lower.contains("pass") || lower.contains("auth") || lower.contains("secret") {
                    (k.into_owned(), "REDACTED".to_string())
                } else {
                    (k.into_owned(), v.into_owned())
                }
            })
            .collect();
        url.query_pairs_mut().clear().extend_pairs(pairs);
    }
    url.to_string()
}

fn compute_expires_at(now: i64, expiry: Option<i64>) -> Option<Option<i64>> {
    match expiry {
        None => Some(None),
        Some(ttl) if ttl <= 0 => None,
        Some(ttl) => Some(Some(now.checked_add(ttl).unwrap_or(i64::MAX))),
    }
}

impl CacheService {
    pub async fn new(config: Config) -> Self {
        let redis_url = std::env::var("REDIS_URL").unwrap_or_default();
        let redis = if !redis_url.is_empty() {
            let safe_url = redact_redis_url(&redis_url);
            match redis::Client::open(redis_url.as_str()) {
                Ok(client) => match tokio::time::timeout(
                    REDIS_CONNECT_TIMEOUT,
                    client.get_multiplexed_tokio_connection(),
                )
                .await
                {
                    Ok(Ok(conn)) => {
                        println!("Connected to Redis at {}", safe_url);
                        Some(conn)
                    }
                    Ok(Err(e)) => {
                        eprintln!(
                            "Failed to connect to Redis at {}: {}, falling back to in-memory",
                            safe_url, e
                        );
                        None
                    }
                    Err(_) => {
                        eprintln!(
                            "Timed out connecting to Redis at {}, falling back to in-memory",
                            safe_url
                        );
                        None
                    }
                },
                Err(e) => {
                    eprintln!(
                        "Invalid Redis URL ({}): {}, falling back to in-memory",
                        safe_url, e
                    );
                    None
                }
            }
        } else {
            None
        };

        CacheService {
            config,
            redis,
            memory: Arc::new(Mutex::new(MemoryCache::new(
                DEFAULT_MEMORY_CACHE_MAX_ENTRIES,
            ))),
        }
    }

    #[cfg(test)]
    pub(crate) fn new_in_memory_with_capacity(config: Config, max_entries: usize) -> Self {
        CacheService {
            config,
            redis: None,
            memory: Arc::new(Mutex::new(MemoryCache::new(max_entries))),
        }
    }

    pub async fn check_health(&self) -> bool {
        if let Some(redis) = &self.redis {
            let mut conn = redis.clone();
            match tokio::time::timeout(
                REDIS_OP_TIMEOUT,
                redis::cmd("PING").query_async::<String>(&mut conn),
            )
            .await
            {
                Ok(Ok(pong)) if pong.eq_ignore_ascii_case("PONG") => {
                    println!("Cache service health check: OK (Redis PING -> PONG)");
                    true
                }
                Ok(Ok(other)) => {
                    eprintln!(
                        "Cache service health check: unexpected Redis PING response: {}",
                        other
                    );
                    false
                }
                Ok(Err(e)) => {
                    eprintln!("Cache service health check: FAILED (Redis PING error: {})", e);
                    false
                }
                Err(_) => {
                    eprintln!("Cache service health check: FAILED (Redis PING timed out)");
                    false
                }
            }
        } else {
            println!("Cache service health check: OK (in-memory fallback)");
            true
        }
    }

    pub async fn get_cache_by_id<T: DeserializeOwned + Clone>(
        &self,
        content_type: &str,
        id: String,
    ) -> Option<T> {
        self.get_by_id(content_type, id, "CACHE").await
    }

    async fn get_by_id<T: DeserializeOwned + Clone>(
        &self,
        content_type: &str,
        id: String,
        pk_type: &str,
    ) -> Option<T> {
        let pk = format!("{}#{}_{}", pk_type, content_type, id);

        if let Some(redis) = &self.redis {
            let mut conn = redis.clone();
            let result: Option<String> = match tokio::time::timeout(
                REDIS_OP_TIMEOUT,
                redis::cmd("GET").arg(&pk).query_async::<Option<String>>(&mut conn),
            )
            .await
            {
                Ok(Ok(val)) => val,
                Ok(Err(e)) => {
                    eprintln!("Redis GET failed for {}: {}", pk, e);
                    None
                }
                Err(_) => {
                    eprintln!("Redis GET timed out for {}", pk);
                    None
                }
            };
            let data = result?;
            let vector: Vec<T> = serde_json::from_str(&data).ok()?;
            return vector.into_iter().next();
        }

        // Fallback: in-memory
        let now = chrono::Utc::now().timestamp();
        let data = {
            let mut store = self.memory.lock().await;
            store.get(&pk, now)?
        };
        let vector: Vec<T> = serde_json::from_str(&data).ok()?;
        vector.into_iter().next()
    }

    pub async fn set_cache_by_id<T: Serialize + Send + Sync>(
        &self,
        content_type: &str,
        id: String,
        data: &T,
        expiry: Option<i64>,
    ) {
        self.set_by_id("CACHE", format!("{}_{}", content_type, id), data, expiry)
            .await;
    }

    pub async fn set_by_id<T: Serialize + Send + Sync>(
        &self,
        pk_type: &str,
        id: String,
        data: &T,
        expiry: Option<i64>,
    ) {
        let pk = format!("{}#{}", pk_type, id);

        let now = chrono::Utc::now().timestamp();
        let Some(expires_at) = compute_expires_at(now, expiry) else {
            self.delete_raw_key(&pk).await;
            return;
        };

        let vec_data = vec![data];
        let Ok(value) = serde_json::to_string(&vec_data) else {
            eprintln!("Failed to serialize cache payload for {}", pk);
            return;
        };

        if let Some(redis) = &self.redis {
            let mut conn = redis.clone();
            let op_result = if let Some(ttl) = expiry {
                tokio::time::timeout(
                    REDIS_OP_TIMEOUT,
                    redis::cmd("SETEX")
                        .arg(&pk)
                        .arg(ttl)
                        .arg(&value)
                        .query_async::<()>(&mut conn),
                )
                .await
            } else {
                tokio::time::timeout(
                    REDIS_OP_TIMEOUT,
                    redis::cmd("SET")
                        .arg(&pk)
                        .arg(&value)
                        .query_async::<()>(&mut conn),
                )
                .await
            };
            match op_result {
                Ok(Ok(())) => {}
                Ok(Err(e)) => eprintln!("Redis SET failed for {}: {}", pk, e),
                Err(_) => eprintln!("Redis SET timed out for {}", pk),
            }
            return;
        }

        // Fallback: in-memory
        let mut store = self.memory.lock().await;
        store.insert(pk, value, expires_at, now);
    }

    pub async fn delete_by_id(&self, content_type: &str, id: String) {
        let pk = format!("CACHE#{}_{}", content_type, id);
        self.delete_raw_key(&pk).await;
    }

    async fn delete_raw_key(&self, pk: &str) {
        if let Some(redis) = &self.redis {
            let mut conn = redis.clone();
            match tokio::time::timeout(
                REDIS_OP_TIMEOUT,
                redis::cmd("DEL").arg(pk).query_async::<()>(&mut conn),
            )
            .await
            {
                Ok(Ok(())) => {}
                Ok(Err(e)) => eprintln!("Redis DEL failed for {}: {}", pk, e),
                Err(_) => eprintln!("Redis DEL timed out for {}", pk),
            }
            return;
        }

        let mut store = self.memory.lock().await;
        store.remove(pk);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::Secrets;

    fn test_config() -> Config {
        Config {
            base_url: "http://127.0.0.1:8001".to_string(),
            mal_api_url: "https://api.myanimelist.net/v2".to_string(),
            secrets: Secrets {
                mal_client_id: "mal".to_string(),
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
    fn redact_redis_url_masks_credentials_and_handles_invalid_urls() {
        let with_user = redact_redis_url("redis://default:s3cr3t-pass@redis.internal:6379/0");
        assert!(!with_user.contains("s3cr3t-pass"));
        assert!(with_user.contains("REDACTED"));
        assert!(with_user.contains("redis.internal:6379"));

        let password_only = redact_redis_url("rediss://:another-secret@cache.example:6380");
        assert!(!password_only.contains("another-secret"));
        assert!(password_only.contains("REDACTED"));

        let query_secret =
            redact_redis_url("redis://cache.example:6379/0?password=query-secret&db=1");
        assert!(!query_secret.contains("query-secret"));
        assert!(query_secret.contains("REDACTED"));

        let no_secret = redact_redis_url("redis://127.0.0.1:6379/0");
        assert_eq!(no_secret, "redis://127.0.0.1:6379/0");

        let invalid = redact_redis_url("redis://:raw-secret@bad host");
        assert!(!invalid.contains("raw-secret"));
        assert_eq!(invalid, "[REDACTED_REDIS_URL]");
    }

    #[tokio::test]
    async fn memory_cache_enforces_max_entries_cap_with_lru_eviction() {
        let cache = CacheService::new_in_memory_with_capacity(test_config(), 3);

        cache
            .set_cache_by_id("anime", "1".to_string(), &"one".to_string(), Some(3600))
            .await;
        cache
            .set_cache_by_id("anime", "2".to_string(), &"two".to_string(), Some(3600))
            .await;
        cache
            .set_cache_by_id("anime", "3".to_string(), &"three".to_string(), Some(3600))
            .await;

        // Touch key "1" so key "2" becomes the least recently used entry
        let hit: Option<String> = cache.get_cache_by_id("anime", "1".to_string()).await;
        assert_eq!(hit.as_deref(), Some("one"));

        // Inserting key "4" must evict LRU key "2" and stay within cap 3
        cache
            .set_cache_by_id("anime", "4".to_string(), &"four".to_string(), Some(3600))
            .await;

        assert_eq!(cache.memory.lock().await.len(), 3);
        assert_eq!(
            cache.get_cache_by_id::<String>("anime", "2".to_string()).await,
            None
        );
        assert_eq!(
            cache.get_cache_by_id::<String>("anime", "1".to_string()).await.as_deref(),
            Some("one")
        );
        assert_eq!(
            cache.get_cache_by_id::<String>("anime", "3".to_string()).await.as_deref(),
            Some("three")
        );
        assert_eq!(
            cache.get_cache_by_id::<String>("anime", "4".to_string()).await.as_deref(),
            Some("four")
        );
    }

    #[test]
    fn memory_cache_purges_expired_entries_before_evicting_live_ones() {
        let mut cache = MemoryCache::new(2);
        cache.insert("expired".to_string(), "v1".to_string(), Some(100), 50);
        cache.insert("live".to_string(), "v2".to_string(), Some(500), 50);

        // At t=200, "expired" is stale and must be purged before evicting "live"
        cache.insert("new".to_string(), "v3".to_string(), Some(500), 200);

        assert_eq!(cache.len(), 2);
        assert_eq!(cache.get("expired", 200), None);
        assert_eq!(cache.get("live", 200).as_deref(), Some("v2"));
        assert_eq!(cache.get("new", 200).as_deref(), Some("v3"));
    }

    #[tokio::test]
    async fn memory_cache_handles_non_positive_ttl_and_checked_i64_overflow() {
        let cache = CacheService::new_in_memory_with_capacity(test_config(), 8);

        cache
            .set_cache_by_id("anime", "10".to_string(), &"initial".to_string(), Some(60))
            .await;
        assert_eq!(
            cache.get_cache_by_id::<String>("anime", "10".to_string()).await.as_deref(),
            Some("initial")
        );

        // ttl <= 0 must not cache and must evict any stale value
        cache
            .set_cache_by_id("anime", "10".to_string(), &"stale".to_string(), Some(0))
            .await;
        assert_eq!(
            cache.get_cache_by_id::<String>("anime", "10".to_string()).await,
            None
        );

        cache
            .set_cache_by_id("anime", "11".to_string(), &"neg".to_string(), Some(-5))
            .await;
        assert_eq!(
            cache.get_cache_by_id::<String>("anime", "11".to_string()).await,
            None
        );

        // i64::MAX TTL must not overflow/panic even with overflow-checks = true
        cache
            .set_cache_by_id(
                "anime",
                "12".to_string(),
                &"far-future".to_string(),
                Some(i64::MAX),
            )
            .await;
        assert_eq!(
            cache.get_cache_by_id::<String>("anime", "12".to_string()).await.as_deref(),
            Some("far-future")
        );
    }

    #[tokio::test]
    async fn check_health_returns_true_for_in_memory_fallback() {
        let cache = CacheService::new_in_memory_with_capacity(test_config(), 4);
        assert!(cache.check_health().await);
    }
}
