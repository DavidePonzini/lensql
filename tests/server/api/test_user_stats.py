import pytest


@pytest.mark.parametrize('section', ['queries', 'errors', 'messages'])
def test_admin_can_view_another_users_learning_stats(authenticated_client, mocker, section):
    user_class = mocker.patch('server.api.users.db.admin.User')
    admin, target = mocker.Mock(is_admin=True), mocker.Mock()
    user_class.side_effect = [admin, target]
    target.exists.return_value = True
    method = {'queries': 'get_query_stats', 'errors': 'get_error_stats', 'messages': 'get_message_stats'}[section]
    get_stats = getattr(target, method)
    get_stats.return_value = {'total': 4}

    response = authenticated_client.get(f'/users/admin/stats/{section}', query_string={'username': ' bob '})

    assert response.get_json()['data'] == {'total': 4}
    assert response.cache_control.no_store
    assert user_class.call_args_list == [mocker.call('alice'), mocker.call('bob')]
    get_stats.assert_called_once_with()


@pytest.mark.parametrize('section', ['queries', 'errors', 'messages'])
def test_non_admin_cannot_view_another_users_learning_stats(authenticated_client, mocker, section):
    user_class = mocker.patch('server.api.users.db.admin.User')
    user_class.return_value.is_admin = False

    response = authenticated_client.get(f'/users/admin/stats/{section}?username=bob')

    assert response.get_json()['success'] is False
    assert 'data' not in response.get_json()
    user_class.assert_called_once_with('alice')


def test_admin_learning_stats_rejects_unknown_user(authenticated_client, mocker):
    user_class = mocker.patch('server.api.users.db.admin.User')
    target = mocker.Mock()
    target.exists.return_value = False
    user_class.side_effect = [mocker.Mock(is_admin=True), target]

    response = authenticated_client.get('/users/admin/stats/errors?username=missing')

    assert response.get_json()['success'] is False
    target.get_error_stats.assert_not_called()
