import asyncio
import json
from math import asin, cos, degrees, radians, sin
from pathlib import Path
import re

from fastapi import APIRouter, Request, Response
from pydantic import ValidationError

from .errors import ServiceError
from .pharmacy_stock import StockRequest
from .places import EARTH_RADIUS_KM, Coordinates, PlacesClient, distance_km


router = APIRouter(prefix='/pharmacies', include_in_schema=False)
_RADIUS_KM = 5
_CLOSED_MATCH_KM = 0.1
_KENDRA_OSM = Path(__file__).with_name('pharmacy_osm_india.json')
_FIELDS = ','.join('places.' + field for field in (
    'id', 'displayName', 'formattedAddress', 'location', 'businessStatus',
    'nationalPhoneNumber', 'rating', 'userRatingCount',
))
_KENDRA = re.compile(r'jan[\s-]*[ao]ushad(?:h)?[iy]|pmbj[kp]|जन[\s-]*औषधि', re.IGNORECASE)


class PharmacyDirectory:
    def __init__(self, client, key):
        self.places = PlacesClient(client, key, 'pharmacy directory')
        self._map_snapshot = json.loads(_KENDRA_OSM.read_text(encoding='utf-8'))

    async def nearby(self, origin: Coordinates, *, include_mapped_kendras=False):
        circle = {'center': origin.model_dump(), 'radius': _RADIUS_KM * 1000.0}
        kendra_query = {
            'textQuery': 'Jan Aushadhi Kendra', 'languageCode': 'en',
            'regionCode': 'IN', 'pageSize': 20, 'rankPreference': 'DISTANCE',
            'locationRestriction': {'rectangle': _radius_bounds(origin)},
        }
        closed_kendras = [] if include_mapped_kendras else None
        try:
            async with asyncio.timeout(25):
                result = await self._search(origin, circle, kendra_query, closed_kendras)
        except (ServiceError, TimeoutError):
            if closed_kendras is not None:
                fallback = self._mapped_kendras(origin, closed_kendras)
                if fallback is not None:
                    return fallback
            raise
        if closed_kendras is not None and result['kind'] != 'kendra':
            return self._mapped_kendras(origin, closed_kendras) or result
        return result

    async def _search(self, origin, circle, kendra_query, closed_kendras):
        fields = _FIELDS + ',nextPageToken'
        nearby = []
        kendras = []
        for _ in range(3):  # Text Search returns at most 60 results.
            result = await self.places.request(
                'POST', ':searchText', fields, timeout=5, json=kendra_query,
            )
            kendras = [row for row in self._within_radius(result, origin, closed_kendras)
                       if _KENDRA.search(row['name'])]
            token = result.get('nextPageToken')
            if kendras or not isinstance(token, str) or not token or token == kendra_query.get('pageToken'):
                break
            kendra_query = {**kendra_query, 'pageToken': token}
        if not kendras:
            pharmacies = await self.places.request('POST', ':searchNearby', _FIELDS, timeout=8, json={
                'includedTypes': ['pharmacy', 'drugstore'], 'maxResultCount': 20,
                'languageCode': 'en', 'regionCode': 'IN', 'rankPreference': 'POPULARITY',
                'locationRestriction': {'circle': circle},
            })
            nearby = self._within_radius(pharmacies, origin, closed_kendras)
            kendras = [row for row in nearby if _KENDRA.search(row['name'])]
        if kendras:
            kendras.sort(key=lambda row: row['distanceKm'])
            return {'kind': 'kendra', 'radiusKm': _RADIUS_KM, 'listings': kendras[:10]}
        # A perfect rating from one review should not outrank a well-reviewed store.
        nearby.sort(key=lambda row: (-_review_score(row), row['distanceKm']))
        return {'kind': 'pharmacy', 'radiusKm': _RADIUS_KM, 'listings': nearby[:10]}

    def _mapped_kendras(self, origin, closed_kendras):
        found = []
        for identifier, name, address, lat, lon in self._map_snapshot['kendras']:
            distance = distance_km(origin.latitude, origin.longitude, lat, lon)
            if distance > _RADIUS_KM:
                continue
            if any(distance_km(lat, lon, point.latitude, point.longitude) <= _CLOSED_MATCH_KM
                   for point in closed_kendras):
                continue
            found.append((distance, identifier, name, address))
        if not found:
            return None
        return {
            'kind': 'kendra', 'radiusKm': _RADIUS_KM,
            'source': 'openstreetmap', 'sourceDate': self._map_snapshot['snapshot'],
            'listings': [
                {'placeId': f'osm_{identifier}', 'name': name, 'address': address,
                 'distanceKm': round(distance, 2), 'rating': None, 'ratingCount': 0, 'phone': None}
                for distance, identifier, name, address in sorted(found)[:10]
            ],
        }

    @staticmethod
    def _within_radius(response, origin, closed_kendras):
        places = response.get('places', [])
        if not isinstance(places, list):
            raise ServiceError(502, 'The pharmacy directory returned an unreadable result.')
        found = {}
        for place in places:
            if not isinstance(place, dict):
                continue
            identifier = _text(place.get('id'))
            title = place.get('displayName')
            name = _text(title.get('text')) if isinstance(title, dict) else ''
            if not re.fullmatch(r'[A-Za-z0-9_-]{5,200}', identifier) or not name:
                continue
            try:
                location = Coordinates.model_validate(place.get('location'))
            except ValidationError:
                continue
            status = place.get('businessStatus')
            if status not in (None, 'OPERATIONAL'):
                if (closed_kendras is not None
                        and status in ('CLOSED_TEMPORARILY', 'CLOSED_PERMANENTLY')
                        and _KENDRA.search(name)):
                    closed_kendras.append(location)
                continue
            distance = distance_km(origin.latitude, origin.longitude, location.latitude, location.longitude)
            if distance > _RADIUS_KM:
                continue
            rating, count = place.get('rating'), place.get('userRatingCount')
            if type(rating) not in (int, float) or not 0 < rating <= 5 or type(count) is not int or count < 1:
                rating, count = None, 0
            phone = re.sub(r'[\s()-]', '', _text(place.get('nationalPhoneNumber')))
            found[identifier] = {
                'placeId': identifier, 'name': name, 'address': _text(place.get('formattedAddress')),
                'distanceKm': round(distance, 2), 'rating': rating, 'ratingCount': count,
                'phone': phone if re.fullmatch(r'\+?[0-9]{7,15}', phone) else None,
            }
        return list(found.values())


