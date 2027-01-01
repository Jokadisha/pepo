part of '../../main.dart';

BoxDecoration paper(double radius) => BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(radius),
  boxShadow: const [
    BoxShadow(color: Color(0x20000000), blurRadius: 20, offset: Offset(0, 6)),
  ],
);

class BookingField extends StatelessWidget {
  final String label, value;
  final IconData? icon;
  final bool muted;
  final Widget? trailing;
  final VoidCallback? tap;
  const BookingField(
    this.label,
    this.value,
    this.tap, {
    this.icon,
    this.muted = false,
    this.trailing,
    super.key,
  });
  @override
  Widget build(BuildContext context) => Semantics(
    button: tap != null,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: tap,
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            labelStyle: const TextStyle(fontSize: 16, color: Colors.black54),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 16,
            ),
            suffixIcon: trailing,
          ),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: Colors.black54),
                const SizedBox(width: 7),
              ],
              Expanded(
                child: Text(
                  value,
                  style: TextStyle(
                    fontSize: 13,
                    color: muted ? Colors.black45 : Colors.black,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class Offers extends StatelessWidget {
  final List<Json> news;
  const Offers(this.news, {super.key});
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final item
          in news.isEmpty
              ? [
                  {
                    'title': 'Programme de fidélité',
                    'note':
                        'Gagnez des points et utilisez-les sur vos prochaines réservations.',
                  },
                ]
              : news)
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: paper(12),
          child: Row(
            children: [
              const SizedBox(
                width: 82,
                child: Icon(
                  Icons.local_offer_rounded,
                  size: 38,
                  color: mpepoOrange,
                ),
              ),
              Expanded(
                child: Container(
                  decoration: paper(12),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item['title']!,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                        ),
                      ),
                      Text(
                        item['note']!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

class TravelDate extends StatefulWidget {
  final DateTime min, max;
  final DateTime? initial, back;
  final bool returning;
  final String departure;
  const TravelDate(
    this.min,
    this.max,
    this.initial,
    this.returning,
    this.departure,
    this.back, {
    super.key,
  });
  @override
  State<TravelDate> createState() => _TravelDateState();
}

class _TravelDateState extends State<TravelDate> {
  late DateTime choice = widget.initial ?? widget.min;
  final selectedMonth = GlobalKey();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = selectedMonth.currentContext;
      if (c != null) Scrollable.ensureVisible(c);
    });
  }

  Widget month(DateTime first) {
    final offset = first.weekday - 1;
    final days = DateUtils.getDaysInMonth(first.year, first.month);
    return Column(
      key: DateUtils.isSameMonth(first, widget.initial ?? widget.min)
          ? selectedMonth
          : null,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 0, 10),
            child: Text(
              MaterialLocalizations.of(context).formatMonthYear(first),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
            ),
          ),
        ),
        for (int i = 0; i < offset + days; i += 7)
          Row(
            children: [
              for (int j = 0; j < 7; j++)
                Expanded(
                  child: day(
                    DateTime(first.year, first.month, 1 + i + j - offset),
                    first.month,
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget day(DateTime d, int month) {
    final enabled =
        d.month == month && !d.isBefore(widget.min) && !d.isAfter(widget.max);
    final selected = enabled && DateUtils.isSameDay(d, choice);
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: enabled ? () => setState(() => choice = d) : null,
        child: Container(
          alignment: Alignment.center,
          constraints: const BoxConstraints(minHeight: 40),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: selected ? mpepoOrange : null,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              d.day.toString().padLeft(2, '0'),
              semanticsLabel: MaterialLocalizations.of(
                context,
              ).formatFullDate(d),
              style: TextStyle(
                color: selected
                    ? Colors.white
                    : enabled
                    ? Colors.black87
                    : Colors.black26,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.returning ? 'Date de retour' : 'Date de départ'),
    ),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Expanded(
                  child: BookingField(
                    'Départ',
                    dateText(widget.returning ? widget.departure : iso(choice)),
                    null,
                    icon: Icons.schedule,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: BookingField(
                    'Retour',
                    widget.returning
                        ? dateText(iso(choice))
                        : widget.back?.isAfter(choice) == true
                        ? dateText(iso(widget.back!))
                        : '—',
                    null,
                    icon: Icons.schedule,
                  ),
                ),
              ],
            ),
          ),
          Container(
            color: const Color(0xffeeeeee),
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                for (final name in [
                  'Lun',
                  'Mar',
                  'Mer',
                  'Jeu',
                  'Ven',
                  'Sam',
                  'Dim',
                ])
                  Expanded(child: Center(child: Text(name))),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  for (
                    var m = DateTime(widget.min.year, widget.min.month);
                    !m.isAfter(widget.max);
                    m = DateTime(m.year, m.month + 1)
                  )
                    month(m),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: action('Sélectionner', () => Navigator.pop(context, choice)),
          ),
        ],
      ),
    ),
  );
}
