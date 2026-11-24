import '../catalog/model.dart';
import '../collection/history.dart';

/// Plural names for the weapon filter chips.
const categoryLabels = {
  WeaponCategory.sidearm: 'Sidearms',
  WeaponCategory.smg: 'SMGs',
  WeaponCategory.shotgun: 'Shotguns',
  WeaponCategory.rifle: 'Rifles',
  WeaponCategory.sniper: 'Snipers',
  WeaponCategory.heavy: 'Heavies',
  WeaponCategory.melee: 'Melee',
};

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "12 Nov", in local time.
String dayMonth(DateTime t) {
  final l = t.toLocal();
  return '${l.day} ${_months[l.month - 1]}';
}

/// "Mon 23 Nov", in local time.
String weekdayDayMonth(DateTime t) => '${_weekdays[t.toLocal().weekday - 1]} ${dayMonth(t)}';

/// "08:06", in local time.
String clockTime(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.hour)}:${two(l.minute)}';
}

/// "3× · last 12 Nov". A Night Market still running counts as today.
String sightingsLabel(Sightings s) {
  final now = DateTime.now();
  return '${s.total}× · last ${dayMonth(s.last.isAfter(now) ? now : s.last)}';
}
