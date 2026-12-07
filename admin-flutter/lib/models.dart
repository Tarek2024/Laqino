/// نماذج البيانات اللي بترجع من السيرفر (نفس شكل ردود /api).
library;

int? _asInt(dynamic v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse('$v');
}

num? _asNum(dynamic v) {
  if (v == null) return null;
  if (v is num) return v;
  return num.tryParse('$v');
}

String _asString(dynamic v) => v == null ? '' : '$v';

class Session {
  const Session({
    required this.token,
    required this.role,
    this.name = '',
    this.phone = '',
  });

  final String token;
  final String role;
  final String name;
  final String phone;

  Session copyWith({String? role, String? name, String? phone}) => Session(
        token: token,
        role: role ?? this.role,
        name: name ?? this.name,
        phone: phone ?? this.phone,
      );

  Map<String, dynamic> toJson() => {
        'token': token,
        'role': role,
        'name': name,
        'phone': phone,
      };

  static Session? fromJson(Object? json) {
    if (json is! Map) return null;
    final token = json['token'];
    if (token is! String || token.isEmpty) return null;
    return Session(
      token: token,
      role: _asString(json['role']),
      name: _asString(json['name']),
      phone: _asString(json['phone']),
    );
  }
}

/// طلب دليفري — من `GET /api/admin/orders`.
class DeliveryOrder {
  const DeliveryOrder({
    required this.id,
    required this.status,
    this.fee,
    this.commission,
    this.originType = '',
    this.pickup = '',
    this.dropoff = '',
    this.customer = '',
    this.courier,
    this.courierId,
    this.createdAt = 0,
    this.dispute,
    this.regionId = 0,
    this.vehicleType = '',
    this.fareStatus = '',
    this.searchStartedAt = 0,
    this.version = 0,
  });

  final int id;
  final String status;
  final num? fee;
  final num? commission;
  final String originType;
  final String pickup;
  final String dropoff;
  final String customer;
  final String? courier;
  final int? courierId;
  final int createdAt;
  final String? dispute;
  final int regionId;
  final String vehicleType;
  final String fareStatus;
  final int searchStartedAt;

  /// رقم نسخة الطلب — بيتبعت مع أي تعيين/تحويل من الأدمن عشان يمنع تعارض أدمنين.
  final int version;

  static DeliveryOrder fromJson(Map<String, dynamic> j) => DeliveryOrder(
        id: _asInt(j['id']) ?? 0,
        status: _asString(j['status']),
        fee: _asNum(j['fee']),
        commission: _asNum(j['commission']),
        originType: _asString(j['origin_type']),
        pickup: _asString(j['pickup_text']),
        dropoff: _asString(j['dropoff_text']),
        customer: _asString(j['customer']),
        courier: (j['courier'] == null || '${j['courier']}'.isEmpty) ? null : '${j['courier']}',
        courierId: _asInt(j['courier_id']),
        createdAt: _asInt(j['created_at']) ?? 0,
        dispute: (j['dispute'] == null || '${j['dispute']}'.isEmpty) ? null : '${j['dispute']}',
        regionId: _asInt(j['region_id']) ?? 0,
        vehicleType: _asString(j['vehicle_type']),
        fareStatus: _asString(j['fare_status']),
        searchStartedAt: _asInt(j['search_started_at']) ?? 0,
        version: _asInt(j['version']) ?? 0,
      );
}

/// روشتة — من `GET /api/admin/prescriptions`.
class RxItem {
  const RxItem({
    required this.id,
    required this.status,
    this.note = '',
    this.customer = '',
    this.createdAt = 0,
    this.images = const <int>[],
    this.archived = false,
  });

  final int id;
  final String status;
  final String note;
  final String customer;
  final int createdAt;
  final List<int> images;

  /// مؤرشفة (soft) — بتظهر في تاب «مؤرشفة» بس.
  final bool archived;

  static RxItem fromJson(Map<String, dynamic> j) => RxItem(
        id: _asInt(j['id']) ?? 0,
        status: _asString(j['status']),
        note: _asString(j['note']),
        customer: _asString(j['customer']),
        createdAt: _asInt(j['created_at']) ?? 0,
        archived: j['archived'] == true || _asInt(j['archived_at']) != null,
        images: (j['images'] is List)
            ? (j['images'] as List).map(_asInt).whereType<int>().toList()
            : const <int>[],
      );
}

