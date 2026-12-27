-- Exclusão da conta pela própria pessoa. Já aplicado no Supabase em 27/12/2026.
-- Quem já tinha login antes do portal (site dos livros) perde a ficha e os jogos, mas mantém o login.
alter table public.ddd_contas add column login_do_portal boolean not null default false;

create or replace function public.ddd_novo_usuario() returns trigger
language plpgsql security definer set search_path = '' as $$
declare d jsonb := new.raw_user_meta_data -> 'ddd';
begin
  -- cadastro abandonado (e-mail errado, nunca confirmado) não prende o CPF para sempre
  delete from auth.users u using public.ddd_contas c
   where c.user_id = u.id and c.cpf = d->>'cpf' and u.email_confirmed_at is null and u.created_at < now() - interval '1 hour';
  insert into public.ddd_contas (user_id, nome, cpf, nascimento, telefone, login_do_portal)
  values (new.id, btrim(d->>'nome'), d->>'cpf', (d->>'nascimento')::date, d->>'telefone', true);
  update auth.users set raw_user_meta_data = raw_user_meta_data - 'ddd' where id = new.id;
  return null;
end $$;

create function public.ddd_excluir_conta() returns void
language plpgsql security definer set search_path = '' as $$
declare eu uuid := auth.uid(); do_portal boolean;
begin
  delete from public.ddd_contas where user_id = eu returning login_do_portal into do_portal; -- leva junto os jogos
  if do_portal then delete from auth.users where id = eu; end if;
end $$;
revoke all on function public.ddd_excluir_conta() from public, anon;
grant execute on function public.ddd_excluir_conta() to authenticated;
