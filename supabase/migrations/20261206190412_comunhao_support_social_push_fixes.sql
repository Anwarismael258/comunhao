-- Permit church leaders to inspect member discussion and reactions while
-- keeping each query scoped to churches where the caller has a leadership role.
drop policy if exists "Church leaders can read community comments"
  on comunhao.community_post_comments;
create policy "Church leaders can read community comments"
  on comunhao.community_post_comments
  for select to authenticated
  using (exists (
    select 1
    from comunhao.community_posts post
    where post.id = community_post_comments.post_id
      and comunhao.has_church_role(
        post.church_id,
        array['pastor', 'church_admin', 'leader']::text[],
        auth.uid()
      )
  ));

drop policy if exists "Church leaders can read community post reactions"
  on comunhao.community_post_reactions;
create policy "Church leaders can read community post reactions"
  on comunhao.community_post_reactions
  for select to authenticated
  using (exists (
    select 1
    from comunhao.community_posts post
    where post.id = community_post_reactions.post_id
      and comunhao.has_church_role(
        post.church_id,
        array['pastor', 'church_admin', 'leader']::text[],
        auth.uid()
      )
  ));

drop policy if exists "Church leaders can read comment reactions"
  on comunhao.community_comment_reactions;
create policy "Church leaders can read comment reactions"
  on comunhao.community_comment_reactions
  for select to authenticated
  using (exists (
    select 1
    from comunhao.community_post_comments comment_row
    join comunhao.community_posts post on post.id = comment_row.post_id
    where comment_row.id = community_comment_reactions.comment_id
      and comunhao.has_church_role(
        post.church_id,
        array['pastor', 'church_admin', 'leader']::text[],
        auth.uid()
      )
  ));

create or replace function comunhao.get_community_post_comments(
  p_post_id uuid
)
returns table (
  id uuid,
  post_id uuid,
  profile_id uuid,
  parent_comment_id uuid,
  body text,
  created_at timestamptz,
  profile jsonb
)
language sql
security definer
set search_path = comunhao, public, auth, extensions
as $$
  select
    comment_row.id,
    comment_row.post_id,
    comment_row.profile_id,
    comment_row.parent_comment_id,
    comment_row.body,
    comment_row.created_at,
    jsonb_build_object(
      'full_name', profile.full_name,
      'avatar_url', profile.avatar_url,
      'avatar_storage_path', profile.avatar_storage_path
    ) as profile
  from comunhao.community_post_comments comment_row
  join comunhao.community_posts post on post.id = comment_row.post_id
  left join comunhao.profiles profile on profile.id = comment_row.profile_id
  where comment_row.post_id = p_post_id
    and comment_row.status = 'visible'
    and (
      comunhao.is_super_admin(auth.uid())
      or comunhao.has_church_role(
        post.church_id,
        array['pastor', 'church_admin', 'leader']::text[],
        auth.uid()
      )
      or exists (
        select 1
        from comunhao.memberships membership
        where membership.church_id = post.church_id
          and membership.profile_id = auth.uid()
          and membership.status = 'active'
      )
    )
  order by comment_row.created_at;
$$;

grant execute on function comunhao.get_community_post_comments(uuid)
  to authenticated;

create or replace function comunhao.church_reply_to_community_comment(
  p_post_id uuid,
  p_parent_comment_id uuid,
  p_body text
)
returns comunhao.community_post_comments
language plpgsql
security definer
set search_path = comunhao, public, auth, extensions
as $$
declare
  post_row comunhao.community_posts%rowtype;
  comment_row comunhao.community_post_comments%rowtype;
  response_body text := trim(coalesce(p_body, ''));
begin
  if auth.uid() is null then
    raise exception 'Authentication required.';
  end if;
  if length(response_body) < 2 or length(response_body) > 2000 then
    raise exception 'Reply must contain between 2 and 2000 characters.';
  end if;

  select * into post_row
  from comunhao.community_posts
  where id = p_post_id;
  if not found or post_row.status <> 'approved' or not post_row.comments_enabled then
    raise exception 'Community post is not available for replies.';
  end if;
  if not comunhao.has_church_role(
    post_row.church_id,
    array['pastor', 'church_admin', 'leader']::text[],
    auth.uid()
  ) then
    raise exception 'Church leadership role required.';
  end if;
  if not exists (
    select 1
    from comunhao.community_post_comments parent_comment
    where parent_comment.id = p_parent_comment_id
      and parent_comment.post_id = p_post_id
      and parent_comment.status = 'visible'
  ) then
    raise exception 'Comment is not available for replies.';
  end if;

  insert into comunhao.community_post_comments (
    post_id, profile_id, body, parent_comment_id
  ) values (
    p_post_id, auth.uid(), response_body, p_parent_comment_id
  ) returning * into comment_row;

  return comment_row;
end;
$$;

revoke all on function comunhao.church_reply_to_community_comment(uuid, uuid, text)
  from public, anon;
grant execute on function comunhao.church_reply_to_community_comment(uuid, uuid, text)
  to authenticated;

