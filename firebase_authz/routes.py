import logging
import os
import sys
from fastapi import APIRouter, Header, HTTPException
from pydantic import BaseModel, ConfigDict
from .service import AuthzError, AuthenticationRequired, BootstrapDenied, bootstrap_owner, mutate_role, upsert_role, set_resource_grant, protected_context, verify_id_token, require_email_verified, authorization as authorize_workspace, authorize_dataset, authorize_excel_mutation, register_dataset, set_dataset_grant, create_working_copy, authorize_working_copy, management_snapshot, cleanup_account, create_invitation, accept_invitation, set_membership_status, set_approved_employee, set_delegation, _user, workspace_memberships, authentication_context, authenticated_identity
from . import registration_diagnostics
from .profile_domain import get_my_profile, upsert_my_profile
from .supabase_admin import SupabaseAdminConfigurationError, SupabaseAdminOperationError
from .supabase_auth import SupabaseAuthUnavailable

from .captcha import router as captcha_router
from .email_unsubscribe import router as email_unsubscribe_router

router=APIRouter(prefix="/v1/authz",tags=["authorization"])
router.include_router(captcha_router)
router.include_router(email_unsubscribe_router)
logger = logging.getLogger(__name__)

class BootstrapRequest(BaseModel):
    organization_name: str

class FounderOrganizationRegistration(BaseModel):
    model_config = ConfigDict(extra="forbid")
    # Authentication is checked before request-field validation so an
    # unauthenticated caller cannot learn registration schema details.
    organization_name: str | None = None
    branch_name: str | None = None
    branch_identifier: str | None = None
    full_name: str | None = None
    phone: str | None = None
    phone_country_calling_code: str | None = None
    phone_national_number: str | None = None
    address_line1: str | None = None
    address_line2: str | None = None
    state_code: str | None = None
    state: str | None = None
    postal_code: str | None = None
    country_code: str | None = None
    country: str | None = None
    id_proof_type: str | None = None
    id_proof_number: str | None = None

class AuthorizationCheck(BaseModel):
    workspace_id: str
    action: str
    resource_id: str | None = None

class RoleMutation(BaseModel):
    target_uid:str
    role_id:str
    enabled:bool
    workspace_id:str

class ProfileUpsertRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    full_name: str
    phone: str
    phone_country_calling_code: str
    phone_national_number: str
    address_line1: str
    address_line2: str | None = ""
    country_code: str
    country: str
    state_code: str
    state: str
    postal_code: str
    id_proof_type: str
    id_proof_number: str

def _token(value):
    # The /v1/authz router must never choose Firebase verification as a
    # fallback when either production provider setting is missing or invalid.
    authn_provider = os.environ.get("AUTHN_PROVIDER_MODE", "").strip().lower()
    persistence_provider = os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "").strip().lower()
    if authn_provider != "supabase" or persistence_provider != "supabase":
        raise AuthenticationRequired(
            "Supabase authentication and authorization are required; "
            "AUTHN_PROVIDER_MODE and AUTHZ_PERSISTENCE_PROVIDER must both be 'supabase'."
        )
    if not value or not value.startswith("Bearer "):
        raise AuthenticationRequired("Authentication required.")
    token = value[7:].strip()
    if not token:
        raise AuthenticationRequired("Authentication required.")
    return token


@router.get("/profile/me")
def my_profile(
    authorization: str = Header(default=None),
    workspace_id: str | None = Header(default=None, alias="X-InsightFlow-Workspace-ID"),
):
    try:
        if not workspace_id:
            raise ValueError("Workspace authorization context required.")
        claims = require_email_verified(verify_id_token(_token(authorization)))
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() != "supabase":
            raise AuthzError(
                "Profile onboarding is available only for the configured Supabase authentication provider."
            )
        return get_my_profile(claims, workspace_id.strip())
    except SupabaseAuthUnavailable as exc:
        raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc:
        raise HTTPException(403, str(exc))
    except ValueError as exc:
        raise HTTPException(400, str(exc))


