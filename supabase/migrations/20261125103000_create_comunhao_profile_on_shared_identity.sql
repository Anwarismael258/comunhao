-- A phone may have several app profiles, but all reuse the central Auth id.
-- Create the Comunhao app profile without creating another wallet.
create or replace function public.register_phone_auth_user(
  p_full_name text, p_phone text, p_password text,
  p_birth_date date default null, p_metadata jsonb default '{}'::jsonb
)
returns jsonb language plpgsql security definer
set search_path = public, auth, extensions
as $function$
declare uid uuid; ph text := public.normalize_phone_auth_number(p_phone);
  nm text := nullif(trim(coalesce(p_full_name,'')), ''); existing_profile_id uuid;
begin
  if nm is null then raise exception 'O nome completo e obrigatorio.'; end if;
  if length(coalesce(p_password,'')) < 6 then raise exception 'A palavra-passe deve ter pelo menos 6 caracteres.'; end if;
  select p.id into existing_profile_id from public.profiles p
    where public.normalize_phone_auth_number(p.phone)=ph order by p.created_at limit 1;
  select u.id into uid from auth.users u
    where (u.phone is not null and public.normalize_phone_auth_number(u.phone)=ph)
       or u.id=existing_profile_id order by u.created_at limit 1;
  if uid is null then
    uid := gen_random_uuid();
    insert into auth.users(id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at,phone)
    values(uid,'authenticated','authenticated',null,extensions.crypt(p_password,extensions.gen_salt('bf')),
      jsonb_build_object('provider','phone','providers',jsonb_build_array('phone')),
      coalesce(p_metadata,'{}'::jsonb)||jsonb_build_object('sub',uid::text,'full_name',nm,'phone',ph,'birth_date',p_birth_date,'phone_verified',false),now(),now(),ph);
  else
    update auth.users set phone=ph, encrypted_password=extensions.crypt(p_password,extensions.gen_salt('bf')),
      raw_user_meta_data=coalesce(raw_user_meta_data,'{}'::jsonb)||jsonb_build_object('phone',ph,'phone_verified',false,'full_name',nm), updated_at=now()
      where id=uid;
  end if;
  insert into comunhao.profiles(id,full_name,phone,birth_date,created_at)
    values(uid,nm,'+'||ph,p_birth_date,now())
    on conflict(id) do update set full_name=excluded.full_name, phone=excluded.phone,
      birth_date=coalesce(excluded.birth_date,comunhao.profiles.birth_date);
  return jsonb_build_object('user_id',uid,'phone',ph,'requires_otp',true,'existing_identity',existing_profile_id is not null);
end;
$function$;
