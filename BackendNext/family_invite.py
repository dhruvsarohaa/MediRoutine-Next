from dataclasses import dataclass
import secrets
from time import monotonic

from fastapi import APIRouter, Request, Response
from pydantic import BaseModel, Field

from .errors import ServiceError
from .places import DirectoryRateLimit
from .vault import FamilyScope, require_family_membership


router = APIRouter(prefix='/family/invite', include_in_schema=False)
_INVITE_SECONDS = 5 * 60
_UNAVAILABLE = 'This invite is unavailable. Ask for a new one.'


class InviteCode(BaseModel):
    code: str = Field(pattern=r'^[0-9]{6}$')


class InviteApproval(InviteCode):
    check: str = Field(pattern=r'^[A-F0-9]{6}$')


@dataclass
class Invite:
    family: str
    owner: str
    expires: float
    requester: str | None = None
    check: str | None = None
    approved: bool = False


class FamilyInvites:
    def __init__(self, clock=monotonic):
        self._clock = clock
        self._invites: dict[str, Invite] = {}
        message = 'Too many invite requests. Please try again in a minute.'
        self.create_limit = DirectoryRateLimit(per_actor=4, message=message)
        self.join_limit = DirectoryRateLimit(per_actor=6, message=message)
        self.status_limit = DirectoryRateLimit(per_actor=24, message=message)

    def _prune(self):
        now = self._clock()
        self._invites = {
            code: invite for code, invite in self._invites.items()
            if invite.expires > now
        }

    def create(self, family, owner):
        self._prune()
        for code, invite in list(self._invites.items()):
            if invite.owner == owner:
                del self._invites[code]
        for _ in range(16):
            code = f'{secrets.randbelow(1_000_000):06}'
            if code not in self._invites:
                self._invites[code] = Invite(family, owner, self._clock() + _INVITE_SECONDS)
                return {'code': code}
        raise ServiceError(503, 'Could not create an invite. Try again in a moment.')

    def get(self, code):
        invite = self._invites.get(code)
        if invite is None or invite.expires <= self._clock():
            raise ServiceError(404, _UNAVAILABLE)
        return invite

    def request(self, code, actor):
        invite = self.get(code)
        if actor == invite.owner or invite.requester not in (None, actor):
            raise ServiceError(404, _UNAVAILABLE)
        if invite.requester is None:
            invite.requester = actor
            invite.check = secrets.token_hex(3).upper()
        return self.status(code, actor)

    def status(self, code, actor):
        invite = self.get(code)
        if actor not in (invite.owner, invite.requester):
            raise ServiceError(404, _UNAVAILABLE)
        if invite.approved:
            payload = {'state': 'approved'}
            if actor == invite.requester:
                payload['familyCode'] = invite.family
            return payload
        if invite.check is not None:
            return {'state': 'requested', 'check': invite.check}
        return {'state': 'waiting'}

    def approve(self, code, owner, check, original):
        invite = self.get(code)
        if invite is not original or invite.owner != owner or invite.check != check:
            raise ServiceError(404, _UNAVAILABLE)
        invite.approved = True


async def _identity(request, response):
    actor = await request.app.state.auth.require(request.headers.get('Authorization', ''))
    response.headers['Cache-Control'] = 'private, no-store'
    return actor, request.app.state.family_invites


@router.post('/create')
async def create_invite(body: FamilyScope, request: Request, response: Response):
    actor, invites = await _identity(request, response)
    invites.create_limit.throttle(actor)
    await require_family_membership(request, actor, body.family)
    return invites.create(body.family, actor)


@router.post('/request')
async def request_invite(body: InviteCode, request: Request, response: Response):
    actor, invites = await _identity(request, response)
    invites.join_limit.throttle(actor)
    return invites.request(body.code, actor)


@router.post('/status')
async def invite_status(body: InviteCode, request: Request, response: Response):
    actor, invites = await _identity(request, response)
    invites.status_limit.throttle(actor)
    return invites.status(body.code, actor)


@router.post('/approve')
async def approve_invite(body: InviteApproval, request: Request, response: Response):
    actor, invites = await _identity(request, response)
    invites.status_limit.throttle(actor)
    original = invites.get(body.code)
    if original.owner != actor or original.check != body.check:
        raise ServiceError(404, _UNAVAILABLE)
    await require_family_membership(request, actor, original.family)
    invites.approve(body.code, actor, body.check, original)
    return {'state': 'approved'}
