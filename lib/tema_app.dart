import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Identidade visual da aplicação.
///
/// A app é azul de ponta a ponta: o marinho profundo dá contraste aos títulos,
/// o azul da marca pinta cabeçalhos e botões e o tom de água (ciano) fica para
/// os detalhes. Todos os valores vivem aqui, por isso qualquer ecrã novo nasce
/// com o mesmo aspecto em vez de inventar cores próprias.
class CoresApp {
  const CoresApp._();

  /// Azul quase preto dos títulos e das barras mais escuras.
  static const marinho = Color(0xFF07253D);

  /// Azul da marca: botões, ícones activos e destaques.
  static const azul = Color(0xFF1567C5);

  /// Azul fechado para o fim dos gradientes.
  static const azulForte = Color(0xFF0C4A93);

  /// Azul aberto para realces e ícones sobre fundo claro.
  static const azulClaro = Color(0xFF3F92EA);

  /// Turquesa da água, usado com conta-gotas nos detalhes.
  static const agua = Color(0xFF33BCD9);

  /// Fundo azulado muito suave (chips, cabeçalhos de tabela, avisos).
  static const neblina = Color(0xFFEAF2FC);
  static const neblinaForte = Color(0xFFD7E7FA);

  /// Fundo geral da aplicação.
  static const fundo = Color(0xFFF4F7FC);

  static const cartao = Color(0xFFFFFFFF);
  static const borda = Color(0xFFDCE6F3);
  static const bordaSuave = Color(0xFFEDF3FA);

  /// Texto principal e texto secundário.
  static const tinta = Color(0xFF13293D);
  static const tintaSuave = Color(0xFF5E7589);

  static const sucesso = Color(0xFF147F5C);
  static const aviso = Color(0xFFC67A05);
  static const perigo = Color(0xFFC93A3A);

  /// Gradiente da barra superior e dos cartões de destaque.
  static const gradienteMarca = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF0A3B6E), azul, Color(0xFF2C86E0)],
    stops: [0, 0.55, 1],
  );

  /// Gradiente mais fechado, para pequenos blocos (ícones, selos).
  static const gradienteProfundo = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [azulForte, azul],
  );

  /// Gradiente "de água", para o brilho dos detalhes.
  static const gradienteAgua = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF2AA3D6), agua],
  );

  /// Fundo dos ecrãs de entrada e de estados vazios.
  static const gradienteFundo = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFF8FBFF), fundo, Color(0xFFE9F1FB)],
  );
}

/// Raios usados nos cantos. Manter poucos valores é o que faz o ecrã parecer
/// desenhado por uma pessoa e não uma colagem de widgets.
class RaiosApp {
  const RaiosApp._();

  static const campo = 14.0;
  static const botao = 16.0;
  static const cartao = 20.0;
  static const dialogo = 26.0;
}

/// Sombras em camadas: uma difusa grande (o "peso") e outra curta (o contacto
/// com a superfície). Todas tingidas de azul para não ficarem cinzentas.
class SombrasApp {
  const SombrasApp._();

  static const cartao = <BoxShadow>[
    BoxShadow(color: Color(0x140B3055), blurRadius: 26, offset: Offset(0, 12)),
    BoxShadow(color: Color(0x0A0B3055), blurRadius: 6, offset: Offset(0, 2)),
  ];

  static const elevada = <BoxShadow>[
    BoxShadow(color: Color(0x1F0B3055), blurRadius: 34, offset: Offset(0, 16)),
    BoxShadow(color: Color(0x0D0B3055), blurRadius: 8, offset: Offset(0, 3)),
  ];

  static const botao = <BoxShadow>[
    BoxShadow(color: Color(0x3D1567C5), blurRadius: 20, offset: Offset(0, 10)),
    BoxShadow(color: Color(0x1A0C4A93), blurRadius: 4, offset: Offset(0, 2)),
  ];

  /// Sombra que sobe da base do ecrã (barra de abas fixa).
  static const barra = <BoxShadow>[
    BoxShadow(color: Color(0x120B3055), blurRadius: 18, offset: Offset(0, -6)),
  ];
}

