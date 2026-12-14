from datetime import datetime, timezone
import json

from fastapi.testclient import TestClient
import httpx
import pytest

from BackendNext.app import create_app
from BackendNext.auth import FirebaseAuth
from BackendNext.camps import CampDirectory, CampSearch, _free_tests
from BackendNext.errors import ServiceError
from BackendNext.settings import Settings


def _notice(title, description, start='20-Dec-2026', end='20-Dec-2026', button=''):
    return f'''
        <h2>{title}</h2>
        <div class="content-container about-container"><h3>About</h3><p>{description}</p></div>
        <div class="apply-container">{button}</div>
        <div class="date-container"><h4>Start Date</h4><p>{start}</p><h4>End Date</h4><p>{end}</p></div>
    '''


def test_nearby_search_filters_the_live_source_and_checks_the_notice(monkeypatch):
    calls = []
    base = {
        'id': 1234, 'type': 'health_fitness', 'event_name': 'Community Health Camp',
        'event_address': 'Ward hall', 'org_name': 'Example district health office',
        'event_from_date': '2026-12-20', 'event_to_date': '2026-12-20',
        'nyf_event_pincode': 560001, 'last_rsvp_date': '2026-12-18',
        'description': 'Free blood pressure checks and blood sugar tests. Open to residents.',
    }
    walk_in = 'Eye screening tests are free. No prior registration required.'
    rows = [
        base,
        {**base, 'id': 1235, 'event_from_date': '2026-12-01', 'event_to_date': '2026-12-01'},
        {**base, 'id': 1236, 'nyf_event_pincode': 110001},
        {**base, 'id': 1237, 'description': 'Free medical consultation. Blood sugar tests available.'},
        {**base, 'id': 1238, 'description': 'Free transport for blood pressure screening.'},
        {**base, 'id': 1239},  # Official notice says the event closed.
        {**base, 'id': 1240, 'event_address': None},
        {**base, 'id': 1241, 'description': walk_in},
        {
            **base, 'id': 1242, 'event_from_date': '2026-12-07',
            'event_to_date': '2026-12-07', 'event_end_time': '04:30:00',
        },
        {**base, 'id': 1243},  # The original notice says the tests are paid.
        {**base, 'id': 1244},  # The dates in the feed and notice disagree.
        {**base, 'id': 1245},  # A disabled Apply button does not establish registration.
        {**base, 'id': 1246},  # One original notice is temporarily unavailable.
        {**base, 'id': 1247},  # Volunteers can apply, but attendee signup is unspecified.
    ]

    async def auth(self, header):
        if header != 'Bearer example-account':
            raise ServiceError(401, 'Sign-in required.')
        return 'example-account'

    async def search_on_fixed_date(self, body):
        return await original_search(self, body, now=datetime(2026, 12, 7, tzinfo=timezone.utc))

    def upstream(request):
        calls.append(request)
        if request.url.host == 'geocode.googleapis.com':
            assert request.url.path.endswith('/12.972,77.595')
            assert request.headers['X-Goog-Api-Key'] == 'fixture-credential'
            assert 'key' not in request.url.params
            return httpx.Response(200, json={
                'results': [{'addressComponents': [
                    {'types': ['country'], 'shortText': 'IN'},
                    {'types': ['postal_code'], 'longText': '560001'},
                ]}],
            })
        if request.url.host == 'search-api-prod.mybharats.in':
            body = json.loads(request.content)
            filters = body['query']['bool']['must']
            assert {'term': {'nyf_event_pincode': 560001}} in filters
            assert {'range': {'event_from_date': {'gte': '2026-12-07'}}} in filters
            page = body['page']
            if page == 3:
                return httpx.Response(503)
            assert page in {1, 2}
            entries = rows[:7] if page == 1 else rows[7:]
            return httpx.Response(201, json={'total': 55, 'records': [{'_source': row} for row in entries]})
        if request.url.host == 'www.novarace.in':
            assert request.url.path == '/sitemap.xml'
            return httpx.Response(503)
        assert request.url.host == 'mybharat.gov.in'
        key = request.url.params['key']
        if key == '1001246100':
            return httpx.Response(503)
        notices = {
            '1001234100': (
                'Free blood pressure checks, ECG tests cost ₹200. Open to local residents. Register online for the screening.',
                '20-Dec-2026', '<button><img src="icon.png">Apply</button>',
            ),
            '1001239100': (base['description'], '20-Dec-2026', '<button>Participation Closed</button>'),
            '1001241100': (walk_in, '20-Dec-2026', '<button disabled>Apply</button>'),
            '1001243100': ('Blood pressure checks cost ₹200.', '20-Dec-2026', ''),
            '1001244100': (base['description'], '19-Dec-2026', ''),
            '1001245100': (base['description'] + ' Register online for the screening.', '20-Dec-2026', '<button disabled>Apply</button>'),
            '1001247100': (
                base['description'] + ' Volunteers for the screening can register online.',
                '20-Dec-2026', '<button>Apply</button>',
            ),
        }
        description, start, button = notices[key]
        return httpx.Response(200, text=_notice(base['event_name'], description, start, button=button))

    monkeypatch.setattr(FirebaseAuth, 'require', auth)
    original_search = CampDirectory.search
    monkeypatch.setattr(CampDirectory, 'search', search_on_fixed_date)
    with TestClient(create_app(
        Settings(google_places_api_key='fixture-credential'),
        transport=httpx.MockTransport(upstream),
    )) as client:
        route = '/health-camps/nearby'
        auth_header = {'Authorization': 'Bearer example-account'}
        assert client.post(route, json={'pin_code': '560001'}).status_code == 401
        assert client.post(route, headers=auth_header, json={'pin_code': '56000'}).status_code == 422
        assert client.post(route, headers=auth_header, json={'pin_code': '560001', 'name': 'person'}).status_code == 422
        assert not calls
        result = client.post(route, headers=auth_header, json={
            'location': {'latitude': 12.9716, 'longitude': 77.5946},
        })
        assert result.status_code == 200
        assert result.headers['Cache-Control'] == 'private, no-store'
        assert result.json()['pinCode'] == '560001'
        first, second, third, volunteer = result.json()['camps']
        assert first['freeTests'] == ['Blood pressure check']
        assert first['registerBy'] == '2026-12-18'
        assert first['registration'] == 'online'
        assert first['audience'] == 'Open to local residents'
        assert second['registration'] == 'walk_in'
        assert second['freeTests'] == ['Eye screening']
        assert second['registerBy'] is None
        assert third['registration'] == 'notice'
        assert volunteer['registration'] == 'notice'
        assert volunteer['registerBy'] is None
        assert len(calls) == 13


