-- =============================================================================
-- TenderMed Intelligence – migracije platforme (/app) v enem koraku
--
-- Datoteka je ustvarjena z ukazom `node scripts/build-pilot-sql.mjs` iz datotek
-- v mapi supabase/migrations/ (7 datotek). Ne urejajte je ročno.
--
-- Kako zaženete:
--   1. Supabase → projekt → SQL Editor → New query.
--   2. Prilepite celotno vsebino te datoteke in kliknite Run.
--   3. Na koncu se izpiše preglednica preverjanj; vse vrstice morajo imeti »OK«.
--
-- Varnost:
--   * Vse se izvede v eni transakciji. Če kateri koli ukaz ne uspe, se ne
--     uveljavi nič in baza ostane nespremenjena.
--   * Skript se ustavi, če migracije platforme že obstajajo ali če manjkata
--     migraciji spletne strani (obrazca za pilot in kontakt).
--   * Tabel spletne strani (demo_requests, contact_messages, form_rate_limits)
--     skript ne spreminja.
-- =============================================================================

begin;

do $preflight$
begin
  if to_regclass('public.form_rate_limits') is null or to_regclass('public.demo_requests') is null then
    raise exception 'Najprej uveljavite migraciji spletne strani (20261108120000_inquiries.sql in 20261109120000_email_only_pilot_signup.sql).';
  end if;
  if to_regclass('public.organizations') is not null or to_regnamespace('private') is not null then
    raise exception 'Migracije platforme so v tej bazi že uveljavljene (tabela public.organizations ali shema private že obstaja). Ničesar nisem spremenil.';
  end if;
end;
$preflight$;

-- -----------------------------------------------------------------------------
-- 20261110120000_platform_foundation.sql
-- -----------------------------------------------------------------------------

-- TenderMed Intelligence platform – foundation
--
-- Profiles, organizations, memberships, invitations, supplier approvals and
-- audit events. Additive: the public-website inquiry tables are untouched.
--
-- Security model (see docs/security-model.md)
--   * Every table has RLS enabled. Access is granted to the `authenticated`
--     role only through policies based on verified membership (auth.uid()).
--   * `anon` has no table access. Public invitation previews go through one
--     narrow SECURITY DEFINER function.
--   * Roles live only in organization_memberships, never in user metadata.
--   * Membership helpers are SECURITY DEFINER in the non-exposed `private`
--     schema. Reason: policies on organization_memberships (and on every
--     tenant table) must look up the caller's membership; doing that with an
--     invoker function would re-enter the membership policies recursively.
--     The helpers only ever answer questions about auth.uid().

create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Generic helpers
-- ---------------------------------------------------------------------------

create function private.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create function private.role_rank(p_role text)
returns integer
language sql
immutable
set search_path = ''
as $$
  select case p_role
    when 'owner' then 4
    when 'admin' then 3
    when 'equipment_manager' then 2
    when 'viewer' then 1
    else 0
  end
$$;

-- ---------------------------------------------------------------------------
-- profiles
-- ---------------------------------------------------------------------------

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  -- Copy of auth.users.email so co-members can see who is who.
  email text,
  full_name text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_full_name_chk
    check (full_name is null or (full_name = btrim(full_name) and char_length(full_name) between 1 and 120))
);

create trigger profiles_touch before update on public.profiles
  for each row execute function private.touch_updated_at();

-- Profiles are created by a trigger on auth.users (definer: auth.users and
-- public.profiles are not writable by the signing-up user).
create function private.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text := nullif(btrim(coalesce(new.raw_user_meta_data ->> 'full_name', '')), '');
begin
  insert into public.profiles (id, email, full_name)
  values (new.id, lower(new.email), left(v_name, 120))
  on conflict (id) do update set email = excluded.email;
  return new;
end;
$$;

revoke all on function private.handle_new_auth_user() from public;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function private.handle_new_auth_user();

create trigger on_auth_user_email_changed
  after update of email on auth.users
  for each row execute function private.handle_new_auth_user();

-- ---------------------------------------------------------------------------
-- organizations and memberships
-- ---------------------------------------------------------------------------

create table public.organizations (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  kind text not null,
  require_completion_acknowledgment boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint organizations_name_chk check (name = btrim(name) and char_length(name) between 2 and 160),
  constraint organizations_kind_chk
    check (kind in ('healthcare_provider', 'distributor', 'service_provider', 'manufacturer'))
);

create trigger organizations_touch before update on public.organizations
  for each row execute function private.touch_updated_at();

create table public.organization_memberships (
  organization_id uuid not null references public.organizations (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  role text not null,
  created_at timestamptz not null default now(),
  created_by uuid references public.profiles (id) on delete set null,
  primary key (organization_id, user_id),
  constraint organization_memberships_role_chk
    check (role in ('owner', 'admin', 'equipment_manager', 'viewer'))
);

create index organization_memberships_user_idx on public.organization_memberships (user_id);

-- Membership helpers (see header for why they are SECURITY DEFINER).
create function private.org_role(p_org uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select m.role
  from public.organization_memberships m
  where m.organization_id = p_org and m.user_id = auth.uid()
$$;

create function private.has_org_role(p_org uuid, p_roles text[])
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select m.role = any (p_roles)
     from public.organization_memberships m
     where m.organization_id = p_org and m.user_id = auth.uid()),
    false)
$$;

create function private.is_org_member(p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.organization_memberships m
    where m.organization_id = p_org and m.user_id = auth.uid())
$$;

-- True when the caller and p_user share at least one organization.
create function private.shares_org_with(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.organization_memberships mine
    join public.organization_memberships theirs on theirs.organization_id = mine.organization_id
    where mine.user_id = auth.uid() and theirs.user_id = p_user)
$$;

revoke all on function private.org_role(uuid), private.has_org_role(uuid, text[]),
  private.is_org_member(uuid), private.shares_org_with(uuid) from public;
grant execute on function private.org_role(uuid), private.has_org_role(uuid, text[]),
  private.is_org_member(uuid), private.shares_org_with(uuid), private.role_rank(text)
  to authenticated, service_role;

-- Membership rules: no self-promotion, admins cannot touch owners, the last
-- owner cannot be removed or demoted. Actor rules apply to statements run by
-- the `authenticated` role; trusted paths (definer functions such as
-- accept_invitation, and the service role) skip them. The last-owner rule
-- always applies.
create function private.enforce_membership_change()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_actor_role text;
  v_owner_count integer;
begin
  if tg_op = 'UPDATE' then
    if new.organization_id <> old.organization_id or new.user_id <> old.user_id then
      raise exception 'TM_MEMBERSHIP_IMMUTABLE' using errcode = 'P0001';
    end if;
  end if;

  if current_user = 'authenticated' then
    select m.role into v_actor_role
    from public.organization_memberships m
    where m.organization_id = old.organization_id and m.user_id = v_actor;

    if tg_op = 'UPDATE' then
      if old.user_id = v_actor then
        raise exception 'TM_MEMBERSHIP_SELF_CHANGE' using errcode = 'P0001';
      end if;
      if v_actor_role is distinct from 'owner' and (old.role = 'owner' or new.role = 'owner') then
        raise exception 'TM_MEMBERSHIP_OWNER_ONLY' using errcode = 'P0001';
      end if;
    elsif tg_op = 'DELETE' and old.user_id is distinct from v_actor then
      if v_actor_role is distinct from 'owner' and old.role = 'owner' then
        raise exception 'TM_MEMBERSHIP_OWNER_ONLY' using errcode = 'P0001';
      end if;
    end if;
  end if;

  if old.role = 'owner' and (tg_op = 'DELETE' or new.role <> 'owner') then
    select count(*) into v_owner_count
    from public.organization_memberships m
    where m.organization_id = old.organization_id and m.role = 'owner';
    if v_owner_count <= 1 then
      raise exception 'TM_LAST_OWNER' using errcode = 'P0001';
    end if;
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

create trigger organization_memberships_rules
  before update or delete on public.organization_memberships
  for each row execute function private.enforce_membership_change();

-- ---------------------------------------------------------------------------
-- invitations
-- ---------------------------------------------------------------------------

create table public.invitations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  kind text not null,
  email text not null,
  role text,
  -- For kind = 'service_assignment'; the foreign key is added together with
  -- the service_requests table.
  service_request_id uuid,
  token_hash bytea not null unique,
  expires_at timestamptz not null default (now() + interval '7 days'),
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  accepted_at timestamptz,
  accepted_by uuid references public.profiles (id) on delete set null,
  revoked_at timestamptz,
  revoked_by uuid references public.profiles (id) on delete set null,
  constraint invitations_kind_chk check (kind in ('membership', 'service_assignment')),
  constraint invitations_email_chk
    check (email = lower(btrim(email)) and char_length(email) between 3 and 254
           and email ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'),
  constraint invitations_role_chk check (role is null or role in ('owner', 'admin', 'equipment_manager', 'viewer')),
  constraint invitations_shape_chk check (
    (kind = 'membership' and role is not null and service_request_id is null)
    or (kind = 'service_assignment' and role is null and service_request_id is not null)),
  constraint invitations_token_chk check (octet_length(token_hash) = 32),
  constraint invitations_expiry_chk check (expires_at > created_at and expires_at <= created_at + interval '30 days'),
  constraint invitations_state_chk check (not (accepted_at is not null and revoked_at is not null))
);

create unique index invitations_one_pending_idx
  on public.invitations (organization_id, kind, email, coalesce(service_request_id, '00000000-0000-0000-0000-000000000000'::uuid))
  where accepted_at is null and revoked_at is null;

-- For statements run by `authenticated`: the inviter is always the caller,
-- admins cannot invite owners, and only revocation may change an invitation
-- after creation. Acceptance runs in a definer function (current_user is the
-- function owner), which may set accepted_*.
create function private.enforce_invitation_change()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
begin
  if current_user <> 'authenticated' then
    return new;
  end if;

  if tg_op = 'INSERT' then
    new.created_by := v_actor;
    new.created_at := now();
    new.accepted_at := null;
    new.accepted_by := null;
    new.revoked_at := null;
    new.revoked_by := null;
    if new.kind = 'membership'
       and private.role_rank(new.role) > private.role_rank(private.org_role(new.organization_id)) then
      raise exception 'TM_INVITATION_ROLE_TOO_HIGH' using errcode = 'P0001';
    end if;
    return new;
  end if;

  -- UPDATE: revocation only
  if old.revoked_at is not null or old.accepted_at is not null then
    raise exception 'TM_INVITATION_CLOSED' using errcode = 'P0001';
  end if;
  if new.revoked_at is null then
    raise exception 'TM_INVITATION_IMMUTABLE' using errcode = 'P0001';
  end if;
  new.revoked_at := now();
  new.revoked_by := v_actor;
  return new;
end;
$$;

create trigger invitations_rules
  before insert or update on public.invitations
  for each row execute function private.enforce_invitation_change();