@router.put("/profile/me")
def my_profile_update(
    req: ProfileUpsertRequest,
    authorization: str = Header(default=None),
    workspace_id: str | None = Header(default=None, alias="X-InsightFlow-Workspace-ID"),
):
    try:
        if not workspace_id:
            raise ValueError("Workspace authorization context required.")
        claims = require_email_verified(verify_id_token(_token(authorization)))
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() != "supabase":
            raise AuthzError(
                "Profile onboarding is available only for the configured Supabase authentication provider."
            )
        return upsert_my_profile(
            claims,
            workspace_id.strip(),
            full_name=req.full_name,
            phone=req.phone,
            phone_country_calling_code=req.phone_country_calling_code,
            phone_national_number=req.phone_national_number,
            address_line1=req.address_line1,
            address_line2=req.address_line2 or "",
            country_code=req.country_code,
            country=req.country,
            state_code=req.state_code,
            state=req.state,
            postal_code=req.postal_code,
            id_proof_type=req.id_proof_type,
            id_proof_number=req.id_proof_number,
        )
    except SupabaseAuthUnavailable as exc:
        raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc:
        raise HTTPException(403, str(exc))
    except ValueError as exc:
        raise HTTPException(400, str(exc))


@router.get("/provider-diagnostics")
def provider_diagnostics(authorization: str = Header(default=None)):
    """Return minimal authenticated runtime information for provider diagnosis."""
    try:
        verify_id_token(_token(authorization))
    except SupabaseAuthUnavailable as exc:
        raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    provider = os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower()
    return {
        "provider": provider,
        "environment_variable_present": "AUTHZ_PERSISTENCE_PROVIDER" in os.environ,
        "backend_commit": os.environ.get("BUILD_GIT_SHA", "working-tree")[:40],
        "python_version": sys.version.split()[0],
        "module": __name__,
    }

@router.get("/me")
def me(
    authorization: str = Header(default=None),
    workspace_id: str | None = Header(default=None, alias="X-InsightFlow-Workspace-ID"),
):
    try:
        claims = verify_id_token(_token(authorization))
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import authorization_context
            return {"uid": claims.get("uid"), "email": claims.get("email"), **authorization_context(claims, workspace_id.strip() if workspace_id else None)}
        uid = str(claims["uid"])
        context = authentication_context(
            uid,
            workspace_id.strip() if workspace_id else None,
            bool(claims.get("email_verified")),
            str(claims.get("email") or ""),
            authenticated_identity(claims)["provider"],
            authenticated_identity(claims)["provider_subject"],
        )
        identity = authenticated_identity(claims)
        return {
            "uid": uid,
            "email": claims.get("email"),
            "identity": identity,
            **context,
        }
    except SupabaseAuthUnavailable as exc:
        raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc:
        raise HTTPException(403, str(exc))

@router.get("/management")
def management(
    authorization: str = Header(default=None),
    workspace_id: str | None = Header(default=None, alias="X-InsightFlow-Workspace-ID"),
):
    try:
        if not workspace_id:
            raise ValueError("Workspace authorization context required.")
        claims = require_email_verified(verify_id_token(_token(authorization)))
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import management_snapshot as provider_management_snapshot
            return provider_management_snapshot(claims, workspace_id.strip())
        return management_snapshot(str(claims["uid"]), workspace_id.strip(), claims)
    except SupabaseAuthUnavailable as exc: raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc: raise HTTPException(403, str(exc))
    except ValueError as exc: raise HTTPException(400, str(exc))

@router.get("/invitations/pending")
def pending_invitations(authorization: str = Header(default=None)):
    try:
        claims = require_email_verified(verify_id_token(_token(authorization)))
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import pending_invitations
            return {"invitations": pending_invitations(claims)}
        from .service import pending_invitations_for_email
        return {"invitations": pending_invitations_for_email(str(claims.get("email") or ""))}
    except SupabaseAuthUnavailable as exc:
        raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc:
        raise HTTPException(403, str(exc))