def _text(value):
    return value.strip() if isinstance(value, str) else ''


def _review_score(row):
    count = row['ratingCount']
    return (row['rating'] * count + 35) / (count + 10) if count else 0


def _radius_bounds(origin):
    angle = _RADIUS_KM / EARTH_RADIUS_KM
    latitude_delta = degrees(angle)
    south = max(-90, origin.latitude - latitude_delta)
    north = min(90, origin.latitude + latitude_delta)
    west, east = -180, 180
    if -90 < south and north < 90:
        longitude_delta = degrees(asin(sin(angle) / cos(radians(origin.latitude))))
        west = (origin.longitude - longitude_delta + 180) % 360 - 180
        east = (origin.longitude + longitude_delta + 180) % 360 - 180
    return {
        'low': {'latitude': south, 'longitude': west},
        'high': {'latitude': north, 'longitude': east},
    }


@router.post('/nearby')
async def nearby_pharmacies(
    body: Coordinates, request: Request, response: Response, include_mapped_kendras: bool = False,
):
    uid = await request.app.state.auth.require(request.headers.get('Authorization', ''))
    directory = request.app.state.pharmacies
    directory.places.throttle(uid)
    response.headers['Cache-Control'] = 'private, no-store'
    try:
        result = await directory.nearby(body, include_mapped_kendras=include_mapped_kendras)
        stock = request.app.state.pharmacy_stock
        for listing in result['listings']:
            if result.get('source') != 'openstreetmap' and stock.supports(listing['placeId']):
                listing['stockCheck'] = stock.environment
        return result
    except TimeoutError as error:
        raise ServiceError(502, 'Could not reach the live pharmacy directory.') from error


@router.post('/stock')
async def pharmacy_stock(body: StockRequest, request: Request, response: Response):
    uid = await request.app.state.auth.require(request.headers.get('Authorization', ''))
    stock = request.app.state.pharmacy_stock
    stock.throttle(uid)
    response.headers['Cache-Control'] = 'private, no-store'
    return await stock.check(body)
