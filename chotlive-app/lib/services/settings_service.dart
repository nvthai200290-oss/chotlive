import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'printer_types.dart';
import '../models/receipt_template.dart';
import '../theme/app_theme.dart';

class SettingsService extends ChangeNotifier {
  late SharedPreferences _prefs;
  String relayUrl =
      'ws://'
      '192.168.1.100:8080';
  String tiktokUniqueId = '';
  bool directTikTok = true; // app tự kết nối TikTok, không cần Relay máy tính
  int paperWidthMm = 58; // 58 mm hoac 80 mm
  bool autoCutPaper = false; // Bat neu may in K80 co dao cat giay tu dong
  String savedPrinterMac = '';
  String savedPrinterName = '';
  String shopName = 'THẢO NGUYÊN STORE';
  String shopPhone = '0353.781.518';
  String shopFooter = 'Cảm ơn quý khách đã chốt đơn!';
  double fontScale = 1.0;
  PrinterDriver printerDriver = PrinterDriver.wifiK200W;
  double labelWidthMm = 75, labelHeightMm = 100;
  String wifiPrinterHost = '';
  int wifiPrinterPort = 9100;

  /// Phiên LIVE đang mở. Rỗng = chưa có; phiên mới tự mở ở phiếu in đầu tiên
  /// và chỉ đóng khi người bán bấm KẾT THÚC LIVE.
  String liveSessionId = '';

  /// Bố cục phiếu in (vị trí, cỡ chữ, nội dung từng dòng).
  ReceiptTemplate receiptTemplate = ReceiptTemplate.standard;

