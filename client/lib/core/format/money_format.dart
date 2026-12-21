/// 人民币整数分格式化与解析工具（全程整数运算，禁止二进制浮点存钱）。
String formatYuanFromCents(int? cents, {String emptyLabel = '待定'}) {
  if (cents == null) return emptyLabel;
  final negative = cents < 0;
  final abs = negative ? -cents : cents;
  final yuan = abs ~/ 100;
  final fen = abs % 100;
  final yuanStr = _withThousands(yuan.toString());
  final fenStr = fen.toString().padLeft(2, '0');
  return '${negative ? '-' : ''}¥$yuanStr.$fenStr';
}

/// 解析用户输入的人民币元字符串为非负整数分（空串返回 null，非法返回 -1）。
int? parseYuanInputToCents(String raw) {
  final cleaned = raw
      .trim()
      .replaceAll(',', '')
      .replaceAll('¥', '')
      .replaceAll('￥', '')
      .trim();
  if (cleaned.isEmpty) return null;
  if (cleaned.startsWith('-')) return -1;

  final parts = cleaned.split('.');
  if (parts.length > 2) return -1;
  final yuanPart = parts[0].isEmpty ? '0' : parts[0];
  final yuan = int.tryParse(yuanPart);
  if (yuan == null || yuan < 0) return -1;

  var cent = 0;
  if (parts.length == 2) {
    final frac = parts[1];
    if (frac.length == 1) {
      final d = int.tryParse(frac);
      if (d == null || d < 0) return -1;
      cent = d * 10;
    } else if (frac.length == 2) {
      final d = int.tryParse(frac);
      if (d == null || d < 0) return -1;
      cent = d;
    } else if (frac.length > 2) {
      return -1;
    }
  }
  return yuan * 100 + cent;
}

String _withThousands(String digits) {
  final buf = StringBuffer();
  for (int i = 0; i < digits.length; i++) {
    final remaining = digits.length - i;
    buf.write(digits[i]);
    if (remaining > 1 && remaining % 3 == 1) {
      buf.write(',');
    }
  }
  return buf.toString();
}
