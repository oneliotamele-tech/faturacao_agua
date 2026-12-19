import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'firebase_options.dart';
import 'notificacoes.dart';

/// Handler de mensagens recebidas com a app fechada (Android/iOS).
///
/// Tem de ser uma função de topo; é registada com
/// `FirebaseMessaging.onBackgroundMessage` em `main.dart`.
@pragma('vm:entry-point')
Future<void> notificacoesBackgroundHandler(RemoteMessage mensagem) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
  } catch (erro) {
    if (kDebugMode) {
      debugPrint('[notificacoes] background: $erro');
    }
  }
}

/// Serviço de notificações push (FCM) e registo do dispositivo no Supabase.
///
/// Fluxo:
///  * `inicializar()` — depois do login: pede permissão, obtém o token FCM,
///    guarda-o em `dispositivos_tokens` (RPC `guardar_token_dispositivo`) e
///    começa a ouvir mensagens em primeiro plano e aberturas de notificação.
///  * `encerrarSessao()` — no logout: remove o token do Supabase e invalida-o
///    no FCM para o dispositivo deixar de receber avisos da conta anterior.
class NotificacoesService {
  NotificacoesService._();

  static bool _iniciado = false;
  static bool _listenersRegistados = false;
  static String? _tokenRegistado;

  static final StreamController<MensagemNotificacao> _emPrimeiroPlano =
      StreamController<MensagemNotificacao>.broadcast();
  static final StreamController<MensagemNotificacao> _abertas =
      StreamController<MensagemNotificacao>.broadcast();

  /// Mensagens que chegaram com a app aberta (mostrar aviso no ecrã).
  static Stream<MensagemNotificacao> get mensagensEmPrimeiroPlano =>
      _emPrimeiroPlano.stream;

  /// Notificações tocadas pelo utilizador (app aberta ou retomada).
  static Stream<MensagemNotificacao> get mensagensAbertas => _abertas.stream;

  static bool get firebaseDisponivel {
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static String? get tokenRegistado => _tokenRegistado;

  /// Inicializa o serviço. É seguro chamar várias vezes; sem Firebase (por
  /// exemplo no Windows ou nos testes) não faz nada.
  static Future<void> inicializar() async {
    if (_iniciado || !firebaseDisponivel) return;
    _iniciado = true;

    try {
      final messaging = FirebaseMessaging.instance;

      await messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      final definicoes = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      _registarListeners(messaging);

      // Mesmo com a permissão negada, os listeners ficam ativos. Se o
      // utilizador voltar a ligar as notificações nas definições do sistema,
      // o próximo arranque volta a pedir o token.
      if (definicoes.authorizationStatus == AuthorizationStatus.denied) {
        return;
      }

      await _registarTokenAtual();
    } catch (erro) {
      // Permite tentar novamente no próximo login/arranque. Os listeners
      // ficam registados uma única vez (ver `_registarListeners`).
      _iniciado = false;
      if (kDebugMode) {
        debugPrint('[notificacoes] falha ao inicializar: $erro');
      }
    }
  }

  /// Lista as mensagens e as mudanças de token uma única vez por execução.
  ///
  /// O `firebase_messaging` 17 marca `onTokenRefresh`/`getToken` como
  /// obsoletos a favor do registo por FID (`register()`/`onRegistered`), mas
  /// esse registo está desligado por omissão no Android/iOS. Continuamos a
  /// usar o token FCM clássico, que é o aceite pelo envio HTTP v1 do Worker.
  static void _registarListeners(FirebaseMessaging messaging) {
    if (_listenersRegistados) return;
    _listenersRegistados = true;

    FirebaseMessaging.onMessage.listen(_aoReceberEmPrimeiroPlano);
    FirebaseMessaging.onMessageOpenedApp.listen(_aoAbrir);
    // ignore: deprecated_member_use
    messaging.onTokenRefresh.listen((token) {
      unawaited(_guardarToken(token));
    });
  }

  static Future<void> _registarTokenAtual() async {
    try {
      // ignore: deprecated_member_use
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.trim().isNotEmpty) {
        await _guardarToken(token);
      }
    } catch (erro) {
      if (kDebugMode) {
        debugPrint('[notificacoes] falha ao obter o token: $erro');
      }
    }
  }

  static Future<void> _guardarToken(String token) async {
    final limpo = token.trim();
    if (limpo.isEmpty) return;

    try {
      if (Supabase.instance.client.auth.currentSession == null) return;
      await Supabase.instance.client.rpc(
        'guardar_token_dispositivo',
        params: {'p_token': limpo, 'p_plataforma': plataformaAtual()},
      );
      _tokenRegistado = limpo;
    } catch (erro) {
      if (kDebugMode) {
        debugPrint('[notificacoes] não foi possível guardar o token: $erro');
      }
    }
  }

  /// Remove o dispositivo da conta atual e invalida o token no FCM.
  ///
  /// Chamar antes do `signOut` (para a RPC ainda ter sessão). Se a sessão já
  /// tiver terminado, o FCM invalida o token na mesma, para o dispositivo
  /// deixar de receber avisos da conta antiga.
  static Future<void> encerrarSessao() async {
    if (!firebaseDisponivel) return;

    final token = _tokenRegistado;
    _tokenRegistado = null;

    try {
      if (token != null &&
          Supabase.instance.client.auth.currentSession != null) {
        await Supabase.instance.client.rpc(
          'remover_token_dispositivo',
          params: {'p_token': token},
        );
      }
    } catch (_) {
      // Sem sessão válida (ou migração em falta) resta invalidar no FCM.
    }

    try {
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {
      // Sem plugin/Firebase (por exemplo no Windows) não há token para apagar.
    }
  }

  /// Notificação que abriu a app a partir do estado fechado (se existir).
  static Future<MensagemNotificacao?> mensagemInicial() async {
    if (!firebaseDisponivel) return null;
    try {
      final mensagem = await FirebaseMessaging.instance.getInitialMessage();
      if (mensagem == null) return null;
      return _converter(mensagem);
    } catch (_) {
      return null;
    }
  }

  static void _aoReceberEmPrimeiroPlano(RemoteMessage mensagem) {
    final convertida = _converter(mensagem);
    if (convertida.vazia) return;
    _emPrimeiroPlano.add(convertida);
  }

  static void _aoAbrir(RemoteMessage mensagem) {
    _abertas.add(_converter(mensagem));
  }

  static MensagemNotificacao _converter(RemoteMessage mensagem) {
    return MensagemNotificacao.dosDados(
      id: mensagem.data['notificacao_id']?.toString(),
      titulo:
          mensagem.notification?.title ?? mensagem.data['titulo']?.toString(),
      corpo:
          mensagem.notification?.body ?? mensagem.data['mensagem']?.toString(),
      dados: mensagem.data,
    );
  }
}
