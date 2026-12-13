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
  'void': 'คืนเงิน (ทั้งบิล)',
  'refund': 'คืนเงิน',
  'receive': 'รับเข้า',
  'adjust': 'ปรับยอดนับ',
  'create': 'ยอดตั้งต้น',
  'waste': 'เสีย/หมดอายุ',
  'use': 'ใช้เอง',
  'lost': 'สูญหาย',
  'return': 'คืนผู้ขาย',
  'transfer_out': 'ส่งไปสาขา',
  'transfer_in': 'รับจากสาขาหลัก',
};
const removeReasons = ['waste', 'use', 'lost', 'return'];

/// Colours a product button on the sell screen may have (v9).
const tileColors = ['grey', 'red', 'orange', 'amber', 'green', 'teal', 'blue', 'violet'];

/// Shapes of a product button (v9).
const tileShapes = ['square', 'circle', 'diamond', 'hexagon'];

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

  /// Sold without VAT (e.g. fresh vegetables, eggs).
  final bool vatExempt;

  /// v9: barcode for scanning; false = sold without counting stock.
  final String? barcode;
  final bool trackStock;

  /// v9: sell-screen button: 'color' (colour + shape) or 'image' (the photo).
  final String tileMode;
  final String? tileColor;
  final String tileShape;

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
    this.vatExempt = false,
    this.barcode,
    this.trackStock = true,
    this.tileMode = 'color',
    this.tileColor,
    this.tileShape = 'square',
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
    vatExempt: j['vat_exempt'] == true,
    barcode: j['barcode'] as String?,
    trackStock: j['track_stock'] != false,
    // products saved before v9 had only a photo: keep showing it
    tileMode: j['tile_mode'] as String? ?? (j['image_url'] != null ? 'image' : 'color'),
    tileColor: j['tile_color'] as String?,
    tileShape: j['tile_shape'] as String? ?? 'square',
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
    'vat_exempt': vatExempt,
    'barcode': barcode,
    'track_stock': trackStock,
    'tile_mode': tileMode,
    'tile_color': tileColor,
    'tile_shape': tileShape,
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
    vatExempt: vatExempt,
    barcode: barcode,
    trackStock: trackStock,
    tileMode: tileMode,
    tileColor: tileColor,
    tileShape: tileShape,
  );

  bool get isKg => unit == 'kg';
  bool get isOut => trackStock && stock <= 0;
  bool get isLow => trackStock && !isOut && stock <= lowAt;

  /// Show the photo on the sell screen (when there is one).
  bool get showsImage => tileMode == 'image' && imageUrl != null;

  /// Most that may go in the cart while online.
  double get sellable => trackStock ? stock : double.infinity;
  String get unitText => unitLabel(unit);
}

class SaleItem {
  final int id;
  final String productName;
  final String unit;
  final double quantity;
  final double unitPrice;
  final double subtotal;
  final bool vatExempt;
  const SaleItem({
    this.id = 0,
    required this.productName,
    required this.unit,
    required this.quantity,
    required this.unitPrice,
    required this.subtotal,
    this.vatExempt = false,
  });
  SaleItem.fromJson(Map<String, dynamic> j)
    : id = i(j['sale_item_id']),
      productName = j['product_name'] as String? ?? '',
      unit = j['unit'] as String? ?? 'item',
      quantity = n(j['quantity']),
      unitPrice = n(j['unit_price']),
      subtotal = n(j['subtotal']),
      vatExempt = j['vat_exempt'] == true;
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

  /// VAT split (prices include VAT): total = vatBase + vatAmount + exemptAmount.
  /// vatRate is null when the shop was not VAT registered at the time.
  final double? vatRate;
  final double vatBase, vatAmount, exemptAmount;

  /// receipt or abb_tax_invoice (ใบกำกับภาษีอย่างย่อ); posNo is the device's machine number.
  final String docKind;
  final String? posNo;

  /// Number of the full tax invoice made for this bill, if any.
  final String? taxInvoiceNo;

