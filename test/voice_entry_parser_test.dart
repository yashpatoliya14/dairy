import 'package:flutter_test/flutter_test.dart';
import 'package:dairy/features/voice_entry/voice_entry_parser.dart';

void main() {
  final customers = <Map<String, dynamic>>[
    {'id': 'c1', 'name': 'Ramesh Patel', 'uniqueNumber': '1'},
    {'id': 'c2', 'name': 'સુરેશભાઈ પટેલ', 'uniqueNumber': '2'},
    {'id': 'c3', 'name': 'गीता देवी', 'uniqueNumber': '3'},
    {'id': 'c4', 'name': 'Rakesh Shah', 'uniqueNumber': '12'},
    {'id': 'c5', 'name': 'Anu', 'uniqueNumber': '5'},
  ];
  String? id(VoiceEntry e) => e.customer?['id'] as String?;

  test('English, Gujarati and Hindi commands find the customer and liters', () {
    for (final said in [
      'Rameshbhai nu 1 liter add karo',
      'remeshbhai nu 1 liter add karo', // misheard vowel
      'રમેશભાઈ નું ૧ લિટર એડ કરો',
      'रमेश भाई का 1 लीटर ऐड करो',
    ]) {
      final e = parseVoiceEntry(said, customers);
      expect(id(e), 'c1', reason: said);
      expect(e.liters, 1, reason: said);
      expect(e.replace, isFalse, reason: said);
    }
  });

  test('a name saved in Gujarati or Hindi matches English speech, and the other way round', () {
    expect(id(parseVoiceEntry('Suresh bhai no 2 liter', customers)), 'c2');
    expect(id(parseVoiceEntry('सुरेश का 2 लीटर', customers)), 'c2');
    expect(id(parseVoiceEntry('Geeta ben nu 1 liter', customers)), 'c3');
  });

  test('fractions and number words', () {
    expect(parseVoiceEntry('रमेश भाई का डेढ़ लीटर', customers).liters, 1.5);
    expect(parseVoiceEntry('સુરેશભાઈ નું અડધો લિટર', customers).liters, 0.5);
    expect(parseVoiceEntry('Suresh bhai no adhi liter', customers).liters, 2.5);
    expect(parseVoiceEntry('सुरेश का आधा लीटर', customers).liters, 0.5);
    expect(parseVoiceEntry('Geeta ben nu savaa be liter', customers).liters, 2.25);
    expect(parseVoiceEntry('Ramesh one and half liter', customers).liters, 1.5);
    expect(parseVoiceEntry('રમેશ નું બે લિટર', customers).liters, 2);
    expect(parseVoiceEntry('Anu ne 500 ml', customers).liters, 0.5);
  });

  test('customer number, replace, and a short name that looks like a filler word', () {
    final byNumber = parseVoiceEntry('number 12 nu 2 liter', customers);
    expect(id(byNumber), 'c4');
    expect(byNumber.liters, 2);
    final replace = parseVoiceEntry('Ramesh nu 3 liter badlo', customers);
    expect(replace.replace, isTrue);
    expect(replace.liters, 3);
    expect(id(parseVoiceEntry('Anu ne 1 liter', customers)), 'c5');
    // Gujarati "no" means "of": "no 1" is not customer number 1.
    expect(id(parseVoiceEntry('Rakesh no 1 liter', customers)), 'c4');
  });

  test('unclear names ask instead of guessing', () {
    final unknown = parseVoiceEntry('Mahesh nu 1 liter', customers);
    expect(unknown.customer, isNull);
    expect(unknown.liters, 1);

    final twins = [
      ...customers,
      {'id': 'c6', 'name': 'Ramesh Shah', 'uniqueNumber': '6'},
    ];
    final both = parseVoiceEntry('Ramesh nu 1 liter', twins);
    expect(both.customer, isNull);
    expect(both.candidates.map((c) => c['id']), containsAll(['c1', 'c6']));
    // The surname settles it.
    expect(id(parseVoiceEntry('Ramesh Shah nu 1 liter', twins)), 'c6');
  });

  test('no liters heard leaves liters null', () {
    final e = parseVoiceEntry('Rameshbhai nu add karo', customers);
    expect(id(e), 'c1');
    expect(e.liters, isNull);
  });

  test('a spoken number alone finds that customer number, like the search box', () {
    expect(id(parseVoiceEntry('12', customers)), 'c4');
    expect(parseVoiceEntry('12', customers).liters, isNull);
    final withLiters = parseVoiceEntry('12 2 liter', customers);
    expect(id(withLiters), 'c4');
    expect(withLiters.liters, 2);
    expect(parseVoiceEntry('૧૨', customers).matches.map((c) => c['id']), ['c4']);
    // With a name, the number stays liters.
    expect(parseVoiceEntry('Ramesh 2', customers).liters, 2);
  });
}
