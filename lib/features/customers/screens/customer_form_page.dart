import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:async';

import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/ui/ui.dart';

import 'package:dairy/core/utils/validators.dart';
import 'package:dairy/core/utils/phone.dart';
import 'package:dairy/core/utils/format.dart';

/// Add customer, or edit one when [customer] is given — one shared form.
class CreateCustomerPage extends StatefulWidget {
  const CreateCustomerPage({
    super.key,
    required this.api,
    required this.defaultLiters,
    required this.defaultPrice,
    this.customer,
  });
  final ApiService api;
  final double defaultLiters;
  final double defaultPrice;
  final Map<String, dynamic>? customer;
  @override
  State<CreateCustomerPage> createState() => _CreateCustomerPageState();
}

class _CreateCustomerPageState extends State<CreateCustomerPage> {
  final formKey = GlobalKey<FormState>();
  late final TextEditingController name;
  late final TextEditingController liters;
  late final TextEditingController price;
  late final TextEditingController phone;
  String selectedCountryCode = '+91';
  String channel = 'whatsapp';
  bool busy = false;
  final nameFocus = FocusNode();
  // (name, number) pairs from the phone book; null until loaded or if access is denied.
  List<(String, String)>? _contacts;
  bool _contactsRequested = false;

  bool get isEdit => widget.customer != null;

