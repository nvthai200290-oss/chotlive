import '../models/receipt_template.dart';

enum PrinterDriver { escPos, flashLabelA318BT, flashLabelShare, wifiK200W }

enum DispatchState { transmitted, shared, blocked, failed }

class PrintDispatch {
  final DispatchState state;
  final String message;
  const PrintDispatch(this.state, this.message);
  // Transport delivery is not a physical print acknowledgement.
  bool get transmitted => state == DispatchState.transmitted;
}

class PrinterDevice {
  final String name, macAdress;
  final bool classic, ble, bonded;
  const PrinterDevice({
    required this.name,
    required this.macAdress,
    this.classic = false,
    this.ble = false,
    this.bonded = false,
  });
  factory PrinterDevice.fromMap(Map<Object?, Object?> m) => PrinterDevice(
    name: m['name'] as String? ?? 'Thiết bị không tên',
    macAdress: m['address'] as String,
    classic: m['classic'] == true,
    ble: m['ble'] == true,
    bonded: m['bonded'] == true,
  );
  bool get looksLikeFlashLabel =>
      RegExp(r'a318|flashlabel', caseSensitive: false).hasMatch(name);
}

class ReceiptData {
  final String shopName, shopPhone, nickname, uniqueId, comment, footer, time;
  final double fontScale;
  final int amount; // đồng; 0 = không in dòng thành tiền
  final ReceiptTemplate template; // bố cục phiếu do người bán chỉnh
  const ReceiptData({
    required this.shopName,
    required this.shopPhone,
    required this.nickname,
    required this.uniqueId,
    required this.comment,
    required this.footer,
    required this.time,
    required this.fontScale,
    this.amount = 0,
    this.template = ReceiptTemplate.standard,
    this.calibration = false,
  });
  final bool calibration; // in phiếu thước đo để căn lề
}
