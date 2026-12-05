# NEXUS

Aplicación web (PWA) minimalista de productividad y hábitos. Permite registrar hábitos diarios, objetivos y metas, medir tu constancia (porcentaje de hoy y racha) y ver analíticas de progreso.

- **Idioma de la interfaz:** español
- **Publicación:** sitio estático, la carpeta a desplegar es `www/`

## Stack

| Capa | Tecnología |
|---|---|
| UI | HTML/CSS/JS en un único archivo ([www/index.html](www/index.html)) |
| Gráficas | Chart.js (local, `www/assets/js`) |
| PWA | [www/manifest.json](www/manifest.json), instalable en móvil y escritorio |
| Dígitos del Flip Clock | Oswald (local, `www/assets/fonts/oswald-bold.ttf`) |
| Recordatorios | Web Notifications API ([www/assets/js/web-notifications.js](www/assets/js/web-notifications.js)) |
| Backend | Supabase (tabla `hunter_unified` + funciones RPC) |

## Estructura del proyecto

```
APP/
├── www/                          # Carpeta publicable (hosting estático)
│   ├── sw.js                     # Service Worker (offline)
│   ├── index.html                # App completa (UI + lógica)
│   ├── manifest.json             # Manifest PWA
│   └── assets/                   # Fuentes, icono y JS locales
│       └── js/web-notifications.js
├── scripts/fetch-fonts.js        # Descarga las fuentes de Google a www/assets/fonts
├── schema_rls.sql                # Seguridad de Supabase (RLS + funciones RPC)
└── package.json
```

## Diseño

Sin XP, rangos ni niveles: el progreso se mide con el porcentaje completado hoy, la racha de días y los hábitos cumplidos.

Interfaz minimalista estilo iOS, en blanco y negro: tarjetas blancas de 20px de radio, botones de píldora negros, barra de navegación inferior translúcida e iconos de trazo. El color se conserva solo en tres sitios: las gráficas, los días marcados del mapa de calor de Analytics y el Flip Clock de FOCUS, que mantiene su modo oscuro.

**Temas:** el botón de engranaje de la cabecera abre Configuración > Tema (Claro, Oscuro o Automático). En Automático, el tema es claro de 7:00 a 17:00 y oscuro de 17:01 a 6:59, según la hora del dispositivo, y se reevalúa cada 60 s y al volver a la pestaña. La preferencia se guarda en `localStorage` (`hunter_theme_mode`) y se aplica desde el `<head>` para evitar parpadeos.

## Funcionalidades

Pestañas: **Inicio** (dashboard), **Hábitos**, **Analytics**, **Objetivos**, **Metas** y **Focus**. Configuración (engranaje de la cabecera) reúne Cuenta (editar nombre y edad, cambiar código de acceso), Información personal, Apariencia (tema), Notificaciones y Cerrar sesión.

- Los datos de XP/rango antiguos que ya existan en la base de datos se conservan sin usarse: la app ya no los envía en `hunter_save`.
- Recordatorio diario configurable (Configuración > Notificaciones) y avisos de vencimiento de objetivos/metas a las 9:00.
- **Focus:** Flip Clock mecánico con animación 3D, sobre fondo negro y con modo pantalla completa. Tiene tres modos:
  - **Reloj:** formato 12H/24H (AM/PM solo en 12H).
  - **Cronómetro:** inicia, pausa y reinicia.
  - **Temporizador:** presets 5/15/25/50 min o tiempo personalizado. Al terminar suena un tono (Web Audio API) y avisa con notificación visual y, si hay permiso, web.
  - En cronómetro y temporizador las tarjetas grandes muestran HH:MM y las pequeñas los segundos. El switch "Segundos" oculta o muestra esas tarjetas.
  - Las preferencias (formato, segundos y último modo) se guardan en `localStorage`.
- Tecla `Escape` cierra el modal de perfil.

### Notificaciones: limitación importante

Se usa la Web Notifications API, sin servidor push ni service worker. Los avisos **solo se disparan mientras la pestaña o la PWA está abierta**. El permiso se solicita al guardar el recordatorio diario en Configuración.

## Modo offline (PWA)

`www/sw.js` precarga los archivos estáticos locales y los sirve con stale-while-revalidate, así que la app abre al instante incluso sin red. Las llamadas a Supabase nunca se cachean (van siempre a la red). Para publicar una versión nueva de los archivos, sube `CACHE_NAME` en `sw.js` (los cachés viejos se borran al activarse).

Cada cambio se guarda de inmediato en `localStorage` (respaldo + copia local). Si no hay conexión o falla `hunter_save`, queda marcado `pending_sync` y se sube solo al volver la red (evento `online`, al abrir la app y con un reintento cada 30 s). Una píldora discreta muestra "Sin conexión · Guardado local" y luego "Sincronizado". Con la sesión guardada, la app también abre sin conexión desde la copia local. Al cerrar sesión se borra todo lo local del usuario.

Para instalarla en iPhone: Safari > Compartir > Añadir a pantalla de inicio (incluye meta etiquetas de iOS, zonas seguras e icono `apple-touch-icon`).

