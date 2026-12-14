import asyncio
from dataclasses import dataclass
from datetime import date, datetime, time, timedelta, timezone
from html import unescape
import json
import re
from urllib.parse import urlencode

import httpx
from fastapi import APIRouter, Request, Response
from pydantic import BaseModel, ConfigDict, Field, model_validator

from .errors import ServiceError
from .places import Coordinates, DirectoryRateLimit


router = APIRouter(prefix='/health-camps', include_in_schema=False)
_INDIA = timezone(timedelta(hours=5, minutes=30))
_FEED = 'https://search-api-prod.mybharats.in/events'
_PORTAL = 'https://mybharat.gov.in'
_DISTRICTS = _PORTAL + '/pages/getDistrictLgdcode'
_ORGANIZER_PORTAL = 'https://www.novarace.in'
_ORGANIZER_PATH = r'/events/lions-[a-z0-9-]{1,90}/'
_PAGE_SIZE = 24
_MAX_PAGES = 3
_MAX_NOTICES = 12
_PIN = r'[1-9][0-9]{5}'
_TEST_NAMES = {
    'Blood pressure check': r'blood pressure|bp',
    'Blood sugar test': r'blood (?:sugar|glucose)|diabet(?:es|ic)',
    'Eye screening': r'eye|vision|eye sight|eyesight|cataract',
    'Dental screening': r'dental|oral health',
    'Haemoglobin test': r'h[ae]+moglobin|hb',
    'ECG': r'ecg|ekg',
    'TB screening': r'tb|tuberculosis|sputum',
    'HIV test': r'hiv',
    'Cancer screening': r'cancer|mammogram|mammography|pap smear',
    'Hearing screening': r'hearing|audiometry',
    'Cholesterol test': r'cholesterol|lipid profile',
    'Ultrasound': r'ultrasound|sonography',
    'X-ray': r'(?:chest\s+)?x[ -]?ray',
}
_TEST = re.compile(r'\b(?:screen(?:ing|ings|ed)?|tests?|testing|checks?|check[ -]?ups?|measurements?|ecg|ekg|mammography|mammogram|audiometry|ultrasound|sonography|x[ -]?rays?)\b', re.I)
_NONFREE = re.compile(
    r'\b(?:not free|non[ -]free|paid|chargeable|fees? apply|discount(?:ed|s)?|'
    r'free consultation only|no (?:free|complimentary)|'
    r'(?:not|no longer) (?:available|offered|provided|included)|unavailable)\b',
    re.I,
)
_PRICE = re.compile(r'(?:₹|\b(?:rs|inr)\.?\s*)\s*\d|\b\d+(?:\.\d+)?\s*/-', re.I)
_CLOSED = re.compile(r'\b(?:event (?:closed|cancelled|canceled|postponed)|(?:registration|participation) closed|camp (?:cancelled|canceled|postponed))\b', re.I)
_CAMP = re.compile(r'\b(?:health|medical|screening|check[ -]?up|diagnostic|dental|eye|vision|cataract|tb|cancer)\b', re.I)
_NAMED_TEST = '|'.join(f'(?:{options})' for options in _TEST_NAMES.values())
_FREE_TEST_PREFIX = re.compile(
    rf'\b(?:free|complimentary)\s+(?:{_NAMED_TEST}|(?:diagnostic |medical )?(?:screenings?|tests?|checks?))\b',
    re.I,
)
_FREE_TEST_SUFFIX = re.compile(
    r'\b(?:screenings?|tests?|checks?|ecg|x[ -]?rays?)\s+'
    r'(?:(?:will be|are|is|provided|available|offered)\s+)*(?:free|at no cost|at no charge)\b',
    re.I,
)
_ONLINE_SIGNUP = re.compile(r'\b(?:register|registration)\b.*\b(?:online|my\s*bharat)\b', re.I)
_ATTENDEE = re.compile(r'\b(?:patients?|attendees?|camp participants?|screening|tests?)\b', re.I)
_VOLUNTEER = re.compile(r'\b(?:volunteers?|volunteering|staff)\b', re.I)


