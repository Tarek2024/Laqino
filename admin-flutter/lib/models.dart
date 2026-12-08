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
class OpsPharmacy {
  const OpsPharmacy({required this.pharmacy, required this.state, this.region = '', this.pool = '',
    this.at = 0, this.sentAt = 0, this.reservedUntil = 0, this.shape = '', this.available = 0, this.total = 0,
    this.price, this.review = ''});
  final String pharmacy, state, region, pool, shape, review;

  /// آخر حدث على الصيدلية، وقت ما اتبعتتلها الروشتة، ولحد إمتى هي حاجزة الروشتة.
  final int at, sentAt, reservedUntil;
  final int available, total;
  final num? price;
  static OpsPharmacy fromJson(Map<String, dynamic> j) {
    final r = (j['reply'] is Map) ? Map<String, dynamic>.from(j['reply'] as Map) : const <String, dynamic>{};
    return OpsPharmacy(pharmacy: _asString(j['pharmacy']), state: _asString(j['state']),
      region: _asString(j['region']), pool: _asString(j['pool']), at: _asInt(j['at']) ?? 0,
      sentAt: _asInt(j['sent_at']) ?? 0, reservedUntil: _asInt(j['reserved_until']) ?? 0,
      shape: _asString(r['shape']), available: _asInt(r['available']) ?? 0, total: _asInt(r['total']) ?? 0,
      price: _asNum(r['price']), review: _asString(r['review']));
  }
}

class OpsStop {
  const OpsStop({required this.shop, required this.state, this.total, this.minutes = 0});
  final String shop, state;
  final num? total;

  /// عمر المحطة بالدقايق من آخر حدث عليها (استلام/جاهز/قبول/إنشاء).
  final int minutes;
  static OpsStop fromJson(Map<String, dynamic> j) => OpsStop(shop: _asString(j['shop']),
    state: _asString(j['state']), total: _asNum(j['total']), minutes: _asInt(j['minutes']) ?? 0);
}

class FeedItem {
  const FeedItem({
    required this.kind,
    required this.id,
    this.title = '',
    this.status = '',
    this.customer = '',
    this.phone = '',
    this.party = '',
    this.region = '',
    this.amount,
    this.fee = 0,
    this.commission = 0,
    this.needs,
    this.minutes,
    this.at = 0,
    this.partial = false,
    this.rxKind = 'rx',
    this.pre = false,
    this.noFeeInApp = false,
    this.searchState = '',
    this.origin = '',
    this.originLabel = '',
    this.originName = '',
    this.pickup = '',
    this.dropoff = '',
    this.details = '',
    this.courier = '',
    this.accepted = false,
    this.acceptedAt = 0,
    this.fare,
    this.fareStatus = '',
    this.offerFee,
    this.pdPrice,
    this.pdNote = '',
    this.flag = '',
    this.sent = 0,
    this.replied = 0,
    this.partialCount = 0,
    this.refused = 0,
    this.silent = 0,
    this.seenNoReply = 0,
    this.expired = 0,
    this.pharmacies = const <OpsPharmacy>[],
    this.stops = const <OpsStop>[],
    this.version = 0,
    this.courierId = 0,
    this.farePending = false,
    this.reassigns = 0,
    this.stopsDeclined = false,
    this.rejectedReplies = 0,
    this.disputeReason = '',
    this.partyPhone = '',
    this.note = '',
    this.parentRx = 0,
    this.searches = const <int>[],
    this.imageIds = const <int>[],
  });

  final String kind;
  final int id;
  final String title;
  final String status;
  final String customer;

  /// تليفون العميل من الفيد — الأدمن بيتصل من غير ما يفتح شاشة تانية.
  final String phone;
  final String party;
  final String region;
  final num? amount;

  /// الأجرة الخام (`fee`) — بتفرّق «لسه ما اتحددتش» عن «بلا أجرة داخل التطبيق».
  final num fee;

  /// عمولة الطلب (طلب السلة) — المندوب اللي رصيده أقل منها ما ينفعش يتعيّن.
  final num commission;
  final String? needs;
  final int? minutes;
  final int at;
  final bool partial;

  /// prescriptions.kind: 'rx' روشتة أو 'item' بحث نواقص.
  final String rxKind;

  /// طلب منتجات لسه مستني قبول الصيدلية (مفيش طلب دليفري ولا مندوب لسه).
  final bool pre;

  /// طلب مندوب من مؤسسة بلا أجرة داخل التطبيق (fee=0 معتمدة).
  final bool noFeeInApp;
  final String searchState, origin, originLabel, originName, pickup, dropoff, details, courier, fareStatus, pdNote, flag;
  final bool accepted;
  final int acceptedAt;
  final num? fare, offerFee, pdPrice;
  final int sent, replied, partialCount, refused, silent, seenNoReply, expired;
  final List<OpsPharmacy> pharmacies;
  final List<OpsStop> stops;

