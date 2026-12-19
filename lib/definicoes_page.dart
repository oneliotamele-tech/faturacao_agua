import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'alterar_password_page.dart';
import 'editar_registo_dialog.dart';
import 'gota_carregamento.dart';
import 'login_page.dart';
import 'pedidos_e_lixeira.dart';
import 'preferencias_notificacao_page.dart';
import 'tema_app.dart';

class DefinicoesPage extends StatefulWidget {
  const DefinicoesPage({super.key, required this.role});

  final String role;

  @override
  State<DefinicoesPage> createState() => _DefinicoesPageState();
}

class _DefinicoesPageState extends State<DefinicoesPage> {
  bool _isLoading = true;
  bool _isSaving = false;
  String? _error;
  Map<String, dynamic>? _profile;
  Map<String, dynamic>? _client;
  List<Map<String, dynamic>> _requests = [];
  Map<String, dynamic>? _packageUsage;
  String? _packageUsageError;

  SupabaseClient get _supabase => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) throw StateError('Sessão expirada. Entre novamente.');

      final profile = await _supabase
          .from('profiles')
          .select('id, nome, email, telefone, role, empresa_id, empresas(nome)')
          .eq('id', user.id)
          .maybeSingle();
      if (profile == null) throw StateError('Perfil não encontrado.');

      Map<String, dynamic>? client;
      if (widget.role == 'client') {
        client = await _supabase
            .from('clientes')
            .select('id, nome, email, endereco')
            .eq('profile_id', user.id)
            .maybeSingle();
      }

      final requests = await _supabase
          .from('pedidos_alteracao')
          .select(
            'id, entidade, referencia, estado, created_at, decidido_em, '
            'motivo_decisao',
          )
          .eq('solicitado_por', user.id)
          .order('created_at', ascending: false)
          .limit(30);
      Map<String, dynamic>? packageUsage;
      String? packageUsageError;
      if (widget.role == 'admin') {
        try {
          final response = await _supabase.rpc('obter_uso_pacote_empresa');
          packageUsage = Map<String, dynamic>.from(response as Map);
        } on PostgrestException catch (error) {
          final message = error.message.toLowerCase();
          packageUsageError =
              error.code == 'PGRST202' ||
                  message.contains('could not find the function') ||
                  message.contains('schema cache')
              ? 'Aplique a migração 202612061500_single_package_limits.sql '
                    'para consultar a utilização atual.'
              : error.message;
        } catch (error) {
          packageUsageError = error.toString();
        }
      }
      if (!mounted) return;
      setState(() {
        _profile = Map<String, dynamic>.from(profile);
        _client = client;
        _requests = List<Map<String, dynamic>>.from(requests);
        _packageUsage = packageUsage;
        _packageUsageError = packageUsageError;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _editProfile() async {
    final profile = _profile;
    final user = _supabase.auth.currentUser;
    if (profile == null || user == null) return;

    final client = _client;
    final values = await showDialog<AlteracaoDados>(
      context: context,
      builder: (_) => EditarRegistoDialog(
        titulo: 'Dados da conta',
        nome: (client?['nome'] ?? profile['nome'] ?? '').toString(),
        email: (client?['email'] ?? profile['email'] ?? '').toString(),
        telefone: (profile['telefone'] ?? '').toString(),
        endereco: (client?['endereco'] ?? '').toString(),
        mostrarEndereco: widget.role == 'client',
        requerAprovacao: widget.role != 'programador',
        aprovadorDescricao: widget.role == 'admin'
            ? 'programador'
            : 'administrador',
      ),
    );
    if (values == null || !mounted) return;

    setState(() => _isSaving = true);
    try {
      if (widget.role == 'programador') {
        final confirm = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Confirmar alteração'),
            content: const Text(
              'As alterações ao perfil do programador serão aplicadas '
              'imediatamente e registadas no histórico.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Confirmar'),
              ),
            ],
          ),
        );
        if (confirm != true) return;
        await _supabase.rpc(
          'atualizar_perfil_programador',
          params: {
            'p_nome': values.nome,
            'p_email_contacto': values.email,
            'p_telefone': values.telefone,
          },
        );
      } else {
        final entity = widget.role == 'client' ? 'clientes' : 'profiles';
        final recordId = widget.role == 'client'
            ? (client == null ? null : client['id']?.toString())
            : user.id;
        if (recordId == null || recordId.isEmpty) {
          throw StateError(
            'A conta não tem um registo de cliente associado. Contacte o administrador.',
          );
        }
        await pedirAlteracaoRegisto(
          entidade: entity,
          registoId: recordId,
          dadosNovos: values.paraMapa(incluirEndereco: widget.role == 'client'),
          motivo: values.motivo,
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.role == 'programador'
                ? 'Perfil atualizado.'
                : 'Pedido enviado para aprovação. O email de login não será alterado.',
          ),
          backgroundColor: CoresApp.sucesso,
        ),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível guardar os dados: $error'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _requestCompanyNameChange() async {
    final profile = _profile;
    final company = profile?['empresas'];
    final companyId = profile?['empresa_id']?.toString();
    final currentName = company is Map ? company['nome']?.toString() ?? '' : '';
    final controller = TextEditingController(text: currentName);
    final reasonController = TextEditingController();
    final values = await showDialog<(String, String)>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Solicitar alteração do nome da empresa'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'O pedido será enviado ao programador. O nome só será '
                'alterado após aprovação.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                decoration: const InputDecoration(
                  labelText: 'Novo nome da empresa',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonController,
                maxLength: 500,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Motivo (opcional)',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              final name = controller.text.trim();
              if (name.isEmpty || name == currentName) return;
              Navigator.pop(dialogContext, (
                name,
                reasonController.text.trim(),
              ));
            },
            child: const Text('Enviar pedido'),
          ),
        ],
      ),
    );
    controller.dispose();
    reasonController.dispose();
    if (values == null || companyId == null || !mounted) return;

    setState(() => _isSaving = true);
    try {
      await _supabase.rpc(
        'pedir_alteracao_registo',
        params: {
          'p_entidade': 'empresas',
          'p_registo_id': companyId,
          'p_dados_novos': {'nome': values.$1},
          'p_motivo': values.$2.isEmpty ? null : values.$2,
        },
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pedido enviado ao programador para aprovação.'),
          backgroundColor: CoresApp.sucesso,
        ),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível enviar o pedido: $error'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _requestCompanyDeletion() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Solicitar eliminação da empresa?'),
        content: const Text(
          'O acesso de todos os utilizadores será bloqueado imediatamente. '
          'O programador poderá reverter o pedido durante 30 dias. Depois '
          'desse prazo, só o programador poderá arquivar a empresa; os '
          'registos financeiros serão preservados.',
        ),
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
            child: const Text('Solicitar eliminação'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _isSaving = true);
    try {
      await _supabase.rpc('solicitar_eliminacao_empresa');
      String? auditError;
      try {
        await _supabase.rpc(
          'registar_evento_sessao',
          params: {'p_acao': 'logout'},
        );
      } catch (error) {
        auditError = error.toString();
      }
      await _supabase.auth.signOut(scope: SignOutScope.local);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginPage()),
        (_) => false,
      );
      if (auditError != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Pedido concluído; falhou o registo do logout: $auditError',
            ),
            backgroundColor: CoresApp.aviso,
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível solicitar a eliminação: $error'),
          backgroundColor: CoresApp.perigo,
        ),
      );
      setState(() => _isSaving = false);
    }
  }

  Future<void> _changePassword() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const AlterarPasswordPage()));
  }

  Future<void> _openNotificationPreferences() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const PreferenciasNotificacaoPage()),
    );
  }

  String _status(String? value) => switch (value) {
    'pendente' => 'A aguardar aprovação',
    'aprovado' || 'aplicado' => 'Aprovado',
    'rejeitado' => 'Rejeitado',
    _ => value ?? '—',
  };

  String _formatBytes(dynamic value) {
    final bytes = (value as num?)?.toDouble() ?? 0;
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  Widget _buildAccountTab(Map<String, dynamic> profile, String? companyName) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        CartaoApp(
          margem: EdgeInsets.zero,
          padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
          child: Column(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: AvatarLetra(
                  nome: (profile['nome'] ?? 'Conta').toString(),
                  tamanho: 48,
                ),
                title: Text(
                  (profile['nome'] ?? 'Conta').toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: CoresApp.marinho,
                  ),
                ),
                subtitle: Text(
                  '${(profile['email'] ?? '').toString()}\n'
                  '${rotuloPerfil(widget.role)}'
                  '${companyName == null ? '' : ' · $companyName'}',
                ),
                isThreeLine: true,
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Alterar os meus dados'),
                subtitle: Text(
                  widget.role == 'programador'
                      ? 'A alteração é confirmada e registada.'
                      : widget.role == 'admin'
                      ? 'O pedido requer aprovação do programador.'
                      : 'O pedido requer aprovação do administrador.',
                ),
                trailing: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.chevron_right),
                onTap: _isSaving ? null : _editProfile,
              ),
              if (widget.role == 'admin') ...[
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.business_outlined),
                  title: const Text('Solicitar alteração do nome da empresa'),
                  subtitle: Text(
                    companyName == null
                        ? 'Empresa não encontrada.'
                        : 'Atual: $companyName · sujeito a aprovação do programador.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _isSaving ? null : _requestCompanyNameChange,
                ),
              ],
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.notifications_none_rounded),
                title: const Text('Notificações'),
                subtitle: const Text(
                  'Escolha o que quer receber no sino e no telemóvel.',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _openNotificationPreferences,
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.password),
                title: const Text('Alterar password'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _changePassword,
              ),
            ],
          ),
        ),
        if (widget.role == 'admin') ...[
          const SizedBox(height: 12),
          CartaoApp(
            margem: EdgeInsets.zero,
            cor: const Color(0xFFFFF4F3),
            borda: CoresApp.perigo.withValues(alpha: 0.25),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: ListTile(
              leading: const Icon(Icons.delete_outline, color: CoresApp.perigo),
              title: const Text('Solicitar eliminação da empresa'),
              subtitle: const Text(
                'Bloqueia imediatamente os acessos e inicia o prazo de 30 dias.',
              ),
              onTap: _isSaving ? null : _requestCompanyDeletion,
            ),
          ),
        ],
        const SizedBox(height: 20),
        CabecalhoSeccao(
          titulo: 'Histórico dos meus pedidos',
          descricao: 'Acompanhe o estado das alterações que solicitou.',
          icone: Icons.history_edu_outlined,
        ),
        const SizedBox(height: 8),
        if (_requests.isEmpty)
          const CartaoApp(
            child: BannerInformacao(
              mensagem: 'Ainda não há pedidos de alteração.',
            ),
          ),
        for (final request in _requests)
          CartaoApp(
            margem: const EdgeInsets.symmetric(vertical: 5),
            padding: EdgeInsets.zero,
            child: ListTile(
              leading: Icon(
                request['estado'] == 'pendente'
                    ? Icons.hourglass_top
                    : Icons.history,
              ),
              title: Text(
                '${request['entidade'] == 'empresas' ? 'Nome da empresa' : 'Dados da conta'}'
                '${request['referencia'] == null ? '' : ' · ${request['referencia']}'}',
              ),
              subtitle: Text(
                'Iniciado: ${formatarDataHora(request['created_at'])}'
                '${request['decidido_em'] == null ? '' : '\nConcluído: ${formatarDataHora(request['decidido_em'])}'}'
                '${request['motivo_decisao'] == null ? '' : '\nMotivo: ${request['motivo_decisao']}'}',
              ),
              isThreeLine:
                  request['decidido_em'] != null ||
                  request['motivo_decisao'] != null,
              trailing: SeloEstado(
                texto: _status(request['estado']?.toString()),
                cor: switch ((request['estado'] ?? '')
                    .toString()
                    .toLowerCase()) {
                  'pendente' => CoresApp.aviso,
                  'aprovado' || 'aprovada' => CoresApp.sucesso,
                  'rejeitado' || 'rejeitada' => CoresApp.perigo,
                  _ => CoresApp.tintaSuave,
                },
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildLimitsTab() {
    final usage = _packageUsage;
    final storageRatio = usage == null
        ? null
        : ((usage['storage_bytes'] as num?)?.toDouble() ?? 0) /
              ((usage['max_storage_bytes'] as num?)?.toDouble() ?? 1);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        CartaoApp(
          margem: EdgeInsets.zero,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      gradient: CoresApp.gradienteProfundo,
                      borderRadius: BorderRadius.circular(13),
                      boxShadow: SombrasApp.cartao,
                    ),
                    child: const Icon(
                      Icons.water_drop_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pacote único · 300 MZN',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'O pacote disponível para cada empresa.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(height: 24),
              _limiteItem(
                Icons.admin_panel_settings_outlined,
                'Administradores',
                usage == null
                    ? 'Máximo: 2'
                    : '${usage['administradores']}/'
                          '${usage['max_administradores']} utilizados',
              ),
              _limiteItem(
                Icons.engineering_outlined,
                'Colaboradores',
                usage == null
                    ? 'Máximo: 3'
                    : '${usage['colaboradores']}/'
                          '${usage['max_colaboradores']} utilizados',
              ),
              _limiteItem(
                Icons.people_outline,
                'Clientes',
                usage == null
                    ? 'Máximo: 50'
                    : '${usage['clientes']}/${usage['max_clientes']} utilizados',
              ),
              _limiteItem(
                Icons.storage_outlined,
                'Ficheiros operacionais',
                usage == null
                    ? 'Máximo: 1 GB por empresa'
                    : '${_formatBytes(usage['storage_bytes'])} de '
                          '${_formatBytes(usage['max_storage_bytes'])} utilizados',
              ),
              if (storageRatio != null) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: storageRatio.clamp(0, 1).toDouble(),
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(8),
                ),
              ],
              const SizedBox(height: 12),
              const Text(
                'Cada ficheiro pode ter no máximo 50 MB. O espaço inclui '
                'faturas, comprovativos e imagens de contadores; não inclui '
                'a base de dados nem documentos de adesão. O email de login '
                'não é alterado por estes limites.',
              ),
              if (_packageUsageError != null) ...[
                const SizedBox(height: 12),
                Text(
                  _packageUsageError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _limiteItem(IconData icon, String title, String subtitle) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      dense: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(
          child: GotaCarregamento(mensagem: 'A carregar definições...'),
        ),
      );
    }
    if (_error != null) {
      return Scaffold(
        appBar: barraAzul(context, titulo: 'Definições'),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Não foi possível carregar as definições.\n$_error'),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _load,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Tentar novamente'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final profile = _profile!;
    final company = profile['empresas'];
    final companyName = company is Map ? company['nome']?.toString() : null;

    final isAdmin = widget.role == 'admin';
    return DefaultTabController(
      length: isAdmin ? 2 : 1,
      child: Scaffold(
        appBar: barraAzul(
          context,
          titulo: 'Definições',
          subtitulo: isAdmin ? 'Conta e limites do pacote' : 'A sua conta',
        ),
        body: Column(
          children: [
            if (isAdmin)
              Container(
                margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: CoresApp.cartao,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: CoresApp.bordaSuave),
                  boxShadow: SombrasApp.cartao,
                ),
                child: const TabBar(
                  indicatorSize: TabBarIndicatorSize.tab,
                  tabs: [
                    Tab(
                      text: 'Conta',
                      icon: Icon(Icons.person_outline_rounded),
                    ),
                    Tab(text: 'Limites', icon: Icon(Icons.tune_rounded)),
                  ],
                ),
              ),
            Expanded(
              child: TabBarView(
                children: [
                  _buildAccountTab(profile, companyName),
                  if (isAdmin) _buildLimitsTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
