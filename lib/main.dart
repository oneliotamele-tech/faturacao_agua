import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'firebase_options.dart';
import 'login_page.dart';
import 'notificacoes_service.dart';
import 'tema_app.dart';

const supabaseUrl = 'https://hrrfiduoaupeijqiwpux.supabase.co';
const supabaseAnonKey =
    'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImhycmZpZHVvYXVwZWlqcWl3cHV4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTQ3MDY5MTEsImV4cCI6MjExMDI4MjkxMX0.OttMa04pFii5poOcD5eNqCgUlY5grjGLU88YQOsMvKo';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Firebase primeiro, por causa das notificações push do projeto
  // `faturacao-agua`. Em plataformas sem configuração (Windows/Linux) o
  // arranque continua: o resto da app não depende do Firebase.
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    // Mensagens que chegam com a app fechada (Android/iOS).
    FirebaseMessaging.onBackgroundMessage(notificacoesBackgroundHandler);
  } catch (erro) {
    if (kDebugMode) {
      debugPrint('[firebase] não foi possível inicializar: $erro');
    }
  }

  // `persistSession: false` garante que a app pede sempre as credenciais ao
  // arrancar: a sessão vive apenas enquanto a app está aberta e nunca é
  // restaurada de forma silenciosa a partir do armazenamento do telemóvel.
  // Os links de recuperação/confirmação continuam a funcionar, porque a sessão
  // criada pelo deep link fica em memória durante esta execução.
  await Supabase.initialize(
    url: supabaseUrl,
    publishableKey: supabaseAnonKey,
    authOptions: const FlutterAuthClientOptions(persistSession: false),
  );

  // Barra de estado clara: o cabeçalho da app é azul e os ícones do sistema
  // têm de ficar brancos por cima dele.
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ),
  );

  runApp(const ProviderScope(child: MyApp()));
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Faturação Água',
      debugShowCheckedModeBanner: false,
      theme: temaDaApp(),
      themeMode: ThemeMode.light,
      // Limita o aumento de letra do sistema para os cartões e as listas não
      // rebentarem em ecrãs pequenos, sem impedir quem usa letra maior.
      builder: (context, child) {
        return MediaQuery.withClampedTextScaling(
          minScaleFactor: 0.9,
          maxScaleFactor: 1.3,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const LoginPage(),
    );
  }
}
