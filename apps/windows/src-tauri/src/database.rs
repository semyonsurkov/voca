use rusqlite::Connection;
use std::path::PathBuf;

/// Получить путь к директории данных приложения
fn get_data_dir() -> Result<PathBuf, String> {
    let data_dir = dirs::data_local_dir()
        .ok_or("Failed to get data directory")?;
    let voca_dir = data_dir.join("voca");

    // Создаем директорию если её нет
    std::fs::create_dir_all(&voca_dir)
        .map_err(|e| format!("Failed to create voca directory: {}", e))?;

    Ok(voca_dir)
}

/// Получить путь к файлу базы данных
fn get_db_path() -> Result<PathBuf, String> {
    let data_dir = get_data_dir()?;
    Ok(data_dir.join("voca.db"))
}

/// Инициализировать базу данных и создать таблицы
pub fn init_database() -> Result<(), String> {
    let db_path = get_db_path()?;

    // Создаём директорию если не существует
    if let Some(parent) = db_path.parent() {
        std::fs::create_dir_all(parent)
            .map_err(|e| format!("Failed to create database directory: {}", e))?;
    }

    let conn = Connection::open(&db_path)
        .map_err(|e| format!("Failed to open database: {}", e))?;

    // Создаём таблицу transcripts
    conn.execute(
        "CREATE TABLE IF NOT EXISTS transcripts (
            id TEXT PRIMARY KEY,
            transcript TEXT NOT NULL,
            word_count INTEGER NOT NULL DEFAULT 0,
            character_count INTEGER NOT NULL DEFAULT 0,
            duration_seconds REAL NOT NULL DEFAULT 0,
            transcription_mode TEXT NOT NULL,
            recognition_language TEXT,
            target_app TEXT,
            created_at TEXT NOT NULL,
            synced INTEGER NOT NULL DEFAULT 0
        )",
        [],
    )
    .map_err(|e| format!("Failed to create transcripts table: {}", e))?;

    // Создаём индексы для быстрого поиска
    conn.execute(
        "CREATE INDEX IF NOT EXISTS idx_transcripts_created_at ON transcripts(created_at DESC)",
        [],
    )
    .map_err(|e| format!("Failed to create index: {}", e))?;

    conn.execute(
        "CREATE INDEX IF NOT EXISTS idx_transcripts_synced ON transcripts(synced)",
        [],
    )
    .map_err(|e| format!("Failed to create index: {}", e))?;

    println!("✅ Database initialized at: {:?}", db_path);
    Ok(())
}

/// Сохранить транскрипцию в локальную базу
pub fn save_transcript(
    id: String,
    transcript: String,
    word_count: u32,
    character_count: u32,
    duration_seconds: f64,
    transcription_mode: String,
    recognition_language: Option<String>,
    target_app: Option<String>,
    created_at: String,
) -> Result<(), String> {
    let db_path = get_db_path()
        .map_err(|e| format!("Failed to get db path: {}", e))?;

    let conn = Connection::open(&db_path)
        .map_err(|e| format!("Failed to open database: {}", e))?;

    conn.execute(
        "INSERT OR REPLACE INTO transcripts (
            id, transcript, word_count, character_count, duration_seconds,
            transcription_mode, recognition_language, target_app, created_at, synced
        ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, 0)",
        [
            &id,
            &transcript,
            &word_count.to_string(),
            &character_count.to_string(),
            &duration_seconds.to_string(),
            &transcription_mode,
            recognition_language.as_deref().unwrap_or(""),
            target_app.as_deref().unwrap_or(""),
            &created_at,
        ],
    )
    .map_err(|e| format!("Failed to insert transcript: {}", e))?;

    Ok(())
}

/// Получить все транскрипции
pub fn get_transcripts(limit: Option<usize>, offset: Option<usize>) -> Result<Vec<TranscriptRecord>, String> {
    let db_path = get_db_path()
        .map_err(|e| format!("Failed to get db path: {}", e))?;

    let conn = Connection::open(&db_path)
        .map_err(|e| format!("Failed to open database: {}", e))?;

    let query = if limit.is_some() || offset.is_some() {
        let limit = limit.unwrap_or(100);
        let offset = offset.unwrap_or(0);
        format!("SELECT * FROM transcripts ORDER BY created_at DESC LIMIT {} OFFSET {}", limit, offset)
    } else {
        "SELECT * FROM transcripts ORDER BY created_at DESC".to_string()
    };

    let mut stmt = conn.prepare(&query)
        .map_err(|e| format!("Failed to prepare statement: {}", e))?;

    let records = stmt.query_map([], |row| {
        Ok(TranscriptRecord {
            id: row.get(0)?,
            transcript: row.get(1)?,
            word_count: row.get(2)?,
            character_count: row.get(3)?,
            duration_seconds: row.get(4)?,
            transcription_mode: row.get(5)?,
            recognition_language: row.get(6)?,
            target_app: row.get(7)?,
            created_at: row.get(8)?,
            synced: row.get(9)?,
        })
    })
    .map_err(|e| format!("Failed to query transcripts: {}", e))?

    .collect::<Result<Vec<_>, _>>()
    .map_err(|e| format!("Failed to collect transcripts: {}", e))?;

    Ok(records)
}

