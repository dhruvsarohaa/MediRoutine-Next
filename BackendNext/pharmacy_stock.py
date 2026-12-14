import asyncio
from decimal import Decimal, InvalidOperation
import json
import logging
from pathlib import Path
import re
from typing import Annotated, Literal
from unicodedata import normalize

import httpx
from pydantic import BaseModel, ConfigDict, Field, StringConstraints

from .errors import ServiceError
from .places import DirectoryRateLimit


_BASE = {
    'staging': 'https://ews-staging-api-product.portal-evital.com/v1',
    'production': 'https://api.evitalrx.in/v1',
}
_PLACE_ID = r'^[A-Za-z0-9_-]{5,200}$'
_STRENGTH_SPACE = re.compile(r'(\d)\s+(?=(?:mcg|μg|mg|g|ml|iu)\b|%)')
_BRAND_STRENGTH = re.compile(r'(.+ )((\d+(?:\.\d+)?)mg)')
_SINGLE_COMPOSITION = re.compile(r'[^()+;,]+\((\d+(?:\.\d+)?mg)\)')
_MAX_VARIANTS = 6


class StockItem(BaseModel):
    model_config = ConfigDict(extra='forbid')

    label: Annotated[str, StringConstraints(strip_whitespace=True, min_length=2, max_length=120)]
    form: Literal['tablet', 'capsule', 'syrup', 'injection', 'drops', 'inhaler']


class StockRequest(BaseModel):
    model_config = ConfigDict(extra='forbid')

    placeId: Annotated[str, StringConstraints(pattern=_PLACE_ID)]
    items: list[StockItem] = Field(min_length=1, max_length=8)


class PharmacyStock(DirectoryRateLimit):
    def __init__(self, client: httpx.AsyncClient, path: str | None):
        super().__init__()
        self._client = client
        self.environment = 'production'
        self._keys: dict[str, str] = {}
        if path:
            try:
                config = json.loads(Path(path).read_text(encoding='utf-8-sig'))
                environment = config['environment']
                pharmacies = config['pharmacies']
                if environment not in _BASE or not isinstance(pharmacies, dict):
                    raise ValueError('Invalid stock configuration')
                if any(not re.fullmatch(_PLACE_ID, place_id) or place_id.startswith('osm_')
                       or not isinstance(key, str) or not key.strip()
                       for place_id, key in pharmacies.items()):
                    raise ValueError('Invalid stock configuration')
                keys = {place_id: key.strip() for place_id, key in pharmacies.items()}
                if len(keys) != len(set(keys.values())):
                    raise ValueError('A pharmacy credential must identify one location')
                self.environment, self._keys = environment, keys
            except (OSError, KeyError, TypeError, ValueError):
                logging.getLogger(__name__).warning('Pharmacy stock configuration is unavailable.')

    def supports(self, place_id: str) -> bool:
        return place_id in self._keys

    async def check(self, body: StockRequest):
        key = self._keys.get(body.placeId)
        if key is None:
            raise ServiceError(404, 'Stock checks are unavailable for this pharmacy.')
        try:
            async with asyncio.timeout(20):
                products = await asyncio.gather(*(self._matches(key, item) for item in body.items))
                identifiers = list(dict.fromkeys(row['medicine_id'] for rows in products for row in rows))
                inventory = await self._inventory(key, identifiers) if identifiers else {}
        except (httpx.HTTPError, ValueError, TimeoutError):
            raise ServiceError(502, 'Could not check this pharmacy’s stock and prices.') from None

        return {
            'source': 'eVitalRx', 'environment': self.environment,
            'items': [
                {'packs': [_pack(row, inventory.get(row['medicine_id'])) for row in rows]}
                for rows in products
            ],
        }

    async def _request(self, path, key, data, collection):
        response = await self._client.post(
            f'{_BASE[self.environment]}/patient/medicines/{path}',
            json={'apikey': key, **data}, timeout=8,
        )
        response.raise_for_status()
        payload = response.json()
        if not isinstance(payload, dict) or str(payload.get('status_code')) != '1':
            raise ValueError('Pharmacy rejected the request')
        data = payload.get('data')
        rows = data.get(collection) if isinstance(data, dict) else None
        if not isinstance(rows, list) or any(not isinstance(row, dict) for row in rows):
            raise ValueError('Unrecognized pharmacy response')
        return rows

    async def _matches(self, key, item):
        label = _without_form(item.label, item.form)
        strength = _BRAND_STRENGTH.fullmatch(label)
        brand_number = f'{strength[1]}{strength[3]}' if strength else None
        rows = await self._request('search', key, {
            'searchstring': brand_number or item.label, 'show_sale_rate': 'yes',
        }, 'result')
        matches = {}
        for row in rows:
            identifier = row.get('medicine_id')
            name = _canonical(row.get('medicine_name'))
            form = _canonical(row.get('dosage_type'))
            valid_form = form == item.form if form else name.endswith(' ' + item.form)
            title = _without_form(name, item.form)
            composition = _SINGLE_COMPOSITION.fullmatch(_STRENGTH_SPACE.sub(r'\1', _canonical(row.get('content'))))
            same_title = title == label and (not strength or not composition or composition[1] == strength[2])
            verified_brand_number = strength and title == brand_number and composition and composition[1] == strength[2]
            if (isinstance(identifier, str) and identifier and valid_form
                    and row.get('available_for_patient') == 'yes'
                    and row.get('discontinued') != 'yes'
                    and row.get('m_discontinued') != 'yes'
                    and (same_title or verified_brand_number)):
                matches[identifier] = row
        return list(matches.values())[:_MAX_VARIANTS]

    async def _inventory(self, key, identifiers):
        rows = await self._request('get_inventory_status', key, {
            'medicine_ids': json.dumps(identifiers),
        }, 'results')
        return {row['medicine_id']: row for row in rows if isinstance(row.get('medicine_id'), str)}


def _canonical(text):
    return ' '.join(normalize('NFC', text).casefold().split()) if isinstance(text, str) else ''


def _without_form(name, form):
    # Strength, formulation suffixes, and combination ingredients stay in the match.
    return _STRENGTH_SPACE.sub(r'\1', _canonical(name).removesuffix(' ' + form))


def _amount(value):
    if type(value) not in (str, int, float):
        return None
    try:
        amount = Decimal(str(value))
        if amount.is_finite() and Decimal('0.01') <= amount <= 10_000_000:
            return amount.quantize(Decimal('0.01'))
    except InvalidOperation:
        pass
    return None


def _pack(row, inventory):
    product = ' '.join(row['medicine_name'].split())[:120]
    description = _packing(row)
    # Parent stock cannot be used for a branch or multi-location account.
    units = inventory.get('strip_quantity') if inventory and inventory.get('availability') == [] else None
    in_stock = units >= 1 if type(units) in (int, float) and 0 <= units < float('inf') else None
    if in_stock is None:
        return {'product': product, 'description': description, 'inStock': None,
                'priceInr': None, 'mrpInr': None, 'discountPercent': None}
    mrp = _amount(row.get('mrp'))
    price = _amount(row.get('price'))
    if mrp is not None and price is not None and price > mrp:
        price = None
    discount = round(100 * (mrp - price) / mrp, 1) if mrp and price else None
    return {'product': product, 'description': description, 'inStock': in_stock,
            'priceInr': price, 'mrpInr': mrp, 'discountPercent': discount}


def _packing(row):
    description = row.get('packing_size')
    return ' '.join(description.split())[:100] if isinstance(description, str) else ''
