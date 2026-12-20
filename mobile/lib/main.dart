import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8000');
const ink = Color(0xFF202127);
const red = Color(0xFFE53935);
const gold = Color(0xFFC9A85B);
const page = Color(0xFFF5F6F8);

void main() => runApp(const DigiHamkarApp());

class DigiHamkarApp extends StatelessWidget {
  const DigiHamkarApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'دیجی همکار',
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: page,
      colorScheme: ColorScheme.fromSeed(seedColor: red, brightness: Brightness.light, surface: Colors.white),
      appBarTheme: const AppBarTheme(backgroundColor: Colors.white, foregroundColor: ink, elevation: 0, centerTitle: false),
      cardTheme: CardThemeData(color: Colors.white, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15), side: const BorderSide(color: Color(0xFFECEEF1)))),
      fontFamily: 'Roboto',
    ),
    home: const StoreHomePage(),
  );
}

class Product {
  const Product({required this.id, required this.title, required this.price, required this.category, this.imageUrl});
  final int id;
  final String title;
  final num price;
  final String category;
  final String? imageUrl;
  factory Product.fromJson(Map<String, dynamic> j) => Product(
    id: j['id'] as int, title: j['title'] as String, price: j['price'] as num,
    category: (j['category'] ?? 'عمومی') as String, imageUrl: j['image_url'] as String?,
  );
}

class StoreHomePage extends StatefulWidget {
  const StoreHomePage({super.key});
  @override
  State<StoreHomePage> createState() => _StoreHomePageState();
}

class _StoreHomePageState extends State<StoreHomePage> {
  late Future<List<Product>> future;
  final Map<int, int> cart = {};
  String query = '';
  String selectedCategory = 'همه';
  @override
  void initState() { super.initState(); future = loadProducts(); }

