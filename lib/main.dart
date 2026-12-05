import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

const kPkg = 'com.runtrack.runtrack';
const kMi = 0.621371;
const kBlue = Color(0xFF1A73E8);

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
        darkTheme: ThemeData(colorSchemeSeed: const Color(0xFF2540D9), brightness: Brightness.dark, useMaterial3: true),
        home: const Shell(),
      );
}

// ---------- Saved data ----------
class Store extends ChangeNotifier {
  static final Store i = Store._();
  Store._();
  late SharedPreferences p;
  List<Map<String, dynamic>> runs = [];
  double weeklyGoal = 20;
  bool miles = false, autoPause = true, voice = true, intOn = false;
  double targetPace = 0;
  int intWork = 60, intRest = 60;
  String name = '', username = 'runner', bio = '', loc = '', photo = '', joined = '';

  Future<void> load() async {
    p = await SharedPreferences.getInstance();
    runs = (jsonDecode(p.getString('runs') ?? '[]') as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    weeklyGoal = p.getDouble('goal') ?? 20;
    miles = p.getBool('miles') ?? false;
    autoPause = p.getBool('auto') ?? true;
    voice = p.getBool('voice') ?? true;
    targetPace = p.getDouble('tp') ?? 0;
    intOn = p.getBool('ion') ?? false;
    intWork = p.getInt('iw') ?? 60;
    intRest = p.getInt('ir') ?? 60;
    name = p.getString('name') ?? '';
    username = p.getString('user') ?? 'runner';
    bio = p.getString('bio') ?? '';
    loc = p.getString('loc') ?? '';
    photo = p.getString('photo') ?? '';
    final j = p.getString('joined');
    joined = j ?? DateTime.now().toIso8601String();
    if (j == null) p.setString('joined', joined);
  }

  void save() {
    p.setString('runs', jsonEncode(runs));
    p.setDouble('goal', weeklyGoal);
    p.setBool('miles', miles);
    p.setBool('auto', autoPause);
    p.setBool('voice', voice);
    p.setDouble('tp', targetPace);
    p.setBool('ion', intOn);
    p.setInt('iw', intWork);
    p.setInt('ir', intRest);
    p.setString('name', name);
    p.setString('user', username);
    p.setString('bio', bio);
    p.setString('loc', loc);
    p.setString('photo', photo);
    p.setString('joined', joined);
    notifyListeners();
  }

  void addRun(Map<String, dynamic> r) { runs.insert(0, r); save(); }
  void delRun(String id) { runs.removeWhere((r) => r['id'] == id); save(); }

  String get u => miles ? 'mi' : 'km';
  double conv(double km) => miles ? km * kMi : km;
  String dist(double km) => conv(km).toStringAsFixed(2);
  String dist0(double km) { final v = conv(km); return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1); }
  double kmOf(Map r) => (r['km'] as num).toDouble();
  int secsOf(Map r) => (r['secs'] as num).toInt();
  DateTime dateOf(Map r) => DateTime.parse(r['date'] as String);

  double get totalKm => runs.fold(0.0, (a, r) => a + kmOf(r));
  int get totalSecs => runs.fold(0, (a, r) => a + secsOf(r));
  double get longestKm => runs.fold(0.0, (a, r) => math.max(a, kmOf(r)));
  int? get bestPace {
    int? b;
    for (final r in runs) {
      if (kmOf(r) < 1) continue;
      final s = (secsOf(r) / conv(kmOf(r))).round();
      if (b == null || s < b) b = s;
    }
    return b;
  }

  int? bestKmSplit {
    int? b;
    for (final r in runs) {
      if (((r['su'] as String?) ?? 'km') != 'km') continue;
      for (final x in ((r['splits'] as List?) ?? [])) {
        final v = (x as num).toInt();
        if (b == null || v < b) b = v;
      }
    }
    return b;
  }

  int? bestFor(double km) {
    int? b;
    for (final r in runs) {
      if (kmOf(r) < km) continue;
      final v = (secsOf(r) / kmOf(r) * km).round();
      if (b == null || v < b) b = v;
    }
    return b;
  }

  int get bestStreak {
    final ds = runs.map((r) { final d = dateOf(r); return DateTime.utc(d.year, d.month, d.day); }).toSet().toList()..sort();
    int b = 0, c = 0;
    DateTime? pr;
    for (final d in ds) {
      c = (pr != null && d.difference(pr).inDays == 1) ? c + 1 : 1;
      if (c > b) b = c;
      pr = d;
    }
    return b;
  }

  List<double> get last7 {
    final n = DateTime.now();
    final t = DateTime(n.year, n.month, n.day);
    return List.generate(7, (i) {
      final d = t.subtract(Duration(days: 6 - i));
      return runs.where((r) { final x = dateOf(r); return x.year == d.year && x.month == d.month && x.day == d.day; }).fold(0.0, (a, r) => a + kmOf(r));
    });
  }

  double get weekKm {
    final n = DateTime.now();
    final mon = DateTime(n.year, n.month, n.day).subtract(Duration(days: n.weekday - 1));
    return runs.where((r) => dateOf(r).isAfter(mon)).fold(0.0, (a, r) => a + kmOf(r));
  }