/// Tipo de letra único da app, só com pesos e espaçamentos afinados.
TextStyle _estilo(
  double tamanho,
  FontWeight peso, {
  Color cor = CoresApp.tinta,
  double? altura,
  double espacamento = 0,
}) {
  return TextStyle(
    fontSize: tamanho,
    fontWeight: peso,
    color: cor,
    height: altura,
    letterSpacing: espacamento,
  );
}

/// Tema claro da aplicação.
///
/// Além das cores, define o aspecto de tudo o que aparece repetido: campos
/// (brancos, cantos redondos, contorno que fica azul ao escrever), botões
/// (52 px de altura, cantos de 16), cartões com sombra suave, abas em forma de
/// pastilha e avisos flutuantes.
ThemeData temaDaApp() {
  final esquema = ColorScheme.fromSeed(seedColor: CoresApp.azul).copyWith(
    primary: CoresApp.azul,
    onPrimary: Colors.white,
    primaryContainer: CoresApp.neblina,
    onPrimaryContainer: CoresApp.marinho,
    secondary: CoresApp.agua,
    onSecondary: CoresApp.marinho,
    secondaryContainer: const Color(0xFFDDF3F9),
    onSecondaryContainer: CoresApp.marinho,
    tertiary: CoresApp.azulClaro,
    onTertiary: Colors.white,
    surface: CoresApp.cartao,
    onSurface: CoresApp.tinta,
    surfaceContainerHighest: CoresApp.neblina,
    onSurfaceVariant: CoresApp.tintaSuave,
    outline: CoresApp.borda,
    outlineVariant: CoresApp.bordaSuave,
    error: CoresApp.perigo,
    onError: Colors.white,
    shadow: const Color(0xFF0B3055),
    inverseSurface: CoresApp.marinho,
    onInverseSurface: Colors.white,
    inversePrimary: CoresApp.azulClaro,
  );

  final texto = TextTheme(
    displaySmall: _estilo(
      30,
      FontWeight.w700,
      cor: CoresApp.marinho,
      espacamento: -0.6,
    ),
    headlineMedium: _estilo(
      25,
      FontWeight.w700,
      cor: CoresApp.marinho,
      espacamento: -0.4,
    ),
    headlineSmall: _estilo(
      22,
      FontWeight.w700,
      cor: CoresApp.marinho,
      espacamento: -0.3,
    ),
    titleLarge: _estilo(
      18,
      FontWeight.w700,
      cor: CoresApp.marinho,
      espacamento: -0.2,
    ),
    titleMedium: _estilo(15.5, FontWeight.w600),
    titleSmall: _estilo(
      13.5,
      FontWeight.w600,
      cor: CoresApp.tintaSuave,
      espacamento: 0.1,
    ),
    bodyLarge: _estilo(15, FontWeight.w400, altura: 1.4),
    bodyMedium: _estilo(13.8, FontWeight.w400, altura: 1.4),
    bodySmall: _estilo(
      12,
      FontWeight.w400,
      cor: CoresApp.tintaSuave,
      altura: 1.35,
    ),
    labelLarge: _estilo(14.5, FontWeight.w600, espacamento: 0.2),
    labelMedium: _estilo(
      12,
      FontWeight.w600,
      cor: CoresApp.tintaSuave,
      espacamento: 0.3,
    ),
    labelSmall: _estilo(
      10.5,
      FontWeight.w700,
      cor: CoresApp.tintaSuave,
      espacamento: 0.6,
    ),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: esquema,
    textTheme: texto,
    scaffoldBackgroundColor: CoresApp.fundo,
    splashColor: CoresApp.azul.withValues(alpha: 0.06),
    highlightColor: CoresApp.azul.withValues(alpha: 0.04),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: CoresApp.azul,
      selectionColor: CoresApp.azul.withValues(alpha: 0.22),
      selectionHandleColor: CoresApp.azul,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: CoresApp.azulForte,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shadowColor: const Color(0x33000000),
      elevation: 0,
      scrolledUnderElevation: 2,
      centerTitle: false,
      toolbarHeight: 60,
      titleTextStyle: _estilo(
        18,
        FontWeight.w700,
        cor: Colors.white,
        espacamento: 0.1,
      ),
      iconTheme: const IconThemeData(color: Colors.white),
      actionsIconTheme: const IconThemeData(color: Colors.white),
      systemOverlayStyle: SystemUiOverlayStyle.light,
    ),
    cardTheme: CardThemeData(
      elevation: 8,
      shadowColor: const Color(0x220B3055),
      color: CoresApp.cartao,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(RaiosApp.cartao),
        side: const BorderSide(color: CoresApp.bordaSuave),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: CoresApp.cartao,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
      labelStyle: _estilo(14.5, FontWeight.w500, cor: CoresApp.tintaSuave),
      floatingLabelStyle: _estilo(
        13,
        FontWeight.w600,
        cor: CoresApp.azul,
        espacamento: 0.1,
      ),
      hintStyle: _estilo(14, FontWeight.w400, cor: const Color(0xFF93A6B9)),
      helperStyle: _estilo(11.5, FontWeight.w400, cor: CoresApp.tintaSuave),
      errorStyle: _estilo(11.5, FontWeight.w600, cor: CoresApp.perigo),
      prefixIconColor: CoresApp.azul,
      suffixIconColor: CoresApp.tintaSuave,
      prefixIconConstraints: const BoxConstraints(minWidth: 46, minHeight: 46),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(RaiosApp.campo),
        borderSide: const BorderSide(color: CoresApp.borda),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(RaiosApp.campo),
        borderSide: const BorderSide(color: CoresApp.borda),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(RaiosApp.campo),
        borderSide: const BorderSide(color: CoresApp.azul, width: 1.8),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(RaiosApp.campo),
        borderSide: const BorderSide(color: CoresApp.perigo, width: 1.4),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(RaiosApp.campo),
        borderSide: const BorderSide(color: CoresApp.perigo, width: 1.8),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(RaiosApp.campo),
        borderSide: const BorderSide(color: CoresApp.bordaSuave),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: CoresApp.azul,
        foregroundColor: Colors.white,
        disabledBackgroundColor: CoresApp.neblinaForte,
        disabledForegroundColor: const Color(0xFF9EB4CA),
        elevation: 0,
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        textStyle: _estilo(
          15,
          FontWeight.w600,
          cor: Colors.white,
          espacamento: 0.2,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(RaiosApp.botao),
        ),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: CoresApp.azul,
        foregroundColor: Colors.white,
        disabledBackgroundColor: CoresApp.neblinaForte,
        disabledForegroundColor: const Color(0xFF9EB4CA),
        elevation: 3,
        shadowColor: const Color(0x4D0C4A93),
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        textStyle: _estilo(14.5, FontWeight.w600, cor: Colors.white),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(RaiosApp.botao),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: CoresApp.azul,
        backgroundColor: Colors.white,
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        side: const BorderSide(color: CoresApp.neblinaForte, width: 1.5),
        textStyle: _estilo(14.5, FontWeight.w600, cor: CoresApp.azul),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(RaiosApp.botao),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: CoresApp.azul,
        textStyle: _estilo(14, FontWeight.w600, cor: CoresApp.azul),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: CoresApp.azul),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: CoresApp.azul,
      foregroundColor: Colors.white,
      elevation: 6,
      focusElevation: 8,
      highlightElevation: 10,
      extendedTextStyle: _estilo(14, FontWeight.w600, cor: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: CoresApp.marinho,
      contentTextStyle: _estilo(
        13.5,
        FontWeight.w500,
        cor: Colors.white,
        altura: 1.35,
      ),
      actionTextColor: CoresApp.agua,
      elevation: 6,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: CoresApp.cartao,
      surfaceTintColor: Colors.transparent,
      shadowColor: const Color(0x400B3055),
      elevation: 14,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      titleTextStyle: _estilo(
        19,
        FontWeight.w700,
        cor: CoresApp.marinho,
        espacamento: -0.2,
      ),
      contentTextStyle: _estilo(14, FontWeight.w400, altura: 1.45),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(RaiosApp.dialogo),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: CoresApp.azulForte,
      unselectedLabelColor: CoresApp.tintaSuave,
      labelStyle: _estilo(13.5, FontWeight.w700, cor: CoresApp.azulForte),
      unselectedLabelStyle: _estilo(
        13.5,
        FontWeight.w500,
        cor: CoresApp.tintaSuave,
      ),
      indicator: BoxDecoration(
        color: CoresApp.neblinaForte,
        borderRadius: BorderRadius.circular(12),
      ),
      indicatorSize: TabBarIndicatorSize.tab,
      dividerColor: Colors.transparent,
      overlayColor: WidgetStatePropertyAll(
        CoresApp.azul.withValues(alpha: 0.06),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: CoresApp.neblina,
      selectedColor: CoresApp.neblinaForte,
      surfaceTintColor: Colors.transparent,
      labelStyle: _estilo(11.5, FontWeight.w600, cor: CoresApp.azulForte),
      side: const BorderSide(color: CoresApp.bordaSuave),
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      elevation: 0,
      pressElevation: 0,
    ),
    dividerTheme: const DividerThemeData(
      color: CoresApp.bordaSuave,
      thickness: 1,
      space: 20,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: CoresApp.azul,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      titleTextStyle: _estilo(15, FontWeight.w600),
      subtitleTextStyle: _estilo(
        12.5,
        FontWeight.w400,
        cor: CoresApp.tintaSuave,
        altura: 1.35,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: CoresApp.azul,
      circularTrackColor: CoresApp.neblina,
      linearTrackColor: CoresApp.neblina,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: CoresApp.cartao,
      modalBackgroundColor: CoresApp.cartao,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      dragHandleColor: CoresApp.neblinaForte,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: CoresApp.cartao,
      surfaceTintColor: Colors.transparent,
      elevation: 10,
      shadowColor: const Color(0x330B3055),
      textStyle: _estilo(14, FontWeight.w500),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: CoresApp.marinho,
        borderRadius: BorderRadius.circular(10),
      ),
      textStyle: _estilo(12, FontWeight.w500, cor: Colors.white),
      waitDuration: const Duration(milliseconds: 500),
    ),
    scrollbarTheme: ScrollbarThemeData(
      radius: const Radius.circular(8),
      thickness: const WidgetStatePropertyAll(6),
      thumbColor: WidgetStatePropertyAll(CoresApp.azul.withValues(alpha: 0.35)),
    ),
  );
}

