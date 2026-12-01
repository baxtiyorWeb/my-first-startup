import 'package:material_ui/material_ui.dart';
import '../models/notification_item.dart';
import 'notifications_repository.dart';

class NotificationsController extends ChangeNotifier {
  final NotificationsRepository _repository;

  List<NotificationItem> _items = [];
  bool _isLoading = true;
  int _unreadCount = 0;
  int _loadSeq = 0;
  Future<void>? _loadInFlight;
  bool _disposed = false;

  NotificationsController(
    this._repository, {
    bool autoLoad = true,
  }) {
    if (autoLoad) {
      load();
    } else {
      _isLoading = false;
    }
  }

  List<NotificationItem> get items => _items;
  bool get isLoading => _isLoading;
  int get unreadCount => _unreadCount;

  void _recomputeUnread() {
    var count = 0;
    for (final item in _items) {
      if (!item.isRead) count++;
    }
    _unreadCount = count;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load() {
    if (_loadInFlight != null) return _loadInFlight!;
    final seq = ++_loadSeq;
    final future = _doLoad(seq);
    _loadInFlight = future;
    future.whenComplete(() {
      if (identical(_loadInFlight, future)) {
        _loadInFlight = null;
      }
    });
    return future;
  }

  Future<void> _doLoad(int seq) async {
    if (_items.isEmpty) {
      _isLoading = true;
      _notify();
    }
    try {
      final fetched = await _repository.getNotifications();
      if (_disposed || seq != _loadSeq) return;
      _items = fetched;
      _recomputeUnread();
    } finally {
      if (!_disposed && seq == _loadSeq) {
        _isLoading = false;
        _notify();
      }
    }
  }

  Future<void> markAsRead(String id) async {
    final seq = _loadSeq;
    await _repository.markAsRead(id);
    if (_disposed || seq != _loadSeq) return;
    final idx = _items.indexWhere((i) => i.id == id);
    if (idx != -1 && !_items[idx].isRead) {
      _items[idx] = _items[idx].copyWith(isRead: true);
      if (_unreadCount > 0) _unreadCount--;
      _notify();
    }
  }

  Future<void> markAllAsRead() async {
    final seq = _loadSeq;
    await _repository.markAllAsRead();
    if (_disposed || seq != _loadSeq) return;
    if (_unreadCount == 0 && _items.every((i) => i.isRead)) return;
    _items = _items.map((i) => i.copyWith(isRead: true)).toList();
    _unreadCount = 0;
    _notify();
  }

  void clear() {
    _loadSeq++;
    _loadInFlight = null;
    if (_items.isEmpty && _unreadCount == 0 && !_isLoading) return;
    _items = [];
    _unreadCount = 0;
    _isLoading = false;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
