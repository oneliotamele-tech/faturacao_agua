import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_recovery.dart';
import 'gota_carregamento.dart';
import 'pedidos_e_lixeira.dart';
import 'tema_app.dart';

class ProgramadorPage extends StatefulWidget {
  const ProgramadorPage({super.key});

  @override
  State<ProgramadorPage> createState() => _ProgramadorPageState();
}

class _ProgramadorPageState extends State<ProgramadorPage> {
  bool _isLoading = true;
  String? _error;
  Map<String, dynamic> _stats = {};
  List<Map<String, dynamic>> _companies = [];
  List<Map<String, dynamic>> _requests = [];
  List<Map<String, dynamic>> _pendingDeletions = [];
  List<Map<String, dynamic>> _adminChanges = [];
  List<Map<String, dynamic>> _accounts = [];
  List<Map<String, dynamic>> _pendingAccountDeletions = [];
  Set<String> _archivedAccountIds = {};
  List<Map<String, dynamic>> _activity = [];
  bool _loadingMoreActivity = false;
  bool _hasMoreActivity = true;
  final Set<String> _workingIds = {};

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  Future<void> _loadDashboard() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      final supabase = Supabase.instance.client;
      final stats = await supabase.rpc('obter_estatisticas_programador');
      final companies = await supabase
          .from('empresas')
          .select('id, nome, criada_em, estado')
          .order('criada_em', ascending: false);
      final requests = await supabase
          .from('solicitacoes_empresa')
          .select(
            'id, nome_empresa, nome, email, telefone, endereco, documento_url, created_at',
          )
          .eq('estado', 'pendente')
          .order('created_at', ascending: true);
      final pendingDeletions = await supabase
          .from('solicitacoes_eliminacao_empresa')
          .select(
            'id, empresa_id, empresa_nome, solicitado_em, elimina_em, estado',
          )
          .eq('estado', 'pendente')
          .order('elimina_em', ascending: true);
      final adminChanges = await supabase
          .from('pedidos_alteracao')
          .select('*')
          .eq('estado', 'pendente')
          .eq('solicitante_role', 'admin')
          .order('created_at', ascending: true);
      final accounts = await supabase
          .from('profiles')
          .select(
            'id, nome, email, role, empresa_id, empresas(nome), created_at',
          )
          .order('nome');
      final pendingAccountDeletions = await supabase
          .from('solicitacoes_eliminacao_conta')
          .select('*')
          .eq('estado', 'pendente')
          .order('elimina_em', ascending: true);
      final archivedAccounts = await supabase
          .from('solicitacoes_eliminacao_conta')
          .select('profile_id')
          .eq('estado', 'arquivada');
      final activity = await supabase
          .from('historico_atividade')
          .select(
            'id, tabela, acao, registo_id, referencia, utilizador_id, '
            'utilizador_nome, utilizador_email, utilizador_perfil, '
            'campos_alterados, ocorrido_em',
          )
          .order('id', ascending: false)
          .limit(500);