def test_pin_search_distinguishes_empty_results_from_a_feed_error(monkeypatch):
    async def auth(self, header):
        return 'example-account'

    responses = [
        httpx.Response(201, json={'records': []}),
        httpx.Response(503),
    ]
    monkeypatch.setattr(FirebaseAuth, 'require', auth)
    with TestClient(create_app(
        Settings(), transport=httpx.MockTransport(lambda _: responses.pop(0)),
    )) as client:
        body = {'pin_code': '560001'}
        result = client.post('/health-camps/nearby', json=body)
        assert result.status_code == 200
        assert result.json()['camps'] == []
        assert client.post('/health-camps/nearby', json=body).status_code == 502


def test_pin_search_expands_only_to_the_confirmed_district(monkeypatch):
    async def auth(self, header):
        return 'example-account'

    async def search_on_fixed_date(self, body):
        return await original_search(self, body, now=datetime(2026, 12, 7, tzinfo=timezone.utc))

    queries = []
    fixture = {
        'id': 1212, 'type': 'health_fitness', 'event_name': 'Community screening',
        'event_address': 'District hall', 'org_name': 'District health office',
        'event_from_date': '2026-12-20', 'nyf_event_pincode': 560002,
        'state_id': 15, 'city_id': 321, 'description': 'Free blood sugar test.',
    }
    allow_expansion = True

    def upstream(request):
        if request.url.host == 'www.novarace.in':
            assert request.url.path == '/sitemap.xml'
            return httpx.Response(503)
        if request.url.host == 'geocode.googleapis.com':
            assert request.url.path.endswith('/address')
            assert request.url.params['address.postalCode'] == '560001'
            return httpx.Response(200, json={'results': [{'addressComponents': [
                {'types': ['country'], 'shortText': 'IN'},
                {'types': ['postal_code'], 'longText': '560001'},
                {'types': ['administrative_area_level_1'], 'longText': 'Karnataka'},
                {'types': ['administrative_area_level_2'], 'longText': 'Bangalore Division'},
                {'types': ['administrative_area_level_3'], 'longText': 'Bengaluru Urban'},
            ]}]})
        if request.url.path == '/pages/getDistrictLgdcode':
            if not allow_expansion:
                return httpx.Response(503)
            options = {
                b'state_id=0': '<option value="15">KARNATAKA</option>',
                b'state_id=15': '<option value="320">BENGALURU RURAL</option><option value="321">BENGALURU URBAN</option>',
            }
            return httpx.Response(200, text=options[request.content])
        if request.url.host == 'search-api-prod.mybharats.in':
            filters = json.loads(request.content)['query']['bool']['must']
            queries.append(filters)
            if {'term': {'nyf_event_pincode': 560001}} in filters:
                return httpx.Response(201, json={'records': []})
            assert {'term': {'state_id': 15}} in filters
            assert {'term': {'city_id': 321}} in filters
            unrelated = {**fixture, 'city_id': 320, 'id': 1230}
            return httpx.Response(201, json={'records': [
                {'_source': fixture}, {'_source': unrelated},
            ]})
        assert request.url.params['key'] == '1001212100'
        return httpx.Response(200, text=_notice(fixture['event_name'], fixture['description']))

    monkeypatch.setattr(FirebaseAuth, 'require', auth)
    original_search = CampDirectory.search
    monkeypatch.setattr(CampDirectory, 'search', search_on_fixed_date)
    with TestClient(create_app(
        Settings(google_places_api_key='fixture-credential'),
        transport=httpx.MockTransport(upstream),
    )) as client:
        body = {'pin_code': '560001'}
        result = client.post('/health-camps/nearby', json=body)
        assert result.status_code == 200
        assert result.json()['district'] == 'Bengaluru Urban'
        assert [camp['pinCode'] for camp in result.json()['camps']] == ['560002']
        assert len(queries) == 2

        allow_expansion = False
        fallback = client.post('/health-camps/nearby', json=body)
        assert fallback.status_code == 200
        assert fallback.json()['pinCode'] == '560001'
        assert fallback.json()['district'] is None
        assert fallback.json()['camps'] == []


