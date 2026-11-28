import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'api_http.dart' as http;

import 'air_flow.dart';
import 'constants.dart';
import 'stats_page.dart';
import 'schedules_page.dart';
import 'settings_page.dart';
import 'splash_page.dart';

class FanStatus {
  final bool online;
  final int lastSeenSec;
  final double? humidity;
  final double? temperature;
  final int? fanPwm;
  final String? mode;
  final String? state;
  final bool power;
  final int smoke;
  final bool smokeAlert;
  final bool smokeReady;

  FanStatus({
    required this.online,
    required this.lastSeenSec,
    this.humidity,
    this.temperature,
    this.fanPwm,
    this.mode,
    this.state,
    this.power = true,
    this.smoke = 0,
    this.smokeAlert = false,
    this.smokeReady = false,
  });

  factory FanStatus.fromJson(Map<String, dynamic> j) {
    final latest = j['latest'] as Map<String, dynamic>?;
    return FanStatus(
      online: j['online'] == true,
      lastSeenSec: (j['last_seen_sec_ago'] as num?)?.toInt() ?? 0,
      humidity: (latest?['humidity'] as num?)?.toDouble(),
      temperature: (latest?['temperature'] as num?)?.toDouble(),
      fanPwm: (latest?['fan_pwm'] as num?)?.toInt(),
      mode: latest?['mode'] as String?,
      state: latest?['state'] as String?,
      power: (latest?['power'] as bool?) ?? true,
      smoke: (latest?['smoke'] as num?)?.toInt() ?? 0,
      smokeAlert: (latest?['smoke_alert'] as bool?) ?? false,
      smokeReady: (latest?['smoke_ready'] as bool?) ?? false,
    );
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadBaseUrl();
  await loadApiKey();
  runApp(const BathfanApp());
}

class BathfanApp extends StatelessWidget {
  const BathfanApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Smart Exhaust Fan',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: kBg,
        colorScheme: const ColorScheme.dark(primary: kAccent),
      ),
      home: const SplashPage(next: HomeShell()),
    );
  }
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  FanStatus? _status;
  String? _error;
  Timer? _timer;
  String? _pendingMode;
  double _manualSpeed = 50;
  bool? _pendingPower;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

    Future<bool> _post(String path, Map<String, dynamic> body) async {
    try {
      final res = await http
          .post(
            Uri.parse('$kBaseUrl$path'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Perintah gagal dikirim')),
        );
      }
      return false;
    }
  }

  Future<void> _setMode(String mode) async {
    setState(() => _pendingMode = mode);
    if (mode == 'manual') {
      // Mulai dari kecepatan saat ini, supaya fan tidak mendadak berhenti.
      final current = (_status?.fanPwm ?? 0).toDouble();
      setState(() => _manualSpeed = current);
      await _post('/api/speed', {'pwm': current.round()});
    }
    final ok = await _post('/api/mode', {'mode': mode});
    if (!ok && mounted) {
      setState(() => _pendingMode = null);
      return;
    }
    // Setelah beberapa detik, tampilan kembali mengikuti data dari perangkat.
    Future.delayed(const Duration(seconds: 8), () {
      if (mounted) setState(() => _pendingMode = null);
    });
  }

    Future<void> _setPower(bool on) async {
    setState(() => _pendingPower = on);
    final ok = await _post('/api/power', {'on': on});
    if (!ok && mounted) {
      setState(() => _pendingPower = null);
      return;
    }
    // Setelah beberapa detik, tampilan kembali mengikuti data dari perangkat.
    Future.delayed(const Duration(seconds: 8), () {
      if (mounted) setState(() => _pendingPower = null);
    });
  }

  Future<void> _sendSpeed(double v) async {
    await _post('/api/speed', {'pwm': v.round()});
  }

  Future<void> _refresh() async {
    try {
      final res = await http
          .get(Uri.parse('$kBaseUrl/api/status'))
          .timeout(const Duration(seconds: 5));

      if (res.statusCode == 401) {
        if (!mounted) return;
        setState(() => _error = 'Kunci API salah atau belum diisi. Isi di tab Pengaturan.');
        return;
      }

      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _status = FanStatus.fromJson(data);
        _error = null;
      });
    } catch (e, st) {
      debugPrint('REFRESH ERROR: $e');
      debugPrint('$st');
      if (!mounted) return;
      setState(() => _error = 'Gagal: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    final h = s?.humidity;
    final color = h == null ? kAccent : humidityColor(h);
    final mode = _pendingMode ?? s?.mode ?? 'auto';
    final power = _pendingPower ?? s?.power ?? true;
    final standby = power && s?.state == 'STANDBY';
    final smoke = power && (s?.smokeAlert ?? false);

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: ListView(
            children: [
                            Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Kamar Mandi',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        _subtitle(s),
                      ],
                    ),
                  ),
                  _powerButton(power),
                ],
              ),
              const SizedBox(height: 16),
              _hero(
                s,
                !power
                    ? const Color(0xFF4B5F7F)
                    : (smoke ? const Color(0xFFEF4444) : color),
              ),
              const SizedBox(height: 16),
              if (smoke) ...[
                _smokeBanner(),
                const SizedBox(height: 16),
              ],
              if (standby) ...[
                _standbyBanner(),
                const SizedBox(height: 16),
              ],
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 7,
                      child: _fanCard(s, mode, !power || standby || smoke),
                    ),
                    const SizedBox(width: 10),
                    Expanded(flex: 5, child: _airCard(s)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              IgnorePointer(
                ignoring: !power,
                child: Opacity(
                  opacity: power ? 1 : 0.4,
                  child: _modeSelector(mode),
                ),
              ),
            

              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Color(0xFFF87171)),
                  ),
                ),
              ],
          ),
        ),
      ),
    );
  }

    Widget _modeSelector(String mode) {
    Widget item(String value, String label) {
      final active = mode == value;
      return Expanded(
        child: GestureDetector(
          onTap: () => _setMode(value),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              gradient: active
                  ? const LinearGradient(
                      colors: [Color(0xFF6FA8FF), Color(0xFFA9CDFF)],
                    )
                  : null,
            ),
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: active ? const Color(0xFF08213F) : kMuted,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: kCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kLine),
      ),
      child: Row(children: [item('auto', 'Auto'), item('manual', 'Manual')]),
    );
  }



    Widget _powerButton(bool on) {
    const dark = Color(0xFF08213F);
    return Semantics(
      button: true,
      label: on ? 'Matikan fan' : 'Nyalakan fan',
      child: GestureDetector(
        onTap: () => _setPower(!on),
        child: Container(
          height: 44,
          padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: on ? null : kCard,
            gradient: on
                ? const LinearGradient(
                    colors: [Color(0xFF6FA8FF), Color(0xFFA9CDFF)],
                  )
                : null,
            border: Border.all(color: kLine),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                on ? 'On' : 'Off',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: on ? dark : kMuted,
                ),
              ),
              const SizedBox(width: 10),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: on ? Colors.white : kLine,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.power_settings_new,
                  size: 18,
                  color: on ? dark : kMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

    Widget _standbyBanner() {
    const color = Color(0xFFA9B8FF);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.6)),
        color: color.withValues(alpha: 0.12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          Icon(Icons.bedtime_outlined, color: color),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Standby aktif',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
                SizedBox(height: 2),
                Text(
                  'Fan tidak menyala otomatis, kecuali kelembapan mencapai 90 %.',
                  style: TextStyle(fontSize: 13, color: kMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

    Widget _smokeBanner() {
    const color = Color(0xFFF87171);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.7)),
        color: color.withValues(alpha: 0.14),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: color),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Asap terdeteksi',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
                SizedBox(height: 2),
                Text(
                  'Fan menyala penuh sampai udara bersih. Fan berhenti setelah asap hilang dan kelembapan aman.',
                  style: TextStyle(fontSize: 13, color: kMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

   Widget _airCard(FanStatus? s) {
    String label;
    Color color;
    if (s == null) {
      label = '--';
      color = kMuted;
    } else if (!s.smokeReady) {
      label = 'Sensor memanas';
      color = const Color(0xFFFACC15);
    } else if (s.smokeAlert) {
      label = 'Asap terdeteksi';
      color = const Color(0xFFF87171);
    } else {
      label = 'Bersih';
      color = const Color(0xFF4ADE80);
    }
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Kualitas udara',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: kMuted),
                ),
              ),
              if (s != null && s.smokeReady)
                Text(
                  '+${s.smoke}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: kAccent,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Bukan alarm kebakaran',
            style: TextStyle(fontSize: 11, color: kMuted),
          ),
        ],
      ),
    );
  }

  Widget _subtitle(FanStatus? s) {
    final online = s?.online ?? false;
    return Text.rich(
      TextSpan(
        style: const TextStyle(fontSize: 13, color: kMuted),
        children: [
          const TextSpan(text: 'fan01 · '),
          TextSpan(
            text: online ? '● Online' : '● Offline',
            style: TextStyle(
              color: online ? const Color(0xFF4ADE80) : const Color(0xFFF87171),
              fontWeight: FontWeight.w600,
            ),
          ),
          TextSpan(text: s == null ? '' : ' · ${s.lastSeenSec} dtk lalu'),
        ],
      ),
    );
  }

  Widget _hero(FanStatus? s, Color color) {
    final h = s?.humidity;
    final number = h == null ? '--' : h.toStringAsFixed(1).replaceAll('.', ',');
    return Container(
      width: double.infinity,
      height: 300,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: kLine),
        gradient: RadialGradient(
          center: Alignment.bottomCenter,
          radius: 1.1,
          colors: [color.withValues(alpha: 0.45), kBg],
        ),
      ),
      child: Stack(
        children: [
                    Positioned.fill(
            child: AirFlow(color: color, speed: (s?.fanPwm ?? 0) / 100),
          ),
          const Positioned(
            top: 20,
            left: 20,
            child: Text(
              'Kelembapan',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          Positioned(
            top: 14,
            right: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                s?.state ?? '--',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text.rich(
                  TextSpan(
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                    children: [
                      TextSpan(text: number, style: const TextStyle(fontSize: 68)),
                      const TextSpan(text: ' %', style: TextStyle(fontSize: 26)),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  h == null ? 'Menunggu data...' : 'Kelembapan ${humidityLabel(h)}',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  s?.temperature == null
                      ? ''
                      : 'Suhu ${s!.temperature!.toStringAsFixed(1).replaceAll('.', ',')} °C',
                  style: const TextStyle(fontSize: 13, color: Color(0xFFD6E4FA)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(Widget child) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: kLine),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF15325C), Color(0xFF0F2646)],
        ),
      ),
      child: child,
    );
  }

  Widget _fanCard(FanStatus? s, String mode, bool locked) {
    final pwm = s?.fanPwm;
    final manual = mode == 'manual';
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Kecepatan fan',
                  style: TextStyle(fontSize: 13, color: kMuted)),
              if (manual)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFA9CDFF),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'MANUAL',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF08213F),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            manual
                ? '${_manualSpeed.round()} %'
                : (pwm == null ? '--' : '$pwm %'),
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: kAccent,
            ),
          ),
          const SizedBox(height: 6),
          if (manual)
            IgnorePointer(
              ignoring: locked,
              child: Opacity(
                opacity: locked ? 0.4 : 1,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    overlayShape:
                        const RoundSliderOverlayShape(overlayRadius: 14),
                  ),
                  child: Slider(
                    value: _manualSpeed,
                    min: 0,
                    max: 100,
                    divisions: 20,
                    onChanged: (v) => setState(() => _manualSpeed = v),
                    onChangeEnd: _sendSpeed,
                  ),
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (pwm ?? 0) / 100,
                  minHeight: 8,
                  backgroundColor: kLine,
                  color: kAccent,
                ),
              ),
            ),
        ],
      ),
    );
  }

}


// navbar

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [
          DashboardPage(),
          StatsPage(),
          SchedulesPage(),
          SettingsPage(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        backgroundColor: const Color(0xFF0D2347),
        indicatorColor: kLine,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.water_drop_outlined),
            selectedIcon: Icon(Icons.water_drop),
            label: 'Dashboard',
          ),
          NavigationDestination(icon: Icon(Icons.show_chart), label: 'Statistik'),
          NavigationDestination(icon: Icon(Icons.schedule), label: 'Jadwal'),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Pengaturan',
          ),
        ],
      ),
    );
  }
}

class _ComingSoon extends StatelessWidget {
  final String title;
  const _ComingSoon(this.title);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Text(
            '$title\n(segera hadir)',
            textAlign: TextAlign.center,
            style: const TextStyle(color: kMuted, fontSize: 16),
          ),
        ),
      ),
    );
  }
}