  int get streak {
    final days = runs.map((r) { final d = dateOf(r); return DateTime(d.year, d.month, d.day); }).toSet();
    var d = DateTime.now();
    d = DateTime(d.year, d.month, d.day);
    if (!days.contains(d)) d = d.subtract(const Duration(days: 1));
    var c = 0;
    while (days.contains(d)) { c++; d = d.subtract(const Duration(days: 1)); }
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
String spoken(int s) {
  final m = s ~/ 60, x = s % 60;
  return '${m > 0 ? '$m minute${m == 1 ? '' : 's'} ' : ''}$x second${x == 1 ? '' : 's'}';
}

Widget weekBars(BuildContext c) {
  final v = Store.i.last7;
  final mx = math.max(1.0, v.reduce(math.max));
  final n = DateTime.now();
  const dn = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  return Row(
    children: List.generate(7, (i) {
      final d = n.subtract(Duration(days: 6 - i));
      return Expanded(
        child: Column(children: [
          SizedBox(
            height: 56,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 6),
                height: math.max(4.0, v[i] / mx * 56),
                decoration: BoxDecoration(color: v[i] > 0 ? Theme.of(c).colorScheme.primary : Theme.of(c).colorScheme.outlineVariant, borderRadius: BorderRadius.circular(4)),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(dn[d.weekday - 1], style: const TextStyle(fontSize: 11)),
        ]),
      );
    }),
  );
}

// ---------- Live GPS (shared by Home map and Run screen) ----------
class Gps {
  static final Gps i = Gps._();
  Gps._();
  final pos = ValueNotifier<Position?>(null);
  StreamSubscription<Position>? _s;

  Future<String?> start({bool run = false}) async {
    if (!await Geolocator.isLocationServiceEnabled()) return 'Turn on GPS (Location) and try again.';
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
      return 'Location permission needed. Allow it in Settings > Apps > RunTrack > Permissions.';
    }
    Geolocator.getLastKnownPosition().then((x) { if (x != null && pos.value == null) pos.value = x; });
    await _s?.cancel();
    _s = Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 1),
        foregroundNotificationConfig: run
            ? const ForegroundNotificationConfig(notificationTitle: 'RunTrack', notificationText: 'Tracking your run', enableWakeLock: true)
            : null,
      ),
    ).listen((x) => pos.value = x);
    return null;
  }

  void stop() { _s?.cancel(); _s = null; }
}

Widget tiles(BuildContext c, {bool sat = false}) {
  if (sat) {
    return TileLayer(urlTemplate: 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}', userAgentPackageName: kPkg);
  }
  final dark = Theme.of(c).brightness == Brightness.dark;
  return TileLayer(
    urlTemplate: 'https://{s}.basemaps.cartocdn.com/${dark ? 'dark_all' : 'rastertiles/voyager'}/{z}/{x}/{y}{r}.png',
    subdomains: const ['a', 'b', 'c', 'd'],
    retinaMode: RetinaMode.isHighDensity(c),
    userAgentPackageName: kPkg,
  );
}

Widget dot(double? heading) => Stack(alignment: Alignment.center, children: [
      Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(color: kBlue, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3), boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black38)]),
      ),
      if (heading != null)
        Transform.rotate(angle: heading * math.pi / 180, child: const Align(alignment: Alignment.topCenter, child: Icon(Icons.navigation, size: 16, color: kBlue))),
    ]);

// Google-Maps-style live map: blue dot, accuracy circle, direction arrow, follow + recenter, map/satellite
class LiveMap extends StatefulWidget {
  final List<LatLng> route;
  const LiveMap({super.key, this.route = const []});
  @override
  State<LiveMap> createState() => _LiveMapState();
}

class _LiveMapState extends State<LiveMap> {
  final mc = MapController();
  bool follow = true, sat = false, ready = false;

  @override
  void initState() { super.initState(); Gps.i.pos.addListener(onFix); }
  @override
  void dispose() { Gps.i.pos.removeListener(onFix); super.dispose(); }

