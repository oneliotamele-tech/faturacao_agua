import 'package:flutter/material.dart';
import 'leitura_inicial.dart';
import 'tema_app.dart';

/// Pedido devolvido por [AlterarLeituraInicialDialog].
class PedidoLeituraInicial {
  const PedidoLeituraInicial({required this.valor, required this.motivo});

  final double valor;
  final String motivo;
}

/// Pede ao administrador uma correção da leitura da fatura anterior.
///
/// O cliente e o colaborador não escrevem diretamente em `clientes`: o valor
/// só é aplicado quando o administrador aprova o pedido. O administrador usa o
/// diálogo de edição do cliente, que aplica a alteração de imediato.
class AlterarLeituraInicialDialog extends StatefulWidget {
  const AlterarLeituraInicialDialog({
    super.key,
    this.valorAtual,
    this.requerAprovacao = true,
    this.aprovadorDescricao = 'administrador',
  });

  final double? valorAtual;
  final bool requerAprovacao;
  final String aprovadorDescricao;

  @override
  State<AlterarLeituraInicialDialog> createState() =>
      _AlterarLeituraInicialDialogState();
}

class _AlterarLeituraInicialDialogState
    extends State<AlterarLeituraInicialDialog> {
  late final TextEditingController _valorController;
  final _motivoController = TextEditingController();
  String? _erro;

  @override
  void initState() {
    super.initState();
    _valorController = TextEditingController(
      text: formatarLeituraInicial(widget.valorAtual),
    );
  }

  @override
  void dispose() {
    _valorController.dispose();
    _motivoController.dispose();
    super.dispose();
  }

  void _submeter() {
    final erro = validarLeituraInicial(
      _valorController.text,
      obrigatoria: true,
    );
    if (erro != null) {
      setState(() => _erro = erro);
      return;
    }

    final valor = interpretarLeituraInicial(_valorController.text);
    if (valor == null) {
      setState(() => _erro = 'Introduza um valor válido em m³.');
      return;
    }
    if (valor == widget.valorAtual) {
      setState(
        () => _erro =
            'Indique um valor diferente do atual para pedir a alteração.',
      );
      return;
    }

    Navigator.pop(
      context,
      PedidoLeituraInicial(valor: valor, motivo: _motivoController.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textoAtual = widget.valorAtual == null
        ? 'Ainda não indicada'
        : '${formatarLeituraInicial(widget.valorAtual)} m³';

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      gradient: CoresApp.gradienteProfundo,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: SombrasApp.cartao,
                    ),
                    child: const Icon(
                      Icons.speed_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Leitura da fatura anterior',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Corrija os metros cúbicos (m³) usados como ponto '
                          'de partida da primeira fatura.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Fechar',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              BannerInformacao(
                mensagem: widget.requerAprovacao
                    ? 'O pedido será enviado ao ${widget.aprovadorDescricao}. '
                          'A leitura só muda depois da aprovação. As faturas '
                          'já emitidas não são recalculadas.'
                    : 'A alteração é aplicada de imediato. As faturas já '
                          'emitidas não são recalculadas.',
                icone: widget.requerAprovacao
                    ? Icons.hourglass_top_rounded
                    : Icons.info_outline_rounded,
                cor: widget.requerAprovacao ? CoresApp.aviso : CoresApp.azul,
              ),
              const SizedBox(height: 14),
              Text(
                'Valor atual: $textoAtual',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: CoresApp.marinho,
                ),
              ),
              const SizedBox(height: 12),
              CampoApp(
                controlador: _valorController,
                rotulo: 'Novo valor (m³)',
                icone: Icons.speed_rounded,
                tipoTeclado: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textoAjuda: 'Aceita inteiros ou decimais (ex.: 120 ou 120,5).',
              ),
              const SizedBox(height: 12),
              CampoApp(
                controlador: _motivoController,
                rotulo: 'Motivo (opcional)',
                icone: Icons.notes_rounded,
                maxLinhas: 3,
                acaoTeclado: TextInputAction.newline,
                textoAjuda: 'Explique por que motivo o valor está errado.',
              ),
              if (_erro != null) ...[
                const SizedBox(height: 10),
                BannerInformacao(
                  mensagem: _erro!,
                  icone: Icons.error_outline_rounded,
                  cor: CoresApp.perigo,
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancelar'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: BotaoPrincipal(
                      rotulo: widget.requerAprovacao
                          ? 'Enviar pedido'
                          : 'Guardar',
                      icone: widget.requerAprovacao
                          ? Icons.send_rounded
                          : Icons.check_rounded,
                      altura: 48,
                      aoPremir: _submeter,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
