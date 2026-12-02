use std::env::var;
use std::error::Error;
use std::sync::Arc;

use tokio_cron_scheduler::{Job, JobScheduler};

use crate::AppState;

pub async fn run_schedulers(
    state: Arc<AppState>,
) -> Result<JobScheduler, Box<dyn Error + Send + Sync>> {
    let mut sched = JobScheduler::new().await?;
    let cron_anime_links =
        var("ANIME_LINK_CRON").unwrap_or_else(|_| "0 0 0 * * *".to_string());
    println!(
        "Setting up scheduler with cron expression: {}",
        cron_anime_links
    );

    let job = Job::new_async(cron_anime_links.as_str(), move |uuid, mut l| {
        let state = Arc::clone(&state);
        Box::pin(async move {
            println!("Scheduler triggered in-process anime DB sync");
            state.anime_service.anime_link_service.setup_links().await;
            match l.next_tick_for_job(uuid).await {
                Ok(Some(ts)) => println!("Next sync scheduled for {:?}", ts),
                _ => println!("Could not get next tick for sync job"),
            }
        })
    })?;

    sched.add(job).await?;

    sched.set_shutdown_handler(Box::new(|| {
        Box::pin(async move {
            println!("Scheduler shut down");
        })
    }));

    sched.start().await?;
    println!("Scheduler started");
    Ok(sched)
}
