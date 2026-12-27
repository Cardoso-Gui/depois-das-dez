-- Portal Depois das Dez. Tudo com prefixo ddd_, separado do site dos livros (que usa o mesmo projeto).
-- Já aplicado no Supabase em 27/12/2026. As cartas pagas existem só no banco (ddd_niveis), nunca neste repositório.

create function public.ddd_cpf_valido(p text) returns boolean
language plpgsql immutable set search_path = '' as $$
declare s int; d int;
begin
  if p is null or p !~ '^[0-9]{11}$' or p = repeat(left(p,1),11) then return false; end if;
  for t in 9..10 loop
    s := 0;
    for i in 1..t loop s := s + substr(p,i,1)::int * (t + 2 - i); end loop;
    d := (s * 10) % 11 % 10;
    if d <> substr(p,t+1,1)::int then return false; end if;
  end loop;
  return true;
end $$;

create table public.ddd_jogos (
  id text primary key check (id ~ '^[a-z0-9-]+$'),
  nome text not null
);
insert into public.ddd_jogos values
  ('sem-juizo','Sem Juízo'), ('coragem-ou-dose','Coragem ou Dose'), ('mao-na-consciencia','Mão na Consciência');

create table public.ddd_contas (
  user_id uuid primary key references auth.users(id) on delete cascade,
  nome text not null check (char_length(btrim(nome)) between 3 and 80),
  cpf text not null constraint ddd_contas_cpf_unico unique constraint ddd_contas_cpf_valido check (public.ddd_cpf_valido(cpf)),
  cpf_mascara text generated always as ('***.' || substr(cpf,4,3) || '.' || substr(cpf,7,3) || '-**') stored,
  nascimento date not null constraint ddd_contas_maior_de_18
    check (nascimento between date '1900-01-01' and ((now() at time zone 'America/Sao_Paulo')::date - interval '18 years')::date),
  telefone text not null constraint ddd_contas_telefone check (telefone ~ '^[1-9][0-9]9[0-9]{8}$'),
  criada_em timestamptz not null default now()
);

create table public.ddd_acessos (
  user_id uuid not null references public.ddd_contas(user_id) on delete cascade,
  jogo text not null references public.ddd_jogos(id),
  origem text not null default 'compra',
  liberado_em timestamptz not null default now(),
  primary key (user_id, jogo)
);

create table public.ddd_niveis (
  jogo text not null references public.ddd_jogos(id),
  nivel int not null check (nivel between 1 and 9),
  conteudo jsonb not null,
  primary key (jogo, nivel)
);

alter table public.ddd_jogos enable row level security;
alter table public.ddd_contas enable row level security;
alter table public.ddd_acessos enable row level security;
alter table public.ddd_niveis enable row level security;
revoke all on public.ddd_jogos, public.ddd_contas, public.ddd_acessos, public.ddd_niveis from anon, authenticated;

grant select on public.ddd_jogos to anon, authenticated;
create policy ddd_jogos_ver on public.ddd_jogos for select to anon, authenticated using (true);

-- a própria pessoa vê a conta (o CPF só mascarado) e muda apenas nome e telefone
grant select (user_id, nome, cpf_mascara, nascimento, telefone, criada_em) on public.ddd_contas to authenticated;
grant insert (user_id, nome, cpf, nascimento, telefone) on public.ddd_contas to authenticated;
grant update (nome, telefone) on public.ddd_contas to authenticated;
create policy ddd_contas_ver on public.ddd_contas for select to authenticated using (user_id = (select auth.uid()));
create policy ddd_contas_criar on public.ddd_contas for insert to authenticated with check (user_id = (select auth.uid()));
create policy ddd_contas_mudar on public.ddd_contas for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- acessos: ninguém se libera sozinho, só o servidor grava
grant select on public.ddd_acessos to authenticated;
create policy ddd_acessos_ver on public.ddd_acessos for select to authenticated using (user_id = (select auth.uid()));

-- cartas pagas: só saem do banco para quem tem o jogo
grant select on public.ddd_niveis to authenticated;
create policy ddd_niveis_ver on public.ddd_niveis for select to authenticated
  using (exists (select 1 from public.ddd_acessos a where a.jogo = ddd_niveis.jogo and a.user_id = (select auth.uid())));

-- Cadastro: usuário e conta nascem juntos. CPF repetido, inválido ou menor de 18 derruba o cadastro inteiro.
create function public.ddd_novo_usuario() returns trigger
language plpgsql security definer set search_path = '' as $$
declare d jsonb := new.raw_user_meta_data -> 'ddd';
begin
  -- cadastro abandonado (e-mail errado, nunca confirmado) não prende o CPF para sempre
  delete from auth.users u using public.ddd_contas c
   where c.user_id = u.id and c.cpf = d->>'cpf' and u.email_confirmed_at is null and u.created_at < now() - interval '1 hour';
  insert into public.ddd_contas (user_id, nome, cpf, nascimento, telefone)
  values (new.id, btrim(d->>'nome'), d->>'cpf', (d->>'nascimento')::date, d->>'telefone');
  update auth.users set raw_user_meta_data = raw_user_meta_data - 'ddd' where id = new.id;
  return null;
end $$;
create trigger ddd_novo_usuario after insert on auth.users
  for each row when (new.raw_user_meta_data ? 'ddd') execute function public.ddd_novo_usuario();

-- o CPF não pode ficar nos metadados do login, porque eles viajam dentro do token
create function public.ddd_limpa_metadados() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.raw_user_meta_data := new.raw_user_meta_data - 'ddd';
  return new;
end $$;
create trigger ddd_limpa_metadados before update on auth.users
  for each row when (new.raw_user_meta_data ? 'ddd') execute function public.ddd_limpa_metadados();

revoke all on function public.ddd_novo_usuario(), public.ddd_limpa_metadados() from public, anon, authenticated;

-- Liberar um jogo à mão, pelo SQL Editor:  select ddd_liberar('pessoa@email.com', 'sem-juizo', 'cortesia');
create function public.ddd_liberar(p_email text, p_jogo text, p_origem text default 'compra') returns text
language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  select c.user_id into v from public.ddd_contas c join auth.users u on u.id = c.user_id where lower(u.email) = lower(btrim(p_email));
  if v is null then raise exception 'nenhuma conta do portal com esse e-mail'; end if;
  insert into public.ddd_acessos (user_id, jogo, origem) values (v, p_jogo, p_origem) on conflict do nothing;
  return 'liberado';
end $$;
revoke all on function public.ddd_liberar(text,text,text) from public, anon, authenticated;
grant execute on function public.ddd_liberar(text,text,text) to service_role;
