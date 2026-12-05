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

  int? get bestKmSplit {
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

  Map<String, dynamic>? bestRunFor(double km) {
    Map<String, dynamic>? best;
    int? b;
    for (final r in runs) {
      if (kmOf(r) < km) continue;
      final v = (secsOf(r) / kmOf(r) * km).round();
      if (b == null || v < b) { b = v; best = r; }
    }
    return best;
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
    return runs.where((r) => !dateOf(r).isBefore(mon)).fold(0.0, (a, r) => a + kmOf(r));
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

int parsePace(String t) {
  final x = t.trim();
  if (x.contains(':')) {
    final p = x.split(':');
    return (int.tryParse(p[0]) ?? 0) * 60 + (int.tryParse(p[1]) ?? 0);
  }
  return (int.tryParse(x) ?? 0) * 60;
}

Future<String?> ask(BuildContext c, String title, String init, {bool num = false, String? hint}) {
  final t = TextEditingController(text: init);
  return showDialog<String>(
    context: c,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: t,
        autofocus: true,
        keyboardType: num ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
        decoration: InputDecoration(hintText: hint),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(d, t.text), child: const Text('OK')),
      ],
    ),
  );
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
          body: SafeArea(child: [HomePage(), HistoryPage(), CalendarPage(), StatsPage(), ProfilePage()][tab]),
          bottomNavigationBar: NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (i) => setState(() => tab = i),
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
              NavigationDestination(icon: Icon(Icons.history), label: 'History'),
              NavigationDestination(icon: Icon(Icons.calendar_month_outlined), label: 'Calendar'),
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
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RunDetailPage(r))),
    );
  }
}

// ---------- History ----------
class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = Store.i;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
        child: Text('History', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Text('${s.runs.length} activities · ${s.dist(s.totalKm)} ${s.u} · ${fmtT(s.totalSecs)}'),
      ),
      const SizedBox(height: 6),
      Expanded(
        child: s.runs.isEmpty
            ? const Center(child: Text('No runs yet.'))
            : ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                itemCount: s.runs.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) => RunTile(s.runs[i]),
              ),
      ),
    ]);
  }
}

// ---------- Run details ----------
class RunDetailPage extends StatelessWidget {
  final Map<String, dynamic> r;
  const RunDetailPage(this.r, {super.key});

  @override
  Widget build(BuildContext context) {
    final s = Store.i;
    final pts = ((r['route'] as List?) ?? [])
        .map((e) => LatLng((e[0] as num).toDouble(), (e[1] as num).toDouble()))
        .toList();
    final splits = ((r['splits'] as List?) ?? []).map((e) => (e as num).toInt()).toList();
    final su = (r['su'] as String?) ?? 'km';
    final km = s.kmOf(r), secs = s.secsOf(r);
    final fastest = splits.isEmpty ? null : splits.reduce(math.min);
    return Scaffold(
      appBar: AppBar(
        title: Text('${r['type'] ?? 'Run'} · ${fmtDate(s.dateOf(r))}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: () => Share.share('I did a ${r['type'] ?? 'run'}: ${s.dist(km)} ${s.u} in ${fmtT(secs)} (${fmtPace(secs, km)} /${s.u}) with RunTrack!'),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (d) => AlertDialog(
                  title: const Text('Delete this run?'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
                  ],
                ),
              );
              if (ok == true) {
                s.delRun(r['id'] as String);
                if (context.mounted) Navigator.pop(context);
              }
            },
          ),
        ],
      ),
      body: ListView(children: [
        if (pts.length > 1)
          SizedBox(
            height: 260,
            child: FlutterMap(
              options: MapOptions(
                initialCameraFit: CameraFit.coordinates(coordinates: pts, padding: const EdgeInsets.all(36)),
                interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
              ),
              children: [
                tiles(context),
                PolylineLayer(polylines: [Polyline(points: pts, strokeWidth: 5, color: const Color(0xFF2540D9), borderStrokeWidth: 2, borderColor: Colors.white)]),
                MarkerLayer(markers: [
                  Marker(point: pts.first, width: 20, height: 20, child: const Icon(Icons.circle, color: Colors.green, size: 18)),
                  Marker(point: pts.last, width: 20, height: 20, child: const Icon(Icons.circle, color: Colors.red, size: 18)),
                ]),
              ],
            ),
          )
        else
          const Padding(padding: EdgeInsets.all(18), child: Text('No route saved for this run.')),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            statCard(context, s.dist(km), 'Distance (${s.u})'),
            statCard(context, fmtT(secs), 'Time'),
            statCard(context, fmtPace(secs, km), 'Pace /${s.u}'),
          ]),
        ),
        if (pts.length > 1)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: OutlinedButton.icon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ReplayPage(r))),
              icon: const Icon(Icons.play_arrow),
              label: const Text('Route replay'),
            ),
          ),
        if (splits.length > 1) ...[
          Padding(padding: const EdgeInsets.fromLTRB(18, 14, 18, 8), child: Text('Pace graph', style: Theme.of(context).textTheme.titleMedium)),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: PaceGraph(splits)),
        ],
        if (splits.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.fromLTRB(18, 14, 18, 4), child: Text('Splits', style: Theme.of(context).textTheme.titleMedium)),
          ...List.generate(
            splits.length,
            (i) => ListTile(
              dense: true,
              title: Text('$su ${i + 1}'),
              trailing: Text(fmtT(splits[i]), style: TextStyle(fontWeight: splits[i] == fastest ? FontWeight.bold : FontWeight.normal, color: splits[i] == fastest ? Colors.green : null)),
            ),
          ),
        ],
        const SizedBox(height: 20),
      ]),
    );
  }
}

