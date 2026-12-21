import 'dart:convert';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8000');
const ink = Color(0xFF202127), red = Color(0xFFE53935), gold = Color(0xFFC9A85B), page = Color(0xFFF5F6F8);

void main() => runApp(const DigiHamkarApp());

class DigiHamkarApp extends StatelessWidget {
  const DigiHamkarApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false, title: 'دیجی همکار',
    theme: ThemeData(useMaterial3: true, brightness: Brightness.light, scaffoldBackgroundColor: page,
      colorScheme: ColorScheme.fromSeed(seedColor: red, brightness: Brightness.light, surface: Colors.white),
      appBarTheme: const AppBarTheme(backgroundColor: Colors.white, foregroundColor: ink, elevation: 0),
      cardTheme: CardThemeData(color: Colors.white, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15), side: const BorderSide(color: Color(0xFFECEEF1))))),
    home: const StoreHomePage(),
  );
}

String formatToman(num value) {
  final raw = value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toString();
  final parts = raw.split('.');
  final integer = parts.first;
  final grouped = integer.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '٬',
  );
  final persianDigits = (grouped + (parts.length > 1 ? '.${parts[1]}' : ''))
      .replaceAll('0', '۰').replaceAll('1', '۱').replaceAll('2', '۲')
      .replaceAll('3', '۳').replaceAll('4', '۴').replaceAll('5', '۵')
      .replaceAll('6', '۶').replaceAll('7', '۷').replaceAll('8', '۸')
      .replaceAll('9', '۹');
  return persianDigits;
}

class Product {
  const Product({required this.id, required this.title, required this.price, required this.category, this.imageUrl, this.description = '', this.bankAccountName, this.bankCardNumber, this.bankSheba, this.bankPol});
  final int id; final String title; final num price; final String category; final String? imageUrl; final String description; final String? bankAccountName, bankCardNumber, bankSheba, bankPol;
  static num _number(dynamic value, String field) {
    if (value is num) return value;
    if (value is String) {
      // Accept numeric JSON strings as well as numbers from PostgreSQL/API serializers.
      final normalized = value
          .replaceAll(',', '')
          .replaceAll('٬', '')
          .replaceAll('٫', '.')
          .replaceAll('۰', '0').replaceAll('۱', '1').replaceAll('۲', '2')
          .replaceAll('۳', '3').replaceAll('۴', '4').replaceAll('۵', '5')
          .replaceAll('۶', '6').replaceAll('۷', '7').replaceAll('۸', '8')
          .replaceAll('۹', '9')
          .trim();
      final parsed = num.tryParse(normalized);
      if (parsed != null) return parsed;
    }
    throw FormatException('مقدار $field در اطلاعات محصول عدد معتبر نیست.');
  }

  factory Product.fromJson(Map<String, dynamic> j) => Product(
    id: _number(j['id'], 'شناسه').toInt(),
    title: (j['title'] ?? '').toString(),
    price: _number(j['price'], 'قیمت'),
    category: (j['category'] ?? 'عمومی').toString(),
    imageUrl: j['image_url']?.toString(),
    description: (j['description'] ?? '').toString(),
    bankAccountName: j['bank_account_name']?.toString(),
    bankCardNumber: j['bank_card_number']?.toString(),
    bankSheba: j['bank_sheba']?.toString(),
    bankPol: j['bank_pol']?.toString());
}

class StoreHomePage extends StatefulWidget {
  const StoreHomePage({super.key});
  @override
  State<StoreHomePage> createState() => _StoreHomePageState();
}

class _StoreHomePageState extends State<StoreHomePage> {
  late Future<List<Product>> future;
  final Map<int, int> cart = {};
  List<Product> products = [];
  String query = '', selectedCategory = 'همه';

  @override
  void initState() { super.initState(); future = loadProducts(); }