-- Create the ticket and its first message in one transaction. The source value
-- routes it through the Central's legacy ticket inbox and reply handler.
create or replace function public.submit_comunhao_support_message(
  p_message text,
  p_app_code text
)
returns uuid
language plpgsql
security invoker
set search_path = public, auth, extensions
as $$
declare
  current_user_id uuid := auth.uid();
  normalized_app text;
  sender_role text;
  profile_name text;
  profile_phone text;
  ticket_id uuid;
  message_body text := trim(coalesce(p_message, ''));
begin
  if current_user_id is null then
    raise exception 'Authentication required.';
  end if;
  if length(message_body) < 2 or length(message_body) > 5000 then
    raise exception 'Message must contain between 2 and 5000 characters.';
  end if;

  normalized_app := lower(trim(coalesce(p_app_code, '')));
  if normalized_app not in ('church', 'member', 'members') then
    raise exception 'Unsupported Comunhao app.';
  end if;
  sender_role := case when normalized_app = 'church' then 'church_admin' else 'member' end;
  normalized_app := case when normalized_app = 'church' then 'church' else 'members' end;

  select nullif(trim(full_name), ''), nullif(trim(phone), '')
    into profile_name, profile_phone
  from comunhao.profiles
  where id = current_user_id;

  insert into public.support_tickets (
    external_source,
    opened_by,
    opened_by_role,
    customer_name,
    customer_phone,
    dispute_type,
    reason,
    metadata
  ) values (
    'comunhao',
    current_user_id,
    sender_role,
    profile_name,
    profile_phone,
    'support',
    'Suporte da Comunhao',
    jsonb_build_object(
      'source', 'comunhao',
      'destination', 'deligo_central',
      'app_code', normalized_app
    )
  ) returning id into ticket_id;

  insert into public.support_messages (
    ticket_id, sender_id, sender_name, sender_role, text
  ) values (
    ticket_id,
    current_user_id,
    coalesce(profile_name, case when normalized_app = 'church' then 'Igreja' else 'Membro' end),
    sender_role,
    message_body
  );

  return ticket_id;
end;
$$;

revoke all on function public.submit_comunhao_support_message(text, text)
  from public, anon;
grant execute on function public.submit_comunhao_support_message(text, text)
  to authenticated;

-- The dispatcher and both apps use comunhao.push_device_tokens. Move only the
-- old rows from public; token conflict updates are idempotent.
insert into comunhao.push_device_tokens (
  profile_id, app_code, platform, token, last_seen_at, created_at, updated_at
)
select
  old_token.profile_id,
  old_token.app_code,
  old_token.platform,
  old_token.token,
  old_token.last_seen_at,
  old_token.created_at,
  old_token.updated_at
from public.push_device_tokens old_token
on conflict (token) do update
set profile_id = excluded.profile_id,
    app_code = excluded.app_code,
    platform = excluded.platform,
    last_seen_at = greatest(
      comunhao.push_device_tokens.last_seen_at,
      excluded.last_seen_at
    ),
    updated_at = now();

-- Fan out the public daily scripture only to profiles that registered an
-- Android push token in one of the two Comunhao apps.
create or replace function comunhao.enqueue_daily_scripture_notifications()
returns integer
language plpgsql
security definer
set search_path = comunhao, public, auth, extensions
as $$
declare
  verse_row comunhao.daily_scripture_contents%rowtype;
  inserted_count integer := 0;
  local_date date := timezone('Africa/Maputo', now())::date;
begin
  select * into verse_row
  from comunhao.daily_scripture_contents
  where content_date = local_date
  order by generated_at desc nulls last
  limit 1;

  if not found or nullif(trim(verse_row.scripture_text), '') is null then
    return 0;
  end if;

  insert into comunhao.internal_notifications (
    recipient_profile_id,
    title,
    message,
    notification_type,
    priority,
    reference_table,
    reference_id,
    action_route,
    metadata
  )
  select
    recipient.profile_id,
    'Versiculo do dia',
    coalesce(nullif(trim(verse_row.reference_label), ''), 'Biblia')
      || ' — ' || trim(verse_row.scripture_text),
    'daily_scripture',
    'normal',
    'daily_scripture_contents',
    verse_row.id,
    'prayer',
    jsonb_build_object(
      'reference', verse_row.reference_label,
      'content_date', verse_row.content_date,
      'source', 'comunhao'
    )
  from (
    select distinct token.profile_id
    from comunhao.push_device_tokens token
    where token.app_code in ('members', 'church')
      and token.profile_id is not null
  ) recipient
  where not exists (
    select 1
    from comunhao.internal_notifications existing
    where existing.recipient_profile_id = recipient.profile_id
      and existing.notification_type = 'daily_scripture'
      and existing.reference_table = 'daily_scripture_contents'
      and existing.reference_id = verse_row.id
  );

  get diagnostics inserted_count = row_count;
  return inserted_count;
end;
$$;

revoke all on function comunhao.enqueue_daily_scripture_notifications()
  from public, anon, authenticated;
grant execute on function comunhao.enqueue_daily_scripture_notifications()
  to service_role;

select cron.unschedule(jobid)
from cron.job
where jobname = 'comunhao-daily-scripture-push';

select cron.schedule(
  'comunhao-daily-scripture-push',
  '0 5 * * *',
  'select comunhao.enqueue_daily_scripture_notifications();'
);
