import 'package:flutter/foundation.dart';

/// Push ro'yxatdan o'tishning foydalanuvchiga ko'rinadigan holati.
enum PushStatusKind {
  unknown,
  checking,
  ready,
  permissionDenied,
  notConfigured,
  failed,
}

@immutable
class PushStatus {
  final PushStatusKind kind;
  final String? detail;

  const PushStatus(this.kind, {this.detail});

  const PushStatus.unknown() : this(PushStatusKind.unknown);

  bool get isProblem =>
      kind == PushStatusKind.permissionDenied ||
      kind == PushStatusKind.notConfigured ||
      kind == PushStatusKind.failed;

  String get message {
    switch (kind) {
      case PushStatusKind.unknown:
        return 'Holat hali aniqlanmagan';
      case PushStatusKind.checking:
        return 'Tekshirilmoqda...';
      case PushStatusKind.ready:
        return 'Faol — bu qurilma bildirishnoma qabul qiladi';
      case PushStatusKind.permissionDenied:
        return 'Ruxsat berilmagan — tizim sozlamalaridan bildirishnomaga ruxsat bering';
      case PushStatusKind.notConfigured:
        return 'Sozlanmagan — Firebase kaliti ilovaga qo\'shilmagan (google-services.json / GoogleService-Info.plist)';
      case PushStatusKind.failed:
        return detail ?? 'Xatolik yuz berdi — qayta urinib ko\'ring';
    }
  }
}

/// Ilova miqyosidagi push holati: xizmat yozadi, Sozlamalar ekrani o'qiydi.
///
/// Bu ataylab oddiy statik uzatgich: push xizmati ilova umri davomida bitta
/// nusxada yashaydi va Sozlamalar ekrani unga to'g'ridan-to'g'ri bog'lanmaydi.
class PushStatusStore {
  static final ValueNotifier<PushStatus> notifier =
      ValueNotifier<PushStatus>(const PushStatus.unknown());

  /// [PushNotificationService] tomonidan o'rnatiladi; UI "Qayta urinish"
  /// tugmasi shu orqali ishlaydi.
  static Future<void> Function()? retry;

  static void set(PushStatus status) {
    if (notifier.value.kind != status.kind ||
        notifier.value.detail != status.detail) {
      notifier.value = status;
    }
  }

  static void clearRetry() {
    retry = null;
  }
}