@router.get("/membership")
def membership(
    authorization: str = Header(default=None),
    workspace_id: str | None = Header(default=None, alias="X-InsightFlow-Workspace-ID"),
):
    try:
        if not workspace_id:
            raise ValueError("Workspace authorization context required.")
        claims = require_email_verified(verify_id_token(_token(authorization)))
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import authorization_context
            context = authorization_context(claims, workspace_id.strip())
            if context["membership_status"] == "none":
                raise AuthzError("User is not a member of this organization.")
            return {"organization_id": context.get("organization_id"), "workspace_id": context.get("workspace_id"),
                    "employee_id": context.get("employee_id"), "membership_status": context["membership_status"],
                    "role_ids": context.get("role_ids", [])}
        context = authentication_context(
            str(claims["uid"]),
            workspace_id.strip(),
            True,
        )
        if context["membership_status"] == "none":
            raise AuthzError("User is not a member of this organization.")
        return {
            "organization_id": context.get("organization_id"),
            "workspace_id": context.get("workspace_id"),
            "employee_id": context.get("employee_id"),
            "membership_status": context["membership_status"],
            "role_ids": next(
                (
                    item["role_ids"]
                    for item in context["workspaces"]
                    if item["workspace_id"] == workspace_id.strip()
                ),
                [],
            ),
        }
    except SupabaseAuthUnavailable as exc:
        raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc:
        raise HTTPException(403, str(exc))
    except ValueError as exc:
        raise HTTPException(400, str(exc))

@router.post("/bootstrap-owner")
@router.post("/register-company")
def bootstrap(req: BootstrapRequest, authorization: str = Header(default=None)):
    try:
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import register_organization
            return register_organization(require_email_verified(verify_id_token(_token(authorization))), req.organization_name)
        return bootstrap_owner(_token(authorization), req.organization_name)
    except SupabaseAuthUnavailable as exc:
        raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc:
        raise HTTPException(403, str(exc))
    except BootstrapDenied as exc:
        raise HTTPException(403, str(exc))
    except ValueError as exc:
        raise HTTPException(400, str(exc))


@router.post("/organizations/register")
def founder_organization_register(
    req: FounderOrganizationRegistration,
    authorization: str = Header(default=None),
):
    """Public founder registration contract.

    Firebase identity is supplied only in the Authorization bearer token.
    Organization/workspace IDs, principal identity, Owner role and RBAC are
    generated and assigned by the trusted bootstrap service.
    """
    try:
        registration_diagnostics.begin()
        registration_diagnostics.stage("REGISTRATION_START")
        provider = os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower()
        logger.info("organization_register provider=%s", provider)
        registration_diagnostics.stage("AUTH_TOKEN_VERIFICATION_START")
        if provider == "supabase":
            from .supabase_provider import (
                OrganizationRegistrationConflict,
                register_organization,
            )
            # All HTTP authentication must pass through the shared fail-closed
            # provider policy; direct verifier calls would bypass
            # AUTHN_PROVIDER_MODE when it is missing or invalid.
            claims = require_email_verified(verify_id_token(_token(authorization)))
            registration_diagnostics.stage("JWKS_OR_TOKEN_VERIFICATION_COMPLETE")
            required = {
                "organization name": req.organization_name,
                "branch name": req.branch_name,
                "branch identifier": req.branch_identifier,
                "full name": req.full_name,
                "phone": req.phone,
                "phone country calling code": req.phone_country_calling_code,
                "phone national number": req.phone_national_number,
                "address line 1": req.address_line1,
                "state": req.state,
                "state code": req.state_code,
                "postal code": req.postal_code,
                "country": req.country,
                "country code": req.country_code,
                "ID proof type": req.id_proof_type,
                "ID proof number": req.id_proof_number,
            }
            missing = [name for name, value in required.items() if not str(value or "").strip()]
            if missing:
                raise ValueError(
                    "The following registration fields are required: "
                    + ", ".join(missing)
                    + "."
                )
            # Phone is profile data, not an authentication factor. The provider validates
            # and normalizes it; email verification remains authoritative.
            result = register_organization(
                claims,
                req.organization_name,
                req.branch_name,
                req.branch_identifier,
                full_name=req.full_name,
                phone=req.phone,
                phone_country_calling_code=req.phone_country_calling_code,
                phone_national_number=req.phone_national_number,
                address_line1=req.address_line1,
                address_line2=req.address_line2 or "",
                city="",
                state=req.state,
                state_code=req.state_code,
                postal_code=req.postal_code,
                country=req.country,
                country_code=req.country_code,
                id_proof_type=req.id_proof_type,
                id_proof_number=req.id_proof_number,
            )
            registration_diagnostics.stage("REGISTRATION_COMPLETE")
            return result
        claims = _token(authorization)
        if not req.organization_name or not req.branch_name or not req.branch_identifier:
            raise ValueError(
                "Organization name, branch name, and branch identifier are required."
            )
        result = bootstrap_owner(claims, req.organization_name, allow_any_authenticated=False)
        registration_diagnostics.stage("REGISTRATION_COMPLETE")
        return result
    except SupabaseAuthUnavailable as exc:
        raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except (BootstrapDenied, AuthzError) as exc:
        raise HTTPException(403, str(exc))
    except ValueError as exc:
        raise HTTPException(400, str(exc))
    finally:
        registration_diagnostics.end()