// ---------------------------------------------------------------------------
// Peças reutilizáveis
// ---------------------------------------------------------------------------

/// Fundo dos ecrãs de entrada: gradiente claro com dois brilhos azuis muito
/// suaves, para a página não ser um branco chapado.
class FundoAzul extends StatelessWidget {
  const FundoAzul({super.key, required this.child, this.gradiente});

  final Widget child;
  final Gradient? gradiente;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(gradient: gradiente ?? CoresApp.gradienteFundo),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: -130,
            right: -90,
            child: _Brilho(
              tamanho: 340,
              cor: CoresApp.azulClaro.withValues(alpha: 0.20),
            ),
          ),
          Positioned(
            bottom: -150,
            left: -100,
            child: _Brilho(
              tamanho: 320,
              cor: CoresApp.agua.withValues(alpha: 0.16),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _Brilho extends StatelessWidget {
  const _Brilho({required this.tamanho, required this.cor});

  final double tamanho;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: tamanho,
        height: tamanho,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [cor, cor.withValues(alpha: 0)]),
        ),
      ),
    );
  }
}

/// Fundo em gradiente da barra superior, com duas gotas desenhadas em marca de
/// água. É o que dá personalidade à app sem precisar de imagens.
class FundoBarraAzul extends StatelessWidget {
  const FundoBarraAzul({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: CoresApp.gradienteMarca,
        boxShadow: SombrasApp.barra,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            right: -22,
            top: -34,
            child: Icon(
              Icons.water_drop,
              size: 122,
              color: Colors.white.withValues(alpha: 0.08),
            ),
          ),
          Positioned(
            right: 86,
            bottom: -30,
            child: Icon(
              Icons.water_drop,
              size: 58,
              color: Colors.white.withValues(alpha: 0.06),
            ),
          ),
        ],
      ),
    );
  }
}

