"""Opt-in PG suite, outside tests/conftest.py which always selects SQLite.

No database is contacted during collection. A fresh dedicated cluster is
required at execution. Data is retained for inspection, not automatically reset.
"""
import hashlib
import os
from pathlib import Path
import secrets
import socket
import sys
from types import SimpleNamespace

import pytest
from sqlalchemy import text

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from validation.consent_postgres.safety import (
    ADMIN, CLUSTER, RUNTIME, libpq_environment_keys, pinned_url, validate_target,
)


@pytest.fixture(scope='session')
def pg(tmp_path_factory):
    if 'api.settings' in sys.modules or 'api.database' in sys.modules:
        pytest.fail('Run this suite alone with the documented --confcutdir', pytrace=False)
    try:
        target = validate_target(os.getenv('CONSENT_PG_TEST_URL'), os.getenv('CONSENT_PG_CONFIRM'))
    except ValueError as error:
        pytest.fail(str(error), pytrace=False)
    import dotenv
    import psycopg
    from psycopg import sql
    from psycopg.types.json import Jsonb
    patch = pytest.MonkeyPatch()
    for name in libpq_environment_keys(os.environ):
        patch.delenv(name, raising=False)
    patch.setattr(dotenv, 'load_dotenv', lambda *args, **kwargs: False)
    out = tmp_path_factory.mktemp('consent-pg-fixture')
    for name, value in {
        'PYTHON_DOTENV_DISABLED': '1',
        'DATABASE_URL': pinned_url(target).render_as_string(hide_password=False),
        'SWING_DATABASE_SCHEMA': 'public', 'SWING_MOCK': '1',
        'SWING_STORAGE_BACKEND': 'local', 'SWING_LOCAL_STORAGE_ROOT': str(out / 'storage'),
        'SWING_WORKER_ID': 'isolated-consent-validation',
        'OPENAI_API_KEY': '', 'OPENAI_COACHING_ENABLED': '0',
        'SUPABASE_URL': '', 'SUPABASE_SERVICE_ROLE_KEY': '', 'SUPABASE_STORAGE_BUCKET': '',
    }.items():
        patch.setenv(name, value)
    # Blocks Python HTTP providers. libpq is additionally pinned by hostaddr.
    connect = socket.socket.connect
    def local_only(sock, address):
        if isinstance(address, tuple) and address[0] not in ('127.0.0.1', '::1', 'localhost'):
            raise OSError('External network disabled in consent validation')
        return connect(sock, address)
    patch.setattr(socket.socket, 'connect', local_only)
    admin = None
    engine = None
    client = None
    try:
        try:
            admin = psycopg.connect(host='127.0.0.1', hostaddr='127.0.0.1', port=target.port,
                dbname=target.database, user=target.username, password=target.password,
                connect_timeout=5, sslmode='disable', autocommit=True,
                options='-c statement_timeout=15000 -c lock_timeout=10000')
        except psycopg.Error:
            pytest.fail('Disposable PostgreSQL is unavailable; no fallback DB is used', pytrace=False)
        identity = admin.execute("SELECT current_database(),current_user,current_setting('cluster_name')").fetchone()
        if identity != (target.database, ADMIN, CLUSTER):
            pytest.fail('Isolation marker/identity mismatch; stopped before DDL', pytrace=False)
        print('Verified disposable PostgreSQL server:',
              admin.execute("SELECT current_setting('server_version')").fetchone()[0])
        databases = {row[0] for row in admin.execute('SELECT datname FROM pg_database')}
        if databases != {'postgres', 'template0', 'template1', target.database}:
            pytest.fail('Cluster contains other databases; stopped before DDL', pytrace=False)
        application_roles = {row[0] for row in admin.execute(
            "SELECT rolname FROM pg_roles WHERE rolname NOT LIKE 'pg_%'")}
        if application_roles != {ADMIN}:
            pytest.fail('Cluster contains other roles; stopped before DDL', pytrace=False)
        if admin.execute("SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace "
                         "WHERE n.nspname='public'").fetchone()[0]:
            pytest.fail('Target public schema is not empty; never reset or reuse it', pytrace=False)
        if admin.execute("SELECT count(*) FROM pg_namespace WHERE nspname NOT IN ('public','information_schema') "
                         "AND nspname NOT LIKE 'pg_%'").fetchone()[0]:
            pytest.fail('Unexpected application schema; stopped before DDL', pytrace=False)
        for catalog in ('pg_proc', 'pg_type'):
            namespace = 'pronamespace' if catalog == 'pg_proc' else 'typnamespace'
            if admin.execute(sql.SQL('SELECT count(*) FROM {} c JOIN pg_namespace n ON n.oid=c.{} '
                "WHERE n.nspname='public'").format(sql.Identifier(catalog), sql.Identifier(namespace))).fetchone()[0]:
                pytest.fail('Target public schema contains functions/types; stopped before DDL', pytrace=False)
        roles = ('anon', 'authenticated', 'consent_rls_probe', RUNTIME)
        if admin.execute('SELECT count(*) FROM pg_roles WHERE rolname=ANY(%s)', (list(roles),)).fetchone()[0]:
            pytest.fail('Test roles already exist; use a new disposable cluster', pytrace=False)
        assert admin.execute('SELECT rolsuper FROM pg_roles WHERE rolname=current_user').fetchone()[0]
        for role in roles[:-1]:
            admin.execute(sql.SQL('CREATE ROLE {} NOLOGIN NOSUPERUSER NOBYPASSRLS NOINHERIT').format(sql.Identifier(role)))
        runtime_password = secrets.token_hex(24)
        admin.execute(sql.SQL('CREATE ROLE {} LOGIN NOSUPERUSER NOBYPASSRLS NOINHERIT PASSWORD {}')
                      .format(sql.Identifier(RUNTIME), sql.Literal(runtime_password)))
        from alembic import command
        from alembic.config import Config
        from api import database
        config = Config(str(ROOT / 'alembic.ini'))
        config.set_main_option('script_location', str(ROOT / 'migrations'))
        assert database.engine.dialect.name == 'postgresql'
        with database.engine.connect() as connection:
            assert connection.execute(text('SELECT current_database(),current_user')).one() == (target.database, ADMIN)
            assert connection.execute(text('SHOW search_path')).scalar() == 'public'
        command.upgrade(config, '0004')
        from api.security import hash_password
        password = secrets.token_urlsafe(24)
        for uid in ('legacy_owner', 'other_owner'):
            admin.execute('INSERT INTO users (id,email,nickname,password_hash) VALUES (%s,%s,%s,%s)',
                          (uid, uid + '@example.com', uid, hash_password(password)))
        files = [out / 'synthetic-original.mp4', out / 'synthetic-pose.json']
        files[0].write_bytes(b'synthetic preservation fixture; not a playable video')
        files[1].write_bytes(b'{"synthetic":true,"frames":[]}')
        hashes = [hashlib.sha256(p.read_bytes()).hexdigest() for p in files]
        admin.execute('INSERT INTO swings (analysis_id,user_id,worker_id,status,input,result,video_storage_path,'
                      'storage_bucket,created_at) VALUES (%s,%s,%s,%s,%s,%s,%s,%s,now())',
                      ('preserved-swing','legacy_owner','isolated-consent-validation','done',Jsonb({}),
                       Jsonb({'overall': {'score': 77.3}, 'coaching': None}),str(files[0]),'local-private'))
        admin.execute('INSERT INTO pose_3d (analysis_id,user_id,status,contract_version,storage_path,storage_bucket,'
                      'payload_sha256,frame_count,timestamps_s,warnings,created_at,updated_at) '
                      'VALUES (%s,%s,%s,%s,%s,%s,%s,0,%s,%s,now(),now())',
                      ('preserved-swing','legacy_owner','ready','EXP008-pose3d-v1',str(files[1]),'local-private',
                       hashes[1],Jsonb([]),Jsonb([])))
        def snapshot():
            return (
                admin.execute("SELECT id,email,nickname,password_hash,created_at FROM users WHERE id IN "
                              "('legacy_owner','other_owner') ORDER BY id").fetchall(),
                admin.execute("SELECT * FROM swings WHERE analysis_id='preserved-swing'").fetchall(),
                admin.execute("SELECT * FROM pose_3d WHERE analysis_id='preserved-swing'").fetchall(),
                [hashlib.sha256(p.read_bytes()).hexdigest() for p in files],
            )
        before = snapshot()
        for revision in ('0005', '0006'):
            command.upgrade(config, revision)
            assert admin.execute('SELECT llm_coaching_consent,llm_coaching_consented_at,llm_coaching_consent_version '
                                 "FROM users WHERE id IN ('legacy_owner','other_owner')").fetchall() == [(False,None,None),(False,None,None)]
            assert snapshot() == before
            if revision == '0005':
                # A real pre-history signup grant must survive 0006 unchanged.
                from api.coaching_consent import LLM_COACHING_CONSENT_VERSION
                admin.execute('INSERT INTO users (id,email,nickname,password_hash,llm_coaching_consent,'
                    'llm_coaching_consented_at,llm_coaching_consent_version) '
                    'VALUES (%s,%s,%s,%s,true,now(),%s)',
                    ('prior_signup','prior_signup@example.com','prior_signup',hash_password(password),
                     LLM_COACHING_CONSENT_VERSION))
                prior_signup = admin.execute("SELECT * FROM users WHERE id='prior_signup'").fetchone()
                # Simulate inherited client grants; 0006 must revoke them.
                # Only this empty, dedicated cluster is ever altered.
                admin.execute('ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon,authenticated')
        assert admin.execute("SELECT * FROM users WHERE id='prior_signup'").fetchone() == prior_signup
        assert admin.execute('SELECT count(*) FROM coaching_consent_events').fetchone() == (0,)
        command.check(config)
        # Exercise a normal table-owner backend, not a superuser/BYPASSRLS API.
        for (table,) in admin.execute("SELECT tablename FROM pg_tables WHERE schemaname='public'").fetchall():
            admin.execute(sql.SQL('ALTER TABLE public.{} OWNER TO {}').format(sql.Identifier(table),sql.Identifier(RUNTIME)))
        admin.execute(sql.SQL('GRANT USAGE ON SCHEMA public TO {}').format(sql.Identifier(RUNTIME)))
        database.engine.dispose()
        runtime = pinned_url(target.set(username=RUNTIME,password=runtime_password))
        engine = database.create_database_engine(runtime.render_as_string(hide_password=False))
        database.engine = engine
        database.SessionLocal.configure(bind=engine)
        with engine.connect() as connection:
            assert connection.execute(text('SELECT current_database(),current_user')).one() == (target.database,RUNTIME)
            assert connection.execute(text('SHOW search_path')).scalar() == 'public'
            assert connection.execute(text('SELECT rolsuper OR rolbypassrls FROM pg_roles WHERE rolname=current_user')).scalar() is False
        from fastapi import FastAPI
        from fastapi.responses import JSONResponse
        from fastapi.testclient import TestClient
        from sqlalchemy.exc import SQLAlchemyError
        from api import login, register, coaching_consent_routes
        app = FastAPI()  # Original routers/dependencies; analysis worker is not started.
        for router in (login.router,register.router,coaching_consent_routes.router):
            app.include_router(router)
        @app.exception_handler(SQLAlchemyError)
        async def db_error(request,error):
            return JSONResponse(status_code=503,content={'detail':'Database operation failed'})
        client = TestClient(app)
        response = client.post('/api/login',json={'id':'legacy_owner','password':password})
        assert response.status_code == 200
        headers = {'Authorization':'Bearer ' + response.json()['access_token']}
        other = client.post('/api/login',json={'id':'other_owner','password':password})
        assert other.status_code == 200
        other_headers = {'Authorization':'Bearer ' + other.json()['access_token']}
        prior = client.post('/api/login',json={'id':'prior_signup','password':password})
        assert prior.status_code == 200
        prior_headers = {'Authorization':'Bearer ' + prior.json()['access_token']}
        client.headers.update(headers)
        def events():
            return admin.execute('SELECT consent,recorded_at,source FROM coaching_consent_events '
                                 'WHERE user_id=%s ORDER BY recorded_at,id',('legacy_owner',)).fetchall()
        yield SimpleNamespace(admin=admin,client=client,owner_id='legacy_owner',headers=headers,
            other_headers=other_headers,runtime_role=RUNTIME,db_name=target.database,
            prior_headers=prior_headers,
            fresh_client=lambda:TestClient(app,headers=headers),events=events,
            snapshot=snapshot,before=before,downgrade=lambda revision:command.downgrade(config,revision),
            version=coaching_consent_routes.LLM_COACHING_CONSENT_VERSION)
    finally:
        if client is not None: client.close()
        if engine is not None: engine.dispose()
        if admin is not None: admin.close()
        patch.undo()