      if (!mounted) return;
      setState(() {
        _stats = Map<String, dynamic>.from(stats as Map);
        _companies = List<Map<String, dynamic>>.from(companies);
        _requests = List<Map<String, dynamic>>.from(requests);
        _pendingDeletions = List<Map<String, dynamic>>.from(pendingDeletions);
        _adminChanges = List<Map<String, dynamic>>.from(adminChanges);
        _accounts = List<Map<String, dynamic>>.from(accounts);
        _pendingAccountDeletions = List<Map<String, dynamic>>.from(
          pendingAccountDeletions,
        );
        _archivedAccountIds = archivedAccounts
            .map((row) => row['profile_id']?.toString())
            .whereType<String>()
            .toSet();
        _activity = List<Map<String, dynamic>>.from(activity);
        _hasMoreActivity = activity.length == 500;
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

  Future<void> _decideRequest(
    Map<String, dynamic> request, {
    required bool approve,
  }) async {
    final id = request['id'].toString();
    setState(() => _workingIds.add(id));

    try {
      if (approve) {
        final email = (await Supabase.instance.client.rpc(
          'aprovar_solicitacao_empresa',
          params: {'p_id': id},
        )).toString();

        try {
          await enviarEmailDefinicaoSenha(email);
        } catch (error) {
          throw StateError(
            'A empresa e a conta foram criadas, mas não foi possível enviar '
            'o email de definição de senha para $email: '
            '${mensagemErroRecuperacao(error)}. O utilizador pode usar '
            '"Esqueci-me da password".',
          );
        }
      } else {
        await Supabase.instance.client.rpc(
          'rejeitar_solicitacao_empresa',
          params: {'p_id': id},
        );
      }

      await _loadDashboard();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            approve
                ? 'Empresa aprovada; o primeiro administrador receberá um email.'
                : 'Pedido de criação da empresa rejeitado.',
          ),
          backgroundColor: CoresApp.sucesso,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível processar o pedido: $error'),
          backgroundColor: CoresApp.perigo,
        ),
      );
      await _loadDashboard();
    } finally {
      if (mounted) setState(() => _workingIds.remove(id));
    }
  }

  Future<void> _reverterEliminacaoEmpresa(Map<String, dynamic> request) async {
    final id = request['id'].toString();
    setState(() => _workingIds.add(id));
    try {
      await Supabase.instance.client.rpc(
        'reverter_eliminacao_empresa',
        params: {'p_id': id},
      );
      await _loadDashboard();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('A empresa foi reativada e o acesso foi restaurado.'),
          backgroundColor: CoresApp.sucesso,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível reverter a eliminação: $error'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    } finally {
      if (mounted) setState(() => _workingIds.remove(id));
    }
  }

  Future<void> _alterarEstadoEmpresa(Map<String, dynamic> company) async {
    final companyId = company['id'].toString();
    final paused = company['estado'] == 'pausada';
    final name = company['nome']?.toString() ?? 'Empresa';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(paused ? 'Reativar empresa?' : 'Pausar empresa?'),
        content: Text(
          paused
              ? 'O acesso de "$name" e dos seus utilizadores será restaurado.'
              : 'Os utilizadores de "$name" perderão acesso à app até '
                    'que o programador a reative. Os dados e a empresa não '
                    'serão eliminados.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(paused ? 'Reativar' : 'Pausar acesso'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _workingIds.add(companyId));
    try {
      await Supabase.instance.client.rpc(
        'alterar_estado_acesso_empresa',
        params: {'p_empresa_id': companyId, 'p_pausada': !paused},
      );
      await _loadDashboard();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            paused
                ? 'A empresa "$name" foi reativada.'
                : 'O acesso à empresa "$name" foi pausado.',
          ),
          backgroundColor: CoresApp.sucesso,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível alterar o acesso da empresa: $error'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    } finally {
      if (mounted) setState(() => _workingIds.remove(companyId));
    }
  }

  Future<void> _finalizarEliminacaoEmpresa(Map<String, dynamic> request) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Arquivar empresa definitivamente?'),
        content: Text(
          'A empresa "${request['empresa_nome']}" está bloqueada há pelo '
          'menos 30 dias. Esta ação desativa e anonimiza as contas e os dados pessoais, '
          'conserva os registos financeiros e não pode ser revertida.',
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
            child: const Text('Confirmar arquivo'),
          ),
        ],
      ),
    );
    if (confirmar != true) return;

    final id = request['id'].toString();
    setState(() => _workingIds.add(id));
    try {
      final result = await Supabase.instance.client.rpc(
        'obter_documentos_empresa_para_eliminar',
        params: {'p_id': id},
      );
      final paths = List<String>.from(result as List);
      final storage = Supabase.instance.client.storage.from('documentos');
      for (var start = 0; start < paths.length; start += 100) {
        final end = (start + 100 < paths.length) ? start + 100 : paths.length;
        await storage.remove(paths.sublist(start, end));
      }

      await Supabase.instance.client.rpc(
        'finalizar_eliminacao_empresa',
        params: {'p_id': id},
      );
      await _loadDashboard();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Empresa arquivada. As contas e os dados pessoais foram '
            'desativados e anonimizados; os registos financeiros foram '
            'conservados.',
          ),
          backgroundColor: CoresApp.sucesso,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível arquivar a empresa: $error'),
          backgroundColor: CoresApp.perigo,
        ),
      );
      await _loadDashboard();
    } finally {
      if (mounted) setState(() => _workingIds.remove(id));
    }
  }

  Future<void> _decideAdminChange(
    Map<String, dynamic> request, {
    required bool approve,
  }) async {
    final id = request['id'].toString();
    setState(() => _workingIds.add(id));
    try {
      await Supabase.instance.client.rpc(
        'decidir_pedido_alteracao',
        params: {'p_pedido_id': id, 'p_aprovado': approve, 'p_motivo': null},
      );
      await _loadDashboard();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            approve
                ? 'Alteração administrativa aprovada e aplicada.'
                : 'Pedido de alteração rejeitado.',
          ),
          backgroundColor: approve ? CoresApp.sucesso : CoresApp.aviso,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível decidir o pedido: $error'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    } finally {
      if (mounted) setState(() => _workingIds.remove(id));
    }
  }

  Future<void> _solicitarEliminacaoConta(Map<String, dynamic> profile) async {
    final id = profile['id'].toString();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Bloquear conta para eliminação?'),
        content: Text(
          'A conta de "${profile['nome']}" será bloqueada imediatamente. '
          'Poderá ser reativada durante 30 dias. Depois desse prazo, poderá '
          'ser arquivada definitivamente, anonimizando os dados pessoais e '
          'preservando os registos financeiros.',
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
            child: const Text('Bloquear conta'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _workingIds.add(id));
    try {
      await Supabase.instance.client.rpc(
        'solicitar_eliminacao_conta',
        params: {'p_profile_id': id},
      );
      await _loadDashboard();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível bloquear a conta: $error'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    } finally {
      if (mounted) setState(() => _workingIds.remove(id));
    }
  }

  Future<void> _reverterEliminacaoConta(Map<String, dynamic> request) async {
    final id = request['id'].toString();
    setState(() => _workingIds.add(id));
    try {
      await Supabase.instance.client.rpc(
        'reverter_eliminacao_conta',
        params: {'p_id': id},
      );
      await _loadDashboard();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('A conta foi reativada e o acesso foi restaurado.'),
          backgroundColor: CoresApp.sucesso,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível reverter a eliminação: $error'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    } finally {
      if (mounted) setState(() => _workingIds.remove(id));
    }
  }

  Future<void> _finalizarEliminacaoConta(Map<String, dynamic> request) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Arquivar conta definitivamente?'),
        content: Text(
          'Os dados pessoais de "${request['nome_conta']}" serão '
          'anonimizados e as credenciais desativadas. Os registos financeiros '
          'serão preservados. Esta ação não pode ser revertida.',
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
            child: const Text('Arquivar conta'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final id = request['id'].toString();
    setState(() => _workingIds.add(id));
    try {
      await Supabase.instance.client.rpc(
        'finalizar_eliminacao_conta',
        params: {'p_id': id},
      );
      await _loadDashboard();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível arquivar a conta: $error'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    } finally {
      if (mounted) setState(() => _workingIds.remove(id));
    }
  }

  Future<void> _loadMoreActivity() async {
    if (_loadingMoreActivity || !_hasMoreActivity) return;
    setState(() => _loadingMoreActivity = true);
    try {
      final lastId = int.tryParse(_activity.last['id'].toString());
      if (lastId == null) {
        throw StateError(
          'Não foi possível continuar a paginação do histórico.',
        );
      }
      final rows = await Supabase.instance.client
          .from('historico_atividade')
          .select(
            'id, tabela, acao, registo_id, referencia, utilizador_id, '
            'utilizador_nome, utilizador_email, utilizador_perfil, '
            'campos_alterados, ocorrido_em',
          )
          .lt('id', lastId)
          .order('id', ascending: false)
          .limit(500);
      if (!mounted) return;
      final page = List<Map<String, dynamic>>.from(rows);
      setState(() {
        _activity.addAll(page);
        _hasMoreActivity = page.length == 500;
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível carregar mais histórico: $error'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    } finally {
      if (mounted) setState(() => _loadingMoreActivity = false);
    }
  }

  Widget _buildAdminChanges() {
    if (_adminChanges.isEmpty) {
      return const EstadoVazio(
        icone: Icons.fact_check_outlined,
        titulo: 'Sem aprovações pendentes',
        mensagem: 'Não há alterações administrativas à espera de aprovação.',
      );
    }
    return RefreshIndicator(
      onRefresh: _loadDashboard,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 24),
        children: [
          CabecalhoSeccao(
            titulo: 'Aprovações de administradores',
            descricao:
                'Alterações de administradores que aguardam decisão do '
                'programador.',
            icone: Icons.fact_check_outlined,
          ),
          const SizedBox(height: 8),
          for (final request in _adminChanges)
            CartaoApp(
              margem: const EdgeInsets.symmetric(vertical: 5),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${request['entidade'] == 'empresas' ? 'Nome da empresa' : 'Perfil de administrador'}'
                      ' · ${request['referencia'] ?? 'Registo'}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      'Solicitado por ${request['solicitante_nome'] ?? 'Administrador'} '
                      '(${request['solicitante_email'] ?? '—'}) · '
                      '${formatarDataHora(request['created_at'])}',
                    ),
                    for (final change in compararAlteracoes(
                      request['dados_antigos'] is Map
                          ? Map<String, dynamic>.from(
                              request['dados_antigos'] as Map,
                            )
                          : null,
                      request['dados_novos'] is Map
                          ? Map<String, dynamic>.from(
                              request['dados_novos'] as Map,
                            )
                          : null,
                    ))
                      Text('${change.key}: ${change.value}'),
                    if ((request['motivo_solicitacao'] ?? '')
                        .toString()
                        .isNotEmpty)
                      Text('Motivo: ${request['motivo_solicitacao']}'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: _workingIds.contains(request['id'])
                              ? null
                              : () =>
                                    _decideAdminChange(request, approve: false),
                          child: const Text('Rejeitar'),
                        ),
                        FilledButton(
                          onPressed: _workingIds.contains(request['id'])
                              ? null
                              : () =>
                                    _decideAdminChange(request, approve: true),
                          child: const Text('Aprovar'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAccountDeletions() {
    final currentUserId = Supabase.instance.client.auth.currentUser?.id;
    return RefreshIndicator(
      onRefresh: _loadDashboard,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          CabecalhoSeccao(
            titulo: 'Contas bloqueadas (${_pendingAccountDeletions.length})',
            descricao:
                'Contas sem acesso enquanto decorre o prazo de eliminação. '
                'Podem ser revertidas até ao fim do prazo.',
            icone: Icons.person_off_outlined,
          ),
          const SizedBox(height: 8),
          if (_pendingAccountDeletions.isEmpty)
            const CartaoApp(
              child: BannerInformacao(
                icone: Icons.check_circle_outline,
                cor: CoresApp.sucesso,
                mensagem: 'Não há contas bloqueadas para eliminação.',
              ),
            ),
          for (final request in _pendingAccountDeletions)
            Builder(
              builder: (context) {
                final dueAt = DateTime.parse(
                  request['elimina_em'].toString(),
                ).toLocal();
                final expired = !DateTime.now().isBefore(dueAt);
                final id = request['id'].toString();
                return CartaoApp(
                  margem: const EdgeInsets.symmetric(vertical: 5),
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    leading: const Icon(Icons.person_off_outlined),
                    title: Text(request['nome_conta']?.toString() ?? 'Conta'),
                    subtitle: Text(
                      '${rotuloPerfil(request['role_conta'])} · '
                      'Bloqueada em ${formatarDataHora(request['solicitado_em'])} · '
                      '${expired ? 'Prazo terminado' : 'Reversível até'} '
                      '${formatarDataHora(dueAt)}',
                    ),
                    isThreeLine: true,
                    trailing: _workingIds.contains(id)
                        ? const CircularProgressIndicator()
                        : expired
                        ? IconButton(
                            tooltip: 'Arquivar definitivamente',
                            icon: const Icon(
                              Icons.delete_forever,
                              color: CoresApp.perigo,
                            ),
                            onPressed: () => _finalizarEliminacaoConta(request),
                          )
                        : IconButton(
                            tooltip: 'Reverter bloqueio',
                            icon: const Icon(
                              Icons.restore,
                              color: CoresApp.sucesso,
                            ),
                            onPressed: () => _reverterEliminacaoConta(request),
                          ),
                  ),
                );
              },
            ),
          const SizedBox(height: 20),
          CabecalhoSeccao(
            titulo: 'Contas da aplicação (${_accounts.length})',
            icone: Icons.manage_accounts_outlined,
          ),
          const SizedBox(height: 8),
          for (final profile in _accounts)
            Builder(
              builder: (context) {
                final id = profile['id'].toString();
                final pending = _pendingAccountDeletions.any(
                  (entry) => entry['profile_id']?.toString() == id,
                );
                final archived = _archivedAccountIds.contains(id);
                final company = profile['empresas'];
                final companyName = company is Map
                    ? company['nome']?.toString()
                    : null;
                return CartaoApp(
                  margem: const EdgeInsets.symmetric(vertical: 5),
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: Text(profile['nome']?.toString() ?? 'Conta'),
                    subtitle: Text(
                      '${rotuloPerfil(profile['role'])} · '
                      '${profile['email'] ?? 'Sem email'}'
                      '${companyName == null ? '' : '\nEmpresa: $companyName'}'
                      '${pending ? '\nEliminação pendente' : ''}'
                      '${archived ? '\nConta arquivada' : ''}',
                    ),
                    isThreeLine: companyName != null || pending || archived,
                    trailing:
                        pending ||
                            archived ||
                            id == currentUserId ||
                            profile['role'] == 'pendente' ||
                            profile['role'] == 'arquivada'
                        ? null
                        : IconButton(
                            tooltip: 'Bloquear conta para eliminação',
                            icon: const Icon(
                              Icons.delete_outline,
                              color: CoresApp.perigo,
                            ),
                            onPressed: _workingIds.contains(id)
                                ? null
                                : () => _solicitarEliminacaoConta(profile),
                          ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildActivityHistory() {
    return RefreshIndicator(
      onRefresh: _loadDashboard,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          CabecalhoSeccao(
            titulo: 'Histórico da aplicação',
            descricao: 'Últimos ${_activity.length} eventos registados.',
            icone: Icons.history,
          ),
          const SizedBox(height: 8),
          if (_activity.isEmpty)
            const CartaoApp(
              child: BannerInformacao(
                mensagem: 'Ainda não há eventos registados.',
              ),
            ),
          for (final event in _activity)
            CartaoApp(
              margem: const EdgeInsets.symmetric(vertical: 5),
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.history),
                title: Text(
                  '${event['acao']?.toString().toUpperCase() ?? 'AÇÃO'} · '
                  '${event['tabela'] ?? 'registo'}'
                  '${event['referencia'] == null ? '' : ' · ${event['referencia']}'}',
                ),
                subtitle: Text(
                  '${event['utilizador_nome'] ?? 'Sistema'} '
                  '(${rotuloPerfil(event['utilizador_perfil'])}) · '
                  '${event['utilizador_email'] ?? '—'} · '
                  '${formatarDataHora(event['ocorrido_em'])}'
                  '${event['campos_alterados'] is List && (event['campos_alterados'] as List).isNotEmpty ? '\nCampos: ${(event['campos_alterados'] as List).join(', ')}' : ''}',
                ),
                isThreeLine:
                    event['campos_alterados'] is List &&
                    (event['campos_alterados'] as List).isNotEmpty,
              ),
            ),
          if (_hasMoreActivity)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: OutlinedButton.icon(
                  onPressed: _loadingMoreActivity ? null : _loadMoreActivity,
                  icon: _loadingMoreActivity
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.expand_more),
                  label: const Text('Carregar eventos anteriores'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  int _intStat(String key) => (_stats[key] as num?)?.toInt() ?? 0;

  String _formatBytes(String key) {
    final bytes = (_stats[key] as num?)?.toDouble() ?? 0;
    return _formatByteCount(bytes);
  }

  String _formatByteCount(num rawBytes) {
    final bytes = rawBytes.toDouble();
    final gb = bytes / (1024 * 1024 * 1024);
    return '${gb.toStringAsFixed(3)} GB';
  }

  Future<void> _showDetails(
    String title,
    String category, {
    String? companyId,
  }) async {
    final detailsFuture = Supabase.instance.client.rpc(
      'obter_detalhes_uso_programador',
      params: {'p_categoria': category, 'p_empresa_id': companyId},
    );

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Detalhes: $title'),
        content: SizedBox(
          width: 640,
          height: 460,
          child: FutureBuilder<dynamic>(
            future: detailsFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(
                  child: GotaCarregamento(
                    tamanho: 48,
                    mensagem: 'A carregar detalhes...',
                  ),
                );
              }
              if (snapshot.hasError) {
                return Center(
                  child: Text(
                    'Não foi possível carregar os detalhes: '
                    '${snapshot.error}',
                  ),
                );
              }

              final response = Map<String, dynamic>.from(snapshot.data as Map);
              final items = List<Map<String, dynamic>>.from(
                response['items'] as List? ?? const [],
              );

              return Column(
                children: [
                  Text(response['nota']?.toString() ?? ''),
                  const SizedBox(height: 12),
                  Expanded(
                    child: items.isEmpty
                        ? const Center(
                            child: Text(
                              'Não há dados detalhados para mostrar.',
                            ),
                          )
                        : ListView.separated(
                            itemCount: items.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final item = items[index];
                              final bytes = item['bytes'] as num? ?? 0;
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  category == 'storage_bytes'
                                      ? Icons.cloud_outlined
                                      : category == 'base_dados_bytes'
                                      ? Icons.table_chart_outlined
                                      : Icons.analytics_outlined,
                                ),
                                title: Text(
                                  item['title']?.toString() ?? 'Detalhe',
                                ),
                                subtitle: Text(
                                  item['subtitle']?.toString() ?? '',
                                ),
                                trailing: bytes > 0
                                    ? Text(_formatByteCount(bytes))
                                    : null,
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  Future<void> _verDocumento(String path) async {
    try {
      final url = await Supabase.instance.client.storage
          .from('documentos')
          .createSignedUrl(path, 300);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          child: InteractiveViewer(
            child: Image.network(
              url,
              loadingBuilder: (context, child, progress) {
                if (progress == null) return child;
                return const SizedBox(
                  height: 240,
                  child: Center(child: GotaCarregamento(tamanho: 48)),
                );
              },
              errorBuilder: (context, error, stackTrace) => const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Não foi possível abrir o documento.'),
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível carregar o documento: $error'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  Widget _metric(
    String label,
    String value,
    IconData icon,
    String detailCategory,
  ) {
    return CartaoApp(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      aoTocar: () => _showDetails(label, detailCategory),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: CoresApp.neblina,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, size: 22, color: CoresApp.azul),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontSize: 17),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: CoresApp.tintaSuave,
          ),
        ],
      ),
    );
  }

  Widget _buildMetricGrid(int columns) {
    return GridView.count(
      crossAxisCount: columns,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: columns == 1 ? 3.8 : 2.5,
      crossAxisSpacing: 8,
      mainAxisSpacing: 8,
      children: [
        _metric(
          'Empresas',
          '${_intStat('empresas')}',
          Icons.business,
          'empresas',
        ),
        _metric(
          'Administradores',
          '${_intStat('administradores')}',
          Icons.admin_panel_settings,
          'administradores',
        ),
        _metric(
          'Colaboradores',
          '${_intStat('colaboradores')}',
          Icons.badge,
          'colaboradores',
        ),
        _metric(
          'Clientes',
          '${_intStat('clientes')}',
          Icons.people,
          'clientes',
        ),
        _metric(
          'Contas pendentes',
          '${_intStat('utilizadores_pendentes')}',
          Icons.hourglass_top,
          'utilizadores_pendentes',
        ),
        _metric(
          'Faturas',
          '${_intStat('faturas')}',
          Icons.receipt_long,
          'faturas',
        ),
        _metric('Leituras', '${_intStat('leituras')}', Icons.speed, 'leituras'),
        _metric(
          'Comprovativos',
          '${_intStat('comprovativos')}',
          Icons.attach_file,
          'comprovativos',
        ),
        _metric(
          'Faturas anexadas',
          '${_intStat('faturas_anexadas')}',
          Icons.file_present,
          'faturas_anexadas',
        ),
        _metric(
          'Tamanho da base de dados',
          _formatBytes('base_dados_bytes'),
          Icons.storage,
          'base_dados_bytes',
        ),
        _metric(
          'Ficheiros no Storage',
          '${_formatBytes('storage_bytes')} '
              '(${_intStat('storage_objetos')} objetos)',
          Icons.cloud_queue,
          'storage_bytes',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: GotaCarregamento(mensagem: 'A carregar o dashboard...'),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Não foi possível carregar o dashboard.\n$_error'),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _loadDashboard,
                icon: const Icon(Icons.refresh),
                label: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
      );
    }

    return DefaultTabController(
      length: 5,
      child: Column(
        children: [
          TabBar(
            isScrollable: true,
            tabs: [
              const Tab(text: 'Dashboard'),
              Tab(
                text:
                    'Eliminações pendentes '
                    '(${_pendingDeletions.length})',
                icon: const Icon(Icons.delete_outline),
              ),
              Tab(
                text: 'Aprovações (${_adminChanges.length})',
                icon: const Icon(Icons.fact_check_outlined),
              ),
              Tab(
                text: 'Contas (${_pendingAccountDeletions.length})',
                icon: const Icon(Icons.manage_accounts_outlined),
              ),
              const Tab(text: 'Histórico', icon: Icon(Icons.history)),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                RefreshIndicator(
                  onRefresh: _loadDashboard,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      CabecalhoSeccao(
                        titulo: 'Dashboard do programador',
                        descricao:
                            'Seleciona qualquer cartão para ver a repartição '
                            'agregada. Os detalhes não incluem dados pessoais '
                            'nem registos individuais.',
                        icone: Icons.space_dashboard_outlined,
                      ),
                      const SizedBox(height: 16),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final columns = constraints.maxWidth > 900
                              ? 3
                              : constraints.maxWidth > 580
                              ? 2
                              : 1;
                          return _buildMetricGrid(columns);
                        },
                      ),
                      const Padding(
                        padding: EdgeInsets.fromLTRB(4, 4, 4, 16),
                        child: Text(
                          'A base de dados mostra o tamanho físico do '
                          'PostgreSQL. O Storage é a soma dos tamanhos '
                          'registados nos metadados dos ficheiros; não inclui '
                          'tráfego, logs, backups nem métricas de faturação '
                          'do Supabase.',
                        ),
                      ),
                      CabecalhoSeccao(
                        titulo: 'Pedidos de nova empresa (${_requests.length})',
                        icone: Icons.domain_add_outlined,
                      ),
                      const SizedBox(height: 8),
                      if (_requests.isEmpty)
                        const CartaoApp(
                          child: BannerInformacao(
                            icone: Icons.check_circle_outline,
                            cor: CoresApp.sucesso,
                            mensagem: 'Não há pedidos pendentes.',
                          ),
                        ),
                      for (final request in _requests)
                        CartaoApp(
                          margem: const EdgeInsets.symmetric(vertical: 5),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  AvatarLetra(
                                    nome:
                                        request['nome_empresa']?.toString() ??
                                        'Empresa',
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          request['nome_empresa']?.toString() ??
                                              'Empresa',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.titleMedium,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${request['nome']} · '
                                          '${request['email']}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const SeloEstado(
                                    texto: 'pendente',
                                    cor: CoresApp.aviso,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'Endereço: ${request['endereco']}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              Text(
                                'Pedido: '
                                '${formatarDataHora(request['created_at'])}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  TextButton.icon(
                                    onPressed: () => _verDocumento(
                                      request['documento_url'].toString(),
                                    ),
                                    icon: const Icon(
                                      Icons.description_outlined,
                                    ),
                                    label: const Text('Ver documento'),
                                  ),
                                  OutlinedButton(
                                    onPressed:
                                        _workingIds.contains(request['id'])
                                        ? null
                                        : () => _decideRequest(
                                            request,
                                            approve: false,
                                          ),
                                    child: const Text('Rejeitar'),
                                  ),
                                  FilledButton(
                                    onPressed:
                                        _workingIds.contains(request['id'])
                                        ? null
                                        : () => _decideRequest(
                                            request,
                                            approve: true,
                                          ),
                                    child: _workingIds.contains(request['id'])
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Text('Aprovar empresa'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 16),
                      CabecalhoSeccao(
                        titulo: 'Empresas registadas (${_companies.length})',
                        icone: Icons.business_outlined,
                      ),
                      const SizedBox(height: 8),
                      for (final company in _companies)
                        CartaoApp(
                          margem: const EdgeInsets.symmetric(vertical: 5),
                          aoTocar: () => _showDetails(
                            company['nome']?.toString() ?? 'Empresa',
                            'empresas',
                            companyId: company['id'].toString(),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  AvatarLetra(
                                    nome:
                                        company['nome']?.toString() ??
                                        'Empresa',
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          company['nome']?.toString() ??
                                              'Empresa',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.titleMedium,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Criada: '
                                          '${formatarDataHora(company['criada_em'])}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  SeloEstado(
                                    texto:
                                        company['estado']?.toString() ??
                                        'ativa',
                                    cor: company['estado'] == 'pausada'
                                        ? CoresApp.aviso
                                        : CoresApp.sucesso,
                                  ),
                                ],
                              ),
                              if (company['estado'] == 'ativa' ||
                                  company['estado'] == 'pausada')
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: OutlinedButton.icon(
                                      onPressed:
                                          _workingIds.contains(
                                            company['id'].toString(),
                                          )
                                          ? null
                                          : () =>
                                                _alterarEstadoEmpresa(company),
                                      icon: Icon(
                                        company['estado'] == 'pausada'
                                            ? Icons.play_arrow
                                            : Icons.pause,
                                      ),
                                      label: Text(
                                        company['estado'] == 'pausada'
                                            ? 'Reativar acesso'
                                            : 'Pausar acesso',
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 12),
                      BannerInformacao(
                        icone: Icons.hourglass_top,
                        mensagem:
                            'Pedidos de empresa pendentes: '
                            '${_intStat('pedidos_empresa_pendentes')} · '
                            'pedidos de adesão pendentes: '
                            '${_intStat('pedidos_adesao_pendentes')}',
                      ),
                    ],
                  ),
                ),
                RefreshIndicator(
                  onRefresh: _loadDashboard,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      CabecalhoSeccao(
                        titulo: 'Eliminações pendentes',
                        descricao:
                            'As empresas nesta lista ficam sem acesso durante '
                            'o prazo. Pode reverter o pedido até aos 30 dias; '
                            'depois disso, a única ação disponível é arquivar, '
                            'conservando os registos financeiros.',
                        icone: Icons.delete_outline,
                      ),
                      const SizedBox(height: 16),
                      if (_pendingDeletions.isEmpty)
                        const CartaoApp(
                          child: BannerInformacao(
                            icone: Icons.check_circle_outline,
                            cor: CoresApp.sucesso,
                            mensagem:
                                'Não há empresas bloqueadas para eliminação.',
                          ),
                        ),
                      for (final request in _pendingDeletions)
                        Builder(
                          builder: (context) {
                            final dueAt = DateTime.parse(
                              request['elimina_em'].toString(),
                            ).toLocal();
                            final expired = !DateTime.now().isBefore(dueAt);
                            final id = request['id'].toString();
                            final nome =
                                request['empresa_nome']?.toString() ??
                                'Empresa';
                            return CartaoApp(
                              margem: const EdgeInsets.symmetric(vertical: 5),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      AvatarLetra(nome: nome),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              nome,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(
                                                context,
                                              ).textTheme.titleMedium,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              'Bloqueada desde '
                                              '${formatarDataHora(request['solicitado_em'])}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(
                                                context,
                                              ).textTheme.bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      SeloEstado(
                                        texto: expired
                                            ? 'prazo terminado'
                                            : 'reversível',
                                        cor: expired
                                            ? CoresApp.perigo
                                            : CoresApp.aviso,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    expired
                                        ? 'O prazo de reversão terminou. '
                                              'Pode arquivar definitivamente.'
                                        : 'Pode ser revertida até '
                                              '${formatarDataHora(dueAt)}.',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                  const SizedBox(height: 10),
                                  if (_workingIds.contains(id))
                                    const LinearProgressIndicator()
                                  else if (expired)
                                    FilledButton.icon(
                                      onPressed: () =>
                                          _finalizarEliminacaoEmpresa(request),
                                      icon: const Icon(Icons.archive_outlined),
                                      label: const Text(
                                        'Arquivar definitivamente',
                                      ),
                                    )
                                  else
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          _reverterEliminacaoEmpresa(request),
                                      icon: const Icon(Icons.restore),
                                      label: const Text('Reverter bloqueio'),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
                _buildAdminChanges(),
                _buildAccountDeletions(),
                _buildActivityHistory(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
