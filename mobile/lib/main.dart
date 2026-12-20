import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8000');

void main() => runApp(const DigiHamkarApp());

class DigiHamkarApp extends StatelessWidget {
  const DigiHamkarApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'دیجی همکار',
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF0B0B0D),
      colorScheme: const ColorScheme.dark(primary: Color(0xFFD8B66A), secondary: Color(0xFFD8B66A), surface: Color(0xFF151518)),
      appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF101012), foregroundColor: Color(0xFFD8B66A)),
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
    final gold = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: AppBar(
        title: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('دیجی همکار', style: TextStyle(fontWeight: FontWeight.bold)),
          Text('خریدی ساده، تجربه‌ای متفاوت', style: TextStyle(fontSize: 11, color: Colors.white60)),
        ]),
        actions: [IconButton(onPressed: showCart, icon: Badge(isLabelVisible: cartCount > 0, label: Text('$cartCount'), child: const Icon(Icons.shopping_bag_outlined)))],
      ),
      body: RefreshIndicator(
        color: gold,
        onRefresh: () async { setState(() => future = loadProducts()); await future; },
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(colors: [Color(0xFF302719), Color(0xFF171513), Color(0xFF111114)]),
              border: Border.all(color: const Color(0xFF66512D)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('انتخاب هوشمندانه، خرید مطمئن', style: TextStyle(color: gold, fontSize: 19, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text('محصولات مورد نظرت را پیدا کن و آسان سفارش بده.', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 16),
              TextField(textDirection: TextDirection.rtl, onChanged: (v) => setState(() => query = v.trim()),
                decoration: InputDecoration(hintText: 'جست‌وجوی محصولات...', prefixIcon: const Icon(Icons.search), filled: true, fillColor: const Color(0xFF0D0D0F), border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide.none))),
            ]),
          ),
          const SizedBox(height: 22),
          const Text('محصولات فروشگاه', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          FutureBuilder<List<Product>>(
            future: future,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
              if (snap.hasError) return Card(child: Padding(padding: const EdgeInsets.all(24), child: Column(children: [
                const Icon(Icons.cloud_off_outlined, size: 38, color: Color(0xFFD8B66A)),
                const SizedBox(height: 10), const Text('ارتباط با فروشگاه برقرار نیست'),
                const SizedBox(height: 8), Text('پس از راه‌اندازی سرور محصولات نمایش داده می‌شوند. ${snap.error}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60)),
                TextButton(onPressed: () => setState(() => future = loadProducts()), child: const Text('تلاش دوباره')),
              ])));
              final items = snap.data!.where((p) => p.title.contains(query) || p.category.contains(query)).toList();
              if (items.isEmpty) return const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('هنوز محصولی ثبت نشده است.')));
              return GridView.builder(
                shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), itemCount: items.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: .68),
                itemBuilder: (context, i) {
                  final p = items[i];
                  return Card(clipBehavior: Clip.antiAlias, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: p.imageUrl == null || p.imageUrl!.isEmpty
                      ? const ColoredBox(color: Color(0xFF202024), child: Icon(Icons.image_outlined, size: 42, color: Colors.white30))
                      : Image.network(p.imageUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined))),
                    Padding(padding: const EdgeInsets.fromLTRB(10, 10, 10, 3), child: Text(p.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(p.category, style: const TextStyle(fontSize: 11, color: Colors.white54))),
                    Padding(padding: const EdgeInsets.all(8), child: Row(children: [
                      Expanded(child: Text('${p.price} تومان', style: TextStyle(color: gold, fontWeight: FontWeight.bold, fontSize: 12))),
                      IconButton.filledTonal(onPressed: () { setState(() => cart.update(p.id, (v) => v + 1, ifAbsent: () => 1)); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${p.title} به سبد اضافه شد'))); }, icon: const Icon(Icons.add_shopping_cart, size: 18)),
                    ])),
                  ]));
                },
              );
            },
          ),
        ]),
      ),
    );
  }

  void showCart() {
    showModalBottomSheet<void>(context: context, backgroundColor: const Color(0xFF151518), builder: (context) => SafeArea(
      child: Padding(padding: const EdgeInsets.all(22), child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('سبد خرید', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        Text(cart.isEmpty ? 'سبد خرید شما خالی است.' : '${cart.length} نوع محصول · $cartCount عدد'),
        const SizedBox(height: 12),
        const Text('ثبت سفارش و پرداخت آنلاین در مرحله بعد تکمیل می‌شود.', style: TextStyle(color: Colors.white60, fontSize: 12)),
      ])),
    ));
  }
}
