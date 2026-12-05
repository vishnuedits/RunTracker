import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

const kTiles = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const kMi = 0.621371;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.i.load();
  runApp(const RunTrackApp());
}

class RunTrackApp extends StatelessWidget {
  const RunTrackApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'RunTrack',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: const Color(0xFF2540D9), useMaterial3: true),
        darkTheme: ThemeData(
            colorSchemeSeed: const Color(0xFF2540D9),
            brightness: Brightness.dark,
            useMaterial3: true),
        home: const Shell(),
      );
}

// ---------- Data (saved on the phone) ----------
class Store extends ChangeNotifier {
  static final Store i = Store._();
  Store._();
  late SharedPreferences p;
  List<Map<String, dynamic>> runs = [];
  double weeklyGoal = 20;
  bool miles = false;

  Future<void> load() async {
    p = await SharedPreferences.getInstance();
    runs = (jsonDecode(p.getString('runs') ?? '[]') as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    weeklyGoal = p.getDouble('goal') ?? 20;
    miles = p.getBool('miles') ?? false;
  }

  void save() {
    p.setString('runs', jsonEncode(runs));
    p.setDouble('goal', weeklyGoal);
    p.setBool('miles', miles);
    notifyListeners();
  }

  void addRun(Map<String, dynamic> r) {
    runs.insert(0, r);
    save();
  }

  void delRun(String id) {
    runs.removeWhere((r) => r['id'] == id);
    save();
  }

  String get u => miles ? 'mi' : 'km';
  double conv(double km) => miles ? km * kMi : km;
  String dist(double km) => conv(km).toStringAsFixed(2);
  double kmOf(Map r) => (r['km'] as num).toDouble();
  DateTime dateOf(Map r) => DateTime.parse(r['date'] as String);

  double get totalKm => runs.fold(0.0, (a, r) => a + kmOf(r));
  int get totalSecs => runs.fold(0, (a, r) => a + (r['secs'] as num).toInt());

  double get weekKm {
    final n = DateTime.now();
    final mon = DateTime(n.year, n.month, n.day).subtract(Duration(days: n.weekday - 1));
    return runs.where((r) => dateOf(r).isAfter(mon)).fold(0.0, (a, r) => a + kmOf(r));
  }

  int get streak {
    final days = runs.map((r) {
      final d = dateOf(r);
      return DateTime(d.year, d.month, d.day);
    }).toSet();
    var d = DateTime.now();
    d = DateTime(d.year, d.month, d.day);
    if (!days.contains(d)) d = d.subtract(const Duration(days: 1));
    var c = 0;
    while (days.contains(d)) {
      c++;
      d = d.subtract(const Duration(days: 1));
    }
    return c;
  }
}

String two(int n) => n.toString().padLeft(2, '0');
String fmtT(int s) {
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, x = s % 60;
  return h > 0 ? '$h:${two(m)}:${two(x)}' : '${two(m)}:${two(x)}';
}

String fmtPace(int secs, double km) {
  final k = Store.i.conv(km);
  return k > 0.02 ? fmtT((secs / k).round()) : '--:--';
}

String fmtDate(DateTime d) => '${d.day}/${d.month}/${d.year}';

// ---------- Shell with bottom tabs ----------
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) => Scaffold(
        body: SafeArea(child: [const HomePage(), const HistoryPage(), const SettingsPage()][tab]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) => setState(() => tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
            NavigationDestination(icon: Icon(Icons.history), label: 'History'),
            NavigationDestination(icon: Icon(Icons.tune), label: 'Settings'),
          ],
        ),
      ),
    );
  }
}