// ---------- Run screen ----------
class RunPage extends StatefulWidget {
  final String type;
  final double raceKm;
  const RunPage({super.key, required this.type, this.raceKm = 0});
  @override
  State<RunPage> createState() => _RunPageState();
}

class _RunPageState extends State<RunPage> {
  final s = Store.i;
  final tts = FlutterTts();
  String status = 'idle'; // idle, running, paused
  bool autoPaused = false, raceDone = false;
  int secs = 0, lastSplitSecs = 0, lastPhase = -1;
  double km = 0;
  final route = <LatLng>[];
  final splits = <int>[];
  String su = 'km';
  Timer? timer;
  DateTime lastMove = DateTime.now();
  DateTime startedAt = DateTime.now();
  Position? lastPos;
  String? err;

  @override
  void initState() {
    super.initState();
    su = s.u;
    Gps.i.pos.addListener(onFix);
    Gps.i.start().then((e) { if (mounted && e != null) setState(() => err = e); });
  }

  @override
  void dispose() {
    timer?.cancel();
    Gps.i.pos.removeListener(onFix);
    Gps.i.stop();
    tts.stop();
    super.dispose();
  }

  void say(String t) { if (s.voice) tts.speak(t); }

  Future<void> start() async {
    final e = await Gps.i.start(run: true);
    if (e != null) { setState(() => err = e); return; }
    startedAt = DateTime.now();
    lastMove = DateTime.now();
    lastPos = null;
    timer = Timer.periodic(const Duration(seconds: 1), tick);
    setState(() { err = null; status = 'running'; });
    say('${widget.type} started');
  }

  void pause() { setState(() => status = 'paused'); say('Paused'); }

  void resume() {
    lastPos = null;
    lastMove = DateTime.now();
    setState(() { autoPaused = false; status = 'running'; });
    say('Resumed');
  }

  void tick(Timer t) {
    if (status != 'running' || !mounted) return;
    if (s.autoPause && !autoPaused && DateTime.now().difference(lastMove).inSeconds > 8) {
      autoPaused = true;
      say('Auto paused');
    }
    if (!autoPaused) {
      secs++;
      checkInterval();
    }
    setState(() {});
  }

  void checkInterval() {
    if (!s.intOn) return;
    final cyc = s.intWork + s.intRest;
    if (cyc <= 0 || s.intWork <= 0) return;
    final inCyc = secs % cyc;
    final ph = inCyc < s.intWork ? 0 : 1;
    final idx = (secs ~/ cyc) * 2 + ph;
    if (idx != lastPhase) {
      lastPhase = idx;
      say(ph == 0 ? 'Run' : 'Rest');
    }
  }

  void onFix() {
    final p = Gps.i.pos.value;
    if (p == null || !mounted) return;
    if (status == 'running' && p.accuracy <= 25) {
      if (p.speed > 0.8) {
        lastMove = DateTime.now();
        if (autoPaused) { autoPaused = false; say('Resumed'); }
      }
      if (!autoPaused) {
        if (lastPos == null) {
          lastPos = p;
          route.add(LatLng(p.latitude, p.longitude));
        } else {
          final d = Geolocator.distanceBetween(lastPos!.latitude, lastPos!.longitude, p.latitude, p.longitude);
          if (d >= 100) {
            lastPos = p;
          } else if (d >= 3) {
            km += d / 1000;
            route.add(LatLng(p.latitude, p.longitude));
            lastPos = p;
            checkSplit();
            checkRace();
          }
        }
      }
    }
    setState(() {});
  }

  void checkSplit() {
    while (s.conv(km) >= splits.length + 1) {
      final n = splits.length + 1;
      final t = secs - lastSplitSecs;
      lastSplitSecs = secs;
      splits.add(t);
      final unit = s.miles ? 'mile' : 'kilometer';
      var msg = '${unit[0].toUpperCase()}${unit.substring(1)} $n done. Total time ${spoken(secs)}. Last $unit ${spoken(t)}.';
      if (s.targetPace > 0) {
        final d = t - s.targetPace.round();
        if (d != 0) msg += ' ${d.abs()} seconds ${d > 0 ? 'slower' : 'faster'} than target pace.';
      }
      say(msg);
    }
  }

