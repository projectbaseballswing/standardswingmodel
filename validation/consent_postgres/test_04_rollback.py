"""Last test: destructive downgrade is limited to this suite's synthetic DB."""


def test_rollback_0006_then_0005_preserves_original_data_but_drops_consent_metadata(pg):
    assert pg.snapshot() == pg.before
    assert pg.admin.execute('SELECT count(*) FROM coaching_consent_events').fetchone()[0] > 0
    consent = pg.admin.execute('SELECT id,llm_coaching_consent,llm_coaching_consented_at,'
                              'llm_coaching_consent_version FROM users ORDER BY id').fetchall()
    pg.downgrade('0005')
    assert pg.admin.execute('SELECT version_num FROM alembic_version').fetchone() == ('0005',)
    assert pg.admin.execute("SELECT to_regclass('public.coaching_consent_events')").fetchone() == (None,)
    assert pg.admin.execute('SELECT id,llm_coaching_consent,llm_coaching_consented_at,'
                           'llm_coaching_consent_version FROM users ORDER BY id').fetchall() == consent
    assert pg.snapshot() == pg.before
    pg.downgrade('0004')
    assert pg.admin.execute('SELECT version_num FROM alembic_version').fetchone() == ('0004',)
    assert pg.admin.execute("SELECT column_name FROM information_schema.columns WHERE table_schema='public' "
        "AND table_name='users' AND column_name LIKE 'llm_coaching_%'").fetchall() == []
    assert pg.snapshot() == pg.before
    assert pg.admin.execute('SELECT id FROM users ORDER BY id').fetchall() == [(r[0],) for r in consent]
