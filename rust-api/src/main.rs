//! Rust half of the benchmark: axum + sqlx (Postgres).
//!
//! Every SQL string here is byte-identical to the one in `dox_api/lib/app/http/
//! controllers/bench.controller.dart` (only the placeholder syntax differs:
//! `$1` here, `@name` in Dox). Endpoints and JSON shapes are identical too.

use std::net::SocketAddr;

use axum::{
    extract::{Path, Query, State},
    http::StatusCode,
    response::{IntoResponse, Response},
    routing::{get, post},
    Json, Router,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sqlx::{postgres::PgPoolOptions, FromRow, PgPool};

// ---------------------------------------------------------------------------
// SQL (see the Dart twin)
// ---------------------------------------------------------------------------

const SQL_PING: &str = "SELECT 1";

const SQL_ITEM: &str =
    "SELECT id, category_id, title, slug, score, views, status FROM items WHERE id = $1";

const SQL_LIST: &str = "SELECT id, category_id, title, slug, score, views, status \
     FROM items ORDER BY id LIMIT $1 OFFSET $2";

const SQL_SEARCH: &str = "SELECT id, category_id, title, slug, score, views, status \
     FROM items WHERE title ILIKE '%' || $1 || '%' ORDER BY id LIMIT $2";

const SQL_DETAIL: &str = "SELECT i.id, i.category_id, i.title, i.slug, i.score, i.views, i.status, \
       c.name AS category, \
       COALESCE((SELECT array_agg(t.name ORDER BY t.name) \
                 FROM item_tags it JOIN tags t ON t.id = it.tag_id \
                 WHERE it.item_id = i.id), '{}') AS tags \
     FROM items i JOIN categories c ON c.id = i.category_id \
     WHERE i.id = $1";

const SQL_BY_CATEGORY: &str = "SELECT id, category_id, title, slug, score, views, status \
     FROM items WHERE category_id = $1 ORDER BY created_at DESC LIMIT $2";

const SQL_AGGREGATE: &str = "SELECT i.category_id, c.name AS category, count(*) AS total, \
       avg(i.score)::float8 AS avg_score, sum(i.views)::bigint AS total_views \
     FROM items i JOIN categories c ON c.id = i.category_id \
     GROUP BY i.category_id, c.name ORDER BY total DESC LIMIT 20";

const SQL_INSERT: &str = "INSERT INTO items (category_id, title, slug, body, score, status) \
     VALUES ($1, $2, $3, $4, $5, $6) RETURNING id";

// ---------------------------------------------------------------------------
// Rows
// ---------------------------------------------------------------------------

#[derive(Clone)]
struct AppState {
    db: PgPool,
}

#[derive(Debug, Serialize, FromRow)]
struct Item {
    id: i64,
    category_id: i32,
    title: String,
    slug: String,
    score: i32,
    views: i32,
    status: String,
}

#[derive(Debug, Serialize, FromRow)]
struct ItemDetail {
    id: i64,
    category_id: i32,
    title: String,
    slug: String,
    score: i32,
    views: i32,
    status: String,
    category: String,
    tags: Vec<String>,
}

#[derive(Debug, Serialize, FromRow)]
struct CategoryStat {
    category_id: i32,
    category: String,
    total: i64,
    avg_score: f64,
    total_views: i64,
}

// ---------------------------------------------------------------------------
// Errors
// ---------------------------------------------------------------------------

#[derive(Debug)]
struct AppError(String);

impl From<sqlx::Error> for AppError {
    fn from(error: sqlx::Error) -> Self {
        AppError(error.to_string())
    }
}

impl IntoResponse for AppError {
    fn into_response(self) -> Response {
        (
            StatusCode::INTERNAL_SERVER_ERROR,
            Json(json!({ "error": self.0 })),
        )
            .into_response()
    }
}

// ---------------------------------------------------------------------------
// Query params
// ---------------------------------------------------------------------------

#[derive(Debug, Deserialize)]
struct ListParams {
    limit: Option<i64>,
    offset: Option<i64>,
}

#[derive(Debug, Deserialize)]
struct SearchParams {
    q: Option<String>,
    limit: Option<i64>,
}

#[derive(Debug, Deserialize)]
struct NewItem {
    category_id: i32,
    title: String,
    slug: String,
    body: Option<String>,
    score: Option<i32>,
    status: Option<String>,
}

fn limit_or(value: Option<i64>, default: i64) -> i64 {
    value.unwrap_or(default).clamp(1, 200)
}

fn offset_or(value: Option<i64>) -> i64 {
    value.unwrap_or(0).max(0)
}

// ---------------------------------------------------------------------------
// Handlers
// ---------------------------------------------------------------------------

async fn health() -> Json<Value> {
    Json(json!({ "ok": true }))
}

async fn ping(State(state): State<AppState>) -> Result<Json<Value>, AppError> {
    sqlx::query_scalar::<_, i32>(SQL_PING)
        .fetch_one(&state.db)
        .await?;
    Ok(Json(json!({ "ok": true })))
}

async fn item(
    State(state): State<AppState>,
    Path(id): Path<i64>,
) -> Result<Json<Value>, AppError> {
    let row: Option<Item> = sqlx::query_as(SQL_ITEM)
        .bind(id)
        .fetch_optional(&state.db)
        .await?;

    match row {
        Some(item) => Ok(Json(json!(item))),
        None => Err(AppError("not found".into())),
    }
}

async fn list(
    State(state): State<AppState>,
    Query(params): Query<ListParams>,
) -> Result<Json<Value>, AppError> {
    let rows: Vec<Item> = sqlx::query_as(SQL_LIST)
        .bind(limit_or(params.limit, 20))
        .bind(offset_or(params.offset))
        .fetch_all(&state.db)
        .await?;
    Ok(Json(json!(rows)))
}

async fn search(
    State(state): State<AppState>,
    Query(params): Query<SearchParams>,
) -> Result<Json<Value>, AppError> {
    let rows: Vec<Item> = sqlx::query_as(SQL_SEARCH)
        .bind(params.q.unwrap_or_default())
        .bind(limit_or(params.limit, 20))
        .fetch_all(&state.db)
        .await?;
    Ok(Json(json!(rows)))
}

async fn detail(
    State(state): State<AppState>,
    Path(id): Path<i64>,
) -> Result<Json<Value>, AppError> {
    let row: Option<ItemDetail> = sqlx::query_as(SQL_DETAIL)
        .bind(id)
        .fetch_optional(&state.db)
        .await?;

    match row {
        Some(item) => Ok(Json(json!(item))),
        None => Err(AppError("not found".into())),
    }
}

async fn by_category(
    State(state): State<AppState>,
    Path(id): Path<i32>,
    Query(params): Query<ListParams>,
) -> Result<Json<Value>, AppError> {
    let rows: Vec<Item> = sqlx::query_as(SQL_BY_CATEGORY)
        .bind(id)
        .bind(limit_or(params.limit, 50))
        .fetch_all(&state.db)
        .await?;
    Ok(Json(json!(rows)))
}

async fn aggregate(State(state): State<AppState>) -> Result<Json<Value>, AppError> {
    let rows: Vec<CategoryStat> = sqlx::query_as(SQL_AGGREGATE)
        .fetch_all(&state.db)
        .await?;
    Ok(Json(json!(rows)))
}

async fn create(
    State(state): State<AppState>,
    Json(input): Json<NewItem>,
) -> Result<(StatusCode, Json<Value>), AppError> {
    let id: i64 = sqlx::query_scalar(SQL_INSERT)
        .bind(input.category_id)
        .bind(input.title)
        .bind(input.slug)
        .bind(input.body.unwrap_or_default())
        .bind(input.score.unwrap_or(0))
        .bind(input.status.unwrap_or_else(|| "published".to_string()))
        .fetch_one(&state.db)
        .await?;

    Ok((StatusCode::CREATED, Json(json!({ "id": id }))))
}

// ---------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let workers = std::env::var("WORKERS")
        .ok()
        .and_then(|value| value.parse::<usize>().ok())
        .unwrap_or_else(|| {
            std::thread::available_parallelism()
                .map(|n| n.get())
                .unwrap_or(4)
        });

    let runtime = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(workers)
        .enable_all()
        .build()?;
    runtime.block_on(run(workers))
}

