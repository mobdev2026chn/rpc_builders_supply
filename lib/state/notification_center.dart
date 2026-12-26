import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../core/config/app_config.dart';
import '../core/utils/json.dart';
import '../data/models/app_user.dart';
import '../data/models/staff_models.dart';
import '../data/repositories/staff_repository.dart';
import '../features/staff/permissions.dart';
import 'auth_controller.dart';

/// Unread badge + live notifications for staff sessions.
///
/// Mirrors Frontend/src/context/SocketProvider.jsx: connects to the backend's
/// Socket.IO server, emits `authenticate` so the server joins the user's
/// rooms, and listens for `notification` events. The unread count is also
/// polled so the badge stays right if the socket cannot connect.
class NotificationCenter extends ChangeNotifier {
  NotificationCenter(this._auth, this._repo) {
    _auth.addListener(_onAuthChanged);
    _onAuthChanged();
  }

  final AuthController _auth;
  final StaffRepository _repo;

  io.Socket? _socket;
  Timer? _poll;
  String? _sessionUserId;
  final _recentIds = <String>{};
  final _incoming = StreamController<AppNotification>.broadcast();

  int _unread = 0;
  int get unread => _unread;

  /// Live notifications for in-app toasts.
  Stream<AppNotification> get incoming => _incoming.stream;

  /// Called for every new live notification, for the phone notifications.
  /// [direct]: surely in the user's Notifications list (a super admin sees
  /// all; others see those sent to them by name). The rest may be, depending
  /// on the role, which the server list decides.
  void Function(AppNotification n, {required bool direct})? onLive;

  void _onAuthChanged() {
    final user = _auth.isAuthenticated && _auth.isStaff ? _auth.user : null;
    if (user?.id == _sessionUserId) return;
    _stop();
    if (user == null) return;
    _sessionUserId = user.id;
    refreshUnread();
    _poll = Timer.periodic(const Duration(seconds: 60), (_) => refreshUnread());
    _connect(user);
  }

  Future<void> refreshUnread() async {
    try {
      final count = await _repo.unreadCount();
      if (count != _unread) {
        _unread = count;
        notifyListeners();
      }
    } catch (_) {
      // Offline or no notification permission — keep the last value.
    }
  }

  void setUnread(int value) {
    _unread = value < 0 ? 0 : value;
    notifyListeners();
  }

  void _connect(AppUser user) {
    final role = user.roleName.toLowerCase().replaceAll(RegExp(r'[\s\-_]'), '');
    final designation = user.designation;
    final isSuper = Permissions.of(user).isSuperAdmin;

    final socket = io.io(
      AppConfig.serverOrigin,
      io.OptionBuilder()
          .setTransports(['websocket', 'polling'])
          .disableAutoConnect()
          .enableReconnection()
          .build(),
    );
    _socket = socket;

    void authenticate() => socket.emit('authenticate', {
          'userId': user.id,
          'role': role,
          'roleName': user.roleName,
          'designation': designation,
        });

    socket.onConnect((_) => authenticate());
    socket.on('reconnect', (_) => authenticate());
    socket.on('notification', (payload) {
      final json = asJson(payload);
      final id = str(json, const ['_id', 'id']);
      if (id.isNotEmpty) {
        if (_recentIds.contains(id)) return;
        _recentIds.add(id);
        Timer(const Duration(seconds: 5), () => _recentIds.remove(id));
      }
      final rooms = json['targetRooms'];
      final toMe = rooms is List && rooms.contains('user:${user.id}');
      final isAdmin = isSuper || role.contains('admin');
      final toAdminRoom = isAdmin &&
          rooms is List &&
          (rooms.contains('role:admin') || rooms.contains('role:superadmin') || rooms.contains('role:panel'));
      final forMe = isSuper || toMe || toAdminRoom;
      onLive?.call(AppNotification(json), direct: forMe);
      // Non-admin users only see notifications targeted at them.
      if (!forMe) return;
      _incoming.add(AppNotification(json));
      _unread += 1;
      notifyListeners();
      // Re-sync with the server count shortly after.
      Timer(const Duration(seconds: 2), refreshUnread);
    });
    socket.connect();
  }

  void _stop() {
    _poll?.cancel();
    _poll = null;
    _socket?.dispose();
    _socket = null;
    _sessionUserId = null;
    if (_unread != 0) {
      _unread = 0;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    _stop();
    _incoming.close();
    super.dispose();
  }
}
