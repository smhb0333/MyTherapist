// lib/features/checkout/checkout_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../repositories/user_repository.dart';
import '../../models/booking_model.dart';

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key});
  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  bool _loading = true;
  String? _error;

  // current signed-in user
  String _userId = '';
  String _userEmail = '';
  String _userName = 'Patient';

  // booking args
  String _therapistId = '';
  String? _therapistDocId;
  String _therapistName = 'Therapist';
  int _sessionMinutes = 50;
  int _priceMajor = 50;
  String _currency = 'USD';
  DateTime _startAt = DateTime.now();
  String _notes = '';

  // payment state
  String _paymentMethod = 'Card';
  final _cardNumber = TextEditingController();
  final _cardExpiry = TextEditingController(); // MM/YY
  final _cardCvc = TextEditingController();
  bool _agree = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  @override
  void dispose() {
    _cardNumber.dispose();
    _cardExpiry.dispose();
    _cardCvc.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    try {
      final raw = ModalRoute.of(context)?.settings.arguments as Map? ?? {};
      _therapistId = (raw['therapistId'] ?? '').toString();
      _therapistDocId = (raw['therapistDocId'] as String?);
      _therapistName = (raw['therapistName'] ?? 'Therapist').toString();
      _sessionMinutes = (raw['sessionMinutes'] as int?) ?? 50;
      _priceMajor = (raw['price'] as int?) ?? 50;
      _currency = ((raw['currency'] as String?) ?? 'USD').toUpperCase();
      _notes = (raw['notes'] as String?) ?? '';

      final sa = raw['startAt'];
      if (sa is DateTime) {
        _startAt = sa;
      } else if (sa is String) {
        _startAt = DateTime.tryParse(sa) ?? DateTime.now();
      }

      final u = await UserRepository.instance.currentUser;
      if (!mounted) return;
      if (u == null) {
        Navigator.pushNamedAndRemoveUntil(context, '/login', (_) => false);
        return;
      }
      _userId = u.uid;
      _userEmail = u.email;
      _userName = u.name.isNotEmpty ? u.name : 'Patient';

      setState(() => _loading = false);
    } catch (e) {
      setState(() {
        _error = 'Could not start checkout: $e';
        _loading = false;
      });
    }
  }

  String _currencyPrefix(String c) {
    switch (c.toUpperCase()) {
      case 'USD': return '\$';
      case 'PKR': return '₨ ';
      case 'EUR': return '€';
      case 'GBP': return '£';
      default:   return '';
    }
  }

  String _fmtDate(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  String _fmtTime(DateTime d) {
    final h = d.hour; final m = d.minute.toString().padLeft(2, '0');
    final ap = h < 12 ? 'AM' : 'PM';
    final hh = (h % 12 == 0) ? 12 : (h % 12);
    return '$hh:$m $ap';
  }

  Future<void> _confirmAndPay() async {
    if (_loading) return;
    if (!_agree) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please accept the terms to continue.')),
      );
      return;
    }

    // Basic card validation (demo only)
    if (_paymentMethod == 'Card') {
      final n = _cardNumber.text.replaceAll(' ', '');
      final exp = _cardExpiry.text;
      final cvc = _cardCvc.text;
      final expOk = RegExp(r'^\d{2}/\d{2}$').hasMatch(exp);
      if (n.length < 12 || !expOk || cvc.length < 3) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enter a valid card, expiry, and CVC.')),
        );
        return;
      }
    }

    setState(() => _loading = true);

    try {
      final bookingId = FirebaseFirestore.instance.collection('bookings').doc().id;
      final slotDate = _fmtDate(_startAt);
      final slotTime = _fmtTime(_startAt);
      final amountCents = _priceMajor * 100;

      final booking = BookingModel(
        id: bookingId,
        therapistId: _therapistId,
        therapistDocId: _therapistDocId,
        therapistName: _therapistName,
        userId: _userId,
        userEmail: _userEmail,
        userName: _userName,
        sessionMinutes: _sessionMinutes,
        price: _priceMajor,
        amountCents: amountCents,
        currency: _currency,
        paymentMethod: _paymentMethod,
        notes: _notes,
        startAt: _startAt,
        slotDate: slotDate,
        slotTime: slotTime,
        status: BookingStatus.scheduled,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      // (Optional) create a payments record
      final paymentId = FirebaseFirestore.instance.collection('payments').doc().id;
      final now = FieldValue.serverTimestamp();
      final masked = (_paymentMethod == 'Card') ? _maskCard(_cardNumber.text) : null;

      await FirebaseFirestore.instance.collection('payments').doc(paymentId).set({
        'id': paymentId,
        'bookingId': bookingId,
        'userId': _userId,
        'therapistId': _therapistId,
        'amountCents': amountCents,
        'currency': _currency,
        'method': _paymentMethod, // Card | Pay later
        'status': _paymentMethod == 'Card' ? 'succeeded' : 'pending', // demo
        'cardMasked': masked,
        'createdAt': now,
        'updatedAt': now,
      });

      // Create booking
      await FirebaseFirestore.instance.collection('bookings').doc(bookingId).set(
        booking.toCreateMap(),
      );

      if (!mounted) return;
      // Go to confirmation
      Navigator.pushReplacementNamed(
        context,
        '/booking-confirmation',
        arguments: {'id': bookingId},
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Payment/booking failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _maskCard(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 4) return '****';
    final last4 = digits.substring(digits.length - 4);
    return '**** **** **** $last4';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (_loading && _userId.isEmpty && _error == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Checkout')),
        body: Center(child: Text(_error!)),
      );
    }

    final priceLabel = '${_currencyPrefix(_currency)}$_priceMajor';

    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Summary
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Session summary',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 10),
                      _summaryRow(Icons.person_rounded, 'Therapist', _therapistName),
                      _summaryRow(Icons.schedule_rounded, 'Duration', '$_sessionMinutes min'),
                      _summaryRow(Icons.event_rounded, 'Date', _fmtDate(_startAt)),
                      _summaryRow(Icons.access_time_rounded, 'Time', _fmtTime(_startAt)),
                      _summaryRow(Icons.attach_money_rounded, 'Price', '$priceLabel'),
                      if (_notes.trim().isNotEmpty)
                        _summaryRow(Icons.note_alt_rounded, 'Notes', _notes.trim()),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Payment method
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Payment', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      RadioListTile<String>(
                        value: 'Card',
                        groupValue: _paymentMethod,
                        onChanged: (v) => setState(() => _paymentMethod = v ?? 'Card'),
                        title: const Text('Credit / Debit Card (demo)'),
                        secondary: const Icon(Icons.credit_card_rounded),
                        contentPadding: EdgeInsets.zero,
                      ),
                      RadioListTile<String>(
                        value: 'Pay later',
                        groupValue: _paymentMethod,
                        onChanged: (v) => setState(() => _paymentMethod = v ?? 'Pay later'),
                        title: const Text('Pay later'),
                        secondary: const Icon(Icons.payments_rounded),
                        contentPadding: EdgeInsets.zero,
                      ),
                      const SizedBox(height: 8),

                      if (_paymentMethod == 'Card') ...[
                        TextFormField(
                          controller: _cardNumber,
                          decoration: const InputDecoration(
                            labelText: 'Card number',
                            hintText: '4242 4242 4242 4242',
                            prefixIcon: Icon(Icons.credit_card_rounded),
                          ),
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d\s]'))],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _cardExpiry,
                                decoration: const InputDecoration(labelText: 'Expiry (MM/YY)'),
                                keyboardType: TextInputType.datetime,
                                inputFormatters: [
                                  FilteringTextInputFormatter.allow(RegExp(r'[\d/]')),
                                  LengthLimitingTextInputFormatter(5),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextFormField(
                                controller: _cardCvc,
                                decoration: const InputDecoration(labelText: 'CVC'),
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(4),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 8),

                      Row(
                        children: [
                          Checkbox(
                            value: _agree,
                            onChanged: (v) => setState(() => _agree = v ?? false),
                          ),
                          Expanded(
                            child: Text(
                              'I agree to the cancellation policy and terms.',
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Pay button
              FilledButton.icon(
                onPressed: _loading ? null : _confirmAndPay,
                icon: _loading
                    ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.lock_rounded),
                label: Text(_paymentMethod == 'Card' ? 'Pay $priceLabel' : 'Confirm booking'),
              ),
              const SizedBox(height: 8),
              Text(
                'You will be able to call your therapist only during the scheduled session time.',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summaryRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Text('$label: ', style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600)),
          Expanded(child: Text(value, textAlign: TextAlign.right)),
        ],
      ),
    );
  }
}