/// صيدلية معتمدة — من `GET /api/admin/providers?status=approved`.
class Pharmacy {
  const Pharmacy({
    required this.id,
    required this.userId,
    this.name = '',
    this.region = '',
    this.isOpen = false,
    this.inDistribution = false,
  });

  final int id;

  /// رقم حساب الصيدلية — هو اللي بيتحط في `provider_id` عند التوجيه.
  final int userId;
  final String name;
  final String region;
  final bool isOpen;
  final bool inDistribution;

  static Pharmacy fromJson(Map<String, dynamic> j) => Pharmacy(
        id: _asInt(j['id']) ?? 0,
        userId: _asInt(j['user_id']) ?? 0,
        name: _asString(j['name_ar']).isEmpty ? _asString(j['name']) : _asString(j['name_ar']),
        region: _asString(j['region_name']),
        isOpen: _asInt(j['is_open']) == 1,
        inDistribution: _asInt(j['distribution_enabled']) == 1,
      );
}

/// صف في جرس اللوحة — من `GET /api/admin/notifications`.
class FeedItem {
  const FeedItem({
    required this.kind,
    required this.id,
    this.title = '',
    this.status = '',
    this.customer = '',
    this.party = '',
    this.region = '',
    this.amount,
    this.needs,
    this.minutes,
    this.at = 0,
  });

  final String kind;
  final int id;
  final String title;
  final String status;
  final String customer;
  final String party;
  final String region;
  final num? amount;
  final String? needs;
  final int? minutes;
  final int at;

  bool get isRx => kind == 'rx';

  static FeedItem fromJson(Map<String, dynamic> j) => FeedItem(
        kind: _asString(j['kind']),
        id: _asInt(j['id']) ?? 0,
        title: _asString(j['title']),
        status: _asString(j['status']),
        customer: _asString(j['customer']),
        party: _asString(j['party']),
        region: _asString(j['region']),
        amount: _asNum(j['amount']),
        needs: (j['needs'] == null || '${j['needs']}'.isEmpty) ? null : '${j['needs']}',
        minutes: _asInt(j['minutes']),
        at: _asInt(j['at']) ?? 0,
      );
}

class Feed {
  const Feed({this.unread = 0, this.needs = 0, this.items = const <FeedItem>[]});

  final int unread;
  final int needs;
  final List<FeedItem> items;

  static Feed fromJson(Map<String, dynamic> j) => Feed(
        unread: _asInt(j['unread']) ?? 0,
        needs: _asInt(j['needs']) ?? 0,
        items: (j['items'] is List)
            ? (j['items'] as List)
                .whereType<Map>()
                .map((e) => FeedItem.fromJson(Map<String, dynamic>.from(e)))
                .toList()
            : const <FeedItem>[],
      );
}

/// طلب سلة (تعدد محلات/صيدليات) — من `GET /api/admin/cart-orders`.
class CartOrder {
  const CartOrder({
    required this.id,
    required this.status,
    this.customerName = '',
    this.customerPhone = '',
    this.courierName,
    this.region = '',
    this.dropoff = '',
    this.note = '',
    this.fee = 0,
    this.commission = 0,
    this.createdAt = 0,
    this.waitingMinutes,
    this.open = false,
    this.canCancel = false,
    this.canAssign = false,
    this.canComplete = false,
    this.canShopDelivery = false,
    this.stops = const <String>[],
  });

  final int id;
  final String status;
  final String customerName;
  final String customerPhone;
  final String? courierName;
  final String region;
  final String dropoff;
  final String note;
  final num fee;
  final num commission;
  final int createdAt;
  final int? waitingMinutes;
  final bool open;
  final bool canCancel;
  final bool canAssign;
  final bool canComplete;
  final bool canShopDelivery;

  /// أسماء محطات الطلب (محلات/صيدليات) بالترتيب.
  final List<String> stops;

