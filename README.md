<p align="center">
  <img src="www/assets/icons/icon-192.png" alt="Logo de NEXUS" width="128" height="128">
</p>

<h1 align="center">NEXUS</h1>

<p align="center">
  PWA minimalista de productividad y hábitos: registra hábitos diarios, objetivos y metas,<br>
  mide tu constancia (porcentaje de hoy y racha) y concéntrate con un Flip Clock en Focus.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/PWA-5A0FC8?style=for-the-badge&logo=pwa&logoColor=white" alt="PWA">
  <img src="https://img.shields.io/badge/HTML5-E34F26?style=for-the-badge&logo=html5&logoColor=white" alt="HTML5">
  <img src="https://img.shields.io/badge/CSS3-1572B6?style=for-the-badge&logo=css3&logoColor=white" alt="CSS3">
  <img src="https://img.shields.io/badge/JavaScript-F7DF1E?style=for-the-badge&logo=javascript&logoColor=black" alt="JavaScript">
  <img src="https://img.shields.io/badge/Supabase-3ECF8E?style=for-the-badge&logo=supabase&logoColor=white" alt="Supabase">
  <img src="https://img.shields.io/badge/Deno-000000?style=for-the-badge&logo=deno&logoColor=white" alt="Deno Edge Functions">
  <img src="https://img.shields.io/badge/Resend-000000?style=for-the-badge&logo=resend&logoColor=white" alt="Resend">
  <img src="https://img.shields.io/badge/Netlify-00C7B7?style=for-the-badge&logo=netlify&logoColor=white" alt="Netlify">
  <img src="https://img.shields.io/badge/GitHub_Actions-2088FF?style=for-the-badge&logo=githubactions&logoColor=white" alt="GitHub Actions">
</p>

---

## Características principales

- **Hábitos, Objetivos y Metas:** crea, edita (pulsación larga o clic derecho) y elimina con confirmación; un toque corto marca el elemento.
- **Dashboard y Analytics:** porcentaje completado hoy, racha de días, mapa de calor y gráficas (Chart.js local). Sin XP, rangos ni niveles.
- **Focus:** Flip Clock mecánico con animación 3D sobre fondo negro, con tres modos: **Reloj** (12H/24H), **Cronómetro** y **Temporizador** (presets 5/15/25/50 min o personalizado). Pantalla completa (también en iOS), sonido al terminar, notas rápidas y *Screen Wake Lock* para que la pantalla no se apague.
- **Acceso por usuario + código** (sin Supabase Auth), con sesión persistente y bienvenida personalizada.
- **Recuperación de código por correo:** el correo es opcional al registrarse; al olvidar el código se envía un código temporal (15 min, 5 intentos) mediante una Edge Function y Resend.
- **Offline y PWA instalable:** Service Worker con precarga, guardado local inmediato, cola `pending_sync` que se sube al volver la red, aviso «Nueva versión disponible» y sincronización silenciosa entre dispositivos.
- **Temas:** Claro, Oscuro o Automático (claro de 7:00 a 17:00).
- **Recordatorios:** Web Notifications API (solo se disparan con la app abierta).
- **Interfaz minimalista estilo iOS** en blanco y negro, en español, respetando `prefers-reduced-motion`.

## Arquitectura y estructura del proyecto

```
APP/
├── www/                              # PWA publicada en Netlify
│   ├── index.html                    # App completa (UI + lógica)
│   ├── sw.js                         # Service Worker (offline y actualizaciones)
│   ├── manifest.json                 # Manifest PWA
│   └── assets/                       # Iconos, fuentes y JS locales
├── supabase/
│   └── functions/
│       └── send-recovery-email/      # Edge Function (Deno) de recuperación por correo
├── .github/workflows/
│   └── deploy-supabase.yml           # Despliega las Edge Functions
├── schema_rls.sql                    # Tabla, RLS y RPC base (hunter_login, hunter_save, hunter_change_code)
├── supabase_recovery_migration.sql   # Columnas y RPC de recuperación por correo
├── scripts/fetch-fonts.js            # Descarga las fuentes a www/assets/fonts
├── CLAUDE.md                         # Reglas del proyecto para Claude Code
└── package.json
```

**Backend:** la app no usa Supabase Auth. El acceso a la tabla `hunter_unified` es solo mediante funciones RPC `SECURITY DEFINER` que verifican el código (hash bcrypt con pgcrypto); `anon` no tiene acceso directo y RLS está activo sin policies. Por compatibilidad, los nombres internos (`hunter_*`, claves de `localStorage`) no se renombran.

## Flujo CI/CD automático

```
git push origin main
   ├─► Netlify ─────────────► publica www/ (sin build)
   └─► GitHub Actions ──────► supabase functions deploy send-recovery-email
                              (solo si el push cambia supabase/**)
```

- **Netlify** publica la carpeta `www/` en cada push a `main`.
- **GitHub Actions** ([deploy-supabase.yml](.github/workflows/deploy-supabase.yml)) despliega la Edge Function cuando cambian archivos en `supabase/**`.
- El SQL (`schema_rls.sql`, `supabase_recovery_migration.sql`) **no** se despliega solo: se pega en el SQL Editor de Supabase.
- Al modificar `www/`, sube `CACHE_NAME` en [www/sw.js](www/sw.js) para que los clientes reciban la versión nueva.

## Configuración y secretos necesarios

Solo nombres; nunca subas valores al repositorio.

| Nombre | Dónde se configura | Uso |
|---|---|---|
| `SUPABASE_ACCESS_TOKEN` | GitHub → Settings → Secrets and variables → Actions | Autoriza a la CLI de Supabase en el workflow |
| `SUPABASE_PROJECT_ID` | GitHub Secrets | Referencia del proyecto Supabase a desplegar |
| `SUPABASE_DB_PASSWORD` | GitHub Secrets (opcional) | Solo si se activa `supabase db push` en el workflow |
| `RESEND_API_KEY` | Supabase → Edge Functions → Secrets | Envío de correos con Resend |
| `RESEND_FROM` | Supabase Secrets (opcional) | Remitente, p. ej. `NEXUS <no-reply@tudominio.com>` |
| `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY` | Supabase (los inyecta automáticamente en las Edge Functions) | Acceso de la función a la base de datos |

La clave `anon` de Supabase es pública y va en `www/index.html`. La Content-Security-Policy solo permite conectar a tu proyecto Supabase: si cambias de proyecto, actualiza `connect-src`.

## Desarrollo local

```bash
npm install            # primera vez
npm run dev            # sirve www/ en http://localhost:3000
node scripts/fetch-fonts.js   # (opcional) vuelve a descargar las fuentes
```

Requiere Node.js. Para instalar la PWA en iPhone: Safari → Compartir → Añadir a pantalla de inicio.

Para preparar Supabase desde cero, ejecuta en el SQL Editor primero `schema_rls.sql` y después `supabase_recovery_migration.sql`, y configura los secretos de Resend en Supabase.

## Notas

- Las carpetas `_backup_*` son copias previas a cada refactor, están ignoradas por Git y pueden borrarse.
- Las notificaciones solo funcionan mientras la pestaña o la PWA está abierta (sin servidor push).
