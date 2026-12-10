-- Ensure the two mobile clients can address the private Comunhao schema.
-- Birthday notifications are private to the member and deduplicated per year.
grant update (birth_date) on comunhao.profiles to authenticated;
drop policy if exists "Members update own birthday" on comunhao.profiles;
create policy "Members update own birthday"
  on comunhao.profiles
  for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

create or replace function comunhao.enqueue_member_birthday_notifications()
returns integer
language plpgsql
security definer
set search_path = comunhao, public, auth, extensions
as $$
declare
  local_day date := timezone('Africa/Maputo', now())::date;
  inserted_count integer := 0;
begin
  insert into comunhao.internal_notifications (
    recipient_profile_id,
    church_id,
    title,
    message,
    notification_type,
    priority,
    reference_table,
    reference_id,
    action_route,
    metadata
  )
  select distinct
    profile.id,
    membership.church_id,
    'Feliz aniversário, ' || coalesce(nullif(trim(profile.full_name), ''), 'irmão/irmã') || '!',
    'A Comunhão deseja-te um dia cheio de alegria, paz e bênçãos. Que Deus te acompanhe neste novo ano de vida.',
    'birthday',
    'normal',
    'member_birthday_' || to_char(local_day, 'YYYY'),
    profile.id,
    'profile',
    jsonb_build_object(
      'birthday', true,
      'birthday_day', to_char(local_day, 'YYYY-MM-DD'),
      'private', true,
      'source', 'comunhao'
    )
  from comunhao.profiles profile
  join comunhao.memberships membership on membership.profile_id = profile.id
  left join comunhao.notification_preferences preference
    on preference.profile_id = profile.id
  where membership.status = 'active'
    and membership.role in ('member', 'visitor')
    and profile.birth_date is not null
    and extract(month from profile.birth_date) = extract(month from local_day)
    and extract(day from profile.birth_date) = extract(day from local_day)
    and coalesce(preference.internal_enabled, true)
    and coalesce((preference.topics ->> 'birthdays')::boolean, true)
  on conflict (recipient_profile_id, notification_type, reference_table, reference_id)
    where reference_table is not null
      and reference_id is not null
      and archived_at is null
    do nothing;

  get diagnostics inserted_count = row_count;
  return inserted_count;
end;
$$;

revoke all on function comunhao.enqueue_member_birthday_notifications()
  from public, anon, authenticated;
grant execute on function comunhao.enqueue_member_birthday_notifications()
  to service_role;

select cron.unschedule(jobid)
from cron.job
where jobname = 'comunhao-member-birthdays';

select cron.schedule(
  'comunhao-member-birthdays',
  '0 5 * * *',
  'select comunhao.enqueue_member_birthday_notifications();'
);

-- Restrict member social writes to active church members, approved posts and
-- reactions/comments enabled by church leadership.
create or replace function comunhao.react_to_community_post(
  p_post_id uuid,
  p_reaction_type text
)
returns comunhao.community_post_reactions
language plpgsql
security definer
set search_path = comunhao, public, auth, extensions
as $$
declare
  reaction_row comunhao.community_post_reactions%rowtype;
  normalized_reaction text := coalesce(nullif(trim(p_reaction_type), ''), 'amen');
begin
  if auth.uid() is null then raise exception 'Authentication required.'; end if;
  if normalized_reaction not in ('amen', 'praying', 'glory', 'built', 'faithful') then
    raise exception 'Unsupported reaction type.';
  end if;
  if not exists (
    select 1 from comunhao.community_posts post
    join comunhao.memberships membership on membership.church_id = post.church_id
    where post.id = p_post_id and post.status = 'approved'
      and membership.profile_id = auth.uid() and membership.status = 'active'
  ) then raise exception 'Community post not available.'; end if;

  insert into comunhao.community_post_reactions(post_id, profile_id, reaction_type)
  values (p_post_id, auth.uid(), normalized_reaction)
  on conflict (post_id, profile_id) do update
    set reaction_type = excluded.reaction_type, updated_at = now()
  returning * into reaction_row;
  return reaction_row;
end;
$$;

create or replace function comunhao.comment_on_community_post(
  p_post_id uuid,
  p_body text,
  p_parent_comment_id uuid default null
)
returns comunhao.community_post_comments
language plpgsql
security definer
set search_path = comunhao, public, auth, extensions
as $$
declare
  comment_row comunhao.community_post_comments%rowtype;
  clean_body text := trim(coalesce(p_body, ''));