  static CartOrder fromJson(Map<String, dynamic> j) {
    final cust = j['customer'];
    final cour = j['courier'];
    final can = j['can'];
    final stops = j['stops'];
    bool flag(String k) => can is Map && can[k] == true;
    return CartOrder(
      id: _asInt(j['id']) ?? 0,
      status: _asString(j['status']),
      customerName: cust is Map ? _asString(cust['name']) : '',
      customerPhone: cust is Map ? _asString(cust['phone']) : '',
      courierName: cour is Map ? _asString(cour['name']) : null,
      region: _asString(j['region_name']),
      dropoff: _asString(j['dropoff_text']),
      note: _asString(j['note']),
      fee: _asNum(j['fee']) ?? 0,
      commission: _asNum(j['commission']) ?? 0,
      createdAt: _asInt(j['created_at']) ?? 0,
      waitingMinutes: _asInt(j['waiting_minutes']),
      open: j['open'] == true,
      canCancel: flag('cancel'),
      canAssign: flag('assign'),
      canComplete: flag('complete'),
      canShopDelivery: flag('shop_delivery'),
      stops: stops is List
          ? stops
              .map((s) => s is Map ? _asString(s['name']) : '')
              .where((s) => s.isNotEmpty)
              .toList()
          : const <String>[],
    );
  }
}

/// مندوب للتعيين اليدوي — من `GET /api/admin/cart-couriers`.
class Courier {
  const Courier({
    required this.id,
    this.name = '',
    this.phone = '',
    this.region = '',
    this.coversOrder = false,
    this.available,
  });

  final int id;
  final String name;
  final String phone;
  final String region;
  final bool coversOrder;
  final num? available;

  static Courier fromJson(Map<String, dynamic> j) => Courier(
        id: _asInt(j['id']) ?? 0,
        name: _asString(j['name']),
        phone: _asString(j['phone']),
        region: _asString(j['region_name']),
        coversOrder: j['covers_order'] == true,
        available: _asNum(j['available']),
      );
}

/// مندوب في شاشة تعيين/تحويل طلب توصيل — مع سبب المنع لو مش متاح للطلب ده.
class OrderCourier {
  const OrderCourier({
    required this.id,
    this.name = '',
    this.phone = '',
    this.region = '',
    this.vehicle = '',
    this.coversOrder = false,
    this.availableBalance,
    this.blocked,
    this.rejectedBefore = false,
    this.isAvailable = true,
  });

  final int id;
  final String name;
  final String phone;
  final String region;
  final String vehicle;
  final bool coversOrder;
  final num? availableBalance;
  final String? blocked;
  final bool rejectedBefore;
  final bool isAvailable;

  String get blockedText {
    switch (blocked) {
      case 'region':
        return 'مش بيغطي منطقة الطلب';
      case 'vehicle':
        return 'مركبته مش مناسبة للطلب';
      case 'balance':
        return 'رصيده ما يغطيش العمولة';
      case 'counter_offer':
        return 'فيه قاومة أجرة معلقة';
      default:
        return '';
    }
  }

  static OrderCourier fromJson(Map<String, dynamic> j) => OrderCourier(
        id: _asInt(j['id']) ?? 0,
        name: _asString(j['name']),
        phone: _asString(j['phone']),
        region: _asString(j['region_name']),
        vehicle: _asString(j['vehicle_type']),
        coversOrder: j['covers_order'] == true,
        availableBalance: _asNum(j['available_balance']),
        blocked: (j['blocked'] == null || '${j['blocked']}'.isEmpty) ? null : '${j['blocked']}',
        rejectedBefore: j['rejected_before'] == true,
        isAvailable: j['is_available'] != 0,
      );
}

/// نتيجة التحويل الإداري للروشتة — من `POST /api/admin/prescriptions/<id>/forward`.
/// التحويل نقل: المستهدف بس يفضل عنده صلاحية، والباقي بيتسحب (movedFrom).
class RxTransfer {
  const RxTransfer({this.added = 0, this.already = 0, this.offersOpened = 0, this.movedFrom = const []});
  final int added;
  final int already;
  final int offersOpened;
  final List<int> movedFrom;

  factory RxTransfer.fromJson(Map<String, dynamic> j) {
    int n(Object? v) => v is num ? v.toInt() : 0;
    return RxTransfer(
      added: n(j['added']),
      already: n(j['already']),
      offersOpened: n(j['offers_opened']),
      movedFrom: j['moved_from'] is List
          ? (j['moved_from'] as List).whereType<num>().map((e) => e.toInt()).toList()
          : const [],
    );
  }
}