class CampSearch(BaseModel):
    model_config = ConfigDict(extra='forbid')
    pin_code: str | None = Field(default=None, pattern=f'^{_PIN}$')
    location: Coordinates | None = None

    @model_validator(mode='after')
    def check_search_area(self):
        if (self.pin_code is None) == (self.location is None):
            raise ValueError('Enter one PIN code or use your location.')
        return self


@dataclass(frozen=True, slots=True)
class _PostalArea:
    pin_code: str
    state: str = ''
    district_names: tuple[str, ...] = ()


def _plain(value, limit=3000):
    if not isinstance(value, str):
        return ''
    text = re.sub(r'<(?:br\b[^>]*|/p|/li)\s*/?>', '\n', value[:30000], flags=re.I)
    return re.sub(r'[ \t\r]+', ' ', unescape(re.sub(r'<[^>]+>', '', text))).strip()[:limit]


def _date(value):
    try:
        return date.fromisoformat(value) if isinstance(value, str) else None
    except ValueError:
        return None


def _pin(value):
    return str(value) if re.fullmatch(_PIN, str(value)) else None


def _free_tests(description):
    found = set()
    description = re.sub(r'\bRs\.(?=\s*\d)', 'Rs', description, flags=re.I)
    for sentence in re.split(r'\.(?!\d)|[!?;\n]|\b(?:but|however|while|whereas)\b', description, flags=re.I):
        # Keep ordinary lists together. A comma can separate explicit free and paid offers.
        clauses = sentence.split(',') if _PRICE.search(sentence) or _NONFREE.search(sentence) else [sentence]
        for clause in clauses:
            if not _TEST.search(clause) or _NONFREE.search(clause) or _PRICE.search(clause):
                continue
            if match := _FREE_TEST_PREFIX.search(clause):
                clause = clause[match.start():]
            elif not _FREE_TEST_SUFFIX.search(clause):
                continue
            # A different free service cannot establish that additional tests are free.
            if re.search(r'\b(?:consultations?|medicines?|counselling|treatment|transport|entry|registration)\b', clause, re.I):
                continue
            for label, pattern in _TEST_NAMES.items():
                if re.search(rf'\b(?:{pattern})\b', clause, re.I):
                    found.add(label)
    return [name for name in _TEST_NAMES if name in found]


def _notice_date(page, field):
    match = re.search(rf'<h[3-6]\b[^>]*>\s*{field}\s*</h[3-6]>\s*<p\b[^>]*>(.*?)</p>', page, re.I | re.S)
    if match is None:
        return None
    shown = _plain(match.group(1), 32)
    for format_string in ('%d-%b-%Y', '%d %b, %Y'):
        try:
            return datetime.strptime(shown, format_string).date().isoformat()
        except ValueError:
            continue
    return None


def _notice_url(row, title):
    identifier = str(row.get('id', ''))
    if not re.fullmatch(r'[1-9][0-9]{0,11}', identifier):
        return None
    kind = row.get('type')
    if kind == 'health_fitness':
        path = '/pages/health_and_fitness_detail'
    elif kind == 'vo':
        path = '/vo/pages/event_detail'
    else:
        return None
    slug = re.sub(r'\W+', '-', title, flags=re.UNICODE).strip('-')
    return f'{_PORTAL}{path}?' + urlencode({'event_name': slug, 'key': f'100{identifier}100'})