  /// رقم نسخة الطلب من الفيد نفسه (`version`) — بيمنع تعارض أدمنين في التعيين/التبديل.
  final int version;

  /// مندوب الطلب الحالي (0 لو مفيش) — بنستثنيه من شيت التبديل.
  final int courierId;

  /// فيه قاومة أجرة معلقة على الطلب — السيرفر بيرفض التعيين/التبديل لحد ما تتقفل.
  final bool farePending;

  /// كام مرة رجع الطلب لحلقة البحث (audit_log order.reassign) — الأدمن كان بيشوف الدقايق بس.
  final int reassigns;

  /// طلب سلة كل محطاته اعتذرت: مستحيل يتنفّذ، والصف لازم يقولها صريح.
  final bool stopsDeclined;

  /// ردود الصيدلية اللي رفضتها الإدارة (rx_counts.rejected).
  final int rejectedReplies;

  /// سبب اعتراض العميل — جاي في الفيد نفسه بدل ما الأدمن يفتح تاب الطلبات يدور عليه.
  final String disputeReason;

  /// تليفون الجهة (صيدلية طلب المنتجات) — عشان الأدمن يتصل بدل ما الصف يبقى بلا وسيلة تواصل.
  final String partyPhone;

  /// ملاحظة العميل على الروشتة (prescriptions.note) — كانت في شاشة تانية والأدمن يلف يدور عليها.
  final String note;

  /// الروشتة الأصلية لو الصف ده «بحث نواقص» (rx_search_links.parent_prescription_id).
  final int parentRx;

  /// أبحاث النواقص اللي اتعملت على الروشتة دي.
  final List<int> searches;

  /// صور الروشتة — الأدمن يشوفها في المركز من غير ما يفتح شاشة تانية.
  final List<int> imageIds;

  bool get isRx => kind == 'rx';
  bool get isCart => kind == 'cart';
  bool get isCourierRequest => kind == 'courier';
  bool get isDelivery => kind == 'delivery';

  /// طلب العميل من محل: توصيل لعميل وطلب مندوب في نفس الوقت، فبيدخل الفلترين.
  bool get shopOrder => origin == 'shop_order';

  /// طلب منتجات مستني قبول الصيدلية — مفيش مندوب ولا طلب دليفري لسه، فمفيش أزرار تدخل.
  bool get isProduct => kind == 'product';

  /// الإجراءات المسموحة من السيرفر فعلًا — نفس قواعد assign/reassign/cancel/complete.
  /// التعيين/التبديل بيتقفلوا لو فيه قاومة أجرة معلقة (السيرفر بيرفض 409).
  bool get canAssignCourier => !isRx && !isCart && !isProduct && status == 'searching' && !farePending;
  bool get canTransferCourier => !isRx && !isCart && !isProduct && (status == 'assigned' || status == 'heading_pickup') && !farePending;
  bool get canReassignCourier => canTransferCourier;
  bool get canCancel => (isRx || isProduct)
      ? false
      : isCart
          ? kCartOpen.contains(status)
          : (status != 'completed' && status != 'cancelled');
  bool get canCartAssign => isCart && status == 'searching';
  bool get canCartComplete => isCart && kCartCompleteFrom.contains(status);
  bool get canShopDelivery => isCart && status == 'searching';
  bool get canCompleteManual => !isRx && !isCart && !isProduct && status == 'awaiting_confirmation';
  bool get canResolveDispute => !isRx && !isCart && status == 'disputed';

  /// حالات طلب السلة اللي السيرفر بيقبل فيها الإلغاء (cart.py: CART_ADMIN_OPEN).
  static const Set<String> kCartOpen = {'searching', 'assigned', 'collecting', 'heading_customer', 'arrived'};

  /// حالات «تم التسليم يدوي» لطلب السلة (cart.py: CART_ADMIN_COMPLETE_FROM).
  static const Set<String> kCartCompleteFrom = {'collecting', 'heading_customer', 'arrived'};

