-- ============================================================================
-- NEXUS — Correo de recuperación del código de acceso
-- Ejecutar en: Supabase > SQL Editor (pega todo y pulsa Run). Es idempotente.
-- Requiere haber ejecutado antes schema_rls.sql (tabla public.hunter_unified).
--
-- Diseño:
--  * El login sigue siendo solo usuario + código (hunter_login, mismo contrato).
--  * El correo es opcional a nivel de base de datos; solo sirve para recuperar.
--  * El código de 6 dígitos se guarda como hash bcrypt, caduca en 15 min, permite
--    5 intentos y se borra al usarse.
--  * hunter_create_recovery_code SOLO puede ejecutarla service_role (la Edge
--    Function). Nunca queda expuesta a anon/authenticated, así el cliente no puede
--    pedir el código ni ver el correo de otra cuenta.
-- ============================================================================

create extension if not exists pgcrypto;

-- 1) Columnas nuevas (no tocan datos existentes)
alter table public.hunter_unified
  add column if not exists recovery_email      text,
  add column if not exists recovery_code_hash  text,
  add column if not exists recovery_expires_at timestamptz,
  add column if not exists recovery_attempts   int not null default 0;

-- Un correo por cuenta (permite localizar la cuenta por correo sin ambigüedad)
create unique index if not exists hunter_unified_recovery_email_uq
  on public.hunter_unified (lower(recovery_email)) where recovery_email is not null;

-- 2) hunter_login: mismo comportamiento de siempre, pero sin devolver al cliente
--    los campos secretos de recuperación (sí devuelve recovery_email para mostrarlo
--    en Configuración).
create or replace function public.hunter_login(p_hunter_id text, p_access_code text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_row public.hunter_unified;
  v_hide text[] := array['access_code_hash','recovery_code_hash','recovery_expires_at','recovery_attempts'];
begin
  if p_hunter_id is null or length(trim(p_hunter_id)) = 0
     or p_access_code is null or length(p_access_code) = 0 then
    return jsonb_build_object('status', 'invalid_input');
  end if;

  select * into v_row from public.hunter_unified where hunter_id = p_hunter_id;

  if not found then
    insert into public.hunter_unified (
      hunter_id, access_code_hash, hunter_name, hunter_age,
      habits_list, history_logs, total_xp, rank_index, debuff_active,
      missions, goals, skills, profile, activity_log
    ) values (
      p_hunter_id, crypt(p_access_code, gen_salt('bf')), 'Cazador Desconocido', 18,
      '[]'::jsonb, '{}'::jsonb, 0, 0, false,
      '[]'::jsonb, '[]'::jsonb, '[]'::jsonb, '{}'::jsonb, '[]'::jsonb
    )
    returning * into v_row;

    return jsonb_build_object('status', 'created', 'hunter', to_jsonb(v_row) - v_hide);
  end if;

  if v_row.access_code_hash is null or v_row.access_code_hash <> crypt(p_access_code, v_row.access_code_hash) then
    return jsonb_build_object('status', 'invalid_code');
  end if;

  return jsonb_build_object('status', 'ok', 'hunter', to_jsonb(v_row) - v_hide);
end;
$$;

-- 3) Guardar / cambiar / quitar el correo de recuperación (requiere usuario + código)
create or replace function public.hunter_set_recovery_email(p_user text, p_code text, p_email text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_hash  text;
  v_email text := nullif(lower(trim(coalesce(p_email, ''))), '');
begin
  select access_code_hash into v_hash from public.hunter_unified where hunter_id = p_user;
  if v_hash is null or p_code is null or v_hash <> crypt(p_code, v_hash) then
    return jsonb_build_object('status', 'invalid_code');
  end if;

  if v_email is not null and (length(v_email) > 254 or v_email !~ '^[^\s@]+@[^\s@]+\.[^\s@]{2,}$') then
    return jsonb_build_object('status', 'invalid_email');
  end if;

  if v_email is not null and exists (
    select 1 from public.hunter_unified
    where lower(recovery_email) = v_email and hunter_id <> p_user
  ) then
    return jsonb_build_object('status', 'email_taken');
  end if;

  update public.hunter_unified
     set recovery_email = v_email,
         -- si cambia el correo, cualquier código pendiente deja de valer
         recovery_code_hash = null, recovery_expires_at = null, recovery_attempts = 0,
         updated_at = now()
   where hunter_id = p_user;

  return jsonb_build_object('status', 'ok');
end;
$$;

-- 4) Crear código de recuperación (SOLO service_role / Edge Function).
--    Devuelve {email, code} únicamente si la cuenta existe y tiene correo; si no, {}.
--    Limita a 1 solicitud por minuto y cuenta.
create or replace function public.hunter_create_recovery_code(p_identifier text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_row  public.hunter_unified;
  v_id   text := trim(coalesce(p_identifier, ''));
  v_code text;
begin
  if v_id = '' then return '{}'::jsonb; end if;

  select * into v_row from public.hunter_unified
   where hunter_id = v_id or lower(recovery_email) = lower(v_id)
   limit 1;
  if not found or v_row.recovery_email is null then return '{}'::jsonb; end if;

  -- anti-spam: ya se generó uno hace menos de 1 minuto (caduca en 15)
  if v_row.recovery_expires_at is not null and v_row.recovery_expires_at > now() + interval '14 minutes' then
    return '{}'::jsonb;
  end if;

  v_code := lpad((('x' || encode(gen_random_bytes(4), 'hex'))::bit(32)::bigint % 1000000)::text, 6, '0');

  update public.hunter_unified
     set recovery_code_hash  = crypt(v_code, gen_salt('bf')),
         recovery_expires_at = now() + interval '15 minutes',
         recovery_attempts   = 0
   where hunter_id = v_row.hunter_id;

  return jsonb_build_object('email', v_row.recovery_email, 'code', v_code);
end;
$$;

-- 5) Restablecer el código de acceso con el código recibido por correo
create or replace function public.hunter_reset_code_with_recovery(
  p_identifier text, p_recovery_code text, p_new_code text
) returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_row public.hunter_unified;
  v_id  text := trim(coalesce(p_identifier, ''));
