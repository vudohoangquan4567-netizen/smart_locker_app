import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    if (!kIsWeb && Platform.isIOS) {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: 'AIzaSyBK-BmSNPW8hvhiELohPsxmQrrb92jPHjk',
          appId: '1:419280030183:ios:ec4c19984b11233c9e9542',
          messagingSenderId: '419280030183',
          projectId: 'tuthongminh-4c35f',
          storageBucket: 'tuthongminh-4c35f.firebasestorage.app',
          iosBundleId: 'com.example.smartLockerApp',
        ),
      );
    } else {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
  } catch (_) {}

  await SystemState.initFromStorage();

  runApp(const SmartLockerRootApp());
}
// =========================================================================
// 1. MÔ HÌNH DỮ LIỆU (MODELS)
// =========================================================================
class LockerUnit {
  final String id;
  final String name;
  final String location;
  final String ipAddress;
  bool isEnabled;
  String lastSensorState;

  LockerUnit({
    required this.id,
    required this.name,
    required this.location,
    required this.ipAddress,
    this.isEnabled = true,
    this.lastSensorState = 'CLOSED',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'location': location,
        'ipAddress': ipAddress,
        'isEnabled': isEnabled,
        'lastSensorState': lastSensorState,
      };

  factory LockerUnit.fromJson(Map<String, dynamic> json) => LockerUnit(
        id: json['id'] ?? 'BOX-YTE-01',
        name: json['name'] ?? 'Tủ Thiết Bị Y Tế 01',
        location: json['location'] ?? 'Phòng Thực Hành Điện Tử',
        ipAddress: json['ipAddress'] ?? '192.168.4.1',
        isEnabled: json['isEnabled'] ?? true,
        lastSensorState: json['lastSensorState'] ?? 'CLOSED',
      );
}

class AppUser {
  final String id;
  final String fullName;
  final String role;
  bool hasAccess;

  AppUser({
    required this.id,
    required this.fullName,
    required this.role,
    this.hasAccess = true,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'fullName': fullName,
        'role': role,
        'hasAccess': hasAccess,
      };

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
        id: json['id'] ?? 'USR-001',
        fullName: json['fullName'] ?? 'Vũ Đỗ Hoàng Quân',
        role: json['role'] ?? 'Quản trị & Vận hành',
        hasAccess: json['hasAccess'] ?? true,
      );
}

class EvidenceRecord {
  final String id;
  final String lockerId;
  final String actorName;
  final String sessionId;
  final String command;
  final String outcome;
  final String rtcTime;
  final String sensorState;
  final String note;
  final bool isSynced;

  EvidenceRecord({
    required this.id,
    required this.lockerId,
    required this.actorName,
    required this.sessionId,
    required this.command,
    required this.outcome,
    required this.rtcTime,
    required this.sensorState,
    required this.note,
    this.isSynced = false,
  });

  EvidenceRecord copyWith({bool? isSynced}) => EvidenceRecord(
        id: id,
        lockerId: lockerId,
        actorName: actorName,
        sessionId: sessionId,
        command: command,
        outcome: outcome,
        rtcTime: rtcTime,
        sensorState: sensorState,
        note: note,
        isSynced: isSynced ?? this.isSynced,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'lockerId': lockerId,
        'actorName': actorName,
        'sessionId': sessionId,
        'command': command,
        'outcome': outcome,
        'rtcTime': rtcTime,
        'sensorState': sensorState,
        'note': note,
        'isSynced': isSynced,
      };

  factory EvidenceRecord.fromJson(Map<String, dynamic> json) => EvidenceRecord(
        id: json['id'] ?? 'EV-1000',
        lockerId: json['lockerId'] ?? 'BOX-YTE-01',
        actorName: json['actorName'] ?? 'Vũ Đỗ Hoàng Quân',
        sessionId: json['sessionId'] ?? 'SES-00000',
        command: json['command'] ?? 'OPEN',
        outcome: json['outcome'] ?? 'UNKNOWN',
        rtcTime: json['rtcTime'] ?? '',
        sensorState: json['sensorState'] ?? 'UNCONFIRMED',
        note: json['note'] ?? '',
        isSynced: json['isSynced'] ?? false,
      );
}

class HardwareLiveStatus {
  final bool isOnline;
  final String sensorState;
  final bool isStuck;
  final bool isTimeout;
  final String rtcTime;

  const HardwareLiveStatus({
    this.isOnline = false,
    this.sensorState = 'CLOSED',
    this.isStuck = false,
    this.isTimeout = false,
    this.rtcTime = '--/--/---- --:--:--',
  });
}

// =========================================================================
// 2. QUẢN LÝ TRẠNG THÁI TẬP TRUNG + LƯU TRỮ BỀN VỮNG + ĐỒNG BỘ FIREBASE
// =========================================================================
class SystemState extends ChangeNotifier {
  static final SystemState instance = SystemState._internal();
  SystemState._internal();

  static const String _kEvidencesKey = 'sl_evidences_v4';
  static const String _kUsersKey = 'sl_users_v4';
  static const String _kLockersKey = 'sl_lockers_v4';

  static HardwareLiveStatus liveStatus = const HardwareLiveStatus();
  static StreamSubscription<dynamic>? _cloudEvidenceSub;