  Future<List<Product>> loadProducts() async {
    // Render free web services may need around a minute to wake after idle.
    // Keep the request alive long enough for that cold start to finish.
    final response = await http
        .get(Uri.parse('$apiBaseUrl/api/v1/products'))
        .timeout(const Duration(seconds: 90));
    if (response.statusCode != 200) {
      throw Exception('خطای دریافت محصولات: ' + response.statusCode.toString());
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! List) {
      throw Exception('پاسخ سرور برای فهرست محصولات معتبر نیست.');
    }
    return decoded
        .map((e) => Product.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  int get cartCount => cart.values.fold(0, (a, b) => a + b);
  void addToCart(Product p) {
    setState(() => cart.update(p.id, (v) => v + 1, ifAbsent: () => 1));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(p.title + ' به سبد خرید اضافه شد'), duration: const Duration(seconds: 1)));
  }
  Widget productImage(Product p, double size) => p.imageUrl == null || p.imageUrl!.isEmpty
    ? ColoredBox(color: const Color(0xFFF1F2F4), child: Icon(Icons.image_outlined, size: size, color: Colors.black26))
    : Image.network(p.imageUrl!, fit: BoxFit.contain, errorBuilder: (_, __, ___) => ColoredBox(color: const Color(0xFFF1F2F4), child: Icon(Icons.broken_image_outlined, size: size, color: Colors.black26)));

