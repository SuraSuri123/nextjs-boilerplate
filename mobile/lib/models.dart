// Shapes of the rows and function results in supabase/schema.sql.
// Mirrors types/database.ts of the website.

double n(Object? v) => v == null ? 0 : (v is num ? v.toDouble() : double.tryParse(v.toString()) ?? 0);
double? nOrNull(Object? v) => v == null ? null : n(v);
int i(Object? v) => v is int ? v : n(v).round();

const unitLabels = {'item': 'ชิ้น', 'kg': 'กก.', 'pack': 'แพ็ก'};
String unitLabel(String u) => unitLabels[u] ?? u;

const paymentLabels = {'cash': 'เงินสด', 'transfer': 'โอน/สแกน', 'mixed': 'เงินสด+โอน'};

const moveLabels = {
  'sale': 'ขาย',
  'void': 'ยกเลิกบิล',
  'receive': 'รับเข้า',
  'adjust': 'ปรับยอดนับ',
  'create': 'ยอดตั้งต้น',
  'waste': 'เสีย/หมดอายุ',
  'use': 'ใช้เอง',
  'lost': 'สูญหาย',
  'return': 'คืนผู้ขาย',
};
const removeReasons = ['waste', 'use', 'lost', 'return'];

class Product {
  final int id;
  final String? sku;
  final String name;
  final String category;
  final String unit;
  final double price;
  final double costPrice;
  final double stock;
  final double lowAt;
  final String? imageUrl;
  final bool isActive;

  const Product({
    required this.id,
    this.sku,
    required this.name,
    required this.category,
    required this.unit,
    required this.price,
    required this.costPrice,
    required this.stock,
    required this.lowAt,
    this.imageUrl,
    this.isActive = true,
  });

  factory Product.fromJson(Map<String, dynamic> j) => Product(
    id: i(j['product_id']),
    sku: j['sku'] as String?,
    name: j['name'] as String? ?? '',
    category: j['category'] as String? ?? '',
    unit: j['unit'] as String? ?? 'item',
    price: n(j['price']),
    costPrice: n(j['cost_price']),
    stock: n(j['stock_quantity']),
    lowAt: n(j['low_stock_at']),
    imageUrl: j['image_url'] as String?,
    isActive: j['is_active'] as bool? ?? true,
  );

  Map<String, dynamic> toJson() => {
    'product_id': id,
    'sku': sku,
    'name': name,
    'category': category,
    'unit': unit,
    'price': price,
    'cost_price': costPrice,
    'stock_quantity': stock,
    'low_stock_at': lowAt,
    'image_url': imageUrl,
    'is_active': isActive,
  };

  Product withStock(double s) => Product(
    id: id,
    sku: sku,
    name: name,
    category: category,
    unit: unit,
    price: price,
    costPrice: costPrice,
    stock: (s * 1000).round() / 1000,
    lowAt: lowAt,
    imageUrl: imageUrl,
    isActive: isActive,
  );

  bool get isKg => unit == 'kg';
  bool get isOut => stock <= 0;
  bool get isLow => !isOut && stock <= lowAt;
  String get unitText => unitLabel(unit);
}

class SaleItem {
  final int id;
  final String productName;
  final String unit;
  final double quantity;
  final double unitPrice;
  final double subtotal;
  const SaleItem({
    this.id = 0,
    required this.productName,
    required this.unit,
    required this.quantity,
    required this.unitPrice,
    required this.subtotal,
  });
  SaleItem.fromJson(Map<String, dynamic> j)
    : id = i(j['sale_item_id']),
      productName = j['product_name'] as String? ?? '',
      unit = j['unit'] as String? ?? 'item',
      quantity = n(j['quantity']),
      unitPrice = n(j['unit_price']),
      subtotal = n(j['subtotal']);
}

/// One bill. Also what a receipt shows.
class Sale {
  final int id;
  final String date;
  final String? receiptNo;
  final String payment;
  final double subtotal;
  final double discount;
  final double total;
  final double cash;
  final double transfer;
  final double? cashReceived;
  final String status;
  final String? sellerName;
  final List<SaleItem> items;

  /// Sold while offline: kept on the phone, not in the database yet.
  final bool queued;

  /// What the owner should check, e.g. stock was short when it reached the database.
  final String? checkNote;
  Sale.fromJson(Map<String, dynamic> j)
    : id = i(j['sale_id']),
      date = j['sale_date'] as String,
      receiptNo = j['receipt_no'] as String?,
      payment = j['payment_method'] as String? ?? 'cash',
      subtotal = n(j['subtotal']),
      discount = n(j['discount_amount']),
      total = n(j['total_amount']),
      cash = n(j['cash_amount']),
      transfer = n(j['transfer_amount']),
      cashReceived = j['cash_received'] == null ? null : n(j['cash_received']),
      status = j['status'] as String? ?? 'completed',
      sellerName = j['created_by_name'] as String?,
      queued = j['_queued'] == true,
      checkNote = j['check_note'] as String?,
      items = ((j['sale_items'] as List?) ?? []).map((e) => SaleItem.fromJson(e as Map<String, dynamic>)).toList()
        ..sort((a, b) => a.id.compareTo(b.id));
  bool get voided => status == 'voided';

  /// Receipt number, or the database number for bills made before v6.
  String get number => receiptNo ?? '#$id';

  double? get change => cashReceived == null ? null : cashReceived! - cash;
}

