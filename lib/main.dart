import 'dart:convert';
import 'dart:io';

import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  Widget build(BuildContext context) {
    return MaterialApp(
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
}

class TripRecord {
  final int id;
  final String technician;
  final String ticket;
  // Mantido como "matrix" internamente para preservar o banco existente.
  final String matrix;
  final String location;
  final String status;

  const TripRecord({
    required this.id,
    required this.technician,
    required this.ticket,
    required this.matrix,
    required this.location,
    required this.status,
  });

  factory TripRecord.fromMap(Map<String, Object?> m) {
    return TripRecord(
      id: (m['id'] as num).toInt(),
      technician: (m['technician'] ?? '').toString(),
      ticket: (m['ticket'] ?? '').toString(),
      matrix: (m['matrix'] ?? '').toString(),
      location: (m['location'] ?? '').toString(),
      status: (m['status'] ?? '').toString(),
    );
  }
}

class EventRecord {
  final int? id;
  final int tripId;
  final String technician;
  // Os nomes internos dos eventos também são preservados.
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

  factory EventRecord.fromMap(Map<String, Object?> m) {
    return EventRecord(
      id: m['id'] as int?,
      tripId: (m['trip_id'] as num).toInt(),
      technician: (m['technician'] ?? '').toString(),
      event: (m['event'] ?? '').toString(),
      store: (m['store'] ?? '').toString(),
      timestamp: DateTime.parse(
        m['timestamp_utc'].toString(),
      ).toLocal(),
      latitude: (m['latitude'] as num).toDouble(),
      longitude: (m['longitude'] as num).toDouble(),
      accuracy: (m['accuracy_m'] as num).toDouble(),
    );
  }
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
      version: 6,
      onCreate: (db, version) async {
        await createTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 3) {
          await createCallsTable(db);
        }

        if (oldVersion < 4) {
          await db.execute(
            "ALTER TABLE trips ADD COLUMN ticket TEXT NOT NULL DEFAULT ''",
          );

          await db.execute(
            "ALTER TABLE trips ADD COLUMN location TEXT NOT NULL DEFAULT ''",
          );

          await db.execute('''
            UPDATE trips
            SET ticket = COALESCE(
              (
                SELECT ticket
                FROM service_calls
                WHERE service_calls.trip_id = trips.id
                ORDER BY id DESC
                LIMIT 1
              ),
              ''
            )
          ''');

          await db.execute('''
            UPDATE trips
            SET location = COALESCE(
              (
                SELECT location
                FROM service_calls
                WHERE service_calls.trip_id = trips.id
                ORDER BY id DESC
                LIMIT 1
              ),
              ''
            )
          ''');
        }

        if (oldVersion < 5) {
          await db.execute(
            "ALTER TABLE trips ADD COLUMN matrix TEXT NOT NULL DEFAULT ''",
          );
        }

        if (oldVersion < 6) {
          final columns = await db.rawQuery(
            'PRAGMA table_info(service_calls)',
          );

          final hasResult = columns.any(
            (column) => column['name'] == 'result',
          );

          if (!hasResult) {
            await db.execute(
              "ALTER TABLE service_calls "
              "ADD COLUMN result TEXT NOT NULL DEFAULT ''",
            );
          }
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
        ticket TEXT NOT NULL DEFAULT '',
        matrix TEXT NOT NULL DEFAULT '',
        location TEXT NOT NULL DEFAULT '',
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

    await createCallsTable(db);
  }

  Future<void> createCallsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS service_calls (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        trip_id INTEGER NOT NULL,
        technician TEXT NOT NULL,
        ticket TEXT NOT NULL,
        location TEXT NOT NULL,
        started_at_utc TEXT NOT NULL,
        finished_at_utc TEXT,
        observation TEXT NOT NULL DEFAULT '',
        result TEXT NOT NULL DEFAULT '',
        start_latitude REAL,
        start_longitude REAL,
        start_accuracy_m REAL,
        end_latitude REAL,
        end_longitude REAL,
        end_accuracy_m REAL,
        FOREIGN KEY (trip_id) REFERENCES trips(id)
      )
    ''');
  }

  Future<TripRecord> createTrip({
    required String technician,
    required String ticket,
    required String matrix,
    required String location,
  }) async {
    final id = await (await database).insert('trips', {
      'technician': technician,
      'ticket': ticket,
      'matrix': matrix,
      'location': location,
      'store': location,
      'status': 'active',
      'started_at_utc': DateTime.now().toUtc().toIso8601String(),
    });

    return TripRecord(
      id: id,
      technician: technician,
      ticket: ticket,
      matrix: matrix,
      location: location,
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

  Future<void> insertEvent(EventRecord event) async {
    await (await database).insert('events', event.toMap());
  }

  Future<List<EventRecord>> allEvents() async {
    final rows = await (await database).query(
      'events',
      orderBy: 'timestamp_utc DESC',
    );

    return rows.map(EventRecord.fromMap).toList();
  }

  Future<List<EventRecord>> eventsByTrip(int tripId) async {
    final rows = await (await database).query(
      'events',
      where: 'trip_id = ?',
      whereArgs: [tripId],
      orderBy: 'timestamp_utc ASC',
    );

    return rows.map(EventRecord.fromMap).toList();
  }

  Future<int> createCall({
    required int tripId,
    required String technician,
    required String ticket,
    required String location,
    required Position position,
  }) async {
    return (await database).insert('service_calls', {
      'trip_id': tripId,
      'technician': technician,
      'ticket': ticket,
      'location': location,
      'started_at_utc': DateTime.now().toUtc().toIso8601String(),
      'start_latitude': position.latitude,
      'start_longitude': position.longitude,
      'start_accuracy_m': position.accuracy,
    });
  }

  Future<Map<String, Object?>?> openCall(int tripId) async {
    final rows = await (await database).query(
      'service_calls',
      where: 'trip_id = ? AND finished_at_utc IS NULL',
      whereArgs: [tripId],
      orderBy: 'id DESC',
      limit: 1,
    );

    if (rows.isEmpty) return null;
    return rows.first;
  }

  Future<void> finishCall({
    required int callId,
    required String observation,
    required String result,
    required Position position,
  }) async {
    await (await database).update(
      'service_calls',
      {
        'finished_at_utc':
            DateTime.now().toUtc().toIso8601String(),
        'observation': observation,
        'result': result,
        'end_latitude': position.latitude,
        'end_longitude': position.longitude,
        'end_accuracy_m': position.accuracy,
      },
      where: 'id = ?',
      whereArgs: [callId],
    );
  }

  Future<List<Map<String, Object?>>> callsByTrip(int tripId) async {
    return (await database).query(
      'service_calls',
      where: 'trip_id = ?',
      whereArgs: [tripId],
      orderBy: 'started_at_utc ASC',
    );
  }
}

class ObservationDialog extends StatefulWidget {
  const ObservationDialog({super.key});

  @override
  State<ObservationDialog> createState() =>
      _ObservationDialogState();
}

class _ObservationDialogState extends State<ObservationDialog> {
  final controller = TextEditingController();
  String? selectedResult;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Finalizar atendimento'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Qual foi o resultado do atendimento?',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: selectedResult,
              decoration: const InputDecoration(
                labelText: 'Resultado',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(
                  value: 'Solucionado',
                  child: Text('Solucionado'),
                ),
                DropdownMenuItem(
                  value: 'Pendente',
                  child: Text('Pendente'),
                ),
              ],
              onChanged: (value) {
                setState(() => selectedResult = value);
              },
            ),
            const SizedBox(height: 14),
            const Text(
              'Observação do atendimento',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              autofocus: true,
              maxLines: 5,
              decoration: const InputDecoration(
                hintText: 'Descreva o que foi realizado...',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: selectedResult == null
              ? null
              : () => Navigator.pop(
                    context,
                    <String, String>{
                      'result': selectedResult!,
                      'observation': controller.text.trim(),
                    },
                  ),
          child: const Text('Salvar atendimento'),
        ),
      ],
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final technician = TextEditingController();
  final ticket = TextEditingController();

  // O nome interno continua "matrix" para manter compatibilidade.
  final matrix = TextEditingController();

  final location = TextEditingController();

  bool busy = false;

  String status = 'Aguardando cadastro inicial';

  List<EventRecord> records = [];
  List<EventRecord> activeEvents = [];

  TripRecord? activeTrip;
  TripRecord? pendingTrip;

  // Chave interna, texto exibido e ícone.
  final eventItems = const [
    ('Saída matriz', 'Saída da Base', Icons.business),
    ('Chegada à loja', 'Chegada à loja', Icons.store),
    (
      'Início atendimento',
      'Início atendimento',
      Icons.play_circle_outline,
    ),
    (
      'Final atendimento',
      'Final atendimento',
      Icons.check_circle_outline,
    ),
    ('Saída da loja', 'Saída da loja', Icons.logout),
    ('Chegada matriz', 'Chegada à Base', Icons.location_on),
  ];

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    technician.dispose();
    ticket.dispose();
    matrix.dispose();
    location.dispose();
    super.dispose();
  }

  String displayEvent(String event) {
    switch (event) {
      case 'Saída matriz':
        return 'Saída da Base';
      case 'Chegada matriz':
        return 'Chegada à Base';
      default:
        return event;
    }
  }

  void setControllerValue(
    TextEditingController controller,
    String value,
  ) {
    if (controller.text != value) {
      controller.text = value;
    }
  }

  Future<void> refresh() async {
    final db = LocalDatabase.instance;

    final data = await db.allEvents();
    final active = await db.getTripByStatus('active');
    final pending = await db.getTripByStatus('pending_confirmation');

    List<EventRecord> currentEvents = [];

    if (active != null) {
      currentEvents = await db.eventsByTrip(active.id);
    }

    if (!mounted) return;

    final currentTrip = active ?? pending;

    if (currentTrip != null) {
      setControllerValue(technician, currentTrip.technician);
      setControllerValue(ticket, currentTrip.ticket);
      setControllerValue(matrix, currentTrip.matrix);
      setControllerValue(location, currentTrip.location);
    }

    setState(() {
      records = data;
      activeTrip = active;
      pendingTrip = pending;
      activeEvents = currentEvents;

      if (pending != null) {
        status =
            'Chegada à Base registrada. Viagem aguardando finalização.';
      } else if (active != null) {
        status = 'Viagem em andamento';
      } else {
        status = 'Aguardando cadastro inicial';
      }
    });
  }

  String expected() {
    if (activeTrip == null) {
      return 'Preencher cadastro e sair da Base';
    }

    if (activeEvents.isEmpty) return 'Saída matriz';

    switch (activeEvents.last.event) {
      case 'Saída matriz':
        return 'Chegada à loja';
      case 'Chegada à loja':
        return 'Início atendimento';
      case 'Início atendimento':
        return 'Final atendimento';
      case 'Final atendimento':
        return 'Saída da loja';
      case 'Saída da loja':
        return 'Chegada matriz';
      default:
        return 'Viagem em andamento';
    }
  }

  bool allowed(String event) {
    if (activeTrip == null) {
      return event == 'Saída matriz' && pendingTrip == null;
    }

    return event == expected();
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

  Future<Map<String, String>?> askObservation() {
    return showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const ObservationDialog(),
    );
  }

  Future<void> register(String event) async {
    if (busy) return;

    if (pendingTrip != null) {
      message('Finalize a viagem anterior antes de iniciar outra.');
      return;
    }

    if (!allowed(event)) {
      message(
        'Sequência incorreta. Próximo registro: '
        '${displayEvent(expected())}.',
      );
      return;
    }

    if (event == 'Saída matriz' && activeTrip == null) {
      if (technician.text.trim().isEmpty) {
        message('Informe o nome do técnico.');
        return;
      }

      final ticketText = ticket.text.trim();

      if (ticketText.isEmpty) {
        message('Informe o número do chamado.');
        return;
      }

      // Validação: exatamente 16 caracteres
      if (ticketText.length != 16) {
        message(
          'O número do chamado deve ter exatamente 16 caracteres '
          '(atual: ${ticketText.length}).',
        );
        return;
      }

      if (matrix.text.trim().isEmpty) {
        message('Informe o nome da Base de origem.');
        return;
      }

      if (location.text.trim().isEmpty) {
        message('Informe a loja de destino.');
        return;
      }
    }

    String observation = '';
    String result = '';

    if (event == 'Final atendimento') {
      if (activeTrip == null) {
        message('Não existe uma viagem ativa.');
        return;
      }

      final call =
          await LocalDatabase.instance.openCall(activeTrip!.id);

      if (call == null) {
        message('Não existe um chamado em atendimento.');
        return;
      }

      final answer = await askObservation();

      if (!mounted || answer == null) return;

      result = answer['result'] ?? '';
      observation = answer['observation'] ?? '';
    }

    setState(() => busy = true);

    bool askToFinalize = false;

    try {
      final position = await getPosition();
      final db = LocalDatabase.instance;

      if (event == 'Saída matriz' && activeTrip == null) {
        activeTrip = await db.createTrip(
          technician: technician.text.trim(),
          ticket: ticket.text.trim(),
          matrix: matrix.text.trim(),
          location: location.text.trim(),
        );
      }

      final trip = activeTrip;

      if (trip == null) {
        throw Exception('Não foi possível identificar a viagem.');
      }

      final eventLocation = trip.location;

      if (event == 'Início atendimento') {
        await db.createCall(
          tripId: trip.id,
          technician: trip.technician,
          ticket: trip.ticket,
          location: trip.location,
          position: position,
        );
      }

      if (event == 'Final atendimento') {
        final call = await db.openCall(trip.id);

        if (call == null) {
          throw Exception('Chamado não encontrado.');
        }

        await db.finishCall(
          callId: (call['id'] as num).toInt(),
          observation: observation,
          result: result,
          position: position,
        );
      }

      await db.insertEvent(
        EventRecord(
          tripId: trip.id,
          technician: trip.technician,
          event: event,
          store: eventLocation,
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
        message('${displayEvent(event)} registrado com sucesso.');
      }
    } catch (e) {
      message(e.toString().replaceFirst('Exception: ', ''));
      await refresh();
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
          'A chegada à Base foi registrada.\n\n'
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

  String formatTime(Object? value) {
    if (value == null || value.toString().isEmpty) return '';

    final date = DateTime.parse(value.toString()).toLocal();

    return DateFormat('dd/MM/yyyy HH:mm:ss').format(date);
  }

  // Cada viagem terá uma linha para cada chamado registrado.
  // Viagens sem chamado também serão exportadas.
  Future<List<List<dynamic>>> createReportRows(
    List<TripRecord> trips,
  ) async {
    final db = LocalDatabase.instance;

    final rows = <List<dynamic>>[
      [
        'ID Viagem',
        'Tecnico',
        'Ticket',
        'Base de origem',
        'Loja de destino',
        'Status',

        'Saida Base - Data/Hora',
        'Saida Base - Latitude',
        'Saida Base - Longitude',
        'Saida Base - Precisao',

        'Chegada Loja - Data/Hora',
        'Chegada Loja - Latitude',
        'Chegada Loja - Longitude',
        'Chegada Loja - Precisao',

        'Inicio Atendimento - Data/Hora',
        'Inicio Atendimento - Latitude',
        'Inicio Atendimento - Longitude',
        'Inicio Atendimento - Precisao',

        'Final Atendimento - Data/Hora',
        'Final Atendimento - Latitude',
        'Final Atendimento - Longitude',
        'Final Atendimento - Precisao',

        'Resultado do atendimento',
        'Observacao',

        'Saida Loja - Data/Hora',
        'Saida Loja - Latitude',
        'Saida Loja - Longitude',
        'Saida Loja - Precisao',

        'Chegada Base - Data/Hora',
        'Chegada Base - Latitude',
        'Chegada Base - Longitude',
        'Chegada Base - Precisao',
      ],
    ];

    final eventNames = [
      'Saída matriz',
      'Chegada à loja',
      'Início atendimento',
      'Final atendimento',
      'Saída da loja',
      'Chegada matriz',
    ];

    for (final trip in trips) {
      final calls = await db.callsByTrip(trip.id);
      final events = await db.eventsByTrip(trip.id);

      final eventMap = <String, EventRecord>{};

      for (final event in events) {
        if (eventNames.contains(event.event)) {
          eventMap[event.event] = event;
        }
      }

      final callList = calls.isEmpty
          ? <Map<String, Object?>>[<String, Object?>{}]
          : calls;

      for (final call in callList) {
        List<dynamic> eventData(String name) {
          final event = eventMap[name];

          if (event == null) {
            return ['', '', '', ''];
          }

          return [
            DateFormat('dd/MM/yyyy HH:mm:ss')
                .format(event.timestamp),
            event.latitude,
            event.longitude,
            event.accuracy,
          ];
        }

        final start = eventData('Saída matriz');
        final arrival = eventData('Chegada à loja');
        final serviceStart = eventData('Início atendimento');
        final serviceEnd = eventData('Final atendimento');
        final storeExit = eventData('Saída da loja');
        final baseArrival = eventData('Chegada matriz');

        if (serviceStart[0] == '' &&
            call['started_at_utc'] != null) {
          serviceStart[0] = formatTime(call['started_at_utc']);
          serviceStart[1] = call['start_latitude'] ?? '';
          serviceStart[2] = call['start_longitude'] ?? '';
          serviceStart[3] = call['start_accuracy_m'] ?? '';
        }

        if (serviceEnd[0] == '' &&
            call['finished_at_utc'] != null) {
          serviceEnd[0] = formatTime(call['finished_at_utc']);
          serviceEnd[1] = call['end_latitude'] ?? '';
          serviceEnd[2] = call['end_longitude'] ?? '';
          serviceEnd[3] = call['end_accuracy_m'] ?? '';
        }

        rows.add([
          trip.id,
          trip.technician,
          trip.ticket,
          trip.matrix,
          trip.location,
          trip.status,

          ...start,
          ...arrival,
          ...serviceStart,
          ...serviceEnd,

          call['result'] ?? '',
          call['observation'] ?? '',

          ...storeExit,
          ...baseArrival,
        ]);
      }
    }

    return rows;
  }

  Future<File> createCsvFile({
    required List<List<dynamic>> rows,
    required String fileName,
  }) async {
    final csv = const ListToCsvConverter(
      fieldDelimiter: ';',
      textDelimiter: '"',
      eol: '\r\n', // CRLF - melhor compatibilidade com Excel
    ).convert(rows);

    // Diretório temporário é mais confiável para compartilhamento
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, fileName));

    await file.writeAsString(
      '\uFEFF$csv', // BOM UTF-8
      encoding: utf8,
      flush: true,
    );

    return file;
  }

  Future<void> finalizeTrip(TripRecord trip) async {
    if (busy) return;

    setState(() => busy = true);

    try {
      final rows = await createReportRows([trip]);

      if (rows.length <= 1) {
        throw Exception('Não foi possível montar os dados da viagem.');
      }

      final fileName =
          'ti_controle_viagem_${trip.id}_'
          '${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.csv';

      final file = await createCsvFile(
        rows: rows,
        fileName: fileName,
      );

      await LocalDatabase.instance.updateTripStatus(
        trip.id,
        'finalized',
        reportPath: file.path,
      );

      await refresh();

      technician.clear();
      ticket.clear();
      matrix.clear();
      location.clear();

      if (mounted) {
        message('Viagem finalizada. Arquivo CSV gerado.');
      }

      await Share.shareXFiles(
        [
          XFile(
            file.path,
            mimeType: 'text/csv',
            name: fileName, // força o nome .csv
          ),
        ],
        subject: 'Relatório TI Controle - Viagem ${trip.id}',
        text: 'Relatório CSV da viagem ${trip.id}.',
      );
    } catch (e) {
      message(
        'Erro ao gerar relatório: '
        '${e.toString().replaceFirst('Exception: ', '')}',
      );
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> exportCsv() async {
    if (busy) return;

    setState(() => busy = true);

    try {
      final database = await LocalDatabase.instance.database;

      final allTrips = await database.query(
        'trips',
        orderBy: 'id ASC',
      );

      if (allTrips.isEmpty) {
        message('Ainda não existem viagens para exportar.');
        return;
      }

      final trips = allTrips
          .map((item) => TripRecord.fromMap(item))
          .toList();

      final rows = await createReportRows(trips);

      if (rows.length <= 1) {
        message('Não foram encontrados dados para exportar.');
        return;
      }

      final fileName =
          'ti_controle_historico_'
          '${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.csv';

      final file = await createCsvFile(
        rows: rows,
        fileName: fileName,
      );

      if (!await file.exists()) {
        throw Exception('O arquivo CSV não foi criado.');
      }

      if (await file.length() == 0) {
        throw Exception('O arquivo CSV foi criado vazio.');
      }

      if (mounted) {
        message(
          'Histórico CSV gerado com ${rows.length - 1} linha(s).',
        );
      }

      await Share.shareXFiles(
        [
          XFile(
            file.path,
            mimeType: 'text/csv',
            name: fileName, // força o nome .csv
          ),
        ],
        subject: 'Histórico completo TI Controle',
        text: 'Histórico de viagens e atendimentos em CSV.',
      );
    } catch (e) {
      message(
        'Erro ao exportar CSV: '
        '${e.toString().replaceFirst('Exception: ', '')}',
      );
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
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
    final locked = activeTrip != null || pendingTrip != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('TI Controle'),
        actions: [
          IconButton(
            onPressed: busy ? null : exportCsv,
            icon: const Icon(Icons.file_download_outlined),
            tooltip: 'Exportar histórico CSV',
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'CADASTRO DA VIAGEM',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),

            TextField(
              controller: technician,
              enabled: !locked && !busy,
              decoration: const InputDecoration(
                labelText: 'Nome do técnico',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.person_outline),
              ),
            ),

            const SizedBox(height: 12),

            TextField(
              controller: ticket,
              enabled: !locked && !busy,
              maxLength: 16, // limita a 16 caracteres
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9]')), // só letras e números
              ],
              decoration: const InputDecoration(
                labelText: 'Número do chamado',
                hintText: 'Exatamente 16 caracteres',
                border: OutlineInputBorder(),
                prefixIcon:
                    Icon(Icons.confirmation_number_outlined),
                counterText: '', // esconde o contador se quiser
              ),
            ),

            const SizedBox(height: 12),

            TextField(
              controller: matrix,
              enabled: !locked && !busy,
              decoration: const InputDecoration(
                labelText: 'Base de origem',
                hintText: 'Ex.: Base Campinas',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.business_outlined),
              ),
            ),

            const SizedBox(height: 12),

            TextField(
              controller: location,
              enabled: !locked && !busy,
              decoration: const InputDecoration(
                labelText: 'Loja de destino',
                hintText: 'Ex.: Loja 12',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.store_outlined),
              ),
            ),

            if (locked) ...[
              const SizedBox(height: 8),
              const Row(
                children: [
                  Icon(Icons.lock_outline, size: 16),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Cadastro bloqueado até a finalização da viagem.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],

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
                      'Próximo registro: ${displayEvent(expected())}',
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
                    icon: Icon(item.$3),
                    label: Text(
                      item.$2,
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
                        title: Text(displayEvent(r.event)),
                        subtitle: Text(
                          'Viagem ${r.tripId} • ${r.technician}\n'
                          '${r.store.isEmpty ? "Deslocamento" : r.store}\n'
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
              'Cada viagem gera dados no relatório CSV, '
              'com técnico, chamado, Base de origem, loja de destino, '
              'horários, resultado do atendimento, observação e coordenadas GPS. '
              'Os dados ficam armazenados neste aparelho.',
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
