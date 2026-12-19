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

## Ícone da app

O ícone é a gota de água (fundo azul degradê e gota branca) em vez do ícone
padrão do Flutter. Os PNG de Android (5 densidades), iOS (15 tamanhos), macOS
(7 tamanhos) e Web (favicon e PWA) são gerados a partir do mesmo desenho:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\gerar_icones.ps1
```

O PNG mestre de 1024×1024 fica em `assets/icon/app_icon.png`. O script usa
apenas `System.Drawing` (sem dependências extra) e pode ser executado novamente
sempre que o desenho mudar.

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

As novas palavras-passe e as alterações/recuperações de senha exigem pelo
menos 6 caracteres, letras maiúsculas e minúsculas, números e símbolos. As
palavras-passe já existentes continuam válidas até serem alteradas. A
configuração local está em `supabase/config.toml`; configure também o mesmo
requisito no projeto Supabase de produção para o servidor rejeitar palavras-
passe que não cumpram a regra, mesmo fora da aplicação.

No ecrã de login, o campo de password usa um nó de foco próprio e, no browser,
os campos deixam de pedir autofill para evitar que o input nativo fique preso;
tocar novamente no campo já focado força uma nova ligação de input sem ser
necessário recarregar a página.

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

## Empresas e dashboard do programador

A migração `202612061000_multitenant_companies.sql` introduz empresas, associa
os dados atuais a **Teste 1 empreendimentos**, aplica políticas de isolamento
por empresa e cria o fluxo de pedidos de criação. A migração precisa ser
aplicada ao Supabase antes de publicar esta versão.

No registo, o utilizador indica sempre a empresa:

- Se existir, o pedido de adesão fica para aprovação do administrador dessa
  empresa.
- Se não existir, pode pedir a criação. A empresa e a primeira conta de
  administrador só são criadas depois da aprovação do programador.

### Provisionamento inicial do programador

Não atribua o papel `programador` a partir do app, pelo email recebido pelo
formulário ou por uma senha incluída no código. Crie/invite primeiro a conta
`elsonfelisberto@gmail.com` em **Supabase Dashboard → Authentication → Users**,
confirme o UUID da conta criada e execute no SQL Editor, substituindo o UUID
pelo valor verificado:

```sql
update public.profiles
set role = 'programador', empresa_id = null
where id = 'UUID_VERIFICADO'
  and exists (
    select 1
    from auth.users
    where id = 'UUID_VERIFICADO'
      and lower(email) = 'elsonfelisberto@gmail.com'
  );
