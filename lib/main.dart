import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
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
// 0. LOGO THƯƠNG HIỆU SMARTLOCKER (DÙNG CHUNG CHO APP, LOGIN & TEM IN QR)
// =========================================================================
class SmartLockerLogo extends StatelessWidget {
  final double size;
  final bool showText;
  final bool lightText;

  const SmartLockerLogo({
    super.key,
    this.size = 44,
    this.showText = false,
    this.lightText = true,
  });

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF0EA5E9),
            Color(0xFF0284C7),
            Color(0xFF1E3A8A),
          ],
        ),
        borderRadius: BorderRadius.circular(size * 0.28),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0EA5E9).withValues(alpha: 0.35),
            blurRadius: size * 0.25,
            offset: Offset(0, size * 0.08),
          ),
        ],
        border: Border.all(
          color: const Color(0xFF7DD3FC).withValues(alpha: 0.55),
          width: 1.2,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            Icons.shield_outlined,
            size: size * 0.72,
            color: Colors.white.withValues(alpha: 0.22),
          ),
          Icon(
            Icons.lock_rounded,
            size: size * 0.46,
            color: Colors.white,
          ),
          Positioned(
            top: size * 0.17,
            right: size * 0.17,
            child: Container(
              width: size * 0.17,
              height: size * 0.17,
              decoration: BoxDecoration(
                color: const Color(0xFF34D399),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF0F172A), width: 1.2),
              ),
            ),
          ),
        ],
      ),
    );

    if (!showText) return badge;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        badge,
        SizedBox(width: size * 0.26),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'SmartLocker',
              style: TextStyle(
                fontSize: size * 0.44,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.3,
                color: lightText ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
            Text(
              'LOCAL SLCP SECURITY',
              style: TextStyle(
                fontSize: size * 0.21,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1,
                color: lightText
                    ? const Color(0xFF38BDF8)
                    : const Color(0xFF0284C7),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// =========================================================================
// 1. MÔ HÌNH DỮ LIỆU (MODELS) & CẤU HÌNH KỸ THUẬT ESP32
// =========================================================================
class UserRoleType {
  static const String techAdmin = 'TECH_ADMIN'; // Kỹ thuật / Nhà sản xuất
  static const String customerAdmin = 'CUSTOMER_ADMIN'; // Quản trị khách hàng
  static const String endUser = 'END_USER'; // Cán bộ / Nhân viên sử dụng tủ
}

class HardwareConfig {
  int pulseMs; // Thời gian cấp xung mở chốt DOSON (ms)
  int doorTimeoutMs; // Thời gian đếm ngược cảnh báo quên đóng cửa (ms)
  int alarmRepeatMs; // Chu kỳ kêu bíp còi Buzzer khi đóng không chặt (ms)
  String defaultIp; // IP Wi-Fi nội bộ mặc định của ESP32

  HardwareConfig({
    this.pulseMs = 2500,
    this.doorTimeoutMs = 20000,
    this.alarmRepeatMs = 1500,
    this.defaultIp = '192.168.4.1',
  });

  Map<String, dynamic> toJson() => {
        'pulseMs': pulseMs,
        'doorTimeoutMs': doorTimeoutMs,
        'alarmRepeatMs': alarmRepeatMs,
        'defaultIp': defaultIp,
        'autoSyncRtcOnOpen': true,
      };

  factory HardwareConfig.fromJson(Map<String, dynamic> json) => HardwareConfig(
        pulseMs: (json['pulseMs'] ?? 2500) is int
            ? json['pulseMs']
            : int.tryParse(json['pulseMs'].toString()) ?? 2500,
        doorTimeoutMs: (json['doorTimeoutMs'] ?? 20000) is int
            ? json['doorTimeoutMs']
            : int.tryParse(json['doorTimeoutMs'].toString()) ?? 20000,
        alarmRepeatMs: (json['alarmRepeatMs'] ?? 1500) is int
            ? json['alarmRepeatMs']
            : int.tryParse(json['alarmRepeatMs'].toString()) ?? 1500,
        defaultIp: (json['defaultIp'] ?? '192.168.4.1').toString(),
      );
}

class LockerUnit {
  final String id; // Mã định danh tủ (Target ID, VD: BOX-YTE-01)
  String qrToken; // Mã ngẫu nhiên nhúng trong QR (VD: SLQR-8F4A-92C1-7E0D)
  String name;
  String location;
  String ipAddress;
  String wifiSsid; // Tên mạng Wi-Fi cục bộ của tủ (VD: SmartLocker_BOX_01)
  String wifiPassword; // Mật khẩu Wi-Fi cục bộ của tủ
  bool isEnabled;
  String lastSensorState; // ENGAGED (0) | RELEASED (1)

  LockerUnit({
    required this.id,
    String? qrToken,
    required this.name,
    required this.location,
    required this.ipAddress,
    String? wifiSsid,
    this.wifiPassword = '12345678',
    this.isEnabled = true,
    this.lastSensorState = 'ENGAGED',
  })  : qrToken = (qrToken != null && qrToken.trim().isNotEmpty)
            ? qrToken.trim().toUpperCase()
            : generateRandomQrToken(),
        wifiSsid = (wifiSsid != null && wifiSsid.trim().isNotEmpty)
            ? wifiSsid.trim()
            : 'SmartLocker_${id.replaceAll('-', '_')}';

  static String generateRandomQrToken() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rnd = Random.secure();
    String block(int len) =>
        List.generate(len, (_) => chars[rnd.nextInt(chars.length)]).join();
    return 'SLQR-${block(4)}-${block(4)}-${block(4)}';
  }

  bool get isReleased =>
      lastSensorState == 'RELEASED' ||
      lastSensorState == 'OPEN' ||
      lastSensorState == '1';

  String get dosonSensorLabel =>
      isReleased ? '1 • RELEASED (Đã nhả chốt)' : '0 • ENGAGED (Đã gài khóa)';

  Map<String, dynamic> toJson() => {
        'id': id,
        'qrToken': qrToken,
        'name': name,
        'location': location,
        'ipAddress': ipAddress,
        'wifiSsid': wifiSsid,
        'wifiPassword': wifiPassword,
        'isEnabled': isEnabled,
        'lastSensorState': lastSensorState,
      };

  factory LockerUnit.fromJson(Map<String, dynamic> json) {
    final rawSensor = (json['lastSensorState'] ?? 'ENGAGED').toString();
    final normalizedSensor =
        (rawSensor == 'OPEN' || rawSensor == 'RELEASED' || rawSensor == '1')
            ? 'RELEASED'
            : 'ENGAGED';
    final id = (json['id'] ?? 'BOX-YTE-01').toString();
    return LockerUnit(
      id: id,
      qrToken: json['qrToken']?.toString(),
      name: json['name'] ?? 'Tủ Thiết Bị Y Tế 01',
      location: json['location'] ?? 'Phòng Thực Hành Điện Tử',
      ipAddress: json['ipAddress'] ?? '192.168.4.1',
      wifiSsid: json['wifiSsid']?.toString() ??
          'SmartLocker_${id.replaceAll('-', '_')}',
      wifiPassword: json['wifiPassword']?.toString() ?? '12345678',
      isEnabled: json['isEnabled'] ?? true,
      lastSensorState: normalizedSensor,
    );
  }
}

class AppUser {
  final String id;
  final String username;
  final String password;
  final String fullName;
  final String role;
  final String accountType; // TECH_ADMIN | CUSTOMER_ADMIN | END_USER
  bool hasAccess;
  bool allowAllLockers;
  List<String> allowedLockerIds;

  AppUser({
    required this.id,
    required this.username,
    required this.password,
    required this.fullName,
    required this.role,
    this.accountType = UserRoleType.endUser,
    this.hasAccess = true,
    this.allowAllLockers = false,
    List<String>? allowedLockerIds,
  }) : allowedLockerIds = allowedLockerIds ?? [];

  bool get isTechAdmin => accountType == UserRoleType.techAdmin;
  bool get isCustomerAdmin => accountType == UserRoleType.customerAdmin;
  bool get isAnyAdmin => isTechAdmin || isCustomerAdmin;

  bool canOpenLocker(String lockerId) {
    if (!hasAccess) return false;
    if (isTechAdmin || isCustomerAdmin || allowAllLockers) return true;
    return allowedLockerIds
        .map((e) => e.toUpperCase())
        .contains(lockerId.toUpperCase());
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'password': password,
        'fullName': fullName,
        'role': role,
        'accountType': accountType,
        'isAdmin': isAnyAdmin,
        'hasAccess': hasAccess,
        'allowAllLockers': allowAllLockers,
        'allowedLockerIds': allowedLockerIds,
      };

  factory AppUser.fromJson(Map<String, dynamic> json) {
    String resolvedType = (json['accountType'] ?? '').toString();
    if (resolvedType.isEmpty) {
      resolvedType = (json['isAdmin'] == true)
          ? UserRoleType.customerAdmin
          : UserRoleType.endUser;
    }
    final rawAllowed = json['allowedLockerIds'];
    final allowedList = rawAllowed is List
        ? rawAllowed.map((e) => e.toString()).toList()
        : <String>[];

    return AppUser(
      id: json['id'] ?? 'USR-001',
      username: (json['username'] ?? '').toString(),
      password: (json['password'] ?? '').toString(),
      fullName: json['fullName'] ?? 'Người dùng',
      role: json['role'] ?? 'Nhân viên sử dụng',
      accountType: resolvedType,
      hasAccess: json['hasAccess'] ?? true,
      allowAllLockers: json['allowAllLockers'] ??
          (resolvedType != UserRoleType.endUser || allowedList.isEmpty),
      allowedLockerIds: allowedList,
    );
  }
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
        actorName: json['actorName'] ?? 'SYSTEM',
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
  final String sensorState; // ENGAGED | RELEASED
  final bool isStuck;
  final bool isTimeout;
  final bool isRtcError;
  final String rtcTime;

  const HardwareLiveStatus({
    this.isOnline = false,
    this.sensorState = 'ENGAGED',
    this.isStuck = false,
    this.isTimeout = false,
    this.isRtcError = false,
    this.rtcTime = '--/--/---- --:--:--',
  });

  bool get isReleased =>
      sensorState == 'RELEASED' || sensorState == 'OPEN' || sensorState == '1';

  String get dosonSensorLabel =>
      isReleased ? '1 • RELEASED (Đã nhả chốt)' : '0 • ENGAGED (Đã gài khóa)';
}

// =========================================================================
// 2. WIDGET HIỂN THỊ TEM MÃ QR CHUẨN QUỐC TẾ (QR_FLUTTER)
// =========================================================================
class QrCodeWidget extends StatelessWidget {
  final String data;
  final double size;

  const QrCodeWidget({
    super.key,
    required this.data,
    this.size = 220,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.blueGrey.shade200, width: 1.5),
      ),
      child: QrImageView(
        data: data.trim(),
        version: QrVersions.auto,
        size: size,
        backgroundColor: Colors.white,
      ),
    );
  }
}

// =========================================================================
// 3. QUẢN LÝ TRẠNG THÁI TẬP TRUNG + ĐỒNG BỘ FIREBASE & CẤU HÌNH NVS
// =========================================================================
class SystemState extends ChangeNotifier {
  static final SystemState instance = SystemState._internal();
  SystemState._internal();

  static const String _kEvidencesKey = 'sl_evidences_v10';
  static const String _kUsersKey = 'sl_users_v10';
  static const String _kLockersKey = 'sl_lockers_v10';
  static const String _kHwConfigKey = 'sl_hw_config_v10';
  static const String _kLoggedInUserIdKey = 'sl_logged_in_uid_v10';

  static HardwareLiveStatus liveStatus = const HardwareLiveStatus();
  static HardwareConfig hwConfig = HardwareConfig();
  static StreamSubscription<dynamic>? _cloudEvidenceSub;
  static StreamSubscription<dynamic>? _cloudConfigSub;
  static bool _isBulkSyncRunning = false;
  static String? loggedInUserId;
  static bool previewMobileOnWindows = false;
  static String? activeTargetLockerId;

  static final List<LockerUnit> lockers = [
    LockerUnit(
      id: 'BOX-YTE-01',
      name: 'Tủ Thiết Bị Y Tế 01',
      location: 'Phòng Thực Hành Điện Tử',
      ipAddress: '192.168.4.1',
      wifiSsid: 'SmartLocker_BOX_01',
      isEnabled: true,
    ),
  ];

  // Không hardcode tài khoản/mật khẩu trong mã nguồn — đọc từ Storage / Firestore
  static final List<AppUser> users = [];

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

  static LockerUnit? findLockerByCodeOrId(String input) {
    final clean = input.trim().toUpperCase();
    if (clean.isEmpty) return null;
    for (final l in lockers) {
      if (l.qrToken.toUpperCase() == clean || l.id.toUpperCase() == clean) {
        return l;
      }
    }
    return null;
  }

