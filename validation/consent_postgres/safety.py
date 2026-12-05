"""Explicit disposable PostgreSQL target; never reads the service .env."""
import re
from sqlalchemy.engine import make_url

CLUSTER = 'swing-consent-pr96-isolated'
ADMIN = 'consent_pr96_admin'
RUNTIME = 'consent_api_owner'
PORT = 55432


def validate_target(raw, confirmation):
    if confirmation != 'isolated-only':
        raise ValueError('CONSENT_PG_CONFIRM=isolated-only is required')
    if not raw:
        raise ValueError('CONSENT_PG_TEST_URL is required; DATABASE_URL is not used')
    try:
        url = make_url(raw)
        valid = (
            url.drivername in ('postgresql', 'postgresql+psycopg')
            and url.host == '127.0.0.1' and url.port == PORT
            and url.username == ADMIN and bool(url.password)
            and bool(re.fullmatch(r'consent_pr96_[0-9a-f]{8}', url.database or ''))
            and not url.query
        )
    except Exception:
        valid = False
    if not valid:
        # Do not echo a URL, password, or parser exception into test logs.
        raise ValueError('Expected the documented disposable loopback PostgreSQL target') from None
    return url.set(drivername='postgresql+psycopg')


def pinned_url(url):
    return url.update_query_dict({
        'hostaddr': '127.0.0.1', 'connect_timeout': '5', 'sslmode': 'disable',
        'options': '-c statement_timeout=15000 -c lock_timeout=10000',
    })


def libpq_environment_keys(environment):
    """PGHOSTADDR/PGSERVICE must not override the explicit loopback target."""
    return [key for key in environment if key.upper().startswith('PG')]
