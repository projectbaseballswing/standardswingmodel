import os
import hashlib
import sqlite3
import subprocess
import sys
from pathlib import Path

import pytest
from sqlalchemy import create_engine, select
from sqlalchemy.exc import OperationalError


ROOT = Path(__file__).resolve().parents[1]


def alembic(url, *args):
    result = subprocess.run([sys.executable, "-m", "alembic", *args], cwd=ROOT,
                            env={**os.environ, "DATABASE_URL": url},
                            capture_output=True, text=True, timeout=30)
    assert result.returncode == 0, result.stderr
    return result.stdout


def test_fresh_database_matches_models(tmp_path):
    path = tmp_path / "fresh.db"
    url = "sqlite:///" + str(path)
    alembic(url, "upgrade", "head")
    alembic(url, "check")
    with sqlite3.connect(path) as db:
        assert db.execute("SELECT version_num FROM alembic_version").fetchone()[0] == "0006"
        columns = {row[1] for row in db.execute("PRAGMA table_info(swings)")}
        assert {"user_id", "video_storage_path", "result", "worker_id", "video_delete_requested_at", "video_deleted_at"} <= columns


def test_legacy_users_are_preserved(tmp_path):
    path = tmp_path / "legacy.db"
    with sqlite3.connect(path) as db:
        db.execute("CREATE TABLE users (id VARCHAR PRIMARY KEY NOT NULL, email VARCHAR NOT NULL UNIQUE, "
                   "nickname VARCHAR NOT NULL UNIQUE, password_hash VARCHAR NOT NULL)")
        db.execute("INSERT INTO users VALUES (?, ?, ?, ?)", ("legacy", "legacy@example.com", "legacy", "old-hash"))
    url = "sqlite:///" + str(path)
    alembic(url, "stamp", "0001")
    alembic(url, "upgrade", "head")
    with sqlite3.connect(path) as db:
        row = db.execute("SELECT id, password_hash, created_at FROM users").fetchone()
        assert row[:2] == ("legacy", "old-hash")
        assert row[2] is not None


def test_postgres_migration_compiles_without_connection():
    # No credentials and no server: offline SQL generation only.
    sql = alembic("postgresql+psycopg://", "upgrade", "head", "--sql")
    assert "JSONB" in sql
    assert "FOREIGN KEY(user_id) REFERENCES users (id)" in sql
    assert "ENABLE ROW LEVEL SECURITY" in sql
    assert "ADD COLUMN video_delete_requested_at" in sql
    assert "ADD COLUMN video_deleted_at" in sql
    assert "ADD COLUMN llm_coaching_consent BOOLEAN DEFAULT false NOT NULL" in sql
    assert "CREATE TABLE coaching_consent_events" in sql
    assert "ALTER TABLE coaching_consent_events ENABLE ROW LEVEL SECURITY" in sql


def test_video_delete_migration_preserves_existing_analysis(tmp_path):
    path = tmp_path / "before-delete-feature.db"
    url = "sqlite:///" + str(path)
    alembic(url, "upgrade", "0003")
    with sqlite3.connect(path) as db:
        db.execute("INSERT INTO swings (analysis_id, worker_id, status, input, result, video_storage_path, created_at) "
                   "VALUES (?, ?, ?, ?, ?, ?, ?)",
                   ('old-analysis', 'migration-test', 'done', '{}', '{"overall":{"score":77.3}}', 'swings/old-analysis/original.mp4', '2026-11-11 00:00:00'))
    alembic(url, "upgrade", "head")
    with sqlite3.connect(path) as db:
        row = db.execute("SELECT result, video_storage_path, video_delete_requested_at, video_deleted_at FROM swings").fetchone()
        assert row == ('{"overall":{"score":77.3}}', 'swings/old-analysis/original.mp4', None, None)
    alembic(url, "downgrade", "0003")
    with sqlite3.connect(path) as db:
        assert db.execute("SELECT result, video_storage_path FROM swings").fetchone() == row[:2]