/// Barra superior padrão: gradiente azul, título a branco, botão de voltar e
/// ações opcionais. Usar sempre esta função evita que cada ecrã pinte a sua.
AppBar barraAzul(
  BuildContext context, {
  required String titulo,
  String? subtitulo,
  List<Widget>? acoes,
  bool voltar = true,
  Widget? tituloPersonalizado,
}) {
  return AppBar(
    backgroundColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    automaticallyImplyLeading: voltar,
    toolbarHeight: subtitulo == null ? 60 : 76,
    flexibleSpace: const FundoBarraAzul(),
    title:
        tituloPersonalizado ??
        (subtitulo == null
            ? Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis)
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(
                    subtitulo,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: Colors.white.withValues(alpha: 0.78),
                      letterSpacing: 0.1,
                    ),
                  ),
                ],
              )),
    actions: acoes,
  );
}

/// Cartão branco com cantos grandes, contorno quase invisível e sombra difusa.
class CartaoApp extends StatelessWidget {
  const CartaoApp({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.aoTocar,
    this.cor,
    this.gradiente,
    this.raio = RaiosApp.cartao,
    this.sombra = SombrasApp.cartao,
    this.borda,
    this.margem,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? aoTocar;
  final Color? cor;
  final Gradient? gradiente;
  final double raio;
  final List<BoxShadow> sombra;
  final Color? borda;
  final EdgeInsetsGeometry? margem;

  @override
  Widget build(BuildContext context) {
    final decoracao = BoxDecoration(
      color: gradiente == null ? (cor ?? CoresApp.cartao) : null,
      gradient: gradiente,
      borderRadius: BorderRadius.circular(raio),
      border: gradiente == null
          ? Border.all(color: borda ?? CoresApp.bordaSuave)
          : null,
      boxShadow: sombra,
    );

    return Container(
      margin: margem,
      decoration: decoracao,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(raio),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: aoTocar,
          borderRadius: BorderRadius.circular(raio),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Botão principal da app: gradiente azul, sombra colorida e estado de
/// carregamento. É usado nas ações que fecham um formulário (entrar, enviar,
/// guardar), por isso tem 54 px de altura para o dedo acertar sempre.
class BotaoPrincipal extends StatelessWidget {
  const BotaoPrincipal({
    super.key,
    required this.rotulo,
    this.aoPremir,
    this.icone,
    this.carregando = false,
    this.altura = 54,
    this.corInicio = CoresApp.azulClaro,
    this.corFim = CoresApp.azul,
    this.expandido = true,
  });

  final String rotulo;
  final VoidCallback? aoPremir;
  final IconData? icone;
  final bool carregando;
  final double altura;
  final Color corInicio;
  final Color corFim;
  final bool expandido;

  @override
  Widget build(BuildContext context) {
    final activo = aoPremir != null && !carregando;
    return Container(
      height: altura,
      width: expandido ? double.infinity : null,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: activo
              ? [corInicio, corFim]
              : [CoresApp.neblinaForte, CoresApp.borda],
        ),
        borderRadius: BorderRadius.circular(RaiosApp.botao),
        boxShadow: activo ? SombrasApp.botao : const [],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(RaiosApp.botao),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: activo ? aoPremir : null,
          child: Center(
            child: carregando
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      valueColor: AlwaysStoppedAnimation(Colors.white),
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icone != null) ...[
                        Icon(icone, size: 20, color: Colors.white),
                        const SizedBox(width: 10),
                      ],
                      Text(
                        rotulo,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Campo de texto padrão.
///
/// Concentra o que os teclados do telemóvel precisam: tipo de teclado certo,
/// tecla "seguinte"/"feito" a ligar os campos, sugestões de preenchimento
/// automático e correção desligada nos emails e passwords.
class CampoApp extends StatelessWidget {
  const CampoApp({
    super.key,
    required this.controlador,
    required this.rotulo,
    this.icone,
    this.dica,
    this.tipoTeclado,
    this.acaoTeclado = TextInputAction.next,
    this.aoSubmeter,
    this.aoAlterar,
    this.aoTocar,
    this.sufixo,
    this.obscuro = false,
    this.textoAjuda,
    this.preencherAutomaticamente,
    this.maxLinhas = 1,
    this.capitalizacao = TextCapitalization.none,
    this.validador,
    this.activo = true,
    this.semSugestoes = false,
    this.estiloTexto,
    this.foco,
  });

  final TextEditingController controlador;
  final String rotulo;
  final IconData? icone;
  final String? dica;
  final TextInputType? tipoTeclado;
  final TextInputAction acaoTeclado;
  final ValueChanged<String>? aoSubmeter;
  final ValueChanged<String>? aoAlterar;
  final VoidCallback? aoTocar;
  final Widget? sufixo;
  final bool obscuro;
  final String? textoAjuda;
  final Iterable<String>? preencherAutomaticamente;
  final int maxLinhas;
  final TextCapitalization capitalizacao;
  final FormFieldValidator<String>? validador;
  final bool activo;
  final bool semSugestoes;
  final TextStyle? estiloTexto;
  final FocusNode? foco;

  @override
  Widget build(BuildContext context) {
    final semCorrecao =
        tipoTeclado == TextInputType.emailAddress || obscuro || semSugestoes;
    return TextFormField(
      controller: controlador,
      focusNode: foco,
      validator: validador,
      enabled: activo,
      obscureText: obscuro,
      maxLines: obscuro ? 1 : maxLinhas,
      keyboardType: tipoTeclado,
      textInputAction: acaoTeclado,
      textCapitalization: capitalizacao,
      autofillHints: preencherAutomaticamente,
      autocorrect: !semCorrecao,
      enableSuggestions: !semCorrecao,
      enableIMEPersonalizedLearning: !obscuro,
      onChanged: aoAlterar,
      onTap: aoTocar,
      onFieldSubmitted: aoSubmeter,
      // Tocar fora fecha o teclado no telemóvel. No browser não forçamos o
      // unfocus para não interromper a ligação de input ao mudar de campo.
      onTapOutside: kIsWeb ? null : (_) => FocusScope.of(context).unfocus(),
      // Dá folga acima do teclado quando o campo está no fundo do formulário.
      scrollPadding: const EdgeInsets.only(bottom: 120),
      style: estiloTexto,
      decoration: InputDecoration(
        labelText: rotulo,
        hintText: dica,
        helperText: textoAjuda,
        helperMaxLines: 3,
        prefixIcon: icone == null ? null : Icon(icone, size: 21),
        suffixIcon: sufixo,
      ),
    );
  }
}

/// Campo de pesquisa em forma de pastilha, com sombra leve.
class CampoPesquisa extends StatelessWidget {
  const CampoPesquisa({
    super.key,
    required this.controlador,
    required this.dica,
    this.aoAlterar,
    this.aoLimpar,
    this.aoSubmeter,
  });

  final TextEditingController controlador;
  final String dica;
  final ValueChanged<String>? aoAlterar;
  final VoidCallback? aoLimpar;
  final ValueChanged<String>? aoSubmeter;

  @override
  Widget build(BuildContext context) {
    final vazio = controlador.text.isEmpty;
    return Container(
      decoration: BoxDecoration(
        color: CoresApp.cartao,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: CoresApp.bordaSuave),
        boxShadow: SombrasApp.cartao,
      ),
      child: TextField(
        controller: controlador,
        onChanged: aoAlterar,
        onSubmitted: aoSubmeter,
        textInputAction: TextInputAction.search,
        textCapitalization: TextCapitalization.none,
        onTapOutside: (_) => FocusScope.of(context).unfocus(),
        decoration: InputDecoration(
          hintText: dica,
          filled: false,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          prefixIcon: const Icon(Icons.search_rounded, size: 22),
          suffixIcon: vazio
              ? null
              : IconButton(
                  tooltip: 'Limpar pesquisa',
                  visualDensity: VisualDensity.compact,
                  onPressed: aoLimpar,
                  icon: const Icon(Icons.close_rounded, size: 19),
                ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
      ),
    );
  }
}

/// Pastilha de estado (pendente/aprovada/rejeitada), com fundo ténue e letra
/// pequena em maiúsculas. Substitui as linhas "Estado: ..." em texto corrido.
class SeloEstado extends StatelessWidget {
  const SeloEstado({
    super.key,
    required this.texto,
    required this.cor,
    this.icone,
  });

  final String texto;
  final Color cor;
  final IconData? icone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: cor.withValues(alpha: 0.26)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icone != null) ...[
            Icon(icone, size: 12, color: cor),
            const SizedBox(width: 4),
          ],
          Text(
            texto.toUpperCase(),
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: cor,
            ),
          ),
        ],
      ),
    );
  }
}

/// Estado vazio com ícone dentro de um círculo azul suave. Dá uma resposta
/// visível em vez de uma frase solta no meio do ecrã.
class EstadoVazio extends StatelessWidget {
  const EstadoVazio({
    super.key,
    required this.mensagem,
    this.titulo,
    this.icone = Icons.water_drop_outlined,
  });

  final String mensagem;
  final String? titulo;
  final IconData icone;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 78,
              height: 78,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFF7FBFF), CoresApp.neblina],
                ),
                border: Border.all(color: CoresApp.borda),
                boxShadow: SombrasApp.cartao,
              ),
              child: Icon(icone, size: 34, color: CoresApp.azulClaro),
            ),
            const SizedBox(height: 16),
            if (titulo != null) ...[
              Text(
                titulo!,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
            ],
            Text(
              mensagem,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: CoresApp.tintaSuave),
            ),
          ],
        ),
      ),
    );
  }
}