  static void setActiveTargetLocker(String? lockerId) {
    activeTargetLockerId = lockerId;
  }

  static Future<void> syncUsersAndLockersFromCloud() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('system_config')
          .doc('global')
          .get()
          .timeout(const Duration(seconds: 3));
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        if (data['users'] is List) {
          final list = data['users'] as List<dynamic>;
          if (list.isNotEmpty) {
            users
              ..clear()
              ..addAll(list
                  .map((e) => AppUser.fromJson(Map<String, dynamic>.from(e))));
          }
        }
        if (data['lockers'] is List) {
          final list = data['lockers'] as List<dynamic>;
          if (list.isNotEmpty) {
            lockers
              ..clear()
              ..addAll(list.map(
                  (e) => LockerUnit.fromJson(Map<String, dynamic>.from(e))));
          }
        }
        if (data['hwConfig'] is Map) {
          hwConfig = HardwareConfig.fromJson(
              Map<String, dynamic>.from(data['hwConfig']));
        }
        await saveAllToLocal();
        instance.notifyListeners();
      }
    } catch (_) {}
  }

  static Future<void> initFromStorage() async {
    final prefs = await SharedPreferences.getInstance();
    loggedInUserId = prefs.getString(_kLoggedInUserIdKey);

    final rawConfig = prefs.getString(_kHwConfigKey);
    if (rawConfig != null && rawConfig.isNotEmpty) {
      hwConfig = HardwareConfig.fromJson(jsonDecode(rawConfig));
    }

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

    await syncUsersAndLockersFromCloud();
  }

  static Future<void> saveAllToLocal() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kHwConfigKey, jsonEncode(hwConfig.toJson()));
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

  static Future<void> logSystemChangeOrError({
    required String actorName,
    required String outcome,
    required String note,
    String lockerId = 'SYSTEM',
    String sensorState = 'CONFIG_STATE',
  }) async {
    final fallbackLocker = LockerUnit(
      id: lockerId,
      name: 'Hệ thống quản trị',
      location: 'SmartLocker Manager',
      ipAddress: hwConfig.defaultIp,
    );
    await recordEvidence(
      locker: fallbackLocker,
      actorName: actorName,
      sessionId: 'SYS-${1000 + Random().nextInt(8999)}',
      command: 'SYSTEM_AUDIT',
      outcome: outcome,
      rtcTime: formatFullDateTime(DateTime.now()),
      sensorState: sensorState,
      note: note,
    );
  }

  static Future<AppUser?> authenticate(
    String username,
    String password, {
    required bool isWindowsPortal,
  }) async {
    final uInput = username.trim().toLowerCase();
    final pInput = password.trim();
    if (uInput.isEmpty || pInput.isEmpty) return null;

    await syncUsersAndLockersFromCloud();

    for (final user in users) {
      if (user.username.trim().toLowerCase() == uInput &&
          user.password == pInput) {
        if (isWindowsPortal && user.accountType == UserRoleType.endUser) {
          await logSystemChangeOrError(
            actorName: '${user.fullName} (@${user.username})',
            outcome: 'AUTH_ERROR',
            note:
                'Chặn đăng nhập Windows Manager: Tài khoản nhân viên chỉ dùng trên SL App',
            sensorState: 'PORTAL_DENIED',
          );
          return null;
        }

        loggedInUserId = user.id;
        previewMobileOnWindows = false;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_kLoggedInUserIdKey, user.id);
        instance.notifyListeners();
        return user;
      }
    }

    await logSystemChangeOrError(
      actorName: username.trim(),
      outcome: 'AUTH_ERROR',
      note:
          'Đăng nhập thất bại trên ${isWindowsPortal ? "Windows Manager" : "SL App"}',
      sensorState: 'LOGIN_REJECTED',
    );
    return null;
  }

  static Future<void> bootstrapInitialAdmin({
    required String fullName,
    required String username,
    required String password,
    required String accountType,
  }) async {
    final newUser = AppUser(
      id: accountType == UserRoleType.techAdmin ? 'USR-TECH' : 'USR-ADMIN',
      username: username.trim(),
      password: password.trim(),
      fullName: fullName.trim(),
      role: accountType == UserRoleType.techAdmin
          ? 'Kỹ thuật & Bảo trì phần cứng'
          : 'Quản lý vận hành tủ',
      accountType: accountType,
      hasAccess: true,
      allowAllLockers: true,
    );
    users.add(newUser);
    loggedInUserId = newUser.id;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLoggedInUserIdKey, newUser.id);
    await saveAllToLocal();
    await pushConfigToCloud(
        actorName: '${newUser.fullName} (@${newUser.username})');
    instance.notifyListeners();
  }

  static Future<void> logout() async {
    loggedInUserId = null;
    previewMobileOnWindows = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kLoggedInUserIdKey);
    instance.notifyListeners();
  }

  static void toggleWindowsPreviewMobile(bool value) {
    previewMobileOnWindows = value;
    instance.notifyListeners();
  }

  static Future<bool> pushConfigToCloud({String? actorName}) async {
    try {
      await FirebaseFirestore.instance
          .collection('system_config')
          .doc('global')
          .set({
        'users': users.map((e) => e.toJson()).toList(),
        'lockers': lockers.map((e) => e.toJson()).toList(),
        'hwConfig': hwConfig.toJson(),
        'updatedAt': FieldValue.serverTimestamp(),
      }).timeout(const Duration(seconds: 4));
      return true;
    } catch (e) {
      if (actorName != null) {
        await logSystemChangeOrError(
          actorName: actorName,
          outcome: 'SYNC_ERROR',
          note: 'Lỗi đồng bộ cấu hình lên Firebase Cloud ($e)',
          sensorState: 'CLOUD_OFFLINE',
        );
      }
      return false;
    }
  }

  static Future<bool> pushHardwareConfigDirectlyToEsp32({
    required String ipAddress,
    required String actorName,
  }) async {
    try {
      final uri = Uri.parse('http://$ipAddress/slcp/config');
      final response = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              ...hwConfig.toJson(),
              'actorName': actorName,
              'syncTime': formatFullDateTime(DateTime.now()),
            }),
          )
          .timeout(const Duration(seconds: 3));

      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<String?> triggerTestLatchOnly({
    required String ipAddress,
  }) async {
    try {
      final uri = Uri.parse('http://$ipAddress/slcp/test-latch');
      final response = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'syncTime': formatFullDateTime(DateTime.now()),
              'config': hwConfig.toJson(),
            }),
          )
          .timeout(const Duration(seconds: 4));

      if (response.statusCode == 200) return null;
      return 'ESP32 báo lỗi HTTP ${response.statusCode}';
    } catch (_) {
      return 'Chưa kết nối Wi-Fi tới ESP32 ($ipAddress).';
    }
  }

  static void startCloudListener({required bool isManager}) {
    _cloudEvidenceSub?.cancel();
    _cloudConfigSub?.cancel();
    try {
      if (isManager) {
        _cloudEvidenceSub = FirebaseFirestore.instance
            .collection('evidences')
            .orderBy('syncedAt', descending: true)
            .limit(250)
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
      }

      _cloudConfigSub = FirebaseFirestore.instance
          .collection('system_config')
          .doc('global')
          .snapshots()
          .listen((doc) async {
        if (!doc.exists || doc.data() == null) return;
        final data = doc.data()!;
        bool updated = false;
        if (data['hwConfig'] is Map) {
          hwConfig = HardwareConfig.fromJson(
              Map<String, dynamic>.from(data['hwConfig']));
          updated = true;
        }
        if (data['users'] is List) {
          final list = data['users'] as List<dynamic>;
          if (list.isNotEmpty) {
            users
              ..clear()
              ..addAll(list
                  .map((e) => AppUser.fromJson(Map<String, dynamic>.from(e))));
            updated = true;
          }
        }
        if (!isManager && data['lockers'] is List) {
          final list = data['lockers'] as List<dynamic>;
          if (list.isNotEmpty) {
            lockers
              ..clear()
              ..addAll(list.map(
                  (e) => LockerUnit.fromJson(Map<String, dynamic>.from(e))));
            updated = true;
          }
        }
        if (updated) {
          await saveAllToLocal();
          instance.notifyListeners();
        }
      }, onError: (_) {});
    } catch (_) {}
  }

  static void stopCloudListener() {
    _cloudEvidenceSub?.cancel();
    _cloudConfigSub?.cancel();
  }

  static Future<void> updateLiveHardwareStatus(
    HardwareLiveStatus newStatus, {
    String? lockerId,
  }) async {
    liveStatus = newStatus;
    if (newStatus.isOnline && lockers.isNotEmpty) {
      final idx = lockerId != null
          ? lockers.indexWhere((l) => l.id == lockerId)
          : 0;
      if (idx != -1) {
        lockers[idx].lastSensorState = newStatus.sensorState;
      }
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
    final randPart = 10 + Random().nextInt(89);
    final newId = 'EV-$timestampSuffix$randPart';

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
      }).timeout(const Duration(seconds: 4));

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
    if (_isBulkSyncRunning) return 0;
    final pendingList = evidences.where((e) => !e.isSynced).toList();
    if (pendingList.isEmpty) return 0;

    _isBulkSyncRunning = true;
    int syncedCount = 0;
    try {
      for (final item in pendingList) {
        final ok = await syncSingleToFirebase(item);
        if (ok) {
          syncedCount++;
        } else {
          break;
        }
      }
    } finally {
      _isBulkSyncRunning = false;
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
    buffer.writeln('Thoi_Gian,Ma_Tu,Nguoi_Thuc_Hien,Su_Kien,Cam_Bien,Chi_Tiet');
    for (final ev in evidences) {
      final cleanNote = ev.note.replaceAll(',', ';');
      buffer.writeln(
          '${ev.rtcTime},${ev.lockerId},"${ev.actorName}",${ev.outcome},${ev.sensorState},"$cleanNote"');
    }
    return buffer.toString();
  }
}

// =========================================================================
// 4. ROOT APP — TỰ ĐỘNG PHÂN TÁCH WINDOWS MANAGER & MOBILE SL APP
// =========================================================================
class SmartLockerRootApp extends StatefulWidget {
  const SmartLockerRootApp({super.key});

  @override
  State<SmartLockerRootApp> createState() => _SmartLockerRootAppState();
}