// ---------- Home ----------
class HomePage extends StatelessWidget {
  const HomePage({super.key});
  Widget stat(BuildContext c, String v, String l) => Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(v, style: Theme.of(c).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
              Text(l, style: Theme.of(c).textTheme.bodySmall),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = Store.i;
    final prog = (s.weekKm / s.weeklyGoal).clamp(0.0, 1.0);
    return ListView(padding: const EdgeInsets.all(18), children: [
      Text('RunTrack', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
      Text('Streak: ${s.streak} days'),
      const SizedBox(height: 14),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              const Text('This week'),
              Text('${s.dist(s.weekKm)} / ${s.dist(s.weeklyGoal)} ${s.u}'),
            ]),
            const SizedBox(height: 10),
            LinearProgressIndicator(value: prog, minHeight: 8, borderRadius: BorderRadius.circular(8)),
          ]),
        ),
      ),
      Row(children: [
        stat(context, s.dist(s.totalKm), 'Total ${s.u}'),
        stat(context, '${s.runs.length}', 'Runs'),
        stat(context, fmtPace(s.totalSecs, s.totalKm), 'Avg pace'),
      ]),
      const SizedBox(height: 10),
      FilledButton(
        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 20)),
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RunPage())),
        child: const Text('Start run', style: TextStyle(fontSize: 18)),
      ),
      const SizedBox(height: 18),
      Text('Recent runs', style: Theme.of(context).textTheme.titleMedium),
      if (s.runs.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No runs yet. Tap Start run.')),
      ...s.runs.take(3).map((r) => RunTile(r)),
    ]);
  }
}

class RunTile extends StatelessWidget {
  final Map<String, dynamic> r;
  const RunTile(this.r, {super.key});
  @override
  Widget build(BuildContext context) {
    final s = Store.i;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text('${s.dist(s.kmOf(r))} ${s.u}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
      subtitle: Text('${fmtDate(s.dateOf(r))} · ${fmtT((r['secs'] as num).toInt())} · ${fmtPace((r['secs'] as num).toInt(), s.kmOf(r))} /${s.u}'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RunDetail(r))),
    );
  }
}

// ---------- History ----------
class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key});
  @override
  Widget build(BuildContext context) {
    final runs = Store.i.runs;
    if (runs.isEmpty) return const Center(child: Text('No runs yet. Start your first run from Home.'));
    return ListView.builder(
      padding: const EdgeInsets.all(18),
      itemCount: runs.length,
      itemBuilder: (_, i) => Dismissible(
        key: ValueKey(runs[i]['id']),
        background: Container(color: Colors.red, alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), child: const Icon(Icons.delete, color: Colors.white)),
        direction: DismissDirection.endToStart,
        onDismissed: (_) => Store.i.delRun(runs[i]['id'] as String),
        child: RunTile(runs[i]),
      ),
    );
  }
}

class RunDetail extends StatelessWidget {
  final Map<String, dynamic> r;
  const RunDetail(this.r, {super.key});
  @override
  Widget build(BuildContext context) {
    final s = Store.i;
    final pts = (r['pts'] as List).map((e) => LatLng((e[0] as num).toDouble(), (e[1] as num).toDouble())).toList();
    final secs = (r['secs'] as num).toInt();
    return Scaffold(
      appBar: AppBar(title: Text(fmtDate(s.dateOf(r)))),
      body: Column(children: [
        if (pts.length >= 2)
          Expanded(
            child: FlutterMap(
              options: MapOptions(initialCameraFit: CameraFit.coordinates(coordinates: pts, padding: const EdgeInsets.all(30))),
              children: [
                TileLayer(urlTemplate: kTiles, userAgentPackageName: 'com.runtrack.runtrack'),
                PolylineLayer(polylines: [Polyline(points: pts, strokeWidth: 5, color: Colors.blue)]),
              ],
            ),
          )
        else
          const Expanded(child: Center(child: Text('No route saved'))),
        Padding(
          padding: const EdgeInsets.all(18),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            Column(children: [Text('${s.dist(s.kmOf(r))} ${s.u}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)), const Text('Distance')]),
            Column(children: [Text(fmtT(secs), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)), const Text('Time')]),
            Column(children: [Text(fmtPace(secs, s.kmOf(r)), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)), Text('Pace /${s.u}')]),
          ]),
        ),
      ]),
    );
  }
}

// ---------- Settings & goals ----------
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = Store.i;
    return ListView(padding: const EdgeInsets.all(18), children: [
      Text('Settings', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
      const SizedBox(height: 18),
      const Text('Distance units'),
      const SizedBox(height: 8),
      SegmentedButton<bool>(
        segments: const [ButtonSegment(value: false, label: Text('Kilometres')), ButtonSegment(value: true, label: Text('Miles'))],
        selected: {s.miles},
        onSelectionChanged: (v) {
          s.miles = v.first;
          s.save();
        },
      ),
      const SizedBox(height: 24),
      Text('Weekly goal: ${s.weeklyGoal.round()} km'),
      Slider(
        min: 5,
        max: 100,
        divisions: 95,
        value: s.weeklyGoal,
        onChanged: (v) {
          s.weeklyGoal = v;
          s.save();
        },
      ),
    ]);
  }
}