  /// Asks for contacts access the first time the name field is focused,
  /// so typing a name can suggest matching phone-book entries.
  Future<void> _loadContacts() async {
    if (_contactsRequested || isEdit || kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    _contactsRequested = true;
    try {
      final status = await FlutterContacts.permissions.request(
        PermissionType.read,
      );
      if (status != PermissionStatus.granted &&
          status != PermissionStatus.limited) {
        return;
      }
      final all = await FlutterContacts.getAll(
        properties: {ContactProperty.phone},
      );
      final seen = <String>{};
      final list = <(String, String)>[
        for (final c in all)
          for (final p in c.phones)
            if ((c.displayName ?? '').trim().isNotEmpty &&
                seen.add(
                  '${c.displayName}|${p.number.replaceAll(RegExp(r'\D'), '')}',
                ))
              (c.displayName!.trim(), p.number),
      ];
      if (mounted) setState(() => _contacts = list);
    } catch (_) {
      // Contacts are only a typing shortcut; the form works without them.
    }
  }

  Iterable<(String, String)> _matchContacts(String text) {
    final q = text.trim().toLowerCase();
    if (q.length < 2 || _contacts == null) return const [];
    final qDigits = q.replaceAll(RegExp(r'\D'), '');
    return _contacts!
        .where(
          (c) =>
              c.$1.toLowerCase().contains(q) ||
              (qDigits.length >= 3 &&
                  c.$2.replaceAll(RegExp(r'\D'), '').contains(qDigits)),
        )
        .take(20);
  }

  void _fillFromContact((String, String) contact) {
    final parsed = contactPhoneToForm(contact.$2);
    setState(() {
      selectedCountryCode = parsed.$1;
      phone.text = parsed.$2;
    });
  }

  @override
  void initState() {
    super.initState();
    final c = widget.customer;
    name = TextEditingController(text: c == null ? '' : '${c['name'] ?? ''}');
    liters = TextEditingController(text: formatNumber(widget.defaultLiters));
    price = TextEditingController(text: formatNumber(widget.defaultPrice));
    nameFocus.addListener(() {
      if (nameFocus.hasFocus) _loadContacts();
    });
    final parsed = parseCustomerPhone(
      c == null ? '' : '${c['phoneNumber'] ?? ''}',
    );
    selectedCountryCode = parsed.$1;
    phone = TextEditingController(
      text: parsed.$1 == '+91' ? toIndianMobile(parsed.$2) : parsed.$2,
    );
  }

  @override
  void dispose() {
    name.dispose();
    nameFocus.dispose();
    liters.dispose();
    price.dispose();
    phone.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      final values = <String, dynamic>{
        'name': name.text.trim(),
        'liters': double.parse(liters.text.trim()),
        'price': double.parse(price.text.trim()),
        'notificationChannel': channel,
      };
      final phoneValue = phone.text.trim();
      if (phoneValue.isNotEmpty) {
        values['phoneNumber'] = buildCustomerPhoneNumber(
          phoneValue,
          selectedCountryCode,
        );
      } else if (isEdit) {
        values['phoneNumber'] = ''; // cleared: the customer has no mobile now
      }
      if (isEdit) {
        await widget.api.updateCustomer('${widget.customer!['id']}', values);
      } else {
        await widget.api.createCustomer(values);
      }
      if (mounted) closePage(true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  static const _brand = Color(0xff2d7a55);
  static const _brandDark = Color(0xff1b4d36);

  InputDecoration _field(String label, {IconData? icon, String? suffix}) =>
      InputDecoration(
        labelText: label,
        prefixIcon: icon == null ? null : Icon(icon, size: 20, color: _brand),
        suffixText: suffix,
        filled: true,
        fillColor: const Color(0xfff8fafc),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xffe2e8f0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xffe2e8f0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: _brand, width: 1.6),
        ),
      );

  Widget _section(String title, IconData icon, List<Widget> children) =>
      Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xffe3ebe6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: _brand),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Color(0xff1f2937),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ...children,
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xfff1f5f9),
    appBar: AppBar(
      backgroundColor: _brandDark,
      foregroundColor: Colors.white,
      elevation: 0,
      title: AppHeaderTitle(
        icon: LucideIcons.userPlus,
        child: Text(
          T.t(isEdit ? 'Edit customer' : 'Add customer'),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: AppButton(
          label: T.t(isEdit ? 'Save changes' : 'Save customer'),
          icon: Icons.check_rounded,
          loading: busy,
          onPressed: save,
        ),
      ),
    ),
    body: Form(
      key: formKey,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          _section(T.t('Contact'), Icons.badge_outlined, [
            // Typing a name suggests phone contacts; picking one fills name + phone.
            RawAutocomplete<(String, String)>(
              textEditingController: name,
              focusNode: nameFocus,
              optionsBuilder: (value) => _matchContacts(value.text),
              displayStringForOption: (c) => c.$1,
              onSelected: _fillFromContact,
              fieldViewBuilder: (context, controller, focusNode, _) =>
                  TextFormField(
                    controller: controller,
                    focusNode: focusNode,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    decoration: _field(
                      T.t('Full name'),
                      icon: Icons.person_outline,
                    ),
                    validator: requiredField,
                  ),
              optionsViewBuilder: (context, onSelected, options) => Align(
                alignment: Alignment.topLeft,
                child: Material(
                  elevation: 4,
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: 260,
                      maxWidth: MediaQuery.sizeOf(context).width - 64,
                    ),
                    child: ListView(
                      padding: EdgeInsets.zero,
                      shrinkWrap: true,
                      children: [
                        for (final c in options)
                          ListTile(
                            dense: true,
                            leading: const CircleAvatar(
                              radius: 16,
                              backgroundColor: Color(0xffe6f2ec),
                              child: Icon(
                                Icons.person,
                                size: 18,
                                color: _brand,
                              ),
                            ),
                            title: Text(
                              c.$1,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(c.$2),
                            onTap: () => onSelected(c),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              textInputAction: TextInputAction.next,
              controller: phone,
              keyboardType: TextInputType.phone,
              inputFormatters: [
                if (selectedCountryCode == '+91')
                  IndianMobileInputFormatter()
                else ...[
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(
                    selectedCountryCode.isEmpty ? 10 : 15,
                  ),
                ],
              ],
              decoration: _field(T.t('Customer phone number')).copyWith(
                hintText: selectedCountryCode.isNotEmpty
                    ? (selectedCountryCode == '+91'
                          ? '98765 43210'
                          : 'Phone number')
                    : '+91 98765 43210',
                helperText:
                    selectedCountryCode == '+91' || selectedCountryCode.isEmpty
                    ? T.t('10-digit mobile number (optional)')
                    : T.t(
                        '10-digit number or country-wise format (e.g. +91 98765 43210)',
                      ),
                helperMaxLines: 2,
                prefixIcon: Padding(
                  padding: const EdgeInsets.only(left: 10, right: 4),
                  child: PopupMenuButton<String>(
                    tooltip: T.t('Select Country'),
                    initialValue: selectedCountryCode,
                    onSelected: (code) {
                      setState(() {
                        selectedCountryCode = code;
                      });
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          kPopularCountries
                              .firstWhere(
                                (c) => c.code == selectedCountryCode,
                                orElse: () =>
                                    const CountryDialCode('', '', '🌐'),
                              )
                              .flag,
                          style: const TextStyle(fontSize: 16),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          selectedCountryCode.isNotEmpty
                              ? selectedCountryCode
                              : '🌐',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        const Icon(Icons.arrow_drop_down, size: 18),
                        Container(
                          height: 20,
                          width: 1,
                          color: const Color(0xffcbd5e1),
                          margin: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                      ],
                    ),
                    itemBuilder: (context) => kPopularCountries
                        .map(
                          (c) => PopupMenuItem<String>(
                            value: c.code,
                            child: Row(
                              children: [
                                Text(
                                  c.flag,
                                  style: const TextStyle(fontSize: 18),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${c.name} ${c.code.isNotEmpty ? "(${c.code})" : ""}',
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
              // Optional: some customers have no mobile; their bill is shown in person.
              validator: (val) => validateCustomerPhone(
                val,
                selectedCountryCode,
                required: false,
              ),
            ),
          ]),
          const SizedBox(height: 14),
          _section(T.t('Daily milk'), Icons.water_drop_outlined, [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: liters,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.next,
                    decoration: _field(T.t('Liters'), suffix: 'L'),
                    validator: numberField,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    textInputAction: TextInputAction.next,
                    controller: price,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: _field(T.t('Price per liter'), suffix: '₹/L'),
                    validator: numberField,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            // Live preview so the distributor can sanity-check before saving
            ListenableBuilder(
              listenable: Listenable.merge([liters, price]),
              builder: (context, _) {
                final l = double.tryParse(liters.text.trim()) ?? 0;
                final p = double.tryParse(price.text.trim()) ?? 0;
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xffdcefe3),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Text(
                        T.t('Daily amount'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: _brandDark,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '₹ ${(l * p).toStringAsFixed(2)}',
                        style: GoogleFonts.spaceGrotesk(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: _brandDark,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ]),
        ],
      ),
    ),
  );
}

/// Edit uses the same form as Add, prefilled from [customer].
class EditCustomerPage extends StatelessWidget {
  const EditCustomerPage({
    super.key,
    required this.api,
    required this.customer,
  });
  final ApiService api;
  final Map<String, dynamic> customer;

  @override
  Widget build(BuildContext context) => CreateCustomerPage(
    api: api,
    customer: customer,
    defaultLiters: asDouble(customer['liters']),
    defaultPrice: asDouble(customer['price']),
  );
}