class _SmartLockerRootAppState extends State<SmartLockerRootApp>
    with WidgetsBindingObserver {
  Timer? _pollingTimer;
  Timer? _autoSyncTimer;

  bool get _isWindowsDesktop =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemState.instance.addListener(_onGlobalStateChanged);
    _startHardwarePolling();
    SystemState.startCloudListener(isManager: _isWindowsDesktop);

    if (!_isWindowsDesktop) {
      SystemState.syncAllPendingToFirebase();
      _autoSyncTimer = Timer.periodic(
        const Duration(seconds: 6),
        (_) => SystemState.syncAllPendingToFirebase(),
      );
    } else if (SystemState.users.isNotEmpty) {
      SystemState.pushConfigToCloud();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_isWindowsDesktop) {
      SystemState.syncAllPendingToFirebase();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SystemState.instance.removeListener(_onGlobalStateChanged);
    _pollingTimer?.cancel();
    _autoSyncTimer?.cancel();
    SystemState.stopCloudListener();
    super.dispose();
  }

  void _onGlobalStateChanged() {
    if (mounted) setState(() {});
  }

  void _startHardwarePolling() {
    _pollOnce();
    _pollingTimer = Timer.periodic(
      const Duration(milliseconds: 2500),
      (_) => _pollOnce(),
    );
  }

  Future<void> _pollOnce() async {
    LockerUnit? targetLocker;
    if (SystemState.activeTargetLockerId != null) {
      final idx = SystemState.lockers
          .indexWhere((l) => l.id == SystemState.activeTargetLockerId);
      if (idx != -1) {
        targetLocker = SystemState.lockers[idx];
      }
    }
    targetLocker ??= SystemState.lockers.isNotEmpty
        ? SystemState.lockers.first
        : LockerUnit(
            id: 'BOX-YTE-01',
            name: 'Tủ Thiết Bị Y Tế 01',
            location: 'Phòng Thực Hành Điện Tử',
            ipAddress: SystemState.hwConfig.defaultIp,
          );

    try {
      final res = await http
          .get(Uri.parse('http://${targetLocker.ipAddress}/slcp/status'))
          .timeout(const Duration(milliseconds: 1800));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final sensor =
            (data['sensorState'] ?? data['sensor_state'] ?? 'CLOSED')
                .toString();
        final isReleased =
            sensor == 'OPEN' || sensor == 'RELEASED' || sensor == '1';
        await SystemState.updateLiveHardwareStatus(
          HardwareLiveStatus(
            isOnline: true,
            sensorState: isReleased ? 'RELEASED' : 'ENGAGED',
            isStuck: data['isStuck'] == true,
            isTimeout: data['isTimeout'] == true,
            isRtcError: data['isRtcError'] == true,
            rtcTime: (data['rtcTime'] ?? data['rtc_time'] ?? '').toString(),
          ),
          lockerId: targetLocker.id,
        );

        // SLCP Reconciliation: Đồng bộ hàng đợi sự kiện/bằng chứng từ ESP32 về App
        if (data['events'] is List) {
          final events = data['events'] as List<dynamic>;
          for (final rawEv in events) {
            final ev = Map<String, dynamic>.from(rawEv);
            await SystemState.recordEvidence(
              locker: targetLocker,
              actorName: (ev['actorName'] ?? 'SYSTEM').toString(),
              sessionId: (ev['sessionId'] ?? 'HW-EVENT').toString(),
              command: 'HARDWARE_MONITOR',
              outcome: (ev['outcome'] ?? 'DOOR_TIMEOUT').toString(),
              rtcTime: (ev['rtcTime'] ??
                      SystemState.formatFullDateTime(DateTime.now()))
                  .toString(),
              sensorState: (ev['sensorState'] ?? 'UNLATCHED').toString(),
              note: (ev['note'] ?? 'Sự cố thiết bị từ ESP32').toString(),
            );
          }
        }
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
    AppUser? activeUser;
    if (SystemState.loggedInUserId != null) {
      final idx = SystemState.users
          .indexWhere((u) => u.id == SystemState.loggedInUserId);
      if (idx != -1) {
        activeUser = SystemState.users[idx];
      }
    }

    Widget homeScreen;
    if (activeUser == null) {
      homeScreen = UnifiedLoginScreen(isWindowsPortal: _isWindowsDesktop);
    } else if (_isWindowsDesktop && !SystemState.previewMobileOnWindows) {
      homeScreen = ManagerDashboardScreen(currentUser: activeUser);
    } else {
      homeScreen = SlAppUserScreen(
        currentUser: activeUser,
        isWindowsPreview: _isWindowsDesktop,
      );
    }

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: _isWindowsDesktop
          ? 'SmartLocker Manager (Windows)'
          : 'SmartLocker • SL App',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF0284C7),
        scaffoldBackgroundColor: const Color(0xFFF1F5F9),
      ),
      home: homeScreen,
    );
  }
}

// =========================================================================
// 5. MÀN HÌNH ĐĂNG NHẬP TẬP TRUNG (KHÔNG HARDCODE TÀI KHOẢN/MẬT KHẨU)
// =========================================================================
class UnifiedLoginScreen extends StatefulWidget {
  final bool isWindowsPortal;
  const UnifiedLoginScreen({super.key, required this.isWindowsPortal});

  @override
  State<UnifiedLoginScreen> createState() => _UnifiedLoginScreenState();
}

class _UnifiedLoginScreenState extends State<UnifiedLoginScreen> {
  final TextEditingController _userCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();
  bool _obscurePass = true;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final user = await SystemState.authenticate(
      _userCtrl.text,
      _passCtrl.text,
      isWindowsPortal: widget.isWindowsPortal,
    );
    if (!mounted) return;

