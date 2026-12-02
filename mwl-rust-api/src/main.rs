use config::Config;
use dotenvy::dotenv;

mod anime_link_service;
mod anime_service;
mod auth;
mod cache_service;
mod config;
mod file_storage_service;
mod handlers;
mod image_service;
mod llm_client;
mod mal_api;
mod model;
mod model_dto;
mod routes;
mod scheduler_service;

pub struct AppState {
    pub config: Config,
    pub image_service: image_service::ImageService,
    pub anime_service: anime_service::AnimeService,
}

#[tokio::main]
async fn main() {
    dotenv().ok();

    let config = Config::init();
    let state = routes::setup_state(config).await;
    let app = routes::build_router(state.clone());

    let port = std::env::var("PORT").unwrap_or_else(|_| "8001".to_string());
    let addr = format!("0.0.0.0:{}", port);
    let listener = tokio::net::TcpListener::bind(&addr)
        .await
        .expect("Failed to bind TCP listener");
    println!("MWL API server started at http://{}", addr);

    // Populate the anime link database in the background so the listener and /health are live immediately.
    let initial_sync_state = state.clone();
    tokio::spawn(async move {
        initial_sync_state
            .anime_service
            .anime_link_service
            .setup_links()
            .await;
    });

    // Retain the JobScheduler handle for the lifetime of the server.
    let mut scheduler = match scheduler_service::run_schedulers(state).await {
        Ok(sched) => Some(sched),
        Err(e) => {
            eprintln!("Failed to start scheduler: {}", e);
            None
        }
    };

    axum::serve(listener, app)
        .await
        .expect("MWL API server exited with error");

    if let Some(ref mut sched) = scheduler {
        let _ = sched.shutdown().await;
    }
}
