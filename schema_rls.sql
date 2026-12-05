-- ============================================================================
-- Hunter System — Supabase Row Level Security & Hardening
-- Proyecto: dpjzilyiiiijastbimzx
-- Tabla:    public.hunter_unified
--
-- CÓMO EJECUTAR:
--   1. Abre el SQL Editor de tu proyecto Supabase.
--   2. Pega el contenido completo de este archivo y ejecútalo.
--   3. Revisa los mensajes NOTICE/ERROR al final para confirmar que todo
--      se aplicó correctamente.
--
-- POR QUÉ ESTE DISEÑO:
--   La app NO usa Supabase Auth (no hay sesión / auth.uid()). El login es un
--   esquema propio de "hunter_id + código de acceso" guardado en la propia
--   tabla. Con la anon key pública, cualquier policy de RLS basada solo en
--   columnas ("USING (hunter_id = ...)") es inútil, porque el cliente podría
--   mandar cualquier hunter_id en el filtro y leer/editar registros ajenos.
--
--   La única forma correcta de aislar cazadores entre sí en este esquema es:
--     a) Revocar TODO acceso directo a la tabla para los roles del cliente
--        (anon/authenticated) — ni SELECT, ni INSERT, ni UPDATE, ni DELETE.
--     b) Exponer únicamente funciones RPC "SECURITY DEFINER" que reciben
--        hunter_id + access_code, verifican el código contra un hash bcrypt
--        (pgcrypto) guardado en el servidor, y solo entonces leen/escriben
--        la fila correspondiente.
--     c) Mantener RLS habilitado y sin policies para anon/authenticated como
--        defensa en profundidad, por si alguna vez se otorgan grants por error.
--
--   Resultado: un cliente que no conoce el código de acceso correcto de un
--   hunter_id no puede leer ni modificar esos datos, ni siquiera con la
--   anon key en la mano (que es pública por diseño en Supabase).
-- ============================================================================

-- 1) Extensión necesaria para hash seguro (bcrypt) del código de acceso.
create extension if not exists pgcrypto;

-- 2) Columna para el hash del código de acceso (nunca se guarda en texto plano).
alter table public.hunter_unified
  add column if not exists access_code_hash text;

-- 3) Migración: si existe la columna antigua en texto plano ("access_code"),
--    genera el hash correspondiente y elimina la columna insegura.
do $$
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'hunter_unified' and column_name = 'access_code'
  ) then
    update public.hunter_unified
      set access_code_hash = crypt(access_code, gen_salt('bf'))
      where access_code_hash is null and access_code is not null;

    alter table public.hunter_unified drop column access_code;
  end if;
end $$;

-- 4) Activar Row Level Security sobre la tabla.
--    NOTA: a propósito NO usamos FORCE ROW LEVEL SECURITY. FORCE aplicaría
--    RLS incluso al dueño de la tabla, y como no definimos ninguna policy
--    (confiamos en las funciones RPC de abajo, no en policies), eso
--    bloquearía también a las propias funciones SECURITY DEFINER que
--    necesitan leer/escribir para el login y el guardado.
alter table public.hunter_unified enable row level security;

-- 5) Revocar TODO privilegio directo sobre la tabla para los roles de cliente.
--    A propósito no se crea ninguna policy de SELECT/INSERT/UPDATE/DELETE
--    para anon/authenticated: sin policies, RLS deniega todo por defecto.
revoke all on table public.hunter_unified from anon, authenticated;
revoke all on table public.hunter_unified from public;

-- ============================================================================
-- 6) Funciones RPC — único camino permitido para leer/escribir datos.
--    Se ejecutan con los privilegios del propietario (SECURITY DEFINER),
--    por lo que sí pueden tocar la tabla aunque anon/authenticated no puedan.
-- ============================================================================

