import json

from fastapi.testclient import TestClient
import httpx
import pytest

from BackendNext.app import create_app
from BackendNext.auth import FirebaseAuth
from BackendNext.doctors import DoctorDirectory
from BackendNext.errors import ServiceError
from BackendNext.settings import Settings


PLACE = 'SyntheticPlaceId'
COUNCIL = 'Example State Medical Council'
NAME = 'Dr. Synthetic Kapoor'
REGISTRY_CHECK = {'doctorName': NAME, 'registrationNumber': 'REG-4321', 'council': COUNCIL}
LOCATION = {'latitude': 28.61, 'longitude': 77.23}
AUTH = {'Authorization': 'Bearer test-account'}


def _place(identifier=PLACE, **overrides):
    return {
        'id': identifier, 'displayName': {'text': NAME}, 'businessStatus': 'OPERATIONAL',
        'formattedAddress': '123 Fixture Street, New Delhi', 'location': LOCATION,
        'googleMapsUri': 'https://www.google.com/maps/place/fixture', 'rating': 4.6, 'userRatingCount': 13,
        **overrides,
    }


def _registry(**overrides):
    return {
        'name': 'KAPOOR, SYNTHETIC', 'registration_no': 'REG-4321', 'state_medical_council': COUNCIL,
        'qualification': 'M.B.B.S.', 'removed_status': None,
        'permanent_address': 'private fixture address', 'father_name': 'private fixture name', **overrides,
    }


@pytest.fixture
def directory(monkeypatch, tmp_path):
    async def auth(self, header):
        if header != AUTH['Authorization']:
            raise ServiceError(401, 'Sign-in required.')
        return 'test-account'

    monkeypatch.setattr(FirebaseAuth, 'require', auth)
    file = tmp_path / 'published.json'
    file.write_text(json.dumps([{
        'placeId': PLACE, 'doctorName': NAME, 'registration': REGISTRY_CHECK,
        'registrationFee': {'amount': 'INR 200', 'source': 'Fixture Clinic', 'url': 'https://clinic.example/fees'},
        'consultationFee': {'amount': 'INR 500', 'source': 'Fixture Clinic', 'url': 'https://clinic.example/fees'},
        'reviews': [{'source': 'Example Review Site', 'rating': 4.2, 'count': 9, 'url': 'https://ratings.example/doctor'}],
    }]), encoding='utf-8')
    calls = []
    register = [_registry()]

    def upstream(request):
        calls.append(request)
        if request.url.host == 'places.googleapis.com':
            assert request.headers['X-Goog-Api-Key'] == 'fixture-credential'
            assert request.headers['X-Goog-FieldMask'] != '*'
            if request.url.path.endswith(':searchText'):
                return httpx.Response(200, json={'places': [
                    _place('SyntheticFarId', location={'latitude': 27.1767, 'longitude': 78.0081}),
                    _place('SyntheticClosedId', businessStatus='CLOSED_PERMANENTLY'),
                    _place(), _place(),
                ]})
            return httpx.Response(200, json=_place(
                websiteUri='https://clinic.example/', internationalPhoneNumber='+91 120 555 0100',
                reviews=[{'rating': 5, 'text': {'text': 'Synthetic review'},
                          'authorAttribution': {'displayName': 'Test Reviewer', 'uri': 'https://www.google.com/maps/contrib/fixture'}}],
            ))
        assert request.url.host == 'nmc.org.in'
        assert request.url.params['reg_no'] == 'REG-4321'
        return httpx.Response(200, json={'data': register, 'success': True})

    settings = Settings(google_places_api_key='fixture-credential', doctor_evidence_file=str(file))
    with TestClient(create_app(settings, transport=httpx.MockTransport(upstream))) as client:
        yield client, calls, register


def test_search_requires_sign_in_and_filters_distance_duplicates_and_closed(directory):
    client, calls, _ = directory
    payload = {**LOCATION, 'specialty': 'Cardiology'}
    assert client.post('/doctors/search', json=payload).status_code == 401
    assert not calls
    assert client.post('/doctors/search', json={'latitude': 28.61}, headers=AUTH).status_code == 422
    response = client.post('/doctors/search', json=payload, headers=AUTH)
    assert response.status_code == 200
    assert response.headers['Cache-Control'] == 'private, no-store'
    assert [d['placeId'] for d in response.json()['doctors']] == [PLACE]
    assert response.json()['doctors'][0]['hasPublishedRegistration'] is True
    search = json.loads(calls[0].content)
    assert search['locationBias']['circle']['center'] == LOCATION
    assert search['includedType'] == 'doctor' and search['textQuery'] == 'cardiologist'