def _candidate(row, checked):
    pin_code = _pin(row.get('nyf_event_pincode'))
    if pin_code is None:
        return None
    today = checked.date()
    start = _date(row.get('event_from_date'))
    end = _date(row.get('event_to_date'))
    if start is None or start < today or (end is not None and end < start):
        return None
    if (end or start) == today:
        end_time = row.get('event_end_time')
        if isinstance(end_time, str) and re.fullmatch(r'\d{2}:\d{2}(?::\d{2})?', end_time):
            try:
                if time.fromisoformat(end_time) <= checked.time():
                    return None
            except ValueError:
                pass
    title = _plain(row.get('event_name'), 160)
    venue = _plain(row.get('event_address'), 300) or _plain(row.get('event_address_1'), 300)
    organizer = _plain(row.get('org_name'), 160) or _plain(row.get('partner_name'), 160)
    description = _plain(row.get('description'))
    source = _notice_url(row, title)
    if not (source and title and organizer and venue and _CAMP.search(title + ' ' + description)):
        return None
    if _CLOSED.search(title + ' ' + description):
        return None
    if not _free_tests(description):
        return None
    deadline = _date(row.get('last_rsvp_date'))
    registration = 'closed' if deadline and deadline < today else 'notice'
    return {
        'title': title,
        'venue': venue,
        'pinCode': pin_code,
        'organizer': organizer,
        'startsOn': start.isoformat(),
        'endsOn': end.isoformat() if end else None,
        'registration': registration,
        'registerBy': deadline.isoformat() if deadline and registration != 'closed' else None,
        'sourceUrl': source,
    }


def _audience(description):
    # Extract a short, explicit audience sentence instead of inferring eligibility.
    for line in re.split(r'[.!?\n]', description):
        text = line.strip()
        if len(text) <= 150 and re.match(r'(?:open (?:to|for)|eligibility|eligible participants|who can attend)\b', text, re.I):
            return text
    return None


def _attendee_online_signup(description):
    return any(
        _ONLINE_SIGNUP.search(line) and _ATTENDEE.search(line) and not _VOLUNTEER.search(line)
        for line in re.split(r'[.!?\n;]', description)
    )


def _camp_identity(camp):
    return (camp['startsOn'], ' '.join(camp['title'].casefold().split()),
            ' '.join(camp['venue'].casefold().split()))


def _organizer_camp(page, source, checked):
    about = re.search(
        r'<div\b[^>]*class="ed-about-text\b[^"]*"[^>]*>(.*?)</div>',
        page, re.I | re.S,
    )
    if not about:
        return None
    notice = _plain(about.group(1), 8000)
    organizer = re.search(r'(?im)\bOrgani[sz]ed by\s+(Lions (?:International|Club)\b[^\n]*)', notice)
    venue = re.search(r'(?im)\bVenue:\s*([^\n]+)', notice)
    shown_date = re.search(
        r'(?im)\bDate:\s*(?:[A-Za-z]+,\s*)?(\d{1,2})(?:st|nd|rd|th)?\s+([A-Za-z]+)\s+(\d{4})\b',
        notice,
    )
    if not (organizer and venue and shown_date) or _CLOSED.search(notice):
        return None
    lines = notice.splitlines()
    screening = next(
        ((index, tests) for index, line in enumerate(lines)
         if re.search(r'\bcamp\b', line, re.I) and (tests := _free_tests(line))),
        None,
    )
    if screening is None:
        return None
    index, tests = screening
    details = '\n'.join(lines[index:index + 4])
    if _NONFREE.search(details):
        return None

    for block in re.findall(r'<script\b[^>]*type="application/ld\+json"[^>]*>(.*?)</script>', page, re.I | re.S):
        try:
            data = json.loads(block)
            events = data.get('@graph', [data]) if isinstance(data, dict) else []
            event = next(
                row for row in events
                if isinstance(row, dict) and row.get('@type') == 'SportsEvent'
                and row.get('eventStatus') == 'https://schema.org/EventScheduled'
            )
            start = datetime.fromisoformat(event['startDate']).date()
            published_day = datetime.strptime(' '.join(shown_date.groups()), '%d %B %Y').date()
            title = _plain(event.get('name'), 160)
        except (KeyError, StopIteration, TypeError, ValueError):
            continue
        if start == published_day and start >= checked.date() and title:
            return {
                'title': title,
                'venue': venue.group(1).strip()[:300],
                'organizer': organizer.group(1).strip()[:160],
                'startsOn': start.isoformat(),
                'endsOn': None,
                'freeTests': tests,
                'registration': 'notice',
                'registerBy': None,
                'audience': _audience(details),
                'sourceUrl': source,
            }
    return None