begin
  if p_new_code is null or length(p_new_code) < 4 then
    return jsonb_build_object('status', 'weak_code');
  end if;

  select * into v_row from public.hunter_unified
   where v_id <> '' and (hunter_id = v_id or lower(recovery_email) = lower(v_id))
   limit 1;

  -- Respuesta idéntica para cuenta inexistente, sin código, caducado o incorrecto
  if not found or v_row.recovery_code_hash is null or v_row.recovery_expires_at is null
     or v_row.recovery_expires_at < now() or v_row.recovery_attempts >= 5 then
    if found and v_row.recovery_code_hash is not null then
      update public.hunter_unified
         set recovery_code_hash = null, recovery_expires_at = null, recovery_attempts = 0
       where hunter_id = v_row.hunter_id;
    end if;
    return jsonb_build_object('status', 'invalid_or_expired');
  end if;

  if p_recovery_code is null or v_row.recovery_code_hash <> crypt(trim(p_recovery_code), v_row.recovery_code_hash) then
    update public.hunter_unified set recovery_attempts = recovery_attempts + 1
     where hunter_id = v_row.hunter_id;
    return jsonb_build_object('status', 'invalid_or_expired');
  end if;

  update public.hunter_unified
     set access_code_hash    = crypt(p_new_code, gen_salt('bf')),
         recovery_code_hash  = null,
         recovery_expires_at = null,
         recovery_attempts   = 0,
         updated_at          = now()
   where hunter_id = v_row.hunter_id;

  return jsonb_build_object('status', 'ok', 'hunter_id', v_row.hunter_id);
end;
$$;

-- 6) Permisos
revoke all on function public.hunter_login(text, text)                         from public;
revoke all on function public.hunter_set_recovery_email(text, text, text)      from public;
revoke all on function public.hunter_create_recovery_code(text)                from public, anon, authenticated;
revoke all on function public.hunter_reset_code_with_recovery(text, text, text) from public;

grant execute on function public.hunter_login(text, text)                          to anon, authenticated;
grant execute on function public.hunter_set_recovery_email(text, text, text)       to anon, authenticated;
grant execute on function public.hunter_reset_code_with_recovery(text, text, text) to anon, authenticated;
grant execute on function public.hunter_create_recovery_code(text)                 to service_role;
