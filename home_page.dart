import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'login_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  // Variáveis para guardar os dados do utilizador
  String _nome = 'A carregar...';
  String _role = '';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _carregarPerfil();
  }

  // Vai à base de dados buscar os dados do utilizador
  Future<void> _carregarPerfil() async {
    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user != null) {
        // Procura na tabela 'profiles' a linha onde o id é igual ao do user logado
        final data = await Supabase.instance.client
            .from('profiles')
            .select('nome, role')
            .eq('id', user.id)
            .single();

        if (mounted) {
          setState(() {
            _nome = data['nome'] ?? 'Sem nome';
            _role = data['role'] ?? 'client';
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _nome = 'Erro ao carregar perfil';
          _isLoading = false;
        });
        print('Erro: $e');
      }
    }
  }

  void _logout() async {
    await Supabase.instance.client.auth.signOut();
    if (mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const LoginPage()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Faturação de Água'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: _logout,
            tooltip: 'Sair',
          )
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Olá, $_nome!',
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              'Tipo de conta: $_role',
              style: TextStyle(fontSize: 16, color: Colors.grey[700]),
            ),
            const Divider(height: 40),

            // AQUI VAMOS SEPARAR O QUE O ADMIN VÊ E O QUE O CLIENTE VÊ
            if (_role == 'admin') ...[
              const Text(
                'Painel do Administrador',
                style: TextStyle(fontSize: 20, color: Colors.blue),
              ),
              const SizedBox(height: 16),
              const Text('Aqui vão aparecer os comprovativos e relatórios.'),
            ] else ...[
              const Text(
                'Painel do Cliente',
                style: TextStyle(fontSize: 20, color: Colors.blue),
              ),
              const SizedBox(height: 24),
              
              // Botão grande para o cliente tirar a foto
              ElevatedButton.icon(
                onPressed: () {
                  // TODO: Abrir a câmara do telemóvel
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('A câmara vai abrir aqui em breve!')),
                  );
                },
                icon: const Icon(Icons.camera_alt, size: 28),
                label: const Text(
                  'Tirar Foto do Contador',
                  style: TextStyle(fontSize: 18),
                ),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  backgroundColor: Colors.blue,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}