  /// Cỡ chữ giao diện: Tiêu chuẩn / Lớn / Rất lớn.
  TextSizeLevel textSize = TextSizeLevel.standard;
  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    textSize = TextSizeLevel.values.firstWhere(
      (e) => e.name == _prefs.getString('textSize'),
      orElse: () => TextSizeLevel.standard,
    );
    receiptTemplate = ReceiptTemplate.decode(
      _prefs.getString('receiptTemplate'),
    );
    liveSessionId = _prefs.getString('liveSessionId') ?? '';
    relayUrl =
        _prefs.getString('relayUrl') ??
        ('ws://'
            '192.168.1.100:8080');
    tiktokUniqueId = _prefs.getString('tiktokUniqueId') ?? '';
    directTikTok = _prefs.getBool('directTikTok') ?? true;
    paperWidthMm = _prefs.getInt('paperWidthMm') ?? 58;
    autoCutPaper = _prefs.getBool('autoCutPaper') ?? false;
    savedPrinterMac = _prefs.getString('savedPrinterMac') ?? '';
    savedPrinterName = _prefs.getString('savedPrinterName') ?? '';
    shopName = _prefs.getString('shopName') ?? 'THẢO NGUYÊN STORE';
    shopPhone = _prefs.getString('shopPhone') ?? '0353.781.518';
    shopFooter =
        _prefs.getString('shopFooter') ?? 'Cảm ơn quý khách đã chốt đơn!';
    fontScale = _prefs.getDouble('fontScale') ?? 1.0;
    final storedDriver = _prefs.getString('printerDriver');
    // Preserve previously configured receipt printers; new installs select K200W WiFi.
    printerDriver = PrinterDriver.values.firstWhere(
      (e) => e.name == storedDriver,
      orElse: () =>
          savedPrinterMac.isNotEmpty &&
              !RegExp(
                r'a318|flashlabel',
                caseSensitive: false,
              ).hasMatch(savedPrinterName)
          ? PrinterDriver.escPos
          : PrinterDriver.wifiK200W,
    );
    labelWidthMm = (_prefs.getDouble('labelWidthMm') ?? 75)
        .clamp(40, 80)
        .toDouble();
    labelHeightMm = (_prefs.getDouble('labelHeightMm') ?? 100)
        .clamp(20, 1000)
        .toDouble();
    fontScale = fontScale.clamp(0.6, 1.6).toDouble();
    wifiPrinterHost = _prefs.getString('wifiPrinterHost') ?? '';
    wifiPrinterPort = _prefs.getInt('wifiPrinterPort') ?? 9100;
    notifyListeners();
  }

  Future<void> saveQuickSettings({
    required String newRelayUrl,
    required String newUniqueId,
    required int newPaperWidthMm,
    required bool newAutoCutPaper,
  }) async {
    relayUrl = newRelayUrl.trim();
    tiktokUniqueId = newUniqueId.trim().replaceFirst(RegExp(r'^@+'), '');
    paperWidthMm = newPaperWidthMm;
    autoCutPaper = newAutoCutPaper;
    await _prefs.setString('relayUrl', relayUrl);
    await _prefs.setString('tiktokUniqueId', tiktokUniqueId);
    await _prefs.setInt('paperWidthMm', paperWidthMm);
    await _prefs.setBool('autoCutPaper', autoCutPaper);
    notifyListeners();
  }

  Future<void> saveDirectTikTok(bool value) async {
    directTikTok = value;
    await _prefs.setBool('directTikTok', value);
    notifyListeners();
  }

  /// Mã phiên LIVE hiện tại, tự mở phiên mới nếu chưa có.
  String ensureLiveSession() {
    if (liveSessionId.isEmpty) {
      liveSessionId = 'live_${DateTime.now().millisecondsSinceEpoch}';
      _prefs.setString('liveSessionId', liveSessionId);
      notifyListeners();
    }
    return liveSessionId;
  }

  /// Bấm KẾT THÚC LIVE: đóng phiên, phiếu in sau đó thuộc phiên mới.
  Future<void> endLiveSession() async {
    liveSessionId = '';
    await _prefs.remove('liveSessionId');
    notifyListeners();
  }

  Future<void> saveLiveAccountOnly(String newUniqueId) async {
    tiktokUniqueId = newUniqueId.trim().replaceFirst(RegExp(r'^@+'), '');
    await _prefs.setString('tiktokUniqueId', tiktokUniqueId);
    notifyListeners();
  }

  Future<void> saveTextSize(TextSizeLevel level) async {
    textSize = level;
    await _prefs.setString('textSize', level.name);
    notifyListeners();
  }

  Future<void> saveReceiptTemplate(ReceiptTemplate t) async {
    receiptTemplate = t;
    await _prefs.setString('receiptTemplate', t.encode());
    notifyListeners();
  }

  Future<void> saveTemplateSettings({
    required String newShopName,
    required String newShopPhone,
    required String newShopFooter,
    required double newFontScale,
  }) async {
    shopName = newShopName.trim();
    shopPhone = newShopPhone.trim();
    shopFooter = newShopFooter.trim();
    fontScale = newFontScale;
    await _prefs.setString('shopName', shopName);
    await _prefs.setString('shopPhone', shopPhone);
    await _prefs.setString('shopFooter', shopFooter);
    await _prefs.setDouble('fontScale', fontScale);
    notifyListeners();
  }

  Future<void> savePrinter(String mac, String name) async {
    savedPrinterMac = mac;
    savedPrinterName = name;
    await _prefs.setString('savedPrinterMac', mac);
    await _prefs.setString('savedPrinterName', name);
    notifyListeners();
  }

  /// K200W: lưu IP máy in WiFi; đặt sẵn khổ 80 mm và bật dao cắt.
  Future<void> saveWifiPrinter(String host, int port) async {
    final cleanHost = host.trim();
    if (cleanHost.isEmpty || port < 1 || port > 65535) {
      throw ArgumentError('Nhập địa chỉ IP máy in và cổng 1–65535.');
    }
    wifiPrinterHost = cleanHost;
    wifiPrinterPort = port;
    paperWidthMm = 80;
    autoCutPaper = true;
    await _prefs.setString('wifiPrinterHost', cleanHost);
    await _prefs.setInt('wifiPrinterPort', port);
    await _prefs.setInt('paperWidthMm', 80);
    await _prefs.setBool('autoCutPaper', true);
    notifyListeners();
  }

  Future<void> savePrinterDriver(PrinterDriver driver) async {
    printerDriver = driver;
    await _prefs.setString('printerDriver', driver.name);
    notifyListeners();
  }

  Future<void> saveLabel(double width, double height) async {
    if (!width.isFinite ||
        !height.isFinite ||
        width < 40 ||
        width > 80 ||
        height < 20 ||
        height > 1000) {
      throw ArgumentError('Chiều rộng 40–80 mm; chiều cao 20–1000 mm.');
    }
    labelWidthMm = width;
    labelHeightMm = height;
    await _prefs.setDouble('labelWidthMm', width);
    await _prefs.setDouble('labelHeightMm', height);
    notifyListeners();
  }
}
