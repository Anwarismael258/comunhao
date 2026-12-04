-- Open churches accept new members immediately; invite-only churches remain restricted.
create or replace function comunhao.request_comunhao_membership(p_church_id uuid)
returns comunhao.memberships
language plpgsql security definer
set search_path = core, comunhao, auth, public
as $function$
declare result comunhao.memberships; join_mode text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  perform comunhao.ensure_comunhao_member_role();
  select member_join_mode into join_mode from comunhao.church_settings where church_id=p_church_id;
  if not found then raise exception 'Church is not available for membership.'; end if;
  if coalesce(join_mode,'open')='invite_only' then raise exception 'Esta igreja aceita membros apenas por convite.'; end if;
  insert into comunhao.memberships(church_id,user_id,profile_id,role,status,joined_at,approved_at,updated_at)
  values(p_church_id,auth.uid(),auth.uid(),'member','active',now(),now(),now())
  on conflict(church_id,user_id) do update set
    status=case when comunhao.memberships.status in ('blocked','suspended','removed') then comunhao.memberships.status else 'active' end,
    approved_at=case when comunhao.memberships.status in ('blocked','suspended','removed') then comunhao.memberships.approved_at else coalesce(comunhao.memberships.approved_at,now()) end,
    updated_at=now()
  returning * into result;
  return result;
end;
$function$;
