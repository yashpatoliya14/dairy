// Turns a spoken milk entry ("રમેશભાઈ નું 1 લિટર એડ કરો", "रमेश का डेढ़ लीटर", "Ramesh nu 1 liter add karo")
// into a customer, liters and add / replace. Works across English, Gujarati and Hindi script.
import 'package:dairy/features/customers/customer_search.dart' show matchesCustomerSearch, normalizeDigits;

/// What a voice command asked for.
class VoiceEntry {
  const VoiceEntry({
    required this.transcript,
    this.customer,
    this.candidates = const [],
    this.liters,
    this.replace = false,
    this.spokenName = '',
  });

  final String transcript;

  /// The one customer the command clearly names, or null.
  final Map<String, dynamic>? customer;

  /// Close matches to pick from when [customer] is null (best first; empty if none).
  final List<Map<String, dynamic>> candidates;

  /// Liters said, or null if none was heard.
  final double? liters;

  /// True for "replace / badlo": set the day's liters instead of adding.
  final bool replace;

  /// The name part of the command, as heard.
  final String spokenName;

  /// Every customer to choose from, best first: the clear match alone, else the close matches.
  List<Map<String, dynamic>> get matches => customer != null ? [customer!] : candidates;
}

// ── Gujarati / Hindi to a rough Latin spelling ──────────────────────────────────────────────
// The Gujarati block mirrors Devanagari's layout 0x180 higher, so one table covers both.

const _consonants = {
  'क': 'k', 'ख': 'kh', 'ग': 'g', 'घ': 'gh', 'ङ': 'n', 'च': 'ch', 'छ': 'chh', 'ज': 'j', 'झ': 'jh',
  'ञ': 'n', 'ट': 't', 'ठ': 'th', 'ड': 'd', 'ढ': 'dh', 'ण': 'n', 'त': 't', 'थ': 'th', 'द': 'd',
  'ध': 'dh', 'न': 'n', 'प': 'p', 'फ': 'ph', 'ब': 'b', 'भ': 'bh', 'म': 'm', 'य': 'y', 'र': 'r',
  'ल': 'l', 'ळ': 'l', 'व': 'v', 'श': 'sh', 'ष': 'sh', 'स': 's', 'ह': 'h', 'क़': 'k', 'ख़': 'kh',
  'ग़': 'g', 'ज़': 'z', 'ड़': 'd', 'ढ़': 'dh', 'फ़': 'f', 'य़': 'y',
};
const _vowels = {
  'अ': 'a', 'आ': 'aa', 'इ': 'i', 'ई': 'ii', 'उ': 'u', 'ऊ': 'uu', 'ऋ': 'ru', 'ए': 'e', 'ऐ': 'ai',
  'ओ': 'o', 'औ': 'au', 'ऍ': 'e', 'ऑ': 'o',
};
const _signs = {
  'ा': 'aa', 'ि': 'i', 'ी': 'ii', 'ु': 'u', 'ू': 'uu', 'ृ': 'ru', 'े': 'e', 'ै': 'ai', 'ो': 'o',
  'ौ': 'au', 'ॅ': 'e', 'ॉ': 'o',
};

String _toDevanagari(String s) => String.fromCharCodes(s.runes.map(
    (c) => c >= 0x0A80 && c <= 0x0AFF ? c - 0x180 : c));

/// Rough Latin spelling of Gujarati / Hindi text; Latin text passes through lowercased.
String romanize(String input) {
  final s = _toDevanagari(input.toLowerCase());
  final out = StringBuffer();
  final chars = s.characters();
  for (var i = 0; i < chars.length; i++) {
    final ch = chars[i];
    final next = i + 1 < chars.length ? chars[i + 1] : '';
    if (_consonants.containsKey(ch)) {
      out.write(_consonants[ch]);
      if (_signs.containsKey(next)) {
        out.write(_signs[next]);
        i++;
      } else if (next == '्') {
        i++; // virama: no vowel
      } else if (next != '़') {
        out.write('a');
      }
    } else if (_vowels.containsKey(ch)) {
      out.write(_vowels[ch]);
    } else if (ch == 'ं' || ch == 'ँ') {
      out.write('n');
    } else if (ch == 'ः') {
      out.write('h');
    } else if (ch == '़' || ch == '‌' || ch == '‍') {
      // nukta and joiners carry no sound of their own
    } else {
      out.write(ch);
    }
  }
  return out.toString();
}

extension on String {
  List<String> characters() => runes.map(String.fromCharCode).toList();
}

