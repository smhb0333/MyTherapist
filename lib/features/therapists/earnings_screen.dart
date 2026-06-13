// lib/features/therapists/earnings_screen.dart
import 'package:flutter/material.dart';

class EarningsScreen extends StatefulWidget {
  const EarningsScreen({super.key});

  @override
  State<EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends State<EarningsScreen> {
  // Mock monthly earnings for a simple bar chart (Jan..Dec)
  final List<double> _monthly = [320, 540, 610, 720, 680, 890, 910, 980, 860, 740, 690, 800];
  final List<Map<String, dynamic>> _payouts = [
    {'id': 'P-1021', 'date': '2025-08-01', 'amount': 500.0, 'status': 'Paid'},
    {'id': 'P-1033', 'date': '2025-08-15', 'amount': 420.0, 'status': 'Paid'},
    {'id': 'P-1044', 'date': '2025-09-01', 'amount': 300.0, 'status': 'Pending'},
  ];

  double get _thisMonth => 980;
  int get _sessionsThisMonth => 22;
  double get _avgRating => 4.8;

  Future<void> _requestWithdraw() async {
    final controller = TextEditingController(text: '250');
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Request withdrawal'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Amount'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Request')),
        ],
      ),
    );
    if (ok == true) {
      setState(() {
        _payouts.add({
          'id': 'P-${DateTime.now().millisecondsSinceEpoch}',
          'date': DateTime.now().toString().substring(0, 10),
          'amount': double.tryParse(controller.text) ?? 0,
          'status': 'Pending',
        });
      });
      // TODO: send payout request to backend
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Withdrawal requested.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Earnings'),
        actions: [
          FilledButton.icon(
            onPressed: _requestWithdraw,
            icon: const Icon(Icons.wallet_rounded, size: 18),
            label: const Text('Withdraw'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          // KPI cards
          Row(
            children: [
              _KpiCard(title: 'This month', value: '\$${_thisMonth.toStringAsFixed(0)}', icon: Icons.attach_money_rounded),
              const SizedBox(width: 12),
              _KpiCard(title: 'Sessions', value: '$_sessionsThisMonth', icon: Icons.event_available_rounded),
              const SizedBox(width: 12),
              _KpiCard(title: 'Rating', value: _avgRating.toStringAsFixed(1), icon: Icons.star_rounded),
            ],
          ),
          const SizedBox(height: 16),
          // Simple bar chart
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              child: SizedBox(
                height: 160,
                child: CustomPaint(
                  painter: _BarChartPainter(_monthly, scheme.primary),
                  child: Container(),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Payouts', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          if (_payouts.isEmpty)
            const Center(child: Padding(padding: EdgeInsets.all(16.0), child: Text('No payouts yet.')))
          else
            ..._payouts.map((p) => Card(
              child: ListTile(
                leading: const Icon(Icons.receipt_long_rounded),
                title: Text('${p['id']} • \$${(p['amount'] as num).toStringAsFixed(2)}'),
                subtitle: Text(p['date']),
                trailing: Chip(
                  label: Text(p['status']),
                  backgroundColor: p['status'] == 'Paid'
                      ? scheme.primaryContainer
                      : scheme.tertiaryContainer,
                ),
              ),
            )),
        ],
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;

  const _KpiCard({required this.title, required this.value, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
          child: Row(
            children: [
              Icon(icon),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.labelMedium),
                    const SizedBox(height: 4),
                    Text(value, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BarChartPainter extends CustomPainter {
  final List<double> values;
  final Color color;
  _BarChartPainter(this.values, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final maxVal = (values.isEmpty) ? 1.0 : values.reduce((a, b) => a > b ? a : b);
    final barWidth = size.width / (values.length * 1.5);
    final paint = Paint()..color = color.withOpacity(0.85);

    for (var i = 0; i < values.length; i++) {
      final h = (values[i] / maxVal) * (size.height * 0.9);
      final left = (i * barWidth * 1.5) + 8;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, size.height - h, barWidth, h),
        const Radius.circular(6),
      );
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BarChartPainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.color != color;
}
