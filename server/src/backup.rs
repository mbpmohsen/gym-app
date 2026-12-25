//! Local installer helper. No filesystem operations exposed over HTTP.
use anyhow::{ensure, Result};
use rusqlite::{Connection, OpenFlags};
use std::path::Path;

const FILES: [&str; 2] = ["gym.db", "face.db"];

pub fn run(command: &str, args: &[String]) -> Result<()> {
    ensure!(
        args.len() == 3,
        "expected gym.db, face.db and staging directory"
    );
    let dir = Path::new(&args[2]);
    let open = |p: &str| Connection::open_with_flags(p, OpenFlags::SQLITE_OPEN_READ_WRITE);
    if command == "snapshot" {
        // Hold both writer locks only until both WAL read snapshots are pinned.
        let locks = [open(&args[0])?, open(&args[1])?];
        let readers = [open(&args[0])?, open(&args[1])?];
        for db in &locks {
            db.execute_batch("BEGIN IMMEDIATE")?;
        }
        for db in &readers {
            db.execute_batch("BEGIN; SELECT count(*) FROM sqlite_schema")?;
        }
        drop(locks);
        for (db, name) in readers.iter().zip(FILES) {
            let path = dir.join(name);
            ensure!(!path.exists(), "staging file exists");
            let mut dest = Connection::open(path)?;
            let copy = rusqlite::backup::Backup::new(db, &mut dest)?;
            copy.run_to_completion(256, std::time::Duration::from_millis(1), None)?;
        }
    }
    for (i, name) in FILES.iter().enumerate() {
        let db = Connection::open_with_flags(dir.join(name), OpenFlags::SQLITE_OPEN_READ_ONLY)?;
        db.execute_batch("PRAGMA trusted_schema=OFF")?;
        let check: String = db.query_row("PRAGMA integrity_check", [], |r| r.get(0))?;
        ensure!(check == "ok", "damaged {name}");
        ensure!(
            !db.prepare("PRAGMA foreign_key_check")?.exists([])?,
            "broken references"
        );
        let required = if i == 0 {
            let version: i64 = db.query_row("PRAGMA user_version", [], |r| r.get(0))?;
            ensure!(
                (1..=crate::db::MIGRATIONS.len() as i64).contains(&version),
                "unsupported gym schema"
            );
            "members settings visits payments subscriptions shifts plans face_events"
        } else {
            db.prepare("SELECT member_id, embedding FROM samples")?;
            "members samples events"
        };
        for table in required.split_whitespace() {
            ensure!(
                db.prepare("SELECT 1 FROM sqlite_schema WHERE type='table' AND name=?")?
                    .exists([table])?,
                "missing {table}"
            );
        }
    }
    Ok(())
}

#[test]
fn captures_both_live_databases() -> Result<()> {
    let dir = std::env::temp_dir().join(format!("gym-test-{}", rand::random::<u64>()));
    std::fs::create_dir(&dir)?;
    let args = [dir.join("a"), dir.join("b"), dir.clone()].map(|p| p.display().to_string());
    {
        let gym = crate::db::Db::open(Path::new(&args[0]))?;
        let face = Connection::open(&args[1])?;
        face.execute_batch(
            "PRAGMA journal_mode=WAL; CREATE TABLE samples(member_id,embedding);
            CREATE TABLE members(id); CREATE TABLE events(id); INSERT INTO events VALUES(42)",
        )?;
        run("snapshot", &args)?;
        drop(gym);
        let copy = Connection::open(dir.join("face.db"))?;
        assert_eq!(
            copy.query_row("SELECT id FROM events", [], |r| r.get::<_, i32>(0))?,
            42
        );
        copy.execute_batch("DROP TABLE samples")?;
        assert!(run("validate-backup", &args).is_err());
    }
    std::fs::remove_dir_all(dir)?;
    Ok(())
}