/// Aviso curto com fundo tingido. Usado para explicar regras (aprovações,
/// limites de conta, estados de pagamento).
class BannerInformacao extends StatelessWidget {
  const BannerInformacao({
    super.key,
    required this.mensagem,
    this.icone = Icons.info_outline,
    this.cor = CoresApp.azul,
  });

  final String mensagem;
  final IconData icone;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cor.withValues(alpha: 0.20)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icone, size: 18, color: cor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              mensagem,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: cor == CoresApp.azul ? CoresApp.marinho : cor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Círculo com as iniciais do nome. Evita fotos de perfil vazias e dá um ponto
/// de cor às listas de clientes e de equipa.
class AvatarLetra extends StatelessWidget {
  const AvatarLetra({super.key, required this.nome, this.tamanho = 44});

  final String nome;
  final double tamanho;

  @override
  Widget build(BuildContext context) {
    final partes = nome
        .trim()
        .split(RegExp(r'\s+'))
        .where((parte) => parte.isNotEmpty)
        .toList();
    final String iniciais;
    if (partes.isEmpty) {
      iniciais = '?';
    } else if (partes.length == 1) {
      iniciais = partes.first.substring(0, 1).toUpperCase();
    } else {
      iniciais = (partes.first.substring(0, 1) + partes.last.substring(0, 1))
          .toUpperCase();
    }

    return Container(
      width: tamanho,
      height: tamanho,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [CoresApp.neblina, CoresApp.neblinaForte],
        ),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: SombrasApp.cartao,
      ),
      child: Text(
        iniciais,
        style: TextStyle(
          fontSize: tamanho * 0.34,
          fontWeight: FontWeight.w800,
          color: CoresApp.azulForte,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

/// Título de secção com ícone opcional e ação à direita.
class CabecalhoSeccao extends StatelessWidget {
  const CabecalhoSeccao({
    super.key,
    required this.titulo,
    this.descricao,
    this.icone,
    this.acao,
  });

  final String titulo;
  final String? descricao;
  final IconData? icone;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icone != null) ...[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: CoresApp.neblina,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icone, size: 19, color: CoresApp.azul),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(titulo, style: Theme.of(context).textTheme.titleLarge),
              if (descricao != null) ...[
                const SizedBox(height: 3),
                Text(descricao!, style: Theme.of(context).textTheme.bodySmall),
              ],
            ],
          ),
        ),
        if (acao != null) ...[const SizedBox(width: 8), acao!],
      ],
    );
  }
}
