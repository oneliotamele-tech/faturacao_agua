import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'acesso_cliente.dart';
import 'tema_app.dart';

/// Autoriza um cliente a definir uma nova password durante 10 minutos.
///
/// É o botão que o administrador tem no registo do cliente (lista de clientes
/// e página de gestão do cliente). Enquanto a autorização estiver ativa:
///  * o cliente que tenta entrar com o número de telefone (com qualquer
///    password) é levado ao ecrã de definição da nova password;
///  * o cliente que toca em "Esqueci-me da password" é levado ao mesmo ecrã,
///    sem código por email.
///
/// Devolve `true` quando a autorização foi aberta no servidor.
Future<bool> permitirAlteracaoPasswordCliente({
  required BuildContext context,
  required String profileId,
  required String nome,
  required String identificador,
}) async {
  final idLimpo = identificador.trim();
  final porTelefone = idLimpo.isNotEmpty && !pareceEmail(idLimpo);
  final nomeLimpo = nome.trim().isEmpty ? 'cliente' : nome.trim();

  final confirmar = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Permitir alterar password?'),
      content: SingleChildScrollView(
        child: Text(
          'O cliente "$nomeLimpo" poderá definir uma nova password durante os '
          'próximos 10 minutos.\n\n'
          '${porTelefone ? 'Ao entrar com o número $idLimpo (com qualquer password) ou ao tocar em "Esqueci-me da password", o cliente é levado diretamente ao ecrã de definição da nova password.' : 'Ao tocar em "Esqueci-me da password" e indicar $idLimpo, o cliente é levado diretamente ao ecrã de definição da nova password, sem código por email.'}\n\n'
          'Passados os 10 minutos sem alteração, é preciso clicar novamente '
          'neste botão.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Permitir (10 min)'),
        ),
      ],
    ),
  );
  if (confirmar != true || !context.mounted) return false;

  final messenger = ScaffoldMessenger.of(context);
  try {
    final resposta = await Supabase.instance.client.rpc(
      'solicitar_alteracao_password_cliente',
      params: {'p_profile_id': profileId},
    );
    final expira =
        lerDataHoraResposta(resposta) ??
        DateTime.now().add(duracaoAutorizacaoAlteracaoPassword);
    final hora =
        '${expira.hour.toString().padLeft(2, '0')}:'
        '${expira.minute.toString().padLeft(2, '0')}';

    if (!context.mounted) return true;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Autorização ativa'),
        content: Text(
          '"$nomeLimpo" pode definir uma nova password até às $hora '
          '(10 minutos).\n\n'
          '${porTelefone ? 'O cliente deve entrar com o número $idLimpo e qualquer password, ou tocar em "Esqueci-me da password".' : 'O cliente deve tocar em "Esqueci-me da password" e indicar $idLimpo.'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Alteração de password autorizada para $nomeLimpo até às $hora.',
        ),
        backgroundColor: CoresApp.sucesso,
      ),
    );
    return true;
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          funcaoRpcEmFalta(e)
              ? 'A autorização de alteração de password ainda não está ativa '
                    'na base de dados. Aplique a migração '
                    '202612141000_login_telefone_cliente.sql.'
              : 'Não foi possível autorizar: ${mensagemErroAcessoCliente(e)}',
        ),
        backgroundColor: CoresApp.perigo,
      ),
    );
    return false;
  }
}
