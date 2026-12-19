/**
 * Cloudflare Worker — notificações push da Faturação de Água.
 *
 * Executa por cron (a cada 5 minutos) e:
 *  1. cria lembretes de pagamento (`lembrete_pagamento`) para faturas
 *     aprovadas, por pagar, que vencem nos próximos 3 dias ou venceram nos
 *     últimos 60 dias (uma vez por fatura por semana, via `dedupe_key`);
 *  2. envia por Firebase Cloud Messaging (HTTP v1) as notificações com
 *     `push_estado = 'pendente'`, respeitando as preferências da conta e
 *     removendo tokens inválidos;
 *  3. apaga notificações já lidas com mais de 90 dias.
 *
 * Segredos (Cloudflare → Worker → Settings → Variables and Secrets):
 *  - SUPABASE_SERVICE_ROLE_KEY
 *  - FIREBASE_CLIENT_EMAIL
 *  - FIREBASE_PRIVATE_KEY
 * Variáveis em wrangler.toml: SUPABASE_URL, FIREBASE_PROJECT_ID.
 *
 * IMPORTANTE: `CATEGORIA_POR_TIPO` tem de coincidir com a função SQL
 * `public.categoria_notificacao` e com `categoriasNotificacao` em
 * `lib/notificacoes.dart`.
 */

const CATEGORIA_POR_TIPO = {
  fatura_emitida: 'faturas',
  fatura_aprovada: 'faturas',
  fatura_rejeitada: 'faturas',
  fatura_anexada_aprovada: 'faturas',
  fatura_anexada_rejeitada: 'faturas',
  fatura_pendente_aprovacao: 'pedidos',
  fatura_anexada_pendente: 'pedidos',
  pagamento_recebido: 'pagamentos',
  pagamento_confirmado: 'pagamentos',
  pagamento_rejeitado: 'pagamentos',
  lembrete_pagamento: 'pagamentos',
  pedido_alteracao: 'pedidos',
  pedido_aprovado: 'pedidos',
  pedido_rejeitado: 'pedidos',
  pedido_adesao: 'pedidos',
  pedido_eliminacao: 'pedidos',
  eliminacao_aprovada: 'pedidos',
  eliminacao_rejeitada: 'pedidos',
  conta_pausada: 'conta',
  conta_reativada: 'conta',
  senha_autorizada: 'conta',
};

const LOTE_MAXIMO = 50;

function categoriaNotificacao(tipo) {
  return CATEGORIA_POR_TIPO[String(tipo || '').toLowerCase()] || 'geral';
}

function cabecalhosSupabase(env) {
  const chave = env.SUPABASE_SERVICE_ROLE_KEY;
  return {
    apikey: chave,
    Authorization: `Bearer ${chave}`,
    'Content-Type': 'application/json',
  };
}

async function supabase(env, caminho, opcoes = {}) {
  const base = String(env.SUPABASE_URL).replace(/\/$/, '');
  const resposta = await fetch(`${base}/rest/v1/${caminho}`, {
    ...opcoes,
    headers: { ...cabecalhosSupabase(env), ...(opcoes.headers || {}) },
  });
  if (!resposta.ok) {
    const texto = await resposta.text();
    throw new Error(
      `Supabase ${opcoes.method || 'GET'} ${caminho}: ` +
        `${resposta.status} ${texto.slice(0, 400)}`,
    );
  }
  if (resposta.status === 204) return null;
  const tipo = resposta.headers.get('content-type') || '';
  return tipo.includes('application/json') ? resposta.json() : resposta.text();
}

// --- OAuth do Google (service account) ---------------------------------------