    setState(() => _isLoading = false);
    if (user == null) {
      setState(() {
        _errorMessage = widget.isWindowsPortal
            ? 'Sai thông tin đăng nhập hoặc tài khoản chưa được cấp quyền truy cập SmartLocker Manager.'
            : 'Sai tên đăng nhập hoặc mật khẩu. Vui lòng kiểm tra lại tài khoản được cấp.';
      });
    }
  }

  void _showFirstTimeAdminSetupDialog() {
    final nameCtrl = TextEditingController();
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    String selectedType = UserRoleType.customerAdmin;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Khởi tạo tài khoản quản trị hệ thống'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Hệ thống chưa có tài khoản nào trên máy và Cloud. Tạo tài khoản quản trị đầu tiên của bạn:',
                  style: TextStyle(fontSize: 12.5, color: Colors.blueGrey),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Họ và tên'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: userCtrl,
                  decoration: const InputDecoration(labelText: 'Tên đăng nhập'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Mật khẩu'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selectedType,
                  decoration: const InputDecoration(
                    labelText: 'Vai trò cổng quản lý',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: UserRoleType.customerAdmin,
                      child: Text('Quản trị Khách hàng (Operations)'),
                    ),
                    DropdownMenuItem(
                      value: UserRoleType.techAdmin,
                      child: Text('Kỹ thuật viên (Hardware & Config)'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => selectedType = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty ||
                    userCtrl.text.trim().isEmpty ||
                    passCtrl.text.trim().isEmpty) {
                  return;
                }
                await SystemState.bootstrapInitialAdmin(
                  fullName: nameCtrl.text,
                  username: userCtrl.text,
                  password: passCtrl.text,
                  accountType: selectedType,
                );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Tạo & Đăng nhập'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWin = widget.isWindowsPortal;
    final hasNoUsersYet = SystemState.users.isEmpty;

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF0F172A),
              Color(0xFF1E293B),
              Color(0xFF0C4A6E),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: Card(
                  elevation: 12,
                  shadowColor: Colors.black45,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SmartLockerLogo(size: 64),
                        const SizedBox(height: 16),
                        Text(
                          isWin ? 'SmartLocker Manager' : 'SmartLocker SL App',
                          style: const TextStyle(
                            fontSize: 23,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          isWin
                              ? 'Cổng quản trị thiết bị & phân quyền mở tủ'
                              : 'Mở khóa tủ an toàn qua kết nối Wi-Fi nội bộ',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey.shade600,
                          ),
                        ),
                        const SizedBox(height: 24),
                        TextField(
                          controller: _userCtrl,
                          textInputAction: TextInputAction.next,
                          decoration: InputDecoration(
                            labelText: 'Tên đăng nhập',
                            prefixIcon:
                                const Icon(Icons.account_circle_outlined),
                            filled: true,
                            fillColor: const Color(0xFFF8FAFC),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _passCtrl,
                          obscureText: _obscurePass,
                          onSubmitted: (_) => _handleLogin(),
                          decoration: InputDecoration(
                            labelText: 'Mật khẩu',
                            prefixIcon: const Icon(Icons.key_rounded),
                            filled: true,
                            fillColor: const Color(0xFFF8FAFC),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscurePass
                                    ? Icons.visibility_off_rounded
                                    : Icons.visibility_rounded,
                              ),
                              onPressed: () =>
                                  setState(() => _obscurePass = !_obscurePass),
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                        if (_errorMessage != null) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(12),
                              border:
                                  Border.all(color: const Color(0xFFFCA5A5)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.error_outline_rounded,
                                    color: Color(0xFFDC2626), size: 20),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _errorMessage!,
                                    style: const TextStyle(
                                      color: Color(0xFF991B1B),
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 22),
                        SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF0284C7),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: _isLoading ? null : _handleLogin,
                            icon: _isLoading
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.login_rounded),
                            label: Text(
                              _isLoading ? 'ĐANG XÁC THỰC...' : 'ĐĂNG NHẬP',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ),
                        if (isWin && hasNoUsersYet) ...[
                          const SizedBox(height: 14),
                          TextButton.icon(
                            onPressed: _showFirstTimeAdminSetupDialog,
                            icon: const Icon(Icons.person_add_alt_1_rounded,
                                size: 18),
                            label: const Text(
                              'Khởi tạo tài khoản quản trị lần đầu',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// =========================================================================
// 6. MÀN HÌNH QUÉT MÃ QR CAMERA (MOBILE SCANNER)
// =========================================================================
class QrScannerPage extends StatefulWidget {
  const QrScannerPage({super.key});

  @override
  State<QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends State<QrScannerPage> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    facing: CameraFacing.back,
    torchEnabled: false,
  );
  bool _hasScanned = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _extractQrCode(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
      try {
        final decoded = jsonDecode(trimmed) as Map<String, dynamic>;
        final code = decoded['qrToken'] ??
            decoded['lockerId'] ??
            decoded['box_id'] ??
            decoded['id'];
        if (code != null && code.toString().isNotEmpty) {
          return code.toString().trim().toUpperCase();
        }
      } catch (_) {}
    }
    return trimmed.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        title: const Text('Quét mã QR trên tủ'),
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
            errorBuilder: (context, error, child) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Không mở được Camera (${error.errorCode.name}).\nHãy kiểm tra Cài đặt → SL App → Bật quyền Camera trên điện thoại.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ),
              );
            },
            onDetect: (capture) {
              if (_hasScanned) return;
              final barcodes = capture.barcodes;
              for (final barcode in barcodes) {
                final raw = barcode.rawValue;
                if (raw != null && raw.trim().isNotEmpty) {
                  _hasScanned = true;
                  final scanned = _extractQrCode(raw);
                  _controller.stop();
                  if (mounted) {
                    Navigator.of(context).pop(scanned);
                  }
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
                borderRadius: BorderRadius.circular(22),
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
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Text(
                'Đưa khung hình vào tem mã QR dán trên cửa tủ SmartLocker',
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
// 7. SL APP (GIAO DIỆN TINH GỌN, ĐẸP MẮT CHO NGƯỜI DÙNG & ADMIN)
// =========================================================================
enum LayerStepStatus { idle, running, passed, failed }

class ExecutionTrace {
  LayerStepStatus connection = LayerStepStatus.idle;
  String connectionDetail = 'Chờ khởi tạo kết nối Wi-Fi nội bộ (192.168.4.1)';

  LayerStepStatus session = LayerStepStatus.idle;
  String sessionDetail = 'Chưa tạo mã phiên SLCP';

  LayerStepStatus authorization = LayerStepStatus.idle;
  String authorizationDetail = 'Chưa kiểm tra quyền truy cập tủ';

  LayerStepStatus physicalOp = LayerStepStatus.idle;
  String physicalOpDetail = 'Chưa gửi xung kích Relay DOSON & cấu hình NVS';

  LayerStepStatus evidence = LayerStepStatus.idle;
  String evidenceDetail = 'Chưa thu nhận bằng chứng cảm biến & RTC DS1302';
}

class SlAppUserScreen extends StatefulWidget {
  final AppUser currentUser;
  final bool isWindowsPreview;

  const SlAppUserScreen({
    super.key,
    required this.currentUser,
    this.isWindowsPreview = false,
  });

  @override
  State<SlAppUserScreen> createState() => _SlAppUserScreenState();
}

class _SlAppUserScreenState extends State<SlAppUserScreen> {
  final TextEditingController _qrController = TextEditingController();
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
    if (widget.isWindowsPreview) {
      final picked = await showDialog<LockerUnit>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('SVL • Mô phỏng quét tem QR trên Windows'),
          children: SystemState.lockers
              .map(
                (l) => SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, l),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                        '${l.id} (${l.name}) — Wi-Fi: ${l.wifiSsid} — QR: ${l.qrToken}'),
                  ),
                ),
              )
              .toList(),
        ),
      );
      if (picked != null && mounted) {
        SystemState.setActiveTargetLocker(picked.id);
        setState(() => _qrController.text = picked.qrToken);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content:
                  Text('Đã chọn tủ: ${picked.id} (${picked.wifiSsid})')),
        );
      }
      return;
    }

    final scannedCode = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScannerPage()),
    );
    if (!mounted) return;
    if (scannedCode != null && scannedCode.isNotEmpty) {
      final matched = SystemState.findLockerByCodeOrId(scannedCode);
      SystemState.setActiveTargetLocker(matched?.id);
      setState(() {
        _qrController.text = scannedCode;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(matched != null
              ? 'Đã nhận diện tủ: ${matched.id} (${matched.wifiSsid})'
              : 'Đã quét mã: $scannedCode'),
        ),
      );
    }
  }

  Future<void> _syncToManagerCloud() async {
    setState(() => _isSyncing = true);
    final pendingBefore =
        SystemState.evidences.where((e) => !e.isSynced).length;
    final count = await SystemState.syncAllPendingToFirebase();
    if (!mounted) return;
    setState(() => _isSyncing = false);

    String msg;
    if (pendingBefore == 0) {
      msg = 'Tất cả lịch sử đóng/mở tủ đã đồng bộ lên hệ thống!';
    } else if (count > 0) {
      msg = 'Đã đồng bộ $count/$pendingBefore lượt mở tủ lên Cloud!';
    } else {
      msg =
          'Chưa đồng bộ được $pendingBefore bản ghi (kết nối Internet để đồng bộ).';
    }

    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _runOpenSequence() async {
    if (_isExecuting) return;

    final user = widget.currentUser;
    final inputCode = _qrController.text.trim().toUpperCase();
    if (inputCode.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('Vui lòng quét mã QR trên tủ hoặc nhập ID tủ trước khi mở!'),
        ),
      );
      return;
    }

    final locker = SystemState.findLockerByCodeOrId(inputCode);
    if (locker == null) {
      await SystemState.logSystemChangeOrError(
        actorName: user.fullName,
        outcome: 'TARGET_ERROR',
        lockerId: inputCode,
        note: 'Quét mã QR hoặc nhập ID tủ không tồn tại: $inputCode',
        sensorState: 'UNKNOWN_TARGET',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Mã QR hoặc ID tủ "$inputCode" không tồn tại trong hệ thống!'),
        ),
      );
      return;
    }

    SystemState.setActiveTargetLocker(locker.id);
    final openedViaQr = inputCode == locker.qrToken.toUpperCase();
    final sessionId = 'SES-${10000 + Random().nextInt(89999)}';
    final requestId =
        'REQ-${DateTime.now().millisecondsSinceEpoch}-${100 + Random().nextInt(899)}';

    setState(() {
      _isExecuting = true;
      _trace = ExecutionTrace()
        ..connection = LayerStepStatus.running
        ..connectionDetail =
            'Đang kiểm tra kênh Wi-Fi cục bộ (${locker.wifiSsid} • ${locker.ipAddress})...';
    });

    await Future.delayed(const Duration(milliseconds: 150));
    if (!mounted) return;

    setState(() {
      _trace.session = LayerStepStatus.passed;
      _trace.sessionDetail =
          'Phiên SLCP $sessionId (Req: $requestId) • Target: ${locker.id}';
      _trace.authorization = LayerStepStatus.running;
      _trace.authorizationDetail =
          'Đang xác thực quyền mở tủ ${locker.id} của ${user.fullName}...';
    });

    await Future.delayed(const Duration(milliseconds: 150));
    if (!mounted) return;

    if (!locker.isEnabled || !user.hasAccess || !user.canOpenLocker(locker.id)) {
      String reason;
      if (!locker.isEnabled) {
        reason = 'Tủ ${locker.id} đang bị khóa quản trị';
      } else if (!user.hasAccess) {
        reason = 'Tài khoản ${user.fullName} đã bị khóa quyền mở tủ';
      } else {
        reason =
            'Tài khoản ${user.fullName} không được cấp quyền mở tủ ${locker.id}';
      }

      setState(() {
        _isExecuting = false;
        _trace.connection = LayerStepStatus.passed;
        _trace.connectionDetail = 'Sẵn sàng kênh điều khiển cục bộ';
        _trace.authorization = LayerStepStatus.failed;
        _trace.authorizationDetail = reason;
        _trace.physicalOp = LayerStepStatus.failed;
        _trace.physicalOpDetail = 'Chặn kích Relay DOSON để bảo vệ an toàn';
        _trace.evidence = LayerStepStatus.passed;
        _trace.evidenceDetail = 'Đã ghi nhận bằng chứng từ chối (DENIED)';
      });

      await SystemState.recordEvidence(
        locker: locker,
        actorName: user.fullName,
        sessionId: sessionId,
        command: 'OPEN',
        outcome: 'DENIED',
        rtcTime: SystemState.formatFullDateTime(DateTime.now()),
        sensorState: '0 • ENGAGED',
        note: reason,
      );
      return;
    }

    setState(() {
      _trace.authorization = LayerStepStatus.passed;
      _trace.authorizationDetail =
          'Hợp lệ (${user.fullName} được phép mở ${locker.id})';
      _trace.physicalOp = LayerStepStatus.running;
      _trace.physicalOpDetail =
          'Gửi lệnh SLCP OPEN (Idempotent ReqID) tới ${locker.ipAddress}...';
    });

    final uri = Uri.parse('http://${locker.ipAddress}/slcp/open');
    final cfg = SystemState.hwConfig;
    final payload = jsonEncode({
      'protocol': 'SLCP/0.1',
      'requestId': requestId,
      'sessionId': sessionId,
      'lockerId': locker.id,
      'box_id': locker.id,
      'actorName': user.fullName,
      'command': 'OPEN',
      'syncTime': SystemState.formatFullDateTime(DateTime.now()),
      'config': cfg.toJson(),
    });

    Map<String, dynamic>? confirmedData;
    String? lastError;

    // SLCP Retry tối đa 2 lần với cùng requestId để chống kích trùng (Deduplication)
    for (int attempt = 1; attempt <= 2; attempt++) {
      try {
        if (attempt > 1 && mounted) {
          setState(() {
            _trace.physicalOpDetail =
                'Thử lại gói tin SLCP lần $attempt (giữ nguyên ReqID chống trùng)...';
          });
        }
        final response = await http
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: payload,
            )
            .timeout(const Duration(seconds: 3));

        if (response.statusCode == 200) {
          confirmedData = jsonDecode(response.body) as Map<String, dynamic>;
          break;
        } else {
          lastError = 'HTTP ${response.statusCode}: ${response.body}';
        }
      } catch (e) {
        lastError = e.toString();
      }
    }

    // SLCP Resume: Nếu mất gói phản hồi, hỏi lại trạng thái phiên từ ESP32 trước khi kết luận UNKNOWN
    if (confirmedData == null) {
      try {
        final resumeUri = Uri.parse(
            'http://${locker.ipAddress}/slcp/session?sessionId=$sessionId&requestId=$requestId');
        final resumeRes =
            await http.get(resumeUri).timeout(const Duration(seconds: 2));
        if (resumeRes.statusCode == 200) {
          final resumeData = jsonDecode(resumeRes.body) as Map<String, dynamic>;
          if (resumeData['found'] == true) {
            confirmedData = resumeData;
          }
        }
      } catch (_) {}
    }

    if (confirmedData != null) {
      final isSuccess = confirmedData['success'] == true ||
          confirmedData['status'] == 'success';
      final rtc = (confirmedData['rtcTime'] ??
              confirmedData['rtc_time'] ??
              SystemState.formatFullDateTime(DateTime.now()))
          .toString();

      if (isSuccess) {
        locker.lastSensorState = 'RELEASED';
        await SystemState.saveAllToLocal();

        if (mounted) {
          setState(() {
            _isExecuting = false;
            _trace.connection = LayerStepStatus.passed;
            _trace.connectionDetail =
                'Đã thông kênh Wi-Fi cục bộ (${locker.wifiSsid} • ${locker.ipAddress})';
            _trace.physicalOp = LayerStepStatus.passed;
            _trace.physicalOpDetail =
                'ESP32 đã kích Relay (${cfg.pulseMs}ms) & lưu cấu hình NVS';
            _trace.evidence = LayerStepStatus.passed;
            _trace.evidenceDetail =
                'Cảm biến DOSON = 1 (RELEASED) lúc $rtc';
          });
        }

        await SystemState.recordEvidence(
          locker: locker,
          actorName: user.fullName,
          sessionId: sessionId,
          command: 'OPEN',
          outcome: 'OPEN_SUCCESS',
          rtcTime: rtc,
          sensorState: '1 • RELEASED',
          note: openedViaQr
              ? 'Mở tủ cục bộ qua quét mã QR (${locker.qrToken})'
              : 'Mở tủ cục bộ qua nhập ID (${locker.id})',
        );
        return;
      } else {
        lastError = 'ESP32 từ chối thực thi: $confirmedData';
      }
    }

    // Giữ nguyên UNKNOWN theo nguyên tắc P09 khi không đủ bằng chứng vật lý
    if (mounted) {
      setState(() {
        _isExecuting = false;
        _trace.connection = LayerStepStatus.failed;
        _trace.connectionDetail =
            'Không nhận được xác nhận từ ${locker.wifiSsid} (${locker.ipAddress})';
        _trace.physicalOp = LayerStepStatus.failed;
        _trace.physicalOpDetail =
            'Chưa đủ bằng chứng hành động vật lý ($lastError)';
        _trace.evidence = LayerStepStatus.passed;
        _trace.evidenceDetail =
            'Ghi nhận UNKNOWN theo nguyên tắc P09 (không suy diễn)';
      });
    }

    await SystemState.recordEvidence(
      locker: locker,
      actorName: user.fullName,
      sessionId: sessionId,
      command: 'OPEN',
      outcome: 'UNKNOWN',
      rtcTime: SystemState.formatFullDateTime(DateTime.now()),
      sensorState: 'UNCONFIRMED',
      note:
          'Thiếu bằng chứng từ ESP32 (${locker.wifiSsid} / ${locker.ipAddress})',
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.currentUser;
    final hw = SystemState.liveStatus;
    final pendingCount =
        SystemState.evidences.where((e) => !e.isSynced).length;

    final allowedSummary = (user.isAnyAdmin || user.allowAllLockers)
        ? 'Tất cả các tủ (${SystemState.lockers.length})'
        : (user.allowedLockerIds.isEmpty
            ? 'Chưa gán tủ nào'
            : user.allowedLockerIds.join(', '));

    final matchedPreview = SystemState.findLockerByCodeOrId(_qrController.text);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        elevation: 0,
        titleSpacing: 14,
        title: Row(
          children: [
            const SmartLockerLogo(size: 34),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                widget.isWindowsPreview
                    ? 'SVL • Virtual SL App'
                    : 'SmartLocker',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 18,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (widget.isWindowsPreview)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilledButton.tonalIcon(
                onPressed: () => SystemState.toggleWindowsPreviewMobile(false),
                icon: const Icon(Icons.desktop_windows_rounded, size: 17),
                label: const Text('Manager'),
              ),
            ),
          IconButton(
            tooltip: 'Đồng bộ dữ liệu lên Cloud',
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
          IconButton(
            tooltip: 'Đăng xuất',
            onPressed: () => SystemState.logout(),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              // 1. Thanh trạng thái Wi-Fi & Chốt DOSON rút gọn 1 dòng
              _buildCompactHardwareBanner(hw),
              const SizedBox(height: 12),

              // 2. Cảnh báo kẹt chốt / quá giờ đóng cửa (chỉ hiện khi có sự cố thật)
              if (hw.isOnline && (hw.isStuck || hw.isTimeout)) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    border:
                        Border.all(color: const Color(0xFFEF4444), width: 1.4),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded,
                          color: Color(0xFFDC2626), size: 26),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          hw.isStuck
                              ? 'CẢNH BÁO KẸT CHỐT: Đã cấp xung mở nhưng chốt DOSON chưa nhả!'
                              : 'CẢNH BÁO CỬA MỞ QUÁ GIỜ: Vui lòng đóng chặt cửa tủ!',
                          style: const TextStyle(
                            color: Color(0xFF991B1B),
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // 3. Thẻ thông tin người dùng & Thao tác quét QR / Mở khóa
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.blueGrey.shade100),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Thẻ nhân sự
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFF8FAFC), Color(0xFFF0F9FF)],
                        ),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFBAE6FD)),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 21,
                            backgroundColor: user.hasAccess
                                ? const Color(0xFF0284C7)
                                : Colors.red.shade400,
                            child: Text(
                              user.fullName.isNotEmpty
                                  ? user.fullName[0].toUpperCase()
                                  : 'U',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 17,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  user.fullName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Tủ được cấp quyền: $allowedSummary',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: Colors.blueGrey.shade700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: user.hasAccess
                                  ? const Color(0xFFDCFCE7)
                                  : const Color(0xFFFEE2E2),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              user.hasAccess ? 'Hợp lệ' : 'Bị khóa',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: user.hasAccess
                                    ? const Color(0xFF15803D)
                                    : const Color(0xFFB91C1C),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Ô nhập mã QR / ID tủ + Nút Quét QR
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _qrController,
                            textCapitalization: TextCapitalization.characters,
                            onChanged: (val) {
                              final m = SystemState.findLockerByCodeOrId(val);
                              SystemState.setActiveTargetLocker(m?.id);
                              setState(() {});
                            },
                            decoration: InputDecoration(
                              labelText: 'Mã QR hoặc ID tủ',
                              hintText: 'VD: BOX-YTE-01',
                              prefixIcon:
                                  const Icon(Icons.inventory_2_rounded),
                              filled: true,
                              fillColor: const Color(0xFFF8FAFC),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          height: 56,
                          child: FilledButton.tonalIcon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFE0F2FE),
                              foregroundColor: const Color(0xFF0369A1),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: _openQrScanner,
                            icon: const Icon(Icons.qr_code_scanner_rounded),
                            label: Text(
                              widget.isWindowsPreview ? 'Chọn QR' : 'Quét QR',
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ],
                    ),

                    // Hiển thị thông tin tủ đã nhận diện
                    if (matchedPreview != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 7),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0F9FF),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.check_circle_rounded,
                                size: 17, color: Color(0xFF0284C7)),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                '${matchedPreview.id} • ${matchedPreview.name} (Wi-Fi: ${matchedPreview.wifiSsid})',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF0369A1),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),

                    // Nút hành động chính MỞ KHÓA TỦ
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF0284C7), Color(0xFF0369A1)],
                          ),
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF0284C7)
                                  .withValues(alpha: 0.32),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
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
                              : const Icon(Icons.lock_open_rounded, size: 22),
                          label: Text(
                            _isExecuting
                                ? 'ĐANG GỬI LỆNH MỞ TỦ...'
                                : 'MỞ KHÓA TỦ NGAY',
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // 4. Thẻ kết quả thao tác tinh gọn (ẩn chi tiết kỹ thuật 5 tầng với nhân viên)
              _buildCleanActionResultCard(user),
            ],
          ),
        ),
      ),
    );
  }

  // Thanh trạng thái Wi-Fi & Chốt DOSON rút gọn 1 dòng duy nhất
  Widget _buildCompactHardwareBanner(HardwareLiveStatus hw) {
    final isReleased = hw.isReleased;
    final activeLocker = SystemState.findLockerByCodeOrId(_qrController.text) ??
        (SystemState.lockers.isNotEmpty ? SystemState.lockers.first : null);
    final targetSsid = activeLocker?.wifiSsid ?? 'SmartLocker_BOX_01';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: hw.isOnline ? const Color(0xFFECFDF5) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: hw.isOnline
              ? const Color(0xFF10B981)
              : Colors.blueGrey.shade200,
        ),
      ),
      child: Row(
        children: [
          Icon(
            hw.isOnline
                ? Icons.wifi_tethering_rounded
                : Icons.wifi_off_rounded,
            color: hw.isOnline ? const Color(0xFF059669) : Colors.grey,
            size: 19,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              hw.isOnline ? targetSsid : 'Chưa kết nối $targetSsid',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13.5,
                color: hw.isOnline
                    ? const Color(0xFF065F46)
                    : Colors.blueGrey.shade700,
              ),
            ),
          ),
          if (hw.isOnline) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: isReleased
                    ? const Color(0xFFFEF3C7)
                    : const Color(0xFFD1FAE5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                isReleased ? '1 • MỞ CHỐT' : '0 • ĐÃ KHÓA',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  color: isReleased
                      ? const Color(0xFFB45309)
                      : const Color(0xFF047857),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // Thẻ kết quả mở khóa gọn gàng cho người dùng + tùy chọn mở rộng cho Admin/Demo
  Widget _buildCleanActionResultCard(AppUser user) {
    final isSuccess = _trace.evidence == LayerStepStatus.passed &&
        _trace.physicalOp == LayerStepStatus.passed;
    final isDenied = _trace.authorization == LayerStepStatus.failed;
    final isCommFailed =
        !isDenied && _trace.physicalOp == LayerStepStatus.failed;

    Color accentColor;
    Color bgColor;
    IconData statusIcon;
    String headline;
    String subtext;

    if (_isExecuting) {
      accentColor = const Color(0xFF0284C7);
      bgColor = const Color(0xFFF0F9FF);
      statusIcon = Icons.sync_rounded;
      headline = 'Đang xử lý yêu cầu mở tủ...';
      subtext = 'Vui lòng giữ kết nối Wi-Fi với tủ trong giây lát.';
    } else if (isSuccess) {
      accentColor = const Color(0xFF16A34A);
      bgColor = const Color(0xFFF0FDF4);
      statusIcon = Icons.check_circle_rounded;
      headline = 'Đã mở khóa tủ thành công!';
      subtext = _trace.evidenceDetail;
    } else if (isDenied) {
      accentColor = const Color(0xFFDC2626);
      bgColor = const Color(0xFFFEF2F2);
      statusIcon = Icons.block_rounded;
      headline = 'Từ chối mở khóa tủ';
      subtext = _trace.authorizationDetail;
    } else if (isCommFailed) {
      accentColor = const Color(0xFFD97706);
      bgColor = const Color(0xFFFFFBEB);
      statusIcon = Icons.wifi_find_rounded;
      headline = 'Chưa nhận được phản hồi từ tủ';
      subtext =
          'Kiểm tra xem điện thoại đã kết nối đúng mạng Wi-Fi của tủ chưa.';
    } else {
      accentColor = Colors.blueGrey;
      bgColor = Colors.white;
      statusIcon = Icons.info_outline_rounded;
      headline = 'Sẵn sàng thao tác';
      subtext = 'Quét mã QR dán trên cửa tủ và bấm "Mở khóa tủ ngay".';
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: (_isExecuting || isSuccess || isDenied || isCommFailed)
              ? accentColor.withValues(alpha: 0.4)
              : Colors.blueGrey.shade100,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(statusIcon, color: accentColor, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      headline,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14.5,
                        color: accentColor == Colors.blueGrey
                            ? const Color(0xFF0F172A)
                            : accentColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtext,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Colors.blueGrey.shade700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          // Chỉ hiển thị nút xem chi tiết kỹ thuật 5 tầng cho Admin / Kỹ thuật viên / Demo
          if (user.isAnyAdmin || widget.isWindowsPreview) ...[
            const Divider(height: 18),
            Theme(
              data:
                  Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  'Chi tiết kỹ thuật 5 tầng SLCP (Admin / Demo)',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF334155),
                  ),
                ),
                children: [
                  _buildStepTile(
                    'Connection: Kênh kết nối Wi-Fi nội bộ',
                    _trace.connectionDetail,
                    _trace.connection,
                  ),
                  _buildStepTile(
                    'Session: Khởi tạo phiên giao dịch SLCP',
                    _trace.sessionDetail,
                    _trace.session,
                  ),
                  _buildStepTile(
                    'Authorization: Kiểm tra phân quyền tủ',
                    _trace.authorizationDetail,
                    _trace.authorization,
                  ),
                  _buildStepTile(
                    'Physical Operation: Kích Relay DOSON & NVS',
                    _trace.physicalOpDetail,
                    _trace.physicalOp,
                  ),
                  _buildStepTile(
                    'Evidence: Cảm biến & RTC DS1302',
                    _trace.evidenceDetail,
                    _trace.evidence,
                  ),
                ],
              ),
            ),
          ],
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
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: status == LayerStepStatus.idle
                        ? Colors.black54
                        : Colors.black87,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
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
// 8. SMARTLOCKER MANAGER (WINDOWS — TÁCH BIỆT KỸ THUẬT & KHÁCH HÀNG)
// =========================================================================
class ManagerDashboardScreen extends StatefulWidget {
  final AppUser currentUser;
  const ManagerDashboardScreen({super.key, required this.currentUser});