@router.post("/check")
def authorization_check(req: AuthorizationCheck, authorization: str = Header(default=None)):
    try:
        token = _token(authorization)
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import authorize
            try:
                return authorize(verify_id_token(token), req.workspace_id, req.action, req.resource_id)
            except PermissionError as exc:
                raise AuthzError(str(exc)) from exc
        claims = require_email_verified(verify_id_token(token))
        uid = str(claims["uid"])
        if req.action in {"excel.mutate.original", "excel.mutate.working_copy"}:
            if not req.resource_id:
                raise AuthzError("A resource ID is required for Excel mutation authorization.")
            return authorize_excel_mutation(
                uid, req.workspace_id, req.action, req.resource_id
            )
        return authorize_workspace(uid, req.workspace_id, req.action, req.resource_id)
    except SupabaseAuthUnavailable as exc:
        raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc:
        raise HTTPException(403, str(exc))
    except ValueError as exc:
        raise HTTPException(400, str(exc))

@router.post("/roles/mutate")
def role_mutation(req:RoleMutation,authorization: str=Header(default=None)):
    try:
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import mutate_role as provider_mutate_role
            return {"success": provider_mutate_role(verify_id_token(_token(authorization)), req.workspace_id, req.target_uid, req.role_id, req.enabled)}
        return {"success":mutate_role(req.target_uid,req.role_id,req.enabled,_token(authorization),req.workspace_id)}
    except SupabaseAuthUnavailable as exc: raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc: raise HTTPException(403,str(exc))


class RoleUpsert(BaseModel):
    workspace_id: str
    role_id: str
    name: str
    permissions: list[str]

class InvitationRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    workspace_id: str
    email: str
    role_id: str
    expires_at: int | None = None
    location_id: str

class InvitationAcceptRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    invitation_id: str
    workspace_id: str | None = None

class InvitationPasswordSetupRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    invitation_id: str

class MembershipStatusRequest(BaseModel):
    workspace_id: str
    target_uid: str
    status: str