/// Sound-alike key: spelling differences ("Remesh", "Ramesh", "રમેશ") collapse to one key.
String soundKey(String word) {
  var k = romanize(word).replaceAll(RegExp(r'[^a-z]'), '');
  for (final (from, to) in const [
    ('aa', 'a'), ('ee', 'i'), ('ii', 'i'), ('oo', 'u'), ('uu', 'u'), ('w', 'v'), ('z', 'j'),
    ('ph', 'f'), ('y', 'i'),
  ]) {
    k = k.replaceAll(from, to);
  }
  k = k.replaceAll(RegExp(r'(?<=[bcdgjkpst])h'), ''); // aspiration: bh->b, sh->s, chh->c
  k = k.replaceAll(RegExp(r'(.)\1+'), r'$1');
  // Spoken vowels drift ("remesh" for "ramesh"): only the first one keeps its value.
  final head = k.isEmpty ? '' : k[0];
  final rest = k.length > 1 ? k.substring(1).replaceAll(RegExp('[aeiou]'), 'a') : '';
  return (head + rest).replaceAll(RegExp(r'a+$'), '');
}

/// Latin spelling with only letters: how command words and units are compared.
String plainKey(String word) => romanize(word).replaceAll(RegExp(r'[^a-z]'), '');

/// Sound key of a name word without "bhai" / "ben" / "ji" ("Rameshbhai" -> key of "ramesh").
String nameKey(String word) {
  var p = plainKey(word);
  for (final h in _honorifics) {
    if (p == h) return '';
    if (p.length >= h.length + 3 && p.endsWith(h)) {
      p = p.substring(0, p.length - h.length);
      break;
    }
  }
  return soundKey(p);
}

// ── Words the command is made of ────────────────────────────────────────────────────────────

const _honorifics = [
  'bhaaii', 'bhaai', 'bhai', 'bhabhi', 'bhaabhii', 'bahen', 'behen', 'bena', 'ben', 'jii', 'ji',
  'kaakaa', 'kaka', 'baapaa', 'bapa', 'maasii', 'masi', 'sheth', 'seth',
];

/// Words that are not part of a name: possessives, verbs, units, milk, "today", "and".
final _filler = {
  'nu', 'nun', 'no', 'ni', 'na', 'ne', 'ka', 'ki', 'ke', 'ko', 'add', 'aid', 'ed', 'karo', 'kar',
  'kro', 'kardo', 'karvu', 'karna', 'do', 'dijiye', 'dena', 'lakho', 'likho', 'umero', 'umer',
  'nakho', 'jodo', 'jod', 'dudh', 'doodh', 'milk', 'aaje', 'aaj', 'today', 'ane', 'and', 'aur',
  'mate', 'ma', 'me', 'mein', 'please', 'plz', 'entry', 'enter', 'number', 'nambar',
  'customer', 'grahak', 'replace', 'badlo', 'badli', 'set', 'liter', 'litre', 'ltr', 'l', 'ml',
  'mili', 'litar', 'lit', 'bhai', 'ben', 'sir', 'madam',
  'नुं', 'नु', 'નું', 'નો', 'ની', 'ना', 'का', 'की', 'के', 'को', 'करो', 'કરો', 'एड', 'ऐड', 'એડ',
  'उमेरो', 'ઉમેરો', 'જોડો', 'जोड़ो', 'लिखो', 'લખો', 'दूध', 'દૂધ', 'आज', 'આજે', 'और', 'અને',
  'लीटर', 'लिटर', 'લિટર', 'લીટર', 'नंबर', 'નંબર', 'ग्राहक', 'ગ્રાહક', 'बदलो', 'બદલો',
}.map(plainKey).toSet();

final _replaceWords = {'replace', 'badlo', 'badli', 'set', 'बदलो', 'બદલો', 'બદલી'}.map(plainKey).toSet();
// Not "no": in Gujarati it means "of" ("Rameshbhai no 1 liter").
final _numberWords = {'number', 'nambar', 'nambr', 'नंबर', 'નંબર'}.map(plainKey).toSet();

bool _isLiterUnit(String key) => RegExp(r'^(li+t|ltr$|l$)').hasMatch(key);
bool _isMlUnit(String key) => key == 'ml' || key.startsWith('mili');

