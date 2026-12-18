import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;

// ============================================================
// ① Firebase 설정값 (콘솔에서 복사한 firebaseConfig 값으로 바꾸기)
// ============================================================
const firebaseOptions = FirebaseOptions(
  apiKey: 'AIzaSyAOdjVD6zaPHsSgFpKY0RtAy2ctq6vmPvM',
  authDomain: 'air-dashboard-fc378.firebaseapp.com',
  projectId: 'air-dashboard-fc378',
  storageBucket: 'air-dashboard-fc378.firebasestorage.app',
  messagingSenderId: '186926214204',
  appId: '1:186926214204:web:4742290b8dbd0b7a29a739',
);

// ============================================================
// ② 공공데이터포털 일반 인증키 (Decoding 키)
// ============================================================
const airKoreaKey = '08255e4a7faa9ff0a64db77d7c15f7b661f78ade570c59806690af625c023496';

const kPrimary = Color(0xFF0F766E);
const kBg = Color(0xFFF4F7F8);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: firebaseOptions);
  runApp(const AirApp());
}

// ------------------------------------------------------------
// 공통: 등급 계산
// ------------------------------------------------------------
class Grade {
  final String label;
  final String emoji;
  final Color color;
  final String tip;
  const Grade(this.label, this.emoji, this.color, this.tip);
}

const grades = [
  Grade('좋음', '😊', Color(0xFF2D7FF9), '공기 맑음! 산책하기 좋은 날이에요'),
  Grade('보통', '🙂', Color(0xFF1FA971), '무난해요. 민감하신 분만 조금 조심하세요'),
  Grade('나쁨', '😷', Color(0xFFF08C2E), '마스크 챙기세요! 오래 밖에 있는 건 피하세요'),
  Grade('매우나쁨', '🚨', Color(0xFFE5484D), '외출을 줄이고 KF94 마스크를 꼭 쓰세요'),
];
const unknownGrade = Grade('정보없음', '❔', Color(0xFF9AA4AE), '측정 데이터가 없어요');

int? pm10Level(int? v) =>
    v == null ? null : (v <= 30 ? 0 : v <= 80 ? 1 : v <= 150 ? 2 : 3);
int? pm25Level(int? v) =>
    v == null ? null : (v <= 15 ? 0 : v <= 35 ? 1 : v <= 75 ? 2 : 3);

Grade gradeOf(int? pm10, int? pm25) {
  final a = pm10Level(pm10);
  final b = pm25Level(pm25);
  if (a == null && b == null) return unknownGrade;
  return grades[max(a ?? 0, b ?? 0)];
}

// ------------------------------------------------------------
// 데이터 모델 + API
// ------------------------------------------------------------
class Station {
  final String name, sido, time, o3, no2;
  final int? pm10, pm25;
  Station({
    required this.name,
    required this.sido,
    required this.time,
    required this.o3,
    required this.no2,
    required this.pm10,
    required this.pm25,
  });

  factory Station.fromJson(Map<String, dynamic> j) => Station(
        name: '${j['stationName'] ?? ''}',
        sido: '${j['sidoName'] ?? ''}',
        time: '${j['dataTime'] ?? ''}',
        o3: '${j['o3Value'] ?? '-'}',
        no2: '${j['no2Value'] ?? '-'}',
        pm10: int.tryParse('${j['pm10Value']}'),
        pm25: int.tryParse('${j['pm25Value']}'),
      );

  Grade get grade => gradeOf(pm10, pm25);
  String get id => '${sido}_$name'.replaceAll('/', '-');
}

class AirApi {
  static final Map<String, List<Station>> _cache = {};