  static final List<LockerUnit> lockers = [
    LockerUnit(
      id: 'BOX-YTE-01',
      name: 'Tủ Thiết Bị Y Tế 01',
      location: 'Phòng Thực Hành Điện Tử',
      ipAddress: '192.168.4.1',
      isEnabled: true,
    ),
  ];

  static final List<AppUser> users = [
    AppUser(
      id: 'USR-001',
      fullName: 'Vũ Đỗ Hoàng Quân',
      role: 'Quản trị & Vận hành',
      hasAccess: true,
    ),
    AppUser(
      id: 'USR-002',
      fullName: 'Giảng Viên Hướng Dẫn',
      role: 'Hội đồng nghiệm thu',
      hasAccess: true,
    ),
    AppUser(
      id: 'USR-003',
      fullName: 'Khách Tham Quan',
      role: 'Chưa cấp quyền',
      hasAccess: false,
    ),
  ];

  static final List<EvidenceRecord> evidences = [];

  static String formatFullDateTime(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = dt.year.toString();
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$d/$m/$y $h:$min:$s';
  }

  static Future<void> initFromStorage() async {
    final prefs = await SharedPreferences.getInstance();

    final rawLockers = prefs.getString(_kLockersKey);
    if (rawLockers != null && rawLockers.isNotEmpty) {
      final decoded = jsonDecode(rawLockers) as List<dynamic>;
      lockers
        ..clear()
        ..addAll(decoded.map((e) => LockerUnit.fromJson(e)));
    }

    final rawUsers = prefs.getString(_kUsersKey);
    if (rawUsers != null && rawUsers.isNotEmpty) {
      final decoded = jsonDecode(rawUsers) as List<dynamic>;
      users
        ..clear()
        ..addAll(decoded.map((e) => AppUser.fromJson(e)));
    }

    final rawEvidences = prefs.getString(_kEvidencesKey);
    if (rawEvidences != null && rawEvidences.isNotEmpty) {
      final decoded = jsonDecode(rawEvidences) as List<dynamic>;
      evidences
        ..clear()
        ..addAll(decoded.map((e) => EvidenceRecord.fromJson(e)));
    }
  }