  void checkRace() {
    if (widget.raceKm > 0 && !raceDone && km >= widget.raceKm) {
      raceDone = true;
      say('Race distance complete. Your time is ${spoken(secs)}.');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Race distance reached in ${fmtT(secs)}. Tap Finish to save.')));
      }
    }
  }

  List<List<double>> thinRoute() {
    final step = math.max(1, (route.length / 500).ceil());
    final out = <List<double>>[];
    for (var i = 0; i < route.length; i += step) {
      out.add([double.parse(route[i].latitude.toStringAsFixed(5)), double.parse(route[i].longitude.toStringAsFixed(5))]);
    }
    if (route.isNotEmpty && (route.length - 1) % step != 0) {
      out.add([double.parse(route.last.latitude.toStringAsFixed(5)), double.parse(route.last.longitude.toStringAsFixed(5))]);
    }
    return out;
  }

  Future<void> finish() async {
    if (status == 'idle') { Navigator.pop(context); return; }
    final wasRunning = status == 'running';
    setState(() => status = 'paused');
    final a = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (d) => AlertDialog(
        title: const Text('Finish activity?'),
        content: Text('${s.dist(km)} ${s.u} in ${fmtT(secs)}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, 'resume'), child: const Text('Resume')),
          TextButton(onPressed: () => Navigator.pop(d, 'discard'), child: const Text('Discard')),
          FilledButton(onPressed: () => Navigator.pop(d, 'save'), child: const Text('Save')),
        ],
      ),
    );
    if (!mounted) return;
    if (a == 'save') {
      if (km >= 0.01) {
        final msgr = ScaffoldMessenger.of(context);
        const dists = {'1K': 1.0, '5K': 5.0, '10K': 10.0, 'Half marathon': 21.0975, 'Marathon': 42.195};
        final before = {for (final e in dists.entries) e.key: s.bestFor(e.value)};
        s.addRun({
          'id': DateTime.now().microsecondsSinceEpoch.toString(),
          'date': startedAt.toIso8601String(),
          'km': km,
          'secs': secs,
          'type': widget.type,
          'su': su,
          'splits': splits,
          'route': thinRoute(),
        });
        final prs = <String>[
          for (final e in dists.entries)
            if (km >= e.value && (before[e.key] == null || s.bestFor(e.value)! < before[e.key]!)) e.key
        ];
        if (prs.isNotEmpty) {
          say('New personal record!');
          msgr.showSnackBar(SnackBar(content: Text('New PR: ${prs.join(', ')}')));
        } else {
          say('Activity saved');
        }
      }
      timer?.cancel();
      Navigator.pop(context);
    } else if (a == 'discard') {
      timer?.cancel();
      Navigator.pop(context);
    } else {
      if (wasRunning) { resume(); } else { setState(() => status = 'paused'); }
    }
  }

  Widget metric(String v, String l) => Expanded(
        child: Column(children: [
          Text(v, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
          Text(l, style: const TextStyle(fontSize: 12)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final idle = status == 'idle';
    final p = Gps.i.pos.value;
    final cur = (p != null && p.speed > 0.5) ? (1000 / p.speed / (s.miles ? kMi : 1)).round() : 0;
    final cyc = s.intWork + s.intRest;
    String phaseText = '';
    if (s.intOn && !idle && cyc > 0 && s.intWork > 0) {
      final inCyc = secs % cyc;
      final work = inCyc < s.intWork;
      final left = work ? s.intWork - inCyc : cyc - inCyc;
      phaseText = '${work ? 'RUN' : 'REST'}  ${fmtT(left)}';
    }
    final title = widget.type + (widget.raceKm > 0 ? ' · ${s.dist(widget.raceKm)} ${s.u}' : '');
    return PopScope(
      canPop: idle,
      onPopInvokedWithResult: (didPop, _) { if (!didPop) finish(); },
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SafeArea(
          child: Column(children: [
            Expanded(flex: 4, child: LiveMap(route: route)),
            Expanded(
              flex: 5,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                child: Column(children: [
                  Text(fmtT(secs), style: const TextStyle(fontSize: 54, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Row(children: [
                    metric(s.dist(km), 'Distance (${s.u})'),
                    metric(fmtPace(secs, km), 'Avg pace /${s.u}'),
                    metric(cur == 0 ? '--:--' : fmtT(cur), 'Current /${s.u}'),
                  ]),
                  if (s.targetPace > 0)
                    Padding(padding: const EdgeInsets.only(top: 8), child: Text('Target pace ${fmtT(s.targetPace.round())} /${s.u}')),
                  if (phaseText.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Chip(label: Text(phaseText, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
                    ),
                  if (widget.raceKm > 0) ...[
                    const SizedBox(height: 10),
                    LinearProgressIndicator(value: (km / widget.raceKm).clamp(0.0, 1.0), minHeight: 8, borderRadius: BorderRadius.circular(8)),
                    if (km > 0.1 && !raceDone)
                      Padding(padding: const EdgeInsets.only(top: 6), child: Text('Predicted finish: ${fmtT((secs / km * widget.raceKm).round())}')),
                  ],
                  if (autoPaused && status == 'running')
                    const Padding(padding: EdgeInsets.only(top: 10), child: Chip(label: Text('Auto paused'))),
                  if (err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(err!, textAlign: TextAlign.center)),
                  const SizedBox(height: 14),
                  if (idle)
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 18)),
                        onPressed: start,
                        child: const Text('Start', style: TextStyle(fontSize: 20)),
                      ),
                    )
                  else
                    Row(children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 18)),
                          onPressed: status == 'running' ? pause : resume,
                          child: Text(status == 'running' ? 'Pause' : 'Resume', style: const TextStyle(fontSize: 18)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 18), backgroundColor: Colors.red),
                          onPressed: finish,
                          child: const Text('Finish', style: TextStyle(fontSize: 18)),
                        ),
                      ),
                    ]),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// ---------- Stats ----------
class StatsPage extends StatelessWidget {
  const StatsPage({super.key});

  Widget row(String label, String value) => ListTile(dense: true, title: Text(label), trailing: Text(value, style: const TextStyle(fontWeight: FontWeight.bold)));

  @override
  Widget build(BuildContext context) {
    final s = Store.i;
    String t(int? v) => v == null ? '--:--' : fmtT(v);
    final bp = s.bestPace;
    return ListView(padding: const EdgeInsets.all(18), children: [
      Text('Stats', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        ActionChip(avatar: const Icon(Icons.bar_chart, size: 18), label: const Text('Yearly'), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const YearPage()))),
        ActionChip(avatar: const Icon(Icons.emoji_events_outlined, size: 18), label: const Text('Records'), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PersonalRecordsPage()))),
        ActionChip(avatar: const Icon(Icons.military_tech, size: 18), label: const Text('Achievements'), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AchievementsPage()))),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        statCard(context, s.dist(s.totalKm), 'Total ${s.u}'),
        statCard(context, fmtT(s.totalSecs), 'Total time'),
      ]),
      Row(children: [
        statCard(context, '${s.runs.length}', 'Activities'),
        statCard(context, '${s.bestStreak}', 'Best streak (days)'),
      ]),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Last 7 days'),
            const SizedBox(height: 10),
            weekBars(context),
          ]),
        ),
      ),
      Card(
        child: Column(children: [
          const ListTile(title: Text('Personal bests', style: TextStyle(fontWeight: FontWeight.bold))),
          row('Longest run (${s.u})', s.dist(s.longestKm)),
          row('Best pace /${s.u}', bp == null ? '--:--' : fmtT(bp)),
          row('Best 1 km split', t(s.bestKmSplit)),
          row('Fastest 1K', t(s.bestFor(1))),
          row('Fastest 5K', t(s.bestFor(5))),
          row('Fastest 10K', t(s.bestFor(10))),
          row('Fastest half marathon', t(s.bestFor(21.0975))),
          row('Fastest marathon', t(s.bestFor(42.195))),
        ]),
      ),
      const Padding(
        padding: EdgeInsets.all(8),
        child: Text('Fastest times are estimated from the average pace of runs at least that long.', style: TextStyle(fontSize: 12)),
      ),
    ]);
  }
}