## Notas rápidas (Focus)

En Focus, el botón "Notas" abre una hoja flotante con un área de texto con guardado automático (400 ms). Se guarda en `localStorage` (`focus_quick_notes`) y dentro de `profile.quickNotes` en la cuenta, sin cambiar el esquema de Supabase. "Limpiar" pide un segundo toque; se cierra con el botón, fuera de la hoja o Escape.

## Editar y eliminar

En hábitos, objetivos y metas se mantiene pulsado un elemento (~0,5 s; con ratón también clic derecho) para abrir un menú con Editar y Eliminar. Eliminar pide confirmación. Un toque corto sigue marcando el elemento y hacer scroll no abre el menú.

## Animaciones

Sistema de movimiento estilo iOS con variables `--ios-ease`, `--ios-spring`, `--ios-pop` y `--ios-t-fast/base/sheet`: entrada de pestañas y tarjetas en cascada, modales con desenfoque, check con efecto resorte, altas y bajas animadas de hábitos, objetivos y metas, barras de progreso, heatmap, gráficas y sacudida del login con código incorrecto. Solo se animan `transform`, `opacity` y `filter` (el blur se quita al terminar), salvo el acordeón de Actividad reciente, que usa `grid-template-rows`. Con `prefers-reduced-motion` se desactivan. El Flip Clock de FOCUS queda aislado de estas animaciones.

## Acceso y bienvenida

La pantalla de acceso usa nombre de usuario + código de acceso. Si el usuario es nuevo se muestra "Hola {usuario}, a partir de ahora todo va a cambiar... Es bueno tenerte aquí."; si ya existía, "Hola de nuevo {usuario}. Es bueno tenerte aquí." El texto entra letra por letra (palabras enteras, sin cortes de línea a media palabra). La app distingue ambos casos con el campo `status` que ya devuelve `hunter_login` (`created` u `ok`). El overlay se cierra solo a los ~2,5 s o con un toque.

**Sesión persistente:** al entrar, el usuario y el código se guardan en `localStorage` (`app_saved_session`) y la app los revalida con `hunter_login` al abrirse, sin mostrar el login ni la bienvenida. Si el código ya no es válido se borran y se pide acceso de nuevo; "Salir" los elimina. Ten en cuenta que quien tenga acceso al navegador del dispositivo puede leer esos datos: no actives la sesión en equipos compartidos. El formulario de acceso es un `<form>` estándar, así que el navegador y los gestores de contraseñas ofrecen guardar y autocompletar.

**Actividad reciente** está oculta por defecto; el icono de ojo la muestra u oculta.

## Backend y seguridad (Supabase)

Por compatibilidad, los nombres internos de la base de datos no cambian (tabla `hunter_unified`, funciones `hunter_*`). La app **no usa Supabase Auth**. El login es propio: `hunter_id` (el nombre de usuario) + código de acceso, guardado como hash bcrypt (pgcrypto) en `public.hunter_unified`.

Como la anon key es pública, [schema_rls.sql](schema_rls.sql) aplica este diseño:

1. Se revoca todo acceso directo a la tabla para `anon` y `authenticated`.
2. RLS queda habilitado, sin policies.
3. Todo acceso pasa por funciones RPC `SECURITY DEFINER` que verifican el código de acceso: `hunter_login`, `hunter_save` y `hunter_change_code`.

Para aplicarlo, pega el contenido de `schema_rls.sql` en el SQL Editor de Supabase y ejecútalo.

## Desarrollo local

```bash
npm run dev      # sirve www/ en http://localhost:3000
```

Requiere Node.js. Para descargar de nuevo las fuentes locales: `node scripts/fetch-fonts.js`.

## Despliegue (Netlify u otro hosting estático)

- **Directorio de publicación:** `www`
- **Comando de build:** ninguno

La Content-Security-Policy de `index.html` solo permite conectar a `https://dpjzilyiiiijastbimzx.supabase.co`; si cambias de proyecto Supabase, actualiza `connect-src`.

## Notas

- Las carpetas `_backup_*` contienen copias previas a cada refactor y pueden borrarse.
- El proyecto no está bajo control de versiones (no es un repositorio git).

## Wake Lock, actualizaciones y sincronización
- **Focus mantiene la pantalla encendida** (Screen Wake Lock API) mientras el cronómetro o el temporizador corren o Focus está en pantalla completa; se libera al pausar, salir de pantalla completa o cambiar de pestaña, y se vuelve a pedir al regresar a la app.
- **Actualizaciones:** la versión nueva del Service Worker queda en espera y aparece la píldora «Nueva versión disponible · Actualizar»; al pulsar se envía `SKIP_WAITING` y la app se recarga. Sube `CACHE_NAME` en `www/sw.js` en cada despliegue.
- **Sincronización silenciosa:** al volver a la app (visibilitychange/focus, con cooldown de 20 s) se suben primero los cambios locales pendientes (`pending_sync`); si no hay, se consulta `hunter_login` y, solo si los datos difieren, se actualiza el estado y se repinta sin tocar la pestaña activa ni el reloj de Focus.