// ---------- Live run ----------
class RunPage extends StatefulWidget {
  const RunPage({super.key});
  @override
  State<RunPage> createState() => _RunPageState();
}

class _RunPageState extends State<RunPage> {
  final map = MapController();
  final pts = <LatLng>[];
  StreamSubscription<Position>? sub;
  Timer? timer;
  double km = 0;
  int secs = 0;
  bool paused = false;
  String? error;
  Position? last;
  final startTime = DateTime.now();

  @override
  void initState() {
    super.initState();
    init();
  }

  Future<void> init() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      setState(() => error = 'Turn on GPS (Location) and try again.');
      return;
    }
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
      setState(() => error = 'Location permission needed. Allow it in Settings > Apps > RunTrack > Permissions.');
      return;
    }
    sub = Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 4,
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'RunTrack',
          notificationText: 'Tracking your run',
          enableWakeLock: true,
        ),
      ),
    ).listen(onPos);
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!paused && mounted) setState(() => secs++);
    });
  }

  void onPos(Position p) {
    if (p.accuracy > 30) return; // ignore weak GPS points
    final ll = LatLng(p.latitude, p.longitude);
    if (last == null) {
      pts.add(ll);
    } else if (!paused) {
      final d = Geolocator.distanceBetween(last!.latitude, last!.longitude, p.latitude, p.longitude);
      final dt = p.timestamp.difference(last!.timestamp).inMilliseconds / 1000;
      if (dt > 0 && d / dt > 12) return; // ignore GPS jumps
      km += d / 1000;
      pts.add(ll);
    }
    last = p;
    if (mounted) setState(() {});
    if (!paused) {
      try {
        map.move(ll, 17);
      } catch (_) {}
    }
  }

  void finish() {
    sub?.cancel();
    timer?.cancel();
    final m = ScaffoldMessenger.of(context);
    if (km < 0.05) {
      m.showSnackBar(const SnackBar(content: Text('Run too short. Discarded.')));
    } else {
      Store.i.addRun({
        'id': startTime.millisecondsSinceEpoch.toString(),
        'date': startTime.toIso8601String(),
        'km': km,
        'secs': secs,
        'pts': pts.map((e) => [e.latitude, e.longitude]).toList(),
      });
      m.showSnackBar(const SnackBar(content: Text('Run saved.')));
    }
    Navigator.pop(context);
  }

  @override
  void dispose() {
    sub?.cancel();
    timer?.cancel();
    super.dispose();
  }

  Widget big(String v, String l) => Column(children: [
        Text(v, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold)),
        Text(l),
      ]);

  @override
  Widget build(BuildContext context) {
    final s = Store.i;
    if (error != null) {
      return Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
            ]),
          ),
        ),
      );
    }
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                Text(s.dist(km), style: const TextStyle(fontSize: 88, fontWeight: FontWeight.bold, height: 1)),
                Text(s.miles ? 'miles' : 'kilometres'),
                const SizedBox(height: 12),
                Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                  big(fmtT(secs), 'Time'),
                  big(fmtPace(secs, km), 'Pace /${s.u}'),
                  big('${(km * 62).round()}', 'Calories'),
                ]),
              ]),
            ),
            Expanded(
              child: FlutterMap(
                mapController: map,
                options: const MapOptions(initialCenter: LatLng(20.59, 78.96), initialZoom: 4),
                children: [
                  TileLayer(urlTemplate: kTiles, userAgentPackageName: 'com.runtrack.runtrack'),
                  PolylineLayer(polylines: [Polyline(points: pts, strokeWidth: 5, color: Colors.blue)]),
                  if (pts.isNotEmpty)
                    MarkerLayer(markers: [Marker(point: pts.last, width: 22, height: 22, child: const Icon(Icons.circle, color: Colors.green, size: 20))]),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 18)),
                    onPressed: () => setState(() => paused = !paused),
                    child: Text(paused ? 'Resume' : 'Pause'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: Colors.red, padding: const EdgeInsets.symmetric(vertical: 18)),
                    onPressed: finish,
                    child: const Text('Finish'),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