const kMonths = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

// ---------- Profile ----------
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  Future<void> pickPhoto() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 400, imageQuality: 70);
    if (x == null) return;
    final bytes = await x.readAsBytes();
    Store.i.photo = base64Encode(bytes);
    Store.i.save();
  }

  Future<void> editProfile(BuildContext context) async {
    final s = Store.i;
    final n = TextEditingController(text: s.name);
    final u = TextEditingController(text: s.username);
    final b = TextEditingController(text: s.bio);
    final l = TextEditingController(text: s.loc);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Edit profile'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: n, decoration: const InputDecoration(labelText: 'Full name')),
            TextField(controller: u, decoration: const InputDecoration(labelText: 'Username')),
            TextField(controller: b, maxLines: 3, decoration: const InputDecoration(labelText: 'Bio / About me')),
            TextField(controller: l, decoration: const InputDecoration(labelText: 'Location (optional)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok == true) {
      s.name = n.text.trim();
      s.username = u.text.trim().isEmpty ? 'runner' : u.text.trim();
      s.bio = b.text.trim();
      s.loc = l.text.trim();
      s.save();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Store.i;
    ImageProvider? img;
    if (s.photo.isNotEmpty) {
      try { img = MemoryImage(base64Decode(s.photo)); } catch (_) { img = null; }
    }
    final ach = achievements();
    final done = ach.where((a) => a.done).length;
    return ListView(padding: const EdgeInsets.all(18), children: [
      Align(
        alignment: Alignment.centerRight,
        child: IconButton(
          icon: const Icon(Icons.settings),
          tooltip: 'Settings',
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsPage())),
        ),
      ),
      Center(
        child: GestureDetector(
          onTap: pickPhoto,
          child: CircleAvatar(
            radius: 52,
            backgroundImage: img,
            child: img == null ? const Icon(Icons.add_a_photo, size: 32) : null,
          ),
        ),
      ),
      const SizedBox(height: 12),
      Center(child: Text(s.name.isEmpty ? 'Runner' : s.name, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold))),
      Center(child: Text('@${s.username}')),
      if (s.bio.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Center(child: Text(s.bio, textAlign: TextAlign.center))),
      if (s.loc.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(Icons.location_on_outlined, size: 16), const SizedBox(width: 4), Text(s.loc)]),
        ),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Center(child: Text('Joined ${fmtDate(DateTime.parse(s.joined))}', style: const TextStyle(fontSize: 12))),
      ),
      const SizedBox(height: 10),
      Center(child: FilledButton.tonal(onPressed: () => editProfile(context), child: const Text('Edit Profile'))),
      const SizedBox(height: 12),
      Row(children: [
        statCard(context, '${s.runs.length}', 'Activities'),
        statCard(context, s.dist(s.totalKm), 'Total ${s.u}'),
        statCard(context, '${s.streak}', 'Day streak'),
      ]),
      Card(
        child: Column(children: [
          ListTile(
            leading: const Icon(Icons.military_tech),
            title: const Text('Achievements'),
            trailing: Text('$done / ${ach.length}'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AchievementsPage())),
          ),
          ListTile(
            leading: const Icon(Icons.emoji_events_outlined),
            title: const Text('Personal records'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PersonalRecordsPage())),
          ),
          ListTile(
            leading: const Icon(Icons.bar_chart),
            title: const Text('Yearly statistics'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const YearPage())),
          ),
        ]),
      ),
    ]);
  }
}

