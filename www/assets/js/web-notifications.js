/* Recordatorios web (Web Notifications API). Misma interfaz que usaba el puente
   nativo: window.HunterNotifications. Limitación: sin servidor push ni service
   worker, los avisos solo se disparan mientras la pestaña/PWA está abierta. */
(function () {
  'use strict';
  var supported = typeof window !== 'undefined' && 'Notification' in window;
  var MAX_DELAY = 2147483647; // límite de setTimeout (~24.8 días)
  var timers = {};

  function clearTimer(key) {
    if (timers[key]) { clearTimeout(timers[key]); delete timers[key]; }
  }

  // Solo consulta el permiso: pedirlo exige un gesto del usuario.
  async function init() {
    return supported && Notification.permission === 'granted';
  }

  async function ensurePermission() {
    if (!supported) return false;
    if (Notification.permission === 'granted') return true;
    if (Notification.permission === 'denied') return false;
    try { return (await Notification.requestPermission()) === 'granted'; }
    catch (_e) { return false; }
  }

  function show(title, body) {
    try { new Notification(title, { body: body, icon: './assets/icons/icon-192.png', tag: title + body }); }
    catch (_e) { /* sin soporte en este contexto */ }
  }

  function nextOccurrence(hour, minute) {
    var d = new Date();
    d.setHours(hour, minute, 0, 0);
    if (d.getTime() <= Date.now()) d.setDate(d.getDate() + 1);
    return d;
  }

  function armDaily(hour, minute) {
    clearTimer('daily');
    var delay = nextOccurrence(hour, minute).getTime() - Date.now();
    timers.daily = setTimeout(function () {
      show('Recordatorio de hábitos', 'No olvides completar tus hábitos diarios de hoy.');
      armDaily(hour, minute);
    }, Math.min(delay, MAX_DELAY));
  }

  async function setDailyReminder(enabled, hour, minute) {
    clearTimer('daily');
    if (!enabled) return;
    if (!(await ensurePermission())) return;
    armDaily(hour, minute);
  }

  async function setDeadlineReminder(kind, entityId, title, deadlineStr) {
    var key = kind + ':' + entityId;
    clearTimer(key);
    if (!supported || Notification.permission !== 'granted') return;
    var p = String(deadlineStr).split('-').map(Number);
    var delay = new Date(p[0], p[1] - 1, p[2], 9, 0, 0).getTime() - Date.now();
    if (!(delay > 0) || delay > MAX_DELAY) return;
    timers[key] = setTimeout(function () {
      delete timers[key];
      show(kind === 'mission' ? 'Misión vence hoy' : 'Meta vence hoy', title);
    }, delay);
  }

  async function cancelDeadlineReminder(kind, entityId) {
    clearTimer(kind + ':' + entityId);
  }

  window.HunterNotifications = {
    init: init,
    setDailyReminder: setDailyReminder,
    setDeadlineReminder: setDeadlineReminder,
    cancelDeadlineReminder: cancelDeadlineReminder
  };
})();