function base64Url(bytes) {
  let binario = '';
  const vista = new Uint8Array(bytes);
  for (let i = 0; i < vista.length; i++) {
    binario += String.fromCharCode(vista[i]);
  }
  return btoa(binario).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

function textoBase64Url(texto) {
  return base64Url(new TextEncoder().encode(texto));
}

function chavePrivadaParaBytes(pem) {
  const limpo = String(pem)
    .replace(/\\n/g, '\n')
    .replace(/-----BEGIN PRIVATE KEY-----/, '')
    .replace(/-----END PRIVATE KEY-----/, '')
    .replace(/\s+/g, '');
  const binario = atob(limpo);
  const bytes = new Uint8Array(binario.length);
  for (let i = 0; i < binario.length; i++) bytes[i] = binario.charCodeAt(i);
  return bytes;
}

async function obterTokenGoogle(env) {
  const agora = Math.floor(Date.now() / 1000);
  const cabecalho = textoBase64Url(
    JSON.stringify({ alg: 'RS256', typ: 'JWT' }),
  );
  const conteudo = textoBase64Url(
    JSON.stringify({
      iss: env.FIREBASE_CLIENT_EMAIL,
      scope: 'https://www.googleapis.com/auth/firebase.messaging',
      aud: 'https://oauth2.googleapis.com/token',
      iat: agora,
      exp: agora + 3300,
    }),
  );
  const semAssinatura = `${cabecalho}.${conteudo}`;

  const chave = await crypto.subtle.importKey(
    'pkcs8',
    chavePrivadaParaBytes(env.FIREBASE_PRIVATE_KEY),
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const assinatura = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    chave,
    new TextEncoder().encode(semAssinatura),
  );
  const jwt = `${semAssinatura}.${base64Url(assinatura)}`;

  const resposta = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: jwt,
    }),
  });
  if (!resposta.ok) {
    throw new Error(`OAuth Google: ${resposta.status} ${await resposta.text()}`);
  }
  const dados = await resposta.json();
  return dados.access_token;
}

// --- Envio FCM (HTTP v1) -----------------------------------------------------

async function enviarFcm(env, tokenGoogle, token, notificacao) {
  const url =
    `https://fcm.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}` +
    '/messages:send';

  const dados = {
    notificacao_id: String(notificacao.id),
    tipo: String(notificacao.tipo || 'geral'),
  };
  if (notificacao.fatura_id) dados.fatura_id = String(notificacao.fatura_id);
  if (notificacao.acao_url) dados.acao_url = String(notificacao.acao_url);

  const resposta = await fetch(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${tokenGoogle}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      message: {
        token,
        notification: {
          title: notificacao.titulo,
          body: notificacao.mensagem,
        },
        data: dados,
        android: { priority: 'high' },
      },
    }),
  });

  const corpo = await resposta.text();
  return { ok: resposta.ok, estado: resposta.status, corpo };
}

// --- Preferências ------------------------------------------------------------

function preferenciasPermitem(prefs, tipo, agora = new Date()) {
  if (!prefs) return true;
  if (prefs.receber_todas === false) return false;

  const categoria = categoriaNotificacao(tipo);
  const categorias = prefs.categorias || {};
  if (
    Object.prototype.hasOwnProperty.call(categorias, categoria) &&
    categorias[categoria] === false
  ) {
    return false;
  }

  const silenciadas = prefs.silenciadas || {};
  const limite = silenciadas[tipo];
  if (limite) {
    const quando = Date.parse(limite);
    if (!Number.isNaN(quando) && quando > agora.getTime()) return false;
  }
  return true;
}

async function marcarNotificacao(env, id, campos) {
  await supabase(env, `notificacoes?id=eq.${encodeURIComponent(id)}`, {
    method: 'PATCH',
    headers: { Prefer: 'return=minimal' },
    body: JSON.stringify(campos),
  });
}

async function apagarToken(env, token) {
  await supabase(
    env,
    `dispositivos_tokens?token=eq.${encodeURIComponent(token)}`,
    { method: 'DELETE', headers: { Prefer: 'return=minimal' } },
  );
}

// --- Fila de notificações pendentes -----------------------------------------

