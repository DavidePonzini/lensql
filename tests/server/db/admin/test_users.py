from datetime import date

import pytest

from server.db.admin.users import User, _compare_hashed_password, _hash_password


def test_error_timeline_preserves_counts_for_errors_in_the_same_category(mocker):
    day = date(2026, 3, 10)
    mocker.patch('server.db.admin.users.db.execute_and_fetch', return_value=[
        (day, 'FOCUSED', None, 1, 5),
        (day, 'FOCUSED', 40, 0, 3),
        (day, 'FOCUSED', 51, 0, 1),
        (day, 'CHECK_SOLUTION', None, 1, 2),
    ])

    assert User('alice').get_error_timeline() == [
        {
            'date': '2026-03-10', 'query_goal': 'FOCUSED', 'query_count': 5,
            'errors': {'SEM': 4}, 'errors_by_id': {'40': 3, '51': 1},
        },
        {
            'date': '2026-03-10', 'query_goal': 'CHECK_SOLUTION', 'query_count': 2,
            'errors': {}, 'errors_by_id': {},
        },
    ]


def test_user_normalizes_username():
    user = User('alice@example.com')

    assert user.username == 'alice_example_com'


def test_hash_password_round_trip():
    password = 'secret-password'
    hashed = _hash_password(password)

    assert hashed != password
    assert _compare_hashed_password(password, hashed) is True
    assert _compare_hashed_password('wrong-password', hashed) is False


@pytest.mark.parametrize('password', ['x', 'é' * 80])
def test_password_hash_accepts_short_and_long_passwords(password):
    hashed = _hash_password(password)
    assert _compare_hashed_password(password, hashed)
    assert not _compare_hashed_password(password + 'different', hashed)
