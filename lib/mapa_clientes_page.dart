import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MapaClientesPage extends StatefulWidget {
  const MapaClientesPage({super.key});

  @override
  State<MapaClientesPage> createState() => _MapaClientesPageState();
}

class _MapaClientesPageState extends State<MapaClientesPage> {
  bool _isLoading = true;
  List<Marker> _markers = [];
  
  // Centro inicial do mapa (Maputo, Moçambique)
  final LatLng _centroMaputo = const LatLng(-25.9692, 32.5732);

  @override
  void initState() {
    super.initState();
    _carregarClientes();
  }

  Future<void> _carregarClientes() async {
    try {
      final supabase = Supabase.instance.client;
      
      // Vai buscar todos os clientes que já têm coordenadas registadas
      final data = await supabase
          .from('clientes')
          .select('id, codigo_cliente, endereco, latitude, longitude, profiles(nome)')
          .not('latitude', 'is', null)
          .not('longitude', 'is', null);

      List<Marker> markersCarregados = [];

      for (var cliente in data) {
        final lat = cliente['latitude'];
        final lng = cliente['longitude'];
        final nome = cliente['profiles'] != null ? cliente['profiles']['nome'] : 'Cliente';
        
        markersCarregados.add(
          Marker(
            point: LatLng(lat, lng),
            width: 40,
            height: 40,
            child: GestureDetector(
              onTap: () {
                // Mostra uma janelinha quando clica no pino
                showDialog(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text(nome),
                    content: Text('Código: ${cliente['codigo_cliente']}\nEndereço: ${cliente['endereco'] ?? 'Não registado'}'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Fechar'),
                      )
                    ],
                  ),
                );
              },
              child: const Icon(
                Icons.location_on,
                color: Colors.red,
                size: 40,
              ),
            ),
          ),
        );
      }

      if (mounted) {
        setState(() {
          _markers = markersCarregados;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao carregar mapa: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mapa de Clientes')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : FlutterMap(
              options: MapOptions(
                initialCenter: _centroMaputo,
                initialZoom: 12.0,
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.exemplo.faturacao_agua',
                ),
                MarkerLayer(markers: _markers),
              ],
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: _carregarClientes,
        child: const Icon(Icons.refresh),
        tooltip: 'Atualizar Mapa',
      ),
    );
  }
}