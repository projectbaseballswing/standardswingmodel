"""No PostgreSQL connection: pure target-validation unit tests only."""
import pytest

from validation.consent_postgres.safety import libpq_environment_keys, pinned_url, validate_target

URL = 'postgresql+psycopg://consent_pr96_admin:synthetic-secret@127.0.0.1:55432/consent_pr96_a1b2c3d4'


def test_documented_disposable_target_is_accepted_and_pinned():
    result = pinned_url(validate_target(URL, 'isolated-only'))
    assert result.host == '127.0.0.1' and result.port == 55432
    assert result.query['hostaddr'] == '127.0.0.1'
    assert result.query['sslmode'] == 'disable'
    assert result.query['connect_timeout'] == '5'
    assert 'lock_timeout=10000' in result.query['options']


@pytest.mark.parametrize('raw', [None, '', 'not-a-url',
    URL.replace('127.0.0.1', 'db.example.invalid'), URL.replace('127.0.0.1', 'localhost'),
    URL.replace('55432', '5432'), URL.replace('consent_pr96_admin:', 'postgres:'),
    URL.replace(':synthetic-secret', ''), URL.replace('consent_pr96_a1b2c3d4', 'postgres'),
    URL.replace('postgresql+psycopg', 'sqlite'),
    URL + '?hostaddr=192.0.2.1', URL + '?service=production',
    URL + '?options=-csearch_path%3Dpublic', URL.replace('55432', 'bad-port'),
])
def test_unsafe_or_ambiguous_target_is_rejected_without_echoing_secrets(raw):
    with pytest.raises(ValueError) as error:
        validate_target(raw, 'isolated-only')
    assert 'synthetic-secret' not in str(error.value)
    assert raw is None or raw not in str(error.value) or raw == ''


@pytest.mark.parametrize('confirmation', [None, '', 'yes'])
def test_confirmation_is_required(confirmation):
    with pytest.raises(ValueError):
        validate_target(URL, confirmation)


def test_all_libpq_overrides_are_selected_for_removal():
    environment = {'PGHOSTADDR': 'ignored', 'PGSERVICE': 'ignored', 'PGOPTIONS': 'ignored',
                   'PGPASSWORD': 'ignored', 'pgport': 'ignored', 'DATABASE_URL': 'ignored'}
    assert set(libpq_environment_keys(environment)) == set(environment) - {'DATABASE_URL'}
