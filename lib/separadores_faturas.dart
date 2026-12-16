import 'package:flutter/material.dart';
import 'faturas_cliente.dart';
import 'tema_app.dart';

/// Ordem dos separadores de faturas usada em todos os dashboards (cliente,
/// colaborador e administrador): Pendentes → Aprovadas → Rejeitadas.
const List<GrupoFatura> gruposSeparadoresFaturas = [
  GrupoFatura.pendente,
  GrupoFatura.aprovada,
  GrupoFatura.rejeitada,
];

/// Nome do separador com a contagem, ex.: `Pendentes (2)`.
///
/// Sem faturas no grupo mostra apenas o nome, para não poluir a barra.
String tituloSeparadorFaturas(String nome, int total) =>
    total > 0 ? '$nome ($total)' : nome;

/// Mantém a barra de separadores fixa no topo enquanto a lista de faturas
/// rola por baixo.
class BarraSeparadoresFaturas extends SliverPersistentHeaderDelegate {
  const BarraSeparadoresFaturas(this.tabBar, {required this.corDeFundo});

  final TabBar tabBar;
  final Color corDeFundo;

  @override
  double get minExtent => tabBar.preferredSize.height;

  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        color: corDeFundo,
        boxShadow: overlapsContent ? SombrasApp.barra : const [],
        border: Border(
          bottom: BorderSide(
            color: overlapsContent ? CoresApp.borda : Colors.transparent,
          ),
        ),
      ),
      child: tabBar,
    );
  }

  @override
  bool shouldRebuild(BarraSeparadoresFaturas oldDelegate) {
    return oldDelegate.tabBar != tabBar || oldDelegate.corDeFundo != corDeFundo;
  }
}

/// Dados completos de uma fatura para apresentação nos cartões.
///
/// Os textos já chegam formatados (moeda, datas, consumo) para o mesmo cartão
/// poder ser usado nas faturas do sistema, nas faturas anexadas e nos
/// comprovativos de pagamento sem duplicar a apresentação.
class DetalheFatura {
  const DetalheFatura({
    required this.numero,
    required this.estadoRotulo,
    required this.corEstado,
    required this.valorFormatado,
    this.cliente,
    this.email,
    this.codigoCliente,
    this.consumo,
    this.dataReferenciaRotulo = 'Emitida em',
    this.dataReferencia,
    this.vencimentoRotulo = 'Vencimento',
    this.vencimento,
    this.origemRotulo = 'Origem',
    this.origem,
    this.fotoContadorDisponivel = false,
    this.fotoFaturaDisponivel = false,
    this.rotuloFotoFatura = 'Ver fatura',
    this.aoVerFotoContador,
    this.aoVerFotoFatura,
    this.acoes = const [],
    this.icone = Icons.receipt_long_rounded,
  });

  final String numero;
  final String estadoRotulo;
  final Color corEstado;
  final String valorFormatado;
  final String? cliente;
  final String? email;
  final String? codigoCliente;
  final String? consumo;
  final String dataReferenciaRotulo;
  final String? dataReferencia;
  final String vencimentoRotulo;
  final String? vencimento;
  final String origemRotulo;
  final String? origem;
  final bool fotoContadorDisponivel;
  final bool fotoFaturaDisponivel;
  final String rotuloFotoFatura;
  final VoidCallback? aoVerFotoContador;
  final VoidCallback? aoVerFotoFatura;
  final List<Widget> acoes;
  final IconData icone;
}

/// Cartão único de detalhes de fatura usado em **Faturas**, **Anexadas** e
/// **Pagamentos**.
///
/// Mostra sempre os mesmos campos (cliente, email, código, consumo, datas,
/// origem e valor/estado) independentemente do estado da fatura, incluindo os
/// botões para abrir a fotografia do contador e/ou a imagem da fatura.
class CartaoDetalhesFatura extends StatelessWidget {
  const CartaoDetalhesFatura({super.key, required this.detalhe});

  final DetalheFatura detalhe;

  @override
  Widget build(BuildContext context) {
    final temFotoContador =
        detalhe.fotoContadorDisponivel && detalhe.aoVerFotoContador != null;
    final temFotoFatura =
        detalhe.fotoFaturaDisponivel && detalhe.aoVerFotoFatura != null;
    final temRodape =
        temFotoContador || temFotoFatura || detalhe.acoes.isNotEmpty;

    return CartaoApp(
      margem: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: detalhe.corEstado.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(detalhe.icone, color: detalhe.corEstado, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Fatura ${detalhe.numero}',
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: CoresApp.marinho,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SeloEstado(
                        texto: detalhe.estadoRotulo,
                        cor: detalhe.corEstado,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      detalhe.valorFormatado,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: CoresApp.marinho,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 8),
          if (_temTexto(detalhe.cliente))
            _linhaDetalhe('Cliente', detalhe.cliente!),
          if (_temTexto(detalhe.email)) _linhaDetalhe('Email', detalhe.email!),
          if (_temTexto(detalhe.codigoCliente))
            _linhaDetalhe('Código do cliente', detalhe.codigoCliente!),
          if (_temTexto(detalhe.consumo))
            _linhaDetalhe('Consumo', detalhe.consumo!),
          if (_temTexto(detalhe.dataReferencia))
            _linhaDetalhe(
              detalhe.dataReferenciaRotulo,
              detalhe.dataReferencia!,
            ),
          if (_temTexto(detalhe.vencimento))
            _linhaDetalhe(detalhe.vencimentoRotulo, detalhe.vencimento!),
          if (_temTexto(detalhe.origem))
            _linhaDetalhe(detalhe.origemRotulo, detalhe.origem!),
          if (temRodape) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (temFotoContador)
                  TextButton.icon(
                    onPressed: detalhe.aoVerFotoContador,
                    icon: const Icon(Icons.water_drop_outlined, size: 18),
                    label: const Text('Foto do contador'),
                  ),
                if (temFotoFatura)
                  TextButton.icon(
                    onPressed: detalhe.aoVerFotoFatura,
                    icon: const Icon(Icons.receipt_long_outlined, size: 18),
                    label: Text(detalhe.rotuloFotoFatura),
                  ),
                ...detalhe.acoes,
              ],
            ),
          ],
        ],
      ),
    );
  }

  static bool _temTexto(String? valor) => (valor ?? '').trim().isNotEmpty;

  Widget _linhaDetalhe(String rotulo, String valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              rotulo,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: CoresApp.tintaSuave,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              valor,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: CoresApp.tinta,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