class SummaryRow {
  final String period;
  final int bills;
  final double revenue, cost, profit, cash, transfer;
  const SummaryRow({
    this.period = '',
    this.bills = 0,
    this.revenue = 0,
    this.cost = 0,
    this.profit = 0,
    this.cash = 0,
    this.transfer = 0,
  });
  SummaryRow.fromJson(Map<String, dynamic> j)
    : period = (j['period'] as String).substring(0, 10),
      bills = i(j['bills']),
      revenue = n(j['revenue']),
      cost = n(j['cost']),
      profit = n(j['profit']),
      cash = n(j['cash']),
      transfer = n(j['transfer']);

  SummaryRow operator +(SummaryRow o) => SummaryRow(
    period: period,
    bills: bills + o.bills,
    revenue: revenue + o.revenue,
    cost: cost + o.cost,
    profit: profit + o.profit,
    cash: cash + o.cash,
    transfer: transfer + o.transfer,
  );

  static SummaryRow sum(Iterable<SummaryRow> rows) => rows.fold(const SummaryRow(), (a, b) => a + b);
}

class StockMove {
  final int id;
  final int productId;
  final double change;
  final String reason;
  final int? saleId;
  final String? note;
  final double? balance;
  final double? unitCost;
  final String createdAt;
  final String? productName;
  final String? productUnit;
  StockMove.fromJson(Map<String, dynamic> j)
    : id = i(j['movement_id']),
      productId = i(j['product_id']),
      change = n(j['change']),
      reason = j['reason'] as String? ?? '',
      saleId = j['sale_id'] == null ? null : i(j['sale_id']),
      note = j['note'] as String?,
      balance = nOrNull(j['balance']),
      unitCost = nOrNull(j['unit_cost']),
      createdAt = j['created_at'] as String,
      productName = (j['products'] as Map<String, dynamic>?)?['name'] as String?,
      productUnit = (j['products'] as Map<String, dynamic>?)?['unit'] as String?;
}

class StockReportRow {
  final int productId;
  final String name, category, unit;
  final bool isActive;
  final double costPrice, opening, received, receivedValue, sold, removed, removedValue, adjusted, closing;
  StockReportRow.fromJson(Map<String, dynamic> j)
    : productId = i(j['product_id']),
      name = j['name'] as String? ?? '',
      category = j['category'] as String? ?? '',
      unit = j['unit'] as String? ?? 'item',
      isActive = j['is_active'] as bool? ?? true,
      costPrice = n(j['cost_price']),
      opening = n(j['opening']),
      received = n(j['received']),
      receivedValue = n(j['received_value']),
      sold = n(j['sold']),
      removed = n(j['removed']),
      removedValue = n(j['removed_value']),
      adjusted = n(j['adjusted']),
      closing = n(j['closing']);
  bool get moved => received != 0 || sold != 0 || removed != 0 || adjusted != 0;
}

class ProductSalesRow {
  final int productId;
  final String name, category, unit;
  final double quantity, revenue, cost, profit;
  final int bills;
  ProductSalesRow.fromJson(Map<String, dynamic> j)
    : productId = i(j['product_id']),
      name = j['name'] as String? ?? '',
      category = j['category'] as String? ?? '',
      unit = j['unit'] as String? ?? 'item',
      quantity = n(j['quantity']),
      bills = i(j['bills']),
      revenue = n(j['revenue']),
      cost = n(j['cost']),
      profit = n(j['profit']);
  int get margin => revenue > 0 ? (profit / revenue * 100).round() : 0;
}

/// The signed-in person (my_profile). For the owner every permission is true.
class Profile {
  final String userId;
  final String username;
  final String displayName;
  final String role;
  final int storeId;
  final String storeName;
  final bool canVoid;
  final bool canReceive;
  final bool canAdjust;
  final bool canEditProducts;
  final bool canViewHistory;
  final bool canViewReports;
  final ReceiptHeader receipt;

  const Profile({
    required this.userId,
    required this.username,
    required this.displayName,
    required this.role,
    required this.storeId,
    required this.storeName,
    required this.canVoid,
    required this.canReceive,
    required this.canAdjust,
    required this.canEditProducts,
    required this.canViewHistory,
    required this.canViewReports,
    required this.receipt,
  });

  bool get isOwner => role == 'owner';

  /// Cost prices are hidden from people who neither edit products nor see reports.
  bool get canSeeCost => canEditProducts || canViewReports;

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
    userId: j['user_id'] as String,
    username: j['username'] as String,
    displayName: j['display_name'] as String,
    role: j['role'] as String,
    storeId: (j['store_id'] as num).toInt(),
    storeName: j['store_name'] as String? ?? '',
    canVoid: j['can_void'] == true,
    canReceive: j['can_receive'] == true,
    canAdjust: j['can_adjust'] == true,
    canEditProducts: j['can_edit_products'] == true,
    canViewHistory: j['can_view_history'] == true,
    canViewReports: j['can_view_reports'] == true,
    receipt: ReceiptHeader.fromJson((j['receipt'] as Map?)?.cast<String, dynamic>() ?? const {}, j['store_name']),
  );
}

/// What the shop prints on its receipts (set by the owner on the website).
class ReceiptHeader {
  final String name;
  final String? address;
  final String? phone;
  final String? footer;
  const ReceiptHeader({required this.name, this.address, this.phone, this.footer});
  factory ReceiptHeader.fromJson(Map<String, dynamic> j, Object? storeName) => ReceiptHeader(
    name: (j['name'] ?? storeName ?? '') as String,
    address: j['address'] as String?,
    phone: j['phone'] as String?,
    footer: j['footer'] as String?,
  );
}
