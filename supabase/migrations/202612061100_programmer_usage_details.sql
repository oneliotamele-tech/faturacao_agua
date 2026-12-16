alter table public.solicitacoes_empresa
  add column if not exists empresa_id uuid references public.empresas(id);

update public.solicitacoes_empresa s
set empresa_id = e.id
from public.empresas e
where s.estado = 'aprovada'
  and s.empresa_id is null
  and lower(btrim(s.nome_empresa)) = lower(btrim(e.nome));

create or replace function public.ligar_empresa_aprovada_ao_pedido()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_empresa_id uuid;
begin
  if new.estado = 'aprovada'
     and old.estado is distinct from 'aprovada'
     and new.empresa_id is null then
    select id into v_empresa_id
    from public.empresas
    where lower(btrim(nome)) = lower(btrim(new.nome_empresa))
    limit 1;

    if v_empresa_id is null then
      raise exception 'A empresa aprovada não foi encontrada.';
    end if;
    new.empresa_id := v_empresa_id;
  end if;

  return new;
end;
$$;

drop trigger if exists ligar_empresa_aprovada_ao_pedido
  on public.solicitacoes_empresa;
create trigger ligar_empresa_aprovada_ao_pedido
  before update on public.solicitacoes_empresa
  for each row execute function public.ligar_empresa_aprovada_ao_pedido();
revoke all on function public.ligar_empresa_aprovada_ao_pedido()
  from public, anon, authenticated;

create index if not exists solicitacoes_empresa_empresa_idx
  on public.solicitacoes_empresa (empresa_id)
  where empresa_id is not null;

drop function if exists public.obter_detalhes_uso_programador(text);