-- Public preview of an invitation by token hash (no row = unknown token).
-- Definer: the invitee is not yet a member and cannot read invitations.
create function public.get_invitation_preview(p_token_hash bytea)
returns table (
  organization_name text,
  kind text,
  role text,
  email text,
  status text,
  expires_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select o.name, i.kind, i.role, i.email,
    case
      when i.revoked_at is not null then 'revoked'
      when i.accepted_at is not null then 'accepted'
      when i.expires_at <= now() then 'expired'
      else 'pending'
    end,
    i.expires_at
  from public.invitations i
  join public.organizations o on o.id = i.organization_id
  where i.token_hash = p_token_hash
$$;

revoke all on function public.get_invitation_preview(bytea) from public;
grant execute on function public.get_invitation_preview(bytea) to anon, authenticated, service_role;

-- Accepts an invitation for the calling user, transactionally.
-- Definer: the caller is not a member yet and has no insert rights on
-- memberships. Checks: authenticated caller, token exists, not revoked, not
-- used, not expired, caller's verified e-mail equals the invited e-mail.
-- FOR UPDATE serializes concurrent acceptance of the same token.
create function public.accept_invitation(p_token_hash bytea)
returns table (organization_id uuid, kind text, service_request_id uuid)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_uid uuid := auth.uid();
  v_inv public.invitations;
  v_email text;
  v_confirmed timestamptz;
  v_existing_role text;
begin
  if v_uid is null then
    raise exception 'TM_NOT_AUTHENTICATED' using errcode = 'P0001';
  end if;

  select * into v_inv from public.invitations i where i.token_hash = p_token_hash for update;
  if not found then
    raise exception 'TM_INVITATION_NOT_FOUND' using errcode = 'P0001';
  end if;
  if v_inv.revoked_at is not null then
    raise exception 'TM_INVITATION_REVOKED' using errcode = 'P0001';
  end if;
  if v_inv.accepted_at is not null then
    raise exception 'TM_INVITATION_USED' using errcode = 'P0001';
  end if;
  if v_inv.expires_at <= now() then
    raise exception 'TM_INVITATION_EXPIRED' using errcode = 'P0001';
  end if;

  select lower(u.email), u.email_confirmed_at into v_email, v_confirmed
  from auth.users u where u.id = v_uid;
  if v_email is distinct from v_inv.email then
    raise exception 'TM_INVITATION_EMAIL_MISMATCH' using errcode = 'P0001';
  end if;
  if v_confirmed is null then
    raise exception 'TM_EMAIL_NOT_VERIFIED' using errcode = 'P0001';
  end if;

  if v_inv.kind = 'membership' then
    select m.role into v_existing_role
    from public.organization_memberships m
    where m.organization_id = v_inv.organization_id and m.user_id = v_uid;

    if v_existing_role is null then
      insert into public.organization_memberships (organization_id, user_id, role, created_by)
      values (v_inv.organization_id, v_uid, v_inv.role, v_inv.created_by);
    elsif private.role_rank(v_inv.role) > private.role_rank(v_existing_role) then
      update public.organization_memberships m set role = v_inv.role
      where m.organization_id = v_inv.organization_id and m.user_id = v_uid;
    end if;
  else
    perform private.accept_service_assignment(v_inv.organization_id, v_inv.service_request_id, v_uid, v_inv.created_by);
  end if;

  update public.invitations i set accepted_at = now(), accepted_by = v_uid where i.id = v_inv.id;

  return query select v_inv.organization_id, v_inv.kind, v_inv.service_request_id;
end;
$$;

-- Placeholder replaced by the service-collaboration migration.
create function private.accept_service_assignment(p_org uuid, p_request uuid, p_user uuid, p_assigned_by uuid)
returns void
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'TM_NOT_SUPPORTED' using errcode = 'P0001';
end;
$$;

revoke all on function public.accept_invitation(bytea) from public;
grant execute on function public.accept_invitation(bytea) to authenticated;
revoke all on function private.accept_service_assignment(uuid, uuid, uuid, uuid) from public;

-- ---------------------------------------------------------------------------
-- supplier approvals (written only by the platform operator via service role)
-- ---------------------------------------------------------------------------

create table public.supplier_approvals (
  organization_id uuid primary key references public.organizations (id) on delete cascade,
  status text not null default 'approved',
  commercial_relationship text not null default 'none_declared',
  note text,
  approved_at timestamptz not null default now(),
  constraint supplier_approvals_status_chk check (status in ('approved', 'suspended')),
  constraint supplier_approvals_relationship_chk check (commercial_relationship in
    ('none_declared', 'platform_operator_distributes', 'partner_listing', 'sponsored'))
);

create function private.is_approved_supplier(p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.supplier_approvals s where s.organization_id = p_org and s.status = 'approved')
$$;

revoke all on function private.is_approved_supplier(uuid) from public;
grant execute on function private.is_approved_supplier(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- audit events (append-only for application roles)
-- ---------------------------------------------------------------------------

create table public.audit_events (
  id bigint generated always as identity primary key,
  organization_id uuid not null references public.organizations (id) on delete cascade,
  actor_user_id uuid,
  entity_type text not null,
  entity_id uuid,
  action text not null,
  changed_columns text[] not null default '{}',
  created_at timestamptz not null default now(),
  constraint audit_events_action_chk check (action in ('insert', 'update', 'delete'))
);

create index audit_events_entity_idx on public.audit_events (organization_id, entity_type, entity_id, created_at desc);

-- Records which columns changed, never their values (documents and messages
-- may contain confidential text). Definer: users cannot insert audit rows.
create function private.audit_row()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_new jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  v_old jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  v_row jsonb := coalesce(v_new, v_old);
  v_org uuid;
  v_entity uuid;
  v_changed text[] := '{}';
begin
  v_org := coalesce((v_row ->> 'organization_id')::uuid,
                    case when tg_table_name = 'organizations' then (v_row ->> 'id')::uuid end);
  v_entity := coalesce((v_row ->> 'id')::uuid, (v_row ->> 'user_id')::uuid);

  if tg_op = 'UPDATE' then
    select coalesce(array_agg(key order by key), '{}') into v_changed
    from jsonb_each(v_new) n
    where n.key not in ('updated_at', 'version')
      and n.value is distinct from v_old -> n.key;
    if array_length(v_changed, 1) is null then
      return new;
    end if;
  end if;

  insert into public.audit_events (organization_id, actor_user_id, entity_type, entity_id, action, changed_columns)
  values (v_org, auth.uid(), tg_table_name, v_entity, lower(tg_op), v_changed);

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

revoke all on function private.audit_row() from public;

create trigger organizations_audit after update on public.organizations
  for each row execute function private.audit_row();
create trigger organization_memberships_audit after insert or update or delete on public.organization_memberships
  for each row execute function private.audit_row();
create trigger invitations_audit after insert or update on public.invitations
  for each row execute function private.audit_row();

-- ---------------------------------------------------------------------------
-- Row-level security and privileges
-- ---------------------------------------------------------------------------

alter table public.profiles enable row level security;
alter table public.organizations enable row level security;
alter table public.organization_memberships enable row level security;
alter table public.invitations enable row level security;
alter table public.supplier_approvals enable row level security;
alter table public.audit_events enable row level security;

revoke all on table public.profiles, public.organizations, public.organization_memberships,
  public.invitations, public.supplier_approvals, public.audit_events from public, anon, authenticated;

grant select, update (full_name) on table public.profiles to authenticated;
grant select, update (name, require_completion_acknowledgment) on table public.organizations to authenticated;
grant select, update (role), delete on table public.organization_memberships to authenticated;
grant select, insert (organization_id, kind, email, role, service_request_id, token_hash, expires_at),
  update (revoked_at) on table public.invitations to authenticated;
grant select on table public.supplier_approvals to authenticated;
grant select on table public.audit_events to authenticated;

grant all on table public.profiles, public.organizations, public.organization_memberships,
  public.invitations, public.supplier_approvals, public.audit_events to service_role;

create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or private.shares_org_with(id));
create policy profiles_update_own on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

create policy organizations_select on public.organizations for select to authenticated
  using (private.is_org_member(id));
create policy organizations_update_owner on public.organizations for update to authenticated
  using (private.has_org_role(id, array['owner'])) with check (private.has_org_role(id, array['owner']));

create policy memberships_select on public.organization_memberships for select to authenticated
  using (private.is_org_member(organization_id));
create policy memberships_update on public.organization_memberships for update to authenticated
  using (private.has_org_role(organization_id, array['owner', 'admin']))
  with check (private.has_org_role(organization_id, array['owner', 'admin']));
create policy memberships_delete on public.organization_memberships for delete to authenticated
  using (user_id = auth.uid() or private.has_org_role(organization_id, array['owner', 'admin']));

create policy invitations_select on public.invitations for select to authenticated
  using (private.has_org_role(organization_id, array['owner', 'admin']));
create policy invitations_insert on public.invitations for insert to authenticated
  with check (private.has_org_role(organization_id, array['owner', 'admin']));
create policy invitations_revoke on public.invitations for update to authenticated
  using (private.has_org_role(organization_id, array['owner', 'admin']))
  with check (private.has_org_role(organization_id, array['owner', 'admin']));

create policy supplier_approvals_select on public.supplier_approvals for select to authenticated
  using (private.is_org_member(organization_id));

create policy audit_events_select on public.audit_events for select to authenticated
  using (private.is_org_member(organization_id));

-- ---------------------------------------------------------------------------
-- Operator bootstrap (service role only; called by scripts/bootstrap-organization.mjs)
--
-- Creates the organization if it does not exist and an owner invitation for
-- the given e-mail. Safe to rerun: an existing owner is reported, and a
-- pending owner invitation for the same e-mail is revoked and replaced (the
-- previous link stops working). No account or password is created here.
-- ---------------------------------------------------------------------------

create function public.bootstrap_organization(
  p_name text,
  p_kind text,
  p_owner_email text,
  p_token_hash bytea
)
returns table (organization_id uuid, status text)
language plpgsql
security invoker
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_name text := btrim(p_name);
  v_email text := lower(btrim(p_owner_email));
  v_org uuid;
  v_kind text;
  v_matches integer;
begin
  select count(*) into v_matches from public.organizations o where lower(o.name) = lower(v_name);
  if v_matches > 1 then
    raise exception 'TM_BOOTSTRAP_AMBIGUOUS' using errcode = 'P0001';
  end if;

  select o.id, o.kind into v_org, v_kind from public.organizations o where lower(o.name) = lower(v_name);
  if v_org is null then
    insert into public.organizations (name, kind) values (v_name, p_kind) returning id into v_org;
  elsif v_kind <> p_kind then
    raise exception 'TM_BOOTSTRAP_KIND_MISMATCH' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.organization_memberships m
    join public.profiles p on p.id = m.user_id
    where m.organization_id = v_org and m.role = 'owner' and p.email = v_email
  ) then
    return query select v_org, 'already_owner'::text;
    return;
  end if;

  update public.invitations i
  set revoked_at = now()
  where i.organization_id = v_org and i.kind = 'membership' and i.email = v_email
    and i.accepted_at is null and i.revoked_at is null;

  insert into public.invitations (organization_id, kind, email, role, token_hash)
  values (v_org, 'membership', v_email, 'owner', p_token_hash);

  return query select v_org, 'invitation_created'::text;
end;
$$;

revoke all on function public.bootstrap_organization(text, text, text, bytea) from public, anon, authenticated;
grant execute on function public.bootstrap_organization(text, text, text, bytea) to service_role;

-- -----------------------------------------------------------------------------
-- 20261110120100_equipment.sql
-- -----------------------------------------------------------------------------

-- TenderMed Intelligence platform – equipment register and maintenance plans
--
-- Organization-consistent relationships use composite foreign keys
-- (organization_id, id), so a row can never reference a location, device or
-- plan of another organization. organization_id is immutable after insert.

-- ---------------------------------------------------------------------------
-- Shared helpers
-- ---------------------------------------------------------------------------

create function private.prevent_organization_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.organization_id is distinct from old.organization_id then
    raise exception 'TM_ORGANIZATION_IMMUTABLE' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

-- Sets authorship and bumps the optimistic-concurrency version.
create function private.stamp_row()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if auth.uid() is not null then
      new.created_by := auth.uid();
    end if;
    new.version := 1;
  else
    new.version := old.version + 1;
    new.created_by := old.created_by;
    new.created_at := old.created_at;
  end if;
  new.updated_by := auth.uid();
  new.updated_at := now();
  return new;
end;
$$;

-- True when p_user is a member of p_org (definer: the caller may not be able
-- to read that membership row directly).
create function private.user_is_member(p_org uuid, p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.organization_memberships m where m.organization_id = p_org and m.user_id = p_user)
$$;

revoke all on function private.user_is_member(uuid, uuid) from public;
grant execute on function private.user_is_member(uuid, uuid) to authenticated, service_role;

create function private.check_responsible_member()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.responsible_user_id is not null
     and not private.user_is_member(new.organization_id, new.responsible_user_id) then
    raise exception 'TM_RESPONSIBLE_NOT_MEMBER' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- locations
-- ---------------------------------------------------------------------------

create table public.locations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  name text not null,
  archived_at timestamptz,
  version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by uuid references public.profiles (id) on delete set null,
  updated_by uuid references public.profiles (id) on delete set null,
  unique (organization_id, id),
  constraint locations_name_chk check (name = btrim(name) and char_length(name) between 1 and 120)
);

create unique index locations_name_uq on public.locations (organization_id, lower(name));

create trigger locations_org_immutable before update on public.locations
  for each row execute function private.prevent_organization_change();
create trigger locations_stamp before insert or update on public.locations
  for each row execute function private.stamp_row();

-- ---------------------------------------------------------------------------
-- equipment
-- ---------------------------------------------------------------------------

create table public.equipment (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  asset_tag text,
  name text not null,
  category text not null,
  manufacturer_name text,
  model text,
  serial_number text,
  location_id uuid,
  responsible_user_id uuid references public.profiles (id) on delete set null,
  purchase_date date,
  commissioning_date date,
  warranty_end_date date,
  status text not null default 'active',
  -- Optional reference to a catalog product (foreign key added with the catalog).
  product_id uuid,
  notes text,
  version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by uuid references public.profiles (id) on delete set null,
  updated_by uuid references public.profiles (id) on delete set null,
  unique (organization_id, id),
  foreign key (organization_id, location_id) references public.locations (organization_id, id),
  constraint equipment_name_chk check (name = btrim(name) and char_length(name) between 2 and 160),
  constraint equipment_asset_tag_chk check (asset_tag is null or (asset_tag = btrim(asset_tag) and char_length(asset_tag) between 1 and 64)),
  constraint equipment_text_lengths_chk check (
    coalesce(char_length(manufacturer_name), 0) <= 120 and coalesce(char_length(model), 0) <= 120
    and coalesce(char_length(serial_number), 0) <= 120 and coalesce(char_length(notes), 0) <= 4000),
  constraint equipment_category_chk check (category in (
    'patient_monitoring', 'infusion', 'defibrillation', 'ultrasound_imaging', 'radiology_imaging',
    'sterilization', 'physiotherapy', 'laboratory', 'ecg', 'suction', 'ventilation', 'other')),
  constraint equipment_status_chk check (status in ('active', 'in_service', 'temporarily_out', 'archived'))
);

create unique index equipment_asset_tag_uq on public.equipment (organization_id, lower(asset_tag)) where asset_tag is not null;
create unique index equipment_serial_uq on public.equipment (organization_id, lower(coalesce(manufacturer_name, '')), lower(serial_number))
  where serial_number is not null;
create index equipment_org_status_idx on public.equipment (organization_id, status);
create index equipment_org_category_idx on public.equipment (organization_id, category);
create index equipment_org_location_idx on public.equipment (organization_id, location_id);

create trigger equipment_org_immutable before update on public.equipment
  for each row execute function private.prevent_organization_change();
create trigger equipment_stamp before insert or update on public.equipment
  for each row execute function private.stamp_row();
create trigger equipment_responsible before insert or update of responsible_user_id on public.equipment
  for each row execute function private.check_responsible_member();

-- ---------------------------------------------------------------------------
-- maintenance plans
--
-- Scheduling modes (docs/security-model.md → Maintenance scheduling):
--   fixed_calendar   – due dates anchor_date + k × interval_months (each date
--                      computed from the anchor, month-end clamped). Each
--                      qualifying completion covers the earliest outstanding
--                      due date; late completions skip dates already passed.
--   after_completion – next due = last qualifying completion + interval;
--                      anchor_date is the first due date before any completion.
--   one_off          – a single explicit due date; done after one completion.
-- next_due_date and last_completed_on are derived and maintained by triggers.
-- ---------------------------------------------------------------------------

create table public.maintenance_plans (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  equipment_id uuid not null,
  activity_type text not null,
  activity_label text,
  schedule_mode text not null,
  interval_months integer,
  anchor_date date,
  due_date date,
  last_completed_on date,
  next_due_date date,
  responsible_user_id uuid references public.profiles (id) on delete set null,
  reminder_days integer[] not null default '{30,7}',
  source_basis text not null,
  source_note text,
  -- Optional document stating the requirement (foreign key added with documents).
  source_document_id uuid,
  status text not null default 'active',
  version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by uuid references public.profiles (id) on delete set null,
  updated_by uuid references public.profiles (id) on delete set null,
  unique (organization_id, id),
  foreign key (organization_id, equipment_id) references public.equipment (organization_id, id) on delete cascade,
  constraint maintenance_plans_activity_chk check (activity_type in ('preventive_maintenance', 'inspection', 'calibration', 'other')),
  constraint maintenance_plans_label_chk check (
    (activity_type <> 'other' or activity_label is not null)
    and (activity_label is null or (activity_label = btrim(activity_label) and char_length(activity_label) between 2 and 120))),
  constraint maintenance_plans_mode_chk check (schedule_mode in ('fixed_calendar', 'after_completion', 'one_off')),
  constraint maintenance_plans_shape_chk check (
    (schedule_mode in ('fixed_calendar', 'after_completion') and interval_months between 1 and 120
       and anchor_date is not null and due_date is null)
    or (schedule_mode = 'one_off' and due_date is not null and interval_months is null)),
  constraint maintenance_plans_reminders_chk check (
    cardinality(reminder_days) <= 5 and 0 <= all (reminder_days) and 366 > all (reminder_days)),
  constraint maintenance_plans_source_chk check (source_basis in (
    'manufacturer_instructions', 'organization_procedure', 'service_contract', 'legal_requirement', 'other')),
  constraint maintenance_plans_source_note_chk check (source_note is null or char_length(source_note) <= 500),
  constraint maintenance_plans_status_chk check (status in ('active', 'archived'))
);

create index maintenance_plans_equipment_idx on public.maintenance_plans (organization_id, equipment_id);
create index maintenance_plans_due_idx on public.maintenance_plans (next_due_date) where status = 'active';

-- Pure scheduling function, shared by triggers and tests. p_completions must
-- be the qualifying completion dates in ascending order.
create function private.compute_next_due(
  p_mode text,
  p_interval integer,
  p_anchor date,
  p_due date,
  p_completions date[]
)
returns date
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_k integer := 0;
  v_next date;
  v_done date;
begin
  if p_mode = 'one_off' then
    return case when cardinality(p_completions) > 0 then null else p_due end;
  end if;

  if p_mode = 'after_completion' then
    if cardinality(p_completions) = 0 then
      return p_anchor;
    end if;
    return (p_completions[cardinality(p_completions)] + make_interval(months => p_interval))::date;
  end if;

  -- fixed_calendar
  v_next := p_anchor;
  foreach v_done in array p_completions loop
    v_k := v_k + 1;
    v_next := (p_anchor + make_interval(months => v_k * p_interval))::date;
    while v_next <= v_done loop
      v_k := v_k + 1;
      v_next := (p_anchor + make_interval(months => v_k * p_interval))::date;
    end loop;
  end loop;
  return v_next;
end;
$$;

-- Qualifying completion dates of a plan. Replaced by the service migration
-- once completion records exist.
create function private.plan_completion_dates(p_plan uuid)
returns date[]
language sql
stable
security definer
set search_path = ''
as $$
  select '{}'::date[]
$$;

revoke all on function private.plan_completion_dates(uuid) from public;
grant execute on function private.plan_completion_dates(uuid) to authenticated, service_role;
grant execute on function private.compute_next_due(text, integer, date, date, date[]) to authenticated, service_role;

create function private.derive_plan_dates()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_dates date[] := case when tg_op = 'INSERT' then '{}'::date[] else private.plan_completion_dates(new.id) end;
begin
  new.last_completed_on := v_dates[cardinality(v_dates)];
  new.next_due_date := private.compute_next_due(new.schedule_mode, new.interval_months, new.anchor_date, new.due_date, v_dates);
  return new;
end;
$$;