  static Future<void> saveAllToLocal() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kLockersKey,
      jsonEncode(lockers.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(
      _kUsersKey,
      jsonEncode(users.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(
      _kEvidencesKey,
      jsonEncode(evidences.map((e) => e.toJson()).toList()),
    );
  }

  static void startCloudListener() {
    _cloudEvidenceSub?.cancel();
    try {
      _cloudEvidenceSub = FirebaseFirestore.instance
          .collection('evidences')
          .orderBy('syncedAt', descending: true)
          .limit(100)
          .snapshots()
          .listen((snapshot) async {
        bool changed = false;
        for (final doc in snapshot.docs) {
          final data = doc.data();
          final rec = EvidenceRecord.fromJson({...data, 'isSynced': true});
          final existingIdx = evidences.indexWhere((e) => e.id == rec.id);
          if (existingIdx == -1) {
            evidences.insert(0, rec);
            changed = true;
          } else if (!evidences[existingIdx].isSynced) {
            evidences[existingIdx] = rec;
            changed = true;
          }
        }
        if (changed) {
          await saveAllToLocal();
          instance.notifyListeners();
        }
      }, onError: (_) {});
    } catch (_) {}
  }

  static void stopCloudListener() {
    _cloudEvidenceSub?.cancel();
  }

  static Future<void> updateLiveHardwareStatus(
      HardwareLiveStatus newStatus) async {
    liveStatus = newStatus;
    if (newStatus.isOnline && lockers.isNotEmpty) {
      lockers.first.lastSensorState = newStatus.sensorState;
    }
    instance.notifyListeners();
  }

  static Future<void> recordEvidence({
    required LockerUnit locker,
    required String actorName,
    required String sessionId,
    required String command,
    required String outcome,
    required String rtcTime,
    required String sensorState,
    required String note,
  }) async {
    final timestampSuffix =
        DateTime.now().millisecondsSinceEpoch.toString().substring(7);
    final newId = 'EV-$timestampSuffix';

    final record = EvidenceRecord(
      id: newId,
      lockerId: locker.id,
      actorName: actorName,
      sessionId: sessionId,
      command: command,
      outcome: outcome,
      rtcTime: rtcTime.isNotEmpty ? rtcTime : formatFullDateTime(DateTime.now()),
      sensorState: sensorState,
      note: note,
      isSynced: false,
    );

    evidences.insert(0, record);
    await saveAllToLocal();
    instance.notifyListeners();

    await syncSingleToFirebase(record);
  }

  static Future<bool> syncSingleToFirebase(EvidenceRecord record) async {
    try {
      await FirebaseFirestore.instance
          .collection('evidences')
          .doc(record.id)
          .set({
        ...record.toJson(),
        'isSynced': true,
        'syncedAt': FieldValue.serverTimestamp(),
      }).timeout(const Duration(seconds: 3));

      final idx = evidences.indexWhere((e) => e.id == record.id);
      if (idx != -1) {
        evidences[idx] = evidences[idx].copyWith(isSynced: true);
        await saveAllToLocal();
        instance.notifyListeners();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<int> syncAllPendingToFirebase() async {
    int syncedCount = 0;
    for (int i = 0; i < evidences.length; i++) {
      if (!evidences[i].isSynced) {
        final ok = await syncSingleToFirebase(evidences[i]);
        if (ok) syncedCount++;
      }
    }
    return syncedCount;
  }

  static Future<void> clearAllEvidences() async {
    evidences.clear();
    await saveAllToLocal();
    instance.notifyListeners();
  }

  static String exportEvidencesToCsv() {
    final buffer = StringBuffer();
    buffer.writeln(
        'Ma_Bang_Chung,Ma_Tu,Nguoi_Thuc_Hien,Ma_Phien,Ket_Qua,Thoi_Gian_RTC,Cam_Bien_DOSON,Ghi_Chu');
    for (final ev in evidences) {
      final cleanNote = ev.note.replaceAll(',', ';');
      buffer.writeln(
          '${ev.id},${ev.lockerId},"${ev.actorName}",${ev.sessionId},${ev.outcome},${ev.rtcTime},${ev.sensorState},"$cleanNote"');
    }
    return buffer.toString();
  }
}

// =========================================================================
// 3. ROOT APP — TỰ ĐỘNG PHÂN TÁCH WINDOWS MANAGER & MOBILE SL APP
// =========================================================================
class SmartLockerRootApp extends StatefulWidget {
  const SmartLockerRootApp({super.key});

  @override
  State<SmartLockerRootApp> createState() => _SmartLockerRootAppState();
}

class _SmartLockerRootAppState extends State<SmartLockerRootApp> {
  AppUser _activeUser = SystemState.users.first;
  Timer? _pollingTimer;

  bool get _isWindowsDesktop =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  @override
  void initState() {
    super.initState();
    _startHardwarePolling();
    if (_isWindowsDesktop) {
      SystemState.startCloudListener();
    }
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    SystemState.stopCloudListener();
    super.dispose();
  }

  void _startHardwarePolling() {
    _pollOnce();
    _pollingTimer = Timer.periodic(
      const Duration(milliseconds: 2500),
      (_) => _pollOnce(),
    );
  }

  Future<void> _pollOnce() async {
    final ip = SystemState.lockers.isNotEmpty
        ? SystemState.lockers.first.ipAddress
        : '192.168.4.1';
    try {
      final res = await http
          .get(Uri.parse('http://$ip/slcp/status'))
          .timeout(const Duration(milliseconds: 1800));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final sensor =
            (data['sensorState'] ?? data['sensor_state'] ?? 'CLOSED')
                .toString();
        final isOpen = sensor == 'OPEN' || sensor == '1';
        await SystemState.updateLiveHardwareStatus(
          HardwareLiveStatus(
            isOnline: true,
            sensorState: isOpen ? 'OPEN' : 'CLOSED',
            isStuck: data['isStuck'] == true,
            isTimeout: data['isTimeout'] == true,
            rtcTime: (data['rtcTime'] ?? data['rtc_time'] ?? '').toString(),
          ),
        );
      } else {
        await SystemState.updateLiveHardwareStatus(
            const HardwareLiveStatus(isOnline: false));
      }
    } catch (_) {
      if (SystemState.liveStatus.isOnline) {
        await SystemState.updateLiveHardwareStatus(
            const HardwareLiveStatus(isOnline: false));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: _isWindowsDesktop
          ? 'SmartLocker Manager (Windows)'
          : 'SL App (Smartphone)',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF0F172A),
        scaffoldBackgroundColor: const Color(0xFFF1F5F9),
      ),
      home: _isWindowsDesktop
          ? const ManagerDashboardScreen()
          : SlAppUserScreen(
              currentUser: _activeUser,
              onUserChanged: (u) => setState(() => _activeUser = u),
            ),
    );
  }
}

// =========================================================================
// 4. MÀN HÌNH QUÉT MÃ QR CAMERA (MOBILE SCANNER)
// =========================================================================
class QrScannerPage extends StatefulWidget {
  const QrScannerPage({super.key});

  @override
  State<QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends State<QrScannerPage> {
  final MobileScannerController _controller = MobileScannerController();
  bool _hasScanned = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        title: const Text('Quét mã QR trên tủ SmartLocker'),
        actions: [
          IconButton(
            tooltip: 'Bật/Tắt đèn Flash',
            icon: const Icon(Icons.flash_on_rounded),
            onPressed: () => _controller.toggleTorch(),
          ),
          IconButton(
            tooltip: 'Đổi Camera',
            icon: const Icon(Icons.cameraswitch_rounded),
            onPressed: () => _controller.switchCamera(),
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: (capture) {
              if (_hasScanned) return;
              final barcodes = capture.barcodes;
              for (final barcode in barcodes) {
                final raw = barcode.rawValue;
                if (raw != null && raw.trim().isNotEmpty) {
                  _hasScanned = true;
                  Navigator.of(context).pop(raw.trim().toUpperCase());
                  break;
                }
              }
            },
          ),
          Center(
            child: Container(
              width: 250,
              height: 250,
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFF38BDF8), width: 3),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
          Positioned(
            bottom: 36,
            left: 24,
            right: 24,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'Đưa khung hình vào tem mã QR dán trên cửa tủ (ví dụ: BOX-YTE-01)',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: 13.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =========================================================================
// 5. SL APP (CHẠY ĐỘC LẬP TRÊN SMARTPHONE ANDROID / IOS)
// =========================================================================
enum LayerStepStatus { idle, running, passed, failed }

class ExecutionTrace {
  LayerStepStatus connection = LayerStepStatus.idle;
  String connectionDetail = 'Chờ khởi tạo kết nối Wi-Fi nội bộ (192.168.4.1)';

  LayerStepStatus session = LayerStepStatus.idle;
  String sessionDetail = 'Chưa tạo mã phiên giao dịch';

  LayerStepStatus authorization = LayerStepStatus.idle;
  String authorizationDetail = 'Chưa kiểm tra quyền truy cập tủ';

  LayerStepStatus physicalOp = LayerStepStatus.idle;
  String physicalOpDetail = 'Chưa gửi xung kích Relay / khóa từ DOSON';

  LayerStepStatus evidence = LayerStepStatus.idle;
  String evidenceDetail = 'Chưa ghi nhận dấu thời gian DS1302';
}

class SlAppUserScreen extends StatefulWidget {
  final AppUser currentUser;
  final ValueChanged<AppUser> onUserChanged;

  const SlAppUserScreen({
    super.key,
    required this.currentUser,
    required this.onUserChanged,
  });

  @override
  State<SlAppUserScreen> createState() => _SlAppUserScreenState();
}

class _SlAppUserScreenState extends State<SlAppUserScreen> {
  final TextEditingController _qrController =
      TextEditingController(text: 'BOX-YTE-01');
  bool _isExecuting = false;
  bool _isSyncing = false;
  ExecutionTrace _trace = ExecutionTrace();

  @override
  void initState() {
    super.initState();
    SystemState.instance.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    SystemState.instance.removeListener(_onStateChanged);
    _qrController.dispose();
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _openQrScanner() async {
    final scannedCode = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScannerPage()),
    );
    if (!mounted) return;
    if (scannedCode != null && scannedCode.isNotEmpty) {
      setState(() {
        _qrController.text = scannedCode;
      });
    }
  }

  Future<void> _syncToManagerCloud() async {
    setState(() => _isSyncing = true);
    final count = await SystemState.syncAllPendingToFirebase();
    if (!mounted) return;
    setState(() => _isSyncing = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          count > 0
              ? 'Đã đẩy $count bằng chứng lên SmartLocker Manager!'
              : 'Không có bản ghi chờ (hãy chuyển từ Wi-Fi tủ sang 4G/Internet nếu muốn đồng bộ).',
        ),
      ),
    );
  }

  Future<void> _runOpenSequence() async {
    if (_isExecuting) return;

    final targetId = _qrController.text.trim().toUpperCase();
    final locker = SystemState.lockers.firstWhere(
      (l) => l.id.toUpperCase() == targetId,
      orElse: () => SystemState.lockers.first,
    );

    final sessionId = 'SES-${10000 + Random().nextInt(89999)}';

    setState(() {
      _isExecuting = true;
      _trace = ExecutionTrace()
        ..connection = LayerStepStatus.running
        ..connectionDetail = 'Đang kết nối tới ${locker.ipAddress}...';
    });

    await Future.delayed(const Duration(milliseconds: 200));
    if (!mounted) return;

    setState(() {
      _trace.session = LayerStepStatus.passed;
      _trace.sessionDetail = 'Khởi tạo phiên thành công: $sessionId';
      _trace.authorization = LayerStepStatus.running;
      _trace.authorizationDetail =
          'Đang xác thực quyền của ${widget.currentUser.fullName}...';
    });

    await Future.delayed(const Duration(milliseconds: 200));
    if (!mounted) return;

    if (!widget.currentUser.hasAccess || !locker.isEnabled) {
      final reason = !locker.isEnabled
          ? 'Tủ ${locker.id} đang bị khóa bởi Manager'
          : 'Tài khoản ${widget.currentUser.fullName} chưa được cấp quyền';

      setState(() {
        _isExecuting = false;
        _trace.connection = LayerStepStatus.passed;
        _trace.connectionDetail = 'Sẵn sàng kênh điều khiển';
        _trace.authorization = LayerStepStatus.failed;
        _trace.authorizationDetail = reason;
        _trace.physicalOp = LayerStepStatus.failed;
        _trace.physicalOpDetail = 'Chặn kích Relay để bảo vệ an toàn';
        _trace.evidence = LayerStepStatus.passed;
        _trace.evidenceDetail = 'Đã ghi bằng chứng từ chối (DENIED)';
      });

      await SystemState.recordEvidence(
        locker: locker,
        actorName: widget.currentUser.fullName,
        sessionId: sessionId,
        command: 'OPEN',
        outcome: 'DENIED',
        rtcTime: SystemState.formatFullDateTime(DateTime.now()),
        sensorState: 'LOCKED (BLOCKED)',
        note: reason,
      );
      return;
    }

    setState(() {
      _trace.authorization = LayerStepStatus.passed;
      _trace.authorizationDetail =
          'Hợp lệ (${widget.currentUser.fullName} • ${widget.currentUser.role})';
      _trace.physicalOp = LayerStepStatus.running;
      _trace.physicalOpDetail =
          'Đang gửi lệnh POST http://${locker.ipAddress}/slcp/open...';
    });

    try {
      final uri = Uri.parse('http://${locker.ipAddress}/slcp/open');
      final response = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'lockerId': locker.id,
              'box_id': locker.id,
              'actorName': widget.currentUser.fullName,
              'sessionId': sessionId,
              'command': 'OPEN',
              'syncTime': SystemState.formatFullDateTime(DateTime.now()),
            }),
          )
          .timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final isSuccess =
            data['success'] == true || data['status'] == 'success';
        final sensor =
            (data['sensor_state'] ?? data['sensorState'] ?? '1').toString();
        final rtc = (data['rtcTime'] ??
                data['rtc_time'] ??
                SystemState.formatFullDateTime(DateTime.now()))
            .toString();

        if (isSuccess) {
          locker.lastSensorState = 'OPEN';
          await SystemState.saveAllToLocal();

          if (mounted) {
            setState(() {
              _isExecuting = false;
              _trace.connection = LayerStepStatus.passed;
              _trace.connectionDetail =
                  'Đã thông kênh Wi-Fi tới ESP32 (${locker.ipAddress})';
              _trace.physicalOp = LayerStepStatus.passed;
              _trace.physicalOpDetail =
                  'ESP32 đã kích Relay -> Khóa DOSON mở chốt thành công';
              _trace.evidence = LayerStepStatus.passed;
              _trace.evidenceDetail =
                  'Cảm biến DOSON = $sensor (RELEASED) lúc $rtc';
            });
          }

          await SystemState.recordEvidence(
            locker: locker,
            actorName: widget.currentUser.fullName,
            sessionId: sessionId,
            command: 'OPEN',
            outcome: 'OPEN_SUCCESS',
            rtcTime: rtc,
            sensorState: '$sensor (RELEASED)',
            note: 'Mở khóa cục bộ bằng Smartphone thành công',
          );
        } else {
          throw Exception('ESP32 từ chối thực thi: ${response.body}');
        }
      } else {
        throw Exception('HTTP ${response.statusCode}: ${response.body}');
      }
    } on TimeoutException {
      if (mounted) {
        setState(() {
          _isExecuting = false;
          _trace.connection = LayerStepStatus.failed;
          _trace.connectionDetail =
              'Hết thời gian chờ phản hồi (5s) từ ${locker.ipAddress}';
          _trace.physicalOp = LayerStepStatus.failed;
          _trace.physicalOpDetail = 'Chưa xác nhận được trạng thái chốt khóa';
          _trace.evidence = LayerStepStatus.passed;
          _trace.evidenceDetail = 'Ghi nhận UNKNOWN để tránh kết luận sai';
        });
      }

      await SystemState.recordEvidence(
        locker: locker,
        actorName: widget.currentUser.fullName,
        sessionId: sessionId,
        command: 'OPEN',
        outcome: 'UNKNOWN',
        rtcTime: SystemState.formatFullDateTime(DateTime.now()),
        sensorState: 'UNCONFIRMED',
        note:
            'Hết thời gian chờ phản hồi (5s) từ ${locker.ipAddress}. Ghi nhận UNKNOWN để tránh kết luận sai.',
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _isExecuting = false;
          _trace.connection = LayerStepStatus.failed;
          _trace.connectionDetail = 'Lỗi kết nối ESP32: $e';
          _trace.physicalOp = LayerStepStatus.failed;
          _trace.physicalOpDetail = 'Không gửi được lệnh xuống phần cứng';
          _trace.evidence = LayerStepStatus.passed;
          _trace.evidenceDetail = 'Đã lưu log lỗi kết nối';
        });
      }

