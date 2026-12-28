from __future__ import annotations
import re

ACTIONS = frozenset({
    "data.view", "analysis.run", "worksheet.create", "pivot.create",
    "worksheet.modify", "worksheet.delete", "operation.undo.own",
    "operation.undo.other", "history.view", "users.manage", "roles.manage",
    "policies.manage",
    "organization.view", "organization.manage", "organization.section.create", "team_lead.request",
    "membership.view", "membership.manage",
    "dataset.upload", "dataset.upload_original", "dataset.view_original", "dataset.create_working_copy",
    "dataset.edit_working_copy", "dataset.delete", "dataset.share",
    "dataset.manage_acl", "dataset.copy.request", "dataset.copy.approve", "working_copy.assign", "authorization.request.view",
    "working_copy.view", "working_copy.modify", "working_copy.delete",
    "audit.view", "invitation.manage", "delegation.manage",
    "account.delete", "excel.mutate.original", "excel.mutate.working_copy",
})

# Both permission resolvers alias role_permissions as rp. Historical rows
# cannot override the administrative ceilings established by migration 0036.
ADMIN_PERMISSION_SCOPE = """
    (rp.permission_id NOT IN ('users.manage','membership.manage','delegation.manage')
     OR rp.role_id IN ('organization_owner','branch_head'))
    AND (rp.permission_id NOT IN ('roles.manage','policies.manage','account.delete')
         OR rp.role_id='organization_owner')
"""

ROLE_ALIASES = {
    "owner": "organization_owner",
    "viewer": "external_viewer",
}

ROLE_LEVELS = {
    "external_viewer": 10,
    "data_analyst": 20,
    "senior_data_analyst": 20,
    "business_analyst": 20,
    "data_scientist": 20,
    "data_engineer": 20,
    "ml_engineer": 20,
    "analytics_engineer": 20,
    "bi_developer": 20,
    "data_architect": 20,
    "data_quality_analyst": 20,
    "data_governance_analyst": 20,
    "employee": 20,
    "team_lead": 30,
    "manager": 40,
    "organization_owner": 50,
    "branch_head": 45,
}

DEFAULT_ROLES = {
    "owner": set(ACTIONS),
    "viewer": {"data.view","history.view","organization.view"},
    "organization_owner": set(ACTIONS),
    "branch_head": set(ACTIONS) - {"account.delete","roles.manage","policies.manage"},
    "manager": {"data.view","analysis.run","worksheet.create","pivot.create","worksheet.modify","worksheet.delete","operation.undo.own","history.view","organization.view","membership.view","working_copy.view","working_copy.modify","working_copy.delete","dataset.copy.request","authorization.request.view","excel.mutate.working_copy","organization.section.create","team_lead.request"},
    "team_lead": {"data.view","analysis.run","worksheet.create","pivot.create","worksheet.modify","operation.undo.own","history.view","organization.view","membership.view","working_copy.view","working_copy.modify","working_copy.delete","dataset.copy.request","authorization.request.view","excel.mutate.working_copy"},
    "external_viewer": {"data.view","history.view","organization.view"},
    # Ordinary employees can work with authorized copies, but cannot manage users,
    # upload or mutate the protected original dataset, or administer permissions.
    "employee": {"data.view","analysis.run","worksheet.create","pivot.create","worksheet.modify","operation.undo.own","history.view","organization.view","working_copy.view","working_copy.modify","excel.mutate.working_copy"},
    "data_analyst": {"data.view","analysis.run","worksheet.create","pivot.create","worksheet.modify","operation.undo.own","history.view","organization.view","working_copy.view","working_copy.modify","excel.mutate.working_copy"},
    "senior_data_analyst": {"data.view","analysis.run","worksheet.create","pivot.create","worksheet.modify","operation.undo.own","history.view","organization.view","working_copy.view","working_copy.modify","excel.mutate.working_copy"},
    "business_analyst": {"data.view","analysis.run","worksheet.create","pivot.create","worksheet.modify","operation.undo.own","history.view","organization.view","working_copy.view","working_copy.modify","excel.mutate.working_copy"},
    "data_scientist": {"data.view","analysis.run","worksheet.create","pivot.create","worksheet.modify","operation.undo.own","history.view","organization.view","working_copy.view","working_copy.modify","excel.mutate.working_copy"},
    "data_engineer": {"data.view","analysis.run","worksheet.create","pivot.create","worksheet.modify","operation.undo.own","history.view","organization.view","working_copy.view","working_copy.modify","excel.mutate.working_copy"},
    "ml_engineer": {"data.view","analysis.run","worksheet.create","pivot.create","worksheet.modify","operation.undo.own","history.view","organization.view","working_copy.view","working_copy.modify","excel.mutate.working_copy"},
    "analytics_engineer": {"data.view","analysis.run","worksheet.create","pivot.create","worksheet.modify","operation.undo.own","history.view","organization.view","working_copy.view","working_copy.modify","excel.mutate.working_copy"},
    "bi_developer": {"data.view","analysis.run","worksheet.create","pivot.create","worksheet.modify","operation.undo.own","history.view","organization.view","working_copy.view","working_copy.modify","excel.mutate.working_copy"},
    "data_architect": {"data.view","analysis.run","worksheet.create","pivot.create","worksheet.modify","operation.undo.own","history.view","organization.view","working_copy.view","working_copy.modify","excel.mutate.working_copy"},
    "data_quality_analyst": {"data.view","analysis.run","worksheet.create","pivot.create","worksheet.modify","operation.undo.own","history.view","organization.view","working_copy.view","working_copy.modify","excel.mutate.working_copy"},
    "data_governance_analyst": {"data.view","analysis.run","worksheet.create","pivot.create","worksheet.modify","operation.undo.own","history.view","organization.view","working_copy.view","working_copy.modify","excel.mutate.working_copy"},
}
_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$")

def validate_id(value: str, field: str) -> str:
    if not isinstance(value, str) or not _ID_RE.fullmatch(value):
        raise ValueError(f"Invalid {field}.")
    return value

def validate_action(action: str) -> str:
    if not isinstance(action, str) or action not in ACTIONS:
        raise ValueError("Invalid permission.")
    return action

def clean_permissions(values):
    if values is None:
        return []
    return sorted({validate_action(str(v)) for v in values})