create trigger maintenance_plans_org_immutable before update on public.maintenance_plans
  for each row execute function private.prevent_organization_change();
create trigger maintenance_plans_stamp before insert or update on public.maintenance_plans
  for each row execute function private.stamp_row();
create trigger maintenance_plans_responsible before insert or update of responsible_user_id on public.maintenance_plans
  for each row execute function private.check_responsible_member();
create trigger maintenance_plans_derive before insert or update on public.maintenance_plans
  for each row execute function private.derive_plan_dates();

-- Equipment list with the earliest active due date (RLS of the base tables
-- applies because the view runs with the caller's privileges).
create view public.equipment_overview
with (security_invoker = true)
as
select
  e.*,
  l.name as location_name,
  (select min(p.next_due_date) from public.maintenance_plans p
   where p.equipment_id = e.id and p.organization_id = e.organization_id and p.status = 'active') as next_due_date
from public.equipment e
left join public.locations l on l.id = e.location_id and l.organization_id = e.organization_id;

-- Open due dates of active plans on non-archived equipment (calendar,
-- overview counts and reminders). Runs with the caller's privileges.
create view public.maintenance_agenda
with (security_invoker = true)
as
select
  p.id,
  p.organization_id,
  p.equipment_id,
  p.activity_type,
  p.activity_label,
  p.schedule_mode,
  p.next_due_date,
  p.last_completed_on,
  p.responsible_user_id,
  p.reminder_days,
  e.name as equipment_name,
  e.asset_tag,
  e.status as equipment_status,
  e.location_id,
  l.name as location_name
from public.maintenance_plans p
join public.equipment e on e.organization_id = p.organization_id and e.id = p.equipment_id
left join public.locations l on l.organization_id = e.organization_id and l.id = e.location_id
where p.status = 'active' and e.status <> 'archived' and p.next_due_date is not null;

-- ---------------------------------------------------------------------------
-- Transactional CSV import (all rows or none)
-- ---------------------------------------------------------------------------

create function public.import_equipment(p_org uuid, p_rows jsonb)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_row jsonb;
  v_location uuid;
  v_count integer := 0;
begin
  if not private.has_org_role(p_org, array['owner', 'admin', 'equipment_manager']) then
    raise exception 'TM_FORBIDDEN' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then
    raise exception 'TM_IMPORT_EMPTY' using errcode = 'P0001';
  end if;
  if jsonb_array_length(p_rows) > 500 then
    raise exception 'TM_IMPORT_TOO_LARGE' using errcode = 'P0001';
  end if;

  for v_row in select * from jsonb_array_elements(p_rows) loop
    v_location := null;
    if nullif(btrim(v_row ->> 'location'), '') is not null then
      select l.id into v_location from public.locations l
      where l.organization_id = p_org and lower(l.name) = lower(btrim(v_row ->> 'location'));
      if v_location is null then
        insert into public.locations (organization_id, name)
        values (p_org, btrim(v_row ->> 'location')) returning id into v_location;
      end if;
    end if;

    insert into public.equipment (
      organization_id, asset_tag, name, category, manufacturer_name, model, serial_number, location_id,
      purchase_date, commissioning_date, warranty_end_date, status, notes)
    values (
      p_org,
      nullif(btrim(v_row ->> 'asset_tag'), ''),
      btrim(v_row ->> 'name'),
      v_row ->> 'category',
      nullif(btrim(v_row ->> 'manufacturer_name'), ''),
      nullif(btrim(v_row ->> 'model'), ''),
      nullif(btrim(v_row ->> 'serial_number'), ''),
      v_location,
      nullif(v_row ->> 'purchase_date', '')::date,
      nullif(v_row ->> 'commissioning_date', '')::date,
      nullif(v_row ->> 'warranty_end_date', '')::date,
      coalesce(nullif(v_row ->> 'status', ''), 'active'),
      nullif(btrim(v_row ->> 'notes'), ''));
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

revoke all on function public.import_equipment(uuid, jsonb) from public, anon;
grant execute on function public.import_equipment(uuid, jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- Audit
-- ---------------------------------------------------------------------------

create trigger locations_audit after insert or update on public.locations
  for each row execute function private.audit_row();
create trigger equipment_audit after insert or update on public.equipment
  for each row execute function private.audit_row();
create trigger maintenance_plans_audit after insert or update on public.maintenance_plans
  for each row execute function private.audit_row();

-- ---------------------------------------------------------------------------
-- RLS and privileges (no deletes: archive instead)
-- ---------------------------------------------------------------------------

alter table public.locations enable row level security;
alter table public.equipment enable row level security;
alter table public.maintenance_plans enable row level security;

revoke all on table public.locations, public.equipment, public.maintenance_plans, public.equipment_overview,
  public.maintenance_agenda from public, anon, authenticated;

grant select, insert (organization_id, name), update (name, archived_at) on table public.locations to authenticated;
grant select,
  insert (organization_id, asset_tag, name, category, manufacturer_name, model, serial_number, location_id,
          responsible_user_id, purchase_date, commissioning_date, warranty_end_date, status, notes),
  update (asset_tag, name, category, manufacturer_name, model, serial_number, location_id, responsible_user_id,
          purchase_date, commissioning_date, warranty_end_date, status, notes)
  on table public.equipment to authenticated;
grant select,
  insert (organization_id, equipment_id, activity_type, activity_label, schedule_mode, interval_months, anchor_date,
          due_date, responsible_user_id, reminder_days, source_basis, source_note, source_document_id, status),
  update (activity_type, activity_label, schedule_mode, interval_months, anchor_date, due_date, responsible_user_id,
          reminder_days, source_basis, source_note, source_document_id, status)
  on table public.maintenance_plans to authenticated;
grant select on table public.equipment_overview, public.maintenance_agenda to authenticated;

grant all on table public.locations, public.equipment, public.maintenance_plans, public.equipment_overview,
  public.maintenance_agenda to service_role;

create policy locations_select on public.locations for select to authenticated
  using (private.is_org_member(organization_id));
create policy locations_write on public.locations for insert to authenticated
  with check (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']));
create policy locations_update on public.locations for update to authenticated
  using (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']))
  with check (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']));

create policy equipment_select on public.equipment for select to authenticated
  using (private.is_org_member(organization_id));
create policy equipment_insert on public.equipment for insert to authenticated
  with check (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']));
create policy equipment_update on public.equipment for update to authenticated
  using (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']))
  with check (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']));

create policy maintenance_plans_select on public.maintenance_plans for select to authenticated
  using (private.is_org_member(organization_id));
create policy maintenance_plans_insert on public.maintenance_plans for insert to authenticated
  with check (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']));
create policy maintenance_plans_update on public.maintenance_plans for update to authenticated
  using (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']))
  with check (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']));

-- -----------------------------------------------------------------------------
-- 20261110120200_service_collaboration.sql
-- -----------------------------------------------------------------------------

-- TenderMed Intelligence platform – service requests and collaboration
--
-- Service requests are coordinated between the healthcare organization
-- (operators: owner, admin, equipment_manager) and request-scoped external
-- collaborators (service_assignments), who see only the requests they are
-- assigned to. All state changes (status, appointments, completions,
-- replacement equipment) run through SECURITY DEFINER functions that check
-- the actor explicitly; clients have no write privilege on those columns.
--
-- Status flow:
--   novo → v_usklajevanju → termin_potrjen → v_izvedbi → caka_na_potrditev → zakljuceno
--   any open status → preklicano (only without an active completion record)

-- ---------------------------------------------------------------------------
-- service_requests
-- ---------------------------------------------------------------------------

create table public.service_requests (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  reference_number integer not null,
  equipment_id uuid not null,
  plan_id uuid,
  request_type text not null,
  title text not null,
  description text,
  priority text not null default 'normal',
  status text not null default 'novo',
  replacement_status text not null default 'not_needed',
  scheduled_start timestamptz,
  scheduled_end timestamptz,
  cancel_reason text,
  closed_at timestamptz,
  version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by uuid references public.profiles (id) on delete set null,
  updated_by uuid references public.profiles (id) on delete set null,
  unique (organization_id, id),
  unique (organization_id, reference_number),
  foreign key (organization_id, equipment_id) references public.equipment (organization_id, id),
  foreign key (organization_id, plan_id) references public.maintenance_plans (organization_id, id),
  constraint service_requests_type_chk check (request_type in (
    'preventive_maintenance', 'inspection', 'calibration', 'repair', 'other')),
  constraint service_requests_title_chk check (title = btrim(title) and char_length(title) between 3 and 160),
  constraint service_requests_description_chk check (description is null or char_length(description) <= 4000),
  constraint service_requests_priority_chk check (priority in ('normal', 'urgent')),
  constraint service_requests_status_chk check (status in (
    'novo', 'v_usklajevanju', 'termin_potrjen', 'v_izvedbi', 'caka_na_potrditev', 'zakljuceno', 'preklicano')),
  constraint service_requests_replacement_chk check (replacement_status in (
    'not_needed', 'requested', 'arranged', 'delivered', 'returned')),
  constraint service_requests_schedule_chk check (
    (scheduled_start is null and scheduled_end is null)
    or (scheduled_start is not null and scheduled_end > scheduled_start)),
  constraint service_requests_closed_chk check ((status in ('zakljuceno', 'preklicano')) = (closed_at is not null)),
  constraint service_requests_cancel_chk check (
    (status = 'preklicano') = (cancel_reason is not null)
    and (cancel_reason is null or char_length(cancel_reason) between 3 and 1000))
);

create index service_requests_org_status_idx on public.service_requests (organization_id, status);
create index service_requests_equipment_idx on public.service_requests (organization_id, equipment_id);

-- ---------------------------------------------------------------------------
-- service_assignments (request-scoped external collaborators)
-- ---------------------------------------------------------------------------

create table public.service_assignments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  service_request_id uuid not null,
  assignee_user_id uuid not null references public.profiles (id) on delete cascade,
  assigned_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  revoked_at timestamptz,
  revoked_by uuid references public.profiles (id) on delete set null,
  foreign key (organization_id, service_request_id)
    references public.service_requests (organization_id, id) on delete cascade
);

create unique index service_assignments_active_uq on public.service_assignments (service_request_id, assignee_user_id)
  where revoked_at is null;
create index service_assignments_user_idx on public.service_assignments (assignee_user_id) where revoked_at is null;

alter table public.invitations
  add constraint invitations_service_request_fk foreign key (organization_id, service_request_id)
  references public.service_requests (organization_id, id) on delete cascade;

-- ---------------------------------------------------------------------------
-- Access helpers (definer: they read rows the caller may not see directly)
-- ---------------------------------------------------------------------------

create function private.is_request_assignee(p_request uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.service_assignments a
    where a.service_request_id = p_request and a.assignee_user_id = auth.uid() and a.revoked_at is null)
$$;

create function private.can_view_request(p_org uuid, p_request uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.is_org_member(p_org) or private.is_request_assignee(p_request)
$$;

-- Profile visibility across a service collaboration:
--   an active assignee sees members of the request's organization and the
--   other active assignees of the same request;
--   members see everyone who has been assigned in their organization.
create function private.shares_request_with(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.service_assignments mine
    where mine.assignee_user_id = auth.uid() and mine.revoked_at is null
      and (
        exists (select 1 from public.organization_memberships m
                where m.organization_id = mine.organization_id and m.user_id = p_user)
        or exists (select 1 from public.service_assignments other
                   where other.service_request_id = mine.service_request_id
                     and other.assignee_user_id = p_user and other.revoked_at is null)))
  or exists (
    select 1 from public.service_assignments theirs
    join public.organization_memberships m on m.organization_id = theirs.organization_id and m.user_id = auth.uid()
    where theirs.assignee_user_id = p_user)
$$;

revoke all on function private.is_request_assignee(uuid), private.can_view_request(uuid, uuid),
  private.shares_request_with(uuid) from public;
grant execute on function private.is_request_assignee(uuid), private.can_view_request(uuid, uuid),
  private.shares_request_with(uuid) to authenticated, service_role;

drop policy profiles_select on public.profiles;
create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or private.shares_org_with(id) or private.shares_request_with(id));

-- ---------------------------------------------------------------------------
-- appointment proposals, messages, completion records, events
-- ---------------------------------------------------------------------------

create table public.appointment_proposals (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  service_request_id uuid not null,
  proposed_by uuid references public.profiles (id) on delete set null,
  proposed_as text not null,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  note text,
  status text not null default 'proposed',
  decided_by uuid references public.profiles (id) on delete set null,
  decided_at timestamptz,
  decision_note text,
  created_at timestamptz not null default now(),
  foreign key (organization_id, service_request_id)
    references public.service_requests (organization_id, id) on delete cascade,
  constraint appointment_proposals_time_chk check (ends_at > starts_at and ends_at <= starts_at + interval '14 days'),
  constraint appointment_proposals_as_chk check (proposed_as in ('member', 'assignee')),
  constraint appointment_proposals_note_chk check (
    coalesce(char_length(note), 0) <= 1000 and coalesce(char_length(decision_note), 0) <= 1000),
  constraint appointment_proposals_status_chk check (status in ('proposed', 'accepted', 'declined', 'withdrawn', 'superseded'))
);

create index appointment_proposals_request_idx on public.appointment_proposals (service_request_id, created_at);

create table public.service_messages (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  service_request_id uuid not null,
  author_id uuid references public.profiles (id) on delete set null,
  visibility text not null,
  body text not null,
  created_at timestamptz not null default now(),
  foreign key (organization_id, service_request_id)
    references public.service_requests (organization_id, id) on delete cascade,
  constraint service_messages_visibility_chk check (visibility in ('shared', 'internal')),
  constraint service_messages_body_chk check (char_length(btrim(body)) between 1 and 4000)
);

create index service_messages_request_idx on public.service_messages (service_request_id, created_at);

create table public.completion_records (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  service_request_id uuid not null,
  equipment_id uuid not null,
  plan_id uuid,
  completed_on date not null,
  outcome text not null,
  summary text not null,
  recorded_by uuid references public.profiles (id) on delete set null,
  recorded_as text not null,
  acknowledgment_status text not null,
  acknowledged_by uuid references public.profiles (id) on delete set null,
  acknowledged_at timestamptz,
  acknowledgment_note text,
  voided_at timestamptz,
  voided_by uuid references public.profiles (id) on delete set null,
  void_reason text,
  replaces_id uuid,
  created_at timestamptz not null default now(),
  unique (organization_id, id),
  foreign key (organization_id, service_request_id)
    references public.service_requests (organization_id, id) on delete cascade,
  foreign key (organization_id, equipment_id) references public.equipment (organization_id, id),
  foreign key (organization_id, plan_id) references public.maintenance_plans (organization_id, id),
  foreign key (organization_id, replaces_id) references public.completion_records (organization_id, id),
  constraint completion_records_outcome_chk check (outcome in ('completed', 'completed_with_findings', 'not_completed')),
  constraint completion_records_summary_chk check (char_length(btrim(summary)) between 3 and 4000),
  constraint completion_records_as_chk check (recorded_as in ('member', 'assignee')),
  constraint completion_records_ack_chk check (acknowledgment_status in ('not_required', 'pending', 'acknowledged', 'rejected')),
  constraint completion_records_ack_note_chk check (acknowledgment_note is null or char_length(acknowledgment_note) <= 1000),
  constraint completion_records_void_chk check (
    (voided_at is null) = (void_reason is null)
    and (void_reason is null or char_length(void_reason) between 3 and 1000))
);

create index completion_records_plan_idx on public.completion_records (plan_id) where voided_at is null;
create index completion_records_request_idx on public.completion_records (service_request_id);

-- Shared timeline of a request, visible to members and assignees.
create table public.service_events (
  id bigint generated always as identity primary key,
  organization_id uuid not null,
  service_request_id uuid not null,
  actor_user_id uuid references public.profiles (id) on delete set null,
  event_type text not null,
  from_status text,
  to_status text,
  detail text,
  created_at timestamptz not null default now(),
  foreign key (organization_id, service_request_id)
    references public.service_requests (organization_id, id) on delete cascade
);

create index service_events_request_idx on public.service_events (service_request_id, id);

-- ---------------------------------------------------------------------------
-- Triggers
-- ---------------------------------------------------------------------------

create function private.log_service_event(
  p_org uuid,
  p_request uuid,
  p_type text,
  p_from text default null,
  p_to text default null,
  p_detail text default null
)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.service_events (organization_id, service_request_id, actor_user_id, event_type, from_status, to_status, detail)
  values (p_org, p_request, auth.uid(), p_type, p_from, p_to, p_detail)
$$;

revoke all on function private.log_service_event(uuid, uuid, text, text, text, text) from public;

-- Insert defaults and rules for direct client writes. Status, schedule,
-- replacement and closing columns are not granted to clients at all; this
-- trigger additionally pins them on insert.
create function private.service_request_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_plan_equipment uuid;
  v_plan_status text;
  v_equipment_status text;
begin
  if tg_op = 'INSERT' then
    if current_user = 'authenticated' then
      new.status := 'novo';
      new.scheduled_start := null;
      new.scheduled_end := null;
      new.cancel_reason := null;
      new.closed_at := null;
      if new.replacement_status not in ('not_needed', 'requested') then
        raise exception 'TM_TRANSITION_NOT_ALLOWED' using errcode = 'P0001';
      end if;
      select e.status into v_equipment_status from public.equipment e
      where e.organization_id = new.organization_id and e.id = new.equipment_id;
      if v_equipment_status = 'archived' then
        raise exception 'TM_EQUIPMENT_ARCHIVED' using errcode = 'P0001';
      end if;
    end if;
    perform pg_advisory_xact_lock(hashtextextended(new.organization_id::text, 7001));
    select coalesce(max(r.reference_number), 0) + 1 into new.reference_number
    from public.service_requests r where r.organization_id = new.organization_id;
  elsif current_user = 'authenticated' and old.status in ('zakljuceno', 'preklicano') then
    raise exception 'TM_REQUEST_CLOSED' using errcode = 'P0001';
  end if;

  if new.plan_id is not null and (tg_op = 'INSERT' or new.plan_id is distinct from old.plan_id
                                  or new.equipment_id is distinct from old.equipment_id) then
    select p.equipment_id, p.status into v_plan_equipment, v_plan_status
    from public.maintenance_plans p where p.organization_id = new.organization_id and p.id = new.plan_id;
    if v_plan_equipment is distinct from new.equipment_id or v_plan_status <> 'active' then
      raise exception 'TM_PLAN_MISMATCH' using errcode = 'P0001';
    end if;
  end if;
  if tg_op = 'UPDATE' and new.equipment_id is distinct from old.equipment_id then
    raise exception 'TM_TRANSITION_NOT_ALLOWED' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create function private.service_request_created()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.log_service_event(new.organization_id, new.id, 'created', null, new.status);
  return new;
end;
$$;

create trigger service_requests_org_immutable before update on public.service_requests
  for each row execute function private.prevent_organization_change();
create trigger service_requests_rules before insert or update on public.service_requests
  for each row execute function private.service_request_rules();
create trigger service_requests_stamp before insert or update on public.service_requests
  for each row execute function private.stamp_row();
create trigger service_requests_created after insert on public.service_requests
  for each row execute function private.service_request_created();

-- Assignments: clients may only revoke (owner/admin, enforced by RLS).
-- Invoker, so that current_user identifies direct client statements.
create function private.service_assignment_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user = 'authenticated' then
    if old.revoked_at is not null or new.revoked_at is null then
      raise exception 'TM_INVITATION_CLOSED' using errcode = 'P0001';
    end if;
    new.revoked_at := now();
    new.revoked_by := auth.uid();
  end if;
  return new;
end;
$$;

create function private.service_assignment_log()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    perform private.log_service_event(new.organization_id, new.service_request_id, 'assignee_added', null, null,
                                      new.assignee_user_id::text);
  elsif old.revoked_at is null and new.revoked_at is not null then
    perform private.log_service_event(new.organization_id, new.service_request_id, 'assignee_revoked', null, null,
                                      new.assignee_user_id::text);
  end if;
  return new;
end;
$$;

create trigger service_assignments_guard before update on public.service_assignments
  for each row execute function private.service_assignment_guard();
create trigger service_assignments_org_immutable before update on public.service_assignments
  for each row execute function private.prevent_organization_change();
create trigger service_assignments_log after insert or update on public.service_assignments
  for each row execute function private.service_assignment_log();

-- Assignment invitations only for open requests.
create function private.check_assignment_invitation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.kind = 'service_assignment' and exists (
       select 1 from public.service_requests r
       where r.organization_id = new.organization_id and r.id = new.service_request_id
         and r.status in ('zakljuceno', 'preklicano')) then
    raise exception 'TM_REQUEST_CLOSED' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create trigger invitations_assignment_check before insert on public.invitations
  for each row execute function private.check_assignment_invitation();

-- Replaces the placeholder from the foundation migration.
create or replace function private.accept_service_assignment(p_org uuid, p_request uuid, p_user uuid, p_assigned_by uuid)
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_status text;
begin
  select r.status into v_status from public.service_requests r
  where r.organization_id = p_org and r.id = p_request for update;
  if v_status is null then
    raise exception 'TM_NOT_FOUND' using errcode = 'P0001';
  end if;
  if v_status in ('zakljuceno', 'preklicano') then
    raise exception 'TM_REQUEST_CLOSED' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.service_assignments a
                 where a.service_request_id = p_request and a.assignee_user_id = p_user and a.revoked_at is null) then
    insert into public.service_assignments (organization_id, service_request_id, assignee_user_id, assigned_by)
    values (p_org, p_request, p_user, p_assigned_by);
  end if;
end;
$$;

-- Messages: author and time are always set by the database.
create function private.service_message_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.author_id := auth.uid();
  new.created_at := now();
  new.body := btrim(new.body);
  return new;
end;
$$;

create trigger service_messages_rules before insert on public.service_messages
  for each row execute function private.service_message_rules();

-- ---------------------------------------------------------------------------
-- Plan dates from completion records (replaces the Phase 2 stub)
-- ---------------------------------------------------------------------------

create or replace function private.plan_completion_dates(p_plan uuid)
returns date[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(c.completed_on order by c.completed_on), '{}'::date[])
  from public.completion_records c
  where c.plan_id = p_plan
    and c.voided_at is null
    and c.acknowledgment_status in ('not_required', 'acknowledged')
    and c.outcome <> 'not_completed'
$$;

create function private.refresh_plan(p_plan uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  -- The derive trigger recomputes next_due_date / last_completed_on.
  update public.maintenance_plans p set last_completed_on = p.last_completed_on where p.id = p_plan
$$;

revoke all on function private.refresh_plan(uuid) from public;

-- ---------------------------------------------------------------------------
-- State-changing functions
-- ---------------------------------------------------------------------------

-- Locks the request after checking that the caller may see it. Unknown and
-- inaccessible requests raise the same error.
create function private.lock_request(p_request uuid)
returns public.service_requests
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.service_requests;
begin
  if auth.uid() is null then
    raise exception 'TM_NOT_AUTHENTICATED' using errcode = 'P0001';
  end if;
  select * into r from public.service_requests s where s.id = p_request for update;
  if not found or not private.can_view_request(r.organization_id, r.id) then
    raise exception 'TM_NOT_FOUND' using errcode = 'P0001';
  end if;
  return r;
end;
$$;

create function private.is_request_operator(p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.has_org_role(p_org, array['owner', 'admin', 'equipment_manager'])
$$;

revoke all on function private.is_request_operator(uuid) from public;
revoke all on function private.lock_request(uuid) from public;

create function private.has_active_completion(p_request uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.completion_records c
                 where c.service_request_id = p_request and c.voided_at is null and c.outcome <> 'not_completed'
                   and c.acknowledgment_status in ('not_required', 'pending', 'acknowledged'))
$$;

create function private.has_effective_completion(p_request uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.completion_records c
                 where c.service_request_id = p_request and c.voided_at is null and c.outcome <> 'not_completed'
                   and c.acknowledgment_status in ('not_required', 'acknowledged'))
$$;

revoke all on function private.has_active_completion(uuid), private.has_effective_completion(uuid) from public;

create function public.transition_service_request(p_request uuid, p_version integer, p_to text, p_note text default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v public.service_requests;
  v_operator boolean;
  v_assignee boolean;
  v_allowed boolean := false;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_version integer;
begin
  v := private.lock_request(p_request);
  v_operator := private.is_request_operator(v.organization_id);
  v_assignee := private.is_request_assignee(v.id);
  if v.version <> p_version then
    raise exception 'TM_VERSION_CONFLICT' using errcode = 'P0001';
  end if;
  if v.status in ('zakljuceno', 'preklicano') then
    raise exception 'TM_REQUEST_CLOSED' using errcode = 'P0001';
  end if;

  if p_to = 'preklicano' then
    v_allowed := v_operator;
    if v_allowed and v_note is null then
      raise exception 'TM_REASON_REQUIRED' using errcode = 'P0001';
    end if;
    if v_allowed and private.has_active_completion(p_request) then
      raise exception 'TM_REQUEST_HAS_COMPLETION' using errcode = 'P0001';
    end if;
  elsif p_to = 'v_usklajevanju' then
    v_allowed := (v_operator and v.status in ('novo', 'termin_potrjen', 'v_izvedbi'))
              or (v_assignee and v.status in ('termin_potrjen', 'v_izvedbi'));
  elsif p_to = 'v_izvedbi' then
    v_allowed := (v_operator or v_assignee) and v.status = 'termin_potrjen';
  elsif p_to = 'zakljuceno' then
    v_allowed := v_operator and v.status in ('v_izvedbi', 'caka_na_potrditev');
    if v_allowed and not private.has_effective_completion(p_request) then
      raise exception 'TM_COMPLETION_REQUIRED' using errcode = 'P0001';
    end if;
    if v_allowed and exists (select 1 from public.completion_records c
                             where c.service_request_id = p_request and c.voided_at is null
                               and c.acknowledgment_status = 'pending') then
      raise exception 'TM_COMPLETION_REQUIRED' using errcode = 'P0001';
    end if;
    if v_allowed and v.replacement_status in ('requested', 'arranged', 'delivered') then
      raise exception 'TM_REPLACEMENT_OPEN' using errcode = 'P0001';
    end if;
  end if;

  if not v_allowed then
    raise exception 'TM_TRANSITION_NOT_ALLOWED' using errcode = 'P0001';
  end if;

  if p_to = 'v_usklajevanju' and v.status in ('termin_potrjen', 'v_izvedbi') then
    update public.appointment_proposals a set status = 'superseded'
    where a.service_request_id = p_request and a.status = 'accepted';
  end if;
  if p_to = 'preklicano' then
    update public.appointment_proposals a set status = 'withdrawn', decided_at = now(), decided_by = auth.uid()
    where a.service_request_id = p_request and a.status = 'proposed';
  end if;

  update public.service_requests s set
    status = p_to,
    scheduled_start = case when p_to = 'v_usklajevanju' then null else s.scheduled_start end,
    scheduled_end = case when p_to = 'v_usklajevanju' then null else s.scheduled_end end,
    cancel_reason = case when p_to = 'preklicano' then v_note else null end,
    closed_at = case when p_to in ('zakljuceno', 'preklicano') then now() else null end
  where s.id = p_request
  returning s.version into v_version;

  perform private.log_service_event(v.organization_id, p_request, 'status_changed', v.status, p_to,
                                    case when p_to = 'preklicano' then 'cancelled' end);
  return v_version;
end;
$$;

create function public.propose_appointment(p_request uuid, p_starts timestamptz, p_ends timestamptz, p_note text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v public.service_requests;
  v_operator boolean;
  v_assignee boolean;
  v_id uuid;
begin
  v := private.lock_request(p_request);
  v_operator := private.is_request_operator(v.organization_id);
  v_assignee := private.is_request_assignee(v.id);
  if not (v_operator or v_assignee) then
    raise exception 'TM_FORBIDDEN' using errcode = 'P0001';
  end if;
  if v.status not in ('novo', 'v_usklajevanju') then
    raise exception 'TM_TRANSITION_NOT_ALLOWED' using errcode = 'P0001';
  end if;
  if p_starts is null or p_ends is null or p_starts <= now() or p_ends <= p_starts
     or p_ends > p_starts + interval '14 days' then
    raise exception 'TM_APPOINTMENT_INVALID' using errcode = 'P0001';
  end if;

  insert into public.appointment_proposals (organization_id, service_request_id, proposed_by, proposed_as, starts_at, ends_at, note)
  values (v.organization_id, p_request, auth.uid(), case when v_operator then 'member' else 'assignee' end,
          p_starts, p_ends, nullif(btrim(coalesce(p_note, '')), ''))
  returning id into v_id;

  if v.status = 'novo' then
    update public.service_requests s set status = 'v_usklajevanju' where s.id = p_request;
    perform private.log_service_event(v.organization_id, p_request, 'status_changed', 'novo', 'v_usklajevanju');
  end if;
  perform private.log_service_event(v.organization_id, p_request, 'appointment_proposed', null, null, v_id::text);
  return v_id;
end;
$$;

-- p_action: accept | decline | withdraw. Acceptance by the other side: an
-- operator may accept any proposal by someone else; an assignee may accept
-- proposals made by the organization.
create function public.respond_appointment(p_proposal uuid, p_action text, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_proposal public.appointment_proposals;
  v public.service_requests;
  v_operator boolean;
  v_assignee boolean;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
begin
  select * into v_proposal from public.appointment_proposals a where a.id = p_proposal;
  if not found then
    raise exception 'TM_NOT_FOUND' using errcode = 'P0001';
  end if;
  v := private.lock_request(v_proposal.service_request_id);
  v_operator := private.is_request_operator(v.organization_id);
  v_assignee := private.is_request_assignee(v.id);
  select * into v_proposal from public.appointment_proposals a where a.id = p_proposal for update;

  if v_proposal.status <> 'proposed' then
    raise exception 'TM_PROPOSAL_CLOSED' using errcode = 'P0001';
  end if;
  if v.status not in ('novo', 'v_usklajevanju') then
    raise exception 'TM_TRANSITION_NOT_ALLOWED' using errcode = 'P0001';
  end if;

  if p_action = 'withdraw' then
    if v_proposal.proposed_by is distinct from auth.uid() then
      raise exception 'TM_FORBIDDEN' using errcode = 'P0001';
    end if;
    update public.appointment_proposals a set status = 'withdrawn', decided_by = auth.uid(), decided_at = now(),
      decision_note = v_note where a.id = p_proposal;
    perform private.log_service_event(v.organization_id, v.id, 'appointment_withdrawn', null, null, p_proposal::text);
    return;
  end if;

  if p_action not in ('accept', 'decline') then
    raise exception 'TM_TRANSITION_NOT_ALLOWED' using errcode = 'P0001';
  end if;
  if v_proposal.proposed_by = auth.uid()
     or not (v_operator or (v_assignee and v_proposal.proposed_as = 'member')) then
    raise exception 'TM_FORBIDDEN' using errcode = 'P0001';
  end if;

  if p_action = 'decline' then
    update public.appointment_proposals a set status = 'declined', decided_by = auth.uid(), decided_at = now(),
      decision_note = v_note where a.id = p_proposal;
    perform private.log_service_event(v.organization_id, v.id, 'appointment_declined', null, null, p_proposal::text);
    return;
  end if;

  if v_proposal.starts_at <= now() then
    raise exception 'TM_PROPOSAL_IN_PAST' using errcode = 'P0001';
  end if;
  update public.appointment_proposals a set status = 'accepted', decided_by = auth.uid(), decided_at = now(),
    decision_note = v_note where a.id = p_proposal;
  update public.appointment_proposals a set status = 'superseded'
  where a.service_request_id = v.id and a.status = 'proposed';
  update public.service_requests s set status = 'termin_potrjen',
    scheduled_start = v_proposal.starts_at, scheduled_end = v_proposal.ends_at
  where s.id = v.id;
  perform private.log_service_event(v.organization_id, v.id, 'appointment_accepted', null, null, p_proposal::text);
  perform private.log_service_event(v.organization_id, v.id, 'status_changed', v.status, 'termin_potrjen');
end;
$$;

create function public.record_completion(
  p_request uuid,
  p_completed_on date,
  p_outcome text,
  p_summary text,
  p_replaces uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v public.service_requests;
  v_operator boolean;
  v_assignee boolean;
  v_require_ack boolean;
  v_ack text;
  v_to text;
  v_id uuid;
begin
  v := private.lock_request(p_request);
  v_operator := private.is_request_operator(v.organization_id);
  v_assignee := private.is_request_assignee(v.id);
  if not (v_operator or v_assignee) then
    raise exception 'TM_FORBIDDEN' using errcode = 'P0001';
  end if;
  if not ((v_operator and v.status in ('novo', 'v_usklajevanju', 'termin_potrjen', 'v_izvedbi'))
          or (v_assignee and v.status in ('termin_potrjen', 'v_izvedbi'))) then
    raise exception 'TM_TRANSITION_NOT_ALLOWED' using errcode = 'P0001';
  end if;
  if private.has_active_completion(p_request) then
    raise exception 'TM_COMPLETION_EXISTS' using errcode = 'P0001';
  end if;
  if p_completed_on is null or p_completed_on > (now() at time zone 'Europe/Ljubljana')::date
     or p_completed_on < date '2000-01-01' then
    raise exception 'TM_COMPLETION_DATE_INVALID' using errcode = 'P0001';
  end if;
  if p_replaces is not null and not exists (
       select 1 from public.completion_records c
       where c.id = p_replaces and c.service_request_id = p_request and c.voided_at is not null) then
    raise exception 'TM_INVALID_REPLACEMENT' using errcode = 'P0001';
  end if;

  select o.require_completion_acknowledgment into v_require_ack
  from public.organizations o where o.id = v.organization_id;
  if not v_operator and v_require_ack then
    v_ack := 'pending';
    v_to := 'caka_na_potrditev';
  else
    v_ack := 'not_required';
    v_to := 'v_izvedbi';
  end if;

  insert into public.completion_records (organization_id, service_request_id, equipment_id, plan_id, completed_on,
    outcome, summary, recorded_by, recorded_as, acknowledgment_status, replaces_id)
  values (v.organization_id, p_request, v.equipment_id, v.plan_id, p_completed_on, p_outcome, btrim(p_summary),
    auth.uid(), case when v_operator then 'member' else 'assignee' end, v_ack, p_replaces)
  returning id into v_id;

  if v.status <> v_to then
    update public.service_requests s set status = v_to where s.id = p_request;
    perform private.log_service_event(v.organization_id, p_request, 'status_changed', v.status, v_to);
  end if;
  perform private.log_service_event(v.organization_id, p_request, 'completion_recorded', null, null, v_id::text);
  if v.plan_id is not null and v_ack = 'not_required' then
    perform private.refresh_plan(v.plan_id);
  end if;
  return v_id;
end;
$$;

create function public.acknowledge_completion(p_completion uuid, p_accept boolean, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_completion public.completion_records;
  v public.service_requests;
  v_operator boolean;
  v_assignee boolean;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_to text;
begin
  select * into v_completion from public.completion_records c where c.id = p_completion;
  if not found then
    raise exception 'TM_NOT_FOUND' using errcode = 'P0001';
  end if;
  v := private.lock_request(v_completion.service_request_id);
  v_operator := private.is_request_operator(v.organization_id);
  v_assignee := private.is_request_assignee(v.id);
  if not v_operator then
    raise exception 'TM_FORBIDDEN' using errcode = 'P0001';
  end if;
  select * into v_completion from public.completion_records c where c.id = p_completion for update;
  if v_completion.acknowledgment_status <> 'pending' or v_completion.voided_at is not null then
    raise exception 'TM_COMPLETION_NOT_PENDING' using errcode = 'P0001';
  end if;
  if not p_accept and v_note is null then
    raise exception 'TM_REASON_REQUIRED' using errcode = 'P0001';
  end if;

  update public.completion_records c set
    acknowledgment_status = case when p_accept then 'acknowledged' else 'rejected' end,
    acknowledged_by = auth.uid(), acknowledged_at = now(), acknowledgment_note = v_note
  where c.id = p_completion;

  v_to := case
    when p_accept and v_completion.outcome <> 'not_completed' and v.replacement_status in ('not_needed', 'returned')
      then 'zakljuceno'
    else 'v_izvedbi'
  end;
  update public.service_requests s set status = v_to,
    closed_at = case when v_to = 'zakljuceno' then now() else null end
  where s.id = v.id;

  perform private.log_service_event(v.organization_id, v.id,
    case when p_accept then 'completion_acknowledged' else 'completion_rejected' end, null, null, p_completion::text);
  if v.status <> v_to then
    perform private.log_service_event(v.organization_id, v.id, 'status_changed', v.status, v_to);
  end if;
  if p_accept and v_completion.plan_id is not null then
    perform private.refresh_plan(v_completion.plan_id);
  end if;
end;
$$;

-- Voiding keeps the record (correction history). A corrected record can be
-- entered with record_completion(..., p_replaces => voided id).
create function public.void_completion(p_completion uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_completion public.completion_records;
  v public.service_requests;
  v_operator boolean;
  v_assignee boolean;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  select * into v_completion from public.completion_records c where c.id = p_completion;
  if not found then
    raise exception 'TM_NOT_FOUND' using errcode = 'P0001';
  end if;
  v := private.lock_request(v_completion.service_request_id);
  v_operator := private.is_request_operator(v.organization_id);
  v_assignee := private.is_request_assignee(v.id);
  if not private.has_org_role(v.organization_id, array['owner', 'admin']) then
    raise exception 'TM_FORBIDDEN' using errcode = 'P0001';
  end if;
  if v_reason is null or char_length(v_reason) < 3 then
    raise exception 'TM_REASON_REQUIRED' using errcode = 'P0001';
  end if;
  select * into v_completion from public.completion_records c where c.id = p_completion for update;
  if v_completion.voided_at is not null then
    raise exception 'TM_ALREADY_VOIDED' using errcode = 'P0001';
  end if;

  update public.completion_records c set voided_at = now(), voided_by = auth.uid(), void_reason = v_reason
  where c.id = p_completion;
  if v.status in ('zakljuceno', 'caka_na_potrditev') then
    update public.service_requests s set status = 'v_izvedbi', closed_at = null where s.id = v.id;
    perform private.log_service_event(v.organization_id, v.id, 'status_changed', v.status, 'v_izvedbi');
  end if;
  perform private.log_service_event(v.organization_id, v.id, 'completion_voided', null, null, p_completion::text);
  if v_completion.plan_id is not null then
    perform private.refresh_plan(v_completion.plan_id);
  end if;
end;
$$;

create function public.set_replacement_status(p_request uuid, p_version integer, p_status text)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v public.service_requests;
  v_operator boolean;
  v_assignee boolean;
  v_version integer;
begin
  v := private.lock_request(p_request);
  v_operator := private.is_request_operator(v.organization_id);
  v_assignee := private.is_request_assignee(v.id);
  if not (v_operator or v_assignee) then
    raise exception 'TM_FORBIDDEN' using errcode = 'P0001';
  end if;
  if v.version <> p_version then
    raise exception 'TM_VERSION_CONFLICT' using errcode = 'P0001';
  end if;
  if v.status in ('zakljuceno', 'preklicano') then
    raise exception 'TM_REQUEST_CLOSED' using errcode = 'P0001';
  end if;
  if not (
    (v.replacement_status = 'not_needed' and p_status = 'requested')
    or (v.replacement_status = 'requested' and p_status in ('arranged', 'not_needed'))
    or (v.replacement_status = 'arranged' and p_status in ('delivered', 'not_needed'))
    or (v.replacement_status = 'delivered' and p_status = 'returned')) then
    raise exception 'TM_TRANSITION_NOT_ALLOWED' using errcode = 'P0001';
  end if;
  update public.service_requests s set replacement_status = p_status where s.id = p_request
  returning s.version into v_version;
  perform private.log_service_event(v.organization_id, p_request, 'replacement_changed', v.replacement_status, p_status);
  return v_version;
end;
$$;

-- Technician area: requests assigned to the caller with the details they
-- need (assignees cannot read the organization or equipment tables).
create function public.my_service_assignments()
returns table (
  service_request_id uuid,
  organization_id uuid,
  organization_name text,
  reference_number integer,
  title text,
  request_type text,
  priority text,
  status text,
  scheduled_start timestamptz,
  scheduled_end timestamptz,
  equipment_name text,
  manufacturer_name text,
  model text,
  serial_number text,
  location_name text,
  assigned_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select r.id, r.organization_id, o.name, r.reference_number, r.title, r.request_type, r.priority, r.status,
    r.scheduled_start, r.scheduled_end, e.name, e.manufacturer_name, e.model, e.serial_number, l.name, a.created_at
  from public.service_assignments a
  join public.service_requests r on r.id = a.service_request_id and r.organization_id = a.organization_id
  join public.organizations o on o.id = r.organization_id
  join public.equipment e on e.organization_id = r.organization_id and e.id = r.equipment_id
  left join public.locations l on l.organization_id = e.organization_id and l.id = e.location_id
  where a.assignee_user_id = auth.uid() and a.revoked_at is null
  order by (r.status in ('zakljuceno', 'preklicano')), r.scheduled_start nulls last, r.created_at desc
$$;

-- Request header for members and assignees.
create function public.service_request_brief(p_request uuid)
returns table (
  organization_name text,
  equipment_name text,
  equipment_category text,
  asset_tag text,
  manufacturer_name text,
  model text,
  serial_number text,
  location_name text,
  require_completion_acknowledgment boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select o.name, e.name, e.category, e.asset_tag, e.manufacturer_name, e.model, e.serial_number, l.name,
    o.require_completion_acknowledgment
  from public.service_requests r
  join public.organizations o on o.id = r.organization_id
  join public.equipment e on e.organization_id = r.organization_id and e.id = r.equipment_id
  left join public.locations l on l.organization_id = e.organization_id and l.id = e.location_id
  where r.id = p_request and private.can_view_request(r.organization_id, r.id)
$$;

revoke all on function
  public.transition_service_request(uuid, integer, text, text),
  public.propose_appointment(uuid, timestamptz, timestamptz, text),
  public.respond_appointment(uuid, text, text),
  public.record_completion(uuid, date, text, text, uuid),
  public.acknowledge_completion(uuid, boolean, text),
  public.void_completion(uuid, text),
  public.set_replacement_status(uuid, integer, text),
  public.my_service_assignments(),
  public.service_request_brief(uuid)
  from public, anon;
grant execute on function
  public.transition_service_request(uuid, integer, text, text),
  public.propose_appointment(uuid, timestamptz, timestamptz, text),
  public.respond_appointment(uuid, text, text),
  public.record_completion(uuid, date, text, text, uuid),
  public.acknowledge_completion(uuid, boolean, text),
  public.void_completion(uuid, text),
  public.set_replacement_status(uuid, integer, text),
  public.my_service_assignments(),
  public.service_request_brief(uuid)
  to authenticated;

-- ---------------------------------------------------------------------------
-- Audit
-- ---------------------------------------------------------------------------

create trigger service_requests_audit after insert or update on public.service_requests
  for each row execute function private.audit_row();
create trigger service_assignments_audit after insert or update on public.service_assignments
  for each row execute function private.audit_row();
create trigger completion_records_audit after insert or update on public.completion_records
  for each row execute function private.audit_row();

-- ---------------------------------------------------------------------------
-- RLS and privileges
-- ---------------------------------------------------------------------------

alter table public.service_requests enable row level security;
alter table public.service_assignments enable row level security;
alter table public.appointment_proposals enable row level security;
alter table public.service_messages enable row level security;
alter table public.completion_records enable row level security;
alter table public.service_events enable row level security;

revoke all on table public.service_requests, public.service_assignments, public.appointment_proposals,
  public.service_messages, public.completion_records, public.service_events from public, anon, authenticated;

grant select,
  insert (organization_id, equipment_id, plan_id, request_type, title, description, priority, replacement_status),
  update (title, description, priority)
  on table public.service_requests to authenticated;
grant select, update (revoked_at) on table public.service_assignments to authenticated;
grant select on table public.appointment_proposals, public.completion_records, public.service_events to authenticated;
grant select, insert (organization_id, service_request_id, visibility, body) on table public.service_messages to authenticated;

grant all on table public.service_requests, public.service_assignments, public.appointment_proposals,
  public.service_messages, public.completion_records, public.service_events to service_role;

create policy service_requests_select on public.service_requests for select to authenticated
  using (private.can_view_request(organization_id, id));
create policy service_requests_insert on public.service_requests for insert to authenticated
  with check (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']));
create policy service_requests_update on public.service_requests for update to authenticated
  using (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']))
  with check (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']));

create policy service_assignments_select on public.service_assignments for select to authenticated
  using (private.is_org_member(organization_id) or assignee_user_id = auth.uid());
create policy service_assignments_revoke on public.service_assignments for update to authenticated
  using (private.has_org_role(organization_id, array['owner', 'admin']))
  with check (private.has_org_role(organization_id, array['owner', 'admin']));

create policy appointment_proposals_select on public.appointment_proposals for select to authenticated
  using (private.can_view_request(organization_id, service_request_id));
create policy completion_records_select on public.completion_records for select to authenticated
  using (private.can_view_request(organization_id, service_request_id));
create policy service_events_select on public.service_events for select to authenticated
  using (private.can_view_request(organization_id, service_request_id));

create policy service_messages_select on public.service_messages for select to authenticated
  using (
    (visibility = 'internal' and private.is_org_member(organization_id))
    or (visibility = 'shared' and private.can_view_request(organization_id, service_request_id)));
create policy service_messages_insert on public.service_messages for insert to authenticated
  with check (
    private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager'])
    or (visibility = 'shared' and private.is_request_assignee(service_request_id)));

-- -----------------------------------------------------------------------------
-- 20261110120300_documents.sql
-- -----------------------------------------------------------------------------

-- TenderMed Intelligence platform – private documents
--
-- Files live in the private Storage bucket `documents` at the fixed path
-- `<organization_id>/<document_id>` (no user-controlled path segments).
-- Upload flow:
--   1. create_pending_document() checks the caller and creates a `pending` row;
--   2. the server issues a short-lived signed upload URL for that path;
--   3. the server verifies the uploaded object (size, magic bytes) with the
--      service role and calls finalize_document() → `ready` or `rejected`.
-- Downloads: the server checks the row through RLS and issues a 60-second
-- signed URL. Storage RLS additionally allows authenticated reads only for
-- objects whose `ready` document row the caller can read. Clients cannot
-- insert, update or delete objects directly.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'documents', 'documents', false, 20971520,
  array[
    'application/pdf', 'image/jpeg', 'image/png', 'image/webp',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
  ])
on conflict (id) do nothing;

create table public.documents (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  equipment_id uuid,
  service_request_id uuid,
  document_type text not null,
  title text not null,
  file_name text not null,
  mime_type text not null,
  size_bytes bigint not null,
  storage_path text not null unique,
  status text not null default 'pending',
  shared_with_assignees boolean not null default false,
  uploaded_as text not null,
  finalized_at timestamptz,
  archived_at timestamptz,
  version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by uuid references public.profiles (id) on delete set null,
  updated_by uuid references public.profiles (id) on delete set null,
  unique (organization_id, id),
  foreign key (organization_id, equipment_id) references public.equipment (organization_id, id),
  foreign key (organization_id, service_request_id) references public.service_requests (organization_id, id) on delete cascade,
  constraint documents_path_chk check (storage_path = organization_id::text || '/' || id::text),
  constraint documents_type_chk check (document_type in (
    'instructions_for_use', 'service_report', 'calibration_report', 'inspection_report', 'warranty_certificate',
    'acceptance_record', 'declaration_of_conformity', 'technical_datasheet', 'service_contract', 'other')),
  constraint documents_title_chk check (title = btrim(title) and char_length(title) between 2 and 160),
  constraint documents_file_name_chk check (
    char_length(file_name) between 1 and 200 and file_name !~ '[/\\[:cntrl:]]'),
  constraint documents_mime_chk check (mime_type in (
    'application/pdf', 'image/jpeg', 'image/png', 'image/webp',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')),
  constraint documents_size_chk check (size_bytes between 1 and 20971520),
  constraint documents_status_chk check (status in ('pending', 'ready', 'rejected')),
  constraint documents_finalized_chk check ((status = 'ready') = (finalized_at is not null)),
  constraint documents_uploaded_as_chk check (uploaded_as in ('member', 'assignee')),
  constraint documents_sharing_chk check (not shared_with_assignees or service_request_id is not null)
);

create index documents_equipment_idx on public.documents (organization_id, equipment_id) where status = 'ready';
create index documents_request_idx on public.documents (service_request_id) where status = 'ready';
create index documents_pending_idx on public.documents (created_at) where status = 'pending';

alter table public.maintenance_plans
  add constraint maintenance_plans_source_document_fk foreign key (organization_id, source_document_id)
  references public.documents (organization_id, id);

-- Clients may edit metadata of ready documents only.
create function private.document_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user = 'authenticated' and old.status <> 'ready' then
    raise exception 'TM_DOCUMENT_NOT_READY' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create trigger documents_org_immutable before update on public.documents
  for each row execute function private.prevent_organization_change();
create trigger documents_rules before update on public.documents
  for each row execute function private.document_rules();
create trigger documents_stamp before insert or update on public.documents
  for each row execute function private.stamp_row();
create trigger documents_audit after insert or update on public.documents
  for each row execute function private.audit_row();

-- Read access to a document row (used by RLS on documents and storage).
create function private.can_read_document(p_org uuid, p_request uuid, p_shared boolean)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.is_org_member(p_org)
    or (p_request is not null and p_shared and private.is_request_assignee(p_request))
$$;

revoke all on function private.can_read_document(uuid, uuid, boolean) from public;
grant execute on function private.can_read_document(uuid, uuid, boolean) to authenticated, service_role;

create function public.create_pending_document(
  p_org uuid,
  p_equipment uuid,
  p_request uuid,
  p_type text,
  p_title text,
  p_file_name text,
  p_mime text,
  p_size bigint,
  p_shared boolean default false
)
returns table (document_id uuid, storage_path text)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_uid uuid := auth.uid();
  v_operator boolean;
  v_assignee boolean := false;
  v_equipment uuid := p_equipment;
  v_id uuid := gen_random_uuid();
  v_request_org uuid;
  v_request_equipment uuid;
begin
  if v_uid is null then
    raise exception 'TM_NOT_AUTHENTICATED' using errcode = 'P0001';
  end if;
  v_operator := private.has_org_role(p_org, array['owner', 'admin', 'equipment_manager']);

  if p_request is not null then
    select r.organization_id, r.equipment_id into v_request_org, v_request_equipment
    from public.service_requests r where r.id = p_request;
    if v_request_org is distinct from p_org then
      raise exception 'TM_NOT_FOUND' using errcode = 'P0001';
    end if;
    v_assignee := private.is_request_assignee(p_request);
    v_equipment := v_request_equipment;
  elsif p_equipment is not null and not exists (
          select 1 from public.equipment e where e.organization_id = p_org and e.id = p_equipment) then
    raise exception 'TM_NOT_FOUND' using errcode = 'P0001';
  end if;

  if not (v_operator or v_assignee) then
    raise exception 'TM_FORBIDDEN' using errcode = 'P0001';
  end if;
  if (select count(*) from public.documents d
      where d.created_by = v_uid and d.status = 'pending' and d.created_at > now() - interval '1 day') >= 20 then
    raise exception 'TM_TOO_MANY_PENDING' using errcode = 'P0001';
  end if;

  insert into public.documents (id, organization_id, equipment_id, service_request_id, document_type, title, file_name,
    mime_type, size_bytes, storage_path, shared_with_assignees, uploaded_as)
  values (v_id, p_org, v_equipment, p_request, p_type, btrim(p_title), p_file_name, p_mime, p_size,
    p_org::text || '/' || v_id::text,
    case when v_operator then coalesce(p_shared, false) and p_request is not null else true end,
    case when v_operator then 'member' else 'assignee' end);

  if p_request is not null then
    perform private.log_service_event(p_org, p_request, 'document_added', null, null, v_id::text);
  end if;
  return query select v_id, p_org::text || '/' || v_id::text;
end;
$$;

-- Service role only: called by the server after verifying the stored object.
create function public.finalize_document(p_document uuid, p_ok boolean)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
begin
  update public.documents d set
    status = case when p_ok then 'ready' else 'rejected' end,
    finalized_at = case when p_ok then now() end
  where d.id = p_document and d.status = 'pending';
  if not found then
    raise exception 'TM_DOCUMENT_NOT_PENDING' using errcode = 'P0001';
  end if;
end;
$$;

-- Service role only: pending uploads older than p_age are marked rejected;
-- returns their storage paths so the caller can delete orphaned objects.
create function public.expire_pending_documents(p_age interval default interval '1 day')
returns table (storage_path text)
language sql
security invoker
set search_path = ''
as $$
  update public.documents d set status = 'rejected'
  where d.status = 'pending' and d.created_at < now() - p_age
  returning d.storage_path
$$;

revoke all on function public.create_pending_document(uuid, uuid, uuid, text, text, text, text, bigint, boolean)
  from public, anon;
grant execute on function public.create_pending_document(uuid, uuid, uuid, text, text, text, text, bigint, boolean)
  to authenticated;
revoke all on function public.finalize_document(uuid, boolean), public.expire_pending_documents(interval)
  from public, anon, authenticated;
grant execute on function public.finalize_document(uuid, boolean), public.expire_pending_documents(interval)
  to service_role;

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------

alter table public.documents enable row level security;
revoke all on table public.documents from public, anon, authenticated;
grant select, update (title, document_type, shared_with_assignees, archived_at) on table public.documents to authenticated;
grant all on table public.documents to service_role;

create policy documents_select on public.documents for select to authenticated
  using (
    (status = 'ready' or created_by = auth.uid())
    and private.can_read_document(organization_id, service_request_id, shared_with_assignees));
create policy documents_update on public.documents for update to authenticated
  using (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']))
  with check (
    private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager'])
    and (not shared_with_assignees or service_request_id is not null));

create policy documents_objects_select on storage.objects for select to authenticated
  using (
    bucket_id = 'documents'
    and exists (select 1 from public.documents d where d.storage_path = objects.name and d.status = 'ready'));

-- -----------------------------------------------------------------------------
-- 20261110120400_notifications.sql
-- -----------------------------------------------------------------------------

-- TenderMed Intelligence platform – notifications, preferences and e-mail outbox
--
-- In-app notifications are created by the database (service events, shared
-- messages, daily due-date reminders); each has an event key that is unique
-- per recipient, so retries and repeated scheduler runs never duplicate them.
-- E-mail delivery goes through email_outbox (service role only):
--   claim_outbox()   locks due rows with SKIP LOCKED, re-checks that the
--                    recipient still has access and wants e-mail, and marks
--                    the rest cancelled;
--   complete_outbox() records sent / retry (exponential backoff) / failed.
-- Rows stuck in `sending` (crash between send and completion) are retried
-- with the same idempotency key within 23 hours (the provider deduplicates),
-- otherwise marked `unknown` and never resent automatically.

alter table public.organizations
  add column reminder_audience text not null default 'responsible_or_operators',
  add constraint organizations_reminder_audience_chk
    check (reminder_audience in ('responsible_or_operators', 'operators'));

grant update (reminder_audience) on table public.organizations to authenticated;

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  recipient_user_id uuid not null references public.profiles (id) on delete cascade,
  organization_id uuid not null references public.organizations (id) on delete cascade,
  service_request_id uuid,
  kind text not null,
  title text not null,
  body text,
  link_path text not null,
  event_key text not null,
  created_at timestamptz not null default now(),
  read_at timestamptz,
  unique (recipient_user_id, event_key),
  foreign key (organization_id, service_request_id)
    references public.service_requests (organization_id, id) on delete cascade,
  constraint notifications_kind_chk check (kind in ('due_reminder', 'overdue_reminder', 'service_update', 'assignment')),
  constraint notifications_link_chk check (link_path ~ '^/app/[A-Za-z0-9/_-]*$'),
  constraint notifications_text_chk check (char_length(title) <= 200 and coalesce(char_length(body), 0) <= 1000)
);

create index notifications_recipient_idx on public.notifications (recipient_user_id, created_at desc);
create index notifications_unread_idx on public.notifications (recipient_user_id) where read_at is null;

create table public.notification_preferences (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  email_reminders boolean not null default true,
  email_service_updates boolean not null default true,
  updated_at timestamptz not null default now()
);

create table public.email_outbox (
  id bigint generated always as identity primary key,
  notification_id uuid not null references public.notifications (id) on delete cascade,
  recipient_user_id uuid not null references public.profiles (id) on delete cascade,
  event_key text not null,
  status text not null default 'pending',
  attempts integer not null default 0,
  next_attempt_at timestamptz not null default now(),
  locked_at timestamptz,
  sent_at timestamptz,
  provider_message_id text,
  last_error text,
  idempotency_key uuid not null default gen_random_uuid(),
  created_at timestamptz not null default now(),
  unique (recipient_user_id, event_key),
  constraint email_outbox_status_chk check (status in ('pending', 'sending', 'sent', 'failed', 'cancelled', 'unknown'))
);

create index email_outbox_due_idx on public.email_outbox (next_attempt_at) where status = 'pending';

-- ---------------------------------------------------------------------------
-- Creating notifications
-- ---------------------------------------------------------------------------

create function private.enqueue_notification(
  p_user uuid,
  p_org uuid,
  p_request uuid,
  p_kind text,
  p_title text,
  p_body text,
  p_link text,
  p_key text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_email boolean;
begin
  if p_user is null then
    return;
  end if;
  insert into public.notifications (recipient_user_id, organization_id, service_request_id, kind, title, body, link_path, event_key)
  values (p_user, p_org, p_request, p_kind, left(p_title, 200), left(p_body, 1000), p_link, p_key)
  on conflict (recipient_user_id, event_key) do nothing
  returning id into v_id;
  if v_id is null then
    return;
  end if;

  select case when p_kind in ('due_reminder', 'overdue_reminder') then pr.email_reminders else pr.email_service_updates end
  into v_email
  from public.notification_preferences pr where pr.user_id = p_user;
  if coalesce(v_email, true) then
    insert into public.email_outbox (notification_id, recipient_user_id, event_key)
    values (v_id, p_user, p_key)
    on conflict (recipient_user_id, event_key) do nothing;
  end if;
end;
$$;

revoke all on function private.enqueue_notification(uuid, uuid, uuid, text, text, text, text, text) from public;

create function private.days_sl(p_days integer)
returns text
language sql
immutable
set search_path = ''
as $$
  select p_days::text || ' ' || case when abs(p_days) % 100 = 1 then 'dan' when abs(p_days) % 100 = 2 then 'dneva' else 'dni' end
$$;

create function private.format_date_sl(p_date date)
returns text
language sql
immutable
set search_path = ''
as $$
  select to_char(p_date, 'FMDD. FMMM. YYYY')
$$;

-- Members who coordinate service for an organization.
create function private.operator_ids(p_org uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select m.user_id from public.organization_memberships m
  where m.organization_id = p_org and m.role in ('owner', 'admin', 'equipment_manager')
$$;

revoke all on function private.days_sl(integer), private.format_date_sl(date), private.operator_ids(uuid) from public;
-- generate_due_reminders runs as the service role (security invoker).
grant execute on function private.days_sl(integer), private.format_date_sl(date), private.operator_ids(uuid),
  private.enqueue_notification(uuid, uuid, uuid, text, text, text, text, text) to service_role;

-- Daily reminders. For each open due date, the reminder used is the smallest
-- configured lead time that has been reached (so a missed scheduler run is
-- caught up the next day without sending several reminders at once).
-- Overdue items are reminded weekly. Recipients: the plan's responsible
-- person (if still a member) or, when none is set or the organization chose
-- 'operators', all owners, admins and equipment managers.
create function public.generate_due_reminders(p_today date)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare
  r record;
  v_days integer;
  v_lead integer;
  v_key text;
  v_kind text;
  v_title text;
  v_body text;
  v_activity text;
  v_user uuid;
  v_count integer := 0;
begin
  for r in
    select a.*, o.reminder_audience
    from public.maintenance_agenda a
    join public.organizations o on o.id = a.organization_id
  loop
    v_days := r.next_due_date - p_today;
    v_activity := coalesce(r.activity_label, case r.activity_type
      when 'preventive_maintenance' then 'Preventivno vzdrževanje'
      when 'inspection' then 'Varnostno-tehnični pregled'
      when 'calibration' then 'Kalibracija'
      else 'Servisna aktivnost' end);

    if v_days >= 0 then
      select min(d) into v_lead from unnest(r.reminder_days) d where d >= v_days;
      if v_lead is null then
        continue;
      end if;
      v_kind := 'due_reminder';
      v_key := 'due:' || r.id || ':' || r.next_due_date || ':' || v_lead;
      v_title := case when v_days = 0 then 'Rok je danes: ' else 'Rok čez ' || private.days_sl(v_days) || ': ' end
                 || v_activity || ' – ' || r.equipment_name;
    else
      v_kind := 'overdue_reminder';
      v_key := 'overdue:' || r.id || ':' || r.next_due_date || ':' || ((-v_days - 1) / 7);
      v_title := 'Rok je potekel pred ' || private.days_sl(-v_days) || ': ' || v_activity || ' – ' || r.equipment_name;
    end if;
    v_body := 'Rok: ' || private.format_date_sl(r.next_due_date)
      || coalesce('. Inventarna številka: ' || r.asset_tag, '')
      || coalesce('. Lokacija: ' || r.location_name, '') || '.';

    for v_user in
      select r.responsible_user_id
      where r.reminder_audience = 'responsible_or_operators' and r.responsible_user_id is not null
        and private.user_is_member(r.organization_id, r.responsible_user_id)
      union
      select op from private.operator_ids(r.organization_id) op
      where r.reminder_audience = 'operators' or r.responsible_user_id is null
         or not private.user_is_member(r.organization_id, r.responsible_user_id)
    loop
      perform private.enqueue_notification(v_user, r.organization_id, null, v_kind, v_title, v_body,
        '/app/' || r.organization_id || '/oprema/' || r.equipment_id, v_key);
      v_count := v_count + 1;
    end loop;
  end loop;
  return v_count;
end;
$$;

-- Service updates: notify the other side of the request (never the actor).
-- Members → active assignees; assignees → the request creator if still an
-- operator, otherwise all operators.
create function private.notify_request(
  p_request uuid,
  p_actor uuid,
  p_audience text,
  p_title text,
  p_key text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v public.service_requests;
  v_user uuid;
  v_title text;
  v_equipment text;
begin
  select * into v from public.service_requests r where r.id = p_request;
  select e.name into v_equipment from public.equipment e where e.organization_id = v.organization_id and e.id = v.equipment_id;
  v_title := p_title || ' – #' || v.reference_number || ' ' || v.title;

  if p_audience in ('assignees', 'both') then
    for v_user in
      select a.assignee_user_id from public.service_assignments a
      where a.service_request_id = p_request and a.revoked_at is null and a.assignee_user_id is distinct from p_actor
    loop
      perform private.enqueue_notification(v_user, v.organization_id, p_request, 'service_update', v_title,
        'Oprema: ' || v_equipment || '.', '/app/servisne-naloge/' || p_request, p_key);
    end loop;
  end if;

  if p_audience in ('organization', 'both') then
    for v_user in
      select v.created_by
      where v.created_by is not null and v.created_by is distinct from p_actor
        and v.created_by in (select private.operator_ids(v.organization_id))
      union
      select op from private.operator_ids(v.organization_id) op
      where op is distinct from p_actor
        and (v.created_by is null or v.created_by not in (select private.operator_ids(v.organization_id)))
    loop
      perform private.enqueue_notification(v_user, v.organization_id, p_request, 'service_update', v_title,
        'Oprema: ' || v_equipment || '.', '/app/' || v.organization_id || '/servisi/' || p_request, p_key);
    end loop;
  end if;
end;
$$;

revoke all on function private.notify_request(uuid, uuid, text, text, text) from public;

create function private.service_event_notifications()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org_actor boolean;
  v_other text;
  v_key text := 'event:' || new.id;
  v_request public.service_requests;
begin
  v_org_actor := new.actor_user_id is not null and private.user_is_member(new.organization_id, new.actor_user_id);
  v_other := case when v_org_actor then 'assignees' else 'organization' end;

  case new.event_type
    when 'appointment_proposed' then
      perform private.notify_request(new.service_request_id, new.actor_user_id, v_other, 'Nov predlog termina', v_key);
    when 'appointment_accepted' then
      perform private.notify_request(new.service_request_id, new.actor_user_id, v_other, 'Termin je potrjen', v_key);
    when 'appointment_declined' then
      perform private.notify_request(new.service_request_id, new.actor_user_id, v_other, 'Predlog termina je zavrnjen', v_key);
    when 'completion_recorded' then
      perform private.notify_request(new.service_request_id, new.actor_user_id, v_other,
        case when v_org_actor then 'Zabeležena izvedba' else 'Izvedba čaka na potrditev' end, v_key);
    when 'completion_acknowledged' then
      perform private.notify_request(new.service_request_id, new.actor_user_id, 'assignees', 'Izvedba je potrjena', v_key);
    when 'completion_rejected' then
      perform private.notify_request(new.service_request_id, new.actor_user_id, 'assignees', 'Izvedba je zavrnjena', v_key);
    when 'status_changed' then
      if new.to_status = 'preklicano' then
        perform private.notify_request(new.service_request_id, new.actor_user_id, 'assignees', 'Zahtevek je preklican', v_key);
      elsif new.to_status = 'zakljuceno' then
        perform private.notify_request(new.service_request_id, new.actor_user_id, 'assignees', 'Zahtevek je zaključen', v_key);
      end if;
    when 'assignee_added' then
      if new.actor_user_id is not null and new.actor_user_id = new.detail::uuid then
        -- The technician accepted an invitation: tell the organization.
        perform private.notify_request(new.service_request_id, new.actor_user_id, 'organization',
          'Serviser je sprejel povabilo', v_key);
      else
        select * into v_request from public.service_requests r where r.id = new.service_request_id;
        perform private.enqueue_notification(new.detail::uuid, new.organization_id, new.service_request_id, 'assignment',
          'Dodeljen vam je servisni zahtevek – #' || v_request.reference_number || ' ' || v_request.title,
          null, '/app/servisne-naloge/' || new.service_request_id, v_key);
      end if;
    else
      null;
  end case;
  return new;
end;
$$;

create trigger service_events_notify after insert on public.service_events
  for each row execute function private.service_event_notifications();

create function private.service_message_notifications()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.visibility = 'shared' then
    perform private.notify_request(new.service_request_id, new.author_id,
      case when private.user_is_member(new.organization_id, new.author_id) then 'assignees' else 'organization' end,
      'Novo sporočilo', 'message:' || new.id);
  end if;
  return new;
end;
$$;

create trigger service_messages_notify after insert on public.service_messages
  for each row execute function private.service_message_notifications();

-- ---------------------------------------------------------------------------
-- Outbox processing (service role only)
-- ---------------------------------------------------------------------------

-- The recipient must still be allowed to see the notification's subject and
-- still want e-mail of this kind; the account e-mail must be confirmed.
create function private.outbox_allowed(p_outbox bigint)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.email_outbox o
    join public.notifications n on n.id = o.notification_id
    join auth.users u on u.id = o.recipient_user_id
    left join public.notification_preferences pr on pr.user_id = o.recipient_user_id
    where o.id = p_outbox
      and u.email_confirmed_at is not null
      and coalesce(case when n.kind in ('due_reminder', 'overdue_reminder') then pr.email_reminders
                        else pr.email_service_updates end, true)
      and (private.user_is_member(n.organization_id, o.recipient_user_id)
           or (n.service_request_id is not null and exists (
                 select 1 from public.service_assignments a
                 where a.service_request_id = n.service_request_id
                   and a.assignee_user_id = o.recipient_user_id and a.revoked_at is null))))
$$;

revoke all on function private.outbox_allowed(bigint) from public;
grant execute on function private.outbox_allowed(bigint) to service_role;

create function public.claim_outbox(p_limit integer default 20)
returns table (
  id bigint,
  idempotency_key uuid,
  to_email text,
  title text,
  body text,
  link_path text,
  attempts integer
)
language plpgsql
security invoker
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_id bigint;
begin
  update public.email_outbox o set
    status = case when o.created_at > now() - interval '23 hours' then 'pending' else 'unknown' end,
    locked_at = null,
    last_error = 'stale_lock'
  where o.status = 'sending' and o.locked_at < now() - interval '15 minutes';

  update public.email_outbox o set status = 'cancelled', last_error = 'expired'
  where o.status = 'pending' and o.created_at < now() - interval '7 days';

  for v_id in
    select o.id from public.email_outbox o
    where o.status = 'pending' and o.next_attempt_at <= now()
    order by o.id
    limit greatest(1, least(p_limit, 100))
    for update skip locked
  loop
    if private.outbox_allowed(v_id) then
      update public.email_outbox o set status = 'sending', locked_at = now(), attempts = o.attempts + 1 where o.id = v_id;
      return query
        select o.id, o.idempotency_key, lower(u.email)::text, n.title, n.body, n.link_path, o.attempts
        from public.email_outbox o
        join public.notifications n on n.id = o.notification_id
        join auth.users u on u.id = o.recipient_user_id
        where o.id = v_id;
    else
      update public.email_outbox o set status = 'cancelled', last_error = 'recipient_not_allowed' where o.id = v_id;
    end if;
  end loop;
end;
$$;

-- p_result: sent | retry | failed
create function public.complete_outbox(p_id bigint, p_result text, p_provider_id text default null, p_error text default null)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
begin
  update public.email_outbox o set
    status = case
      when p_result = 'sent' then 'sent'
      when p_result = 'retry' and o.attempts < 5 then 'pending'
      else 'failed' end,
    next_attempt_at = case when p_result = 'retry'
      then now() + least(interval '6 hours', make_interval(mins => 5 * (2 ^ (o.attempts - 1))::integer))
      else o.next_attempt_at end,
    sent_at = case when p_result = 'sent' then now() end,
    provider_message_id = coalesce(p_provider_id, o.provider_message_id),
    last_error = left(p_error, 500),
    locked_at = null
  where o.id = p_id and o.status = 'sending';
end;
$$;

revoke all on function public.generate_due_reminders(date), public.claim_outbox(integer),
  public.complete_outbox(bigint, text, text, text) from public, anon, authenticated;
grant execute on function public.generate_due_reminders(date), public.claim_outbox(integer),
  public.complete_outbox(bigint, text, text, text) to service_role;

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------

alter table public.notifications enable row level security;
alter table public.notification_preferences enable row level security;
alter table public.email_outbox enable row level security;

revoke all on table public.notifications, public.notification_preferences, public.email_outbox
  from public, anon, authenticated;
grant select, update (read_at) on table public.notifications to authenticated;
grant select, insert (user_id, email_reminders, email_service_updates),
  update (user_id, email_reminders, email_service_updates, updated_at) on table public.notification_preferences to authenticated;
grant all on table public.notifications, public.notification_preferences, public.email_outbox to service_role;

create policy notifications_select on public.notifications for select to authenticated
  using (recipient_user_id = auth.uid());
create policy notifications_update on public.notifications for update to authenticated
  using (recipient_user_id = auth.uid()) with check (recipient_user_id = auth.uid());

create policy notification_preferences_select on public.notification_preferences for select to authenticated
  using (user_id = auth.uid());
create policy notification_preferences_insert on public.notification_preferences for insert to authenticated
  with check (user_id = auth.uid());
create policy notification_preferences_update on public.notification_preferences for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

create trigger notification_preferences_touch before update on public.notification_preferences
  for each row execute function private.touch_updated_at();

-- -----------------------------------------------------------------------------
-- 20261110120500_catalog.sql
-- -----------------------------------------------------------------------------

-- TenderMed Intelligence platform – catalog, recommendation feedback and supplier inquiries
--
-- Only organizations approved by the platform operator (supplier_approvals,
-- written with the service role by scripts/approve-supplier.mjs) can publish
-- catalog products. Published products of approved suppliers are visible to
-- every user with at least one membership; drafts only to the supplier.
-- Recommendations are computed in the application from the organization's
-- own data and published products (deterministic rules, no external data);
-- only the organization's feedback on them is stored here.
-- Supplier inquiries carry an explicit snapshot of what the requesting user
-- chose to share; suppliers never read the requesting organization's data.

create function private.has_any_membership()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.organization_memberships m where m.user_id = auth.uid())
$$;

create function private.can_publish_catalog(p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.has_org_role(p_org, array['owner', 'admin'])
    and private.is_approved_supplier(p_org)
    and exists (select 1 from public.organizations o
                where o.id = p_org and o.kind in ('distributor', 'service_provider', 'manufacturer'))
$$;

revoke all on function private.has_any_membership(), private.can_publish_catalog(uuid) from public;
grant execute on function private.has_any_membership(), private.can_publish_catalog(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Products
-- ---------------------------------------------------------------------------

create table public.catalog_products (
  id uuid primary key default gen_random_uuid(),
  supplier_organization_id uuid not null references public.organizations (id) on delete cascade,
  name text not null,
  product_type text not null,
  category text not null,
  manufacturer_name text,
  model text,
  description text,
  status text not null default 'draft',
  published_at timestamptz,
  version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by uuid references public.profiles (id) on delete set null,
  updated_by uuid references public.profiles (id) on delete set null,
  unique (supplier_organization_id, id),
  constraint catalog_products_name_chk check (name = btrim(name) and char_length(name) between 2 and 160),
  constraint catalog_products_type_chk check (product_type in ('device', 'accessory', 'consumable', 'spare_part', 'service')),
  constraint catalog_products_category_chk check (category in (
    'patient_monitoring', 'infusion', 'defibrillation', 'ultrasound_imaging', 'radiology_imaging',
    'sterilization', 'physiotherapy', 'laboratory', 'ecg', 'suction', 'ventilation', 'other')),
  constraint catalog_products_text_chk check (
    coalesce(char_length(manufacturer_name), 0) <= 120 and coalesce(char_length(model), 0) <= 120
    and coalesce(char_length(description), 0) <= 4000),
  constraint catalog_products_status_chk check (status in ('draft', 'published', 'archived'))
);

create index catalog_products_published_idx on public.catalog_products (category, product_type) where status = 'published';

create table public.catalog_compatibility (
  id uuid primary key default gen_random_uuid(),
  supplier_organization_id uuid not null,
  product_id uuid not null,
  manufacturer_name text not null,
  model text not null,
  foreign key (supplier_organization_id, product_id)
    references public.catalog_products (supplier_organization_id, id) on delete cascade,
  constraint catalog_compatibility_text_chk check (
    char_length(btrim(manufacturer_name)) between 1 and 120 and char_length(btrim(model)) between 1 and 120)
);

create unique index catalog_compatibility_uq on public.catalog_compatibility (product_id, lower(manufacturer_name), lower(model));
create index catalog_compatibility_model_idx on public.catalog_compatibility (lower(manufacturer_name), lower(model));

create table public.catalog_sources (
  id uuid primary key default gen_random_uuid(),
  supplier_organization_id uuid not null,
  product_id uuid not null,
  title text not null,
  url text not null,
  retrieved_on date,
  foreign key (supplier_organization_id, product_id)
    references public.catalog_products (supplier_organization_id, id) on delete cascade,
  constraint catalog_sources_title_chk check (char_length(btrim(title)) between 2 and 200),
  constraint catalog_sources_url_chk check (url ~ '^https://[^[:space:]]+$' and char_length(url) <= 500)
);

-- Draft → published → archived (archived products can be republished).
create function private.catalog_product_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status = 'published' and (tg_op = 'INSERT' or old.status <> 'published') then
    new.published_at := now();
  end if;
  if tg_op = 'UPDATE' and new.supplier_organization_id <> old.supplier_organization_id then
    raise exception 'TM_ORGANIZATION_IMMUTABLE' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create trigger catalog_products_rules before insert or update on public.catalog_products
  for each row execute function private.catalog_product_rules();
create trigger catalog_products_stamp before insert or update on public.catalog_products
  for each row execute function private.stamp_row();

-- Saves a product with its compatibility list and sources in one
-- transaction (security invoker: RLS and column privileges apply).
create function public.save_catalog_product(
  p_supplier uuid,
  p_product uuid,
  p_version integer,
  p_data jsonb,
  p_compatibility jsonb,
  p_sources jsonb
)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if not private.can_publish_catalog(p_supplier) then
    raise exception 'TM_FORBIDDEN' using errcode = 'P0001';
  end if;
  if jsonb_array_length(coalesce(p_compatibility, '[]')) > 100 or jsonb_array_length(coalesce(p_sources, '[]')) > 20 then
    raise exception 'TM_IMPORT_TOO_LARGE' using errcode = 'P0001';
  end if;
  if p_product is null then
    insert into public.catalog_products (supplier_organization_id, name, product_type, category, manufacturer_name, model, description)
    values (p_supplier, p_data ->> 'name', p_data ->> 'product_type', p_data ->> 'category',
            nullif(p_data ->> 'manufacturer_name', ''), nullif(p_data ->> 'model', ''), nullif(p_data ->> 'description', ''))
    returning id into v_id;
  else
    update public.catalog_products p set
      name = p_data ->> 'name',
      product_type = p_data ->> 'product_type',
      category = p_data ->> 'category',
      manufacturer_name = nullif(p_data ->> 'manufacturer_name', ''),
      model = nullif(p_data ->> 'model', ''),
      description = nullif(p_data ->> 'description', '')
    where p.id = p_product and p.supplier_organization_id = p_supplier and p.version = p_version
    returning p.id into v_id;
    if v_id is null then
      raise exception 'TM_VERSION_CONFLICT' using errcode = 'P0001';
    end if;
    delete from public.catalog_compatibility c where c.product_id = v_id;
    delete from public.catalog_sources s where s.product_id = v_id;
  end if;

  insert into public.catalog_compatibility (supplier_organization_id, product_id, manufacturer_name, model)
  select distinct on (lower(btrim(x ->> 'manufacturer_name')), lower(btrim(x ->> 'model')))
    p_supplier, v_id, btrim(x ->> 'manufacturer_name'), btrim(x ->> 'model')
  from jsonb_array_elements(coalesce(p_compatibility, '[]')) x;
  insert into public.catalog_sources (supplier_organization_id, product_id, title, url, retrieved_on)
  select p_supplier, v_id, btrim(x ->> 'title'), btrim(x ->> 'url'), nullif(x ->> 'retrieved_on', '')::date
  from jsonb_array_elements(coalesce(p_sources, '[]')) x;
  return v_id;
end;
$$;

revoke all on function public.save_catalog_product(uuid, uuid, integer, jsonb, jsonb, jsonb) from public, anon;
grant execute on function public.save_catalog_product(uuid, uuid, integer, jsonb, jsonb, jsonb) to authenticated;

-- Approved suppliers with their declared commercial relationship to the
-- platform operator (shown next to their products).
create function public.catalog_suppliers()
returns table (organization_id uuid, name text, commercial_relationship text)
language sql
stable
security definer
set search_path = ''
as $$
  select o.id, o.name, s.commercial_relationship
  from public.supplier_approvals s
  join public.organizations o on o.id = s.organization_id
  where s.status = 'approved' and private.has_any_membership()
$$;

revoke all on function public.catalog_suppliers() from public, anon;
grant execute on function public.catalog_suppliers() to authenticated;

-- ---------------------------------------------------------------------------
-- Organization-side data
-- ---------------------------------------------------------------------------

create table public.catalog_private_notes (
  organization_id uuid not null references public.organizations (id) on delete cascade,
  product_id uuid not null references public.catalog_products (id) on delete cascade,
  body text not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles (id) on delete set null,
  primary key (organization_id, product_id),
  constraint catalog_private_notes_body_chk check (char_length(body) between 1 and 4000)
);

create table public.recommendation_feedback (
  organization_id uuid not null references public.organizations (id) on delete cascade,
  product_id uuid not null references public.catalog_products (id) on delete cascade,
  rule_key text not null,
  status text not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles (id) on delete set null,
  primary key (organization_id, product_id, rule_key),
  constraint recommendation_feedback_status_chk check (status in ('saved', 'dismissed', 'info_requested', 'reviewed')),
  constraint recommendation_feedback_rule_chk check (rule_key ~ '^[a-z_]+:[0-9a-z_:-]{1,120}$')
);

create function private.set_editor()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  new.updated_by := auth.uid();
  return new;
end;
$$;

create trigger catalog_private_notes_editor before insert or update on public.catalog_private_notes
  for each row execute function private.set_editor();
create trigger recommendation_feedback_editor before insert or update on public.recommendation_feedback
  for each row execute function private.set_editor();

-- ---------------------------------------------------------------------------
-- Supplier inquiries
-- ---------------------------------------------------------------------------

create table public.supplier_inquiries (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  supplier_organization_id uuid not null references public.organizations (id) on delete cascade,
  product_id uuid not null,
  message text not null,
  shared_snapshot jsonb not null,
  status text not null default 'sent',
  response_text text,
  responded_at timestamptz,
  responded_by uuid references public.profiles (id) on delete set null,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  foreign key (supplier_organization_id, product_id)
    references public.catalog_products (supplier_organization_id, id) on delete cascade,
  constraint supplier_inquiries_message_chk check (char_length(btrim(message)) between 3 and 2000),
  constraint supplier_inquiries_snapshot_chk check (
    jsonb_typeof(shared_snapshot) = 'object' and octet_length(shared_snapshot::text) <= 20000),
  constraint supplier_inquiries_status_chk check (status in ('sent', 'answered', 'closed')),
  constraint supplier_inquiries_response_chk check (response_text is null or char_length(response_text) between 1 and 4000),
  constraint supplier_inquiries_distinct_chk check (organization_id <> supplier_organization_id)
);

create index supplier_inquiries_org_idx on public.supplier_inquiries (organization_id, created_at desc);
create index supplier_inquiries_supplier_idx on public.supplier_inquiries (supplier_organization_id, created_at desc);

-- Insert: the product must be published by an approved supplier; author and
-- time are set here. Update: the supplier answers (response, status
-- answered); the requesting organization may only close.
create function private.supplier_inquiry_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user <> 'authenticated' then
    return new;
  end if;
  if tg_op = 'INSERT' then
    if not exists (select 1 from public.catalog_products p
                   where p.id = new.product_id and p.supplier_organization_id = new.supplier_organization_id
                     and p.status = 'published')
       or not private.is_approved_supplier(new.supplier_organization_id) then
      raise exception 'TM_PRODUCT_NOT_AVAILABLE' using errcode = 'P0001';
    end if;
    new.status := 'sent';
    new.response_text := null;
    new.responded_at := null;
    new.responded_by := null;
    new.created_by := auth.uid();
    new.created_at := now();
    return new;
  end if;

  if private.has_org_role(old.supplier_organization_id, array['owner', 'admin']) then
    if old.status = 'closed' or new.status not in ('answered', 'closed') or new.response_text is null then
      raise exception 'TM_TRANSITION_NOT_ALLOWED' using errcode = 'P0001';
    end if;
    new.responded_at := now();
    new.responded_by := auth.uid();
  else
    if new.status <> 'closed' or new.response_text is distinct from old.response_text then
      raise exception 'TM_TRANSITION_NOT_ALLOWED' using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

create trigger supplier_inquiries_rules before insert or update on public.supplier_inquiries
  for each row execute function private.supplier_inquiry_rules();

alter table public.notifications drop constraint notifications_kind_chk;
alter table public.notifications add constraint notifications_kind_chk
  check (kind in ('due_reminder', 'overdue_reminder', 'service_update', 'assignment', 'supplier_inquiry'));

create function private.supplier_inquiry_notifications()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid;
  v_product text;
begin
  select p.name into v_product from public.catalog_products p where p.id = new.product_id;
  if tg_op = 'INSERT' then
    for v_user in
      select m.user_id from public.organization_memberships m
      where m.organization_id = new.supplier_organization_id and m.role in ('owner', 'admin')
    loop
      perform private.enqueue_notification(v_user, new.supplier_organization_id, null, 'supplier_inquiry',
        'Novo povpraševanje: ' || v_product, null,
        '/app/' || new.supplier_organization_id || '/katalog/povprasevanja', 'inquiry:' || new.id);
    end loop;
  elsif new.status = 'answered' and old.status <> 'answered' and new.created_by is not null then
    perform private.enqueue_notification(new.created_by, new.organization_id, null, 'supplier_inquiry',
      'Odgovor na povpraševanje: ' || v_product, null,
      '/app/' || new.organization_id || '/katalog/povprasevanja', 'inquiry-answer:' || new.id);
  end if;
  return new;
end;
$$;

create trigger supplier_inquiries_notify after insert or update on public.supplier_inquiries
  for each row execute function private.supplier_inquiry_notifications();

-- ---------------------------------------------------------------------------
-- Audit
-- ---------------------------------------------------------------------------

-- Catalog rows belong to the supplier organization (supplier_organization_id).
create or replace function private.audit_row()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_new jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  v_old jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  v_row jsonb := coalesce(v_new, v_old);
  v_org uuid;
  v_entity uuid;
  v_changed text[] := '{}';
begin
  v_org := coalesce((v_row ->> 'organization_id')::uuid,
                    (v_row ->> 'supplier_organization_id')::uuid,
                    case when tg_table_name = 'organizations' then (v_row ->> 'id')::uuid end);
  v_entity := coalesce((v_row ->> 'id')::uuid, (v_row ->> 'user_id')::uuid);

  if tg_op = 'UPDATE' then
    select coalesce(array_agg(key order by key), '{}') into v_changed
    from jsonb_each(v_new) n
    where n.key not in ('updated_at', 'version')
      and n.value is distinct from v_old -> n.key;
    if array_length(v_changed, 1) is null then
      return new;
    end if;
  end if;

  insert into public.audit_events (organization_id, actor_user_id, entity_type, entity_id, action, changed_columns)
  values (v_org, auth.uid(), tg_table_name, v_entity, lower(tg_op), v_changed);

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

create trigger catalog_products_audit after insert or update on public.catalog_products
  for each row execute function private.audit_row();
create function private.audit_supplier_inquiry()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- Recorded for the requesting organization and for the supplier.
  insert into public.audit_events (organization_id, actor_user_id, entity_type, entity_id, action, changed_columns)
  select org, auth.uid(), 'supplier_inquiries', new.id, lower(tg_op), '{}'::text[]
  from unnest(array[new.organization_id, new.supplier_organization_id]) org;
  return new;
end;
$$;
create trigger supplier_inquiries_audit after insert or update on public.supplier_inquiries
  for each row execute function private.audit_supplier_inquiry();

-- ---------------------------------------------------------------------------
-- RLS and privileges
-- ---------------------------------------------------------------------------

alter table public.catalog_products enable row level security;
alter table public.catalog_compatibility enable row level security;
alter table public.catalog_sources enable row level security;
alter table public.catalog_private_notes enable row level security;
alter table public.recommendation_feedback enable row level security;
alter table public.supplier_inquiries enable row level security;

revoke all on table public.catalog_products, public.catalog_compatibility, public.catalog_sources,
  public.catalog_private_notes, public.recommendation_feedback, public.supplier_inquiries
  from public, anon, authenticated;

grant select,
  insert (supplier_organization_id, name, product_type, category, manufacturer_name, model, description, status),
  update (name, product_type, category, manufacturer_name, model, description, status)
  on table public.catalog_products to authenticated;
grant select, insert (supplier_organization_id, product_id, manufacturer_name, model), delete
  on table public.catalog_compatibility to authenticated;
grant select, insert (supplier_organization_id, product_id, title, url, retrieved_on), delete
  on table public.catalog_sources to authenticated;
grant select, insert (organization_id, product_id, body), update (body), delete
  on table public.catalog_private_notes to authenticated;
grant select, insert (organization_id, product_id, rule_key, status), update (status), delete
  on table public.recommendation_feedback to authenticated;
grant select, insert (organization_id, supplier_organization_id, product_id, message, shared_snapshot),
  update (status, response_text) on table public.supplier_inquiries to authenticated;

grant all on table public.catalog_products, public.catalog_compatibility, public.catalog_sources,
  public.catalog_private_notes, public.recommendation_feedback, public.supplier_inquiries to service_role;

create policy catalog_products_select on public.catalog_products for select to authenticated
  using (
    private.is_org_member(supplier_organization_id)
    or (status = 'published' and private.is_approved_supplier(supplier_organization_id) and private.has_any_membership()));
create policy catalog_products_insert on public.catalog_products for insert to authenticated
  with check (private.can_publish_catalog(supplier_organization_id));
create policy catalog_products_update on public.catalog_products for update to authenticated
  using (private.can_publish_catalog(supplier_organization_id))
  with check (private.can_publish_catalog(supplier_organization_id));

create policy catalog_compatibility_select on public.catalog_compatibility for select to authenticated
  using (exists (select 1 from public.catalog_products p where p.id = product_id));
create policy catalog_compatibility_write on public.catalog_compatibility for insert to authenticated
  with check (private.can_publish_catalog(supplier_organization_id));
create policy catalog_compatibility_delete on public.catalog_compatibility for delete to authenticated
  using (private.can_publish_catalog(supplier_organization_id));

create policy catalog_sources_select on public.catalog_sources for select to authenticated
  using (exists (select 1 from public.catalog_products p where p.id = product_id));
create policy catalog_sources_write on public.catalog_sources for insert to authenticated
  with check (private.can_publish_catalog(supplier_organization_id));
create policy catalog_sources_delete on public.catalog_sources for delete to authenticated
  using (private.can_publish_catalog(supplier_organization_id));

create policy catalog_private_notes_select on public.catalog_private_notes for select to authenticated
  using (private.is_org_member(organization_id));
create policy catalog_private_notes_insert on public.catalog_private_notes for insert to authenticated
  with check (
    private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager'])
    and exists (select 1 from public.catalog_products p where p.id = product_id));
create policy catalog_private_notes_update on public.catalog_private_notes for update to authenticated
  using (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']))
  with check (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']));
create policy catalog_private_notes_delete on public.catalog_private_notes for delete to authenticated
  using (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']));

create policy recommendation_feedback_select on public.recommendation_feedback for select to authenticated
  using (private.is_org_member(organization_id));
create policy recommendation_feedback_insert on public.recommendation_feedback for insert to authenticated
  with check (
    private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager'])
    and exists (select 1 from public.catalog_products p where p.id = product_id));
create policy recommendation_feedback_update on public.recommendation_feedback for update to authenticated
  using (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']))
  with check (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']));
create policy recommendation_feedback_delete on public.recommendation_feedback for delete to authenticated
  using (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']));

create policy supplier_inquiries_select on public.supplier_inquiries for select to authenticated
  using (private.is_org_member(organization_id) or private.is_org_member(supplier_organization_id));
create policy supplier_inquiries_insert on public.supplier_inquiries for insert to authenticated
  with check (private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']));
create policy supplier_inquiries_update on public.supplier_inquiries for update to authenticated
  using (
    private.has_org_role(supplier_organization_id, array['owner', 'admin'])
    or private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']))
  with check (
    private.has_org_role(supplier_organization_id, array['owner', 'admin'])
    or private.has_org_role(organization_id, array['owner', 'admin', 'equipment_manager']));

-- -----------------------------------------------------------------------------
-- 20261110120600_hardening.sql
-- -----------------------------------------------------------------------------

-- TenderMed Intelligence platform – privilege hardening
--
-- Supabase grants EXECUTE on new public functions to anon and authenticated
-- through default privileges; `revoke ... from public` does not remove those
-- explicit grants. accept_invitation already refuses anonymous callers
-- (TM_NOT_AUTHENTICATED), but anon should not be able to call it at all.
-- tests/db/security.test.ts checks that only get_invitation_preview remains
-- callable by anon.

revoke execute on function public.accept_invitation(bytea) from anon;

-- Profiles for accounts that existed before the platform migrations (the
-- profile trigger only covers accounts created afterwards).
insert into public.profiles (id, email, full_name)
select u.id, lower(u.email), left(nullif(btrim(coalesce(u.raw_user_meta_data ->> 'full_name', '')), ''), 120)
from auth.users u
where u.email is not null
on conflict (id) do nothing;

-- Zapis v zgodovino migracij Supabase CLI (samo če ta tabela obstaja), da
-- poznejši `supabase db push` teh migracij ne poskuša ponoviti.
do $history$
begin
  if to_regclass('supabase_migrations.schema_migrations') is not null then
    insert into supabase_migrations.schema_migrations (version, name)
    values ('20261110120000', 'platform_foundation'),
           ('20261110120100', 'equipment'),
           ('20261110120200', 'service_collaboration'),
           ('20261110120300', 'documents'),
           ('20261110120400', 'notifications'),
           ('20261110120500', 'catalog'),
           ('20261110120600', 'hardening')
    on conflict do nothing;
  end if;
end;
$history$;

commit;

-- Preverjanje po uveljavitvi (samo branje).
select preverjanje, case when ok then 'OK' else 'NAPAKA' end as rezultat
from (
  values
    ('Tabele platforme obstajajo',
      (select count(*) from information_schema.tables where table_schema = 'public'
        and table_name in ('organizations', 'equipment', 'maintenance_plans', 'service_requests', 'documents',
                           'notifications', 'email_outbox', 'catalog_products', 'supplier_inquiries', 'audit_events')) = 10),
    ('RLS je vklopljen na vseh tabelah v shemi public',
      not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                  where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity)),
    ('Zasebno vedro »documents« obstaja',
      exists (select 1 from storage.buckets where id = 'documents' and not public)),
    ('Anonimna vloga lahko kliče samo predogled povabila',
      not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                  where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
                    and p.proname in ('accept_invitation', 'bootstrap_organization', 'claim_outbox', 'generate_due_reminders'))),
    ('Funkcija za prvo organizacijo obstaja',
      to_regprocedure('public.bootstrap_organization(text, text, text, bytea)') is not null)
) as checks(preverjanje, ok);