  static Future<List<Station>> fetch(String sido, {bool force = false}) async {
    if (!force && _cache.containsKey(sido)) return _cache[sido]!;

    // Decoding 키 + Uri.https → 인코딩이 한 번만 되어 이중 인코딩 오류 방지
    final uri = Uri.https(
      'apis.data.go.kr',
      '/B552584/ArpltnInforInqireSvc/getCtprvnRltmMesureDnsty',
      {
        'serviceKey': airKoreaKey,
        'returnType': 'json',
        'numOfRows': '100',
        'pageNo': '1',
        'sidoName': sido,
        'ver': '1.0',
      },
    );

    // CORS로 막히면 여러 프록시를 '동시에' 시도 → 가장 먼저 성공한 응답 사용
    final raw = uri.toString();
    final encoded = Uri.encodeComponent(raw);
    final candidates = [
      uri,
      Uri.parse('https://api.codetabs.com/v1/proxy/?quest=$encoded'),
      Uri.parse('https://corsproxy.io/?url=$encoded'),
      Uri.parse('https://api.allorigins.win/raw?url=$encoded'),
      Uri.parse('https://cors.eu.org/$raw'),
    ];

    final completer = Completer<String>();
    final errors = <String>[];
    for (final u in candidates) {
      _get(u).then((body) {
        if (!completer.isCompleted) completer.complete(body);
      }).catchError((e) {
        errors.add('$e');
        if (errors.length == candidates.length && !completer.isCompleted) {
          completer.completeError('모든 연결 실패: ${errors.first}');
        }
      });
    }
    final body = await completer.future;

    final json = jsonDecode(body) as Map<String, dynamic>;
    final header = json['response']?['header'];
    if (header != null && '${header['resultCode']}' != '00') {
      throw Exception('API 오류: ${header['resultMsg']}');
    }
    final items = (json['response']?['body']?['items'] as List?) ?? [];
    final list = items
        .map((e) => Station.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    _cache[sido] = list;
    return list;
  }

  static Future<String> _get(Uri u) async {
    final res = await http.get(u).timeout(const Duration(seconds: 15));
    final body = utf8.decode(res.bodyBytes);
    if (res.statusCode != 200 || !body.trimLeft().startsWith('{')) {
      throw '응답 오류(${res.statusCode})';
    }
    return body;
  }
}

CollectionReference<Map<String, dynamic>> favRef() => FirebaseFirestore.instance
    .collection('users')
    .doc(FirebaseAuth.instance.currentUser!.uid)
    .collection('favorites');

// ------------------------------------------------------------
// 앱
// ------------------------------------------------------------
class AirApp extends StatelessWidget {
  const AirApp({super.key});

  @override
  Widget build(BuildContext context) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: kPrimary, primary: kPrimary),
      scaffoldBackgroundColor: kBg,
    );
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: Colors.grey.shade300),
    );
    return MaterialApp(
      title: '숨쉬는 동네',
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        textTheme: base.textTheme.apply(fontFamily: GoogleFonts.notoSansKr().fontFamily),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
              borderSide: const BorderSide(color: kPrimary, width: 2)),
        ),
      ),
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          return snap.data == null ? const AuthPage() : const HomePage();
        },
      ),
    );
  }
}

// ------------------------------------------------------------
// 로그인 / 회원가입
// ------------------------------------------------------------
class AuthPage extends StatefulWidget {
  const AuthPage({super.key});
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  bool _isLogin = true;
  bool _loading = false;
  String? _error;
  final _email = TextEditingController();
  final _pw = TextEditingController();
  final _name = TextEditingController();

