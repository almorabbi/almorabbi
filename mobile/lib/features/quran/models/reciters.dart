/// Quran reciters available for the listen feature.
///
/// `id` is the everyayah.com data folder; the per-ayah URL is
/// `https://everyayah.com/data/<id>/<surah:03d><ayah:03d>.mp3`.
/// All folders verified to serve ayah 1..last (Husary/Minshawy/Maher/Ghamadi
/// 2026-06-15; Husary_Muallim & Minshawy_Teacher Al-Fatiha 1:1-7 + An-Nas
/// 114:1-6 HEAD HTTP 200 verified 2026-11-29).
class Reciter {
  final String id;
  final String name; // Arabic display name
  final bool isTeacher; // «المعلّم» recitation with pause for child repetition

  const Reciter(this.id, this.name, {this.isTeacher = false});
}

/// Selectable reciters (Husary Murattal stays the default — first in the list).
const List<Reciter> kReciters = [
  Reciter('Husary_128kbps', 'محمود الحصري'),
  Reciter('Minshawy_Murattal_128kbps', 'محمد صديق المنشاوي'),
  Reciter('Maher_AlMuaiqly_64kbps', 'ماهر المعيقلي'),
  Reciter('Ghamadi_40kbps', 'سعد الغامدي'),
  Reciter(
    'Husary_Muallim_128kbps',
    'محمود الحصري (المعلّم)',
    isTeacher: true,
  ),
  Reciter(
    'Minshawy_Teacher_128kbps',
    'محمد صديق المنشاوي (المعلّم)',
    isTeacher: true,
  ),
];

const Reciter kDefaultReciter = Reciter('Husary_128kbps', 'محمود الحصري');

/// Default teacher reciter («المعلّم») used when opening the mushaf from
/// «روضة البيت» day cards, or `null` if no teacher reciter is configured.
Reciter? get kDefaultMuallimReciter {
  for (final r in kReciters) {
    if (r.isTeacher) return r;
  }
  return null;
}