class CampDirectory(DirectoryRateLimit):
    def __init__(self, client: httpx.AsyncClient, maps_key: str | None):
        super().__init__()
        self._client = client
        self._maps_key = maps_key

    async def _geocode(self, path, params=None, *, precise=False):
        if not self._maps_key:
            raise ServiceError(503, 'Location lookup is unavailable. Search by PIN code.')
        try:
            fields = 'results.addressComponents'
            if precise:
                fields += ',results.granularity'
            response = await self._client.get(
                f'https://geocode.googleapis.com/v4/geocode/{path}',
                params=params,
                headers={'X-Goog-Api-Key': self._maps_key, 'X-Goog-FieldMask': fields},
                timeout=6,
            )
            response.raise_for_status()
            data = response.json()
            for result in data.get('results', []):
                if precise and result.get('granularity') != 'ROOFTOP':
                    continue
                components = result.get('addressComponents', [])
                if not any('country' in part['types'] and part['shortText'] == 'IN' for part in components):
                    continue
                names = {
                    code: part.get('longText', '')
                    for part in components
                    for code in part['types']
                }
                if postal_code := _pin(names.get('postal_code')):
                    districts = tuple(name for name in (
                        names.get('administrative_area_level_3'),
                        names.get('administrative_area_level_2'),
                    ) if name)
                    return _PostalArea(postal_code, names.get('administrative_area_level_1', ''), districts)
        except (httpx.HTTPError, AttributeError, KeyError, TypeError, ValueError):
            raise ServiceError(502, 'Location lookup is unavailable. Search by PIN code.') from None
        raise ServiceError(422, 'No Indian PIN code found for this location.')

    async def _area_options(self, state_id):
        reply = await self._client.post(
            _DISTRICTS,
            data={'state_id': str(state_id)},
            headers={'X-Requested-With': 'XMLHttpRequest', 'Referer': _PORTAL + '/pages/health_and_fitness'},
            timeout=4,
        )
        reply.raise_for_status()
        return {
            _plain(name).casefold(): (int(code), _plain(name).title())
            for code, name in re.findall(r'''<option[^>]+\bvalue=["']([1-9]\d{0,5})["'][^>]*>([^<]+)</option>''', reply.text, re.I)
        }

    async def _district(self, area):
        if not area.state or not area.district_names:
            return None
        states = await self._area_options(0)
        state = states.get(area.state.casefold())
        if state is None:
            return None
        districts = await self._area_options(state[0])
        for name in area.district_names:
            district = districts.get(name.casefold())
            if district is not None:
                return state[0], *district
        return None

    async def _event_page(self, area_filters, today, page):
        query = {
            'query': {'bool': {
                'must': [
                    {'terms': {'country_id': ['99']}},
                    {'terms': {'type': ['health_fitness', 'vo']}},
                    *({'term': {key: value}} for key, value in area_filters.items()),
                    {'range': {'event_from_date': {'gte': today.isoformat()}}},
                ],
                'should': [],
                'must_not': [{'terms': {'_id': []}}],
            }},
            'sort': [{'event_from_date': {'order': 'asc'}}],
            'page': page,
            'limit': _PAGE_SIZE,
        }
        try:
            response = await self._client.post(_FEED, json=query, timeout=4)
            response.raise_for_status()
            payload = response.json()
            records = payload['records']
            if not isinstance(records, list):
                raise ValueError('Invalid camp records')
            rows = [
                row for item in records[:_PAGE_SIZE]
                if isinstance(item, dict) and isinstance(row := item.get('_source'), dict)
                and all(str(row.get(key)) == str(value) for key, value in area_filters.items())
            ]
            total = payload.get('total')
            return rows, total if type(total) is int and total >= 0 else len(records)
        except (httpx.HTTPError, AttributeError, KeyError, TypeError, ValueError) as error:
            raise ServiceError(502, 'Could not reach the MY Bharat event listing.') from error

    async def _verify_notice(self, camp):
        try:
            response = await self._client.get(camp['sourceUrl'], timeout=5)
            response.raise_for_status()
        except httpx.HTTPStatusError as error:
            if error.response.status_code in {404, 410}:
                return None
            raise ServiceError(502, 'Could not check the original MY Bharat camp notice.') from error
        except httpx.HTTPError as error:
            raise ServiceError(502, 'Could not check the original MY Bharat camp notice.') from error
        page = response.text
        titles = re.findall(r'<h[1-3]\b[^>]*>(.*?)</h[1-3]>', page, re.I | re.S)
        if camp['title'].casefold() not in {_plain(title, 160).casefold() for title in titles}:
            return None
        body = re.sub(r'<(?:script|style)\b[^>]*>.*?</(?:script|style)>', '', page, flags=re.I | re.S)
        if re.search(r'>\s*(?:Event Closed|Event Cancelled|Event Canceled|Registration Closed|Participation Closed)\s*<', body, re.I):
            return None
        if _notice_date(body, 'Start Date') != camp['startsOn']:
            return None
        ends_on = _notice_date(body, 'End Date')
        if camp['endsOn'] and ends_on != camp['endsOn']:
            return None

        about = re.search(r'<h([3-6])\b[^>]*>\s*About\s*</h\1>(.*?)</div>', body, re.I | re.S)
        description = _plain(about.group(2)) if about else ''
        tests = _free_tests(description)
        if not tests or _CLOSED.search(description):
            return None

        registration = 'notice'
        if re.search(r'\b(?:no (?:prior )?registration|walk[ -]?ins? (?:welcome|allowed))\b', description, re.I):
            registration = 'walk_in'
        elif re.search(r'\b(?:register|registration) (?:at the venue|on[ -]?site|at the camp)\b', description, re.I):
            registration = 'on_site'
        elif _attendee_online_signup(description):
            if camp['registration'] == 'closed':
                registration = 'closed'
            elif re.search(
                r'''<div\b[^>]*class=["']apply-container["'][^>]*>\s*<button\b(?![^>]*\bdisabled\b)[^>]*>\s*(?:<img\b[^>]*>\s*)?Apply\s*</button>''',
                body, re.I,
            ):
                registration = 'online'
        return {
            **camp, 'endsOn': ends_on, 'freeTests': tests,
            'registration': registration, 'audience': _audience(description),
            'registerBy': camp['registerBy'] if registration == 'online' else None,
        }

    async def _verified_camps(self, filters, checked):
        rows, total = await self._event_page(filters, checked.date(), 1)
        page_count = min(_MAX_PAGES, (total + _PAGE_SIZE - 1) // _PAGE_SIZE)
        errors = []
        if page_count > 1:
            pages = await asyncio.gather(*(
                self._event_page(filters, checked.date(), page) for page in range(2, page_count + 1)
            ), return_exceptions=True)
            for page in pages:
                if isinstance(page, ServiceError):
                    errors.append(page)
                elif isinstance(page, BaseException):
                    raise page
                else:
                    rows.extend(page[0])
        candidates = {}
        for row in rows:
            if camp := _candidate(row, checked):
                candidates.setdefault(camp['sourceUrl'], camp)
        ordered = sorted(candidates.values(), key=lambda camp: (camp['startsOn'], camp['title']))
        notices = await asyncio.gather(*(
            self._verify_notice(camp) for camp in ordered[:_MAX_NOTICES]
        ), return_exceptions=True)
        verified = []
        for notice in notices:
            if isinstance(notice, ServiceError):
                errors.append(notice)
            elif isinstance(notice, BaseException):
                raise notice
            elif notice is not None:
                verified.append(notice)
        if errors and not verified:
            raise errors[0]
        return verified

    async def _district_camps(self, area, checked):
        if not area.district_names:
            resolved = await self._geocode('address', {
                'address.postalCode': area.pin_code,
                'address.regionCode': 'IN',
            })
            if resolved.pin_code != area.pin_code:
                return None, []
            area = resolved
        district = await self._district(area)
        if district is None:
            return None, []
        state_id, district_id, district_name = district
        camps = await self._verified_camps({'state_id': state_id, 'city_id': district_id}, checked)
        return district_name, camps

    async def _check_organizer_notice(self, source, checked, pin_code):
        try:
            response = await self._client.get(source, timeout=4, follow_redirects=False)
            response.raise_for_status()
            camp = _organizer_camp(response.text, source, checked)
            if camp is not None:
                area = await self._geocode('address', {
                    'address.addressLines': camp['venue'],
                    'address.regionCode': 'IN',
                }, precise=True)
                if area.pin_code == pin_code:
                    return {**camp, 'pinCode': area.pin_code}
        except (httpx.HTTPError, ServiceError):
            pass
        return None

    async def _organizer_camps(self, pin_code, checked):
        try:
            async with asyncio.timeout(10):
                index = await self._client.get(
                    _ORGANIZER_PORTAL + '/sitemap.xml', timeout=4, follow_redirects=False,
                )
                index.raise_for_status()
                paths = re.findall(
                    rf'<loc>{re.escape(_ORGANIZER_PORTAL)}({_ORGANIZER_PATH})</loc>', index.text,
                )
                results = await asyncio.gather(*(
                    self._check_organizer_notice(_ORGANIZER_PORTAL + path, checked, pin_code)
                    for path in list(dict.fromkeys(paths))[:4]
                ))
                return sorted(
                    (camp for camp in results if camp is not None),
                    key=lambda camp: (camp['startsOn'], camp['title']),
                )
        except (httpx.HTTPError, TimeoutError):
            return []

    async def _district_fallback(self, area, checked):
        try:
            async with asyncio.timeout(11):
                return await self._district_camps(area, checked)
        except (ServiceError, httpx.HTTPError, TimeoutError):
            # The successful PIN lookup remains usable when expansion is unavailable.
            return None, []

    async def search(self, body: CampSearch, *, now=None):
        checked = (now or datetime.now(_INDIA)).astimezone(_INDIA)
        if body.location is not None:
            location = body.location
            coordinate = f'{location.latitude:.3f},{location.longitude:.3f}'
            area = await self._geocode(f'location/{coordinate}', {'types': 'postal_code'})
        else:
            area = _PostalArea(body.pin_code)
        async with asyncio.TaskGroup() as tasks:
            organizer = tasks.create_task(self._organizer_camps(area.pin_code, checked)) if self._maps_key else None
            failure = None
            try:
                primary = await self._verified_camps({'nyf_event_pincode': int(area.pin_code)}, checked)
            except ServiceError as error:
                primary, failure = [], error
            district_result = None
            if not primary and failure is None and self._maps_key and not (organizer.done() and organizer.result()):
                district_result = tasks.create_task(self._district_fallback(area, checked))
        local_camps = organizer.result() if organizer is not None else []
        if failure and not local_camps:
            raise failure

        primary_ids = {_camp_identity(camp) for camp in primary}
        camps = sorted(
            primary + [camp for camp in local_camps if _camp_identity(camp) not in primary_ids],
            key=lambda camp: (camp['startsOn'], camp['title']),
        )
        district = None
        used_maps = body.location is not None or bool(local_camps)
        if not camps and district_result is not None:
            district, camps = district_result.result()
            used_maps = used_maps or district is not None
        return {
            'pinCode': area.pin_code,
            'district': district,
            'checkedAt': checked.isoformat(),
            'usedMaps': used_maps,
            'camps': camps,
        }


@router.post('/nearby')
async def nearby_camps(body: CampSearch, request: Request, response: Response):
    uid = await request.app.state.auth.require(request.headers.get('Authorization', ''))
    directory = request.app.state.camps
    directory.throttle(uid)
    response.headers['Cache-Control'] = 'private, no-store'
    return await directory.search(body)