def test_video_delete_code_requires_0004_before_deployment(tmp_path):
    """A healthy process alone is not proof that a 0003 DB can serve swings."""
    from api.database import Swing

    url = "sqlite:///" + str(tmp_path / "unmigrated.db")
    alembic(url, "upgrade", "0003")
    engine = create_engine(url)
    try:
        with engine.connect() as connection:
            with pytest.raises(OperationalError, match="video_delete_requested_at"):
                connection.execute(select(Swing).limit(1))
        alembic(url, "upgrade", "0004")
        with engine.connect() as connection:
            assert connection.execute(select(Swing).limit(1)).all() == []
    finally:
        engine.dispose()


def test_consent_migration_preserves_accounts_and_never_opts_in(tmp_path):
    path = tmp_path / "consent-migration.db"
    url = "sqlite:///" + str(path)
    alembic(url, "upgrade", "0004")
    with sqlite3.connect(path) as db:
        db.execute("INSERT INTO users (id,email,nickname,password_hash) VALUES (?,?,?,?)",
                   ("legacy", "legacy@example.com", "legacy", "unchanged-hash"))
    alembic(url, "upgrade", "head")
    alembic(url, "check")
    with sqlite3.connect(path) as db:
        row = db.execute("SELECT password_hash,llm_coaching_consent,llm_coaching_consented_at,llm_coaching_consent_version FROM users").fetchone()
        assert row == ("unchanged-hash", 0, None, None)
        db.execute("UPDATE users SET llm_coaching_consent=1,llm_coaching_consented_at=?,llm_coaching_consent_version=?",
                   ("2026-12-03 00:00:00", "2026-12-03-v1"))
    alembic(url, "downgrade", "0004")
    with sqlite3.connect(path) as db:
        assert db.execute("SELECT password_hash FROM users").fetchone()[0] == "unchanged-hash"
        assert "llm_coaching_consent" not in {row[1] for row in db.execute("PRAGMA table_info(users)")}


def test_consent_columns_required_before_new_api_deploy(tmp_path):
    from api.database import User
    url = "sqlite:///" + str(tmp_path / "before-consent.db")
    alembic(url, "upgrade", "0004")
    engine = create_engine(url)
    try:
        with engine.connect() as connection:
            with pytest.raises(OperationalError, match="llm_coaching_consent"):
                connection.execute(select(User).limit(1))
        alembic(url, "upgrade", "head")
        with engine.connect() as connection:
            assert connection.execute(select(User).limit(1)).all() == []
    finally:
        engine.dispose()


def test_history_upgrade_and_rollback_keep_signup_consent(tmp_path):
    path=tmp_path/'history.db';url='sqlite:///'+str(path)
    alembic(url,'upgrade','0005')
    with sqlite3.connect(path) as db:
        db.execute("INSERT INTO users (id,email,nickname,password_hash,llm_coaching_consent,llm_coaching_consented_at,llm_coaching_consent_version) VALUES (?,?,?,?,?,?,?)",
                   ('prior','prior@example.com','prior','unchanged',1,'2026-12-03 00:00:00','2026-12-03-v1'))
        before=db.execute('SELECT * FROM users').fetchall()
    alembic(url,'upgrade','head');alembic(url,'check')
    with sqlite3.connect(path) as db:
        assert db.execute('SELECT * FROM users').fetchall()==before
        assert db.execute('SELECT count(*) FROM coaching_consent_events').fetchone()[0]==0
    alembic(url,'downgrade','0005')
    with sqlite3.connect(path) as db: assert db.execute('SELECT * FROM users').fetchall()==before