// ---------- Settings ----------
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Store.i,
        builder: (context, _) {
          final s = Store.i;
          return Scaffold(
            appBar: AppBar(title: const Text('Settings')),
            body: ListView(children: [
              SwitchListTile(title: const Text('Use miles'), value: s.miles, onChanged: (v) { s.miles = v; s.save(); }),
              SwitchListTile(title: const Text('Auto-pause'), value: s.autoPause, onChanged: (v) { s.autoPause = v; s.save(); }),
              SwitchListTile(title: const Text('Voice announcements'), value: s.voice, onChanged: (v) { s.voice = v; s.save(); }),
              ListTile(
                title: const Text('Weekly goal'),
                trailing: Text('${s.dist0(s.weeklyGoal)} ${s.u}'),
                onTap: () async {
                  final v = await ask(context, 'Weekly goal (${s.u})', s.dist0(s.weeklyGoal), num: true);
                  final x = double.tryParse(v ?? '');
                  if (x != null && x > 0) { s.weeklyGoal = s.miles ? x / kMi : x; s.save(); }
                },
              ),
              ListTile(
                title: const Text('Target pace'),
                subtitle: const Text('Voice tells you if you are ahead or behind. 0 = off'),
                trailing: Text(s.targetPace == 0 ? 'Off' : '${fmtT(s.targetPace.round())} /${s.u}'),
                onTap: () async {
                  final v = await ask(context, 'Target pace per ${s.u} (mm:ss)', s.targetPace == 0 ? '' : fmtT(s.targetPace.round()), hint: 'e.g. 5:30');
                  if (v != null) { s.targetPace = parsePace(v).toDouble(); s.save(); }
                },
              ),
              SwitchListTile(title: const Text('Interval training'), subtitle: const Text('Run / rest voice cues'), value: s.intOn, onChanged: (v) { s.intOn = v; s.save(); }),
              if (s.intOn) ...[
                ListTile(
                  title: const Text('Run time (seconds)'),
                  trailing: Text('${s.intWork}'),
                  onTap: () async {
                    final x = int.tryParse(await ask(context, 'Run seconds', '${s.intWork}', num: true) ?? '');
                    if (x != null && x > 0) { s.intWork = x; s.save(); }
                  },
                ),
                ListTile(
                  title: const Text('Rest time (seconds)'),
                  trailing: Text('${s.intRest}'),
                  onTap: () async {
                    final x = int.tryParse(await ask(context, 'Rest seconds', '${s.intRest}', num: true) ?? '');
                    if (x != null && x > 0) { s.intRest = x; s.save(); }
                  },
                ),
              ],
            ]),
          );
        },
      );
}

