import json

from fastapi.testclient import TestClient
import httpx
import pytest

from BackendNext.app import create_app
from BackendNext.auth import FirebaseAuth
from BackendNext.errors import ServiceError
from BackendNext import pharmacies
from BackendNext.settings import Settings


LOCATION = {'latitude': 28.61, 'longitude': 77.23}
AUTH = {'Authorization': 'Bearer example-account'}
WITH_SNAPSHOT = '/pharmacies/nearby?include_mapped_kendras=true'
MAPPED_KENDRA = ['123456', 'Jan Aushadhi from OpenStreetMap', 'Mapped street', 28.61, 77.23]
DISTANT_KENDRA = ['654321', 'Outside the radius', '', 28.67, 77.23]


def place(identifier, name, **overrides):
    return {
        'id': identifier, 'displayName': {'text': name}, 'location': LOCATION,
        'formattedAddress': 'Fixture address', 'businessStatus': 'OPERATIONAL',
        'nationalPhoneNumber': '+91 120 555 0100', 'rating': 4.6, 'userRatingCount': 17,
        **overrides,
    }


@pytest.fixture
def directory(monkeypatch, tmp_path, request):
    async def auth(self, header):
        if header != AUTH['Authorization']:
            raise ServiceError(401, 'Sign-in required.')
        return 'example-account'

    monkeypatch.setattr(FirebaseAuth, 'require', auth)
    snapshot = tmp_path / 'pharmacies.json'
    snapshot.write_text(json.dumps({
        'snapshot': '2026-10-09',
        'kendras': getattr(request, 'param', []),
    }), encoding='utf-8')
    monkeypatch.setattr(pharmacies, '_KENDRA_OSM', snapshot)
    replies, requests = [], []

    def upstream(request):
        assert request.url.host == 'places.googleapis.com'
        assert request.headers['X-Goog-Api-Key'] == 'fixture-credential'
        assert request.headers['X-Goog-FieldMask'] != '*'
        requests.append(request)
        reply = replies.pop(0)
        if isinstance(reply, httpx.Response):
            return reply
        return httpx.Response(200, json={'places': reply} if isinstance(reply, list) else reply)

    settings = Settings(google_places_api_key='fixture-credential')
    with TestClient(create_app(settings, transport=httpx.MockTransport(upstream))) as client:
        yield client, replies, requests


@pytest.mark.parametrize('directory', [[MAPPED_KENDRA]], indirect=True)
def test_kendra_takes_priority_only_inside_five_kilometres(directory):
    client, replies, requests = directory
    assert client.post('/pharmacies/nearby', json=LOCATION).status_code == 401
    assert not requests
    replies.append([
        place('kendraFar', 'Jan Aushadhi Kendra', location={'latitude': 28.67, 'longitude': 77.23}),
        place('kendraClosed', 'Jan Aushadhi Kendra', businessStatus='CLOSED_PERMANENTLY'),
        place('randomPlace', 'Example Chemist'),
        place('kendraNearby', 'Pradhan Mantri Jan Aushadhi Kendra'),
        place('kendraNearby', 'Pradhan Mantri Jan Aushadhi Kendra'),
    ])
    result = client.post(WITH_SNAPSHOT, headers=AUTH, json=LOCATION)
    assert result.status_code == 200
    assert result.headers['Cache-Control'] == 'private, no-store'
    assert result.json()['kind'] == 'kendra'
    assert [row['placeId'] for row in result.json()['listings']] == ['kendraNearby']
    assert result.json()['listings'][0]['phone'] == '+911205550100'
    assert len(requests) == 1
    query = json.loads(requests[0].content)
    assert query['rankPreference'] == 'DISTANCE'
    assert 'locationBias' not in query
    bounds = query['locationRestriction']['rectangle']
    for axis in LOCATION:
        assert bounds['low'][axis] < LOCATION[axis] < bounds['high'][axis]


