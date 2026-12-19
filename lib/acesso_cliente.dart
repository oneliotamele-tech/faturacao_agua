import 'package:supabase_flutter/supabase_flutter.dart';

/// Regras do acesso de clientes por número de telefone e da autorização do
/// administrador para o cliente alterar a password.
///
/// O Supabase Auth não tem login por telefone sem um provedor de SMS: as contas
/// de cliente que entram por número usam um email interno determinístico
/// (`tel.<dígitos>@telefone.faturacaoagua.mz`) que nunca recebe correio e não é
/// mostrado ao cliente. A conversão tem de coincidir com as funções SQL
/// `public.normalizar_telefone_login` e `public.email_interno_telefone`.

/// Quanto tempo o administrador autoriza o cliente a alterar a password.
const Duration duracaoAutorizacaoAlteracaoPassword = Duration(minutes: 10);

/// Domínio técnico dos emails internos das contas que entram por telefone.
const String dominioEmailTelefone = 'telefone.faturacaoagua.mz';

/// Verdadeiro quando o texto introduzido no login é um email.
bool pareceEmail(String valor) => valor.contains('@');

/// Normaliza o telefone para apenas dígitos, sem indicativo
/// (`+258 84 123 4567` → `841234567`).
String normalizarTelefoneLogin(String? valor) {
  var digitos = (valor ?? '').replaceAll(RegExp(r'[^0-9]'), '');
  if (digitos.startsWith('00')) digitos = digitos.substring(2);
  if (digitos.startsWith('258') && digitos.length >= 12) {
    digitos = digitos.substring(3);
  }
  return digitos;
}

/// Valida o número de telefone escolhido para entrar na conta.
String? validarTelefoneLogin(String? valor) {
  final digitos = normalizarTelefoneLogin(valor);
  if (digitos.isEmpty) return 'Preencha o número de telefone.';
  if (digitos.length < 9 || digitos.length > 15) {
    return 'Introduza um número de telefone válido (mínimo 9 dígitos).';
  }
  return null;
}

/// Email interno (em `auth.users`) de uma conta de cliente que entra por
/// telefone. Tem de coincidir com `public.email_interno_telefone`.
String emailInternoTelefone(String telefone) {
  final digitos = normalizarTelefoneLogin(telefone);
  if (digitos.isEmpty) {
    throw const FormatException('Número de telefone inválido.');
  }
  return 'tel.$digitos@$dominioEmailTelefone';
}

/// Identificador de login (email real ou email interno) de um cliente.
String emailLoginCliente(String identificador) {
  final texto = identificador.trim();
  if (pareceEmail(texto)) return texto.toLowerCase();
  return emailInternoTelefone(texto);
}

/// Estado devolvido por `estado_entrada_cliente` para um email/telefone.
class EstadoEntradaCliente {
  const EstadoEntradaCliente({
    required this.existe,
    this.metodoLogin = 'email',
    this.alterarPassword = false,
    this.expiraEm,
    this.pausado = false,
  });

  /// Existe uma conta de cliente com este identificador.
  final bool existe;

  /// `email` ou `telefone`.
  final String metodoLogin;

  /// O administrador autorizou a alteração de password (janela de 10 minutos).
  final bool alterarPassword;

  /// Fim da autorização, quando [alterarPassword] é verdadeiro.
  final DateTime? expiraEm;

  /// A conta está pausada pelo administrador da empresa.
  final bool pausado;

  bool get entradaPorTelefone => metodoLogin == 'telefone';
}

/// Lê uma data/hora devolvida pelo Supabase (ISO 8601) no fuso local.
DateTime? lerDataHoraResposta(dynamic valor) {
  if (valor == null) return null;
  if (valor is DateTime) return valor.toLocal();
  final texto = valor.toString().trim();
  if (texto.isEmpty) return null;
  return DateTime.tryParse(texto)?.toLocal();
}

/// Interpreta a resposta JSON da RPC `estado_entrada_cliente`.
EstadoEntradaCliente interpretarEstadoEntradaCliente(dynamic resposta) {
  if (resposta is! Map) return const EstadoEntradaCliente(existe: false);
  final mapa = Map<String, dynamic>.from(resposta);
  if (mapa['existe'] != true) return const EstadoEntradaCliente(existe: false);
  return EstadoEntradaCliente(
    existe: true,
    metodoLogin: mapa['metodo_login']?.toString() ?? 'email',
    alterarPassword: mapa['alterar_password'] == true,
    expiraEm: lerDataHoraResposta(mapa['expira_em']),
    pausado: mapa['pausado'] == true,
  );
}

/// Fim da autorização de alteração de password (10 minutos após o clique do
/// administrador). Devolve `null` quando nunca foi autorizada.
DateTime? expiraAlteracaoPasswordEm(DateTime? solicitadaEm) {
  if (solicitadaEm == null) return null;
  return solicitadaEm.add(duracaoAutorizacaoAlteracaoPassword);
}

/// Verdadeiro quando a autorização do administrador ainda está dentro dos
/// 10 minutos.
bool alteracaoPasswordAtiva(DateTime? solicitadaEm, {DateTime? agora}) {
  final expira = expiraAlteracaoPasswordEm(solicitadaEm);
  if (expira == null) return false;
  return expira.isAfter(agora ?? DateTime.now());
}

/// Verdadeiro quando o PostgREST indica que a função/RPC ainda não existe (a
/// migração ainda não foi aplicada).
bool funcaoRpcEmFalta(Object erro) {
  if (erro is! PostgrestException) return false;
  final mensagem = erro.message.toLowerCase();
  return erro.code == 'PGRST202' ||
      erro.code == '42883' ||
      mensagem.contains('could not find the function') ||
      mensagem.contains('does not exist');
}

/// Mensagem legível de um erro vindo das RPCs de acesso do cliente.
String mensagemErroAcessoCliente(Object erro) {
  if (erro is PostgrestException) {
    final mensagem = erro.message.trim();
    if (mensagem.isNotEmpty) return mensagem;
  }
  return erro.toString();
}

/// Pergunta ao servidor se existe conta para o email/telefone indicado e se a
/// alteração de password está autorizada.
Future<EstadoEntradaCliente> consultarEstadoEntradaCliente(
  String identificador,
) async {
  final texto = identificador.trim();
  final alvo = pareceEmail(texto)
      ? texto.toLowerCase()
      : normalizarTelefoneLogin(texto);
  if (alvo.isEmpty) return const EstadoEntradaCliente(existe: false);

  final resposta = await Supabase.instance.client.rpc(
    'estado_entrada_cliente',
    params: {'p_identificador': alvo},
  );
  return interpretarEstadoEntradaCliente(resposta);
}

/// Define a nova password do cliente (sem sessão), dentro da janela de
/// 10 minutos autorizada pelo administrador.
Future<void> definirPasswordCliente({
  required String identificador,
  required String novaPassword,
}) async {
  final texto = identificador.trim();
  final alvo = pareceEmail(texto)
      ? texto.toLowerCase()
      : normalizarTelefoneLogin(texto);
  await Supabase.instance.client.rpc(
    'definir_password_cliente',
    params: {'p_identificador': alvo, 'p_password': novaPassword},
  );
}