// ---------- Pace graph ----------
class PaceGraph extends StatelessWidget {
  final List<int> splits;
  const PaceGraph(this.splits, {super.key});
  @override
  Widget build(BuildContext context) {
    final fast = splits.reduce(math.min), slow = splits.reduce(math.max);
    final c = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: 110,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: List.generate(splits.length, (i) {
            final f = slow == fast ? 1.0 : 1 - (splits[i] - fast) / (slow - fast) * 0.7;
            return Expanded(
              child: Tooltip(
                message: fmtT(splits[i]),
                child: Container(
                  margin: EdgeInsets.symmetric(horizontal: splits.length > 25 ? 0.5 : 2),
                  height: 110 * f,
                  decoration: BoxDecoration(color: splits[i] == fast ? Colors.green : c.primary, borderRadius: BorderRadius.circular(3)),
                ),
              ),
            );
          }),
        ),
      ),
      const SizedBox(height: 4),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('Fastest ${fmtT(fast)}', style: const TextStyle(fontSize: 12)),
        Text('Slowest ${fmtT(slow)}', style: const TextStyle(fontSize: 12)),
      ]),
      const Text('Taller bar = faster split', style: TextStyle(fontSize: 11)),
    ]);
  }
}

// ---------- Personal records ----------
class PersonalRecordsPage extends StatelessWidget {
  const PersonalRecordsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = Store.i;
    Widget rec(String label, String value, Map<String, dynamic>? run) => ListTile(
          leading: const Icon(Icons.emoji_events_outlined),
          title: Text(label),
          subtitle: run == null ? null : Text(fmtDate(s.dateOf(run))),
          trailing: Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          onTap: run == null ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => RunDetailPage(run))),
        );
    const dists = {'Fastest 1K': 1.0, 'Fastest 5K': 5.0, 'Fastest 10K': 10.0, 'Fastest half marathon': 21.0975, 'Fastest marathon': 42.195};
    final longest = s.runs.isEmpty ? null : s.runs.reduce((a, b) => s.kmOf(a) >= s.kmOf(b) ? a : b);
    final bp = s.bestPace, bs = s.bestKmSplit;
    return Scaffold(
      appBar: AppBar(title: const Text('Personal records')),
      body: ListView(children: [
        for (final e in dists.entries)
          rec(e.key, s.bestFor(e.value) == null ? '--:--' : fmtT(s.bestFor(e.value)!), s.bestRunFor(e.value)),
        rec('Longest run', longest == null ? '--' : '${s.dist(s.kmOf(longest))} ${s.u}', longest),
        rec('Best pace /${s.u}', bp == null ? '--:--' : fmtT(bp), null),
        rec('Best 1 km split', bs == null ? '--:--' : fmtT(bs), null),
        rec('Best streak', '${s.bestStreak} days', null),
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Fastest times are estimated from the average pace of a run that was at least that long.', style: TextStyle(fontSize: 12)),
        ),
      ]),
    );
  }
}

// ---------- Achievements ----------
class Ach {
  final String title, desc;
  final IconData icon;
  final bool done;
  final double prog;
  Ach(this.title, this.desc, this.icon, this.done, this.prog);
}

double maxWeekKm() {
  final s = Store.i;
  final m = <String, double>{};
  for (final r in s.runs) {
    final d = s.dateOf(r);
    final mon = DateTime(d.year, d.month, d.day).subtract(Duration(days: d.weekday - 1));
    final k = '${mon.year}-${mon.month}-${mon.day}';
    m[k] = (m[k] ?? 0) + s.kmOf(r);
  }
  return m.values.fold(0.0, (a, b) => math.max(a, b));
}

List<Ach> achievements() {
  final s = Store.i;
  Ach a(String t, String d, IconData i, double cur, double goal) => Ach(t, d, i, cur >= goal, (cur / goal).clamp(0.0, 1.0));
  final n = s.runs.length.toDouble();
  final b5 = s.bestFor(5);
  return [
    a('First steps', 'Finish your first activity', Icons.directions_run, n, 1),
    a('Getting going', 'Finish 10 activities', Icons.local_fire_department, n, 10),
    a('Regular', 'Finish 50 activities', Icons.military_tech, n, 50),
    a('Centurion', 'Finish 100 activities', Icons.emoji_events, n, 100),
    a('5K finisher', 'Cover 5 km in one activity', Icons.flag, s.longestKm, 5),
    a('10K finisher', 'Cover 10 km in one activity', Icons.flag, s.longestKm, 10),
    a('Half marathon', 'Cover 21.1 km in one activity', Icons.terrain, s.longestKm, 21.0975),
    a('Marathon', 'Cover 42.2 km in one activity', Icons.star, s.longestKm, 42.195),
    a('100 km club', 'Total 100 km', Icons.map, s.totalKm, 100),
    a('500 km club', 'Total 500 km', Icons.map, s.totalKm, 500),
    a('1000 km club', 'Total 1000 km', Icons.map, s.totalKm, 1000),
    a('3-day streak', 'Be active 3 days in a row', Icons.whatshot, s.bestStreak.toDouble(), 3),
    a('7-day streak', 'Be active 7 days in a row', Icons.whatshot, s.bestStreak.toDouble(), 7),
    a('30-day streak', 'Be active 30 days in a row', Icons.whatshot, s.bestStreak.toDouble(), 30),
    a('Goal crusher', 'Reach your weekly goal in a week', Icons.bolt, maxWeekKm(), s.weeklyGoal),
    a('Sub-30 5K', 'Run 5K in under 30 minutes (estimated)', Icons.speed, b5 == null ? 0 : 1800 / b5, 1),
  ];
}