  @override
  State<ManagerDashboardScreen> createState() => _ManagerDashboardScreenState();
}

class _ManagerDashboardScreenState extends State<ManagerDashboardScreen> {
  int _selectedIndex = 0;
  bool _isSyncing = false;
  bool _isSavingTechConfig = false;
  bool _isTestingLatch = false;

  int _historySubTab = 0;
  String _selectedLockerFilter = 'ALL';
  String _historyStatusFilter = 'ALL';
  String _searchQuery = '';
  final Set<String> _revealedPasswords = {};

  late TextEditingController _pulseCtrl;
  late TextEditingController _timeoutCtrl;
  late TextEditingController _alarmCtrl;
  late TextEditingController _defaultIpCtrl;

  String get _managerActorName =>
      '${widget.currentUser.fullName} (@${widget.currentUser.username})';

  @override
  void initState() {
    super.initState();
    final cfg = SystemState.hwConfig;
    _pulseCtrl = TextEditingController(text: cfg.pulseMs.toString());
    _timeoutCtrl = TextEditingController(text: cfg.doorTimeoutMs.toString());
    _alarmCtrl = TextEditingController(text: cfg.alarmRepeatMs.toString());
    _defaultIpCtrl = TextEditingController(text: cfg.defaultIp);
    SystemState.instance.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    SystemState.instance.removeListener(_onStateChanged);
    _pulseCtrl.dispose();
    _timeoutCtrl.dispose();
    _alarmCtrl.dispose();
    _defaultIpCtrl.dispose();
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _handleCloudSync() async {
    setState(() => _isSyncing = true);
    final configOk =
        await SystemState.pushConfigToCloud(actorName: _managerActorName);
    final count = await SystemState.syncAllPendingToFirebase();
    if (!mounted) return;
    setState(() => _isSyncing = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          configOk
              ? (count > 0
                  ? 'Đã đồng bộ dữ liệu & $count bản ghi mới với Cloud!'
                  : 'Đã đồng bộ dữ liệu Windows Manager với Cloud.')
              : 'Lỗi đồng bộ Cloud — kiểm tra kết nối Internet.',
        ),
      ),
    );
  }

  Future<void> _handleExportCsv() async {
    final csv = SystemState.exportEvidencesToCsv();
    await Clipboard.setData(ClipboardData(text: csv));
    await SystemState.logSystemChangeOrError(
      actorName: _managerActorName,
      outcome: 'SYSTEM_AUDIT',
      note: 'Xuất bảng Evidence & Audit CSV ra Clipboard',
      sensorState: 'EXPORT_CSV',
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Đã sao chép toàn bộ bảng dữ liệu Lịch sử CSV vào Clipboard!',
        ),
      ),
    );
  }

  Future<String?> _exportQrLabelToPng(
      GlobalKey repaintKey, LockerUnit locker) async {
    try {
      final boundary = repaintKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return null;

      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return null;

      final pngBytes = byteData.buffer.asUint8List();
      final userProfile = Platform.environment['USERPROFILE'];
      Directory saveDir;
      if (userProfile != null &&
          Directory('$userProfile\\Downloads').existsSync()) {
        saveDir = Directory('$userProfile\\Downloads');
      } else {
        saveDir = Directory.systemTemp;
      }

      final ts = DateTime.now().millisecondsSinceEpoch;
      final filePath = '${saveDir.path}\\QR_${locker.id}_$ts.png';
      final file = File(filePath);
      await file.writeAsBytes(pngBytes);
      return filePath;
    } catch (_) {
      return null;
    }
  }

  void _showLockerQrDialog(LockerUnit locker) {
    final qrPrintKey = GlobalKey();
    if (locker.qrToken.trim().isEmpty) {
      locker.qrToken = LockerUnit.generateRandomQrToken();
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: SizedBox(
            width: 380,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const SmartLockerLogo(size: 32),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Tem QR Target • ${locker.id}',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  RepaintBoundary(
                    key: qrPrintKey,
                    child: Container(
                      width: 310,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                            color: Colors.blueGrey.shade300, width: 1.5),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SmartLockerLogo(
                            size: 28,
                            showText: true,
                            lightText: false,
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: 210,
                            height: 210,
                            child: QrImageView(
                              data: locker.qrToken.trim(),
                              version: QrVersions.auto,
                              size: 200,
                              backgroundColor: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            locker.id,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.4,
                              color: Colors.black,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${locker.name} • ${locker.location}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Colors.black87,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Wi-Fi: ${locker.wifiSsid}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0284C7),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Tải file ảnh PNG để in dán lên cửa tủ định danh Target, hoặc cấp lại mã QR mới khi cần.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.blueGrey),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      TextButton.icon(
                        onPressed: () async {
                          final newToken = LockerUnit.generateRandomQrToken();
                          setState(() => locker.qrToken = newToken);
                          setDialogState(() {});
                          await SystemState.saveAllToLocal();
                          await SystemState.logSystemChangeOrError(
                            actorName: _managerActorName,
                            outcome: 'SYSTEM_AUDIT',
                            lockerId: locker.id,
                            note: 'Cấp lại mã QR Target mới cho tủ ${locker.id}',
                            sensorState: 'QR_REGENERATED',
                          );
                          await SystemState.pushConfigToCloud(
                              actorName: _managerActorName);
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(
                                  content: Text(
                                      'Đã cấp lại mã QR mới cho ${locker.id}!')),
                            );
                          }
                        },
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Cấp lại mã QR'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () async {
                          final savedPath =
                              await _exportQrLabelToPng(qrPrintKey, locker);
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(
                                content: Text(savedPath != null
                                    ? 'Đã tải ảnh tem QR về: $savedPath'
                                    : 'Không xuất được file ảnh QR.'),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: const Text('Tải ảnh QR (.PNG)'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Đóng'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showAddLockerDialog() {
    final nextNum = SystemState.lockers.length + 1;
    final defaultId = 'BOX-YTE-0$nextNum';
    final idCtrl = TextEditingController(text: defaultId);
    final nameCtrl = TextEditingController();
    final locCtrl = TextEditingController(text: 'Phòng Thực Hành Điện Tử');
    final ssidCtrl = TextEditingController(text: 'SmartLocker_BOX_0$nextNum');
    final ipCtrl =
        TextEditingController(text: SystemState.hwConfig.defaultIp);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Thêm tủ SmartLocker mới'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: idCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                    labelText: 'ID tủ định danh (Target ID)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Tên tủ'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: locCtrl,
                decoration: const InputDecoration(labelText: 'Vị trí lắp đặt'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ssidCtrl,
                decoration: const InputDecoration(
                    labelText: 'Tên Wi-Fi cục bộ của tủ (SSID)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ipCtrl,
                decoration:
                    const InputDecoration(labelText: 'IP Wi-Fi nội bộ ESP32'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () async {
              final newId = idCtrl.text.trim().toUpperCase();
              final newName = nameCtrl.text.trim();
              if (newId.isEmpty || newName.isEmpty) return;

              if (SystemState.lockers.any((l) => l.id == newId)) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(content: Text('ID tủ $newId đã tồn tại!')),
                );
                return;
              }

              final created = LockerUnit(
                id: newId,
                name: newName,
                location: locCtrl.text.trim(),
                wifiSsid: ssidCtrl.text.trim(),
                ipAddress: ipCtrl.text.trim(),
                isEnabled: true,
              );

              setState(() {
                SystemState.lockers.add(created);
              });
              await SystemState.saveAllToLocal();
              await SystemState.logSystemChangeOrError(
                actorName: _managerActorName,
                outcome: 'SYSTEM_AUDIT',
                lockerId: newId,
                note:
                    'Thêm tủ mới: $newId ($newName) • Wi-Fi: ${created.wifiSsid}',
                sensorState: 'LOCKER_ADDED',
              );
              await SystemState.pushConfigToCloud(actorName: _managerActorName);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Tạo tủ & Sinh mã QR'),
          ),
        ],
      ),
    );
  }

  void _showEditLockerDialog(LockerUnit locker) {
    final nameCtrl = TextEditingController(text: locker.name);
    final locCtrl = TextEditingController(text: locker.location);
    final ssidCtrl = TextEditingController(text: locker.wifiSsid);
    final ipCtrl = TextEditingController(text: locker.ipAddress);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cài đặt thông số tủ (${locker.id})'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Tên tủ'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: locCtrl,
                decoration: const InputDecoration(labelText: 'Vị trí lắp đặt'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ssidCtrl,
                decoration: const InputDecoration(
                    labelText: 'Tên Wi-Fi cục bộ của tủ (SSID)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ipCtrl,
                decoration:
                    const InputDecoration(labelText: 'IP Wi-Fi nội bộ ESP32'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () async {
              final newName = nameCtrl.text.trim();
              final newLoc = locCtrl.text.trim();
              final newSsid = ssidCtrl.text.trim();
              final newIp = ipCtrl.text.trim();
              if (newName.isEmpty || newIp.isEmpty) return;

              setState(() {
                locker.name = newName;
                locker.location = newLoc;
                if (newSsid.isNotEmpty) locker.wifiSsid = newSsid;
                locker.ipAddress = newIp;
              });
              await SystemState.saveAllToLocal();
              await SystemState.logSystemChangeOrError(
                actorName: _managerActorName,
                outcome: 'SYSTEM_AUDIT',
                lockerId: locker.id,
                note:
                    'Cập nhật tủ ${locker.id}: $newName ($newLoc) • Wi-Fi: ${locker.wifiSsid}',
                sensorState: 'LOCKER_UPDATED',
              );
              await SystemState.pushConfigToCloud(actorName: _managerActorName);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Lưu cài đặt'),
          ),
        ],
      ),
    );
  }

 void _confirmDeleteLocker(LockerUnit locker) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận xóa tủ'),
        content: Text(
          'Bạn có chắc muốn xóa tủ "${locker.id} - ${locker.name}" khỏi hệ thống? Quyền gắn với tủ này cũng sẽ được gỡ khỏi các tài khoản.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              setState(() {
                SystemState.lockers.removeWhere((l) => l.id == locker.id);
                for (final u in SystemState.users) {
                  u.allowedLockerIds.remove(locker.id);
                }
              });
              await SystemState.saveAllToLocal();
              await SystemState.logSystemChangeOrError(
                actorName: _managerActorName,
                outcome: 'SYSTEM_AUDIT',
                lockerId: locker.id,
                note: 'Xóa tủ khỏi hệ thống: ${locker.id} (${locker.name})',
                sensorState: 'LOCKER_DELETED',
              );
              await SystemState.pushConfigToCloud(actorName: _managerActorName);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Xóa tủ'),
          ),
        ],
      ),
    );
  }

  Widget _buildLockersTab() {
    final hw = SystemState.liveStatus;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Quản lý tủ & Tem QR định danh (${SystemState.lockers.length})',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              FilledButton.icon(
                onPressed: _showAddLockerDialog,
                icon: const Icon(Icons.add_box_rounded, size: 18),
                label: const Text('Thêm tủ mới'),
              ),
            ],
          ),
        ),
        Expanded(
          child: SystemState.lockers.isEmpty
              ? const Center(
                  child: Text(
                    'Chưa có tủ nào trong hệ thống. Bấm "Thêm tủ mới" để tạo tủ và tem QR.',
                    style: TextStyle(color: Colors.grey, fontSize: 15),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: SystemState.lockers.length,
                  itemBuilder: (context, idx) {
                    final locker = SystemState.lockers[idx];
                    final lastUse = SystemState.evidences
                        .where((e) =>
                            e.lockerId == locker.id &&
                            (e.outcome == 'OPEN_SUCCESS' ||
                                e.outcome == 'CLOSED_LOCKED'))
                        .toList();
                    final lastSummary = lastUse.isEmpty
                        ? 'Chưa có lượt sử dụng'
                        : '${lastUse.first.actorName} (${lastUse.first.rtcTime})';

                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Icon(
                              Icons.inventory_2_rounded,
                              color: locker.isEnabled ? Colors.teal : Colors.red,
                              size: 36,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${locker.id} • ${locker.name}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Vị trí: ${locker.location} • Wi-Fi: ${locker.wifiSsid} (${locker.ipAddress})\n'
                                    'Cảm biến DOSON: ${locker.dosonSensorLabel} ${hw.isOnline ? "(ESP32 Online)" : ""} • Gần nhất: $lastSummary',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: Colors.grey.shade700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _showLockerQrDialog(locker),
                              icon:
                                  const Icon(Icons.qr_code_2_rounded, size: 20),
                              label: const Text('Tem QR tủ'),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              tooltip: 'Cài đặt thông số tủ',
                              onPressed: () => _showEditLockerDialog(locker),
                              icon: const Icon(Icons.edit_rounded,
                                  size: 20, color: Color(0xFF0284C7)),
                            ),
                            IconButton(
                              tooltip: 'Xóa tủ này',
                              onPressed: () => _confirmDeleteLocker(locker),
                              icon: const Icon(Icons.delete_outline_rounded,
                                  size: 20, color: Colors.red),
                            ),
                            const SizedBox(width: 6),
                            Switch(
                              value: locker.isEnabled,
                              onChanged: (val) async {
                                setState(() => locker.isEnabled = val);
                                await SystemState.saveAllToLocal();
                                await SystemState.logSystemChangeOrError(
                                  actorName: _managerActorName,
                                  outcome: 'SYSTEM_AUDIT',
                                  lockerId: locker.id,
                                  note: val
                                      ? 'Mở khóa quản trị cho tủ ${locker.id}'
                                      : 'Khóa quản trị tủ ${locker.id}',
                                  sensorState: val
                                      ? 'LOCKER_ENABLED'
                                      : 'LOCKER_DISABLED',
                                );
                                await SystemState.pushConfigToCloud(
                                    actorName: _managerActorName);
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildUsersTab() {
    final visibleUsers =
        SystemState.users.where((u) => !u.isTechAdmin).toList();
    final customerAdminCount =
        visibleUsers.where((u) => u.isCustomerAdmin).length;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Quản lý tài khoản & Phân quyền từng tủ (${visibleUsers.length})',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              FilledButton.icon(
                onPressed: _showAddUserDialog,
                icon: const Icon(Icons.person_add_rounded, size: 18),
                label: const Text('Cấp tài khoản mới'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: visibleUsers.length,
            itemBuilder: (context, idx) {
              final user = visibleUsers[idx];
              final isRevealed = _revealedPasswords.contains(user.id);
              final canDelete =
                  !user.isCustomerAdmin || customerAdminCount > 1;
              final scopeText = (user.isCustomerAdmin || user.allowAllLockers)
                  ? 'Tất cả các tủ'
                  : (user.allowedLockerIds.isEmpty
                      ? 'Chưa chọn tủ'
                      : user.allowedLockerIds.join(', '));

              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: user.isCustomerAdmin
                            ? Colors.indigo.shade100
                            : (user.hasAccess
                                ? Colors.green.shade100
                                : Colors.red.shade100),
                        child: Icon(
                          user.isCustomerAdmin
                              ? Icons.admin_panel_settings_rounded
                              : Icons.person_rounded,
                          color: user.isCustomerAdmin
                              ? Colors.indigo
                              : (user.hasAccess ? Colors.green : Colors.red),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  '${user.fullName} (${user.id})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                                if (user.isCustomerAdmin) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.indigo.shade50,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                          color: Colors.indigo.shade200),
                                    ),
                                    child: const Text(
                                      'Quản trị viên',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.indigo,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Tên đăng nhập: ${user.username}  •  Mật khẩu: ${isRevealed ? user.password : "••••••"}  •  ${user.role}\n'
                              'Tủ được phép mở: $scopeText',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Colors.grey.shade700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: isRevealed ? 'Ẩn mật khẩu' : 'Xem mật khẩu',
                        onPressed: () {
                          setState(() {
                            if (isRevealed) {
                              _revealedPasswords.remove(user.id);
                            } else {
                              _revealedPasswords.add(user.id);
                            }
                          });
                        },
                        icon: Icon(
                          isRevealed
                              ? Icons.visibility_off_rounded
                              : Icons.visibility_rounded,
                          size: 20,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Sửa tài khoản & Phân quyền tủ',
                        onPressed: () => _showEditUserDialog(user),
                        icon: const Icon(Icons.edit_rounded,
                            size: 20, color: Color(0xFF0284C7)),
                      ),
                      IconButton(
                        tooltip: canDelete
                            ? 'Xóa tài khoản này'
                            : 'Cần giữ ít nhất 1 tài khoản Quản trị khách hàng',
                        onPressed:
                            canDelete ? () => _confirmDeleteUser(user) : null,
                        icon: Icon(
                          Icons.delete_outline_rounded,
                          size: 20,
                          color: canDelete ? Colors.red : Colors.grey.shade400,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Switch(
                        value: user.hasAccess,
                        onChanged: (val) async {
                          setState(() => user.hasAccess = val);
                          await SystemState.saveAllToLocal();
                          await SystemState.logSystemChangeOrError(
                            actorName: _managerActorName,
                            outcome: 'SYSTEM_AUDIT',
                            note: val
                                ? 'Cấp quyền mở tủ cho ${user.fullName} (@${user.username})'
                                : 'Khóa quyền mở tủ của ${user.fullName} (@${user.username})',
                            sensorState:
                                val ? 'ACCESS_GRANTED' : 'ACCESS_REVOKED',
                          );
                          await SystemState.pushConfigToCloud(
                              actorName: _managerActorName);
                        },
                      ),
                    ],
                  ),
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
    final usernameCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final roleCtrl = TextEditingController(text: 'Nhân viên sử dụng');
    bool isCustomerAdminRole = false;
    bool allowAll = false;
    final selectedLockers = <String>{
      if (SystemState.lockers.isNotEmpty) SystemState.lockers.first.id,
    };

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Cấp tài khoản & Phân quyền mở tủ'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Họ và tên'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: usernameCtrl,
                  decoration: const InputDecoration(labelText: 'Tên đăng nhập'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration:
                      const InputDecoration(labelText: 'Mật khẩu đăng nhập'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: roleCtrl,
                  decoration:
                      const InputDecoration(labelText: 'Vai trò / Bộ phận'),
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Cấp quyền Quản trị khách hàng'),
                  subtitle: const Text(
                    'Cho phép đăng nhập Windows Manager để quản lý tủ & nhân viên',
                    style: TextStyle(fontSize: 12),
                  ),
                  value: isCustomerAdminRole,
                  onChanged: (v) =>
                      setDialogState(() => isCustomerAdminRole = v ?? false),
                ),
                if (!isCustomerAdminRole) ...[
                  const Divider(),
                  const Text(
                    'Chọn các tủ được phép mở trên SL App:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Cho phép mở tất cả các tủ'),
                    value: allowAll,
                    onChanged: (v) =>
                        setDialogState(() => allowAll = v ?? false),
                  ),
                  if (!allowAll)
                    ...SystemState.lockers.map(
                      (l) => CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text('${l.id} • ${l.name}'),
                        value: selectedLockers.contains(l.id),
                        onChanged: (checked) {
                          setDialogState(() {
                            if (checked == true) {
                              selectedLockers.add(l.id);
                            } else {
                              selectedLockers.remove(l.id);
                            }
                          });
                        },
                      ),
                    ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () async {
                final fullName = nameCtrl.text.trim();
                final uname = usernameCtrl.text.trim();
                final pwd = passCtrl.text.trim();
                if (fullName.isEmpty || uname.isEmpty || pwd.isEmpty) return;

                final exists = SystemState.users.any(
                    (u) => u.username.toLowerCase() == uname.toLowerCase());
                if (exists) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(
                        content: Text('Tên đăng nhập này đã tồn tại!')),
                  );
                  return;
                }

                final newId = 'USR-${100 + Random().nextInt(899)}';
                final scopeDesc = (isCustomerAdminRole || allowAll)
                    ? 'Tất cả các tủ'
                    : (selectedLockers.isEmpty
                        ? 'Không có tủ'
                        : selectedLockers.join(', '));

                setState(() {
                  SystemState.users.add(
                    AppUser(
                      id: newId,
                      username: uname,
                      password: pwd,
                      fullName: fullName,
                      role: isCustomerAdminRole
                          ? 'Quản trị khách hàng'
                          : roleCtrl.text.trim(),
                      accountType: isCustomerAdminRole
                          ? UserRoleType.customerAdmin
                          : UserRoleType.endUser,
                      hasAccess: true,
                      allowAllLockers: isCustomerAdminRole || allowAll,
                      allowedLockerIds: selectedLockers.toList(),
                    ),
                  );
                });
                await SystemState.saveAllToLocal();
                await SystemState.logSystemChangeOrError(
                  actorName: _managerActorName,
                  outcome: 'SYSTEM_AUDIT',
                  note:
                      'Cấp tài khoản mới: $fullName (@$uname) • Phạm vi: $scopeDesc',
                  sensorState: 'USER_CREATED',
                );
                await SystemState.pushConfigToCloud(
                    actorName: _managerActorName);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Cấp tài khoản'),
            ),
          ],
        ),
      ),
    );
  }

  void _showEditUserDialog(AppUser user) {
    final nameCtrl = TextEditingController(text: user.fullName);
    final usernameCtrl = TextEditingController(text: user.username);
    final passCtrl = TextEditingController(text: user.password);
    final roleCtrl = TextEditingController(text: user.role);
    bool allowAll = user.allowAllLockers;
    final selectedLockers = Set<String>.from(user.allowedLockerIds);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Sửa tài khoản & Phân quyền (${user.id})'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Họ và tên'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: usernameCtrl,
                  decoration: const InputDecoration(labelText: 'Tên đăng nhập'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  decoration: const InputDecoration(labelText: 'Mật khẩu mới'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: roleCtrl,
                  decoration:
                      const InputDecoration(labelText: 'Vai trò / Bộ phận'),
                ),
                if (!user.isCustomerAdmin) ...[
                  const Divider(),
                  const Text(
                    'Tủ được phép mở:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Cho phép mở tất cả các tủ'),
                    value: allowAll,
                    onChanged: (v) =>
                        setDialogState(() => allowAll = v ?? false),
                  ),
                  if (!allowAll)
                    ...SystemState.lockers.map(
                      (l) => CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text('${l.id} • ${l.name}'),
                        value: selectedLockers.contains(l.id),
                        onChanged: (checked) {
                          setDialogState(() {
                            if (checked == true) {
                              selectedLockers.add(l.id);
                            } else {
                              selectedLockers.remove(l.id);
                            }
                          });
                        },
                      ),
                    ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () async {
                final newName = nameCtrl.text.trim();
                final newUser = usernameCtrl.text.trim();
                final newPass = passCtrl.text.trim();
                if (newName.isEmpty || newUser.isEmpty || newPass.isEmpty) return;

                final scopeDesc = (user.isCustomerAdmin || allowAll)
                    ? 'Tất cả các tủ'
                    : (selectedLockers.isEmpty
                        ? 'Không có tủ'
                        : selectedLockers.join(', '));

                final idx =
                    SystemState.users.indexWhere((u) => u.id == user.id);
                if (idx != -1) {
                  setState(() {
                    SystemState.users[idx] = AppUser(
                      id: user.id,
                      username: newUser,
                      password: newPass,
                      fullName: newName,
                      role: roleCtrl.text.trim(),
                      accountType: user.accountType,
                      hasAccess: user.hasAccess,
                      allowAllLockers: user.isCustomerAdmin || allowAll,
                      allowedLockerIds: selectedLockers.toList(),
                    );
                  });
                  await SystemState.saveAllToLocal();
                  await SystemState.logSystemChangeOrError(
                    actorName: _managerActorName,
                    outcome: 'SYSTEM_AUDIT',
                    note:
                        'Cập nhật tài khoản $newName (@$newUser) • Phạm vi: $scopeDesc',
                    sensorState: 'USER_UPDATED',
                  );
                  await SystemState.pushConfigToCloud(
                      actorName: _managerActorName);
                }
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Lưu thay đổi'),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDeleteUser(AppUser user) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận xóa tài khoản'),
        content: Text(
          'Bạn có chắc muốn xóa tài khoản "${user.fullName}" (@${user.username}) khỏi hệ thống?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              setState(() {
                SystemState.users.removeWhere((u) => u.id == user.id);
              });
              await SystemState.saveAllToLocal();
              await SystemState.logSystemChangeOrError(
                actorName: _managerActorName,
                outcome: 'SYSTEM_AUDIT',
                note: 'Xóa tài khoản: ${user.fullName} (@${user.username})',
                sensorState: 'USER_DELETED',
              );
              await SystemState.pushConfigToCloud(actorName: _managerActorName);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Xóa tài khoản'),
          ),
        ],
      ),
    );
  }

  Widget _buildTechHardwareFaultsTab() {
    final faultLogs = SystemState.evidences
        .where((ev) =>
            ev.outcome == 'DOOR_TIMEOUT' ||
            ev.outcome == 'STUCK_ERROR' ||
            ev.outcome == 'RTC_ERROR' ||
            ev.outcome == 'HARDWARE_OFFLINE' ||
            ev.outcome == 'UNKNOWN')
        .where((ev) {
      final q = _searchQuery.toLowerCase();
      return q.isEmpty ||
          ev.lockerId.toLowerCase().contains(q) ||
          ev.outcome.toLowerCase().contains(q) ||
          ev.note.toLowerCase().contains(q);
    }).toList();

    final stuckCount =
        faultLogs.where((e) => e.outcome == 'STUCK_ERROR').length;
    final timeoutCount =
        faultLogs.where((e) => e.outcome == 'DOOR_TIMEOUT').length;
    final offlineCount = faultLogs
        .where((e) =>
            e.outcome == 'UNKNOWN' ||
            e.outcome == 'HARDWARE_OFFLINE' ||
            e.outcome == 'RTC_ERROR')
        .length;

    Widget statCard(String label, String val, Color color, IconData icon) {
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

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Row(
            children: [
              statCard('Tổng lỗi thiết bị', '${faultLogs.length}',
                  const Color(0xFF0F172A), Icons.build_circle_rounded),
              const SizedBox(width: 8),
              statCard('Kẹt chốt DOSON', '$stuckCount',
                  const Color(0xFFDC2626), Icons.lock_reset_rounded),
              const SizedBox(width: 8),
              statCard('Lỗi chốt / Quá giờ', '$timeoutCount',
                  const Color(0xFFD97706), Icons.door_front_door_outlined),
              const SizedBox(width: 8),
              statCard('Mất kết nối / RTC', '$offlineCount',
                  const Color(0xFF475569), Icons.wifi_off_rounded),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Row(
            children: [
              SizedBox(
                width: 280,
                height: 38,
                child: TextField(
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'Tìm mã tủ hoặc loại lỗi phần cứng...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: _isSyncing ? null : _handleCloudSync,
                icon: _isSyncing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cloud_sync_rounded, size: 17),
                label: const Text('Cập nhật lỗi từ Cloud'),
              ),
            ],
          ),
        ),
        Expanded(
          child: faultLogs.isEmpty
              ? const Center(
                  child: Text(
                    'Chưa ghi nhận lỗi phần cứng nào.\nCác sự cố kẹt khóa DOSON, lỗi cảm biến hành trình, lệch RTC DS1302 hoặc mất kết nối ESP32 sẽ báo về đây để kỹ thuật xử lý.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey, fontSize: 15),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: faultLogs.length,
                  itemBuilder: (context, idx) {
                    final ev = faultLogs[idx];
                    final isCritical = ev.outcome == 'STUCK_ERROR' ||
                        ev.outcome == 'DOOR_TIMEOUT';
                    final color = isCritical
                        ? const Color(0xFFDC2626)
                        : const Color(0xFFD97706);

                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        leading: Icon(
                          isCritical
                              ? Icons.error_rounded
                              : Icons.warning_amber_rounded,
                          color: color,
                          size: 32,
                        ),
                        title: Text(
                          '[${ev.lockerId}] ${ev.outcome} • ${ev.rtcTime}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: color,
                          ),
                        ),
                        subtitle: Text(
                          'Trạng thái cảm biến: ${ev.sensorState}\n'
                          'Chi tiết sự cố: ${ev.note}',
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

  Widget _buildCustomerHistoryTab() {
    final all = SystemState.evidences;

    final doorEvents = all.where((e) => e.command != 'SYSTEM_AUDIT').toList();
    final auditEvents = all.where((e) => e.command == 'SYSTEM_AUDIT').toList();

    final baseList = _historySubTab == 0 ? doorEvents : auditEvents;

    final filtered = baseList.where((ev) {
      if (_selectedLockerFilter != 'ALL' &&
          ev.lockerId != _selectedLockerFilter) {
        return false;
      }
      if (_historySubTab == 0 && _historyStatusFilter != 'ALL') {
        if (_historyStatusFilter == 'OPEN' && ev.outcome != 'OPEN_SUCCESS') {
          return false;
        }
        if (_historyStatusFilter == 'CLOSED' &&
            ev.outcome != 'CLOSED_LOCKED') {
          return false;
        }
        if (_historyStatusFilter == 'ALERT' &&
            ev.outcome != 'DENIED' &&
            ev.outcome != 'DOOR_TIMEOUT' &&
            ev.outcome != 'STUCK_ERROR' &&
            ev.outcome != 'UNKNOWN') {
          return false;
        }
      }
      final q = _searchQuery.toLowerCase();
      if (q.isNotEmpty) {
        return ev.actorName.toLowerCase().contains(q) ||
            ev.lockerId.toLowerCase().contains(q) ||
            ev.note.toLowerCase().contains(q) ||
            ev.rtcTime.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    final openCount =
        doorEvents.where((e) => e.outcome == 'OPEN_SUCCESS').length;
    final closedCount =
        doorEvents.where((e) => e.outcome == 'CLOSED_LOCKED').length;
    final alertCount = doorEvents
        .where((e) =>
            e.outcome == 'DENIED' ||
            e.outcome == 'DOOR_TIMEOUT' ||
            e.outcome == 'STUCK_ERROR')
        .length;

    Widget statBox(String label, String value, Color color, IconData icon) {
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
                radius: 17,
                backgroundColor: color.withValues(alpha: 0.12),
                child: Icon(icon, color: color, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      value,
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

    Widget statusBadge(EvidenceRecord ev) {
      String text;
      Color bg;
      Color fg;

      switch (ev.outcome) {
        case 'OPEN_SUCCESS':
          text = 'Đã mở khóa';
          bg = const Color(0xFFDCFCE7);
          fg = const Color(0xFF15803D);
          break;
        case 'CLOSED_LOCKED':
          text = 'Đã đóng an toàn';
          bg = const Color(0xFFE0F2FE);
          fg = const Color(0xFF0369A1);
          break;
        case 'DENIED':
          text = 'Từ chối mở tủ';
          bg = const Color(0xFFFEE2E2);
          fg = const Color(0xFFB91C1C);
          break;
        case 'DOOR_TIMEOUT':
          text = 'Quên đóng / Hở chốt';
          bg = const Color(0xFFFEF3C7);
          fg = const Color(0xFFB45309);
          break;
        case 'STUCK_ERROR':
          text = 'Kẹt chốt khóa';
          bg = const Color(0xFFFEE2E2);
          fg = const Color(0xFFB91C1C);
          break;
        case 'SYSTEM_AUDIT':
          text = 'Thao tác quản trị';
          bg = const Color(0xFFF3E8FF);
          fg = const Color(0xFF6D28D9);
          break;
        default:
          text = 'UNKNOWN (Thiếu bằng chứng)';
          bg = const Color(0xFFF1F5F9);
          fg = const Color(0xFF475569);
      }

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: fg,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Row(
            children: [
              statBox('Lượt mở tủ', '$openCount', const Color(0xFF16A34A),
                  Icons.lock_open_rounded),
              const SizedBox(width: 8),
              statBox('Đã đóng an toàn', '$closedCount',
                  const Color(0xFF0284C7), Icons.lock_rounded),
              const SizedBox(width: 8),
              statBox('Cảnh báo / Từ chối', '$alertCount',
                  const Color(0xFFDC2626), Icons.warning_amber_rounded),
              const SizedBox(width: 8),
              statBox('Nhật ký quản trị', '${auditEvents.length}',
                  const Color(0xFF7C3AED), Icons.admin_panel_settings_rounded),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<int>(
                segments: [
                  ButtonSegment<int>(
                    value: 0,
                    icon: const Icon(Icons.door_sliding_outlined, size: 17),
                    label: Text('Evidence Đóng / Mở tủ (${doorEvents.length})'),
                  ),
                  ButtonSegment<int>(
                    value: 1,
                    icon: const Icon(Icons.history_edu_rounded, size: 17),
                    label: Text('Audit Quản trị (${auditEvents.length})'),
                  ),
                ],
                selected: {_historySubTab},
                onSelectionChanged: (sel) =>
                    setState(() => _historySubTab = sel.first),
              ),
              SizedBox(
                width: 170,
                height: 38,
                child: DropdownButtonFormField<String>(
                  initialValue: _selectedLockerFilter,
                  decoration: InputDecoration(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  items: [
                    const DropdownMenuItem(
                        value: 'ALL', child: Text('Tất cả các tủ')),
                    ...SystemState.lockers.map(
                      (l) => DropdownMenuItem(
                        value: l.id,
                        child: Text(l.id),
                      ),
                    ),
                  ],
                  onChanged: (v) =>
                      setState(() => _selectedLockerFilter = v ?? 'ALL'),
                ),
              ),
              SizedBox(
                width: 220,
                height: 38,
                child: TextField(
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'Tìm tên người mở, chi tiết...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              if (_historySubTab == 0) ...[
                ChoiceChip(
                  label: const Text('Tất cả'),
                  selected: _historyStatusFilter == 'ALL',
                  onSelected: (_) =>
                      setState(() => _historyStatusFilter = 'ALL'),
                ),
                ChoiceChip(
                  label: const Text('Mở tủ'),
                  selected: _historyStatusFilter == 'OPEN',
                  onSelected: (_) =>
                      setState(() => _historyStatusFilter = 'OPEN'),
                ),
                ChoiceChip(
                  label: const Text('Đóng an toàn'),
                  selected: _historyStatusFilter == 'CLOSED',
                  onSelected: (_) =>
                      setState(() => _historyStatusFilter = 'CLOSED'),
                ),
                ChoiceChip(
                  label: const Text('Cảnh báo / Từ chối'),
                  selected: _historyStatusFilter == 'ALERT',
                  onSelected: (_) =>
                      setState(() => _historyStatusFilter = 'ALERT'),
                ),
              ],
              OutlinedButton.icon(
                onPressed: _isSyncing ? null : _handleCloudSync,
                icon: _isSyncing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cloud_sync_rounded, size: 17),
                label: const Text('Đồng bộ'),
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
                icon:
                    const Icon(Icons.delete_outline_rounded, color: Colors.red),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(
                  child: Text(
                    'Chưa có bản ghi nào trong mục này.',
                    style: TextStyle(color: Colors.grey, fontSize: 15),
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: Colors.blueGrey.shade200),
                    ),
                    child: SingleChildScrollView(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          headingRowColor: WidgetStateProperty.all(
                              const Color(0xFFF8FAFC)),
                          columns: const [
                            DataColumn(
                                label: Text('Thời gian',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold))),
                            DataColumn(
                                label: Text('Tủ',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold))),
                            DataColumn(
                                label: Text('Người thực hiện',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold))),
                            DataColumn(
                                label: Text('Trạng thái',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold))),
                            DataColumn(
                                label: Text('Diễn giải chi tiết',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold))),
                          ],
                          rows: filtered.map((ev) {
                            return DataRow(
                              cells: [
                                DataCell(Text(ev.rtcTime,
                                    style: const TextStyle(fontSize: 13))),
                                DataCell(Text(ev.lockerId,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13))),
                                DataCell(Text(ev.actorName,
                                    style: const TextStyle(fontSize: 13))),
                                DataCell(statusBadge(ev)),
                                DataCell(
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(ev.note,
                                          style:
                                              const TextStyle(fontSize: 13)),
                                      const SizedBox(width: 8),
                                      Icon(
                                        ev.isSynced
                                            ? Icons.cloud_done_rounded
                                            : Icons.sd_storage_rounded,
                                        size: 16,
                                        color: ev.isSynced
                                            ? Colors.blue
                                            : Colors.grey,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildTechConfigTab() {
    final cfg = SystemState.hwConfig;
    final hw = SystemState.liveStatus;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.memory_rounded,
                        size: 28, color: Color(0xFF0284C7)),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Thông số vận hành ESP32 & Khóa điện từ DOSON',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: hw.isOnline
                            ? const Color(0xFFDCFCE7)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        hw.isOnline
                            ? 'ESP32 Online (${hw.rtcTime})'
                            : 'ESP32 Chờ kết nối Wi-Fi',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: hw.isOnline
                              ? const Color(0xFF15803D)
                              : Colors.blueGrey,
                        ),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _pulseCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Thời gian cấp xung mở chốt DOSON (ms)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: TextField(
                        controller: _timeoutCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText:
                              'Thời gian cảnh báo quên đóng / đóng không chặt (ms)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _alarmCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Chu kỳ lặp còi cảnh báo Buzzer (ms)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: TextField(
                        controller: _defaultIpCtrl,
                        decoration: const InputDecoration(
                          labelText: 'IP Wi-Fi nội bộ mặc định của ESP32',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: _isSavingTechConfig
                          ? null
                          : () async {
                              setState(() => _isSavingTechConfig = true);
                              final p =
                                  int.tryParse(_pulseCtrl.text.trim()) ?? 2500;
                              final t =
                                  int.tryParse(_timeoutCtrl.text.trim()) ??
                                      20000;
                              final a =
                                  int.tryParse(_alarmCtrl.text.trim()) ?? 1500;
                              final ip = _defaultIpCtrl.text.trim().isEmpty
                                  ? '192.168.4.1'
                                  : _defaultIpCtrl.text.trim();

                              setState(() {
                                cfg.pulseMs = p.clamp(500, 10000);
                                cfg.doorTimeoutMs = t.clamp(3000, 300000);
                                cfg.alarmRepeatMs = a.clamp(300, 10000);
                                cfg.defaultIp = ip;
                                _pulseCtrl.text = cfg.pulseMs.toString();
                                _timeoutCtrl.text =
                                    cfg.doorTimeoutMs.toString();
                                _alarmCtrl.text =
                                    cfg.alarmRepeatMs.toString();
                              });

                              await SystemState.saveAllToLocal();
                              final directOk = await SystemState
                                  .pushHardwareConfigDirectlyToEsp32(
                                ipAddress: ip,
                                actorName: _managerActorName,
                              );
                              final cloudOk =
                                  await SystemState.pushConfigToCloud(
                                      actorName: _managerActorName);

                              if (!mounted) return;
                              setState(() => _isSavingTechConfig = false);

                              String msg;
                              if (directOk && cloudOk) {
                                msg =
                                    'Đã lưu cấu hình, nạp thẳng vào NVS của ESP32 và đồng bộ Cloud!';
                              } else if (directOk) {
                                msg =
                                    'Đã lưu & nạp thẳng vào NVS của ESP32 qua Wi-Fi!';
                              } else if (cloudOk) {
                                msg =
                                    'Đã lưu & đồng bộ Cloud (ESP32 sẽ tự nhận cấu hình khi kết nối).';
                              } else {
                                msg = 'Đã lưu cấu hình cục bộ trên máy.';
                              }

                              ScaffoldMessenger.of(context)
                                  .showSnackBar(SnackBar(content: Text(msg)));
                            },
                      icon: _isSavingTechConfig
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.save_rounded),
                      label: const Text('Lưu cấu hình'),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        setState(() {
                          cfg.pulseMs = 2500;
                          cfg.doorTimeoutMs = 20000;
                          cfg.alarmRepeatMs = 1500;
                          cfg.defaultIp = '192.168.4.1';
                          _pulseCtrl.text = '2500';
                          _timeoutCtrl.text = '20000';
                          _alarmCtrl.text = '1500';
                          _defaultIpCtrl.text = '192.168.4.1';
                        });
                      },
                      icon: const Icon(Icons.restore_rounded),
                      label: const Text('Khôi phục mặc định'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.build_rounded,
                        size: 24, color: Color(0xFF0F172A)),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Kiểm tra chốt khóa & Tình trạng thiết bị',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _isTestingLatch
                          ? null
                          : () async {
                              setState(() => _isTestingLatch = true);
                              final ip = _defaultIpCtrl.text.trim().isEmpty
                                  ? '192.168.4.1'
                                  : _defaultIpCtrl.text.trim();
                              final err =
                                  await SystemState.triggerTestLatchOnly(
                                ipAddress: ip,
                              );
                              if (!mounted) return;
                              setState(() => _isTestingLatch = false);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(err ??
                                      'Đã gửi xung test mở chốt DOSON tới $ip!'),
                                ),
                              );
                            },
                      icon: const Icon(Icons.lock_open_rounded),
                      label: const Text('Test nhả chốt DOSON'),
                    ),
                  ],
                ),
                const Divider(height: 24),
                ...SystemState.lockers.map((l) {
                  final faultCount = SystemState.evidences
                      .where((e) =>
                          e.lockerId == l.id &&
                          (e.outcome == 'STUCK_ERROR' ||
                              e.outcome == 'DOOR_TIMEOUT' ||
                              e.outcome == 'RTC_ERROR'))
                      .length;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.developer_board_rounded,
                      color: faultCount > 0 ? Colors.orange : Colors.teal,
                    ),
                    title: Text(
                        '${l.id} • ${l.name} (${l.wifiSsid} • ${l.ipAddress})'),
                    subtitle: Text(
                      'Cảm biến DOSON: ${l.dosonSensorLabel} • Số lần ghi nhận lỗi phần cứng: $faultCount',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isTech = widget.currentUser.isTechAdmin;

    final destinations = isTech
        ? const [
            NavigationRailDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_rounded),
              label: Text('Cấu hình mạch'),
            ),
            NavigationRailDestination(
              icon: Icon(Icons.bug_report_outlined),
              selectedIcon: Icon(Icons.bug_report_rounded),
              label: Text('Lỗi phần cứng'),
            ),
          ]
        : const [
            NavigationRailDestination(
              icon: Icon(Icons.inventory_2_outlined),
              selectedIcon: Icon(Icons.inventory_2_rounded),
              label: Text('Lockers & QR'),
            ),
            NavigationRailDestination(
              icon: Icon(Icons.people_outline_rounded),
              selectedIcon: Icon(Icons.people_rounded),
              label: Text('Tài khoản'),
            ),
            NavigationRailDestination(
              icon: Icon(Icons.history_outlined),
              selectedIcon: Icon(Icons.history_rounded),
              label: Text('Lịch sử'),
            ),
          ];

    final pages = isTech
        ? [
            _buildTechConfigTab(),
            _buildTechHardwareFaultsTab(),
          ]
        : [
            _buildLockersTab(),
            _buildUsersTab(),
            _buildCustomerHistoryTab(),
          ];

    final safeIndex = _selectedIndex >= pages.length ? 0 : _selectedIndex;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        title: Row(
          children: [
            const SmartLockerLogo(size: 36),
            const SizedBox(width: 12),
            Text(
              isTech
                  ? 'SmartLocker Manager • Hardware & Config'
                  : 'SmartLocker Manager • Operations',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.tonalIcon(
              onPressed: () => SystemState.toggleWindowsPreviewMobile(true),
              icon: const Icon(Icons.smartphone_rounded, size: 18),
              label: const Text('SVL • Test SL App'),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                '${widget.currentUser.fullName} (@${widget.currentUser.username})',
                style: const TextStyle(fontSize: 13, color: Colors.white70),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Đăng xuất tài khoản',
            onPressed: () => SystemState.logout(),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: safeIndex,
            onDestinationSelected: (i) => setState(() => _selectedIndex = i),
            labelType: NavigationRailLabelType.all,
            destinations: destinations,
          ),
          const VerticalDivider(width: 1),
          Expanded(child: pages[safeIndex]),
        ],
      ),
    );
  }
}