async function processarPendentes(env, tokenGoogle) {
  const notificacoes = await supabase(
    env,
    'notificacoes?push_estado=eq.pendente&order=created_at.asc' +
      `&limit=${LOTE_MAXIMO}` +
      '&select=id,destinatario_id,tipo,titulo,mensagem,fatura_id,acao_url',
  );

  const resumo = { pendentes: notificacoes.length, enviadas: 0, ignoradas: 0, erros: 0 };
  const cachePrefs = new Map();
  const cacheTokens = new Map();

  for (const n of notificacoes) {
    const agoraIso = new Date().toISOString();

    if (!cachePrefs.has(n.destinatario_id)) {
      const lista = await supabase(
        env,
        'preferencias_notificacao?profile_id=eq.' +
          `${encodeURIComponent(n.destinatario_id)}` +
          '&select=receber_todas,categorias,silenciadas&limit=1',
      );
      cachePrefs.set(
        n.destinatario_id,
        Array.isArray(lista) && lista.length ? lista[0] : null,
      );
    }
    if (!preferenciasPermitem(cachePrefs.get(n.destinatario_id), n.tipo)) {
      await marcarNotificacao(env, n.id, {
        push_estado: 'ignorado',
        push_enviado_em: agoraIso,
        push_erro: null,
      });
      resumo.ignoradas++;
      continue;
    }

    let tokens = cacheTokens.get(n.destinatario_id);
    if (tokens === undefined) {
      tokens = await supabase(
        env,
        'dispositivos_tokens?profile_id=eq.' +
          `${encodeURIComponent(n.destinatario_id)}` +
          '&select=token,plataforma',
      );
      cacheTokens.set(n.destinatario_id, tokens);
    }

    if (!tokens.length) {
      await marcarNotificacao(env, n.id, {
        push_estado: 'ignorado',
        push_enviado_em: agoraIso,
        push_erro: null,
      });
      resumo.ignoradas++;
      continue;
    }

    let algumaOk = false;
    const falhas = [];
    for (const dispositivo of tokens) {
      try {
        const resultado = await enviarFcm(
          env,
          tokenGoogle,
          dispositivo.token,
          n,
        );
        if (resultado.ok) {
          algumaOk = true;
          continue;
        }

        falhas.push(`${resultado.estado}: ${resultado.corpo}`.slice(0, 300));
        if (
          resultado.estado === 404 ||
          resultado.corpo.includes('UNREGISTERED') ||
          resultado.corpo.includes('INVALID_ARGUMENT')
        ) {
          await apagarToken(env, dispositivo.token);
          tokens = tokens.filter((item) => item.token !== dispositivo.token);
          cacheTokens.set(n.destinatario_id, tokens);
        }
      } catch (erro) {
        falhas.push(String(erro).slice(0, 300));
      }
    }

    if (algumaOk) {
      await marcarNotificacao(env, n.id, {
        push_estado: 'enviado',
        push_enviado_em: agoraIso,
        push_erro: falhas.length ? falhas.join(' | ').slice(0, 500) : null,
      });
      resumo.enviadas++;
    } else {
      await marcarNotificacao(env, n.id, {
        push_estado: 'erro',
        push_enviado_em: null,
        push_erro: falhas.join(' | ').slice(0, 500) || 'Falha desconhecida',
      });
      resumo.erros++;
    }
  }

  return resumo;
}

// --- Lembretes de pagamento --------------------------------------------------

function dataIso(deslocamentoDias = 0) {
  const data = new Date(Date.now() + deslocamentoDias * 86400000);
  return data.toISOString().slice(0, 10);
}

/** Ano-semana ISO 8601 (ex.: 2026-S51), para um lembrete por semana. */
function chaveSemana(data = new Date()) {
  const d = new Date(
    Date.UTC(data.getUTCFullYear(), data.getUTCMonth(), data.getUTCDate()),
  );
  const dia = d.getUTCDay() || 7;
  d.setUTCDate(d.getUTCDate() + 4 - dia);
  const inicioAno = new Date(Date.UTC(d.getUTCFullYear(), 0, 1));
  const semana = Math.ceil(((d - inicioAno) / 86400000 + 1) / 7);
  return `${d.getUTCFullYear()}-S${String(semana).padStart(2, '0')}`;
}

function formatarDataPt(iso) {
  const [ano, mes, dia] = String(iso).slice(0, 10).split('-');
  return dia && mes && ano ? `${dia}/${mes}/${ano}` : String(iso);
}

