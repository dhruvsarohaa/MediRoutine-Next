import json
import logging
from pathlib import Path
import re
from typing import Annotated
from urllib.parse import quote, urlsplit

from fastapi import APIRouter, Request
from fastapi.responses import HTMLResponse
import httpx
from pydantic import BaseModel, Field, HttpUrl, StringConstraints, TypeAdapter, ValidationError, model_validator

from .errors import ServiceError
from .places import PlacesClient, distance_km as _distance


router = APIRouter(prefix='/doctors', include_in_schema=False)
_REGISTER = 'https://nmc.org.in/indian-medical-register/search'
_REGISTER_PAGE = 'https://nmc.org.in/information-desk/indian-medical-register'
_RADIUS_KM = 20
_OSM_EXTENDED_KM = 50
_OSM_DATA = Path(__file__).with_name('doctor_osm_india.json')
_PUBLISHED_DATA = Path(__file__).with_name('doctor_published_sources.json')
_ID = Annotated[str, StringConstraints(pattern=r'^[A-Za-z0-9_-]{5,200}$')]
_short = Annotated[str, StringConstraints(strip_whitespace=True, max_length=120)]
_SEARCH_FIELDS = 'id,displayName,formattedAddress,location,businessStatus,googleMapsUri,rating,userRatingCount'
_DETAIL_FIELDS = _SEARCH_FIELDS + ',nationalPhoneNumber,internationalPhoneNumber,websiteUri,attributions,reviews'
_SPECIALTIES = {
    'All': 'medical doctor', 'General Medicine': 'general physician', 'Cardiology': 'cardiologist',
    'Diabetology': 'diabetologist', 'Pediatrics': 'pediatrician', 'Neurology': 'neurologist',
    'Orthopedics': 'orthopedic doctor', 'Dermatology': 'dermatologist', 'Gynecology': 'gynecologist',
}


class NearbyQuery(BaseModel):
    latitude: float | None = Field(default=None, ge=-90, le=90, allow_inf_nan=False)
    longitude: float | None = Field(default=None, ge=-180, le=180, allow_inf_nan=False)
    area: _short = ''
    query: _short = ''
    specialty: _short = 'All'
    language: str = Field(default='en', pattern=r'^[a-z]{2}$')

    @model_validator(mode='after')
    def check_area(self):
        if (self.latitude is None) != (self.longitude is None) or (self.latitude is None and not self.area):
            raise ValueError('A location or area is required.')
        if self.specialty not in _SPECIALTIES:
            raise ValueError('Choose a listed specialty.')
        return self


class ProfileQuery(BaseModel):
    placeId: _ID
    language: str = Field(default='en', pattern=r'^[a-z]{2}$')


class RegistrationQuery(BaseModel):
    doctorName: _short = Field(min_length=3)
    registrationNumber: _short = Field(min_length=1)
    council: _short = Field(min_length=3)


class PublishedFee(BaseModel):
    amount: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=50)]
    source: _short
    url: HttpUrl
    checkedOn: _short = ''


class PublishedReview(BaseModel):
    source: _short
    url: HttpUrl
    rating: float | None = Field(default=None, gt=0, le=5)
    count: int | None = Field(default=None, gt=0)
    metric: _short = ''

    @model_validator(mode='after')
    def has_measurement(self):
        if self.rating is None and not self.metric:
            raise ValueError('Provide a rating or the source’s review metric.')
        return self


class PublishedQualification(BaseModel):
    qualification: _short
    source: _short
    url: HttpUrl


class AppointmentContact(BaseModel):
    id: _ID
    clinicName: _short = Field(min_length=1)
    address: Annotated[str, StringConstraints(strip_whitespace=True, max_length=250)] = ''
    phone: Annotated[str, StringConstraints(pattern=r'^\+?[0-9]{7,15}$')]
    source: _short = Field(min_length=1)
    url: HttpUrl


class PublishedProfile(BaseModel):
    placeId: _ID
    doctorName: _short = Field(min_length=3)
    registration: RegistrationQuery | None = None
    registrationFee: PublishedFee | None = None
    consultationFee: PublishedFee | None = None
    reviews: list[PublishedReview] = Field(default_factory=list, max_length=8)
    qualification: PublishedQualification | None = None
    appointmentContacts: list[AppointmentContact] = Field(default_factory=list, max_length=8)