def test_consent_chain_and_rollback_preserve_swings_pose_and_private_objects(tmp_path):
    """SQLite migration execution, not a PostgreSQL or remote Storage test."""
    path = tmp_path / "consent-data-preservation.db"
    url = "sqlite:///" + str(path)
    alembic(url, "upgrade", "0004")
    video = tmp_path / "synthetic-original.mp4"
    pose = tmp_path / "synthetic-pose.json"
    video.write_bytes(b"synthetic storage preservation fixture, not a playable video")
    pose.write_bytes(b'{"synthetic":true,"frames":[]}')
    original_hashes = {p: hashlib.sha256(p.read_bytes()).hexdigest() for p in (video, pose)}
    with sqlite3.connect(path) as db:
        db.execute("INSERT INTO users (id,email,nickname,password_hash) VALUES (?,?,?,?)",
                   ("owner", "owner@example.com", "owner", "unchanged-hash"))
        db.execute("INSERT INTO swings (analysis_id,user_id,worker_id,status,input,result,"
                   "video_storage_path,storage_bucket,created_at) VALUES (?,?,?,?,?,?,?,?,?)",
                   ("existing-swing", "owner", "migration-test", "done", '{"handedness":"right"}',
                    '{"model_version":"0.2.3","overall":{"score":77.3},"coaching":null}',
                    str(video), "local-private", "2026-12-03 00:00:00"))
        db.execute("INSERT INTO pose_3d (analysis_id,user_id,status,contract_version,storage_path,"
                   "storage_bucket,payload_sha256,frame_count,timestamps_s,warnings,created_at,updated_at) "
                   "VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
                   ("existing-swing", "owner", "ready", "EXP008-pose3d-v1", str(pose),
                    "local-private", original_hashes[pose], 0, "[]", "[]",
                    "2026-12-03 00:00:00", "2026-12-03 00:00:00"))
        before_user = db.execute("SELECT * FROM users").fetchall()
        before_swing = db.execute("SELECT * FROM swings").fetchall()
        before_pose = db.execute("SELECT * FROM pose_3d").fetchall()

    for revision in ("0005", "0006"):
        alembic(url, "upgrade", revision)
        with sqlite3.connect(path) as db:
            assert db.execute("SELECT llm_coaching_consent,llm_coaching_consented_at,"
                              "llm_coaching_consent_version FROM users").fetchall() == [(0, None, None)]
            assert db.execute("SELECT * FROM swings").fetchall() == before_swing
            assert db.execute("SELECT * FROM pose_3d").fetchall() == before_pose
            assert db.execute("PRAGMA foreign_key_check").fetchall() == []

    # These are explicit synthetic history rows. API transitions are tested in
    # test_profile_coaching_consent.py; this verifies migration rollback impact.
    with sqlite3.connect(path) as db:
        for index, consent in enumerate((1, 0, 1), start=1):
            db.execute("INSERT INTO coaching_consent_events "
                       "(id,user_id,consent,notice_version,recorded_at,source) VALUES (?,?,?,?,?,?)",
                       (f"event-{index}", "owner", consent, "2026-12-03-v1",
                        f"2026-12-03 00:00:0{index}", "profile"))
        db.execute("UPDATE users SET llm_coaching_consent=1,llm_coaching_consented_at=?,"
                   "llm_coaching_consent_version=? WHERE id='owner'",
                   ("2026-12-03 00:00:03", "2026-12-03-v1"))
        granted_user = db.execute("SELECT * FROM users").fetchall()
        assert db.execute("SELECT consent FROM coaching_consent_events ORDER BY recorded_at").fetchall() == [(1,), (0,), (1,)]
    alembic(url, "downgrade", "0005")
    with sqlite3.connect(path) as db:
        assert db.execute("SELECT * FROM users").fetchall() == granted_user
        assert db.execute("SELECT name FROM sqlite_master WHERE name='coaching_consent_events'").fetchall() == []
    alembic(url, "downgrade", "0004")
    with sqlite3.connect(path) as db:
        assert db.execute("SELECT * FROM users").fetchall() == before_user
        assert db.execute("SELECT * FROM swings").fetchall() == before_swing
        assert db.execute("SELECT * FROM pose_3d").fetchall() == before_pose
        assert db.execute("PRAGMA foreign_key_check").fetchall() == []
    assert {p: hashlib.sha256(p.read_bytes()).hexdigest() for p in (video, pose)} == original_hashes