  Future<List<Product>> loadProducts() async {
    final res = await http.get(Uri.parse('$apiBaseUrl/api/v1/products')).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) throw Exception('خطای دریافت محصولات: ${res.statusCode}');
    return (jsonDecode(res.body) as List).map((e) => Product.fromJson(e as Map<String, dynamic>)).toList();
  }

  int get cartCount => cart.values.fold(0, (a, b) => a + b);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(children: [
          Icon(Icons.shopping_bag_rounded, color: red, size: 27),
          SizedBox(width: 8),
          Text('دیجی همکار', style: TextStyle(color: ink, fontWeight: FontWeight.w900, fontSize: 20)),
          SizedBox(width: 5),
          Text('●', style: TextStyle(color: gold, fontSize: 12)),
        ]),
        actions: [
          IconButton(onPressed: () {}, icon: const Icon(Icons.person_outline_rounded)),
          IconButton(onPressed: showCart, icon: Badge(isLabelVisible: cartCount > 0, label: Text('$cartCount'), child: const Icon(Icons.shopping_cart_outlined))),
          const SizedBox(width: 6),
        ],
      ),
      body: RefreshIndicator(
        color: red,
        onRefresh: () async { setState(() => future = loadProducts()); await future; },
        child: ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
          TextField(
            textDirection: TextDirection.rtl,
            onChanged: (v) => setState(() => query = v.trim()),
            decoration: InputDecoration(
              hintText: 'جست‌وجو در بین کالاها...',
              hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF92959B)),
              prefixIcon: const Icon(Icons.search, color: red),
              filled: true, fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: Color(0xFFE7E9ED))),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: Color(0xFFE7E9ED))),
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(19),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF34343B), Color(0xFF17181D)]),
            ),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('خرید هوشمند، انتخاب مطمئن', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 7),
                const Text('تنوع کالا، قیمت مناسب و تجربه خرید آسان', style: TextStyle(color: Colors.white70, fontSize: 11)),
                const SizedBox(height: 13),
                Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7), decoration: BoxDecoration(color: red, borderRadius: BorderRadius.circular(8)), child: const Text('مشاهده پیشنهادها', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold))),
              ])),
              const SizedBox(width: 8),
              const Icon(Icons.local_mall_outlined, color: gold, size: 64),
            ]),
          ),
          const SizedBox(height: 20),
          const Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('دسته‌بندی کالاها', style: TextStyle(color: ink, fontWeight: FontWeight.bold, fontSize: 16)),
            Text('مشاهده همه', style: TextStyle(color: red, fontSize: 11)),
          ]),
          const SizedBox(height: 12),
          FutureBuilder<List<Product>>(
            future: future,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: red)));
              if (snap.hasError) return Card(child: Padding(padding: const EdgeInsets.all(22), child: Column(children: [
                const Icon(Icons.cloud_off_outlined, size: 38, color: red),
                const SizedBox(height: 10), const Text('ارتباط با فروشگاه برقرار نیست', style: TextStyle(color: ink, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8), Text('پس از راه‌اندازی سرور، محصولات اینجا نمایش داده می‌شوند. ${snap.error}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54, fontSize: 11)),
                TextButton(onPressed: () => setState(() => future = loadProducts()), child: const Text('تلاش دوباره')),
              ])));
              final all = snap.data!;
              final categories = ['همه', ...{for (final p in all) p.category}];
              final items = all.where((p) => (p.title.contains(query) || p.category.contains(query)) && (selectedCategory == 'همه' || p.category == selectedCategory)).toList();
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(height: 43, child: ListView.separated(
                  scrollDirection: Axis.horizontal, itemCount: categories.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 7),
                  itemBuilder: (context, i) {
                    final c = categories[i]; final active = selectedCategory == c;
                    return ChoiceChip(label: Text(c), selected: active, onSelected: (_) => setState(() => selectedCategory = c),
                      selectedColor: const Color(0xFFFFE9E8), backgroundColor: Colors.white,
                      side: BorderSide(color: active ? red : const Color(0xFFE5E7EB)),
                      labelStyle: TextStyle(color: active ? red : ink, fontSize: 11, fontWeight: active ? FontWeight.bold : FontWeight.normal));
                  },
                )),
                const SizedBox(height: 20),
                if (query.isEmpty && selectedCategory == 'همه' && items.isNotEmpty) ...[
                  const Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Text('پیشنهادهای دیجی همکار', style: TextStyle(color: ink, fontWeight: FontWeight.bold, fontSize: 16)),
                    Text('منتخب فروشگاه', style: TextStyle(color: red, fontSize: 11)),
                  ]),
                  const SizedBox(height: 11),
                  SizedBox(height: 192, child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: items.length > 8 ? 8 : items.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final p = items[index];
                      return SizedBox(width: 132, child: Card(clipBehavior: Clip.antiAlias, child: InkWell(
                        onTap: () => setState(() => cart.update(p.id, (v) => v + 1, ifAbsent: () => 1)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Expanded(child: p.imageUrl == null || p.imageUrl!.isEmpty
                            ? const ColoredBox(color: Color(0xFFF1F2F4), child: Icon(Icons.image_outlined, color: Colors.black26, size: 35))
                            : Image.network(p.imageUrl!, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFFF1F2F4), child: Icon(Icons.broken_image_outlined, color: Colors.black26)))),
                          Padding(padding: const EdgeInsets.fromLTRB(8, 7, 8, 2), child: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: ink, fontSize: 10, fontWeight: FontWeight.w600))),
                          Padding(padding: const EdgeInsets.fromLTRB(8, 3, 8, 8), child: Text('${p.price} تومان', style: const TextStyle(color: red, fontSize: 10, fontWeight: FontWeight.bold))),
                        ]),
                      )));
                    },
                  )),
                  const SizedBox(height: 20),
                ],
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text(query.isEmpty ? 'همه محصولات' : 'نتایج جست‌وجو', style: const TextStyle(color: ink, fontWeight: FontWeight.bold, fontSize: 16)),
                  Text('${items.length} کالا', style: const TextStyle(color: Colors.black45, fontSize: 11)),
                ]),
                const SizedBox(height: 12),
                if (items.isEmpty) const Padding(padding: EdgeInsets.all(28), child: Center(child: Text('محصولی در این دسته پیدا نشد.', style: TextStyle(color: Colors.black54)))),
                GridView.builder(
                  shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), itemCount: items.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 11, crossAxisSpacing: 11, childAspectRatio: .66),
                  itemBuilder: (context, i) {
                    final p = items[i];
                    return Card(clipBehavior: Clip.antiAlias, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(child: Stack(fit: StackFit.expand, children: [
                        p.imageUrl == null || p.imageUrl!.isEmpty
                          ? const ColoredBox(color: Color(0xFFF1F2F4), child: Icon(Icons.image_outlined, size: 42, color: Colors.black26))
                          : Image.network(p.imageUrl!, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFFF1F2F4), child: Icon(Icons.broken_image_outlined, color: Colors.black26))),
                        Positioned(top: 8, right: 8, child: Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4), decoration: BoxDecoration(color: const Color(0xFFFFEEEE), borderRadius: BorderRadius.circular(5)), child: const Text('ویژه', style: TextStyle(color: red, fontSize: 9, fontWeight: FontWeight.bold)))),
                      ])),
                      Padding(padding: const EdgeInsets.fromLTRB(9, 9, 9, 3), child: Text(p.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: ink, fontWeight: FontWeight.w600, fontSize: 12))),
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 9), child: Text(p.category, style: const TextStyle(fontSize: 10, color: Colors.black45))),
                      Padding(padding: const EdgeInsets.fromLTRB(8, 5, 8, 7), child: Row(children: [
                        Expanded(child: Text('${p.price} تومان', style: const TextStyle(color: ink, fontWeight: FontWeight.bold, fontSize: 11))),
                        InkWell(onTap: () { setState(() => cart.update(p.id, (v) => v + 1, ifAbsent: () => 1)); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${p.title} به سبد اضافه شد'))); },
                          borderRadius: BorderRadius.circular(8), child: Container(padding: const EdgeInsets.all(7), decoration: BoxDecoration(color: red, borderRadius: BorderRadius.circular(8)), child: const Icon(Icons.add_shopping_cart, color: Colors.white, size: 17))),
                      ])),
                    ]));
                  },
                ),
              ]);
            },
          ),
        ]),
      ),
    );
  }

  void showCart() {
    showModalBottomSheet<void>(context: context, backgroundColor: Colors.white, builder: (context) => SafeArea(
      child: Padding(padding: const EdgeInsets.all(22), child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('سبد خرید', style: TextStyle(color: ink, fontSize: 19, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        Text(cart.isEmpty ? 'سبد خرید شما خالی است.' : '${cart.length} نوع محصول · $cartCount عدد', style: const TextStyle(color: ink)),
        const SizedBox(height: 12),
        const Text('ثبت سفارش و پرداخت آنلاین در مرحله بعد تکمیل می‌شود.', style: TextStyle(color: Colors.black54, fontSize: 12)),
      ])),
    ));
  }
}