def _name(value):
    value = re.split(r'\s*[|\u2013\u2014(]|\s+-\s+', value or '', maxsplit=1)[0]
    words = re.findall(r'[^\W\d_]+', value.casefold())
    return sorted(w for w in words if w not in {'dr', 'doctor', 'clinic', 'prof', 'physician'})


def _text(value):
    return value.strip() if isinstance(value, str) else ''


def _url(value):
    if isinstance(value, str):
        try:
            parsed = urlsplit(value)
            if parsed.scheme in {'https', 'http'} and parsed.hostname and not parsed.username and not parsed.password:
                return value
        except ValueError:
            pass
    return None


class DoctorDirectory:
    def __init__(self, client: httpx.AsyncClient, key=None, evidence_file=None):
        self.client = client
        self._key = key
        self._google = PlacesClient(client, key, 'doctor directory')
        read_profiles = TypeAdapter(list[PublishedProfile]).validate_json
        profiles = read_profiles(_PUBLISHED_DATA.read_bytes())
        if evidence_file:
            try:
                profiles.extend(read_profiles(Path(evidence_file).read_bytes()))
            except (OSError, ValidationError):
                logging.getLogger(__name__).warning('Published doctor sources could not be loaded')
        self._profiles = {p.placeId: p for p in profiles}
        local = json.loads(_OSM_DATA.read_text(encoding='utf-8'))
        self._snapshot_date = local['snapshot']
        self._osm = {f'osm_{row[0]}': row for row in local['doctors']}

    def throttle(self, actor):
        self._google.throttle(actor)

    async def _places(self, method, path, fields, **args):
        return await self._google.request(method, path, fields, **args)

    def _published(self, item):
        record = self._profiles.get(item['placeId'])
        if record is not None and _name(record.doctorName) == _name(item['name']):
            return record
        return None

    @staticmethod
    def _place(place):
        title = _text((place.get('displayName') or {}).get('text'))
        identifier = _text(place.get('id'))
        if not title or not re.fullmatch(r'[A-Za-z0-9_-]{5,200}', identifier):
            return None
        if place.get('businessStatus') not in (None, 'OPERATIONAL'):
            return None
        return {
            'placeId': identifier, 'name': title, 'address': _text(place.get('formattedAddress')),
            'mapsUrl': _url(place.get('googleMapsUri')), 'rating': place.get('rating'),
            'ratingCount': place.get('userRatingCount'), 'source': 'google',
        }

    def _osm_place(self, identifier, row, *, language='en', distance=None):
        node, name, latin, address, city, district, state, specialty, _, _ = row
        item = {
            'placeId': identifier, 'name': (latin or name) if language == 'en' else name,
            'address': address or ', '.join(dict.fromkeys(part for part in (city, district, state) if part)),
            'source': 'openstreetmap', 'sourceDate': self._snapshot_date, 'mappedSpecialty': specialty,
            'mapsUrl': f'https://www.openstreetmap.org/node/{node}', 'distanceKm': distance,
        }
        extra = self._published(item)
        item['hasPublishedRegistration'] = bool(extra and extra.registration)
        return item

    def _osm_search(self, request):
        words = request.query.casefold().split()
        area = ' '.join(request.area.casefold().replace(',', ' ').split())
        alternatives = {
            'General Medicine': ('general', 'family', 'primary'), 'Cardiology': ('cardio',),
            'Diabetology': ('diabet', 'endocrin'), 'Pediatrics': ('paediatr', 'pediatr'),
            'Neurology': ('neurol',), 'Orthopedics': ('orthope', 'orthopa',),
            'Dermatology': ('dermat',), 'Gynecology': ('gynaeco', 'gyneco',),
        }.get(request.specialty)
        found = []
        for identifier, row in self._osm.items():
            _, name, latin, street, city, district, state, specialty, latitude, longitude = row
            address = ' '.join(part for part in (street, city, district, state) if part).casefold()
            published = self._published({'placeId': identifier, 'name': latin or name})
            practices = [contact.address.casefold() for contact in published.appointmentContacts] if published else []
            published_text = published.qualification.qualification if published and published.qualification else ''
            field = f'{specialty or ""} {published_text}'.casefold()
            if area and not any(area in ' '.join(value.replace(',', ' ').split()) for value in [address, *practices]):
                continue
            if alternatives and not any(spec in field for spec in alternatives):
                continue
            searchable = f'{name} {latin or ""} {address}'.casefold()
            if not all(word in searchable for word in words):
                continue
            distance = None if request.latitude is None else _distance(request.latitude, request.longitude, latitude, longitude)
            if distance is None or distance <= _OSM_EXTENDED_KM:
                found.append((identifier, row, distance))
        if request.latitude is not None:
            found.sort(key=lambda value: value[2])
            closer = [value for value in found if value[2] <= _RADIUS_KM]
            expanded = not closer and bool(found)
            if closer:
                found = closer
        else:
            found.sort(key=lambda value: value[1][1].casefold())
            expanded = False
        return {
            'doctors': [self._osm_place(id, row, language=request.language, distance=round(km, 1) if km is not None else None)
                        for id, row, km in found[:20]],
            'source': 'openstreetmap', 'sourceDate': self._snapshot_date, 'expanded': expanded,
        }

    async def search(self, request: NearbyQuery):
        if not self._key:
            return self._osm_search(request)
        try:
            result = await self._google_search(request)
        except ServiceError as error:
            if error.status_code not in {502, 503}:
                raise
            return self._osm_search(request)
        return result if result['doctors'] else self._osm_search(request)

    async def _google_search(self, request: NearbyQuery):
        category = _SPECIALTIES[request.specialty]
        payload = {
            'textQuery': ' '.join(filter(None, (request.query, category, request.area))),
            'includedType': 'doctor', 'strictTypeFiltering': True,
            'pageSize': 20, 'regionCode': 'IN', 'languageCode': request.language,
        }
        if request.latitude is not None:
            payload['locationBias'] = {'circle': {'center': {
                'latitude': request.latitude, 'longitude': request.longitude,
            }, 'radius': _RADIUS_KM * 1000}}
        response = await self._places('POST', ':searchText', ','.join('places.' + f for f in _SEARCH_FIELDS.split(',')), json=payload)
        found = []
        seen = set()
        for place in response.get('places', []):
            item = self._place(place)
            if item is None or item['placeId'] in seen:
                continue
            distance = None
            if request.latitude is not None:
                location = place.get('location') or {}
                try:
                    distance = _distance(request.latitude, request.longitude, location['latitude'], location['longitude'])
                except (KeyError, TypeError, ValueError):
                    continue
                if distance > _RADIUS_KM:
                    continue
            item['distanceKm'] = round(distance, 1) if distance is not None else None
            item['hasPublishedRegistration'] = bool((extra := self._published(item)) and extra.registration)
            seen.add(item['placeId'])
            found.append(item)
        if request.latitude is not None:
            found.sort(key=lambda row: row['distanceKm'])
        return {'doctors': found, 'source': 'google'}

    async def profile(self, request: ProfileQuery):
        if request.placeId.startswith('osm_'):
            row = self._osm.get(request.placeId)
            item = self._osm_place(request.placeId, row, language=request.language) if row is not None else None
            place = {}
        else:
            place = await self._places('GET', '/' + quote(request.placeId, safe=''), _DETAIL_FIELDS, params={
                'languageCode': request.language, 'regionCode': 'IN',
            })
            item = self._place(place)
        if item is None or item['placeId'] != request.placeId:
            raise ServiceError(404, 'This listing is no longer available.')
        extra = self._published(item)
        registry = None
        if extra and extra.registration:
            try:
                registry = await self.registration(extra.registration)
            except ServiceError:
                registry = {'status': 'unavailable'}
        phone = _text(place.get('internationalPhoneNumber')) or _text(place.get('nationalPhoneNumber'))
        contacts = [contact.model_dump(mode='json') for contact in extra.appointmentContacts] if extra else []
        dial_number = re.sub(r'[\s().-]', '', phone)
        if re.fullmatch(r'\+?[0-9]{7,15}', dial_number):
            contacts.insert(0, {
                'id': 'listing', 'clinicName': item['name'], 'address': item['address'],
                'phone': dial_number, 'source': 'Google Maps', 'url': item['mapsUrl'],
            })
        item.update({
            'phone': phone, 'appointmentContacts': contacts,
            'website': _url(place.get('websiteUri')), 'registry': registry,
            'publishedQualification': extra.qualification.model_dump(mode='json') if extra and extra.qualification else None,
            'registrationFee': extra.registrationFee.model_dump(mode='json') if extra and extra.registrationFee else None,
            'consultationFee': extra.consultationFee.model_dump(mode='json') if extra and extra.consultationFee else None,
            'otherReviews': [x.model_dump(mode='json') for x in extra.reviews] if extra else [],
            'attributions': [
                {'name': _text(value.get('provider')), 'url': _url(value.get('providerUri'))}
                for value in place.get('attributions', []) if _text(value.get('provider'))
            ],
            'reviews': [
                {'text': _text((review.get('text') or {}).get('text')), 'rating': review.get('rating'),
                 'date': _text(review.get('relativePublishTimeDescription')), 'url': _url(review.get('googleMapsUri')),
                 'author': _text(author.get('displayName')), 'authorUrl': _url(author.get('uri')),
                 'authorPhoto': _url(author.get('photoUri'))}
                for review in place.get('reviews', [])[:5]
                if _text((author := review.get('authorAttribution') or {}).get('displayName'))
            ],
        })
        return item

    async def registration(self, request: RegistrationQuery):
        try:
            response = await self.client.get(_REGISTER, params={
                'search_type': 'reg_no', 'reg_no': request.registrationNumber, 'page': 1, 'per_page': 25,
            }, headers={'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest'}, timeout=7)
            response.raise_for_status()
            data = response.json()
            if not data.get('success') or not isinstance(data.get('data'), list):
                raise ValueError('Unexpected register response')
        except (httpx.HTTPError, ValueError, AttributeError) as error:
            raise ServiceError(502, 'The Indian Medical Register is temporarily unavailable.') from error
        normalize = lambda value: re.sub(r'[^\w]', '', _text(value).casefold())
        results = {}
        for row in data['data']:
            current = _text(row.get('name'))
            number = _text(row.get('registration_no'))
            council = _text(row.get('state_medical_council'))
            if (_name(current) == _name(request.doctorName) and normalize(number) == normalize(request.registrationNumber)
                    and (normalize(council) == normalize(request.council) or normalize(row.get('state_code')) == normalize(request.council))):
                key = (current, number, council, _text(row.get('qualification')), str(row.get('removed_status')))
                results[key] = row
        if len(results) != 1:
            return {'status': 'no_match', 'url': _REGISTER_PAGE}
        current, number, council, qualification, removed = next(iter(results))
        if removed.strip().casefold() not in {'0', 'none', 'false', 'no', ''}:
            return {'status': 'review_register', 'url': _REGISTER_PAGE}
        return {'status': 'matched', 'name': current, 'registrationNumber': number, 'council': council,
                'qualification': qualification, 'url': _REGISTER_PAGE}


