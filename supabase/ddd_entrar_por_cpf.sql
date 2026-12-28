-- Entrada por CPF: usada só pela função ddd-entrar, no servidor. Já aplicado no Supabase em 28/12/2026.
-- Conta as tentativas por CPF (guardado embaralhado) e devolve o e-mail da conta, se houver.
create table public.ddd_tentativas (
  chave text primary key,
  vezes int not null default 1,
  desde timestamptz not null default now()
);
alter table public.ddd_tentativas enable row level security;
revoke all on public.ddd_tentativas from anon, authenticated;

create function public.ddd_email_do_cpf(p_cpf text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n int; k text := encode(sha256(convert_to('ddd:' || p_cpf, 'UTF8')), 'hex');
begin
  delete from public.ddd_tentativas where desde < now() - interval '15 minutes';
  insert into public.ddd_tentativas (chave) values (k)
    on conflict (chave) do update set vezes = public.ddd_tentativas.vezes + 1 returning vezes into n;
  if n > 8 then return jsonb_build_object('bloqueado', true); end if;
  return jsonb_build_object('email', (select u.email from public.ddd_contas c join auth.users u on u.id = c.user_id where c.cpf = p_cpf));
end $$;

create function public.ddd_zerar_tentativas(p_cpf text) returns void
language sql security definer set search_path = '' as $$
  delete from public.ddd_tentativas where chave = encode(sha256(convert_to('ddd:' || p_cpf, 'UTF8')), 'hex');
$$;
revoke all on function public.ddd_email_do_cpf(text), public.ddd_zerar_tentativas(text) from public, anon, authenticated;
grant execute on function public.ddd_email_do_cpf(text), public.ddd_zerar_tentativas(text) to service_role;