@router.post("/invitations")
def invitation_create(req: InvitationRequest, authorization: str = Header(default=None)):
    try:
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import create_invitation as provider_create_invitation
            claims = require_email_verified(verify_id_token(_token(authorization)))
            return provider_create_invitation(
                claims,
                req.workspace_id,
                req.email,
                req.role_id,
                req.expires_at,
                req.location_id,
            )
        return create_invitation(
            req.workspace_id, req.email, req.role_id,
            _token(authorization), req.expires_at
        )
    except SupabaseAuthUnavailable as exc: raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except (SupabaseAdminConfigurationError, SupabaseAdminOperationError) as exc:
        logger.error("invitation_admin_failure_safe_response error=%s", str(exc))
        raise HTTPException(503, "Employee invitation service is temporarily unavailable. Please try again.")
    except AuthzError as exc: raise HTTPException(403, str(exc))
    except ValueError as exc: raise HTTPException(400, str(exc))

class InvitationActionRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    workspace_id: str
    invitation_id: str


def _invitation_action(req, authorization, *, revoke):
    if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() != "supabase":
        raise HTTPException(403, "Invitation unavailable.")
    from .supabase_provider import InvitationCooldown, manage_invitation
    try:
        claims = require_email_verified(verify_id_token(_token(authorization)))
        return manage_invitation(claims, req.workspace_id, req.invitation_id, revoke=revoke)
    except AuthenticationRequired as exc:
        raise HTTPException(401, "Authentication required.") from exc
    except AuthzError as exc:
        raise HTTPException(403, "Invitation unavailable.") from exc
    except InvitationCooldown as exc:
        raise HTTPException(429, "Please wait before resending.") from exc
    except Exception as exc:
        logger.warning("invitation_action_failed exception_class=%s", type(exc).__name__)
        raise HTTPException(503, "Invitation service unavailable.") from exc


@router.post("/invitations/resend")
def invitation_resend(req: InvitationActionRequest, authorization: str = Header(default=None)):
    return _invitation_action(req, authorization, revoke=False)


@router.post("/invitations/revoke")
def invitation_revoke(req: InvitationActionRequest, authorization: str = Header(default=None)):
    return _invitation_action(req, authorization, revoke=True)


@router.post("/invitations/accept")
def invitation_accept(req: InvitationAcceptRequest, authorization: str = Header(default=None)):
    logger.info(
        "invitation_acceptance_started workspace_supplied=%s",
        bool(req.workspace_id),
    )
    try:
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import accept_invitation as provider_accept_invitation
            result = provider_accept_invitation(
                verify_id_token(_token(authorization)),
                req.workspace_id,
                req.invitation_id,
            )
        else:
            result = accept_invitation(req.workspace_id, req.invitation_id, _token(authorization))
        logger.info("invitation_acceptance_response status_code=200")
        return result
    except SupabaseAuthUnavailable as exc:
        raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc:
        logger.warning("invitation_acceptance_response status_code=401 error_class=%s", exc.__class__.__name__)
        raise HTTPException(401, str(exc))
    except AuthzError as exc:
        logger.warning("invitation_acceptance_response status_code=403 error_class=%s", exc.__class__.__name__)
        raise HTTPException(403, str(exc))
    except Exception as exc:
        logger.exception(
            "invitation_acceptance_response status_code=500 error_class=%s",
            exc.__class__.__name__,
        )
        raise HTTPException(500, "Invitation could not be activated. Please try again.")

@router.post("/invitations/password-setup-complete")
def invitation_password_setup_complete(
    req: InvitationPasswordSetupRequest,
    authorization: str = Header(default=None),
):
    try:
        claims = require_email_verified(verify_id_token(_token(authorization)))
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import mark_invitation_password_setup as provider_mark_password_setup
            return provider_mark_password_setup(claims, req.invitation_id)
        raise AuthzError("Employee invitation password setup is available only for Supabase authentication.")
    except SupabaseAuthUnavailable as exc: raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc: raise HTTPException(403, str(exc))