  static FeedItem fromJson(Map<String, dynamic> j) {
    final k = (j['rx_counts'] is Map) ? Map<String, dynamic>.from(j['rx_counts'] as Map) : const <String, dynamic>{};
    return FeedItem(
      kind: _asString(j['kind']),
      id: _asInt(j['id']) ?? 0,
      title: _asString(j['title']),
      status: _asString(j['status']),
      customer: _asString(j['customer']),
      phone: _asString(j['phone']),
      party: _asString(j['party']),
      region: _asString(j['region']),
      amount: _asNum(j['amount']),
      fee: _asNum(j['fee']) ?? 0,
      commission: _asNum(j['commission']) ?? 0,
      needs: (j['needs'] == null || '${j['needs']}'.isEmpty) ? null : '${j['needs']}',
      minutes: _asInt(j['minutes']),
      at: _asInt(j['at']) ?? 0,
      partial: j['partial'] == true,
      rxKind: _asString(j['rx_kind']).isEmpty ? 'rx' : _asString(j['rx_kind']),
      pre: j['pre'] == true,
      noFeeInApp: j['no_fee_in_app'] == true,
      searchState: _asString(j['search_state']),
      origin: _asString(j['origin']),
      originLabel: _asString(j['origin_label']),
      originName: _asString(j['origin_name']),
      pickup: _asString(j['pickup']),
      dropoff: _asString(j['dropoff']),
      details: _asString(j['details']),
      courier: _asString(j['courier']),
      accepted: j['accepted'] == true,
      acceptedAt: _asInt(j['accepted_at']) ?? 0,
      fare: _asNum(j['fare']),
      fareStatus: _asString(j['fare_status']),
      offerFee: _asNum(j['offer_fee']),
      pdPrice: _asNum(j['pd_price']),
      pdNote: _asString(j['pd_note']),
      flag: _asString(j['flag']),
      sent: _asInt(k['sent']) ?? 0,
      replied: _asInt(k['replied']) ?? 0,
      partialCount: _asInt(k['partial']) ?? 0,
      refused: _asInt(k['refused']) ?? 0,
      silent: _asInt(k['silent']) ?? 0,
      seenNoReply: _asInt(k['seen']) ?? 0,
      expired: _asInt(k['expired']) ?? 0,
      pharmacies: (j['pharmacies'] is List)
          ? (j['pharmacies'] as List).whereType<Map>().map((e) => OpsPharmacy.fromJson(Map<String, dynamic>.from(e))).toList()
          : const <OpsPharmacy>[],
      version: _asInt(j['version']) ?? 0,
      courierId: _asInt(j['courier_id']) ?? 0,
      farePending: j['fare_pending'] == true,
      reassigns: _asInt(j['reassigns']) ?? 0,
      disputeReason: _asString(j['dispute_reason']),
      partyPhone: _asString(j['party_phone']),
      note: _asString(j['note']),
      parentRx: _asInt(j['parent_rx']) ?? 0,
      searches: (j['searches'] is List) ? (j['searches'] as List).whereType<num>().map((e) => e.toInt()).toList() : const <int>[],
      imageIds: (j['files'] is List)
          ? (j['files'] as List).whereType<Map>().map((e) => _asInt(e['id']) ?? 0).where((x) => x > 0).toList()
          : const <int>[],
      stopsDeclined: j['stops_declined'] == true,
      rejectedReplies: _asInt(k['rejected']) ?? 0,
      stops: (j['stops'] is List)
          ? (j['stops'] as List).whereType<Map>().map((e) => OpsStop.fromJson(Map<String, dynamic>.from(e))).toList()
          : const <OpsStop>[],
    );
  }
}

class Feed {
  const Feed({
    this.unread = 0,
    this.needs = 0,
    this.items = const <FeedItem>[],
    this.counts = const <String, int>{},
    this.total = 0,
    this.truncated = false,
  });

  final int unread;
  final int needs;
  final List<FeedItem> items;

  /// عدّادات الفلاتر من السيرفر (`counts`): all/rx/delivery/cart/courier/partial/needs.
  final Map<String, int> counts;

  /// إجمالي الأحداث على السيرفر (مش طول الصفحة) — عشان يبان إن فيه أكتر من اللي معروض.
  final int total;

  /// السيرفر قرأ أحدث 200 صف لكل قسم ووقف — الأرقام على اللي وصله، واللي أقدم منه مش محسوب.
  final bool truncated;

  static Feed fromJson(Map<String, dynamic> j) => Feed(
        unread: _asInt(j['unread']) ?? 0,
        needs: _asInt(j['needs']) ?? 0,
        total: _asInt(j['total']) ?? 0,
        truncated: j['truncated'] == true,
        counts: (j['counts'] is Map)
            ? (j['counts'] as Map).map((k, v) => MapEntry('$k', _asInt(v) ?? 0))
            : const <String, int>{},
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
    this.coversKnown = false,
    this.available,
  });

  final int id;
  final String name;
  final String phone;
  final String region;
  final bool coversOrder;

  /// السيرفر رجّع `covers_order` فعلًا (مش null) — من غيرها منحجبش مندوب على الفاضي.
  final bool coversKnown;
  final num? available;

  static Courier fromJson(Map<String, dynamic> j) => Courier(
        id: _asInt(j['id']) ?? 0,
        name: _asString(j['name']),
        phone: _asString(j['phone']),
        region: _asString(j['region_name']),
        coversOrder: j['covers_order'] == true,
        coversKnown: j['covers_order'] != null,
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
