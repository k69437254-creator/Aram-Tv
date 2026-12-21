import 'dart:typed_data';

import '../../data/models/models.dart';

/// بطاقة فتح قناة فخمة داخل المحادثة: لا تُبنى إلا بعد تحقق فعلي من
/// بث القناة في لحظة الرد، وحالتها المعروضة هي نتيجة ذلك التحقق.
class AssistantChannelCardData {
  const AssistantChannelCardData({
    required this.channel,
    required this.statusLabel,
    required this.verifiedAt,
    this.subtitle,
  });

  final Channel channel;

  /// حالة بث متحقق منها الآن، مثل «البث يعمل — تم التحقق الآن».
  final String statusLabel;
  final DateTime verifiedAt;

  /// سياق النتيجة: مكان القناة في التطبيق أو المباراة التي تنقلها.
  final String? subtitle;
}

enum AssistantImageKind { channel, cinema, match, section, generic }

/// بطاقة صورة داخل المحادثة لمكان/نتيجة حقيقية في التطبيق.
///
/// إما صورة مولّدة بـ Gemini فعلاً ([generatedBytes] غير فارغة، وتسميتها
/// تقول ذلك صراحة)، أو بطاقة مصممة محلياً من بيانات المكان الحقيقية
/// بتسمية صادقة أنها تصميم داخل التطبيق لا صورة مولّدة ولا لقطة شاشة.
class AssistantImageCardData {
  const AssistantImageCardData({
    required this.kind,
    required this.title,
    required this.honestLabel,
    this.subtitle,
    this.detailLines = const <String>[],
    this.logoUrl,
    this.generatedBytes,
  });

  final AssistantImageKind kind;
  final String title;
  final String? subtitle;
  final List<String> detailLines;

  /// شعار حقيقي إن وجد في بيانات التطبيق (قناة/عمل)، لا رابط مخترع.
  final String? logoUrl;

  /// بايتات صورة Gemini إن نجح التوليد فعلاً بالمفاتيح المحقونة.
  final Uint8List? generatedBytes;

  /// تسمية صادقة لمصدر الصورة تظهر على البطاقة نفسها.
  final String honestLabel;

  bool get isGenerated => generatedBytes != null && generatedBytes!.isNotEmpty;
}