@router.post("/membership/status")
def membership_status(req: MembershipStatusRequest, authorization: str = Header(default=None)):
    try:
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import set_membership_status as provider_set_membership_status
            return {"success": provider_set_membership_status(verify_id_token(_token(authorization)), req.workspace_id, req.target_uid, req.status)}
        return {"success": set_membership_status(
            req.workspace_id, req.target_uid, req.status, _token(authorization)
        )}
    except SupabaseAuthUnavailable as exc: raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc: raise HTTPException(403, str(exc))
    except ValueError as exc: raise HTTPException(400, str(exc))

class WorkingCopyRequest(BaseModel):
    workspace_id: str
    dataset_id: str
    working_copy_id: str | None = None
    source_version: str | None = None

@router.post("/working-copies")
def working_copy_create(req: WorkingCopyRequest, authorization: str = Header(default=None)):
    try:
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import create_working_copy as provider_create_working_copy
            return provider_create_working_copy(verify_id_token(_token(authorization)), req.workspace_id, req.dataset_id, req.working_copy_id, req.source_version)
        return create_working_copy(
            req.workspace_id,
            req.dataset_id,
            _token(authorization),
            req.working_copy_id,
            req.source_version,
        )
    except SupabaseAuthUnavailable as exc:
        raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc:
        raise HTTPException(403, str(exc))
    except ValueError as exc:
        raise HTTPException(400, str(exc))

class ApprovedEmployee(BaseModel):
    workspace_id: str
    target_uid: str
    employee_id: str

class DelegationRequest(BaseModel):
    workspace_id: str
    team_lead_uid: str
    member_ids: list[str]
    dataset_ids: list[str]
    permissions: list[str]
    expires_at: int | None = None


class DelegationRevokeRequest(BaseModel):
    workspace_id: str

@router.post("/approved-employees")
def approved_employee(req: ApprovedEmployee, authorization: str = Header(default=None)):
    try:
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import set_approved_employee as provider_set_approved_employee
            return {"success": provider_set_approved_employee(
                require_email_verified(verify_id_token(_token(authorization))),
                req.workspace_id, req.target_uid, req.employee_id,
            )}
        return {"success": set_approved_employee(
            req.workspace_id, req.target_uid, req.employee_id, _token(authorization)
        )}
    except SupabaseAuthUnavailable as exc:
        raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc:
        raise HTTPException(403, str(exc))
    except ValueError as exc:
        raise HTTPException(400, str(exc))

@router.post("/delegations")
def delegation(req: DelegationRequest, authorization: str = Header(default=None)):
    try:
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import set_delegation as provider_set_delegation
            return provider_set_delegation(
                require_email_verified(verify_id_token(_token(authorization))),
                req.workspace_id, req.team_lead_uid, req.member_ids, req.dataset_ids,
                req.permissions, req.expires_at,
            )
        return set_delegation(
            req.workspace_id,
            req.team_lead_uid,
            req.member_ids,
            req.dataset_ids,
            req.permissions,
            req.expires_at,
            _token(authorization),
        )
    except SupabaseAuthUnavailable as exc:
        raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc:
        raise HTTPException(403, str(exc))
    except ValueError as exc:
        raise HTTPException(400, str(exc))


@router.post("/delegations/{delegation_id}/revoke")
def delegation_revoke(
    delegation_id: str,
    req: DelegationRevokeRequest,
    authorization: str = Header(default=None),
):
    try:
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() != "supabase":
            raise AuthzError("Delegation revocation requires the configured Supabase authorization provider.")
        claims = require_email_verified(verify_id_token(_token(authorization)))
        from .supabase_provider import revoke_delegation as provider_revoke_delegation
        return {"success": provider_revoke_delegation(
            claims, req.workspace_id, delegation_id,
        )}
    except SupabaseAuthUnavailable as exc:
        raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc:
        raise HTTPException(401, str(exc))
    except AuthzError as exc:
        raise HTTPException(403, str(exc))
    except ValueError as exc:
        raise HTTPException(400, str(exc))

class DatasetRegistration(BaseModel):
    workspace_id: str
    dataset_id: str | None = None
    owner_uid: str
    protected_original: bool = True

