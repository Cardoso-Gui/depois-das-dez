// Depois das Dez: entrar com CPF e senha. A função acha o e-mail da conta sem mostrá-lo e faz o login normal.
// verify_jwt desligado: quem chama ainda não tem login; a própria senha é a autenticação.
// shortcut: todos os logins por CPF saem do mesmo IP e dividem o limite do Supabase; se o portal crescer, ligar o repasse de IP.
import { createClient } from "npm:@supabase/supabase-js@2";

const cab = {
  "Access-Control-Allow-Origin": "https://cardoso-gui.github.io",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info, x-supabase-api-version",
  "Access-Control-Allow-Methods": "POST",
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
};
const resp = (o: unknown) => new Response(JSON.stringify(o), { headers: cab });
const url = Deno.env.get("SUPABASE_URL")!;
const opc = { auth: { persistSession: false, autoRefreshToken: false } };

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: cab });
  const { cpf, senha } = await req.json().catch(() => ({}));
  if (typeof cpf !== "string" || !/^\d{11}$/.test(cpf) || typeof senha !== "string" || !senha || senha.length > 200) {
    return resp({ code: "invalid_credentials" });
  }
  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, opc);
  const { data: r, error } = await admin.rpc("ddd_email_do_cpf", { p_cpf: cpf });
  if (error) return resp({ code: "unexpected_failure" });
  if (r.bloqueado) return resp({ code: "over_request_rate_limit" });
  // CPF sem conta segue o mesmo caminho, para a resposta e o tempo serem iguais
  const login = await createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, opc).auth
    .signInWithPassword({ email: r.email ?? "ninguem@exemplo.invalid", password: senha });
  if (login.error) {
    const code = login.error.code ?? "unexpected_failure";
    // aqui a senha já estava certa: o e-mail é da própria pessoa, para reenviar a confirmação
    return resp(code === "email_not_confirmed" ? { code, email: r.email } : { code });
  }
  await admin.rpc("ddd_zerar_tentativas", { p_cpf: cpf });
  const { access_token, refresh_token } = login.data.session!;
  return resp({ access_token, refresh_token });
});
