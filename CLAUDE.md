# NEXUS — guía para Claude

## Arquitectura
- `www/` — la PWA (HTML/CSS/JS en `www/index.html`, assets en `www/assets/`). Es lo que se publica en **Netlify**.
- `www/sw.js` — Service Worker de la PWA: precarga offline y aviso de «Nueva versión disponible». Las versiones nuevas esperan hasta que el usuario pulse «Actualizar».
- `supabase/functions/` — Edge Functions (p. ej. `send-recovery-email`). Se despliegan con GitHub Actions (`.github/workflows/deploy-supabase.yml`) al cambiar `supabase/**` en `main`.
- `schema_rls.sql` y `supabase_recovery_migration.sql` — SQL que se ejecuta a mano en el SQL Editor de Supabase. El acceso a datos es solo por RPC (`hunter_login`, `hunter_save`, `hunter_change_code`, …).

## Reglas
1. **Cada vez que modifiques `www/`, incrementa `CACHE_NAME` en `www/sw.js`** (los cachés viejos se borran al activar la nueva versión).
2. **Al finalizar y verificar cada cambio:** ejecuta `git status`, haz `git add` de los archivos correspondientes, crea un commit descriptivo en español y haz `git push origin main` automáticamente para disparar el despliegue en Netlify y Supabase.
3. No renombres propiedades internas del estado, claves de `localStorage` ni campos JSON enviados a Supabase (compatibilidad con datos existentes).
4. Antes de editar `www/index.html` en cambios grandes, deja un respaldo en `_backup_antes_<tema>/`.

## Secrets de GitHub necesarios
`SUPABASE_ACCESS_TOKEN`, `SUPABASE_PROJECT_ID` (y `SUPABASE_DB_PASSWORD` si se activa `supabase db push`).