  String _msg(String code) {
    switch (code) {
      case 'invalid-email':
        return '이메일 형식이 올바르지 않아요';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return '이메일 또는 비밀번호가 맞지 않아요';
      case 'email-already-in-use':
        return '이미 가입된 이메일이에요';
      case 'weak-password':
        return '비밀번호는 6자 이상이어야 해요';
      default:
        return '오류가 발생했어요 ($code)';
    }
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    final pw = _pw.text;
    final name = _name.text.trim();
    if (email.isEmpty || pw.isEmpty || (!_isLogin && name.isEmpty)) {
      setState(() => _error = '모든 항목을 입력해 주세요');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final auth = FirebaseAuth.instance;
      if (_isLogin) {
        await auth.signInWithEmailAndPassword(email: email, password: pw);
      } else {
        final cred =
            await auth.createUserWithEmailAndPassword(email: email, password: pw);
        await cred.user!.updateDisplayName(name);
        await FirebaseFirestore.instance
            .collection('users')
            .doc(cred.user!.uid)
            .set({
          'name': name,
          'email': email,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = _msg(e.code));
    } catch (e) {
      if (mounted) setState(() => _error = '오류: $e');
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(28),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withOpacity(.06),
                      blurRadius: 30,
                      offset: const Offset(0, 12)),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 72,
                      height: 72,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                            colors: [Color(0xFF2D7FF9), kPrimary]),
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: const Text('🌬️', style: TextStyle(fontSize: 36)),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text('숨쉬는 동네',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text('우리 동네 실시간 대기질 대시보드',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade600)),
                  const SizedBox(height: 24),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('로그인')),
                      ButtonSegment(value: false, label: Text('회원가입')),
                    ],
                    selected: {_isLogin},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => setState(() {
                      _isLogin = s.first;
                      _error = null;
                    }),
                  ),
                  const SizedBox(height: 20),
                  if (!_isLogin) ...[
                    TextField(
                      controller: _name,
                      decoration: const InputDecoration(
                          labelText: '이름', prefixIcon: Icon(Icons.badge_outlined)),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                        labelText: '이메일', prefixIcon: Icon(Icons.mail_outline)),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _pw,
                    obscureText: true,
                    onSubmitted: (_) => _submit(),
                    decoration: const InputDecoration(
                        labelText: '비밀번호 (6자 이상)',
                        prefixIcon: Icon(Icons.lock_outline)),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!,
                        style: const TextStyle(
                            color: Color(0xFFE5484D), fontWeight: FontWeight.w600)),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      onPressed: _loading ? null : _submit,
                      style: FilledButton.styleFrom(
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14))),
                      child: _loading
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2.5, color: Colors.white))
                          : Text(_isLogin ? '로그인' : '가입하고 시작하기',
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------
// 홈 (하단 탭)
// ------------------------------------------------------------
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [DashboardTab(), MyPage()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        backgroundColor: Colors.white,
        indicatorColor: kPrimary.withOpacity(.15),
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.air_outlined),
              selectedIcon: Icon(Icons.air),
              label: '대기질'),
          NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: '마이페이지'),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------
