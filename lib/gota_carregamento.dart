import 'package:flutter/material.dart';
import 'tema_app.dart';

/// Indicador de carregamento em forma de gota de água.
///
/// Substitui o `CircularProgressIndicator` nas páginas: a gota enche e
/// esvazia lentamente (ida e volta com `Curves.easeInOut`), o que dá uma
/// sensação mais calma de "a carregar" e combina com o tema da app.
///
/// ```dart
/// const Center(child: GotaCarregamento(mensagem: 'A carregar faturas...'))
/// ```
class GotaCarregamento extends StatefulWidget {
  const GotaCarregamento({
    super.key,
    this.tamanho = 64,
    this.cor = CoresApp.azul,
    this.mensagem,
  });

  /// Altura de referência da gota (a largura é 5/6 da altura).
  final double tamanho;

  /// Cor da água e do contorno.
  final Color cor;

  /// Texto opcional por baixo da gota (ex.: "A carregar faturas...").
  final String? mensagem;

  @override
  State<GotaCarregamento> createState() => _GotaCarregamentoState();
}

class _GotaCarregamentoState extends State<GotaCarregamento>
    with SingleTickerProviderStateMixin {
  /// Um ciclo completo (encher + esvaziar) demora ~3,6 s: enche em ~1,8 s e
  /// esvazia em ~1,8 s.
  late final AnimationController _controlador = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  )..repeat(reverse: true);

  late final Animation<double> _nivel = CurvedAnimation(
    parent: _controlador,
    curve: Curves.easeInOut,
  );

  @override
  void dispose() {
    _controlador.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final largura = widget.tamanho * 5 / 6;

    return Semantics(
      label: widget.mensagem ?? 'A carregar',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _nivel,
            builder: (context, _) => CustomPaint(
              size: Size(largura, widget.tamanho),
              painter: _PintorGota(nivel: _nivel.value, cor: widget.cor),
            ),
          ),
          if (widget.mensagem != null) ...[
            const SizedBox(height: 12),
            Text(
              widget.mensagem!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: CoresApp.tintaSuave,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Desenha a gota: contorno, água até ao [nivel] atual e brilho na superfície.
class _PintorGota extends CustomPainter {
  const _PintorGota({required this.nivel, required this.cor});

  /// 0 = gota vazia, 1 = gota cheia.
  final double nivel;
  final Color cor;

  static Path _formaGota(Size tamanho) {
    final largura = tamanho.width;
    final altura = tamanho.height;

    return Path()
      ..moveTo(largura / 2, 0)
      ..cubicTo(
        largura * 0.66,
        altura * 0.16,
        largura,
        altura * 0.40,
        largura,
        altura * 0.62,
      )
      ..cubicTo(
        largura,
        altura * 0.84,
        largura * 0.72,
        altura,
        largura / 2,
        altura,
      )
      ..cubicTo(largura * 0.28, altura, 0, altura * 0.84, 0, altura * 0.62)
      ..cubicTo(0, altura * 0.40, largura * 0.34, altura * 0.16, largura / 2, 0)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final gota = _formaGota(size);

    canvas.save();
    canvas.clipPath(gota);

    // Interior da gota (vidro).
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = cor.withValues(alpha: 0.12),
    );

    // Água: o topo sobe quando o nível aumenta. O gradiente vertical dá
    // profundidade e liga o azul da marca ao turquesa dos detalhes.
    final topoAgua = size.height * (1 - nivel.clamp(0, 1));
    final tintaAgua = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          cor.withValues(alpha: 0.92),
          Color.lerp(cor, CoresApp.agua, 0.55)!.withValues(alpha: 0.95),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(
      Rect.fromLTRB(0, topoAgua, size.width, size.height),
      tintaAgua,
    );

    // Brilho na superfície da água, para se perceber o movimento.
    canvas.drawOval(
      Rect.fromLTWH(
        size.width * 0.18,
        topoAgua - size.height * 0.04,
        size.width * 0.64,
        size.height * 0.08,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.45),
    );

    canvas.restore();

    // Contorno por cima para a gota ficar sempre bem definida.
    canvas.drawPath(
      gota,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..color = cor,
    );
  }

  @override
  bool shouldRepaint(_PintorGota oldDelegate) =>
      oldDelegate.nivel != nivel || oldDelegate.cor != cor;
}