  void openProduct(Product p) => Navigator.push(context, MaterialPageRoute(builder: (_) => ProductDetailPage(product: p, onAdd: () => addToCart(p))));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Row(children: [
      Icon(Icons.shopping_bag_rounded, color: red, size: 27), SizedBox(width: 8),
      Text('دیجی همکار', style: TextStyle(color: ink, fontWeight: FontWeight.w900, fontSize: 20)),
      SizedBox(width: 5), Text('●', style: TextStyle(color: gold, fontSize: 12)),
    ]), actions: [
      IconButton(onPressed: () {}, icon: const Icon(Icons.person_outline_rounded)),
      IconButton(onPressed: showCart, icon: Badge(isLabelVisible: cartCount > 0, label: Text(cartCount.toString()), child: const Icon(Icons.shopping_cart_outlined))),
      const SizedBox(width: 6),
    ]),
    body: RefreshIndicator(color: red, onRefresh: () async { setState(() => future = loadProducts()); await future; },
      child: ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
        TextField(textDirection: TextDirection.rtl, onChanged: (v) => setState(() => query = v.trim()),
          decoration: InputDecoration(hintText: 'جست‌وجو در بین کالاها...', hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF92959B)),
            prefixIcon: const Icon(Icons.search, color: red), filled: true, fillColor: Colors.white, contentPadding: const EdgeInsets.symmetric(vertical: 14),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: Color(0xFFE7E9ED))),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: Color(0xFFE7E9ED))))),
        const SizedBox(height: 14),
        Container(padding: const EdgeInsets.all(19), decoration: BoxDecoration(borderRadius: BorderRadius.circular(18),
          gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF34343B), Color(0xFF17181D)])),
          child: const Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('خرید هوشمند، انتخاب مطمئن', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
              SizedBox(height: 7), Text('تنوع کالا، قیمت مناسب و تجربه خرید آسان', style: TextStyle(color: Colors.white70, fontSize: 11)),
              SizedBox(height: 13), Text('پیشنهادهای ویژه دیجی همکار', style: TextStyle(color: gold, fontSize: 11, fontWeight: FontWeight.bold)),
            ])),
            SizedBox(width: 8), Icon(Icons.local_mall_outlined, color: gold, size: 64),
          ])),
        const SizedBox(height: 20),
        const Text('دسته‌بندی کالاها', style: TextStyle(color: ink, fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 12),
        FutureBuilder<List<Product>>(future: future, builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: red)));
          if (snap.hasError) return Card(child: Padding(padding: const EdgeInsets.all(22), child: Column(children: [
            const Icon(Icons.cloud_off_outlined, size: 38, color: red), const SizedBox(height: 10),
            const Text('ارتباط با فروشگاه برقرار نیست', style: TextStyle(color: ink, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8), Text(snap.error.toString(), textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54, fontSize: 11)),
            TextButton(onPressed: () => setState(() => future = loadProducts()), child: const Text('تلاش دوباره')),
          ])));
          products = snap.data!;
          final categories = ['همه', ...{for (final p in products) p.category}];
          final items = products.where((p) => (p.title.contains(query) || p.category.contains(query)) && (selectedCategory == 'همه' || p.category == selectedCategory)).toList();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(height: 43, child: ListView.separated(scrollDirection: Axis.horizontal, itemCount: categories.length,
              separatorBuilder: (_, __) => const SizedBox(width: 7), itemBuilder: (_, i) {
                final c = categories[i], active = selectedCategory == categories[i];
                return ChoiceChip(label: Text(c), selected: active, onSelected: (_) => setState(() => selectedCategory = c),
                  selectedColor: const Color(0xFFFFE9E8), backgroundColor: Colors.white,
                  side: BorderSide(color: active ? red : const Color(0xFFE5E7EB)),
                  labelStyle: TextStyle(color: active ? red : ink, fontSize: 11, fontWeight: active ? FontWeight.bold : FontWeight.normal));
              })),
            const SizedBox(height: 20),
            if (query.isEmpty && selectedCategory == 'همه' && items.isNotEmpty) ...[
              const Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text('پیشنهادهای دیجی همکار', style: TextStyle(color: ink, fontWeight: FontWeight.bold, fontSize: 16)),
                Text('منتخب فروشگاه', style: TextStyle(color: red, fontSize: 11)),
              ]),
              const SizedBox(height: 11),
              SizedBox(height: 190, child: ListView.separated(scrollDirection: Axis.horizontal, itemCount: items.length > 8 ? 8 : items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10), itemBuilder: (_, i) {
                  final p = items[i];
                  return SizedBox(width: 132, child: Card(clipBehavior: Clip.antiAlias, child: InkWell(onTap: () => openProduct(p),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(child: productImage(p, 35)),
                      Padding(padding: const EdgeInsets.fromLTRB(8, 7, 8, 2), child: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: ink, fontSize: 10, fontWeight: FontWeight.w600))),
                      Padding(padding: const EdgeInsets.fromLTRB(8, 3, 8, 8), child: Text(formatToman(p.price) + ' تومان', style: const TextStyle(color: red, fontSize: 10, fontWeight: FontWeight.bold))),
                    ]))));
                })),
              const SizedBox(height: 20),
            ],
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(query.isEmpty ? 'همه محصولات' : 'نتایج جست‌وجو', style: const TextStyle(color: ink, fontWeight: FontWeight.bold, fontSize: 16)),
              Text(items.length.toString() + ' کالا', style: const TextStyle(color: Colors.black45, fontSize: 11)),
            ]),
            const SizedBox(height: 12),
            if (items.isEmpty) const Padding(padding: EdgeInsets.all(28), child: Center(child: Text('محصولی در این دسته پیدا نشد.', style: TextStyle(color: Colors.black54)))),
            GridView.builder(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), itemCount: items.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 11, crossAxisSpacing: 11, childAspectRatio: .66),
              itemBuilder: (_, i) {
                final p = items[i];
                return Card(clipBehavior: Clip.antiAlias, child: InkWell(onTap: () => openProduct(p),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: Stack(fit: StackFit.expand, children: [
                      productImage(p, 42),
                      Positioned(top: 8, right: 8, child: Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                        decoration: BoxDecoration(color: const Color(0xFFFFEEEE), borderRadius: BorderRadius.circular(5)),
                        child: const Text('ویژه', style: TextStyle(color: red, fontSize: 9, fontWeight: FontWeight.bold)))),
                    ])),
                    Padding(padding: const EdgeInsets.fromLTRB(9, 9, 9, 3), child: Text(p.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: ink, fontWeight: FontWeight.w600, fontSize: 12))),
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 9), child: Text(p.category, style: const TextStyle(fontSize: 10, color: Colors.black45))),
                    Padding(padding: const EdgeInsets.fromLTRB(8, 5, 8, 7), child: Row(children: [
                      Expanded(child: Text(formatToman(p.price) + ' تومان', style: const TextStyle(color: ink, fontWeight: FontWeight.bold, fontSize: 11))),
                      InkWell(onTap: () => addToCart(p), borderRadius: BorderRadius.circular(8),
                        child: Container(padding: const EdgeInsets.all(7), decoration: BoxDecoration(color: red, borderRadius: BorderRadius.circular(8)),
                          child: const Icon(Icons.add_shopping_cart, color: Colors.white, size: 17))),
                    ])),
                  ])));
              }),
          ]);
        }),
      ]),
    ),
  );

  void showCart() {
    if (cart.isEmpty) {
      showModalBottomSheet<void>(context: context, builder: (_) => const SafeArea(child: Padding(padding: EdgeInsets.all(28), child: Center(child: Text('سبد خرید شما خالی است.')))));
      return;
    }
    final name = TextEditingController(), phone = TextEditingController(), address = TextEditingController();
    final picker = ImagePicker();
    XFile? receipt;
    DateTime paymentDate = DateTime.now();
    String paymentMethod = 'card_to_card';
    final formKey = GlobalKey<FormState>();
    bool submitting = false;
    String? errorText;
    showModalBottomSheet<void>(context: context, isScrollControlled: true, backgroundColor: Colors.white,
      builder: (sheetContext) => StatefulBuilder(builder: (context, setSheetState) {
        final chosen = products.where((p) => cart.containsKey(p.id)).toList();
        final total = chosen.fold<num>(0, (sum, p) => sum + p.price * (cart[p.id] ?? 0));
        return SafeArea(child: Padding(padding: EdgeInsets.fromLTRB(18, 18, 18, MediaQuery.of(context).viewInsets.bottom + 18),
          child: SingleChildScrollView(child: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('سبد خرید و ثبت سفارش', textAlign: TextAlign.center, style: TextStyle(color: ink, fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            ...chosen.map((p) => Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
              Expanded(child: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: ink, fontSize: 12))),
              IconButton(onPressed: submitting ? null : () => setSheetState(() { final n = (cart[p.id] ?? 1) - 1; if (n <= 0) { cart.remove(p.id); } else { cart[p.id] = n; } }), icon: const Icon(Icons.remove_circle_outline, size: 20)),
              Text((cart[p.id] ?? 0).toString(), style: const TextStyle(color: ink)),
              IconButton(onPressed: submitting ? null : () => setSheetState(() => cart[p.id] = (cart[p.id] ?? 0) + 1), icon: const Icon(Icons.add_circle_outline, size: 20)),
              Text(formatToman(p.price * (cart[p.id] ?? 0)) + ' تومان', style: const TextStyle(color: red, fontSize: 10, fontWeight: FontWeight.bold)),
            ]))),
            const Divider(height: 22),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              const Text('مبلغ کل', style: TextStyle(color: ink, fontWeight: FontWeight.bold)),
              Text(formatToman(total) + ' تومان', style: const TextStyle(color: red, fontWeight: FontWeight.bold, fontSize: 16)),
            ]),
            const SizedBox(height: 16),
            const Text('اطلاعات تحویل سفارش', style: TextStyle(color: ink, fontWeight: FontWeight.bold)),
            const SizedBox(height: 9),
            TextFormField(controller: name, textDirection: TextDirection.rtl, decoration: const InputDecoration(labelText: 'نام و نام خانوادگی', border: OutlineInputBorder()),
              validator: (v) => v == null || v.trim().length < 2 ? 'نام را کامل وارد کنید' : null),
            const SizedBox(height: 8),
            TextFormField(controller: phone, textDirection: TextDirection.ltr, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'شماره تماس', border: OutlineInputBorder()),
              validator: (v) => v == null || v.trim().length < 8 ? 'شماره تماس معتبر وارد کنید' : null),
            const SizedBox(height: 8),
            TextFormField(controller: address, textDirection: TextDirection.rtl, minLines: 2, maxLines: 3, decoration: const InputDecoration(labelText: 'نشانی کامل تحویل', border: OutlineInputBorder()),
              validator: (v) => v == null || v.trim().length < 5 ? 'نشانی کامل را وارد کنید' : null),
            const SizedBox(height: 14),
            const Align(alignment: Alignment.centerRight, child: Text('روش پرداخت', style: TextStyle(color: ink, fontWeight: FontWeight.bold))),
            const SizedBox(height: 7),
            DropdownButtonFormField<String>(
              value: paymentMethod,
              decoration: const InputDecoration(border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
              items: const [
                DropdownMenuItem(value: 'card_to_card', child: Text('کارت به کارت')),
                DropdownMenuItem(value: 'pol', child: Text('انتقال پل')),
                DropdownMenuItem(value: 'sheba', child: Text('انتقال شبا')),
                DropdownMenuItem(value: 'escrow', child: Text('پرداخت امانی')),
                DropdownMenuItem(value: 'credit', child: Text('خرید نسیه')),
              ],
              onChanged: submitting ? null : (v) => setSheetState(() { if (v != null) paymentMethod = v; }),
            ),
            if (paymentMethod == 'card_to_card' || paymentMethod == 'pol' || paymentMethod == 'sheba') ...[
              const SizedBox(height: 10),
              Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFFFFF8E8), borderRadius: BorderRadius.circular(12)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('اطلاعات حساب فروشنده برای هر کالا', textDirection: TextDirection.rtl, style: TextStyle(fontWeight: FontWeight.bold, color: ink)),
                  const SizedBox(height: 7),
                  ...chosen.map((p) => Padding(padding: const EdgeInsets.only(top: 7), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(p.title, textDirection: TextDirection.rtl, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    Text('به نام: ${p.bankAccountName ?? 'ثبت نشده'}', textDirection: TextDirection.rtl, style: const TextStyle(fontSize: 12)),
                    if (paymentMethod == 'card_to_card') Text('شماره کارت: ${p.bankCardNumber ?? 'ثبت نشده'}', textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12)),
                    if (paymentMethod == 'sheba') Text('شماره شبا: ${p.bankSheba ?? 'ثبت نشده'}', textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12)),
                    if (paymentMethod == 'pol') Text('شناسه/اطلاعات پل: ${p.bankPol ?? 'ثبت نشده'}', textDirection: TextDirection.rtl, style: const TextStyle(fontSize: 12)),
                  ]))),
                ])),
            ],
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: submitting ? null : () async {
                final selected = await showDatePicker(context: context, initialDate: paymentDate,
                  firstDate: DateTime(2020), lastDate: DateTime(2100), helpText: 'تاریخ پرداخت یا سررسید');
                if (selected != null) setSheetState(() => paymentDate = selected);
              },
              icon: const Icon(Icons.calendar_month),
              label: Text('${paymentMethod == 'credit' || paymentMethod == 'escrow' ? 'تاریخ سررسید' : 'تاریخ پرداخت'}: ${paymentDate.year}/${paymentDate.month.toString().padLeft(2, '0')}/${paymentDate.day.toString().padLeft(2, '0')}'),
            ),
            if (paymentMethod == 'card_to_card' || paymentMethod == 'pol' || paymentMethod == 'sheba') ...[
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: submitting ? null : () async {
                  final picked = await picker.pickImage(source: ImageSource.gallery, imageQuality: 82, maxWidth: 1800);
                  if (picked != null) setSheetState(() => receipt = picked);
                },
                icon: const Icon(Icons.upload_file),
                label: Text(receipt == null ? 'بارگذاری تصویر رسید پرداخت (الزامی)' : 'رسید انتخاب شد: ${receipt!.name}'),
              ),
              const Text('فرمت مجاز JPG، PNG یا WEBP · حداکثر ۵ مگابایت', textAlign: TextAlign.right,
                style: TextStyle(color: Colors.black45, fontSize: 10)),
            ] else
              const Text('این سفارش به‌صورت امانی/نسیه ثبت می‌شود و پرداخت آن در تاریخ سررسید پیگیری خواهد شد.',
                textDirection: TextDirection.rtl, style: TextStyle(color: Colors.black54, fontSize: 11, height: 1.6)),
            if (errorText != null) Padding(padding: const EdgeInsets.only(top: 9), child: Text(errorText!, style: const TextStyle(color: red, fontSize: 12))),
            const SizedBox(height: 12),
            FilledButton(style: FilledButton.styleFrom(backgroundColor: red, padding: const EdgeInsets.symmetric(vertical: 14)),
              onPressed: submitting || cart.isEmpty ? null : () async {
                if (!formKey.currentState!.validate()) return;
                setSheetState(() { submitting = true; errorText = null; });
                try {
                  final request = http.MultipartRequest('POST', Uri.parse('$apiBaseUrl/api/v1/orders'));
                  request.fields.addAll({
                    'customer_name': name.text.trim(),
                    'phone': phone.text.trim(),
                    'address': address.text.trim(),
                    'items': jsonEncode(cart.entries.map((e) => {'product_id': e.key, 'quantity': e.value}).toList()),
                    'payment_method': paymentMethod,
                    if (paymentMethod == 'credit' || paymentMethod == 'escrow') 'due_date': paymentDate.toIso8601String().substring(0, 10) else 'payment_date': paymentDate.toIso8601String().substring(0, 10),
                  });
                  if (receipt != null) request.files.add(await http.MultipartFile.fromPath('receipt', receipt!.path));
                  final streamed = await request.send().timeout(const Duration(seconds: 35));
                  final response = await http.Response.fromStream(streamed);
                  if (response.statusCode != 201) {
                    var detail = 'ثبت سفارش انجام نشد.';
                    try { detail = jsonDecode(response.body)['detail']?.toString() ?? detail; } catch (_) {}
                    throw Exception(detail);
                  }
                  final orderId = (jsonDecode(response.body) as Map<String, dynamic>)['id'];
                  if (!mounted) return;
                  setState(() => cart.clear());
                  Navigator.of(sheetContext).pop();
                  ScaffoldMessenger.of(this.context).showSnackBar(SnackBar(content: Text('سفارش شما با شماره ' + orderId.toString() + ' ثبت شد.')));
                } catch (e) {
                  setSheetState(() { submitting = false; errorText = e.toString().replaceFirst('Exception: ', ''); });
                }
              },
              child: submitting ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('ثبت نهایی سفارش', style: TextStyle(fontWeight: FontWeight.bold))),
            const SizedBox(height: 6),
            const Text('رسید پرداخت بانکی برای بررسی مدیر ثبت می‌شود؛ سفارش امانی و نسیه نیز با تاریخ سررسید ذخیره خواهد شد.', textAlign: TextAlign.center, style: TextStyle(color: Colors.black45, fontSize: 10)),
          ])))));
      })).whenComplete(() { name.dispose(); phone.dispose(); address.dispose(); });
  }
}