function formatarMzn(valor) {
  const numero = Number(valor);
  if (!Number.isFinite(numero)) return String(valor);
  return numero.toFixed(2).replace('.', ',');
}

async function gerarLembretes(env) {
  const hoje = dataIso(0);
  const semana = chaveSemana();
  const filtros =
    `data_vencimento=lte.${dataIso(3)}` +
    `&data_vencimento=gte.${dataIso(-60)}` +
    '&estado=in.(pendente,rejeitado)' +
    '&aprovacao_estado=eq.aprovada' +
    '&select=id,numero_fatura,valor,data_vencimento,clientes(profile_id,empresa_id,nome)' +
    '&limit=200';

  const faturas = await supabase(env, `faturas?${filtros}`);
  const resumo = { analisadas: faturas.length, criadas: 0 };

  for (const fatura of faturas) {
    const cliente = Array.isArray(fatura.clientes)
      ? fatura.clientes[0]
      : fatura.clientes;
    if (!cliente || !cliente.profile_id) continue;

    const vencimento = String(fatura.data_vencimento).slice(0, 10);
    const vencida = vencimento < hoje;
    const valor = formatarMzn(fatura.valor);
    const mensagem = vencida
      ? `A fatura ${fatura.numero_fatura} (${valor} MZN) venceu a ` +
        `${formatarDataPt(vencimento)}. Regularize o pagamento.`
      : `A fatura ${fatura.numero_fatura} (${valor} MZN) vence a ` +
        `${formatarDataPt(vencimento)}.`;

    try {
      const id = await supabase(env, 'rpc/criar_notificacao', {
        method: 'POST',
        body: JSON.stringify({
          p_destinatario_id: cliente.profile_id,
          p_tipo: 'lembrete_pagamento',
          p_titulo: vencida ? 'Fatura vencida' : 'Lembrete de pagamento',
          p_mensagem: mensagem,
          p_fatura_id: fatura.id,
          p_acao_url: 'faturas',
          p_empresa_id: cliente.empresa_id || null,
          p_dedupe_key: `lembrete_pagamento:${fatura.id}:${semana}`,
        }),
      });
      if (id) resumo.criadas++;
    } catch (erro) {
      console.error(`[notificacoes] lembrete da fatura ${fatura.id}:`, erro);
    }
  }

  return resumo;
}

async function limparAntigas(env) {
  const limite = new Date(Date.now() - 90 * 86400000).toISOString();
  await supabase(
    env,
    'notificacoes?lida=eq.true' +
      `&created_at=lt.${encodeURIComponent(limite)}`,
    { method: 'DELETE', headers: { Prefer: 'return=minimal' } },
  );
}

// --- Entrada do Worker -------------------------------------------------------

export default {
  async scheduled(evento, env) {
    if (!env.SUPABASE_URL || !env.SUPABASE_SERVICE_ROLE_KEY) {
      console.error('[notificacoes] faltam SUPABASE_URL/SERVICE_ROLE_KEY');
      return;
    }
    if (
      !env.FIREBASE_PROJECT_ID ||
      !env.FIREBASE_CLIENT_EMAIL ||
      !env.FIREBASE_PRIVATE_KEY
    ) {
      console.error('[notificacoes] faltam variáveis do Firebase');
      return;
    }

    const resumo = { cron: evento.cron, lembretes: null, envio: null };

    try {
      resumo.lembretes = await gerarLembretes(env);
    } catch (erro) {
      console.error('[notificacoes] lembretes:', erro);
    }

    try {
      const tokenGoogle = await obterTokenGoogle(env);
      resumo.envio = await processarPendentes(env, tokenGoogle);
    } catch (erro) {
      console.error('[notificacoes] envio:', erro);
    }

    try {
      await limparAntigas(env);
    } catch (erro) {
      console.error('[notificacoes] limpeza:', erro);
    }

    console.log(JSON.stringify(resumo));
  },

  async fetch() {
    return new Response(
      JSON.stringify({ ok: true, servico: 'faturacao-agua-notificacoes' }),
      { headers: { 'Content-Type': 'application/json' } },
    );
  },
};


