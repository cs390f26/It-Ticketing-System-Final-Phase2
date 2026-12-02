import pytest


@pytest.mark.parametrize(
    "path",
    ["/", "/submit", "/queue", "/ticket", "/static/styles.css"],
)
def test_pages_are_not_served(client, path):
    response = client.get(path)
    assert response.status_code == 404
