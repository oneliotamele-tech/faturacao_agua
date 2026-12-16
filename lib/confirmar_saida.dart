import 'package:flutter/material.dart';
import 'tema_app.dart';

/// Pede confirmação antes de terminar a sessão.
///
/// Devolve `true` apenas quando o utilizador escolhe explicitamente **Sair**.
/// Fechar o diálogo, tocar fora ou escolher **Cancelar** devolve `false`.
Future<bool> confirmarSaida(BuildContext context) async {
  final confirmado = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Terminar sessão?'),
      content: const Text('Tem a certeza de que deseja sair da sua conta?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: CoresApp.perigo,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Sair'),
        ),
      ],
    ),
  );
  return confirmado == true;
}
