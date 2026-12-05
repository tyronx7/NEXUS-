// Edge Function: send-recovery-email
// Recibe { identifier } (usuario o correo), pide un código de 6 dígitos a la RPC
// hunter_create_recovery_code (solo ejecutable con service_role) y lo envía por Resend.
// Responde SIEMPRE { ok: true } para no revelar si la cuenta existe.
//
// Secrets necesarios:  RESEND_API_KEY   (obligatorio)
//                      RESEND_FROM      (opcional, ej. "NEXUS <no-reply@tudominio.com>";
//                                        por defecto "NEXUS <onboarding@resend.dev>", que solo envía al correo dueño de la cuenta Resend)
// SUPABASE_URL y SUPABASE_SERVICE_ROLE_KEY los inyecta Supabase automáticamente.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const emailHtml = (code: string) => `<!doctype html>
<html><body style="margin:0;padding:32px 16px;background:#ffffff;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Helvetica,Arial,sans-serif;color:#000">
  <table role="presentation" width="100%" style="max-width:420px;margin:0 auto;border:1px solid #000;border-radius:16px">
    <tr><td style="padding:32px 28px;text-align:center">
      <div style="font-size:12px;font-weight:800;letter-spacing:.32em">NEXUS</div>
      <p style="margin:24px 0 8px;font-size:15px">Tu código para restablecer el acceso:</p>
      <div style="margin:0 0 20px;font-size:36px;font-weight:800;letter-spacing:.3em;text-indent:.3em">${code}</div>
      <p style="margin:0;font-size:13px;color:#555">Caduca en 15 minutos. Si no lo pediste, ignora este correo.</p>
    </td></tr>
  </table>
</body></html>`;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ ok: false }, 405);

  let identifier = "";
  try {
    const body = await req.json();
    identifier = typeof body?.identifier === "string" ? body.identifier.trim().slice(0, 254) : "";
  } catch (_) { /* cuerpo inválido */ }
  if (!identifier) return json({ ok: true });

  try {
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
      { auth: { persistSession: false } },
    );
    const { data, error } = await supabase.rpc("hunter_create_recovery_code", { p_identifier: identifier });
    if (error) throw error;

    if (data?.email && data?.code) {
      const res = await fetch("https://api.resend.com/emails", {
        method: "POST",
        headers: { Authorization: `Bearer ${Deno.env.get("RESEND_API_KEY")}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          from: Deno.env.get("RESEND_FROM") ?? "NEXUS <onboarding@resend.dev>",
          to: [data.email],
          subject: "Tu código de recuperación de NEXUS",
          html: emailHtml(String(data.code)),
          text: `Tu código de recuperación de NEXUS es ${data.code}. Caduca en 15 minutos.`,
        }),
      });
      if (!res.ok) console.error("Resend error", res.status, await res.text());
    }
  } catch (err) {
    console.error("send-recovery-email", err);   // el cliente siempre recibe la misma respuesta
  }
  return json({ ok: true });
});