async def _directory(request: Request):
    uid = await request.app.state.auth.require(request.headers.get('Authorization', ''))
    directory = request.app.state.doctors
    directory.throttle(uid)
    return directory


@router.post('/search')
async def search_doctors(body: NearbyQuery, request: Request):
    return await (await _directory(request)).search(body)


@router.post('/profile')
async def doctor_profile(body: ProfileQuery, request: Request):
    return await (await _directory(request)).profile(body)


@router.post('/registration')
async def check_doctor_registration(body: RegistrationQuery, request: Request):
    return await (await _directory(request)).registration(body)


@router.get('/about', response_class=HTMLResponse)
async def doctor_directory_terms():
    return '''<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
    <title>MediRoutine Find Doctors terms and privacy</title><main><h1>Find Doctors terms and privacy</h1>
    <p>If you choose to search by location, MediRoutine uses your approximate location to request nearby listings from Google Maps or search a local OpenStreetMap snapshot.
    If you enter a town or postal code, it searches that area. MediRoutine does not save your search location or send Vault data.
    The Indian Medical Register receives the public professional registration number for a registry check.</p>
    <p>Clinic contact details, ratings and reviews attributed to Google Maps are provided by Google Maps.
    Clinic fees and other reviews are attributed to their respective publishers. Contact the clinic to confirm current fees and availability.</p>
    <p>Fallback listings use <a href="https://www.openstreetmap.org/copyright">© OpenStreetMap contributors</a>
    under the <a href="https://opendatacommons.org/licenses/odbl/1-0/">Open Database License</a>,
    using the <a href="https://data.humdata.org/dataset/hotosm_ind_health_facilities">Humanitarian OpenStreetMap Team India health facilities snapshot</a> dated 9 October 2026.</p>
    <p>Use of Google Maps content is subject to the <a href="https://maps.google.com/help/terms_maps/">Google Maps Terms</a>,
    <a href="https://policies.google.com/terms">Google Terms of Service</a> and
    <a href="https://policies.google.com/privacy">Google Privacy Policy</a>.
    See <a href="https://support.google.com/contributionpolicy/answer/7400114">Google Maps review policies</a>.</p></main></html>'''
