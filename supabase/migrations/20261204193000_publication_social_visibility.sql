drop policy if exists "Users can read own reactions and aggregate allowed"
  on public.pastoral_publication_reactions;

create policy "Members can read publication reactions"
  on public.pastoral_publication_reactions
  for select
  to authenticated
  using (
    exists (
      select 1
      from public.pastoral_publications publication
      where publication.id = pastoral_publication_reactions.publication_id
        and public.can_view_pastoral_publication(publication.id, auth.uid())
    )
  );