def test_checks_next_kendra_page_before_suggesting_other_pharmacies(directory):
    client, replies, requests = directory
    replies.extend([
        {
            'places': [place('cornerKendra', 'Jan Aushadhi Kendra',
                             location={'latitude': 28.65, 'longitude': 77.27})],
            'nextPageToken': 'next-page',
        },
        {'places': [place('nextKendra', 'Jan Aushadhi Kendra')]},
    ])
    response = client.post('/pharmacies/nearby', headers=AUTH, json=LOCATION)
    assert response.status_code == 200
    assert response.json()['kind'] == 'kendra'
    assert [row['placeId'] for row in response.json()['listings']] == ['nextKendra']
    assert len(requests) == 2
    assert all(request.url.path.endswith(':searchText') for request in requests)
    first, second = (json.loads(request.content) for request in requests)
    assert second == {**first, 'pageToken': 'next-page'}
    assert 'nextPageToken' in requests[0].headers['X-Goog-FieldMask']


def test_falls_back_to_reviewed_pharmacies_without_inventing_stock_or_discounts(directory):
    client, replies, requests = directory
    replies.extend([[], [
        place('singleReview', 'One-review Pharmacy', rating=5, userRatingCount=1),
        place('manyReviews', 'Well-reviewed Pharmacy', rating=4.7, userRatingCount=180),
        place('noReviews', 'Unrated Pharmacy', rating=None),
        place('outsideRadius', 'Distant Pharmacy', location={'latitude': 28.67, 'longitude': 77.23}),
        place('closedShop', 'Closed Pharmacy', businessStatus='CLOSED_TEMPORARILY'),
    ]])
    result = client.post('/pharmacies/nearby', headers=AUTH, json=LOCATION).json()
    assert result['kind'] == 'pharmacy'
    assert [row['placeId'] for row in result['listings']] == ['manyReviews', 'singleReview', 'noReviews']
    assert all('availability' not in row and 'discount' not in row for row in result['listings'])
    assert requests[1].url.path.endswith(':searchNearby')
    assert json.loads(requests[1].content)['locationRestriction']['circle']['radius'] == 5000


@pytest.mark.parametrize('directory', [[MAPPED_KENDRA, DISTANT_KENDRA]], indirect=True)
@pytest.mark.parametrize('replies_to_use', [
    [[], [place('nearbyChemist', 'Local Chemist')]],
    [httpx.Response(503)],
])
def test_mapped_kendra_is_used_before_other_pharmacies(directory, replies_to_use):
    client, replies, _ = directory
    replies.extend(replies_to_use)
    response = client.post(WITH_SNAPSHOT, headers=AUTH, json=LOCATION)
    assert response.status_code == 200
    result = response.json()
    assert result['kind'] == 'kendra'
    assert result['source'] == 'openstreetmap'
    assert result['sourceDate'] == '2026-10-09'
    assert result['listings'] == [{
        'placeId': 'osm_123456', 'name': MAPPED_KENDRA[1], 'address': MAPPED_KENDRA[2],
        'distanceKm': 0, 'phone': None, 'rating': None, 'ratingCount': 0,
    }]


@pytest.mark.parametrize('directory', [[MAPPED_KENDRA, DISTANT_KENDRA]], indirect=True)
def test_a_closed_live_kendra_does_not_reappear_from_the_snapshot(directory):
    client, replies, _ = directory
    replies.extend([
        [place('closedKendra', 'Jan-Aushadhi Kendra', businessStatus='CLOSED_PERMANENTLY')],
        [place('nearbyChemist', 'Local Chemist')],
    ])
    response = client.post(WITH_SNAPSHOT, headers=AUTH, json=LOCATION)
    assert response.status_code == 200
    result = response.json()
    assert result['kind'] == 'pharmacy'
    assert [row['placeId'] for row in result['listings']] == ['nearbyChemist']


@pytest.mark.parametrize('directory', [[MAPPED_KENDRA]], indirect=True)
def test_existing_clients_receive_only_google_listings(directory):
    client, replies, _ = directory
    replies.extend([[], [place('nearbyChemist', 'Local Chemist')]])
    response = client.post('/pharmacies/nearby', headers=AUTH, json=LOCATION)
    assert response.status_code == 200
    result = response.json()
    assert result['kind'] == 'pharmacy'
    assert 'source' not in result
    assert [row['placeId'] for row in result['listings']] == ['nearbyChemist']