/// Получить транскрипцию по ID
pub fn get_transcript(id: &str) -> Result<Option<TranscriptRecord>, String> {
    let db_path = get_db_path()
        .map_err(|e| format!("Failed to get db path: {}", e))?;

    let conn = Connection::open(&db_path)
        .map_err(|e| format!("Failed to open database: {}", e))?;

    let mut stmt = conn.prepare("SELECT * FROM transcripts WHERE id = ?1")
        .map_err(|e| format!("Failed to prepare statement: {}", e))?;

    let result = stmt.query_row([id], |row| {
        Ok(TranscriptRecord {
            id: row.get(0)?,
            transcript: row.get(1)?,
            word_count: row.get(2)?,
            character_count: row.get(3)?,
            duration_seconds: row.get(4)?,
            transcription_mode: row.get(5)?,
            recognition_language: row.get(6)?,
            target_app: row.get(7)?,
            created_at: row.get(8)?,
            synced: row.get(9)?,
        })
    });

    match result {
        Ok(record) => Ok(Some(record)),
        Err(rusqlite::Error::QueryReturnedNoRows) => Ok(None),
        Err(e) => Err(format!("Failed to query transcript: {}", e)),
    }
}

/// Удалить транскрипцию по ID
pub fn delete_transcript(id: &str) -> Result<bool, String> {
    let db_path = get_db_path()
        .map_err(|e| format!("Failed to get db path: {}", e))?;

    let conn = Connection::open(&db_path)
        .map_err(|e| format!("Failed to open database: {}", e))?;

    let rows_affected = conn.execute("DELETE FROM transcripts WHERE id = ?1", [id])
        .map_err(|e| format!("Failed to delete transcript: {}", e))?;

    Ok(rows_affected > 0)
}

/// Получить несинхронизированные транскрипции
pub fn get_pending_sync() -> Result<Vec<TranscriptRecord>, String> {
    let db_path = get_db_path()
        .map_err(|e| format!("Failed to get db path: {}", e))?;

    let conn = Connection::open(&db_path)
        .map_err(|e| format!("Failed to open database: {}", e))?;

    let mut stmt = conn.prepare("SELECT * FROM transcripts WHERE synced = 0 ORDER BY created_at ASC")
        .map_err(|e| format!("Failed to prepare statement: {}", e))?;

    let records = stmt.query_map([], |row| {
        Ok(TranscriptRecord {
            id: row.get(0)?,
            transcript: row.get(1)?,
            word_count: row.get(2)?,
            character_count: row.get(3)?,
            duration_seconds: row.get(4)?,
            transcription_mode: row.get(5)?,
            recognition_language: row.get(6)?,
            target_app: row.get(7)?,
            created_at: row.get(8)?,
            synced: row.get(9)?,
        })
    })
    .map_err(|e| format!("Failed to query pending sync: {}", e))?

    .collect::<Result<Vec<_>, _>>()
    .map_err(|e| format!("Failed to collect records: {}", e))?;

    Ok(records)
}

/// Отметить транскрипцию как синхронизированную
pub fn mark_as_synced(id: &str) -> Result<(), String> {
    let db_path = get_db_path()
        .map_err(|e| format!("Failed to get db path: {}", e))?;

    let conn = Connection::open(&db_path)
        .map_err(|e| format!("Failed to open database: {}", e))?;

    conn.execute("UPDATE transcripts SET synced = 1 WHERE id = ?1", [id])
        .map_err(|e| format!("Failed to mark as synced: {}", e))?;

    Ok(())
}

/// Получить статистику использования
pub fn get_stats() -> Result<StatsRecord, String> {
    let db_path = get_db_path()
        .map_err(|e| format!("Failed to get db path: {}", e))?;

    let conn = Connection::open(&db_path)
        .map_err(|e| format!("Failed to open database: {}", e))?;

    // Считаем общее количество слов, символов и времени
    let mut stmt = conn.prepare(
        "SELECT
            COALESCE(SUM(word_count), 0) as total_words,
            COALESCE(SUM(character_count), 0) as total_characters,
            COALESCE(SUM(duration_seconds), 0) as total_duration,
            COUNT(*) as total_count
        FROM transcripts"
    )
    .map_err(|e| format!("Failed to prepare statement: {}", e))?;

    let stats = stmt.query_row([], |row| {
        Ok(StatsRecord {
            total_words: row.get(0)?,
            total_characters: row.get(1)?,
            total_duration: row.get(2)?,
            total_count: row.get(3)?,
        })
    })
    .map_err(|e| format!("Failed to query stats: {}", e))?;

    Ok(stats)
}

#[derive(serde::Serialize)]
pub struct TranscriptRecord {
    pub id: String,
    pub transcript: String,
    pub word_count: u32,
    pub character_count: u32,
    pub duration_seconds: f64,
    pub transcription_mode: String,
    pub recognition_language: Option<String>,
    pub target_app: Option<String>,
    pub created_at: String,
    pub synced: bool,
}

#[derive(serde::Serialize)]
pub struct StatsRecord {
    pub total_words: u32,
    pub total_characters: u32,
    pub total_duration: f64,
    pub total_count: u32,
}