/// Native-script fraction and number words, read before romanizing (Hindi आधी and Gujarati
/// અઢી romanize alike but mean 0.5 and 2.5).
const _nativeNumbers = {
  'आधा': 0.5, 'आधी': 0.5, 'अडधा': 0.5, 'અડધો': 0.5, 'અડધું': 0.5, 'અડધી': 0.5,
  'डेढ़': 1.5, 'डेढ': 1.5, 'દોઢ': 1.5, 'ढाई': 2.5, 'अढ़ाई': 2.5, 'અઢી': 2.5, 'पाव': 0.25, 'પા': 0.25,
  'पावशेर': 0.25, 'એક': 1, 'एक': 1, 'બે': 2, 'दो': 2, 'ત્રણ': 3, 'तीन': 3, 'ચાર': 4, 'चार': 4,
  'પાંચ': 5, 'पांच': 5, 'पाँच': 5, 'છ': 6, 'छह': 6, 'छः': 6, 'સાત': 7, 'सात': 7, 'આઠ': 8, 'आठ': 8,
  'નવ': 9, 'नौ': 9, 'દસ': 10, 'दस': 10,
};

/// Latin number words as speech recognizers write them.
const _latinNumbers = {
  'half': 0.5, 'adha': 0.5, 'aadha': 0.5, 'adhu': 0.5, 'adadhu': 0.5, 'adadho': 0.5,
  'dedh': 1.5, 'dodh': 1.5, 'dhai': 2.5, 'adhai': 2.5, 'adhi': 2.5, 'paav': 0.25, 'pav': 0.25,
  'quarter': 0.25, 'one': 1, 'ek': 1, 'two': 2, 'be': 2, 'bey': 2, 'three': 3, 'tran': 3,
  'teen': 3, 'tin': 3, 'four': 4, 'char': 4, 'chaar': 4, 'five': 5, 'panch': 5, 'paanch': 5,
  'six': 6, 'chha': 6, 'chhah': 6, 'seven': 7, 'saat': 7, 'sat': 7, 'eight': 8, 'aath': 8,
  'nine': 9, 'nav': 9, 'nau': 9, 'ten': 10, 'das': 10, 'dus': 10,
};
const _plusQuarter = {'savaa', 'sava', 'सवा', 'સવા'};
const _minusQuarter = {'pona', 'paune', 'पौने', 'પોણા', 'પોણો'};
const _andWords = {'and', 'ane', 'aur', 'और', 'અને'};

/// A number token: digits, a native word or a Latin word.
double? _numberOf(String raw) {
  final digits = normalizeDigits(raw).replaceAll(',', '.');
  final n = double.tryParse(digits);
  if (n != null) return n;
  return (_nativeNumbers[raw] ?? _latinNumbers[raw.toLowerCase()])?.toDouble();
}

