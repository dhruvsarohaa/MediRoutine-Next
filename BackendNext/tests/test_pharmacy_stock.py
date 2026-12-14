import json

from fastapi.testclient import TestClient
import httpx

from BackendNext.app import create_app
from BackendNext.auth import FirebaseAuth
from BackendNext.errors import ServiceError
from BackendNext.settings import Settings


def test_stock_is_authenticated_branch_specific_and_reports_exact_packs(monkeypatch, tmp_path):
    async def auth(self, header):
        if header != 'Bearer example-account':
            raise ServiceError(401, 'Sign-in required.')
        return 'example-account'

    monkeypatch.setattr(FirebaseAuth, 'require', auth)
    config = tmp_path / 'partner.json'
    config.write_text(json.dumps({
        'environment': 'staging', 'pharmacies': {'StoreA': 'fixture-key'},
    }), encoding='utf-8')
    requests = []

    def product(identifier, name, **overrides):
        return {
            'medicine_id': identifier, 'medicine_name': name, 'dosage_type': 'tablet',
            'available_for_patient': 'yes', 'packing_size': '10 tablets',
            'mrp': 30, 'price': '24', **overrides,
        }

    def upstream(request):
        data = json.loads(request.content)
        requests.append((request.url.path, data))
        if request.url.host == 'places.googleapis.com':
            return httpx.Response(200, json={'places': [
                {'id': store, 'displayName': {'text': store}, 'location': data['locationRestriction']['circle']['center']}
                for store in ['StoreA', 'StoreB']
            ] if request.url.path.endswith(':searchNearby') else []})
        assert request.url.host == 'ews-staging-api-product.portal-evital.com'
        assert data['apikey'] == 'fixture-key'
        if request.url.path.endswith('/search'):
            assert set(data) == {'apikey', 'searchstring', 'show_sale_rate'}
            assert data['show_sale_rate'] == 'yes'
            result = [
                product('ten', 'Example 10 Tablet', content='Synthetic ingredient (10 mg)'),
                product('fifteen', 'Example 10 mg Tablet', packing_size='15 tablets', price='35'),
                product('chain', 'Example 10 Tablet', content='Synthetic ingredient (10mg)'),
                product('dose', 'Example 100 Tablet', content='Synthetic ingredient (100mg)'),
                product('form', 'Example 10', dosage_type='capsule', content='Synthetic ingredient (10mg)'),
                product('release', 'Example 10 XR Tablet', content='Synthetic ingredient (10mg)'),
                product('discontinued', 'Example 10 mg Tablet', m_discontinued='yes'),
                product('unknown-strength', 'Example 10 Tablet'),
                product('conflicting-strength', 'Example 10 Tablet', content='Synthetic ingredient (5mg)'),
                product('conflicting-title', 'Example 10 mg Tablet', content='Synthetic ingredient (5mg)'),
                product('combination', 'Example 10 Tablet', content='Synthetic ingredient (10mg) + Other (5mg)'),
            ]
            rows = {'result': result if data['searchstring'] == 'example 10' else []}
        else:
            assert json.loads(data['medicine_ids']) == ['ten', 'fifteen', 'chain']
            rows = {'results': [
                {'medicine_id': 'ten', 'strip_quantity': 2, 'availability': []},
                {'medicine_id': 'fifteen', 'strip_quantity': 0.5, 'availability': []},
                {'medicine_id': 'chain', 'strip_quantity': 100, 'availability': [{'strip_quantity': 50}]},
            ]}
        return httpx.Response(200, json={'status_code': '1', 'data': rows})

    settings = Settings(google_places_api_key='fixture-places', evitalrx_pharmacies_file=str(config))
    with TestClient(create_app(settings, transport=httpx.MockTransport(upstream))) as client:
        auth_header = {'Authorization': 'Bearer example-account'}
        item = {'label': 'Example 10 mg Tablet', 'form': 'tablet'}
        assert client.post('/pharmacies/stock', json={'placeId': 'StoreA', 'items': [item]}).status_code == 401
        assert client.post('/pharmacies/stock', headers=auth_header, json={
            'placeId': 'StoreB', 'items': [item],
        }).status_code == 404
        assert client.post('/pharmacies/stock', headers=auth_header, json={
            'placeId': 'StoreA', 'items': [{**item, 'memberId': 'private-profile'}],
        }).status_code == 422
        assert not requests
        directory = client.post('/pharmacies/nearby', headers=auth_header, json={'latitude': 28, 'longitude': 77})
        listings = directory.json()['listings']
        assert [listing.get('stockCheck') for listing in listings] == ['staging', None]
        assert len(requests) == 2  # The directory sends the location only to Places.
        response = client.post('/pharmacies/stock', headers=auth_header, json={
            'placeId': 'StoreA', 'items': [item, {'label': 'Unknown', 'form': 'tablet'}],
        })
        assert response.status_code == 200
        assert response.headers['Cache-Control'] == 'private, no-store'
        result = response.json()
        assert result['source'] == 'eVitalRx'
        assert result['environment'] == 'staging'
        assert result['items'] == [{'packs': [
            {'product': 'Example 10 Tablet', 'description': '10 tablets', 'inStock': True,
             'priceInr': 24, 'mrpInr': 30, 'discountPercent': 20},
            {'product': 'Example 10 mg Tablet', 'description': '15 tablets', 'inStock': False,
             'priceInr': None, 'mrpInr': 30, 'discountPercent': None},
            {'product': 'Example 10 Tablet', 'description': '10 tablets', 'inStock': None,
             'priceInr': None, 'mrpInr': None, 'discountPercent': None},
        ]}, {'packs': []}]