class DatasetGrant(BaseModel):
    workspace_id: str
    dataset_id: str
    target_uid: str
    permissions: list[str]

@router.post("/datasets/register")
def dataset_register(req: DatasetRegistration, authorization: str = Header(default=None)):
    try:
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import register_dataset as provider_register_dataset
            return provider_register_dataset(verify_id_token(_token(authorization)), req.workspace_id, req.dataset_id, req.owner_uid, req.protected_original)
        return register_dataset(
            req.workspace_id,
            req.dataset_id,
            req.owner_uid,
            _token(authorization),
            req.protected_original,
        )
    except SupabaseAuthUnavailable as exc:
        raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc:
        raise HTTPException(403, str(exc))
    except ValueError as exc:
        raise HTTPException(400, str(exc))

@router.post("/datasets/grants")
def dataset_grant(req: DatasetGrant, authorization: str = Header(default=None)):
    try:
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import set_dataset_grant
            return {"success": set_dataset_grant(verify_id_token(_token(authorization)), req.workspace_id, req.dataset_id, req.target_uid, req.permissions)}
        return {"success": set_dataset_grant(
            req.workspace_id,
            req.dataset_id,
            req.target_uid,
            req.permissions,
            _token(authorization),
        )}
    except SupabaseAuthUnavailable as exc:
        raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc:
        raise HTTPException(403, str(exc))
    except ValueError as exc:
        raise HTTPException(400, str(exc))

class ResourceGrant(BaseModel):
    workspace_id: str
    resource_id: str
    target_uid: str
    permissions: list[str]

@router.post("/roles")
def role_upsert(req: RoleUpsert, authorization: str=Header(default=None)):
    try:
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import upsert_role as provider_upsert_role
            return {"success": provider_upsert_role(verify_id_token(_token(authorization)), req.workspace_id, req.role_id, req.name, req.permissions)}
        return {"success": upsert_role(req.workspace_id, req.role_id, req.name, req.permissions, _token(authorization))}
    except SupabaseAuthUnavailable as exc: raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc: raise HTTPException(403, str(exc))
    except ValueError as exc: raise HTTPException(400, str(exc))

@router.post("/resource-grants")
def resource_grant(req: ResourceGrant, authorization: str=Header(default=None)):
    try:
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import set_resource_grant
            return {"success": set_resource_grant(verify_id_token(_token(authorization)), req.workspace_id, req.resource_id, req.target_uid, req.permissions)}
        return {"success": set_resource_grant(req.workspace_id, req.resource_id, req.target_uid, req.permissions, _token(authorization))}
    except SupabaseAuthUnavailable as exc: raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc: raise HTTPException(403, str(exc))
    except ValueError as exc: raise HTTPException(400, str(exc))


class AccountCleanupRequest(BaseModel):
    uid: str

@router.post("/account/cleanup")
def account_cleanup(req: AccountCleanupRequest, authorization: str = Header(default=None)):
    try:
        if os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "firebase").strip().lower() == "supabase":
            from .supabase_provider import cleanup_account as provider_cleanup_account
            from .supabase_admin import delete_user
            claims = require_email_verified(verify_id_token(_token(authorization)))
            # Revoke organization memberships and grants before deleting the
            # Supabase Auth identity. The provider cleanup validates that the
            # requested UID is exactly the authenticated subject.
            result = provider_cleanup_account(claims, req.uid)
            delete_user(req.uid)
            return {"deleted": True, **result}
        return cleanup_account(req.uid, _token(authorization))
    except SupabaseAuthUnavailable as exc:
        raise HTTPException(503, "Supabase authentication is temporarily unavailable.") from exc
    except AuthenticationRequired as exc: raise HTTPException(401, str(exc))
    except AuthzError as exc:
        raise HTTPException(403, str(exc))
    except ValueError as exc:
        raise HTTPException(400, str(exc))
