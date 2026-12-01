/// Data models for the read-only XMU Finance Billing («财务缴费») feature.
library;

/// Parses a currency string such as `￥1,200.00`, `¥500`, or `0.00` into a double.
double parseFinanceAmount(String raw) {
  final cleaned = raw
      .replaceAll('￥', '')
      .replaceAll('¥', '')
      .replaceAll('元', '')
      .replaceAll(',', '')
      .replaceAll(RegExp(r'\s+'), '')
      .trim();
  if (cleaned.isEmpty || cleaned == '-' || cleaned == '--') return 0.0;
  return double.tryParse(cleaned) ?? 0.0;
}

/// Formats an amount in RMB with two decimal places and thousands separators.
String formatFinanceYuan(double amount) {
  final negative = amount < 0;
  final fixed = amount.abs().toStringAsFixed(2);
  final dot = fixed.indexOf('.');
  final intPart = fixed.substring(0, dot);
  final fracPart = fixed.substring(dot);
  final buf = StringBuffer();
  for (var i = 0; i < intPart.length; i++) {
    if (i > 0 && (intPart.length - i) % 3 == 0) {
      buf.write(',');
    }
    buf.write(intPart[i]);
  }
  return '${negative ? '-' : ''}¥$buf$fracPart';
}

double _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return parseFinanceAmount(value);
  return 0.0;
}

String _asString(Object? value) => value == null ? '' : '$value'.trim();

/// One row from `Modules/xmcx/xmcx.aspx` (`table#table_xm`).
class FinanceFeeItem {
  const FinanceFeeItem({
    required this.period,
    required this.name,
    required this.startDate,
    required this.endDate,
    required this.feeStatus,
    required this.feeType,
    required this.payableAmount,
    required this.paidAmount,
    required this.arrearsAmount,
    required this.payStatus,
  });

  final String period;
  final String name;
  final String startDate;
  final String endDate;
  final String feeStatus;
  final String feeType;
  final double payableAmount;
  final double paidAmount;
  final double arrearsAmount;
  final String payStatus;

  bool get isUnpaid => arrearsAmount > 0.005;

  factory FinanceFeeItem.fromJson(Map<String, dynamic> json) => FinanceFeeItem(
    period: _asString(json['period']),
    name: _asString(json['name']),
    startDate: _asString(json['startDate']),
    endDate: _asString(json['endDate']),
    feeStatus: _asString(json['feeStatus']),
    feeType: _asString(json['feeType']),
    payableAmount: _asDouble(json['payableAmount']),
    paidAmount: _asDouble(json['paidAmount']),
    arrearsAmount: _asDouble(json['arrearsAmount']),
    payStatus: _asString(json['payStatus']),
  );

  Map<String, dynamic> toJson() => {
    'period': period,
    'name': name,
    'startDate': startDate,
    'endDate': endDate,
    'feeStatus': feeStatus,
    'feeType': feeType,
    'payableAmount': payableAmount,
    'paidAmount': paidAmount,
    'arrearsAmount': arrearsAmount,
    'payStatus': payStatus,
  };
}

/// One row from `Modules/xmcx/jfxx.aspx` (`table#Table1`).
class FinanceReceiptRecord {
  const FinanceReceiptRecord({
    required this.billNo,
    required this.payDate,
    required this.creator,
    required this.electronicReceipt,
    this.receiptUrl,
    this.note = '',
  });

  final String billNo;
  final String payDate;
  final String creator;
  final String electronicReceipt;
  final String? receiptUrl;
  final String note;

  bool get hasReceiptUrl => receiptUrl != null && receiptUrl!.isNotEmpty;

  factory FinanceReceiptRecord.fromJson(Map<String, dynamic> json) {
    final url = _asString(json['receiptUrl']);
    return FinanceReceiptRecord(
      billNo: _asString(json['billNo']),
      payDate: _asString(json['payDate']),
      creator: _asString(json['creator']),
      electronicReceipt: _asString(json['electronicReceipt']),
      receiptUrl: url.isEmpty ? null : url,
      note: _asString(json['note']),
    );
  }

  Map<String, dynamic> toJson() => {
    'billNo': billNo,
    'payDate': payDate,
    'creator': creator,
    'electronicReceipt': electronicReceipt,
    'receiptUrl': receiptUrl,
    'note': note,
  };
}