create or replace function public.obter_detalhes_uso_programador(
  p_categoria text,
  p_empresa_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, storage, pg_temp
as $$
declare
  v_items jsonb;
  v_note text;
begin
  if not public.is_programador() then
    raise exception 'Acesso reservado ao programador.';
  end if;

  if p_categoria in (
    'empresas', 'administradores', 'colaboradores', 'clientes'
  ) then
    select coalesce(jsonb_agg(jsonb_build_object(
      'title', e.nome,
      'subtitle', format(
        'Administradores: %s · Colaboradores: %s · Clientes: %s · Faturas: %s · Leituras: %s · Comprovativos: %s · Anexadas: %s',
        p.administradores, p.colaboradores, p.clientes, d.faturas,
        d.leituras, d.comprovativos, d.anexadas
      ),
      'bytes', d.storage_bytes
    ) order by e.nome), '[]'::jsonb)
    into v_items
    from public.empresas e
    left join lateral (
      select
        count(*) filter (where role = 'admin')::bigint as administradores,
        count(*) filter (where role = 'colaborador')::bigint as colaboradores,
        count(*) filter (where role = 'client')::bigint as clientes
      from public.profiles
      where empresa_id = e.id
    ) p on true
    left join lateral (
      select
        (
          select count(*)::bigint
          from public.faturas f
          join public.clientes c on c.id = f.cliente_id
          where c.empresa_id = e.id
        ) as faturas,
        (
          select count(*)::bigint
          from public.leituras l
          join public.clientes c on c.id = l.cliente_id
          where c.empresa_id = e.id
        ) as leituras,
        (
          select count(*)::bigint
          from public.comprovativos cp
          join public.faturas f on f.id = cp.fatura_id
          join public.clientes c on c.id = f.cliente_id
          where c.empresa_id = e.id
        ) as comprovativos,
        (
          select count(*)::bigint
          from public.faturas_anexadas a
          join public.clientes c on c.id = a.cliente_id
          where c.empresa_id = e.id
        ) as anexadas,
        coalesce((
          select sum(
            case
              when (o.metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
                then (o.metadata ->> 'size')::numeric
              else 0
            end
          )::bigint
          from storage.objects o
          where o.bucket_id = 'contadores'
            and o.name in (
              select l.foto_contador_url
              from public.leituras l
              join public.clientes c on c.id = l.cliente_id
              where c.empresa_id = e.id
            )
        ), 0)
        +
        coalesce((
          select sum(
            case
              when (o.metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
                then (o.metadata ->> 'size')::numeric
              else 0
            end
          )::bigint
          from storage.objects o
          where o.bucket_id = 'comprovativos'
            and o.name in (
              select cp.ficheiro_url
              from public.comprovativos cp
              join public.faturas f on f.id = cp.fatura_id
              join public.clientes c on c.id = f.cliente_id
              where c.empresa_id = e.id
            )
        ), 0)
        +
        coalesce((
          select sum(
            case
              when (o.metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
                then (o.metadata ->> 'size')::numeric
              else 0
            end
          )::bigint
          from storage.objects o
          where o.bucket_id = 'faturas'
            and o.name in (
              select a.foto_fatura_url
              from public.faturas_anexadas a
              join public.clientes c on c.id = a.cliente_id
              where c.empresa_id = e.id
            )
        ), 0)
        +
        coalesce((
          select sum(
            case
              when (o.metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
                then (o.metadata ->> 'size')::numeric
              else 0
            end
          )::bigint
          from storage.objects o
          where o.bucket_id = 'documentos'
            and o.name in (
              select s.documento_url
              from public.solicitacoes_adesao s
              where s.empresa_id = e.id
            )
        ), 0)
        +
        coalesce((
          select sum(
            case
              when (o.metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
                then (o.metadata ->> 'size')::numeric
              else 0
            end
          )::bigint
          from storage.objects o
          where o.bucket_id = 'documentos'
            and o.name in (
              select s.documento_url
              from public.solicitacoes_empresa s
              where s.empresa_id = e.id
            )
        ), 0) as storage_bytes
    ) d on true
    where p_empresa_id is null or e.id = p_empresa_id;

    v_note := case p_categoria
      when 'empresas' then
        'Detalhes por empresa. Os bytes são uma atribuição aproximada dos ficheiros ligados a registos dessa empresa.'
      else
        'Contagens agregadas por empresa; não são apresentados nomes, emails, faturas individuais nem dados de clientes.'
    end;

  elsif p_categoria = 'utilizadores_pendentes' then
    select coalesce(jsonb_agg(jsonb_build_object(
      'title', q.title,
      'subtitle', q.subtitle,
      'bytes', 0
    ) order by q.title), '[]'::jsonb)
    into v_items
    from (
      select
        e.nome as title,
        format('%s pedidos pendentes para %s', count(*), s.tipo_conta) as subtitle
      from public.solicitacoes_adesao s
      join public.empresas e on e.id = s.empresa_id
      where s.estado = 'pendente'
      group by e.nome, s.tipo_conta
      union all
      select
        'Novas empresas' as title,
        format('%s pedidos pendentes de aprovação', count(*)) as subtitle
      from public.solicitacoes_empresa
      where estado = 'pendente'
      having count(*) > 0
      union all
      select
        'Perfis sem empresa' as title,
        format('%s perfis pendentes, sem associação a uma empresa', count(*)) as subtitle
      from public.profiles
      where role = 'pendente'
      having count(*) > 0
    ) q;
    v_note :=
      'Apenas totais agregados por empresa/tipo. Os dados pessoais dos requerentes não são incluídos neste detalhe.';

  elsif p_categoria = 'faturas' then
    select coalesce(jsonb_agg(jsonb_build_object(
      'title', e.nome,
      'subtitle', format(
        'Total: %s · Pendentes: %s · Aguardando confirmação: %s · Pagas: %s · Rejeitadas: %s',
        x.total, x.pendentes, x.aguardando, x.pagas, x.rejeitadas
      ),
      'bytes', 0
    ) order by e.nome), '[]'::jsonb)
    into v_items
    from public.empresas e
    left join lateral (
      select
        count(*)::bigint as total,
        count(*) filter (where f.estado = 'pendente')::bigint as pendentes,
        count(*) filter (where f.estado = 'aguardando_confirmacao')::bigint as aguardando,
        count(*) filter (where f.estado = 'pago')::bigint as pagas,
        count(*) filter (where f.estado = 'rejeitado')::bigint as rejeitadas
      from public.faturas f
      join public.clientes c on c.id = f.cliente_id
      where c.empresa_id = e.id
    ) x on true;
    v_note :=
      'Mostra quantidades por estado, sem números de fatura, valores ou identificação de clientes.';

  elsif p_categoria = 'leituras' then
    select coalesce(jsonb_agg(jsonb_build_object(
      'title', e.nome,
      'subtitle', format('%s leituras registadas', x.total),
      'bytes', x.storage_bytes
    ) order by e.nome), '[]'::jsonb)
    into v_items
    from public.empresas e
    left join lateral (
      select
        count(*)::bigint as total,
        coalesce((
          select sum(
            case
              when (o.metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
                then (o.metadata ->> 'size')::numeric
              else 0
            end
          )::bigint
          from storage.objects o
          where o.bucket_id = 'contadores'
            and o.name in (
              select l2.foto_contador_url
              from public.leituras l2
              join public.clientes c2 on c2.id = l2.cliente_id
              where c2.empresa_id = e.id
            )
        ), 0) as storage_bytes
      from public.leituras l
      join public.clientes c on c.id = l.cliente_id
      where c.empresa_id = e.id
    ) x on true;
    v_note :=
      'Apenas contagem de leituras. Não são apresentados consumos individuais nem identificadores de clientes.';

  elsif p_categoria = 'comprovativos' then
    select coalesce(jsonb_agg(jsonb_build_object(
      'title', e.nome,
      'subtitle', format(
        'Total: %s · Pendentes: %s · Aprovados: %s · Rejeitados: %s',
        x.total, x.pendentes, x.aprovados, x.rejeitados
      ),
      'bytes', x.storage_bytes
    ) order by e.nome), '[]'::jsonb)
    into v_items
    from public.empresas e
    left join lateral (
      select
        count(cp.id)::bigint as total,
        count(cp.id) filter (where cp.estado = 'pendente')::bigint as pendentes,
        count(cp.id) filter (where cp.estado = 'aprovado')::bigint as aprovados,
        count(cp.id) filter (where cp.estado = 'rejeitado')::bigint as rejeitados,
        coalesce((
          select sum(
            case
              when (o.metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
                then (o.metadata ->> 'size')::numeric
              else 0
            end
          )::bigint
          from storage.objects o
          where o.bucket_id = 'comprovativos'
            and o.name in (
              select cp2.ficheiro_url
              from public.comprovativos cp2
              join public.faturas f2 on f2.id = cp2.fatura_id
              join public.clientes c2 on c2.id = f2.cliente_id
              where c2.empresa_id = e.id
            )
        ), 0) as storage_bytes
      from public.comprovativos cp
      join public.faturas f on f.id = cp.fatura_id
      join public.clientes c on c.id = f.cliente_id
      where c.empresa_id = e.id
    ) x on true;
    v_note :=
      'Quantidades e armazenamento agregado por empresa; não inclui imagens nem informação dos comprovativos.';

  elsif p_categoria = 'faturas_anexadas' then
    select coalesce(jsonb_agg(jsonb_build_object(
      'title', e.nome,
      'subtitle', format(
        'Total: %s · Pendentes: %s · Aprovadas: %s · Rejeitadas: %s',
        x.total, x.pendentes, x.aprovadas, x.rejeitadas
      ),
      'bytes', x.storage_bytes
    ) order by e.nome), '[]'::jsonb)
    into v_items
    from public.empresas e
    left join lateral (
      select
        count(a.id)::bigint as total,
        count(a.id) filter (where a.estado = 'pendente')::bigint as pendentes,
        count(a.id) filter (where a.estado = 'aprovada')::bigint as aprovadas,
        count(a.id) filter (where a.estado = 'rejeitada')::bigint as rejeitadas,
        coalesce((
          select sum(
            case
              when (o.metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
                then (o.metadata ->> 'size')::numeric
              else 0
            end
          )::bigint
          from storage.objects o
          where o.bucket_id = 'faturas'
            and o.name in (
              select a2.foto_fatura_url
              from public.faturas_anexadas a2
              join public.clientes c2 on c2.id = a2.cliente_id
              where c2.empresa_id = e.id
            )
        ), 0) as storage_bytes
      from public.faturas_anexadas a
      join public.clientes c on c.id = a.cliente_id
      where c.empresa_id = e.id
    ) x on true;
    v_note :=
      'Quantidades e bytes agregados por empresa; não são mostrados números, valores nem imagens das faturas.';

  elsif p_categoria = 'base_dados_bytes' then
    select coalesce(jsonb_agg(jsonb_build_object(
      'title', s.relname,
      'subtitle', format('Linhas estimadas: %s', greatest(s.n_live_tup, 0)),
      'bytes', pg_total_relation_size(s.relid)
    ) order by pg_total_relation_size(s.relid) desc), '[]'::jsonb)
    into v_items
    from pg_stat_user_tables s
    where s.schemaname = 'public'
      and s.relname in (
        'profiles', 'clientes', 'solicitacoes_adesao', 'solicitacoes_empresa',
        'tarifas', 'leituras', 'faturas', 'comprovativos',
        'faturas_anexadas', 'solicitacoes_eliminacao',
        'pedidos_alteracao', 'lixeira', 'empresas'
      );
    v_note :=
      'Tamanho aproximado por tabela pública. As linhas são estimativas do PostgreSQL; o total físico da base inclui índices e estruturas partilhadas e não pode ser atribuído com rigor a uma empresa.';

  elsif p_categoria = 'storage_bytes' then
    with bucket_totals as (
      select
        o.bucket_id,
        count(*)::bigint as object_count,
        coalesce(sum(
          case
            when (o.metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
              then (o.metadata ->> 'size')::numeric
            else 0
          end
        ), 0)::bigint as bytes
      from storage.objects o
      group by o.bucket_id
    ),
    company_objects as (
      select distinct o.bucket_id, o.name, c.empresa_id,
        case
          when (o.metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
            then (o.metadata ->> 'size')::numeric
          else 0
        end as bytes
      from storage.objects o
      join public.leituras l on o.bucket_id = 'contadores'
        and l.foto_contador_url = o.name
      join public.clientes c on c.id = l.cliente_id
      union
      select distinct o.bucket_id, o.name, c.empresa_id,
        case
          when (o.metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
            then (o.metadata ->> 'size')::numeric
          else 0
        end
      from storage.objects o
      join public.comprovativos cp on o.bucket_id = 'comprovativos'
        and cp.ficheiro_url = o.name
      join public.faturas f on f.id = cp.fatura_id
      join public.clientes c on c.id = f.cliente_id
      union
      select distinct o.bucket_id, o.name, c.empresa_id,
        case
          when (o.metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
            then (o.metadata ->> 'size')::numeric
          else 0
        end
      from storage.objects o
      join public.faturas_anexadas a on o.bucket_id = 'faturas'
        and a.foto_fatura_url = o.name
      join public.clientes c on c.id = a.cliente_id
      union
      select distinct o.bucket_id, o.name, s.empresa_id,
        case
          when (o.metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
            then (o.metadata ->> 'size')::numeric
          else 0
        end
      from storage.objects o
      join public.solicitacoes_adesao s on o.bucket_id = 'documentos'
        and s.documento_url = o.name
      union
      select distinct o.bucket_id, o.name, s.empresa_id,
        case
          when (o.metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
            then (o.metadata ->> 'size')::numeric
          else 0
        end
      from storage.objects o
      join public.solicitacoes_empresa s on o.bucket_id = 'documentos'
        and s.documento_url = o.name
      where s.empresa_id is not null
    ),
    company_totals as (
      select empresa_id, sum(bytes)::bigint as bytes
      from company_objects
      group by empresa_id
    )
    select coalesce(jsonb_agg(items.item order by items.sort_key), '[]'::jsonb)
    into v_items
    from (
      select
        jsonb_build_object(
          'title', 'Bucket: ' || b.bucket_id,
          'subtitle', format('%s objetos no projeto', b.object_count),
          'bytes', b.bytes
        ) as item,
        '1:' || b.bucket_id as sort_key
      from bucket_totals b
      union all
      select
        jsonb_build_object(
          'title', 'Empresa: ' || e.nome,
          'subtitle', 'Ficheiros ligados a registos desta empresa',
          'bytes', coalesce(ct.bytes, 0)
        ),
        '2:' || e.nome
      from public.empresas e
      left join company_totals ct on ct.empresa_id = e.id
      where p_empresa_id is null or e.id = p_empresa_id
      union all
      select
        jsonb_build_object(
          'title', 'Não atribuídos a empresas',
          'subtitle', 'Objetos sem registo que permita associá-los a uma empresa',
          'bytes', coalesce((
            select sum(
              case
                when (o.metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
                  then (o.metadata ->> 'size')::numeric
                else 0
              end
            )::bigint
            from storage.objects o
            where not exists (
              select 1
              from company_objects co
              where co.bucket_id = o.bucket_id
                and co.name = o.name
            )
          ), 0)
        ),
        '3:unassigned'
    ) items;

    v_note :=
      'O total por bucket vem do Storage. A atribuição por empresa inclui ficheiros ligados a registos; objetos órfãos e documentos de pedidos de empresa pendentes aparecem em Não atribuídos a empresas.';

  else
    raise exception 'Categoria de detalhe inválida.';
  end if;

  return jsonb_build_object(
    'categoria', p_categoria,
    'items', coalesce(v_items, '[]'::jsonb),
    'nota', v_note
  );
end;
$$;

revoke all on function public.obter_detalhes_uso_programador(text, uuid)
  from public, anon;
grant execute on function public.obter_detalhes_uso_programador(text, uuid)
  to authenticated;

comment on function public.obter_detalhes_uso_programador(text, uuid) is
  'Devolve métricas agregadas e minimizadas para o dashboard do programador.';
