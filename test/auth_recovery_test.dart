import 'package:flutter_test/flutter_test.dart';
import 'package:faturacao_agua/auth_recovery.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('lerDadosRecuperacao', () {
    test('aceita um código de 6 dígitos', () {
      final dados = lerDadosRecuperacao('123456');

      expect(dados, isNotNull);
      expect(dados!.token, '123456');
      expect(dados.tokenHash, isNull);
      expect(dados.temSessao, isFalse);
      expect(dados.tipo, OtpType.recovery);
    });

    test('ignora espaços, traços e texto à volta do código', () {
      expect(lerDadosRecuperacao(' 123 456 ')!.token, '123456');
      expect(lerDadosRecuperacao('123-456')!.token, '123456');
      expect(
        lerDadosRecuperacao('O seu código de verificação é 654321.')!.token,
        '654321',
      );
    });

    test('extrai o token do link de verificação do Supabase', () {
      final dados = lerDadosRecuperacao(
        'https://projeto.supabase.co/auth/v1/verify?token=abc123def'
        '&type=recovery&redirect_to=io.supabase.faturacaoagua%3A%2F%2F'
        'login-callback%2F',
      );

      expect(dados, isNotNull);
      expect(dados!.token, 'abc123def');
      expect(dados.tipo, OtpType.recovery);
    });

    test('extrai o token_hash do link', () {
      final dados = lerDadosRecuperacao(
        'https://app.exemplo.mz/#token_hash=pkce_123&type=recovery',
      );

      expect(dados, isNotNull);
      expect(dados!.tokenHash, 'pkce_123');
      expect(dados.token, isNull);
    });

    test('reconhece uma sessão completa (access_token + refresh_token)', () {
      final dados = lerDadosRecuperacao(
        'io.supabase.faturacaoagua://login-callback/#access_token=aaa'
        '&expires_in=3600&refresh_token=bbb&token_type=bearer&type=recovery',
      );

      expect(dados, isNotNull);
      expect(dados!.temSessao, isTrue);
      expect(dados.accessToken, 'aaa');
      expect(dados.refreshToken, 'bbb');
    });

    test('devolve null para texto vazio', () {
      expect(lerDadosRecuperacao(''), isNull);
      expect(lerDadosRecuperacao('   '), isNull);
    });
  });

  group('mensagemErroRecuperacao', () {
    test('explica que o código expirou', () {
      final mensagem = mensagemErroRecuperacao(
        const AuthException(
          'Token has expired or is invalid',
          code: 'otp_expired',
        ),
      );

      expect(mensagem, contains('expirou'));
      expect(mensagem, contains('novo email'));
    });

    test('explica o limite de reenvio de emails', () {
      final mensagem = mensagemErroRecuperacao(
        const AuthException(
          'For security purposes, you can only request this after 42 seconds.',
          statusCode: '429',
          code: 'over_email_send_rate_limit',
        ),
      );

      expect(mensagem, contains('minuto'));
    });

    test('mantém a mensagem de um FormatException', () {
      final mensagem = mensagemErroRecuperacao(
        const FormatException('Introduza o código de 6 dígitos.'),
      );

      expect(mensagem, 'Introduza o código de 6 dígitos.');
    });

    test('explica que a conta está pausada quando o login é bloqueado', () {
      final mensagem = mensagemErroRecuperacao(
        const AuthException('User is banned', code: 'user_banned'),
      );

      expect(mensagem, contains('pausada'));
      expect(mensagem, contains('administrador'));
    });
  });
}