// 대기질 탭
// ------------------------------------------------------------
class DashboardTab extends StatefulWidget {
  const DashboardTab({super.key});
  @override
  State<DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<DashboardTab> {
  static const sidos = [
    '서울', '부산', '대구', '인천', '광주', '대전', '울산', '세종', '경기',
    '강원', '충북', '충남', '전북', '전남', '경북', '경남', '제주',
  ];

  String _sido = '서울';
  String _query = '';
  int _sort = 0; // 0 이름순, 1 나쁜순, 2 좋은순
  bool _favOnly = false;
  late Future<List<Station>> _future;

  @override
  void initState() {
    super.initState();
    _future = AirApi.fetch(_sido);
  }

  void _changeSido(String s) => setState(() {
        _sido = s;
        _future = AirApi.fetch(s);
      });

  void _refresh() => setState(() => _future = AirApi.fetch(_sido, force: true));

  Future<void> _toggleFav(Station s, bool isFav) async {
    final ref = favRef().doc(s.id);
    if (isFav) {
      await ref.delete();
    } else {
      await ref.set({
        'sido': s.sido,
        'stationName': s.name,
        'memo': '',
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 1),
        content: Text(isFav ? '${s.name} 즐겨찾기 해제' : '⭐ ${s.name}을(를) 내 동네에 추가했어요'),
      ));
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: favRef().snapshots(),
        builder: (context, favSnap) {
          final favIds =
              favSnap.data?.docs.map((d) => d.id).toSet() ?? <String>{};
          return FutureBuilder<List<Station>>(
            future: _future,
            builder: (context, snap) {
              final slivers = <Widget>[
                SliverToBoxAdapter(child: _header(snap.data)),
                SliverToBoxAdapter(child: _sidoChips()),
                SliverToBoxAdapter(child: _toolbar()),
              ];

              if (snap.connectionState != ConnectionState.done) {
                slivers.add(const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(60),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ));
              } else if (snap.hasError) {
                slivers.add(SliverToBoxAdapter(child: _errorView(snap.error)));
              } else {
                final all = snap.data!;
                var list =
                    all.where((s) => s.name.contains(_query.trim())).toList();
                if (_favOnly) {
                  list = list.where((s) => favIds.contains(s.id)).toList();
                }
                if (_sort == 0) {
                  list.sort((a, b) => a.name.compareTo(b.name));
                } else if (_sort == 1) {
                  list.sort((a, b) => (b.pm10 ?? -1).compareTo(a.pm10 ?? -1));
                } else {
                  list.sort(
                      (a, b) => (a.pm10 ?? 9999).compareTo(b.pm10 ?? 9999));
                }

                slivers.add(SliverToBoxAdapter(
                    child: SummaryCard(sido: _sido, stations: all)));

                if (list.isEmpty) {
                  slivers.add(SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(40),
                      child: Center(
                        child: Text(
                          _favOnly ? '이 지역에 즐겨찾기한 측정소가 없어요 ☆' : '검색 결과가 없어요',
                          style: TextStyle(color: Colors.grey.shade600),
                        ),
                      ),
                    ),
                  ));
                } else {
                  slivers.add(SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 380,
                        mainAxisExtent: 200,
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 14,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, i) {
                          final s = list[i];
                          final fav = favIds.contains(s.id);
                          return StationCard(
                              station: s,
                              isFav: fav,
                              onFav: () => _toggleFav(s, fav));
                        },
                        childCount: list.length,
                      ),
                    ),
                  ));
                }
              }

              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: CustomScrollView(slivers: slivers),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _header(List<Station>? data) {
    final time = (data != null && data.isNotEmpty)
        ? '${data.first.time} 기준 · 에어코리아 실시간'
        : '에어코리아 실시간 데이터';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('숨쉬는 동네 🌬️',
                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(time,
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
              ],
            ),
          ),
          IconButton.filledTonal(
            onPressed: _refresh,
            tooltip: '새로고침',
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
    );
  }

  Widget _sidoChips() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: sidos.map((s) {
          final sel = s == _sido;
          return ChoiceChip(
            label: Text(s),
            selected: sel,
            showCheckmark: false,
            onSelected: (_) => _changeSido(s),
            selectedColor: kPrimary,
            backgroundColor: Colors.white,
            labelStyle: TextStyle(
                color: sel ? Colors.white : Colors.black87,
                fontWeight: FontWeight.w600),
            side: BorderSide(color: sel ? kPrimary : Colors.grey.shade300),
            shape: const StadiumBorder(),
          );
        }).toList(),
      ),
    );
  }

  Widget _toolbar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                hintText: '측정소 검색 (예: 종로구)',
                prefixIcon: Icon(Icons.search),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('⭐ 내 동네만'),
            selected: _favOnly,
            onSelected: (v) => setState(() => _favOnly = v),
            backgroundColor: Colors.white,
            selectedColor: const Color(0xFFFFF1C2),
            showCheckmark: false,
            side: BorderSide(color: Colors.grey.shade300),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.grey.shade300),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                value: _sort,
                borderRadius: BorderRadius.circular(14),
                items: const [
                  DropdownMenuItem(value: 0, child: Text('이름순')),
                  DropdownMenuItem(value: 1, child: Text('나쁜순')),
                  DropdownMenuItem(value: 2, child: Text('좋은순')),
                ],
                onChanged: (v) => setState(() => _sort = v ?? 0),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorView(Object? e) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          const Text('😵', style: TextStyle(fontSize: 48)),
          const SizedBox(height: 12),
          const Text('데이터를 불러오지 못했어요',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text('$e',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
            label: const Text('다시 시도'),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------
// 요약 카드
// ------------------------------------------------------------
class SummaryCard extends StatelessWidget {
  final String sido;
  final List<Station> stations;
  const SummaryCard({super.key, required this.sido, required this.stations});

  double? _avg(Iterable<int?> v) {
    final xs = v.whereType<int>().toList();
    if (xs.isEmpty) return null;
    return xs.reduce((a, b) => a + b) / xs.length;
  }

  Widget _pill(String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.2),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(t,
            style: const TextStyle(
                color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
      );

  @override
  Widget build(BuildContext context) {
    final a10 = _avg(stations.map((s) => s.pm10));
    final a25 = _avg(stations.map((s) => s.pm25));
    final g = gradeOf(a10?.round(), a25?.round());
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(
            colors: [g.color, Color.lerp(g.color, Colors.black, 0.18)!],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: [
            BoxShadow(
                color: g.color.withOpacity(.25),
                blurRadius: 18,
                offset: const Offset(0, 8)),
          ],
        ),
        child: Row(
          children: [
            Text(g.emoji, style: const TextStyle(fontSize: 52)),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$sido 평균 대기질',
                      style: const TextStyle(color: Colors.white70, fontSize: 13)),
                  Text(g.label,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(g.tip,
                      style: const TextStyle(color: Colors.white, fontSize: 14)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _pill('미세먼지 ${a10?.round() ?? '-'}㎍/㎥'),
                      _pill('초미세먼지 ${a25?.round() ?? '-'}㎍/㎥'),
                      _pill('측정소 ${stations.length}곳'),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------
// 측정소 카드
// ------------------------------------------------------------
Widget gradeBadge(Grade g) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: g.color.withOpacity(.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text('${g.emoji} ${g.label}',
          style: TextStyle(
              color: g.color, fontWeight: FontWeight.w700, fontSize: 13)),
    );

class StationCard extends StatelessWidget {
  final Station station;
  final bool isFav;
  final VoidCallback onFav;
  const StationCard(
      {super.key, required this.station, required this.isFav, required this.onFav});

  @override
  Widget build(BuildContext context) {
    final s = station;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 8, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(.03),
              blurRadius: 10,
              offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(s.name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w700)),
              ),
              IconButton(
                onPressed: onFav,
                tooltip: isFav ? '즐겨찾기 해제' : '내 동네로 저장',
                icon: Icon(
                  isFav ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: isFav ? const Color(0xFFF5B301) : Colors.grey.shade400,
                  size: 28,
                ),
              ),
            ],
          ),
          gradeBadge(s.grade),
          const Spacer(),
          Row(
            children: [
              Expanded(child: _Metric('미세먼지', s.pm10, pm10Level(s.pm10))),
              Expanded(child: _Metric('초미세먼지', s.pm25, pm25Level(s.pm25))),
            ],
          ),
          const SizedBox(height: 8),
          Text('오존 ${s.o3}ppm · 이산화질소 ${s.no2}ppm',
              style: TextStyle(color: Colors.grey.shade500, fontSize: 12)),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  final String label;
  final int? value;
  final int? level;
  const _Metric(this.label, this.value, this.level);

  @override
  Widget build(BuildContext context) {
    final c = level == null ? unknownGrade.color : grades[level!].color;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(value?.toString() ?? '-',
                style: TextStyle(
                    fontSize: 24, fontWeight: FontWeight.w800, color: c)),
            const SizedBox(width: 3),
            Text('㎍/㎥',
                style: TextStyle(color: Colors.grey.shade500, fontSize: 11)),
          ],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------
// 마이페이지
// ------------------------------------------------------------
class MyPage extends StatelessWidget {
  const MyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser!;
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text('마이페이지',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
              const SizedBox(height: 16),
              StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: FirebaseFirestore.instance
                    .collection('users')
                    .doc(user.uid)
                    .snapshots(),
                builder: (context, snap) {
                  final String name = (snap.data?.data()?['name'] as String?) ??
                      user.displayName ??
                      '사용자';
                  return Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 28,
                          backgroundColor: kPrimary,
                          child: Text(
                            name.isNotEmpty ? name.characters.first : '?',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('$name 님',
                                  style: const TextStyle(
                                      fontSize: 20, fontWeight: FontWeight.w700)),
                              Text(user.email ?? '',
                                  style: TextStyle(color: Colors.grey.shade600)),
                            ],
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => FirebaseAuth.instance.signOut(),
                          icon: const Icon(Icons.logout, size: 18),
                          label: const Text('로그아웃'),
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 28),
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: favRef().snapshots(),
                builder: (context, snap) {
                  final docs = snap.data?.docs ?? [];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('⭐ 내 동네 ${docs.length}곳',
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text('저장한 측정소의 실시간 대기질과 메모를 한눈에 봐요',
                          style: TextStyle(
                              color: Colors.grey.shade600, fontSize: 13)),
                      const SizedBox(height: 12),
                      if (docs.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(28),
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: Colors.grey.shade200),
                          ),
                          child: Text(
                            '아직 저장한 동네가 없어요.\n대기질 탭에서 ☆를 눌러 추가해 보세요!',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey.shade600),
                          ),
                        )
                      else
                        ...docs.map((d) => FavTile(key: ValueKey(d.id), doc: d)),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class FavTile extends StatefulWidget {
  final QueryDocumentSnapshot<Map<String, dynamic>> doc;
  const FavTile({super.key, required this.doc});
  @override
  State<FavTile> createState() => _FavTileState();
}

class _FavTileState extends State<FavTile> {
  late Future<List<Station>> _future;

  @override
  void initState() {
    super.initState();
    _future = AirApi.fetch('${widget.doc.data()['sido'] ?? '서울'}');
  }

  Future<void> _editMemo(String name, String memo) async {
    final c = TextEditingController(text: memo);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$name 메모'),
        content: TextField(
          controller: c,
          maxLength: 40,
          autofocus: true,
          decoration: const InputDecoration(hintText: '예: 출근길 체크! / 학교 근처'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text.trim()),
              child: const Text('저장')),
        ],
      ),
    );
    if (result != null) {
      await widget.doc.reference.update({'memo': result});
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.doc.data();
    final name = '${d['stationName'] ?? ''}';
    final sido = '${d['sido'] ?? ''}';
    final memo = '${d['memo'] ?? ''}';

    return FutureBuilder<List<Station>>(
      future: _future,
      builder: (context, snap) {
        Station? s;
        if (snap.hasData) {
          for (final x in snap.data!) {
            if (x.name == name) {
              s = x;
              break;
            }
          }
        }
        final g = s?.grade ?? unknownGrade;
        final loading = snap.connectionState != ConnectionState.done;
        final status = s != null
            ? '${g.label} · 미세먼지 ${s.pm10 ?? '-'} · 초미세먼지 ${s.pm25 ?? '-'}'
            : (loading ? '불러오는 중…' : '현재 측정값이 없어요');

        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: g.color.withOpacity(.12),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: loading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(g.emoji, style: const TextStyle(fontSize: 26)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w700)),
                        ),
                        const SizedBox(width: 6),
                        Text(sido,
                            style: TextStyle(
                                color: Colors.grey.shade500, fontSize: 12)),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(status,
                        style: TextStyle(
                            color: g.color,
                            fontWeight: FontWeight.w600,
                            fontSize: 13)),
                    if (memo.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('📝 $memo',
                            style: const TextStyle(fontSize: 13)),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '메모',
                onPressed: () => _editMemo(name, memo),
                icon: const Icon(Icons.edit_note_rounded),
              ),
              IconButton(
                tooltip: '삭제',
                onPressed: () => widget.doc.reference.delete(),
                icon: Icon(Icons.delete_outline_rounded,
                    color: Colors.grey.shade500),
              ),
            ],
          ),
        );
      },
    );
  }
}