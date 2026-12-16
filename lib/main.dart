

import 'dart:io';
import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite/sqflite.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TiControleApp());
}

class TiControleApp extends StatelessWidget {
  const TiControleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'TI Controle',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF174A7E),
          ),
          useMaterial3: true,
        ),
        home: const HomePage(),
      );
}

class TripRecord {
  final int id;
  final String technician;
  final String store;
  final String status;

  const TripRecord({
    required this.id,
    required this.technician,
    required this.store,
    required this.status,
  });

  static TripRecord fromMap(Map<String, Object?> m) => TripRecord(
        id: m['id'] as int,
        technician: m['technician'] as String,
        store: m['store'] as String,
        status: m['status'] as String,
      );
}

class EventRecord {
  final int? id;
  final int tripId;
  final String technician;
  final String event;
  final String store;
  final DateTime timestamp;
  final double latitude;
  final double longitude;
  final double accuracy;

  const EventRecord({
    this.id,
    required this.tripId,
    required this.technician,
    required this.event,
    required this.store,
    required this.timestamp,
    required this.latitude,
    required this.longitude,
    required this.accuracy,
  });

  Map<String, Object?> toMap() => {
        'trip_id': tripId,
        'technician': technician,
        'event': event,
        'store': store,
        'timestamp_utc': timestamp.toUtc().toIso8601String(),
        'latitude': latitude,
        'longitude': longitude,
        'accuracy_m': accuracy,
      };

  static EventRecord fromMap(Map<String, Object?> m) => EventRecord(
        id: m['id'] as int?,
        tripId: m['trip_id'] as int,
        technician: m['technician'] as String,
        event: m['event'] as String,
        store: m['store'] as String,
        timestamp:
            DateTime.parse(m['timestamp_utc'] as String).toLocal(),
        latitude: (m['latitude'] as num).toDouble(),
        longitude: (m['longitude'] as num).toDouble(),
        accuracy: (m['accuracy_m'] as num).toDouble(),
      );
}

class LocalDatabase {
  LocalDatabase._();

  static final instance = LocalDatabase._();
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;

    final dbPath = p.join(
      await getDatabasesPath(),
      'ti_controle.db',
    );

