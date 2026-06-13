// lib/features/profile/payment_methods_screen.dart
import 'package:flutter/material.dart';

class PaymentMethodsScreen extends StatefulWidget {
  const PaymentMethodsScreen({super.key});

  @override
  State<PaymentMethodsScreen> createState() => _PaymentMethodsScreenState();
}

class _PaymentMethodsScreenState extends State<PaymentMethodsScreen> {
  final List<_PaymentMethod> _methods = [
    _PaymentMethod(id: '1', brand: 'Visa', last4: '4242', expiry: '12/26', isDefault: true),
    _PaymentMethod(id: '2', brand: 'Mastercard', last4: '4444', expiry: '07/27'),
  ];

  void _setDefault(_PaymentMethod m) {
    setState(() {
      for (final pm in _methods) {
        pm.isDefault = pm.id == m.id;
      }
    });
    // TODO: persist default to backend
  }

  void _delete(_PaymentMethod m) {
    setState(() => _methods.removeWhere((e) => e.id == m.id));
    // TODO: delete on backend
  }

  Future<void> _addCard() async {
    final result = await showModalBottomSheet<_PaymentMethod>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _AddCardSheet(),
    );
    if (result != null) {
      setState(() => _methods.add(result));
      // TODO: send to backend
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Payment methods')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addCard,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add card'),
      ),
      body: _methods.isEmpty
          ? const Center(child: Text('No payment methods yet.'))
          : ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
        itemCount: _methods.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (_, i) {
          final m = _methods[i];
          return Dismissible(
            key: ValueKey(m.id),
            direction: DismissDirection.endToStart,
            background: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              color: Colors.red,
              child: const Icon(Icons.delete_rounded, color: Colors.white),
            ),
            confirmDismiss: (_) async {
              return await showDialog<bool>(
                context: context,
                builder: (_) => AlertDialog(
                  title: const Text('Remove card?'),
                  content: const Text('This card will be removed from your account.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
                  ],
                ),
              ) ??
                  false;
            },
            onDismissed: (_) => _delete(m),
            child: Card(
              child: ListTile(
                leading: Icon(_brandIcon(m.brand)),
                title: Text('${m.brand} •••• ${m.last4}'),
                subtitle: Text('Expires ${m.expiry}'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (m.isDefault)
                      const Padding(
                        padding: EdgeInsets.only(right: 8.0),
                        child: Chip(label: Text('Default')),
                      ),
                    Radio<bool>(
                      value: true,
                      groupValue: m.isDefault,
                      onChanged: (_) => _setDefault(m),
                    ),
                  ],
                ),
                onTap: () => _setDefault(m),
              ),
            ),
          );
        },
      ),
    );
  }

  IconData _brandIcon(String brand) {
    switch (brand.toLowerCase()) {
      case 'visa':
        return Icons.credit_card_rounded;
      case 'mastercard':
        return Icons.payment_rounded;
      default:
        return Icons.credit_score_rounded;
    }
  }
}

class _PaymentMethod {
  final String id;
  final String brand;
  final String last4;
  final String expiry;
  bool isDefault;

  _PaymentMethod({
    required this.id,
    required this.brand,
    required this.last4,
    required this.expiry,
    this.isDefault = false,
  });
}

class _AddCardSheet extends StatefulWidget {
  const _AddCardSheet();

  @override
  State<_AddCardSheet> createState() => _AddCardSheetState();
}

class _AddCardSheetState extends State<_AddCardSheet> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _numberCtrl = TextEditingController();
  final _expiryCtrl = TextEditingController();
  final _cvcCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _numberCtrl.dispose();
    _expiryCtrl.dispose();
    _cvcCtrl.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final last4 = _numberCtrl.text.replaceAll(RegExp(r'\D'), '').padLeft(4, '0').substring(_numberCtrl.text.length >= 4 ? _numberCtrl.text.length - 4 : 0);
    Navigator.pop(
      context,
      _PaymentMethod(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        brand: _brandFromNumber(_numberCtrl.text),
        last4: last4,
        expiry: _expiryCtrl.text,
      ),
    );
  }

  String _brandFromNumber(String num) {
    final n = num.replaceAll(' ', '');
    if (n.startsWith('4')) return 'Visa';
    if (RegExp(r'^(5[1-5])').hasMatch(n)) return 'Mastercard';
    return 'Card';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
          left: 16, right: 16,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16, top: 16),
      child: Form(
        key: _formKey,
        child: Wrap(
          runSpacing: 12,
          children: [
            Center(
              child: Container(
                height: 4,
                width: 40,
                decoration: BoxDecoration(
                  color: Theme.of(context).dividerColor,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            Text('Add new card', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'Name on card'),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            TextFormField(
              controller: _numberCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Card number'),
              validator: (v) => (v == null || v.replaceAll(RegExp(r'\D'), '').length < 12) ? 'Enter a valid card number' : null,
            ),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _expiryCtrl,
                    keyboardType: TextInputType.datetime,
                    decoration: const InputDecoration(labelText: 'Expiry (MM/YY)'),
                    validator: (v) => (v == null || !RegExp(r'^\d{2}/\d{2}$').hasMatch(v)) ? 'MM/YY' : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _cvcCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'CVC'),
                    validator: (v) => (v == null || v.length < 3) ? '3+ digits' : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            FilledButton.icon(onPressed: _save, icon: const Icon(Icons.check_rounded), label: const Text('Add card')),
          ],
        ),
      ),
    );
  }
}