/// One row from `Modules/ddcx/jyjl.aspx?type=0` (`table#table`).
class FinanceBankOrder {
  const FinanceBankOrder({
    required this.orderNo,
    required this.orderDate,
    required this.orderTime,
    required this.bankName,
    required this.orderAmount,
    required this.feeAmount,
    required this.tradeAmount,
    required this.paySuccess,
    this.payStatusText = '',
  });

  final String orderNo;
  final String orderDate;
  final String orderTime;
  final String bankName;
  final double orderAmount;
  final double feeAmount;
  final double tradeAmount;
  final bool paySuccess;
  final String payStatusText;

  double get displayAmount => tradeAmount > 0 ? tradeAmount : orderAmount;

  factory FinanceBankOrder.fromJson(Map<String, dynamic> json) =>
      FinanceBankOrder(
        orderNo: _asString(json['orderNo']),
        orderDate: _asString(json['orderDate']),
        orderTime: _asString(json['orderTime']),
        bankName: _asString(json['bankName']),
        orderAmount: _asDouble(json['orderAmount']),
        feeAmount: _asDouble(json['feeAmount']),
        tradeAmount: _asDouble(json['tradeAmount']),
        paySuccess: json['paySuccess'] == true,
        payStatusText: _asString(json['payStatusText']),
      );

  Map<String, dynamic> toJson() => {
    'orderNo': orderNo,
    'orderDate': orderDate,
    'orderTime': orderTime,
    'bankName': bankName,
    'orderAmount': orderAmount,
    'feeAmount': feeAmount,
    'tradeAmount': tradeAmount,
    'paySuccess': paySuccess,
    'payStatusText': payStatusText,
  };
}

/// Aggregated read-only snapshot from `cwcxsjf.xmu.edu.cn/wsyh/`.
class FinanceSnapshot {
  const FinanceSnapshot({
    this.currentFees = const [],
    this.receipts = const [],
    this.bankOrders = const [],
    this.partialWarnings = const [],
    required this.fetchedAt,
  });

  final List<FinanceFeeItem> currentFees;
  final List<FinanceReceiptRecord> receipts;
  final List<FinanceBankOrder> bankOrders;
  final List<String> partialWarnings;
  final DateTime fetchedAt;

  List<FinanceFeeItem> get unpaidItems =>
      currentFees.where((item) => item.isUnpaid).toList(growable: false);

  double get totalArrears => currentFees.fold(
    0.0,
    (sum, item) => sum + (item.arrearsAmount > 0 ? item.arrearsAmount : 0.0),
  );

  bool get hasArrears => totalArrears > 0.005 || unpaidItems.isNotEmpty;

  factory FinanceSnapshot.fromJson(Map<String, dynamic> json) {
    List<T> parseList<T>(
      Object? raw,
      T Function(Map<String, dynamic>) decode,
    ) {
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((item) => decode(Map<String, dynamic>.from(item)))
          .toList(growable: false);
    }

    final warningsRaw = json['partialWarnings'];
    final warnings = warningsRaw is List
        ? warningsRaw
              .map((item) => '$item'.trim())
              .where((item) => item.isNotEmpty)
              .toList(growable: false)
        : const <String>[];
    final fetchedRaw = json['fetchedAt'];
    final parsedAt = fetchedRaw is String
        ? DateTime.tryParse(fetchedRaw)
        : null;

    return FinanceSnapshot(
      currentFees: parseList(json['currentFees'], FinanceFeeItem.fromJson),
      receipts: parseList(json['receipts'], FinanceReceiptRecord.fromJson),
      bankOrders: parseList(json['bankOrders'], FinanceBankOrder.fromJson),
      partialWarnings: warnings,
      fetchedAt: parsedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  Map<String, dynamic> toJson() => {
    'currentFees': currentFees.map((item) => item.toJson()).toList(),
    'receipts': receipts.map((item) => item.toJson()).toList(),
    'bankOrders': bankOrders.map((item) => item.toJson()).toList(),
    'partialWarnings': partialWarnings,
    'fetchedAt': fetchedAt.toIso8601String(),
  };
}