      await SystemState.recordEvidence(
        locker: locker,
        actorName: widget.currentUser.fullName,
        sessionId: sessionId,
        command: 'OPEN',
        outcome: 'UNKNOWN',
        rtcTime: SystemState.formatFullDateTime(DateTime.now()),
        sensorState: 'UNCONFIRMED',
        note: 'Không kết nối được tới ${locker.ipAddress} ($e)',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedUser = SystemState.users.contains(widget.currentUser)
        ? widget.currentUser
        : SystemState.users.first;
    final hw = SystemState.liveStatus;
    final pendingCount =
        SystemState.evidences.where((e) => !e.isSynced).length;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        title: const Row(
          children: [
            Icon(Icons.lock_open_rounded, color: Color(0xFF38BDF8)),
            SizedBox(width: 8),
            Text('SL App • Mở Khóa Tại Chỗ'),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: IconButton(
              tooltip: 'Đồng bộ bằng chứng về Windows Manager',
              onPressed: _isSyncing ? null : _syncToManagerCloud,
              icon: Badge(
                isLabelVisible: pendingCount > 0,
                label: Text('$pendingCount'),
                child: _isSyncing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.cloud_sync_rounded),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildLiveHardwareBanner(hw),
          const SizedBox(height: 14),
          if (hw.isOnline && (hw.isStuck || hw.isTimeout)) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                border: Border.all(color: const Color(0xFFEF4444), width: 1.5),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded,
                      color: Color(0xFFDC2626), size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      hw.isStuck
                          ? 'CẢNH BÁO KẸT KHÓA: Đã cấp xung Relay nhưng chốt DOSON chưa nhả!'
                          : 'CẢNH BÁO MỞ QUÁ GIỜ: Cửa tủ đang mở quá 15 giây chưa đóng lại!',
                      style: const TextStyle(
                        color: Color(0xFF991B1B),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: Colors.blueGrey.shade200),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '1. Tài khoản & Quét QR xác định Locker',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<AppUser>(
                    key: ValueKey(selectedUser.id),
                    initialValue: selectedUser,
                    decoration: InputDecoration(
                      labelText: 'Người vận hành',
                      prefixIcon: const Icon(Icons.person_rounded),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    items: SystemState.users.map((u) {
                      return DropdownMenuItem(
                        value: u,
                        child: Text(
                          '${u.fullName} (${u.hasAccess ? "Có quyền" : "Bị khóa"})',
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) widget.onUserChanged(val);
                    },
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _qrController,
                          decoration: InputDecoration(
                            labelText: 'Target Locker ID',
                            hintText: 'BOX-YTE-01',
                            prefixIcon: const Icon(Icons.inventory_2_rounded),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 56,
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: _openQrScanner,
                          icon: const Icon(Icons.qr_code_scanner_rounded),
                          label: const Text('Quét QR'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _isExecuting ? null : _runOpenSequence,
                      icon: _isExecuting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.bolt_rounded, size: 24),
                      label: Text(
                        _isExecuting
                            ? 'ĐANG MỞ KHÓA CỤC BỘ...'
                            : 'MỞ KHÓA TẠI CHỖ (WI-FI CỤC BỘ)',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: Colors.blueGrey.shade200),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '2. Luồng kiểm soát thực thi & Bằng chứng',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildStepTile(
                    'Connection: Kênh kết nối Wi-Fi nội bộ',
                    _trace.connectionDetail,
                    _trace.connection,
                  ),
                  _buildStepTile(
                    'Session: Khởi tạo phiên giao dịch',
                    _trace.sessionDetail,
                    _trace.session,
                  ),
                  _buildStepTile(
                    'Authorization: Kiểm tra phân quyền',
                    _trace.authorizationDetail,
                    _trace.authorization,
                  ),
                  _buildStepTile(
                    'Physical Operation: Kích Relay & Cảm biến DOSON',
                    _trace.physicalOpDetail,
                    _trace.physicalOp,
                  ),
                  _buildStepTile(
                    'Evidence: Ghi nhận bằng chứng RTC DS1302',
                    _trace.evidenceDetail,
                    _trace.evidence,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLiveHardwareBanner(HardwareLiveStatus hw) {
    final isDoorOpen = hw.sensorState == 'OPEN';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: hw.isOnline ? const Color(0xFFECFDF5) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: hw.isOnline
              ? const Color(0xFF10B981)
              : Colors.blueGrey.shade200,
        ),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                hw.isOnline
                    ? Icons.wifi_tethering_rounded
                    : Icons.wifi_off_rounded,
                color: hw.isOnline ? const Color(0xFF059669) : Colors.grey,
                size: 22,
              ),
              const SizedBox(width: 8),
              Text(
                hw.isOnline
                    ? 'ESP32 Sẵn sàng (192.168.4.1)'
                    : 'Chưa kết nối Wi-Fi SmartLocker_BOX_01',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13.5,
                  color: hw.isOnline
                      ? const Color(0xFF065F46)
                      : Colors.blueGrey.shade700,
                ),
              ),
            ],
          ),
          if (hw.isOnline)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: isDoorOpen
                    ? const Color(0xFFFEF3C7)
                    : const Color(0xFFD1FAE5),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                isDoorOpen ? 'DOSON: CỬA MỞ' : 'DOSON: ĐÃ KHÓA',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDoorOpen
                      ? const Color(0xFFB45309)
                      : const Color(0xFF047857),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStepTile(String title, String subtitle, LayerStepStatus status) {
    IconData icon;
    Color color;
    switch (status) {
      case LayerStepStatus.passed:
        icon = Icons.check_circle_rounded;
        color = const Color(0xFF16A34A);
        break;
      case LayerStepStatus.failed:
        icon = Icons.cancel_rounded;
        color = const Color(0xFFDC2626);
        break;
      case LayerStepStatus.running:
        icon = Icons.sync_rounded;
        color = const Color(0xFF0284C7);
        break;
      case LayerStepStatus.idle:
        icon = Icons.radio_button_unchecked_rounded;
        color = Colors.grey;
        break;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5,
                    color: status == LayerStepStatus.idle
                        ? Colors.black54
                        : Colors.black87,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// =========================================================================
// 6. SMARTLOCKER MANAGER (PHẦN MỀM QUẢN TRỊ TẬP TRUNG TRÊN WINDOWS)
// =========================================================================
class ManagerDashboardScreen extends StatefulWidget {
  const ManagerDashboardScreen({super.key});

  @override
  State<ManagerDashboardScreen> createState() => _ManagerDashboardScreenState();
}

class _ManagerDashboardScreenState extends State<ManagerDashboardScreen> {
  int _selectedIndex = 2;
  bool _isSyncing = false;
  String _outcomeFilter = 'ALL';
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    SystemState.instance.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    SystemState.instance.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _handleCloudSync() async {
    setState(() => _isSyncing = true);
    final count = await SystemState.syncAllPendingToFirebase();
    if (!mounted) return;
    setState(() => _isSyncing = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          count > 0
              ? 'Đã đồng bộ $count bản ghi mới lên hệ thống tập trung!'
              : 'Dữ liệu trên Windows Manager đã đồng bộ với Cloud.',
        ),
      ),
    );
  }

  Future<void> _handleExportCsv() async {
    final csv = SystemState.exportEvidencesToCsv();
    await Clipboard.setData(ClipboardData(text: csv));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Đã sao chép toàn bộ bảng dữ liệu CSV vào Clipboard! Bạn có thể dán thẳng vào Excel.',
        ),
      ),
    );
  }

  Widget _buildLockersTab() {
    final hw = SystemState.liveStatus;
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: SystemState.lockers.length,
      itemBuilder: (context, idx) {
        final locker = SystemState.lockers[idx];
        return Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: SwitchListTile(
              secondary: Icon(
                Icons.inventory_2_rounded,
                color: locker.isEnabled ? Colors.teal : Colors.red,
                size: 34,
              ),
              title: Text(
                '${locker.id} • ${locker.name}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                'Vị trí: ${locker.location} • IP cục bộ: ${locker.ipAddress}\n'
                'Trạng thái ESP32: ${hw.isOnline ? "Đang kết nối trực tiếp (${hw.rtcTime})" : "Quản lý từ xa qua Cloud"}\n'
                'Cảm biến DOSON: ${locker.lastSensorState} • '
                '${locker.isEnabled ? "Đang cho phép mở" : "Đã khóa quản trị"}',
              ),
              isThreeLine: true,
              value: locker.isEnabled,
              onChanged: (val) async {
                setState(() => locker.isEnabled = val);
                await SystemState.saveAllToLocal();
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildUsersTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Danh sách người dùng hệ thống (${SystemState.users.length})',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              FilledButton.icon(
                onPressed: _showAddUserDialog,
                icon: const Icon(Icons.person_add_rounded, size: 18),
                label: const Text('Thêm người dùng'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: SystemState.users.length,
            itemBuilder: (context, idx) {
              final user = SystemState.users[idx];
              return Card(
                child: SwitchListTile(
                  secondary: CircleAvatar(
                    backgroundColor: user.hasAccess
                        ? Colors.green.shade100
                        : Colors.red.shade100,
                    child: Icon(
                      Icons.person_rounded,
                      color: user.hasAccess ? Colors.green : Colors.red,
                    ),
                  ),
                  title: Text(
                    user.fullName,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text('${user.id} • ${user.role}'),
                  value: user.hasAccess,
                  onChanged: (val) async {
                    setState(() => user.hasAccess = val);
                    await SystemState.saveAllToLocal();
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void _showAddUserDialog() {
    final nameCtrl = TextEditingController();
    final roleCtrl = TextEditingController(text: 'Sinh viên thực tập');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Thêm người dùng mới'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Họ và tên'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: roleCtrl,
              decoration: const InputDecoration(labelText: 'Vai trò / Bộ phận'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              setState(() {
                SystemState.users.add(
                  AppUser(
                    id: 'USR-00${SystemState.users.length + 1}',
                    fullName: nameCtrl.text.trim(),
                    role: roleCtrl.text.trim(),
                    hasAccess: true,
                  ),
                );
              });
              await SystemState.saveAllToLocal();
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiSummaryBar(List<EvidenceRecord> all) {
    final total = all.length;
    final successCount =
        all.where((e) => e.outcome == 'OPEN_SUCCESS').length;
    final deniedOrErrCount = total - successCount;
    final rate = total == 0 ? 0 : ((successCount / total) * 100).round();

    Widget kpiCard(String label, String val, Color color, IconData icon) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.blueGrey.shade100),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: color.withValues(alpha: 0.12),
                child: Icon(icon, color: color, size: 19),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      val,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Colors.grey.shade700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Row(
        children: [
          kpiCard('Tổng lượt', '$total', const Color(0xFF0F172A),
              Icons.analytics_rounded),
          const SizedBox(width: 8),
          kpiCard('Mở thành công', '$successCount', const Color(0xFF16A34A),
              Icons.check_circle_rounded),
          const SizedBox(width: 8),
          kpiCard('Từ chối / Lỗi', '$deniedOrErrCount',
              const Color(0xFFDC2626), Icons.warning_rounded),
          const SizedBox(width: 8),
          kpiCard('Tỷ lệ đạt', '$rate%', const Color(0xFF0284C7),
              Icons.speed_rounded),
        ],
      ),
    );
  }

  Widget _buildEvidenceTab() {
    final all = SystemState.evidences;
    final filtered = all.where((ev) {
      final matchesOutcome =
          _outcomeFilter == 'ALL' || ev.outcome == _outcomeFilter;
      final q = _searchQuery.toLowerCase();
      final matchesSearch = q.isEmpty ||
          ev.actorName.toLowerCase().contains(q) ||
          ev.id.toLowerCase().contains(q) ||
          ev.sessionId.toLowerCase().contains(q);
      return matchesOutcome && matchesSearch;
    }).toList();

    return Column(
      children: [
        _buildKpiSummaryBar(all),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 240,
                height: 38,
                child: TextField(
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'Tìm tên, mã EV, phiên...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              ChoiceChip(
                label: const Text('Tất cả'),
                selected: _outcomeFilter == 'ALL',
                onSelected: (_) => setState(() => _outcomeFilter = 'ALL'),
              ),
              ChoiceChip(
                label: const Text('Thành công'),
                selected: _outcomeFilter == 'OPEN_SUCCESS',
                onSelected: (_) =>
                    setState(() => _outcomeFilter = 'OPEN_SUCCESS'),
              ),
              ChoiceChip(
                label: const Text('Từ chối'),
                selected: _outcomeFilter == 'DENIED',
                onSelected: (_) => setState(() => _outcomeFilter = 'DENIED'),
              ),
              ChoiceChip(
                label: const Text('Lỗi kết nối'),
                selected: _outcomeFilter == 'UNKNOWN',
                onSelected: (_) => setState(() => _outcomeFilter = 'UNKNOWN'),
              ),
              OutlinedButton.icon(
                onPressed: _isSyncing ? null : _handleCloudSync,
                icon: _isSyncing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cloud_upload_rounded, size: 17),
                label: const Text('Đồng bộ Cloud'),
              ),
              OutlinedButton.icon(
                onPressed: all.isEmpty ? null : _handleExportCsv,
                icon: const Icon(Icons.table_view_rounded, size: 17),
                label: const Text('Xuất CSV'),
              ),
              IconButton(
                tooltip: 'Xóa toàn bộ lịch sử',
                onPressed: all.isEmpty
                    ? null
                    : () async {
                        await SystemState.clearAllEvidences();
                      },
                icon: const Icon(Icons.delete_outline_rounded, color: Colors.red),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(
                  child: Text(
                    'Chưa có bản ghi bằng chứng nào.\nKhi SL App trên điện thoại mở khóa và có mạng, dữ liệu sẽ tự động hiển thị tại đây.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey, fontSize: 15),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: filtered.length,
                  itemBuilder: (context, idx) {
                    final ev = filtered[idx];
                    Color color = const Color(0xFF16A34A);
                    IconData icon = Icons.verified_rounded;

                    if (ev.outcome == 'DENIED') {
                      color = const Color(0xFFDC2626);
                      icon = Icons.block_rounded;
                    } else if (ev.outcome == 'UNKNOWN') {
                      color = const Color(0xFFD97706);
                      icon = Icons.help_rounded;
                    }

                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        leading: Icon(icon, color: color, size: 32),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '[${ev.id}] ${ev.lockerId} • ${ev.outcome} (${ev.rtcTime})',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: color,
                                ),
                              ),
                            ),
                            Icon(
                              ev.isSynced
                                  ? Icons.cloud_done_rounded
                                  : Icons.sd_storage_rounded,
                              size: 18,
                              color: ev.isSynced ? Colors.blue : Colors.grey,
                            ),
                          ],
                        ),
                        subtitle: Text(
                          'Người thực hiện: ${ev.actorName} • Phiên: ${ev.sessionId}\n'
                          'Cảm biến DOSON: ${ev.sensorState} • ${ev.note}',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        isThreeLine: true,
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSystemConfigTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: const [
        Card(
          child: ListTile(
            leading: Icon(Icons.architecture_rounded, size: 32),
            title: Text(
              'Kiến trúc phân tách SmartLocker (Windows Manager & Mobile SL App)',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              '1. SmartLocker Manager (Phần mềm Windows Native): Quản lý tập trung Locker, người dùng, quyền và bằng chứng.\n'
              '2. SL App (Smartphone Android/iOS): Quét mã QR xác định Target và kết nối cục bộ qua Wi-Fi ESP32 (192.168.4.1) để mở khóa không phụ thuộc Internet.\n'
              '3. Phần cứng ESP32 + Khóa DOSON + RTC DS1302: Tự xử lý lệnh, xác nhận cảm biến vật lý và ghi dấu thời gian thực.\n'
              '4. Đồng bộ không đồng bộ (Asynchronous Cloud Sync): SL App tự đẩy bằng chứng về Windows Manager qua Firebase Firestore ngay khi có kết nối mạng.',
            ),
            isThreeLine: true,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _buildLockersTab(),
      _buildUsersTab(),
      _buildEvidenceTab(),
      _buildSystemConfigTab(),
    ];

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        title: const Row(
          children: [
            Icon(Icons.desktop_windows_rounded, color: Color(0xFF38BDF8)),
            SizedBox(width: 10),
            Text('SmartLocker Manager • Hệ Thống Quản Lý Tập Trung (Windows)'),
          ],
        ),
      ),
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _selectedIndex,
            onDestinationSelected: (i) => setState(() => _selectedIndex = i),
            labelType: NavigationRailLabelType.all,
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.inventory_2_outlined),
                selectedIcon: Icon(Icons.inventory_2_rounded),
                label: Text('Lockers'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.people_outline_rounded),
                selectedIcon: Icon(Icons.people_rounded),
                label: Text('Người dùng'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.fact_check_outlined),
                selectedIcon: Icon(Icons.fact_check_rounded),
                label: Text('Bằng chứng'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings_rounded),
                label: Text('Cấu hình'),
              ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: pages[_selectedIndex]),
        ],
      ),
    );
  }
}
