# faturacao_agua

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Aprovação de contas

Antes de aprovar pedidos com esta versão, aplique as migrações do Supabase,
incluindo `202611221905_secure_account_approval.sql`. A aprovação cria a conta
com uma senha aleatória que não é apresentada nem partilhada pela aplicação;
o utilizador recebe um email para definir a sua própria senha através da opção
“Esqueci-me da password”.

Configure o email de recuperação do Supabase Auth para corresponder ao fluxo
de recuperação da aplicação e confirme o envio de emails no projeto Supabase.
As contas aprovadas antes desta alteração não são redefinidas automaticamente;
os respetivos utilizadores devem usar “Esqueci-me da password”.

## Login com Google

O ecrã de entrada já inclui o botão “Entrar com Google”.

Para ativá-lo:

1. No Google Cloud Console, crie OAuth 2.0 Client IDs para Web, Android e iOS.
2. No Supabase, abra Authentication > Providers > Google e insira o Web Client
   ID e o Web Client Secret.
3. Em Authentication > URL Configuration, configure a URL do site e os
   redirect URLs autorizados.
4. Para Android, use o package `com.example.faturacao_agua`.
5. Para iOS, use o Bundle ID `com.example.faturacaoAgua`.
6. Para a web, adicione também `http://localhost:8080` durante os testes locais
   e o domínio HTTPS publicado em produção.

A aplicação já declara o deep link
`io.supabase.faturacaoagua://login-callback/` no Android e no iOS.
