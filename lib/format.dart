/// Türkçe tarih/saat biçimleri (intl paketine gerek kalmadan).
class Fmt {
  static const _days = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
  static const _months = [
    'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran',
    'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'
  ];

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String hm(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  static int daysAgo(DateTime d) => _day(DateTime.now()).difference(_day(d)).inDays;

  static bool sameDay(DateTime a, DateTime b) => _day(a) == _day(b);

  /// Sohbet listesindeki saat: bugün 14:05, dün, hafta içi gün adı, daha eski tarih.
  static String listTime(DateTime d) {
    final n = daysAgo(d);
    if (n <= 0) return hm(d);
    if (n == 1) return 'Dün';
    if (n < 7) return _days[d.weekday - 1];
    return '${_two(d.day)}.${_two(d.month)}.${d.year}';
  }

  /// Sohbet içindeki gün ayracı.
  static String dayLabel(DateTime d) {
    final n = daysAgo(d);
    if (n <= 0) return 'Bugün';
    if (n == 1) return 'Dün';
    if (n < 7) return _days[d.weekday - 1];
    final y = d.year == DateTime.now().year ? '' : ' ${d.year}';
    return '${d.day} ${_months[d.month - 1]}$y';
  }

  /// Arama geçmişi satırı: "Bugün 14:05", "Dün 09:12", "3 Aralık 18:40".
  static String callTime(DateTime d) {
    final n = daysAgo(d);
    if (n <= 0) return 'Bugün ${hm(d)}';
    if (n == 1) return 'Dün ${hm(d)}';
    return '${d.day} ${_months[d.month - 1]} ${hm(d)}';
  }

  static String secs(int s) => '${s ~/ 60}:${_two(s % 60)}';

  /// "son görülme" metni: bugün 14:05, dün 09:12, 03.12.2026 18:40
  static String lastSeen(DateTime d) {
    final n = daysAgo(d);
    if (n <= 0) return 'bugün ${hm(d)}';
    if (n == 1) return 'dün ${hm(d)}';
    return '${_two(d.day)}.${_two(d.month)}.${d.year} ${hm(d)}';
  }
}