-- Login / registro de cazador. Verifica el código de acceso con bcrypt y
-- devuelve la fila (sin el hash) solo si coincide, o crea un cazador nuevo
-- si el hunter_id no existe todavía.
create or replace function public.hunter_login(p_hunter_id text, p_access_code text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_row public.hunter_unified;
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

    return jsonb_build_object('status', 'created', 'hunter', to_jsonb(v_row) - 'access_code_hash');
  end if;

  if v_row.access_code_hash is null or v_row.access_code_hash <> crypt(p_access_code, v_row.access_code_hash) then
    -- No revelar si el hunter_id existe o no ante un código incorrecto.
    return jsonb_build_object('status', 'invalid_code');
  end if;

  return jsonb_build_object('status', 'ok', 'hunter', to_jsonb(v_row) - 'access_code_hash');
end;
$$;

-- Guardado de progreso. Requiere volver a probar el código de acceso en
-- cada guardado (el cliente nunca recibe ni guarda el hash).
create or replace function public.hunter_save(
  p_hunter_id text,
  p_access_code text,
  p_payload jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_hash text;
begin
  select access_code_hash into v_hash from public.hunter_unified where hunter_id = p_hunter_id;

  if v_hash is null or v_hash <> crypt(p_access_code, v_hash) then
    return jsonb_build_object('status', 'invalid_code');
  end if;

  update public.hunter_unified set
    hunter_name   = coalesce(p_payload->>'hunter_name', hunter_name),
    hunter_age    = coalesce((p_payload->>'hunter_age')::int, hunter_age),
    habits_list   = coalesce(p_payload->'habits_list', habits_list),
    history_logs  = coalesce(p_payload->'history_logs', history_logs),
    total_xp      = coalesce((p_payload->>'total_xp')::numeric, total_xp),
    rank_index    = coalesce((p_payload->>'rank_index')::int, rank_index),
    debuff_active = coalesce((p_payload->>'debuff_active')::boolean, debuff_active),
    missions      = coalesce(p_payload->'missions', missions),
    goals         = coalesce(p_payload->'goals', goals),
    skills        = coalesce(p_payload->'skills', skills),
    profile       = coalesce(p_payload->'profile', profile),
    activity_log  = coalesce(p_payload->'activity_log', activity_log),
    updated_at    = now()
  where hunter_id = p_hunter_id;

  return jsonb_build_object('status', 'ok');
end;
$$;

-- Cambio de código de acceso (opcional, útil si el usuario quiere rotar su código).
create or replace function public.hunter_change_code(
  p_hunter_id text,
  p_old_code text,
  p_new_code text
) returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_hash text;
begin
  if p_new_code is null or length(p_new_code) < 4 then
    return jsonb_build_object('status', 'weak_code');
  end if;

  select access_code_hash into v_hash from public.hunter_unified where hunter_id = p_hunter_id;
  if v_hash is null or v_hash <> crypt(p_old_code, v_hash) then
    return jsonb_build_object('status', 'invalid_code');
  end if;

  update public.hunter_unified
    set access_code_hash = crypt(p_new_code, gen_salt('bf')), updated_at = now()
    where hunter_id = p_hunter_id;

  return jsonb_build_object('status', 'ok');
end;
$$;

-- 7) Bloquear ejecución pública y otorgar EXECUTE solo a los roles de cliente.
--    (Otorgar EXECUTE en una función SECURITY DEFINER es seguro: la función
--    valida el código de acceso antes de tocar ninguna fila.)
revoke all on function public.hunter_login(text, text) from public;
revoke all on function public.hunter_save(text, text, jsonb) from public;
revoke all on function public.hunter_change_code(text, text, text) from public;

grant execute on function public.hunter_login(text, text) to anon, authenticated;
grant execute on function public.hunter_save(text, text, jsonb) to anon, authenticated;
grant execute on function public.hunter_change_code(text, text, text) to anon, authenticated;

-- ============================================================================
-- Verificación rápida (opcional): ejecuta esto y confirma que devuelve 0 filas,
-- es decir, que anon/authenticated no tienen ningún grant directo en la tabla.
-- ============================================================================
-- select grantee, privilege_type
-- from information_schema.role_table_grants
-- where table_name = 'hunter_unified' and grantee in ('anon','authenticated');