/// Reads a spoken milk entry against the dairy's [customers].
VoiceEntry parseVoiceEntry(String transcript, List<Map<String, dynamic>> customers) {
  final tokens = normalizeDigits(transcript)
      .replaceAllMapped(RegExp(r'(\d)\s*(ml|l|ltr)\b', caseSensitive: false),
          (m) => '${m[1]} ${m[2]}')
      .split(RegExp(r'[\s,।!?]+|(?<!\d)\.(?!\d)'))
      .where((t) => t.isNotEmpty)
      .toList();
  final keys = tokens.map(plainKey).toList();
  final used = List<bool>.filled(tokens.length, false);

  // Customer number: "number 12", "નંબર ૧૨".
  String? spokenNumber;
  for (var i = 0; i + 1 < tokens.length; i++) {
    if (_numberWords.contains(keys[i]) && RegExp(r'^\d+$').hasMatch(tokens[i + 1])) {
      spokenNumber = tokens[i + 1];
      used[i] = used[i + 1] = true;
      break;
    }
  }

  // Liters: the number right before a unit ("1 liter", "savaa be liter", "one and half liter"),
  // otherwise the first free digit or fraction word.
  double? liters;
  double? readAmount(int end) {
    // Reads the amount ending at token [end] (inclusive), marking its tokens used.
    var value = _numberOf(tokens[end]);
    if (value == null) return null;
    used[end] = true;
    var i = end - 1;
    if (value == 0.5 && i >= 1 && _andWords.contains(tokens[i].toLowerCase())) {
      final whole = _numberOf(tokens[i - 1]);
      if (whole != null) {
        value += whole;
        used[i] = used[i - 1] = true;
        i -= 2;
      }
    }
    if (i >= 0 && _plusQuarter.contains(tokens[i].toLowerCase())) {
      value += 0.25;
      used[i] = true;
    } else if (i >= 0 && _minusQuarter.contains(tokens[i].toLowerCase())) {
      value -= 0.25;
      used[i] = true;
    }
    return value;
  }

  for (var i = 1; i < tokens.length && liters == null; i++) {
    if (used[i - 1]) continue;
    if (_isLiterUnit(keys[i]) || _isMlUnit(keys[i])) {
      final amount = readAmount(i - 1);
      if (amount != null) {
        liters = _isMlUnit(keys[i]) ? amount / 1000 : amount;
        used[i] = true;
      }
    }
  }
  // A lone number with no name ("10", "10 2 liter") is a customer number, like the search box.
  final hasName = [
    for (var i = 0; i < tokens.length; i++)
      if (!used[i] && !_filler.contains(keys[i]) && _numberOf(tokens[i]) == null && nameKey(tokens[i]).length >= 2) i
  ].isNotEmpty;
  if (spokenNumber == null && !hasName) {
    for (var i = 0; i < tokens.length; i++) {
      if (!used[i] && RegExp(r'^\d+$').hasMatch(tokens[i])) {
        spokenNumber = tokens[i];
        used[i] = true;
        break;
      }
    }
  }
  for (var i = 0; i < tokens.length && liters == null; i++) {
    if (used[i]) continue;
    final isFraction = _nativeNumbers.containsKey(tokens[i]) && _nativeNumbers[tokens[i]]! % 1 != 0 ||
        const {'half', 'dedh', 'dodh', 'dhai', 'adhai', 'paav'}.contains(tokens[i].toLowerCase());
    if (double.tryParse(tokens[i]) != null || isFraction) liters = readAmount(i);
  }
  if (liters != null && (liters <= 0 || liters > 100)) liters = null;

  final replace = keys.any(_replaceWords.contains);

  // Name: whatever is left once numbers, units and filler words are gone.
  final nameTokens = <String>[];
  for (var i = 0; i < tokens.length; i++) {
    if (used[i] || _filler.contains(keys[i]) || _numberOf(tokens[i]) != null) continue;
    if (nameKey(tokens[i]).length >= 2) nameTokens.add(tokens[i]);
  }
  final spokenName = nameTokens.join(' ');

  if (spokenNumber != null) {
    // Same rule as the Customers search box: that customer number, then names holding the number.
    final n = spokenNumber;
    bool numbered(Map c) => matchesCustomerSearch({'uniqueNumber': c['uniqueNumber'] ?? c['customerNumber']}, n);
    final found = [
      ...customers.where(numbered),
      ...customers.where((c) => !numbered(c) && matchesCustomerSearch(c, n)),
    ];
    if (found.isNotEmpty) {
      return VoiceEntry(
          transcript: transcript,
          customer: found.length == 1 ? found.first : null,
          candidates: found.length == 1 ? const [] : found.take(10).toList(),
          liters: liters,
          replace: replace,
          spokenName: spokenName);
    }
  }

  final spokenKeys = nameTokens.map(nameKey).where((k) => k.length >= 2).toList();
  if (spokenKeys.isEmpty) {
    return VoiceEntry(transcript: transcript, liters: liters, replace: replace, spokenName: spokenName);
  }

  final scored = <(Map<String, dynamic>, double)>[];
  for (final c in customers) {
    final nameKeys = '${c['name'] ?? ''}'
        .split(RegExp(r'\s+'))
        .map(nameKey)
        .where((k) => k.isNotEmpty)
        .toList();
    if (nameKeys.isEmpty) continue;
    // Each spoken word against its best name word; all spoken words must fit.
    var total = 0.0;
    for (final s in spokenKeys) {
      total += nameKeys.map((n) => _similarity(s, n)).reduce((a, b) => a > b ? a : b);
    }
    final score = total / spokenKeys.length;
    if (score >= 0.6) scored.add((c, score));
  }
  scored.sort((a, b) => b.$2.compareTo(a.$2));

  final clear = scored.isNotEmpty &&
      scored.first.$2 >= 0.8 &&
      (scored.length == 1 || scored.first.$2 - scored[1].$2 >= 0.1 - 1e-9);
  return VoiceEntry(
    transcript: transcript,
    customer: clear ? scored.first.$1 : null,
    candidates: clear ? const [] : scored.take(10).map((e) => e.$1).toList(),
    liters: liters,
    replace: replace,
    spokenName: spokenName,
  );
}

/// 1.0 for the same key, falling with edit distance.
double _similarity(String a, String b) {
  if (a == b) return 1;
  if (a.isEmpty || b.isEmpty) return 0;
  final prev = List<int>.generate(b.length + 1, (j) => j);
  for (var i = 1; i <= a.length; i++) {
    var diag = prev[0];
    prev[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final up = prev[j];
      prev[j] = [prev[j] + 1, prev[j - 1] + 1, diag + (a[i - 1] == b[j - 1] ? 0 : 1)]
          .reduce((x, y) => x < y ? x : y);
      diag = up;
    }
  }
  final longest = a.length > b.length ? a.length : b.length;
  return 1 - prev[b.length] / longest;
}
