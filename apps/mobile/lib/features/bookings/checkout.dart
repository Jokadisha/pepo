part of '../../main.dart';

class Checkout extends StatefulWidget {
  final Json trip, offer;
  const Checkout(this.trip, this.offer, {super.key});
  @override
  State<Checkout> createState() => _CheckoutState();
}

class _CheckoutState extends State<Checkout> {
  final form = GlobalKey<FormState>();
  late final people = List<Json>.generate(countPeople(widget.trip), (_) => {});
  final contact = <String, dynamic>{};
  final name = RegExp(r"^[A-Za-z]+(?:[ '-][A-Za-z]+)*$");

  Widget field(
    Json target,
    String key,
    String label,
    RegExp pattern,
    String hint, {
    TextInputType type = TextInputType.name,
    int length = 50,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextFormField(
      decoration: InputDecoration(
        prefixIcon: Icon(switch (key) {
          'phone' => Icons.phone_outlined,
          'prefix' => Icons.public,
          'email' => Icons.mail_outline,
          _ => Icons.badge_outlined,
        }),
        labelText: label,
        errorMaxLines: 2,
        prefixText: key == 'prefix' ? '+' : null,
        counterText: '',
      ),
      textInputAction: TextInputAction.next,
      keyboardType: type,
      autocorrect: false,
      enableSuggestions: false,
      maxLength: length,
      validator: (v) => pattern.hasMatch(v?.trim() ?? '') ? null : hint,
      onSaved: (v) => target[key] = v!.trim(),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Informations passagers')),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              title(routeName(widget.trip)),
              Text(detail(widget.trip)),
              const Text(
                'Préproduction Travelport · Saisissez uniquement des données autorisées pour les essais.',
              ),
              for (final (i, person) in people.indexed)
                panel([
                  title('Passager ${i + 1}'),
                  field(
                    person,
                    'given',
                    'Prénoms',
                    name,
                    'Prénoms requis en lettres latines sans accents',
                  ),
                  field(
                    person,
                    'surname',
                    'Nom de famille',
                    name,
                    'Nom requis en lettres latines sans accents',
                  ),
                ]),
              title('Contact pour la réservation'),
              field(
                contact,
                'email',
                'Adresse e-mail',
                RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$'),
                'Vérifiez votre adresse e-mail',
                type: TextInputType.emailAddress,
                length: 150,
              ),
              field(
                contact,
                'prefix',
                'Indicatif pays',
                RegExp(r'^[1-9][0-9]{0,2}$'),
                '1 à 3 chiffres sans le signe +',
                type: TextInputType.phone,
                length: 3,
              ),
              field(
                contact,
                'phone',
                'Téléphone sans indicatif',
                RegExp(r'^[0-9]{6,12}$'),
                '6 à 12 chiffres sans espaces',
                type: TextInputType.phone,
                length: 12,
              ),
              action('Vérifier le prix', () {
                if (!form.currentState!.validate()) {
                  note(context, 'Vérifiez les champs indiqués.');
                  return;
                }
                form.currentState!.save();
                go(
                  context,
                  PpReview(widget.trip, widget.offer, {
                    ...contact,
                    'passengers': people,
                  }),
                );
              }),
            ],
          ),
        ),
      ),
    ),
  );
}