async fn run(workers: usize) -> Result<(), Box<dyn std::error::Error>> {
    let pool_size = std::env::var("DB_POOL")
        .ok()
        .and_then(|value| value.parse::<u32>().ok())
        .unwrap_or(16);
    let bind = std::env::var("BIND").unwrap_or_else(|_| "127.0.0.1:8080".into());
    let database_url = std::env::var("DATABASE_URL")
        .unwrap_or_else(|_| "postgres://bench:bench@127.0.0.1:5433/doxbench".into());

    let pool = PgPoolOptions::new()
        .max_connections(pool_size)
        .min_connections(pool_size)
        .acquire_timeout(std::time::Duration::from_secs(10))
        .connect(&database_url)
        .await?;

    let app = Router::new()
        .route("/health", get(health))
        .route("/db/ping", get(ping))
        .route("/items", get(list).post(create))
        .route("/items/search", get(search))
        .route("/items/aggregate", get(aggregate))
        .route("/items/by-category/{id}", get(by_category))
        .route("/items/{id}", get(item))
        .route("/items/{id}/detail", get(detail))
        .with_state(AppState { db: pool });

    let addr: SocketAddr = bind.parse()?;
    let listener = tokio::net::TcpListener::bind(addr).await?;
    eprintln!(
        "rust-api on http://{addr} (workers={workers}, pool={pool_size})",
    );
    axum::serve(listener, app)
        .with_graceful_shutdown(shutdown_signal())
        .await?;
    Ok(())
}

async fn shutdown_signal() {
    let _ = tokio::signal::ctrl_c().await;
}
