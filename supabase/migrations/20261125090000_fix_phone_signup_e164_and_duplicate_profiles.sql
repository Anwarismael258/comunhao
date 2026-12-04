-- Keep Auth numbers canonical and profile numbers in E.164 format.
create or replace function public.bootstrap_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = public, auth
as $function$
declare
  v_role text := coalesce(new.raw_user_meta_data ->> 'role', 'client');
  v_full_name text := coalesce(new.raw_user_meta_data ->> 'full_name', 'Membro');
  v_phone text := public.normalize_phone_auth_number(coalesce(new.raw_user_meta_data ->> 'phone', new.phone));
begin
  insert into public.profiles (id, user_id, full_name, phone, role, kyc_completed, kyc_status, staff_active, created_at, updated_at)
  values (new.id, new.id, v_full_name, case when v_phone = '' then null else '+' || v_phone end,
    v_role, v_role <> 'courier', case when v_role = 'courier' then 'pending' else 'approved' end,
    true, now(), now())
  on conflict (id) do update set full_name = excluded.full_name, phone = excluded.phone, updated_at = now();
  return new;
exception when others then
  insert into public.user_trigger_errors (trigger_name, user_id, error_message, error_state)
  values ('bootstrap_new_auth_user.profiles', new.id, sqlerrm, sqlstate);
  return new;
end;
$function$;

create or replace function public.register_phone_auth_user(
  p_full_name text, p_phone text, p_password text,
  p_birth_date date default null, p_metadata jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql security definer
set search_path = public, auth, extensions
as $function$
declare uid uuid := gen_random_uuid(); ph text := public.normalize_phone_auth_number(p_phone);
begin
  if nullif(trim(coalesce(p_full_name, '')), '') is null then raise exception 'O nome completo e obrigatorio.'; end if;
  if length(coalesce(p_password, '')) < 6 then raise exception 'A palavra-passe deve ter pelo menos 6 caracteres.'; end if;
  if exists(select 1 from auth.users where public.normalize_phone_auth_number(phone)=ph and deleted_at is null)
     or exists(select 1 from public.profiles where public.normalize_phone_auth_number(phone)=ph)
  then raise exception 'Ja existe uma conta com este numero de telefone.'; end if;
  insert into auth.users(id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at,phone)
  values(uid,'authenticated','authenticated',null,extensions.crypt(p_password,extensions.gen_salt('bf')),
    jsonb_build_object('provider','phone','providers',jsonb_build_array('phone')),
    coalesce(p_metadata,'{}'::jsonb)||jsonb_build_object('sub',uid::text,'full_name',trim(p_full_name),'phone',ph,'birth_date',p_birth_date,'phone_verified',false),now(),now(),ph);
  return jsonb_build_object('user_id',uid,'phone',ph,'requires_otp',true);
end;
$function$;