@pytest.mark.parametrize('government_feed', ['empty', 'available', 'unavailable'])
def test_verified_organizer_notice_is_independent_of_the_government_feed(monkeypatch, government_feed):
    async def auth(self, header):
        return 'example-account'

    original_search = CampDirectory.search

    async def search_on_fixed_date(self, body):
        return await original_search(self, body, now=datetime(2026, 12, 7, tzinfo=timezone.utc))

    destination = 'https://www.novarace.in/events/lions-screening/'
    candidates = {
        destination: ('Local stadium', 'Free eye-screening camp', 'EventScheduled', '20th December'),
        'https://www.novarace.in/events/lions-other-pin/':
            ('Other stadium', 'Free eye-screening camp', 'EventScheduled', '20th December'),
        'https://www.novarace.in/events/lions-cancelled/':
            ('Local stadium', 'Free eye-screening camp', 'EventCancelled', '20th December'),
        'https://www.novarace.in/events/lions-stale/':
            ('Local stadium', 'Free eye-screening camp', 'EventScheduled', '19th December'),
    }
    geocoded = []
    government_camp = {
        'id': 1357, 'type': 'health_fitness', 'event_name': 'Government health camp',
        'event_address': 'Government hall', 'org_name': 'District health office',
        'event_from_date': '2026-12-20', 'nyf_event_pincode': 560001,
        'description': 'Free blood pressure checks. No prior registration required.',
    }

    def upstream(request):
        if request.url.host == 'search-api-prod.mybharats.in':
            if government_feed == 'unavailable':
                return httpx.Response(503)
            rows = [{'_source': government_camp}] if government_feed == 'available' else []
            return httpx.Response(201, json={'records': rows})
        if request.url.host == 'mybharat.gov.in':
            assert request.url.params['key'] == '1001357100'
            return httpx.Response(200, text=_notice(government_camp['event_name'], government_camp['description']))
        if request.url.host == 'geocode.googleapis.com':
            address = request.url.params.get('address.addressLines')
            pin = '560001'
            if address:
                assert 'results.granularity' in request.headers['X-Goog-FieldMask']
                geocoded.append(address)
                if address == 'Other stadium':
                    pin = '560002'
            return httpx.Response(200, json={'results': [{
                'granularity': 'ROOFTOP',
                'addressComponents': [
                    {'types': ['country'], 'shortText': 'IN'},
                    {'types': ['postal_code'], 'longText': pin},
                ],
            }]})
        if request.url.path == '/sitemap.xml':
            urls = [*candidates, 'https://unverified.example/events/lions-camp/']
            return httpx.Response(200, text='<urlset>' + ''.join(f'<loc>{url}</loc>' for url in urls) + '</urlset>')
        assert request.url.host == 'www.novarace.in'
        venue, screening, status, day = candidates[str(request.url)]
        event = json.dumps({
            '@type': 'SportsEvent',
            'name': 'Community vision event',
            'eventStatus': f'https://schema.org/{status}',
            'startDate': '2026-12-20T04:00:00Z',
        })
        return httpx.Response(200, text=f'''
            <script type="application/ld+json">{event}</script>
            <div class="ed-about-text">
                Date: Sunday, {day} 2026<br>Venue: {venue}<br>
                {screening}<br>Open to local residents.<br>Organised by Lions International
            </div>
        ''')

    monkeypatch.setattr(FirebaseAuth, 'require', auth)
    monkeypatch.setattr(CampDirectory, 'search', search_on_fixed_date)
    with TestClient(create_app(
        Settings(google_places_api_key='fixture-credential'),
        transport=httpx.MockTransport(upstream),
    )) as client:
        result = client.post('/health-camps/nearby', json={'pin_code': '560001'})
        assert result.status_code == 200
        assert result.json()['usedMaps'] is True
        assert result.json()['district'] is None
        expected = [{
            'title': 'Community vision event',
            'venue': 'Local stadium',
            'organizer': 'Lions International',
            'startsOn': '2026-12-20',
            'endsOn': None,
            'freeTests': ['Eye screening'],
            'registration': 'notice',
            'registerBy': None,
            'audience': 'Open to local residents',
            'sourceUrl': destination,
            'pinCode': '560001',
        }]
        camps = result.json()['camps']
        if government_feed == 'available':
            private_camp, public_camp = camps
            assert [private_camp] == expected
            assert public_camp['title'] == government_camp['event_name']
            assert public_camp['freeTests'] == ['Blood pressure check']
            assert public_camp['registration'] == 'walk_in'
        else:
            assert camps == expected
        assert sorted(geocoded) == ['Local stadium', 'Other stadium']


def test_only_explicitly_free_tests_are_shown():
    assert _free_tests('Blood pressure checks are free. Blood sugar tests are paid.') == ['Blood pressure check']
    assert not _free_tests('Free entry for eye screening. A free consultation is offered before the ECG.')
    assert not _free_tests('Free medical camp with eye tests.')
    assert _free_tests('Free eye screening, blood sugar test costs ₹100.') == ['Eye screening']
    assert _free_tests('ECG offered for Rs. 200, blood pressure checks are free.') == ['Blood pressure check']
    assert _free_tests('Free blood sugar checks, eye screening and ECG.') == ['Blood sugar test', 'Eye screening', 'ECG']
    assert _free_tests('Free chest X-ray\nTB screening\nHIV testing\nBlood sugar testing') == ['X-ray']
    assert not _free_tests('Free eye screening is not available. No free dental screening.')
    assert not _free_tests('Free eye screening is no longer offered.')
    assert not _free_tests('Free blood pressure checks and ECG offered for INR 200.')
    assert CampSearch(pin_code='560001').location is None