class AchievementsPage extends StatelessWidget {
  const AchievementsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final list = achievements();
    final done = list.where((a) => a.done).length;
    final c = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text('Achievements ($done/${list.length})')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: list
            .map((a) => Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: a.done ? c.primary : c.surfaceContainerHighest,
                      child: Icon(a.icon, color: a.done ? c.onPrimary : c.outline),
                    ),
                    title: Text(a.title, style: TextStyle(fontWeight: FontWeight.bold, color: a.done ? null : c.outline)),
                    subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(a.desc),
                      if (!a.done) Padding(padding: const EdgeInsets.only(top: 6), child: LinearProgressIndicator(value: a.prog, minHeight: 6, borderRadius: BorderRadius.circular(6))),
                    ]),
                    trailing: a.done ? const Icon(Icons.check_circle, color: Colors.green) : Text('${(a.prog * 100).round()}%'),
                  ),
                ))
            .toList(),
      ),
    );
  }
}

// ---------- Running calendar ----------
class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});
  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late DateTime month;
  DateTime? sel;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    month = DateTime(n.year, n.month);
    sel = DateTime(n.year, n.month, n.day);
  }

  List<Map<String, dynamic>> runsOn(DateTime d) => Store.i.runs.where((r) {
        final x = Store.i.dateOf(r);
        return x.year == d.year && x.month == d.month && x.day == d.day;
      }).toList();

  @override
  Widget build(BuildContext context) {
    final s = Store.i;
    final c = Theme.of(context).colorScheme;
    final days = DateTime(month.year, month.month + 1, 0).day;
    final lead = DateTime(month.year, month.month, 1).weekday - 1;
    final monthRuns = s.runs.where((r) { final x = s.dateOf(r); return x.year == month.year && x.month == month.month; }).toList();
    final monthKm = monthRuns.fold(0.0, (a, r) => a + s.kmOf(r));
    final today = DateTime.now();

    Widget cell(int d) {
      final date = DateTime(month.year, month.month, d);
      final has = runsOn(date).isNotEmpty;
      final isSel = sel == date;
      final isToday = date.year == today.year && date.month == today.month && date.day == today.day;
      return InkWell(
        customBorder: const CircleBorder(),
        onTap: () => setState(() => sel = date),
        child: Container(
          margin: const EdgeInsets.all(3),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: has ? c.primary : null,
            shape: BoxShape.circle,
            border: isSel ? Border.all(color: c.tertiary, width: 2) : (isToday ? Border.all(color: c.outline) : null),
          ),
          child: Text('$d', style: TextStyle(color: has ? c.onPrimary : null)),
        ),
      );
    }

    final selRuns = sel == null ? <Map<String, dynamic>>[] : runsOn(sel!);
    return ListView(padding: const EdgeInsets.all(18), children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => month = DateTime(month.year, month.month - 1))),
        Text('${kMonths[month.month - 1]} ${month.year}', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
        IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => month = DateTime(month.year, month.month + 1))),
      ]),
      Center(child: Text('${monthRuns.length} activities · ${s.dist(monthKm)} ${s.u}')),
      const SizedBox(height: 10),
      Row(children: ['M', 'T', 'W', 'T', 'F', 'S', 'S'].map((x) => Expanded(child: Center(child: Text(x, style: const TextStyle(fontWeight: FontWeight.bold))))).toList()),
      GridView.count(
        crossAxisCount: 7,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          for (var i = 0; i < lead; i++) const SizedBox(),
          for (var d = 1; d <= days; d++) cell(d),
        ],
      ),
      const Divider(height: 24),
      if (sel != null) Text(fmtDate(sel!), style: Theme.of(context).textTheme.titleMedium),
      if (selRuns.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('No activity on this day.')),
      ...selRuns.map((r) => RunTile(r)),
    ]);
  }
}

// ---------- Yearly statistics ----------
class YearPage extends StatefulWidget {
  const YearPage({super.key});
  @override
  State<YearPage> createState() => _YearPageState();
}