begin
  if auth.uid() is null then raise exception 'Authentication required.'; end if;
  if length(clean_body) < 2 or length(clean_body) > 2000 then
    raise exception 'Comment must contain between 2 and 2000 characters.';
  end if;
  if not exists (
    select 1 from comunhao.community_posts post
    join comunhao.memberships membership on membership.church_id = post.church_id
    where post.id = p_post_id and post.status = 'approved'
      and post.comments_enabled
      and membership.profile_id = auth.uid() and membership.status = 'active'
  ) then raise exception 'Community post not available for comments.'; end if;
  if p_parent_comment_id is not null and not exists (
    select 1 from comunhao.community_post_comments parent_comment
    where parent_comment.id = p_parent_comment_id
      and parent_comment.post_id = p_post_id
      and parent_comment.status = 'visible'
  ) then raise exception 'Parent comment not found.'; end if;

  insert into comunhao.community_post_comments(
    post_id, profile_id, parent_comment_id, body
  ) values (
    p_post_id, auth.uid(), p_parent_comment_id, clean_body
  ) returning * into comment_row;
  return comment_row;
end;
$$;

create or replace function comunhao.comment_on_pastoral_publication(
  p_publication_id uuid,
  p_body text,
  p_parent_comment_id uuid default null
)
returns comunhao.pastoral_publication_comments
language plpgsql
security definer
set search_path = comunhao, public, auth, extensions
as $$
declare
  comment_row comunhao.pastoral_publication_comments%rowtype;
  clean_body text := trim(coalesce(p_body, ''));
begin
  if auth.uid() is null then raise exception 'Authentication required.'; end if;
  if length(clean_body) < 2 or length(clean_body) > 2000 then
    raise exception 'Comment must contain between 2 and 2000 characters.';
  end if;
  if not exists (
    select 1
    from comunhao.pastoral_publications publication
    join comunhao.memberships membership on membership.church_id = publication.church_id
    where publication.id = p_publication_id
      and publication.allow_comments
      and membership.profile_id = auth.uid()
      and membership.status = 'active'
      and comunhao.can_view_pastoral_publication(publication.id, auth.uid())
  ) then raise exception 'Publication not available for comments.'; end if;
  if p_parent_comment_id is not null and not exists (
    select 1 from comunhao.pastoral_publication_comments parent_comment
    where parent_comment.id = p_parent_comment_id
      and parent_comment.publication_id = p_publication_id
      and parent_comment.status = 'active'
  ) then raise exception 'Parent comment not found.'; end if;

  insert into comunhao.pastoral_publication_comments(
    publication_id, profile_id, parent_comment_id, body
  ) values (
    p_publication_id, auth.uid(), p_parent_comment_id, clean_body
  ) returning * into comment_row;
  return comment_row;
end;
$$;

create or replace function comunhao.react_to_pastoral_publication(
  p_publication_id uuid,
  p_reaction_type text default 'amen'
)
returns comunhao.pastoral_publication_reactions
language plpgsql
security definer
set search_path = comunhao, public, auth, extensions
as $$
declare
  reaction_row comunhao.pastoral_publication_reactions%rowtype;
  normalized_reaction text := coalesce(nullif(trim(p_reaction_type), ''), 'amen');
begin
  if auth.uid() is null then raise exception 'Authentication required.'; end if;
  if normalized_reaction not in ('amen', 'praying', 'glory', 'built', 'faithful') then
    raise exception 'Unsupported reaction type.';
  end if;
  if not exists (
    select 1 from comunhao.pastoral_publications publication
    join comunhao.memberships membership on membership.church_id = publication.church_id
    where publication.id = p_publication_id
      and publication.allow_reactions
      and membership.profile_id = auth.uid()
      and membership.status = 'active'
      and comunhao.can_view_pastoral_publication(publication.id, auth.uid())
  ) then raise exception 'Publication not available for reactions.'; end if;

  insert into comunhao.pastoral_publication_reactions(
    publication_id, profile_id, reaction_type
  ) values (
    p_publication_id, auth.uid(), normalized_reaction
  ) on conflict (publication_id, profile_id) do update
    set reaction_type = excluded.reaction_type, updated_at = now()
  returning * into reaction_row;
  return reaction_row;
end;
$$;

revoke all on function comunhao.react_to_community_post(uuid, text)
  from public, anon;
revoke all on function comunhao.comment_on_community_post(uuid, text)
  from public, anon;
revoke all on function comunhao.comment_on_community_post(uuid, text, uuid)
  from public, anon;
revoke all on function comunhao.react_to_pastoral_publication(uuid, text)
  from public, anon;
revoke all on function comunhao.comment_on_pastoral_publication(uuid, text, uuid)
  from public, anon;
grant execute on function comunhao.react_to_community_post(uuid, text)
  to authenticated;
grant execute on function comunhao.comment_on_community_post(uuid, text)
  to authenticated;
grant execute on function comunhao.comment_on_community_post(uuid, text, uuid)
  to authenticated;
grant execute on function comunhao.react_to_pastoral_publication(uuid, text)
  to authenticated;
grant execute on function comunhao.comment_on_pastoral_publication(uuid, text, uuid)
  to authenticated;