```

Confirme que foi atualizada exatamente uma linha. Envie um link de definição
de senha pelo Supabase; não reutilize uma senha partilhada em mensagens.

O dashboard mede contagens globais, tamanho físico da base PostgreSQL e soma
dos tamanhos de ficheiros declarados nos metadados do Storage. Não mede tráfego,
backups, logs, funções ou faturação do plano Supabase.

Para abrir os detalhes agregados dos cartões do dashboard do programador,
aplique também `202612061100_programmer_usage_details.sql` depois da migração
multiempresa. Esta migração acrescenta a RPC
`obter_detalhes_uso_programador`, usada pelos cartões para mostrar repartições
por empresa, estados e categorias de Storage e tamanho aproximado por tabela.
Também associa os documentos dos pedidos de criação às empresas aprovadas.
Os detalhes não incluem emails, nomes de clientes, valores de faturas,
leituras individuais nem documentos. A atribuição de bytes do Storage por
empresa é aproximada e cobre apenas ficheiros ligados a registos; objetos
órfãos ou pedidos de criação ainda pendentes aparecem como não atribuídos.

O tamanho da base inclui estruturas partilhadas, enquanto os detalhes de
Storage por empresa incluem apenas ficheiros ligados a registos identificáveis
da respetiva empresa. O dashboard não calcula custos monetários nem substitui
o painel de utilização/faturação do Supabase.

### Eliminação e arquivo de empresas

Depois das migrações multiempresa e de detalhes, aplique
`202612061200_company_deletion_workflow.sql`. Um administrador pode solicitar
a eliminação da própria empresa no painel; o acesso de todos os utilizadores
fica bloqueado imediatamente. O programador pode reverter o pedido até ao fim
dos 30 dias. Depois desse prazo, pode arquivar definitivamente a empresa:
as contas são desativadas e anonimizadas, os documentos de adesão são apagados
e os registos financeiros (incluindo faturas e comprovativos) são conservados
sem acesso pelos utilizadores da empresa. O arquivo não é reversível.

### Definições, aprovações e histórico

Depois de `202612061000_multitenant_companies.sql`,
`202612061100_programmer_usage_details.sql` e
`202612061200_company_deletion_workflow.sql`, aplique
`202612061300_settings_approvals_audit.sql`. A engrenagem ao lado de **Sair**
abre as definições da conta em todos os dashboards. Clientes e colaboradores
pedem alterações ao administrador; alterações iniciadas por administradores,
incluindo o nome da empresa, aguardam aprovação do programador. O programador
pode alterar o próprio perfil mediante confirmação. A alteração do email afeta
apenas o contacto e não muda o email usado para iniciar sessão.

O dashboard do programador inclui a aprovação das alterações administrativas,
a gestão de contas com bloqueio imediato e reversão durante 30 dias, e o
histórico de atividade com utilizador, ação e hora. Após 30 dias, o programador
tem de confirmar o arquivo da conta; os dados pessoais são anonimizados, as
credenciais são desativadas e os registos financeiros são preservados. O
histórico regista alterações às tabelas principais da aplicação e eventos de
login/logout, sem guardar os valores anteriores e novos dos campos.

Para pausar temporariamente uma empresa sem iniciar eliminação, aplique
`202612061400_company_pause_control.sql` depois da migração de definições. No
dashboard do programador, **Pausar acesso** bloqueia as sessões e dados da
empresa sem os apagar; **Reativar acesso** restaura o acesso. Ambas as ações
ficam no histórico da aplicação.

A migração `202612131200_pausa_contas_correcoes_lixeira.sql` acrescenta a pausa
individual de **clientes e colaboradores**. No dashboard do administrador, o
ícone de pausa aparece na lista de clientes e na lista da equipa. A pausa bloqueia
o login, remove as sessões abertas e faz as políticas RLS negarem os dados da
empresa; o registo e o histórico não são apagados. **Reativar acesso** volta a
permitir o login. Os administradores continuam a ser geridos pelo programador.

### Pacote único e limites por empresa

Depois das migrações `202612061300_settings_approvals_audit.sql` e
`202612061400_company_pause_control.sql`, aplique
`202612061500_single_package_limits.sql`. A aplicação terá apenas o pacote
único de 300 MZN, sem opções de outros pacotes. Cada empresa pode ter até 2
administradores, 3 colaboradores e 50 clientes. O armazenamento de ficheiros
operacionais (`faturas`, `comprovativos` e `contadores`) tem limite de 1 GiB
por empresa e de 50 MiB por ficheiro. Os limites são impostos no PostgreSQL e
no Storage, inclusive para pedidos de aprovação e uploads concorrentes; o
dashboard do administrador mostra o uso atual e desativa a criação de contas
quando o limite correspondente for atingido. O limite de armazenamento não
inclui a base PostgreSQL nem documentos de adesão do bucket `documentos`.

Depois das migrações anteriores, aplique também
`202612081000_fix_company_row_trigger.sql`. Esta correção é necessária para
que pedidos de adesão não falhem ao serem inseridos em tabelas sem a coluna
`role`.

Para disponibilizar sugestões de empresas no formulário público de registo,
aplique também `202612082000_suggest_companies_for_registration.sql`.

Depois das migrações anteriores, aplique
`202612101000_prevent_email_account_reuse.sql`. Esta migração impede que o
mesmo email seja associado a duas contas da mesma empresa e impede que a
criação de uma conta reutilize um utilizador existente para mudar o papel
(administrador/colaborador). A reutilização do email noutra empresa continua
bloqueada enquanto a conta de autenticação existir.

A migração `202612131200_pausa_contas_correcoes_lixeira.sql` fecha o ciclo da
lixeira: enquanto o registo está apenas **na lixeira**, a conta de `auth.users`
é preservada para permitir o restauro e o email continua bloqueado. Quando o
administrador escolhe **Eliminar definitivamente** (ou quando o prazo de 30 dias
expira), a conta de autenticação é removida e o email fica livre para criar uma
nova conta. A migração também limpa contas antigas que já tinham sido eliminadas
definitivamente mas cujo utilizador de autenticação ficou órfão.

Depois, aplique `202612102000_fix_auth_profile_trigger_conflict.sql`. Esta
migração corrige a criação de contas de equipa e aprovação de clientes: o
trigger de autenticação cria primeiro um perfil pendente, que as funções agora
convertem no perfil da empresa em vez de tentarem inserir o mesmo ID outra vez.

Para alinhar o limite dos buckets de imagens com o limite de 10 MiB inicial do
pacote, aplique também `202612103000_align_image_bucket_limit.sql`.

Por fim, aplique `202612104000_validate_operational_upload.sql`. A app usa
esta validação antes de enviar imagens para mostrar o motivo específico quando
a empresa, o tamanho do ficheiro ou a quota impedir o upload.

Depois, aplique `202612105000_raise_upload_limit_and_fix_size_detection.sql`
para elevar o limite por imagem para 50 MiB e aceitar os metadados `size` e
`contentLength` do Storage ao validar uploads.

A migração `202612131200_pausa_contas_correcoes_lixeira.sql` também corrige a
permissão de **Foto do Contador** para colaboradores. A versão anterior de
`registar_leitura_e_fatura` só aceitava o administrador ou o próprio cliente,
apesar de o Storage permitir o upload do colaborador. A função volta a aceitar
um colaborador da **mesma empresa** do cliente, mantendo o bloqueio entre
empresas.

A migração `202612131300_aprovacao_faturas_colaborador.sql` acrescenta
`faturas.aprovacao_estado` (`pendente`, `aprovada`, `rejeitada`) e a RPC
`decidir_aprovacao_fatura(uuid, boolean)`. O colaborador pode sugerir um novo
cliente em `solicitacoes_adesao`, mas a linha fica sempre `pendente` e limitada
à empresa da conta; a aprovação continua a ser exclusiva do administrador. Uma
leitura/fatura registada por um colaborador entra como `pendente` de aprovação
e só passa a ser visível para o cliente e pagável depois de o administrador
aprovar; se for rejeitada, deixa de servir como leitura anterior na próxima
leitura. As leituras registadas pelo administrador ou pelo próprio cliente
continuam aprovadas automaticamente.

Por fim, aplique `202612111000_fix_tenant_trigger_empresa_field.sql`. O trigger
`validar_empresa_da_linha` também corre em tabelas sem a coluna `empresa_id`
(`faturas`, `leituras`, `faturas_anexadas` e `comprovativos`) e lia
`old.empresa_id` numa condição sempre avaliada, pelo que qualquer escrita nessas
tabelas falhava com `record "old" has no field "empresa_id"` (código `42703`) —
por exemplo ao confirmar uma leitura em **Foto do Contador**. A migração passa a
ler `empresa_id` por `to_jsonb`, mantendo as mesmas validações e mensagens.

Depois, aplique `202612111100_tarifa_minimo_e_calculo_leitura.sql`. Esta migração
define a tarifa por empresa (`preco_por_m3` e o novo `valor_minimo`) e passa a
calcular a fatura como `max(consumo × preço por m³, valor mínimo)` ao confirmar
uma leitura. As regras atuais são 1 m³ = 65,00 MZN e mínimo de 365,00 MZN:
leitura anterior 10 m³ e atual 25 m³ dão 15 m³ × 65,00 = 975,00 MZN; 2 m³ dariam
130,00 MZN, pelo que a fatura fica nos 365,00 MZN. As faturas já emitidas não são
recalculadas. A migração acrescenta as RPC `obter_tarifa_ativa`,
`definir_tarifa_ativa` e `calcular_valor_fatura`, garante a tarifa padrão
(65,00/365,00) nas empresas que ainda não têm nenhuma e restringe a leitura e a
escrita de `tarifas` à empresa da conta.

Num projeto novo, aplique `202612121000_leitura_inicial_cliente.sql`,
`202612131000_alteracao_leitura_inicial.sql`,
`202612131100_cliente_ve_pedido_leitura_inicial.sql` e
`202612131200_pausa_contas_correcoes_lixeira.sql`. A primeira acrescenta
`clientes.leitura_inicial` (leitura do contador na fatura anterior, em m³). O
valor é opcional na criação da conta (dashboard do administrador, sugestão do
colaborador e adesão pública), mas a **primeira fatura de um cliente não pode
ser emitida sem ele**: sem esse ponto de partida o consumo começaria em zero e a
fatura sairia errada. A migração recria `registar_leitura_e_fatura` com
`p_leitura_inicial`, `aprovar_cliente_seguro` (copia o valor do pedido de adesão
para o cliente) e `submeter_solicitacao_empresa_ou_adesao` (aceita o valor no
formulário público).

A segunda migração permite corrigir o valor quando houve um erro de leitura. O
cliente e o colaborador enviam um pedido com o novo valor e um motivo, que fica
pendente até o administrador aprovar ou rejeitar no painel **Pedidos**. O
administrador também pode alterar diretamente no formulário de edição do
cliente, sem pedir autorização. A correção não recalcula faturas já emitidas.

A terceira migração acrescenta a policy
`pedido_alteracao_select_cliente_leitura_inicial`: o cliente passa a ver o
estado **Pendente** mesmo quando o pedido foi enviado por um colaborador. A
policy só expõe pedidos de leitura inicial do próprio cliente.

A quarta migração aplica a pausa individual de clientes/colaboradores, corrige
o registo de leitura pelo colaborador e liberta o email quando a conta é
eliminada definitivamente.

No projeto remoto, as quatro migrações já foram aplicadas em 13/12/2026. O
histórico de migrações foi alinhado com `supabase migration repair` e a última
migração foi aplicada com `supabase db push --remote`; por isso
`supabase db push --dry-run --remote` responde que a base remota está atualizada.
Para aplicar uma migração manualmente neste projeto, continua a ser seguro usar
`supabase db query --remote --yes -f <ficheiro>`.

## Leitura inicial do cliente

Ao criar um cliente, o campo **Leitura da fatura anterior (m³)** é opcional. Se
ficar vazio, o ecrã **Foto do Contador** pede o valor no primeiro registo e não
deixa confirmar sem ele. O valor é mostrado no cartão **Cálculo da fatura** como
leitura anterior da primeira fatura.

O painel do cliente mostra a leitura inicial e o botão **Alterar**, que envia um
pedido de correção ao administrador. No dashboard do administrador, o ícone de
edição do cliente inclui o mesmo campo e aplica a alteração de imediato. No
dashboard do colaborador, o pedido fica pendente até aprovação. O cliente vê o
estado **Pendente** mesmo quando o pedido foi enviado por um colaborador. Uma
correção nunca altera faturas já emitidas; serve para acertar o ponto de partida
das faturas seguintes.

## Tarifas e cálculo da fatura

O separador **Tarifas** do dashboard do administrador mostra a tarifa em vigor,
explica a regra e inclui um simulador. **Alterar tarifa** guarda o novo preço por
m³ e o valor mínimo da empresa pela RPC `definir_tarifa_ativa`; as faturas já
emitidas mantêm o valor anterior.

Em **Foto do Contador** (e na leitura feita pelo colaborador), o cartão
**Cálculo da fatura** mostra a leitura anterior, a leitura introduzida, o
consumo, o valor do consumo e o valor a faturar (com aviso quando o mínimo é
aplicado). A leitura atual não pode ser inferior à anterior: a app avisa antes
de enviar e o servidor valida novamente na RPC `registar_leitura_e_fatura`.

Os cálculos de pré-visualização vivem em `lib/tarifa_agua.dart` (lógica pura,
coberta por `test/tarifa_agua_test.dart`). Os valores padrão (65,00 MZN/m³ e
365,00 MZN) existem nesse ficheiro e na migração; se a empresa não tiver tarifa,
o servidor cria a tarifa padrão na primeira leitura.

## Faturas nos dashboards (pendentes, aprovadas e rejeitadas)

Um cliente pode ter faturas de duas origens, e todas as páginas as mostram da
mesma forma:

| Origem | Tabela | Aprovação | Separador |
| --- | --- | --- | --- |
| Leitura do contador (sistema) | `faturas` | Leituras do administrador/cliente entram aprovadas; as registadas por um colaborador ficam `pendente` até o administrador decidir (`aprovacao_estado`: `pendente`, `aprovada`, `rejeitada`). O `estado` só indica o pagamento (`pendente`, `aguardando_confirmacao`, `pago`, `rejeitado`). | **Pendentes** (leitura de colaborador por aprovar) → **Aprovadas** / **Rejeitadas** |
| Fatura anexada (fotografada) | `faturas_anexadas` | Fica pendente até o administrador decidir. | **Pendentes** → **Aprovadas** / **Rejeitadas** |

Por isso, uma leitura registada pelo administrador ou pelo cliente aparece de
imediato em **Aprovadas**; a registada por um colaborador aparece em
**Pendentes** na página **Gestão: <cliente>** até o administrador aprovar ou
rejeitar. Depois de aprovada, o estado de pagamento aparece como **"Aguarda
pagamento"** (o antigo "Pendente de pagamento"), **"Pago"**, **"Aguarda
confirmação do pagamento"** ou **"Pagamento rejeitado"**, conforme o
comprovativo. O painel **Pagamentos → Faturas** mostra a contagem
`Faturas (n)` quando há leituras por aprovar; o painel **Pagamentos → Anexadas**
mostra a contagem das anexadas pendentes. O painel do cliente (**As minhas
Faturas**) usa os mesmos separadores e rótulos, mas só vê faturas já aprovadas.

A lógica de agrupamento e os rótulos vivem em `lib/faturas_cliente.dart`, com
testes em `test/faturas_cliente_test.dart`. A barra de separadores partilhada
por todos os dashboards vive em `lib/separadores_faturas.dart`.

## Ecrãs dinâmicos (cliente, gestão do cliente e dashboard do administrador)

No dashboard do cliente, **As minhas Faturas** está organizado nos mesmos
separadores dos restantes dashboards: **Pendentes**, **Aprovadas** e
**Rejeitadas**, com a contagem no título (`Pendentes (2)`). As faturas geradas
pela leitura aparecem em **Aprovadas** depois de aprovadas; as anexadas (e as
leituras de colaboradores ainda por aprovar) ficam em **Pendentes** até o
administrador decidir. O cabeçalho (ações rápidas + pesquisa) rola com a
página, os separadores ficam fixos no topo, trocam-se com um gesto horizontal
e a pesquisa filtra a lista dentro de cada separador. A lista continua a
suportar *pull-to-refresh* e o bloco **As minhas Leituras** aparece no fim.
(ver `lib/home_page.dart`)

Na página **Gestão: <cliente>**, o cabeçalho (ações + legenda dos estados) faz
parte da área rolável: ao rolar para baixo desaparece e os separadores
**Pendentes / Aprovadas / Rejeitadas** ficam fixos no topo, com a lista de
faturas a ocupar todo o ecrã. Os separadores também se trocam com um gesto
horizontal e a lista continua a suportar *pull-to-refresh* (ver
`lib/gestao_cliente_colaborador_page.dart`).

No dashboard do administrador, as ações rápidas (**Novo Cliente**, **Novo
Colaborador**, **Novo Administrador**) passaram a uma única linha rolável e o
campo de pesquisa ficou compacto; o aviso de pedidos à espera de decisão passou
para o próprio separador (**Pedidos (n)**). O bloco de boas-vindas em
`lib/home_page.dart` também ficou mais baixo (cumprimento e tipo de conta /
empresa na mesma linha), para os dashboards terem mais altura útil.

## Indicador de carregamento (gota de água)

Os ecrãs de carregamento (painel do cliente, colaborador, administrador,
programador, gestão do cliente, definições e diálogos de detalhes) usam
`GotaCarregamento` (`lib/gota_carregamento.dart`) em vez do
`CircularProgressIndicator`: uma gota de água desenhada com `CustomPaint` que
enche e esvazia lentamente (ciclo de ~3,6 s, `Curves.easeInOut`), com brilho na
superfície e mensagem opcional ("A carregar faturas..."). Os indicadores
minúsculos dentro de botões (18–20 px) mantêm-se circulares por falta de
espaço. Testes em `test/gota_carregamento_test.dart`.

## Relatórios (dashboard do administrador)

O separador **Relatórios** resume o período escolhido. Os cálculos vivem em
`lib/relatorio_resumo.dart` (lógica pura, coberta por
`test/relatorio_resumo_test.dart`).

| Indicador | Definição |
| --- | --- |
| Total faturado | Soma de todas as faturas com data de emissão no período |
| Total pago | Faturas com estado `pago`, contadas pela data de emissão |
| Valor em atraso | Faturas por pagar com data de vencimento no período já ultrapassada |
| Saldo em aberto | Faturas emitidas no período ainda não pagas (`pendente`, `aguardando_confirmacao`, `rejeitado`) |
| Taxa de cobrança | Total pago ÷ total faturado |
| Valor médio por fatura | Total faturado ÷ número de faturas emitidas |
| Recebido por comprovativos | Valor das faturas com comprovativo aprovado no período (pela data de envio) |
| Faturas anexadas | Documentos enviados fora do sistema (quantidade e valor) |
| Clientes registados / ativos | Total de clientes e quantos estão ativos |
| Clientes com fatura | Clientes distintos com fatura emitida no período |
| Clientes que partilharam comprovativo | Clientes distintos com comprovativo enviado no período |
| Clientes em dívida | Clientes com pelo menos uma fatura vencida por pagar |
| Clientes sem fatura | Clientes registados sem fatura no período |
| Comprovativos | Total recebido, aprovados, pendentes (por validar) e rejeitados |
| Consumo faturado | Soma do consumo das faturas emitidas, em m³ |

Além dos cartões, o separador mostra a variação face ao período anterior (com a
mesma duração), a tabela **Situação das faturas emitidas** (quantidade, valor e
percentagem por estado), a lista dos **clientes com valores vencidos** (valor,
número de faturas e dias de atraso) e os botões **Exportar resumo PDF**,
**Exportar histórico PDF** e **Exportar histórico Excel (CSV)**.

Cada cartão é clicável e abre um diálogo com o detalhe que compõe o valor:

- cartões de valores (**Total faturado**, **Total pago**, **Valor em atraso**,
  **Saldo em aberto**, **Taxa de cobrança**, **Valor médio por fatura** e
  **Consumo faturado**) listam as faturas com cliente, número, emissão,
  vencimento, estado, valor, consumo e dias de atraso;
- **Recebido por comprovativos** e **Por validar** listam os comprovativos com
  cliente, fatura, data de envio, estado e valor;
- **Faturas anexadas** lista os documentos externos com cliente, número, data e
  valor;
- os cartões de **Clientes** listam os clientes com situação, fatura no período,
  comprovativo, total faturado e valor em dívida.

As listas de detalhe vêm de `ResumoRelatorio` (`faturasEmitidasLista`,
`faturasVencidasLista`, `comprovativosLista`, `faturasAnexadasLista` e
`clientesLista`) e são limitadas por `limiteDetalhes` (predefinição 500 por
lista), sem alterar os totais dos cartões.

Como a base de dados não guarda a data de pagamento confirmada, os ganhos usam
a data de emissão da fatura e os comprovativos aprovados usam `data_upload`.

### Atividade da equipa

A secção **Atividade da equipa** (dentro de Relatórios) mostra o trabalho de cada
colaborador e administrador no período. A lógica vive em
`lib/relatorio_colaboradores.dart` (pura, sem Flutter nem Supabase) e está
coberta por `test/relatorio_colaboradores_test.dart`.

| Indicador | Definição |
| --- | --- |
| Dias trabalhados | Dias distintos com pelo menos uma ação registada |
| Leituras | Leituras registadas pelo autor no período |
| Faturas / valor faturado | Faturas criadas a partir dessas leituras (`faturas.leitura_id`) |
| Consumo registado | Soma do consumo das leituras, em m³ |
| Anexos / valor anexado | Faturas externas registadas pelo autor |
| Aprovações / rejeições | Comprovativos validados pelo autor (`validado_por` + `data_validacao`) |
| Valor validado | Soma das faturas com comprovativo aprovado pelo autor |
| Pedidos submetidos / decididos | Pedidos de alteração e eliminação criados ou decididos pelo autor |
| Clientes atendidos | Clientes distintos com ações do autor |
| Ações | Total de ações, sem duplicar a leitura que gera a fatura |

A tabela principal está ordenada por número de ações e abre um diálogo com os
dias em que o colaborador trabalhou, os clientes atendidos e as últimas ações.
Os PDFs de resumo e de histórico passam a incluir a atividade da equipa e os
clientes atendidos por colaborador (top 5).

Os cartões da secção também são clicáveis, à semelhança dos cartões do resumo:

- **Colaboradores com atividade** lista cada membro da equipa com perfil, ações,
  dias, clientes, valor faturado, valor validado e última atividade;
- **Dias trabalhados** lista os dias do período com o total de ações e os nomes
  de quem trabalhou em cada dia;
- **Ações registadas** reparte as ações por colaborador (leituras, faturas,
  anexos, validações e pedidos);
- **Clientes atendidos** lista os clientes com ações, quem os atendeu e a última
  ação;
- **Faturado pela equipa** lista as faturas emitidas com autor, número, cliente,
  data de emissão, consumo e valor;
- **Validado em comprovativos** lista as validações com autor, fatura, cliente,
  data, estado e valor.

Estes detalhes vêm de `RelatorioColaboradores` (`diasDetalhe`,
`clientesDetalhe`, `faturasDetalhe` e `validacoesDetalhe`), também limitados por
`limiteDetalhes` (predefinição 500 por lista) sem alterar os totais.

Esta secção depende da migração
`supabase/migrations/202612031000_atividade_colaboradores.sql`, que acrescenta
`registado_por` (com `default auth.uid()`) a `public.leituras` e a
`public.faturas_anexadas`. Sem ela a aplicação continua a funcionar, mas a
tabela mostra apenas os comprovativos e os pedidos e apresenta um aviso de que
as leituras e os anexos ainda não têm autor registado. Os registos antigos
(criados antes da migração) não têm autor e são ignorados no relatório.

## Notificações (sino na app, push e lembretes)

O painel tem um **sino** no cabeçalho (todas as contas) com o número de
notificações por ler. A lista abre em `lib/notificacoes_page.dart` e as
preferências (ligar/desligar categorias e silenciar lembretes de pagamento
durante 7 dias) em **Definições → Notificações**
(`lib/preferencias_notificacao_page.dart`).

- **Base de dados**: `supabase/migrations/202612181000_notificacoes_push.sql`
  cria `dispositivos_tokens`, `notificacoes` e `preferencias_notificacao`
  (RLS: cada conta só vê/edita as suas), as RPCs `guardar_token_dispositivo`,
  `remover_token_dispositivo` e `criar_notificacao`, e triggers que geram
  notificações quando há faturas emitidas/aprovadas/rejeitadas/pagas,
  comprovativos submetidos, faturas anexadas, pedidos de alteração, adesões e
  eliminações.
- **App**: `lib/main.dart` inicializa o Firebase antes do Supabase;
  `lib/notificacoes_service.dart` pede permissão, obtém o token FCM, guarda-o
  no Supabase e ouve mensagens em primeiro plano/abertura; `HomePage` chama o
  serviço depois do login, mostra um SnackBar quando chega um aviso com a app
  aberta e limpa o token no logout. Sem permissão de push, o sino continua a
  funcionar.
- **Envio e lembretes**: `worker_notificacoes/` (Cloudflare Worker com cron a
  cada 5 minutos) gera os lembretes de pagamento, envia as notificações
  pendentes por FCM HTTP v1 e remove tokens inválidos. Guia completo de
  configuração e deploy em `docs/NOTIFICACOES_PUSH.md` e
  `worker_notificacoes/README.md`.

Sem a migração aplicada a app continua a funcionar: o sino mostra 0 e os
ecrãs de notificações apresentam o aviso para aplicar a migração.