class _YearPageState extends State<YearPage> {
  int year = DateTime.now().year;
  @override
  Widget build(BuildContext context) {
    final s = Store.i;
    final rs = s.runs.where((r) => s.dateOf(r).year == year).toList();
    final km = rs.fold(0.0, (a, r) => a + s.kmOf(r));
    final secs = rs.fold(0, (a, r) => a + s.secsOf(r));
    final longest = rs.fold(0.0, (a, r) => math.max(a, s.kmOf(r)));
    final months = List.generate(12, (m) => rs.where((r) => s.dateOf(r).month == m + 1).fold(0.0, (a, r) => a + s.kmOf(r)));
    final active = rs.map((r) { final d = s.dateOf(r); return d.month * 100 + d.day; }).toSet().length;
    final mx = months.reduce(math.max);
    const letters = ['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];
    return Scaffold(
      appBar: AppBar(title: const Text('Yearly statistics')),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => year--)),
          Text('$year', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
          IconButton(icon: const Icon(Icons.chevron_right), onPressed: year >= DateTime.now().year ? null : () => setState(() => year++)),
        ]),
        Row(children: [
          statCard(context, s.dist(km), 'Total ${s.u}'),
          statCard(context, '${rs.length}', 'Activities'),
        ]),
        Row(children: [
          statCard(context, fmtT(secs), 'Total time'),
          statCard(context, fmtPace(secs, km), 'Avg pace /${s.u}'),
        ]),
        Row(children: [
          statCard(context, s.dist(longest), 'Longest (${s.u})'),
          statCard(context, '$active', 'Active days'),
        ]),
        const SizedBox(height: 8),
        Text('Distance per month (${s.u})', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        SizedBox(
          height: 150,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(12, (i) {
              final v = months[i];
              return Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Text(v > 0 ? s.conv(v).toStringAsFixed(0) : '', style: const TextStyle(fontSize: 9)),
                  const SizedBox(height: 2),
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    height: mx == 0 ? 4 : math.max(4.0, v / mx * 100),
                    decoration: BoxDecoration(color: v > 0 ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.outlineVariant, borderRadius: BorderRadius.circular(3)),
                  ),
                  const SizedBox(height: 2),
                  Text(letters[i], style: const TextStyle(fontSize: 11)),
                ]),
              );
            }),
          ),
        ),
        if (mx > 0) Padding(padding: const EdgeInsets.only(top: 12), child: Text('Best month: ${kMonths[months.indexOf(mx)]} (${s.dist(mx)} ${s.u})')),
      ]),
    );
  }
}

// ---------- Route replay ----------
class ReplayPage extends StatefulWidget {
  final Map<String, dynamic> r;
  const ReplayPage(this.r, {super.key});
  @override
  State<ReplayPage> createState() => _ReplayPageState();
}

class _ReplayPageState extends State<ReplayPage> {
  late final List<LatLng> pts;
  double pos = 0, speed = 1;
  bool playing = false;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    pts = ((widget.r['route'] as List?) ?? []).map((e) => LatLng((e[0] as num).toDouble(), (e[1] as num).toDouble())).toList();
  }

  @override
  void dispose() { timer?.cancel(); super.dispose(); }

  void toggle() {
    if (playing) {
      timer?.cancel();
      setState(() => playing = false);
      return;
    }
    if (pos >= pts.length - 1) pos = 0;
    setState(() => playing = true);
    timer = Timer.periodic(const Duration(milliseconds: 50), (t) {
      pos += (pts.length - 1) / 400 * speed;
      if (pos >= pts.length - 1) {
        pos = (pts.length - 1).toDouble();
        t.cancel();
        playing = false;
      }
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = Store.i;
    if (pts.length < 2) return Scaffold(appBar: AppBar(title: const Text('Route replay')), body: const Center(child: Text('No route saved.')));
    final last = pts.length - 1;
    final i = pos.floor().clamp(0, last - 1);
    final f = (pos - i).clamp(0.0, 1.0);
    final cur = LatLng(
      pts[i].latitude + (pts[i + 1].latitude - pts[i].latitude) * f,
      pts[i].longitude + (pts[i + 1].longitude - pts[i].longitude) * f,
    );
    final traveled = [...pts.sublist(0, i + 1), cur];
    final frac = pos / last;
    return Scaffold(
      appBar: AppBar(title: const Text('Route replay')),
      body: Column(children: [
        Expanded(
          child: FlutterMap(
            options: MapOptions(
              initialCameraFit: CameraFit.coordinates(coordinates: pts, padding: const EdgeInsets.all(40)),
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
            ),
            children: [
              tiles(context),
              PolylineLayer(polylines: [
                Polyline(points: pts, strokeWidth: 5, color: Colors.grey.withOpacity(.6)),
                Polyline(points: traveled, strokeWidth: 6, color: const Color(0xFF2540D9), borderStrokeWidth: 2, borderColor: Colors.white),
              ]),
              MarkerLayer(markers: [Marker(point: cur, width: 44, height: 44, child: dot(null))]),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
          child: Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(fmtT((frac * s.secsOf(widget.r)).round()), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              Text('${s.dist(s.kmOf(widget.r) * frac)} ${s.u}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            ]),
            Slider(
              value: pos.clamp(0.0, last.toDouble()),
              max: last.toDouble(),
              onChanged: (v) => setState(() => pos = v),
            ),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton.filled(iconSize: 32, onPressed: toggle, icon: Icon(playing ? Icons.pause : Icons.play_arrow)),
              const SizedBox(width: 16),
              ...[1.0, 2.0, 4.0].map((v) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(label: Text('${v.toInt()}x'), selected: speed == v, onSelected: (_) => setState(() => speed = v)),
                  )),
            ]),
          ]),
        ),
      ]),
    );
  }
}