class ProductDetailPage extends StatelessWidget {
  const ProductDetailPage({super.key, required this.product, required this.onAdd});
  final Product product; final VoidCallback onAdd;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('جزئیات محصول', style: TextStyle(color: ink, fontWeight: FontWeight.bold))),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Card(clipBehavior: Clip.antiAlias, child: SizedBox(height: 280, child: product.imageUrl == null || product.imageUrl!.isEmpty
        ? const ColoredBox(color: Color(0xFFF1F2F4), child: Icon(Icons.image_outlined, size: 70, color: Colors.black26))
        : Image.network(product.imageUrl!, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined, size: 60)))),
      const SizedBox(height: 18),
      Text(product.title, textDirection: TextDirection.rtl, style: const TextStyle(color: ink, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 9), Text(product.category, style: const TextStyle(color: Colors.black54)),
      const SizedBox(height: 18), Text(formatToman(product.price) + ' تومان', style: const TextStyle(color: red, fontWeight: FontWeight.bold, fontSize: 20)),
      const SizedBox(height: 22), const Text('توضیحات محصول', style: TextStyle(color: ink, fontWeight: FontWeight.bold, fontSize: 16)),
      const SizedBox(height: 8), Text(product.description.isEmpty ? 'توضیحی برای این محصول ثبت نشده است.' : product.description, textDirection: TextDirection.rtl, style: const TextStyle(color: Colors.black87, height: 1.8)),
      const SizedBox(height: 28),
      FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: red, padding: const EdgeInsets.symmetric(vertical: 14)),
        onPressed: () { onAdd(); Navigator.pop(context); }, icon: const Icon(Icons.add_shopping_cart), label: const Text('افزودن به سبد خرید')),
    ]),
  );
}
