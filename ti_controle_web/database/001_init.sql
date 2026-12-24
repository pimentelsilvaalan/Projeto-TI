-- ============================================================================
-- TI Controle v4.0 - Schema Inicial (PostgreSQL / Supabase)
-- Arquivo: database/001_init.sql
-- ============================================================================

create extension if not exists pgcrypto;

-- ----------------------------------------------------------------------------
-- 1. Perfis de usuários e governança de acesso
-- ----------------------------------------------------------------------------
create table if not exists public.perfis_usuarios (
  id uuid primary key references auth.users(id) on delete cascade,
  usuario_login text not null unique,
  nome text not null,
  telefone text,
  role text not null check (role in ('desenvolvimento', 'volante', 'administrativo', 'tecnico')),
  ativo boolean not null default true,
  must_change_password boolean not null default true,
  criado_por uuid references public.perfis_usuarios(id),
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- 2. Bases operacionais (com CEP, endereço e coordenadas)
-- ----------------------------------------------------------------------------
create table if not exists public.bases (
  id uuid primary key default gen_random_uuid(),
  codigo text unique,
  nome text not null,
  cep text,
  logradouro text,
  numero text,
  complemento text,
  bairro text,
  cidade text,
  uf char(2),
  lat double precision not null,
  lng double precision not null,
  ativa boolean not null default true,
  criado_por uuid references public.perfis_usuarios(id),
  criado_em timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- 3. Lojas de destino (com CEP, endereço, contato, telefone e coordenadas)
-- ----------------------------------------------------------------------------
create table if not exists public.lojas (
  id uuid primary key default gen_random_uuid(),
  codigo text unique,
  nome text not null,
  cep text,
  logradouro text,
  numero text,
  complemento text,
  bairro text,
  cidade text,
  uf char(2),
  contato_nome text,
  telefone text,
  lat double precision not null,
  lng double precision not null,
  ativa boolean not null default true,
  criado_por uuid references public.perfis_usuarios(id),
  criado_em timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- 4. Perfil operacional do volante (base fixa, presença e última posição)
-- ----------------------------------------------------------------------------
create table if not exists public.volantes_perfil (
  usuario_id uuid primary key references public.perfis_usuarios(id) on delete cascade,
  base_fixa_id uuid not null references public.bases(id),
  presenca text not null default 'offline' check (presenca in ('offline', 'online', 'em_atendimento')),
  ultimo_lat double precision,
  ultimo_lng double precision,
  ultima_precisao double precision,
  ultima_atualizacao timestamptz
);

create table if not exists public.volante_lojas_permitidas (
  volante_id uuid not null references public.volantes_perfil(usuario_id) on delete cascade,
  loja_id uuid not null references public.lojas(id) on delete cascade,
  primary key (volante_id, loja_id)
);

-- ----------------------------------------------------------------------------
-- 5. Chamados (abertura CSC, despacho e conclusão)
-- ----------------------------------------------------------------------------
create table if not exists public.chamados (
  id uuid primary key default gen_random_uuid(),
  ticket char(16) not null check (ticket ~ '^[0-9]{16}$'),
  setor text not null,
  contato_loja text not null,
  telefone_loja text not null,
  contato_volante text,
  observacoes text,
  resultado text check (resultado in ('Solucionado', 'Pendente')),
  status text not null default 'aberto' check (status in ('aberto', 'despachado', 'em_atendimento', 'concluido')),
  aberto_por uuid not null references public.perfis_usuarios(id),
  volante_id uuid references public.volantes_perfil(usuario_id),
  base_id uuid not null references public.bases(id),
  loja_id uuid not null references public.lojas(id),
  criado_em timestamptz not null default now(),
  despachado_em timestamptz,
  finalizado_em timestamptz
);

-- ----------------------------------------------------------------------------
-- 6. Eventos das 6 etapas (imutáveis)
-- ----------------------------------------------------------------------------
create table if not exists public.chamado_eventos (
  id bigserial primary key,
  chamado_id uuid not null references public.chamados(id),
  ordem smallint not null check (ordem between 1 and 6),
  etapa text not null,
  lat double precision not null,
  lng double precision not null,
  precisao double precision,
  registrado_por uuid not null references public.perfis_usuarios(id),
  registrado_em timestamptz not null default now(),
  unique (chamado_id, ordem)
);

-- ----------------------------------------------------------------------------
-- 7. Telemetria contínua pós-login (imutável)
-- ----------------------------------------------------------------------------
create table if not exists public.telemetria_volantes (
  id bigserial primary key,
  volante_id uuid not null references public.volantes_perfil(usuario_id),
  chamado_id uuid references public.chamados(id),
  presenca text not null check (presenca in ('offline', 'online', 'em_atendimento')),
  lat double precision not null,
  lng double precision not null,
  precisao double precision,
  velocidade double precision,
  rumo double precision,
  registrado_em timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- 8. Auditoria de acessos, trocas de senha e despachos (imutável)
-- ----------------------------------------------------------------------------
create table if not exists public.auditoria_acessos (
  id bigserial primary key,
  usuario_id uuid references public.perfis_usuarios(id),
  acao text not null,
  detalhes jsonb not null default '{}'::jsonb,
  registrado_em timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- 9. Índices de desempenho para fila, mapa Brasil e histórico
-- ----------------------------------------------------------------------------
create index if not exists idx_chamados_status_criado on public.chamados (status, criado_em desc);
create index if not exists idx_chamados_loja_status on public.chamados (loja_id, status);
create index if not exists idx_chamados_volante_criado on public.chamados (volante_id, criado_em desc);
create index if not exists idx_telemetria_volante_tempo on public.telemetria_volantes (volante_id, registrado_em desc);
create index if not exists idx_eventos_chamado_ordem on public.chamado_eventos (chamado_id, ordem);

-- ----------------------------------------------------------------------------
-- 10. Imutabilidade de histórico, eventos, telemetria e auditoria
-- ----------------------------------------------------------------------------
create or replace function public.bloquear_delete_historico()
returns trigger
language plpgsql
as $$
begin
  raise exception 'Operação bloqueada: registros de histórico/auditoria são imutáveis.';
end;
$$;

drop trigger if exists trg_no_delete_chamado_eventos on public.chamado_eventos;
create trigger trg_no_delete_chamado_eventos
before delete on public.chamado_eventos
for each row execute function public.bloquear_delete_historico();

drop trigger if exists trg_no_delete_telemetria on public.telemetria_volantes;
create trigger trg_no_delete_telemetria
before delete on public.telemetria_volantes
for each row execute function public.bloquear_delete_historico();

drop trigger if exists trg_no_delete_auditoria on public.auditoria_acessos;
create trigger trg_no_delete_auditoria
before delete on public.auditoria_acessos
for each row execute function public.bloquear_delete_historico();

-- ----------------------------------------------------------------------------
-- 11. Helpers de RBAC para políticas RLS
-- ----------------------------------------------------------------------------
create or replace function public.minha_role()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select role from public.perfis_usuarios where id = auth.uid() and ativo = true;
$$;

create or replace function public.eh_desenvolvimento()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(public.minha_role() = 'desenvolvimento', false);
$$;

create or replace function public.eh_gestao_ou_csc()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(public.minha_role() in ('desenvolvimento', 'administrativo', 'tecnico'), false);
$$;

create or replace function public.eh_admin_ou_dev()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(public.minha_role() in ('desenvolvimento', 'administrativo'), false);
$$;

-- ----------------------------------------------------------------------------
-- 12. Row Level Security (RLS)
-- ----------------------------------------------------------------------------
alter table public.perfis_usuarios enable row level security;
alter table public.bases enable row level security;
alter table public.lojas enable row level security;
alter table public.volantes_perfil enable row level security;
alter table public.volante_lojas_permitidas enable row level security;
alter table public.chamados enable row level security;
alter table public.chamado_eventos enable row level security;
alter table public.telemetria_volantes enable row level security;
alter table public.auditoria_acessos enable row level security;

-- Perfis: usuário lê o próprio; gestão/dev lê todos; apenas desenvolvimento cria/edita perfis
create policy perfis_select on public.perfis_usuarios
for select using (id = auth.uid() or public.eh_gestao_ou_csc());

create policy perfis_insert_dev on public.perfis_usuarios
for insert with check (public.eh_desenvolvimento());

create policy perfis_update_self_or_dev on public.perfis_usuarios
for update using (id = auth.uid() or public.eh_desenvolvimento())
with check (id = auth.uid() or public.eh_desenvolvimento());

-- Bases e lojas: leitura autenticada; escrita apenas administrativo/desenvolvimento
create policy bases_select on public.bases
for select using (auth.uid() is not null);

create policy bases_write_admin_dev on public.bases
for all using (public.eh_admin_ou_dev()) with check (public.eh_admin_ou_dev());

create policy lojas_select on public.lojas
for select using (auth.uid() is not null);

create policy lojas_write_admin_dev on public.lojas
for all using (public.eh_admin_ou_dev()) with check (public.eh_admin_ou_dev());

-- Volantes: leitura por gestão/csc ou próprio volante; atualização de presença/GPS pelo próprio ou admin/dev
create policy volantes_select on public.volantes_perfil
for select using (usuario_id = auth.uid() or public.eh_gestao_ou_csc());

create policy volantes_write_admin_dev on public.volantes_perfil
for insert with check (public.eh_admin_ou_dev());

create policy volantes_update on public.volantes_perfil
for update using (usuario_id = auth.uid() or public.eh_admin_ou_dev())
with check (usuario_id = auth.uid() or public.eh_admin_ou_dev());

create policy volante_lojas_select on public.volante_lojas_permitidas
for select using (volante_id = auth.uid() or public.eh_gestao_ou_csc());

create policy volante_lojas_write on public.volante_lojas_permitidas
for all using (public.eh_admin_ou_dev()) with check (public.eh_admin_ou_dev());

-- Chamados: volante vê apenas os seus; gestão/csc vê todos; abertura/despacho por gestão/csc
create policy chamados_select on public.chamados
for select using (volante_id = auth.uid() or public.eh_gestao_ou_csc());

create policy chamados_insert on public.chamados
for insert with check (public.eh_gestao_ou_csc());

create policy chamados_update on public.chamados
for update using (volante_id = auth.uid() or public.eh_gestao_ou_csc())
with check (volante_id = auth.uid() or public.eh_gestao_ou_csc());

-- Eventos das etapas: leitura vinculada ao chamado; inserção pelo volante ou gestão/csc
create policy eventos_select on public.chamado_eventos
for select using (
  public.eh_gestao_ou_csc()
  or exists (
    select 1 from public.chamados c
    where c.id = chamado_id and c.volante_id = auth.uid()
  )
);

create policy eventos_insert on public.chamado_eventos
for insert with check (registrado_por = auth.uid());

-- Telemetria: volante insere a própria; gestão/dev consulta para mapa/histórico
create policy telemetria_select on public.telemetria_volantes
for select using (volante_id = auth.uid() or public.eh_admin_ou_dev());

create policy telemetria_insert on public.telemetria_volantes
for insert with check (volante_id = auth.uid());

-- Auditoria: leitura para admin/dev; inserção autenticada do próprio evento
create policy auditoria_select on public.auditoria_acessos
for select using (public.eh_admin_ou_dev());

create policy auditoria_insert on public.auditoria_acessos
for insert with check (usuario_id = auth.uid() or public.eh_desenvolvimento());
