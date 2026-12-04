create or replace function public.request_phone_password_reset_otp(p_phone text)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, extensions
as $$
declare
  normalized_phone text := public.normalize_phone_auth_number(p_phone);
  user_id uuid;
  otp_code text := lpad((floor(random() * 1000000))::int::text, 6, '0');
begin
  select u.id into user_id
  from auth.users u
  left join public.profiles p on p.id = u.id
  where u.deleted_at is null
    and (u.phone = normalized_phone or p.phone = normalized_phone)
  limit 1;
  if user_id is null then raise exception 'Nao existe nenhuma conta associada a este numero.'; end if;
  update public.phone_auth_otps set status = 'cancelled'
    where phone = normalized_phone and status = 'pending';
  insert into public.phone_auth_otps(auth_user_id, phone, purpose, otp_hash, attempts, status, last_sent_at, expires_at)
  values(user_id, normalized_phone, 'password_reset', encode(extensions.digest(normalized_phone || ':' || otp_code, 'sha256'),'hex'), 0, 'pending', now(), now() + interval '10 minutes');
  perform public.send_sms_via_mozesms(normalized_phone, format('Comunhao: codigo para nova palavra-passe: %s', otp_code));
  return jsonb_build_object('phone', normalized_phone, 'expires_in_seconds', 600);
end;
$$;

create or replace function public.reset_phone_password_with_otp(p_phone text, p_token text, p_new_password text)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, extensions
as $$
declare
  normalized_phone text := public.normalize_phone_auth_number(p_phone);
  otp_row public.phone_auth_otps%rowtype;
  user_id uuid;
begin
  if length(coalesce(p_new_password,'')) < 6 then raise exception 'A palavra-passe deve ter pelo menos 6 caracteres.'; end if;
  select * into otp_row from public.phone_auth_otps
    where phone = normalized_phone and purpose = 'password_reset' and status = 'pending'
      and expires_at > now() order by created_at desc limit 1;
  if otp_row.id is null or otp_row.otp_hash <> encode(extensions.digest(normalized_phone || ':' || p_token, 'sha256'),'hex') then
    raise exception 'Codigo OTP invalido ou expirado.';
  end if;
  user_id := otp_row.auth_user_id;
  update auth.users set encrypted_password = extensions.crypt(p_new_password, extensions.gen_salt('bf')), updated_at = now() where id = user_id;
  update public.phone_auth_otps set status = 'used', verified_at = now() where id = otp_row.id;
  return jsonb_build_object('updated', true);
end;
$$;

grant execute on function public.request_phone_password_reset_otp(text) to anon, authenticated;
grant execute on function public.reset_phone_password_with_otp(text, text, text) to anon, authenticated;