    _db = await openDatabase(
      dbPath,
      version: 2,
      onCreate: (db, version) async {
        await createTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('DROP TABLE IF EXISTS events');
          await db.execute('DROP TABLE IF EXISTS trips');
          await createTables(db);
        }
      },
    );

    return _db!;
  }

  Future<void> createTables(Database db) async {
    await db.execute('''
      CREATE TABLE trips (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        technician TEXT NOT NULL,
        store TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL,
        started_at_utc TEXT NOT NULL,
        completed_at_utc TEXT,
        report_path TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE events (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        trip_id INTEGER NOT NULL,
        technician TEXT NOT NULL,
        event TEXT NOT NULL,
        store TEXT NOT NULL,
        timestamp_utc TEXT NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        accuracy_m REAL NOT NULL,
        FOREIGN KEY (trip_id) REFERENCES trips(id)
      )
    ''');
  }

  Future<TripRecord> createTrip(String technician) async {
    final db = await database;
    final id = await db.insert('trips', {
      'technician': technician,
      'store': '',
      'status': 'active',
      'started_at_utc': DateTime.now().toUtc().toIso8601String(),
    });

    return TripRecord(
      id: id,
      technician: technician,
      store: '',
      status: 'active',
    );
  }

  Future<TripRecord?> getTripByStatus(String status) async {
    final rows = await (await database).query(
      'trips',
      where: 'status = ?',
      whereArgs: [status],
      orderBy: 'id DESC',
      limit: 1,
    );

    if (rows.isEmpty) return null;
    return TripRecord.fromMap(rows.first);
  }

  Future<void> updateTripStatus(
    int id,
    String status, {
    String? reportPath,
  }) async {
    final values = <String, Object?>{'status': status};

    if (status == 'finalized') {
      values['completed_at_utc'] =
          DateTime.now().toUtc().toIso8601String();
    }

    if (reportPath != null) {
      values['report_path'] = reportPath;
    }

    await (await database).update(
      'trips',
      values,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> updateTripStore(int id, String store) async {
    await (await database).update(
      'trips',
      {'store': store},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> insert(EventRecord record) async {
    await (await database).insert('events', record.toMap());
  }

  Future<List<EventRecord>> all() async {
    final rows = await (await database).query(
      'events',
      orderBy: 'timestamp_utc DESC',
    );

    return rows.map(EventRecord.fromMap).toList();
  }

  Future<List<EventRecord>> byTrip(int tripId) async {
    final rows = await (await database).query(
      'events',
      where: 'trip_id = ?',
      whereArgs: [tripId],
      orderBy: 'timestamp_utc ASC',
    );

    return rows.map(EventRecord.fromMap).toList();
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final technician = TextEditingController();
  final store = TextEditingController();

  bool busy = false;

  String status = 'Aguardando saída da matriz';

  List<EventRecord> records = [];
  List<EventRecord> activeEvents = [];

  TripRecord? activeTrip;
  TripRecord? pendingTrip;

  final eventItems = const [
    ('Saída matriz', Icons.business),
    ('Chegada à loja', Icons.store),
    ('Início atendimento', Icons.play_circle_outline),
    ('Final atendimento', Icons.check_circle_outline),
    ('Saída da loja', Icons.logout),
    ('Chegada matriz', Icons.location_on),
  ];

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    technician.dispose();
    store.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    final db = LocalDatabase.instance;

    final data = await db.all();
    final active = await db.getTripByStatus('active');
    final pending = await db.getTripByStatus('pending_confirmation');

    List<EventRecord> currentEvents = [];

    if (active != null) {
      currentEvents = await db.byTrip(active.id);
    }

    if (!mounted) return;

    setState(() {
      records = data;
      activeTrip = active;
      pendingTrip = pending;
      activeEvents = currentEvents;

      if (pendingTrip != null) {
        status = 'Chegada matriz registrada. Viagem aguardando finalização.';
      } else if (activeTrip != null) {
        status = 'Viagem em andamento';
      } else {
        status = 'Aguardando saída da matriz';
      }
    });
  }

  String expected() {
    if (activeEvents.isEmpty) return 'Saída matriz';

    switch (activeEvents.last.event) {
      case 'Saída matriz':
        return 'Chegada à loja';
      case 'Chegada à loja':
        return 'Início atendimento';
      case 'Início atendimento':
        return 'Final atendimento';
      case 'Final atendimento':
        return 'Início atendimento ou Saída da loja';
      case 'Saída da loja':
        return 'Chegada matriz';
      default:
        return 'Saída matriz';
    }
  }

  bool allowed(String event) {
    if (activeTrip == null) {
      return event == 'Saída matriz' && pendingTrip == null;
    }

    final next = expected();

    if (next == 'Início atendimento ou Saída da loja') {
      return event == 'Início atendimento' ||
          event == 'Saída da loja';
    }

    return event == next;
  }

  Future<Position> getPosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw Exception('Ative a localização/GPS do celular.');
    }

    var permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw Exception('Permissão de localização não concedida.');
    }

    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 20),
      ),
    );
  }

  Future<void> register(String event) async {
    if (busy) return;

    if (pendingTrip != null) {
      message('Finalize a viagem anterior antes de iniciar outra.');
      return;
    }

    if (technician.text.trim().isEmpty) {
      message('Informe o nome ou identificação do técnico.');
      return;
    }

    if (!allowed(event)) {
      message('Sequência incorreta. Próximo registro: ${expected()}.');
      return;
    }

    if (event == 'Chegada à loja' && store.text.trim().isEmpty) {
      message('Informe a loja antes de registrar a chegada.');
      return;
    }

    setState(() => busy = true);

    bool askToFinalize = false;

    try {
      final position = await getPosition();
      final db = LocalDatabase.instance;

      if (event == 'Saída matriz' && activeTrip == null) {
        activeTrip = await db.createTrip(technician.text.trim());
      }

      final trip = activeTrip;

      if (trip == null) {
        throw Exception('Não foi possível identificar a viagem.');
      }

      if (event == 'Chegada à loja') {
        await db.updateTripStore(trip.id, store.text.trim());
      }

      final currentStore = event == 'Chegada à loja'
          ? store.text.trim()
          : trip.store;

      await db.insert(
        EventRecord(
          tripId: trip.id,
          technician: trip.technician,
          event: event,
          store: currentStore,
          timestamp: DateTime.now(),
          latitude: position.latitude,
          longitude: position.longitude,
          accuracy: position.accuracy,
        ),
      );

      if (event == 'Chegada matriz') {
        await db.updateTripStatus(
          trip.id,
          'pending_confirmation',
        );
        askToFinalize = true;
      }

      await refresh();

      if (mounted) {
        message('$event registrado com sucesso.');
      }
    } catch (e) {
      message(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }

    if (askToFinalize && mounted && pendingTrip != null) {
      await askFinalize();
    }
  }

  Future<void> askFinalize() async {
    final trip = pendingTrip;
    if (trip == null || !mounted) return;

    final confirm = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Finalizar viagem?'),
        content: const Text(
          'A chegada à matriz foi registrada.\n\n'
          'Deseja finalizar esta viagem e gerar o relatório CSV?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Agora não'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Finalizar e gerar arquivo'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      await finalizeTrip(trip);
    }
  }

  Future<void> finalizeTrip(TripRecord trip) async {
    if (busy) return;

    setState(() => busy = true);

    try {
      final data = await LocalDatabase.instance.byTrip(trip.id);

      if (data.isEmpty) {
        throw Exception('Esta viagem não possui registros.');
      }

      final rows = <List<dynamic>>[
        [
          'id_local',
          'viagem',
          'tecnico',
          'data',
          'horario',
          'evento',
          'loja',
          'latitude',
          'longitude',
          'precisao_m',
          'data_hora_utc',
        ],
        ...data.map((r) => [
              r.id ?? '',
              trip.id,
              r.technician,
              DateFormat('dd/MM/yyyy').format(r.timestamp),
              DateFormat('HH:mm:ss').format(r.timestamp),
              r.event,
              r.store,
              r.latitude,
              r.longitude,
              r.accuracy.toStringAsFixed(1),
              r.timestamp.toUtc().toIso8601String(),
            ]),
      ];

      final csv = const ListToCsvConverter(
        fieldDelimiter: ';',
      ).convert(rows);

      final dir = await getApplicationDocumentsDirectory();

      final file = File(
        p.join(
          dir.path,
          'ti_controle_viagem_${trip.id}_'
          '${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.csv',
        ),
      );

      await file.writeAsString('\uFEFF$csv', flush: true);

      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'text/csv')],
        subject: 'Relatório TI Controle - Viagem ${trip.id}',
        text: 'Relatório da viagem do técnico ${trip.technician}.',
      );

      await LocalDatabase.instance.updateTripStatus(
        trip.id,
        'finalized',
        reportPath: file.path,
      );

      store.clear();

      await refresh();

      message('Viagem finalizada. Relatório gerado.');
    } catch (e) {
      message(
        'Não foi possível concluir a finalização: '
        '${e.toString().replaceFirst('Exception: ', '')}',
      );
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> exportCsv() async {
    final data = await LocalDatabase.instance.all();

    if (data.isEmpty) {
      message('Ainda não existem registros para exportar.');
      return;
    }

    final rows = <List<dynamic>>[
      [
        'id_local',
        'viagem',
        'tecnico',
        'data',
        'horario',
        'evento',
        'loja',
        'latitude',
        'longitude',
        'precisao_m',
        'data_hora_utc',
      ],
      ...data.reversed.map((r) => [
            r.id ?? '',
            r.tripId,
            r.technician,
            DateFormat('dd/MM/yyyy').format(r.timestamp),
            DateFormat('HH:mm:ss').format(r.timestamp),
            r.event,
            r.store,
            r.latitude,
            r.longitude,
            r.accuracy.toStringAsFixed(1),
            r.timestamp.toUtc().toIso8601String(),
          ]),
    ];

    final csv = const ListToCsvConverter(
      fieldDelimiter: ';',
    ).convert(rows);

    final dir = await getTemporaryDirectory();

    final file = File(
      p.join(
        dir.path,
        'ti_controle_historico_'
        '${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.csv',
      ),
    );

    await file.writeAsString('\uFEFF$csv', flush: true);

    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'text/csv')],
      subject: 'Histórico TI Controle',
      text: 'Histórico completo de viagens e atendimentos de TI.',
    );
  }

  void message(String text) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final latest = records.isEmpty ? null : records.first;

    return Scaffold(
      appBar: AppBar(
        title: const Text('TI Controle'),
        actions: [
          IconButton(
            onPressed: busy ? null : exportCsv,
            icon: const Icon(Icons.file_download_outlined),
            tooltip: 'Exportar histórico completo',
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: technician,
              enabled: activeTrip == null && pendingTrip == null,
              decoration: const InputDecoration(
                labelText: 'Nome ou identificação do técnico',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.person_outline),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: store,
              enabled: activeTrip != null && pendingTrip == null,
              decoration: const InputDecoration(
                labelText: 'Loja / unidade',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.store_outlined),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'STATUS DA OPERAÇÃO',
                      style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 1,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      status,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Próximo registro: ${expected()}',
                    ),
                    if (activeTrip != null)
                      Text('Viagem nº ${activeTrip!.id}'),
                    if (pendingTrip != null) ...[
                      Text('Viagem nº ${pendingTrip!.id}'),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: busy
                              ? null
                              : () => finalizeTrip(pendingTrip!),
                          icon: const Icon(Icons.file_download),
                          label: const Text(
                            'Finalizar viagem e gerar relatório',
                          ),
                        ),
                      ),
                    ],
                    if (latest != null)
                      Text(
                        'Último registro: '
                        '${DateFormat('dd/MM/yyyy HH:mm:ss').format(latest.timestamp)}',
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Registrar atividade',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.65,
              children: [
                for (final item in eventItems)
                  FilledButton.tonalIcon(
                    onPressed: busy || pendingTrip != null
                        ? null
                        : () => register(item.$1),
                    icon: Icon(item.$2),
                    label: Text(
                      item.$1,
                      textAlign: TextAlign.center,
                    ),
                  ),
              ],
            ),
            if (busy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
              const SizedBox(height: 6),
              const Text('Processando registro...'),
            ],
            const SizedBox(height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Histórico recente',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text('${records.length} registros'),
              ],
            ),
            const SizedBox(height: 8),
            if (records.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Nenhum registro realizado neste aparelho.',
                  ),
                ),
              )
            else
              ...records.take(15).map(
                    (r) => Card(
                      child: ListTile(
                        leading: const Icon(Icons.place_outlined),
                        title: Text(r.event),
                        subtitle: Text(
                          'Viagem ${r.tripId} • ${r.technician}\n'
                          '${r.store.isEmpty ? "Matriz / deslocamento" : r.store}\n'
                          '${r.latitude.toStringAsFixed(5)}, '
                          '${r.longitude.toStringAsFixed(5)} '
                          '• ±${r.accuracy.toStringAsFixed(0)} m',
                        ),
                        trailing: Text(
                          DateFormat('HH:mm:ss').format(r.timestamp),
                        ),
                      ),
                    ),
                  ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: busy ? null : exportCsv,
              icon: const Icon(Icons.table_view),
              label: const Text('Exportar histórico completo CSV'),
            ),
            const SizedBox(height: 8),
            const Text(
              'Os registros ficam armazenados neste aparelho. '
              'Cada viagem possui seu próprio relatório CSV. '
              'A sincronização central entre técnicos será adicionada '
              'após a definição da infraestrutura autorizada pela empresa.',
              style: TextStyle(
                fontSize: 12,
                color: Colors.black54,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
 
