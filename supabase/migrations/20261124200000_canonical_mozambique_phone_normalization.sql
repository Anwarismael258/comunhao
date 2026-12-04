-- Accept local Mozambican numbers (9 digits) and canonicalize them to +258
-- before matching Auth users, profiles, OTPs, and sending SMS.
create or replace function public.normalize_phone_auth_number(
  p_phone text
)
returns text
language sql
immutable
set search_path = public
as $$
  select case
    when regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g') like '258%'
      then regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g')
    when length(regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g')) = 9
      then '258' || regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g')
    else regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g')
  end;
$$;

create or replace function comunhao.normalize_phone_auth_number(
  p_phone text
)
returns text
language sql
immutable
set search_path = comunhao, public
as $$
  select public.normalize_phone_auth_number(p_phone);
$$;