  /// v9: money given back so far, and each refund.
  final double refunded;
  final List<Refund> refunds;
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
      vatRate = nOrNull(j['vat_rate']),
      vatBase = n(j['vat_base']),
      vatAmount = n(j['vat_amount']),
      exemptAmount = n(j['exempt_amount']),
      docKind = j['doc_kind'] as String? ?? 'receipt',
      posNo = j['pos_no'] as String?,
      taxInvoiceNo = (j['tax_invoice'] as Map?)?['invoice_no'] as String?,
      refunded = n(j['refunded_amount']),
      refunds = ((j['refunds'] as List?) ?? []).map((e) => Refund.fromJson(e as Map<String, dynamic>)).toList(),
      items = ((j['sale_items'] as List?) ?? []).map((e) => SaleItem.fromJson(e as Map<String, dynamic>)).toList()
        ..sort((a, b) => a.id.compareTo(b.id));
  /// Cancelled before v9 (whole bill, money and stock back).
  bool get voided => status == 'voided';

  /// How much of line [saleItemId] was given back already.
  double refundedQty(int saleItemId) =>
      refunds.fold(0.0, (s, r) => s + (r.items[saleItemId] ?? 0));

  /// What can still be given back of line [it].
  double refundable(SaleItem it) => it.quantity - refundedQty(it.id);

  /// Every line given back (or cancelled before v9).
  bool get fullyRefunded => voided || (items.isNotEmpty && items.every((it) => refundable(it) <= 0));
  bool get partlyRefunded => !fullyRefunded && refunds.isNotEmpty;

  /// What the shop kept.
  double get kept => voided ? 0 : total - refunded;

  /// "คืนเงินแล้ว", "คืนเงินบางส่วน" or null.
  String? get refundLabel => fullyRefunded ? 'คืนเงินแล้ว' : (partlyRefunded ? 'คืนเงินบางส่วน' : null);
  bool get isTaxInvoice => docKind == 'abb_tax_invoice';

  /// Receipt number, or the database number for bills made before v6.
  String get number => receiptNo ?? '#$id';

  double? get change => cashReceived == null ? null : cashReceived! - cash;
}

/// One refund of a bill (v9).
class Refund {
  final int id;
  final String date;
  final double amount, cash, transfer;
  final String? reason;
  final String? byName;

  /// Quantity given back, by sale_item_id.
  final Map<int, double> items;
  Refund.fromJson(Map<String, dynamic> j)
    : id = i(j['refund_id']),
      date = j['refunded_at'] as String? ?? '',
      amount = n(j['amount']),
      cash = n(j['cash_amount']),
      transfer = n(j['transfer_amount']),
      reason = j['reason'] as String?,
      byName = j['created_by_name'] as String?,
      items = {
        for (final e in ((j['items'] as List?) ?? const []).cast<Map>())
          i(e['sale_item_id']): n(e['quantity']),
      };
}

class SummaryRow {
  final String period;
  final int bills;
  final double revenue, cost, profit, cash, transfer;

  /// v9: sales before discount, bill discounts and refunds (revenue = gross - discounts - refunds).
  final double gross, discounts, refunds;

  /// Hour of the day (0-23) when grouped by hour.
  final int? hour;
  const SummaryRow({
    this.period = '',
    this.bills = 0,
    this.revenue = 0,
    this.cost = 0,
    this.profit = 0,
    this.cash = 0,
    this.transfer = 0,
    this.gross = 0,
    this.discounts = 0,
    this.refunds = 0,
    this.hour,
  });
  SummaryRow.fromJson(Map<String, dynamic> j)
    : period = (j['period'] as String).substring(0, 10),
      bills = i(j['bills']),
      revenue = n(j['revenue']),
      cost = n(j['cost']),
      profit = n(j['profit']),
      cash = n(j['cash']),
      transfer = n(j['transfer']),
      // before v9 the database sent no gross: revenue was the whole of it
      gross = j.containsKey('gross') ? n(j['gross']) : n(j['revenue']),
      discounts = n(j['discounts']),
      refunds = n(j['refunds']),
      hour = j['hour'] == null ? null : i(j['hour']);