  void onFix() {
    final p = Gps.i.pos.value;
    if (p != null && ready && follow) mc.move(LatLng(p.latitude, p.longitude), math.max(mc.camera.zoom, 17));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = Gps.i.pos.value;
    final me = p == null ? null : LatLng(p.latitude, p.longitude);
    final moving = p != null && p.speed > 0.8 && p.heading >= 0;
    return Stack(children: [
      FlutterMap(
        mapController: mc,
        options: MapOptions(
          initialCenter: me ?? const LatLng(20.59, 78.96),
          initialZoom: me == null ? 4 : 17,
          interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
          onMapReady: () { ready = true; if (me != null) mc.move(me, 17); },
          onPositionChanged: (cam, gesture) { if (gesture && follow) setState(() => follow = false); },
        ),
        children: [
          tiles(context, sat: sat),
          if (widget.route.length > 1)
            PolylineLayer(polylines: [Polyline(points: widget.route, strokeWidth: 6, color: const Color(0xFF2540D9), borderStrokeWidth: 2, borderColor: Colors.white)]),
          if (me != null)
            CircleLayer(circles: [CircleMarker(point: me, radius: p!.accuracy, useRadiusInMeter: true, color: Colors.blue.withOpacity(.15), borderColor: Colors.blue.withOpacity(.4), borderStrokeWidth: 1)]),
          if (me != null) MarkerLayer(markers: [Marker(point: me, width: 44, height: 44, child: dot(moving ? p!.heading : null))]),
        ],
      ),
      Positioned(
        right: 10,
        bottom: 10,
        child: Column(children: [
          FloatingActionButton.small(heroTag: null, onPressed: () => setState(() => sat = !sat), child: Icon(sat ? Icons.map : Icons.satellite_alt)),
          const SizedBox(height: 8),
          FloatingActionButton.small(
            heroTag: null,
            onPressed: () {
              setState(() => follow = true);
              if (me != null) mc.move(me, math.max(mc.camera.zoom, 17));
            },
            child: Icon(follow ? Icons.my_location : Icons.location_searching),
          ),
        ]),
      ),
      if (p == null) const Positioned.fill(child: Center(child: Chip(label: Text('Finding your location...')))),
      if (p != null)
        Positioned(left: 10, bottom: 10, child: Chip(visualDensity: VisualDensity.compact, label: Text('GPS ±${p.accuracy.round()} m', style: const TextStyle(fontSize: 12)))),
    ]);
  }
}

// ---------- Shell with bottom tabs ----------
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Store.i,
        builder: (context, _) => Scaffold(
          body: SafeArea(child: [HomePage(), HistoryPage(), StatsPage(), ProfilePage()][tab]),
          bottomNavigationBar: NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (i) => setState(() => tab = i),
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
              NavigationDestination(icon: Icon(Icons.history), label: 'History'),
              NavigationDestination(icon: Icon(Icons.insights_outlined), label: 'Stats'),
              NavigationDestination(icon: Icon(Icons.person_outline), label: 'Profile'),
            ],
          ),
        ),
      );
}

// ---------- Home ----------
Widget statCard(BuildContext c, String v, String l) => Expanded(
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

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String? err;
  String type = 'Run';
  double raceKm = 0;
  @override
  void initState() { super.initState(); begin(); }
  void begin() => Gps.i.start().then((e) { if (mounted) setState(() => err = e); });
  @override
  void dispose() { Gps.i.stop(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final s = Store.i;
    final prog = (s.weekKm / s.weeklyGoal).clamp(0.0, 1.0);
    final bp = s.bestPace;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('RunTrack', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
          Text('Streak: ${s.streak} ${s.streak == 1 ? 'day' : 'days'}'),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: SizedBox(
          height: 220,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: err == null
                ? const LiveMap()
                : Container(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    padding: const EdgeInsets.all(20),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(err!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton(onPressed: begin, child: const Text('Try again')),
                    ]),
                  ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: ['Run', 'Walk', 'Hike', 'Trail', 'Race']
                .map((t) => Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(t), selected: type == t, onSelected: (_) => setState(() { type = t; if (t == 'Race' && raceKm == 0) raceKm = 5; }))))
                .toList(),
          ),
        ),
      ),
      if (type == 'Race')
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: {'5K': 5.0, '10K': 10.0, 'Half': 21.0975, 'Marathon': 42.195}
                  .entries
                  .map((e) => Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(e.key), selected: raceKm == e.value, onSelected: (_) => setState(() => raceKm = e.value))))
                  .toList(),
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 6, 18, 4),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 18)),
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => RunPage(type: type, raceKm: type == 'Race' ? raceKm : 0)));
              if (mounted) begin();
            },
            child: const Text('Start run', style: TextStyle(fontSize: 18)),
          ),
        ),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(18, 4, 18, 18), children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  const Text('This week'),
                  Text('${s.dist(s.weekKm)} / ${s.dist0(s.weeklyGoal)} ${s.u}'),
                ]),
                const SizedBox(height: 10),
                LinearProgressIndicator(value: prog, minHeight: 8, borderRadius: BorderRadius.circular(8)),
                const SizedBox(height: 14),
                weekBars(context),
              ]),
            ),
          ),
          Row(children: [
            statCard(context, s.dist(s.totalKm), 'Total ${s.u}'),
            statCard(context, '${s.runs.length}', 'Runs'),
            statCard(context, fmtPace(s.totalSecs, s.totalKm), 'Avg pace'),
          ]),
          Row(children: [
            statCard(context, s.dist(s.longestKm), 'Longest run (${s.u})'),
            statCard(context, bp == null ? '--:--' : fmtT(bp), 'Best pace /${s.u}'),
          ]),
          const SizedBox(height: 12),
          Text('Recent runs', style: Theme.of(context).textTheme.titleMedium),
          if (s.runs.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No runs yet. Tap Start run.')),
          ...s.runs.take(3).map((r) => RunTile(r)),
        ]),
      ),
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
      subtitle: Text('${r['type'] ?? 'Run'} · ${fmtDate(s.dateOf(r))} · ${fmtT(s.secsOf(r))} · ${fmtPace(s.secsOf(r), s.kmOf(r))} /${s.u}'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(conte