def test_profile_includes_contact_fees_reviews_and_exact_registration(directory):
    client, _, _ = directory
    response = client.post('/doctors/profile', json={'placeId': PLACE}, headers=AUTH)
    assert response.status_code == 200
    doctor = response.json()
    assert doctor['phone'] == '+91 120 555 0100'
    assert doctor['appointmentContacts'][0]['phone'] == '+911205550100'
    assert doctor['appointmentContacts'][0]['source'] == 'Google Maps'
    assert doctor['website'] == 'https://clinic.example/'
    assert doctor['registrationFee']['amount'] == 'INR 200'
    assert doctor['consultationFee']['amount'] == 'INR 500'
    assert doctor['otherReviews'][0]['source'] == 'Example Review Site'
    assert doctor['reviews'][0]['author'] == 'Test Reviewer'
    assert doctor['registry']['status'] == 'matched' and doctor['registry']['qualification'] == 'M.B.B.S.'
    assert 'private fixture' not in response.text


def test_registry_rejects_same_name_wrong_council_and_exposes_no_removed_badge(directory):
    client, _, registry = directory
    endpoint = '/doctors/registration'
    patient = {**REGISTRY_CHECK, 'council': 'A different council'}
    assert client.post(endpoint, json=patient, headers=AUTH).json()['status'] == 'no_match'
    registry[0]['removed_status'] = 'Removed from register'
    assert client.post(endpoint, json=REGISTRY_CHECK, headers=AUTH).json()['status'] == 'review_register'


def test_openstreetmap_search_and_profiles_work_without_places_key(monkeypatch):
    async def authenticate(self, header):
        return 'test-account'

    async def verify_published_registration(self, request):
        assert request.registrationNumber == 'DMC/R/13762'
        assert request.council == 'Delhi Medical Council'
        return {'status': 'matched'}

    monkeypatch.setattr(FirebaseAuth, 'require', authenticate)
    monkeypatch.setattr(DoctorDirectory, 'registration', verify_published_registration)
    with TestClient(create_app(Settings())) as client:
        response = client.post('/doctors/search', json={'latitude': 29.103, 'longitude': 77.269}, headers=AUTH)
        assert response.status_code == 200
        result = response.json()
        assert result['source'] == 'openstreetmap' and result['expanded']
        assert result['sourceDate'] and result['doctors']
        first = result['doctors'][0]
        assert 20 < first['distanceKm'] <= 50
        assert first['mapsUrl'].startswith('https://www.openstreetmap.org/node/')
        profile = client.post('/doctors/profile', json={'placeId': first['placeId']}, headers=AUTH).json()
        assert profile['source'] == 'openstreetmap' and profile['registry'] is None
        assert profile['phone'] == '' and profile['registrationFee'] is None and not profile['reviews']
        assert not profile['appointmentContacts']
        sourced = client.post('/doctors/profile', json={'placeId': 'osm_7622516649'}, headers=AUTH).json()
        assert sourced['consultationFee']['source'].startswith('Lybrate')
        contact, = sourced['appointmentContacts']
        assert contact['id'] == 'noble-kundli' and contact['phone'] == '+918397003030'
        assert 'Kundli' in contact['address'] and 'Sector 23' not in contact['address']
        assert sourced['publishedQualification']['qualification'] == 'MBBS, MD Dermatology'
        assert len(sourced['otherReviews']) == 2
        assert sourced['registrationFee'] is None and sourced['registry'] is None
        matching_area = client.post('/doctors/search', json={
            'area': 'Shalimar Bagh, New Delhi', 'query': 'Prateek Nagrani', 'specialty': 'Dermatology',
        }, headers=AUTH).json()
        assert matching_area['doctors'][0]['placeId'] == 'osm_12000543572'
        other = client.post('/doctors/profile', json={'placeId': 'osm_12000543572'}, headers=AUTH).json()
        assert other['appointmentContacts'][0]['phone'] == '+919268880303'
        assert other['consultationFee']['source'] == 'Practo · Max Shalimar Bagh'
        assert other['registrationFee']['amount'].startswith('₹200 ')
        assert other['registrationFee']['source'] == 'MediBuddy · Max Shalimar Bagh'
        assert other['registry']['status'] == 'matched'
        assert {review['source'].partition(' · ')[0] for review in other['otherReviews']} == {'HexaHealth', 'Practo'}