  SummaryRow operator +(SummaryRow o) => SummaryRow(
    period: period,
    bills: bills + o.bills,
    revenue: revenue + o.revenue,
    cost: cost + o.cost,
    profit: profit + o.profit,
    cash: cash + o.cash,
    transfer: transfer + o.transfer,
    gross: gross + o.gross,
    discounts: discounts + o.discounts,
    refunds: refunds + o.refunds,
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

  /// v10: the branch this person works at. Older saved profiles have none:
  /// then the shop has one branch, the main one.
  final int? branchId;
  final String branchName;
  final bool branchMain;

  /// The owner and main-branch staff may look at every branch.
  final bool seesAllBranches;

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
    this.branchId,
    this.branchName = '',
    this.branchMain = true,
    this.seesAllBranches = false,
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
    branchId: (j['branch_id'] as num?)?.toInt(),
    branchName: j['branch_name'] as String? ?? '',
    branchMain: j['branch_main'] != false,
    seesAllBranches: j['sees_all_branches'] == true,
  );
}

/// One branch of the shop (branch_list).
class Branch {
  final int id;
  final String name;
  final bool isMain;
  final bool isActive;
  const Branch({required this.id, required this.name, this.isMain = false, this.isActive = true});
  factory Branch.fromJson(Map<String, dynamic> j) => Branch(
    id: (j['branch_id'] as num).toInt(),
    name: j['name'] as String? ?? '',
    isMain: j['is_main'] == true,
    isActive: j['is_active'] != false,
  );
}

/// What the shop prints on its receipts (set by the owner on the website).
class ReceiptHeader {
  final String name;
  final String? address;
  final String? phone;
  final String? footer;

  /// VAT (v8). Prices include VAT.
  final bool vatRegistered;
  final double vatRate;
  final String? taxId;
  final String branchNo;

  /// Print ใบกำกับภาษีอย่างย่อ on devices that have a machine number.
  final bool taxInvoice;

  /// Machine number of each selling device, by receipt tag.
  final Map<String, String> machines;

  const ReceiptHeader({
    required this.name,
    this.address,
    this.phone,
    this.footer,
    this.vatRegistered = false,
    this.vatRate = 7,
    this.taxId,
    this.branchNo = '00000',
    this.taxInvoice = false,
    this.machines = const {},
  });
  factory ReceiptHeader.fromJson(Map<String, dynamic> j, Object? storeName) => ReceiptHeader(
    name: (j['name'] ?? storeName ?? '') as String,
    address: j['address'] as String?,
    phone: j['phone'] as String?,
    footer: j['footer'] as String?,
    vatRegistered: j['vat_registered'] == true,
    vatRate: j['vat_rate'] == null ? 7 : n(j['vat_rate']),
    taxId: j['tax_id'] as String?,
    branchNo: j['branch_no'] as String? ?? '00000',
    taxInvoice: j['tax_invoice'] == true,
    machines: {
      for (final e in ((j['machines'] as Map?) ?? const {}).entries)
        if (e.value != null) e.key.toString(): e.value.toString(),
    },
  );

  /// "สำนักงานใหญ่" or "สาขาที่ 00001".
  String get branchLabel => branchLabelOf(branchNo);

  /// Machine number of the device that printed receipt [receiptNo].
  String? machineFor(String? receiptNo) => receiptNo == null ? null : machines[receiptNo.split('-').first];
}

String branchLabelOf(String? b) => b == null || b == '00000' ? 'สำนักงานใหญ่' : 'สาขาที่ $b';

/// Splits a bill's VAT the way checkout_sale does: the bill discount is
/// shared by value between exempt and other goods; VAT is taken out of the rest.
({double base, double vat, double exempt}) vatSplit({
  required double subtotal,
  required double exemptSubtotal,
  required double discount,
  required double total,
  required double rate,
}) {
  // half away from zero, like PostgreSQL's round(); the nudge undoes float error (6.295 → 6.30)
  double r2(num x) => (x * 100 + (x >= 0 ? 1e-6 : -1e-6)).round() / 100;
  final exempt = subtotal > 0 ? r2(exemptSubtotal - r2(discount * exemptSubtotal / subtotal)) : 0.0;
  final vat = r2((total - exempt) * rate / (100 + rate));
  return (base: r2(total - exempt - vat), vat: vat, exempt: exempt);
}
