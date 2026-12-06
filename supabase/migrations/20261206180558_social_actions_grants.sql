-- Let authenticated users submit social actions while RLS policies continue
-- to enforce ownership, membership, and publication visibility.
grant insert on public.pastoral_publication_reactions to authenticated;
grant insert on public.pastoral_publication_comments to authenticated;
grant insert on comunhao.community_post_reactions to authenticated;
grant insert on comunhao.community_post_comments to authenticated;
grant select on comunhao.community_post_reactions to authenticated;
grant select on comunhao.community_post_comments to authenticated;
