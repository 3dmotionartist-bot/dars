import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/backend.dart';
import '../../data/mock_data.dart';
import '../../data/models.dart';
import '../../l10n.dart';
import '../../services/reminder_plan.dart';
import '../../state/app_state.dart';
import '../../state/tutor_lookup.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../shared/chat_screen.dart';
import '../shared/transfer_screens.dart';

/// Booking wizard: type (single / package) → time → summary → payment → success.
class BookingScreen extends StatefulWidget {
  final Tutor tutor;
  final double hourPrice;
  /// The subject to book ("Book again" passes the lesson's subject); default: the tutor's first subject.
  final String? subjectId;
  final bool trial; // Round H4: the 20-minute trial lesson at the tutor's trial price
  const BookingScreen({super.key, required this.tutor, required this.hourPrice, this.subjectId, this.trial = false});
  @override
  State<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends State<BookingScreen> {
  int _step = 0;
  bool _package = false;
  int _hours = 8;
  int _minutes = 60;
  int _day = 0;
  DateTime? _slot; // chosen lesson start (my local time)
  TutorSchedule? _schedule; // the tutor's working hours + booked times (null while loading)
  bool _online = true;
  String? _childId; // Round E3: a parent books for one of his child profiles (null = for me)
  bool _useBalance = true;
  String? _method; // transfer method (pay-to key) when credit does not cover the booking
  bool _terms = true;
  bool _processing = false;
  double? _sentBalanceUsed; // Night session 24 Dec (6): the credit used, kept from the moment Book is pressed
  String? _bookError; // Round I1c: why the last press was refused, shown above the button
  final _notes = TextEditingController();

  // The price the server will charge (per 60 minutes at my level + real package discounts).
  ({double hourly, Map<int, int> discounts})? _quote;
  // Server quote first; otherwise the price passed in, re-based on the freshly loaded tutor.
  double get _hourly =>
      _childHourly() ??
      _quote?.hourly ?? (widget.tutor.pricePerHour > 0 ? widget.hourPrice / widget.tutor.pricePerHour * _t.pricePerHour : widget.hourPrice);

  // Build 107 (13, T.4): a parent booking for a child pays the child's level price (as the server charges:
  // the child's level, else the parent's, else secondary). It showed the parent's level price (3,900 for 2,000).
  Map<String, double>? _levelPrices;
  double? _childHourly() {
    final id = _childId;
    if (id == null || _package || _trial) return null;
    final prices = _levelPrices;
    if (prices == null) return null;
    final app = context.read<AppState>();
    final child = app.childProfiles.where((c) => '${c['id']}' == id).firstOrNull;
    return prices[childBookingLevel(child?['level_id'], app.bookingLevel)];
  }
  int _discount(AppState app, int hours) => _quote?.discounts[hours] ?? app.discountFor(_t, hours);

  // The live app loads the tutor again here (Stage 3 B3): the screen may have been opened from a
  // lesson, package or chat whose tutor is only a placeholder. Nothing is priced or booked from that.
  late Tutor _t = widget.tutor;
  late bool _loadingTutor = context.read<AppState>().live;
  bool _unavailable = false;

  String? _pickedSubject; // chosen on the time step when the tutor teaches several subjects
  String get _subjectId => _pickedSubject ?? bookingSubject(widget.subjectId, _t.subjectIds);
  static double _r2(num v) => (v * 100).round() / 100;
  /// Same rule as the server: hourly price × minutes / 60, rounded to cents.
  bool get _trial => widget.trial && widget.tutor.trialPrice != null;
  double _lessonPrice(int minutes) => _trial ? (widget.tutor.trialPrice ?? 0) : _r2(_hourly * minutes / 60);

  @override
  void initState() {
    super.initState();
    if (widget.trial) _minutes = 20;
    final app = context.read<AppState>();
    app.refreshWallet(); // Round I1b finding 2: a balance added while the app was open was not used
    if (_loadingTutor) {
      app.tutorDetails(widget.tutor.id).then((t) {
        if (!mounted) return;
        setState(() {
          _loadingTutor = false;
          if (t != null) {
            _t = t;
          } else if (widget.tutor.stub) {
            _unavailable = true; // no longer in the tutor list: cannot be booked
          }
        });
      });
    }
    app.loadInvite(); // Feature 4 (20 Dec): a friend's invite discount on the first lesson
    app.priceQuote(widget.tutor).then((q) {
      if (mounted && q != null) setState(() => _quote = q);
    });
    if (app.role == UserRole.parent && app.childProfiles.isNotEmpty) {
      app.tutorPrices(widget.tutor).then((p) {
        if (mounted && p != null) setState(() => _levelPrices = p);
      });
    }
    app.scheduleFor(widget.tutor).then((s) {
      if (!mounted) return;
      setState(() {
        _schedule = s;
        // Start on the first day that has free times.
        for (var i = 0; i < 14; i++) {
          if (_timesFor(i).any((t) => !t.taken)) {
            _day = i;
            break;
          }
        }
      });
    });
  }

  int get _lessonMinutes => _package ? 60 : (_trial ? 20 : _minutes);

  /// Start times on day [i] (from today), in my local time, with whether each one is already taken.
  List<({DateTime time, bool taken})> _timesFor(int i) {
    final s = _schedule;
    final out = freeStartsOn(s, _dayDate(i), _lessonMinutes);
    final live = context.read<AppState>().live;
    if (live && s != null && s.periods.isEmpty) return const []; // Round F: no working hours saved = not bookable yet
    if (live) return out;
    return [for (final x in out) (time: x.time, taken: x.taken || (i * 3 + x.time.hour) % 5 == 0)]; // demo: some taken
  }

  List<String> get _steps => _package ? ['step_type', 'step_summary', 'step_pay'] : ['step_type', 'step_time', 'step_summary', 'step_pay'];
  String get _current => _steps[_step];

  DateTime _dayDate(int i) {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + i);
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final t = _t;
    if (_loadingTutor && t.stub) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (_unavailable) {
      return Scaffold(
        appBar: AppBar(),
        body: EmptyState(
          icon: Icons.person_off_outlined,
          title: context.isAr ? 'هذا المدرس غير متاح للحجز الآن' : 'This tutor is not taking bookings now',
          body: context.isAr ? 'ابحث عن مدرس آخر في قائمة المدرسين.' : 'Find another tutor in the tutor list.',
        ),
      );
    }
    final discount = _package ? _discount(app, _hours) : 0;
    final original = _package ? _r2(_hourly * _hours) : _lessonPrice(_minutes);
    // Feature 4 (20 Dec): the invite discount on the first single lesson (the server takes off the same amount).
    final inviteOff = _package ? 0.0 : app.inviteDiscountFor(original);
    final subtotal = _package ? _r2(_hourly * _hours * (100 - discount) / 100) : original - inviteOff;
    // Night session 24 Dec (6): once Book is pressed the amounts stay as they were. The booking takes the credit from
    // the wallet before the success screen covers this one, and the smaller balance made "X still due" show
    // under "Booking request sent" for a lesson paid in full from credit.
    final balanceUsed = _sentBalanceUsed ?? (_useBalance ? (app.walletBalance < subtotal ? app.walletBalance : subtotal) : 0.0);
    final total = subtotal - balanceUsed;

    final methods = transferMethodKeys.where((k) => (app.payTo[k] ?? '').isNotEmpty).toList();
    final ar = context.isAr;
    // Batch 3-fix2: kept to the millionth of a dollar like the wallet (cents made 3,550 pounds show as 3,551).
    final dueNow = (total * 1e6).round() / 1e6;
    bool canNext = true;
    if (_current == 'step_time') canNext = _slot != null;
    if (_t.stub) canNext = false; // never booked from a placeholder
    if (_current == 'step_pay') canNext = _terms && !_processing && (dueNow <= 0 || methods.isEmpty || !app.live || _method != null);

    Widget body;
    switch (_current) {
      case 'step_type':
        body = _trial
            ? Column(children: [
                ChoiceTile(
                  key: const Key('trial-tile'),
                  title: ar ? 'درس تجريبي' : 'Trial lesson',
                  subtitle: '${ar ? '20 دقيقة · مرة واحدة مع هذا المدرس' : '20 minutes · once with this tutor'} · ${money(_lessonPrice(20))}',
                  icon: Icons.emoji_objects_rounded,
                  color: AppColors.accent,
                  selected: true,
                  onTap: () {},
                ),
              ])
            : Column(children: [
          ChoiceTile(
            title: context.tr('single_lesson'),
            subtitle: context.tr('single_lesson_d'),
            icon: Icons.event_available_rounded,
            color: AppColors.info,
            selected: !_package,
            onTap: () => setState(() => _package = false),
          ),
          const SizedBox(height: 10),
          if (t.hasPackages)
            ChoiceTile(
              title: context.tr('package'),
              subtitle: '${context.tr('package_d')} ${t.maxDiscount}%',
              icon: Icons.card_giftcard_rounded,
              color: AppColors.accent,
              selected: _package,
              onTap: () => setState(() => _package = true),
            ),
          const SizedBox(height: 20),
          if (_package) ...[
            // Build 83: a package is for one subject; it was always booked for the tutor's first subject.
            if (_t.subjectIds.length > 1) ...[
              _subjectChips(context, key: const Key('package-subject')),
              const SizedBox(height: 18),
            ],
            _label(context.tr('choose_hours')),
            Row(children: [
              for (final h in [4, 8, 12, 20])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: bookingOption(
                      selected: _hours == h,
                      onTap: () => setState(() => _hours = h),
                      top: '$h',
                      bottom: '-${_discount(app, h)}%',
                    ),
                  ),
                ),
            ]),
          ] else ...[
            // Build 107 (13, T.4): "lesson for" comes first, so every price below is the one charged: the child's level.
            if (app.role == UserRole.parent && app.childProfiles.isNotEmpty && !_trial) ...[
              _label(context.tr('lesson_for')),
              Wrap(spacing: 8, runSpacing: 8, children: [
                ChoiceChip(key: const Key('for-me'), label: Text(context.tr('for_me')), selected: _childId == null, onSelected: (_) => setState(() => _childId = null)),
                for (final c in app.childProfiles)
                  ChoiceChip(
                    key: Key('for-child-${c['id']}'),
                    label: Text('${c['name']}'),
                    selected: _childId == '${c['id']}',
                    onSelected: (_) => setState(() => _childId = '${c['id']}'),
                  ),
              ]),
              const SizedBox(height: 18),
            ],
            _label(context.tr('duration')),
            Row(children: [
              for (final m in [30, 60, 90])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: bookingOption(
                      selected: _minutes == m,
                      onTap: () => setState(() => _minutes = m),
                      top: '$m ${context.tr('min')}',
                      bottom: money(_lessonPrice(m)),
                    ),
                  ),
                ),
            ]),
          ],
        ]);
        break;

      case 'step_time':
        body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label(context.tr('date')),
          SizedBox(
            height: 78,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: 14,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final d = _dayDate(i);
                final sel = _day == i;
                final dayOff = _schedule != null && _schedule!.periods.isNotEmpty && !_timesFor(i).any((x) => !x.taken);
                const keys = ['day_mon', 'day_tue', 'day_wed', 'day_thu', 'day_fri', 'day_sat', 'day_sun'];
                return InkWell(
                  onTap: () => setState(() {
                    _day = i;
                    _slot = null;
                  }),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    width: 64,
                    foregroundDecoration: dayOff && !sel ? BoxDecoration(color: Colors.white.withOpacity(0.55), borderRadius: BorderRadius.circular(16)) : null,
                    decoration: BoxDecoration(
                      color: sel ? AppColors.primary : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: sel ? AppColors.primary : AppColors.line),
                    ),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(i == 0 ? context.tr('today') : context.tr(keys[d.weekday - 1]),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: sel ? Colors.white : AppColors.text3)),
                      Text('${d.day}', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: sel ? Colors.white : AppColors.ink)),
                    ]),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 18),
          if (_t.subjectIds.length > 1) ...[
            // Round F: the student picks the subject when the tutor teaches several
            _subjectChips(context),
            const SizedBox(height: 18),
          ],
          _label(context.tr('time')),
          if (_schedule == null)
            const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)))
          else if (_timesFor(_day).isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                  _schedule!.periods.isEmpty && app.live
                      ? (context.isAr ? 'هذا المدرس لم يحدد ساعات عمله بعد، لذلك لا يمكن الحجز معه الآن.' : 'This tutor has not set working hours yet, so lessons cannot be booked now.')
                      : context.tr('no_times_day'),
                  style: const TextStyle(color: AppColors.text3, fontWeight: FontWeight.w700)),
            )
          else
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final x in _timesFor(_day))
              Builder(builder: (_) {
                final taken = x.taken;
                final sel = _slot == x.time;
                return ChoiceChip(
                  label: Text(timeOf(context, x.time)),
                  selected: sel,
                  showCheckmark: false,
                  selectedColor: AppColors.primary,
                  disabledColor: AppColors.surface,
                  backgroundColor: Colors.white,
                  side: BorderSide(color: sel ? AppColors.primary : AppColors.line),
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: sel ? Colors.white : (taken ? AppColors.text3 : AppColors.ink),
                    decoration: taken ? TextDecoration.lineThrough : null,
                  ),
                  onSelected: taken ? null : (_) => setState(() => _slot = x.time),
                );
              }),
          ]),
          const SizedBox(height: 6),
          Text(context.tr('tz_note'), style: const TextStyle(color: AppColors.text3, fontSize: 12.5)),
          const SizedBox(height: 18),
          _label(context.tr('lesson_mode')),
          Row(children: [
            Expanded(child: ChoiceTile(title: context.tr('online'), icon: Icons.videocam_rounded, selected: _online, onTap: () => setState(() => _online = true))),
            const SizedBox(width: 8),
            Expanded(
              child: Opacity(
                opacity: t.teachesInPerson ? 1 : 0.4,
                child: ChoiceTile(title: context.tr('in_person'), icon: Icons.home_work_rounded, selected: !_online, onTap: () {
                  if (t.teachesInPerson) setState(() => _online = false);
                }),
              ),
            ),
          ]),
          const SizedBox(height: 18),
          TextField(controller: _notes, maxLines: 3, decoration: InputDecoration(hintText: context.tr('notes_opt'))),
        ]);
        break;

      case 'step_summary':
        final start = _slot;
        body = Column(children: [
          AppCard(
            child: Row(children: [
              Avatar(name: t.name, color: t.color, photo: t.photoUrl, size: 52),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  VerifiedName(t.name.of(context)),
                  Text(MockData.subject(_subjectId).name.of(context), style: const TextStyle(color: AppColors.text2)),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(children: [
              if (_package) ...[
                _line(context.tr('package'), '$_hours ${context.tr('hours')}'),
                _line(context.tr('package_price'), money(original)),
                _line(context.tr('discount'), '-$discount% · -${moneyApprox(original - subtotal)}', color: AppColors.success),
              ] else ...[
                if (start != null) _line(context.tr('date'), '${dayOf(context, start)} · ${timeOf(context, start)}'),
                _line(context.tr('duration'), '$_minutes ${context.tr('min')}'),
                _line(context.tr('lesson_mode'), _online ? context.tr('online') : context.tr('in_person')),
                _line(context.tr('lesson_price'), money(original)),
                if (inviteOff > 0)
                  _line(context.isAr ? 'خصم الدعوة (الدرس الأول)' : 'Invite discount (first lesson)', '-${moneyApprox(inviteOff)}',
                      color: AppColors.success),
              ],
              const Divider(height: 24),
              Row(children: [
                const Icon(Icons.account_balance_wallet_outlined, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(child: Text('${context.tr('use_balance')}: ${moneyApprox(app.walletBalance)}', style: const TextStyle(fontWeight: FontWeight.w600))),
                Switch(value: _useBalance, activeColor: AppColors.primary, onChanged: app.walletBalance > 0 ? (v) => setState(() => _useBalance = v) : null),
              ]),
              const Divider(height: 24),
              // Launch fixes (test 1c: «الإجمالي» showed 0 when the balance paid): the price, what the balance
              // pays and what is left to pay.
              BookingTotals(total: subtotal, fromBalance: balanceUsed),
            ]),
          ),
          const SizedBox(height: 12),
          AppCard(
            color: AppColors.accentSoft,
            borderColor: AppColors.accentSoft,
            child: Row(children: [
              const Icon(Icons.workspace_premium_rounded, color: AppColors.accent),
              const SizedBox(width: 10),
              Expanded(child: Text(context.tr('guarantee_b'), style: const TextStyle(fontSize: 13.5))),
            ]),
          ),
        ]);
        break;

      default: // step_pay
        body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (dueNow <= 0)
            AppCard(
              color: AppColors.successSoft,
              borderColor: AppColors.successSoft,
              child: Row(children: [
                const Icon(Icons.verified_rounded, color: AppColors.success),
                const SizedBox(width: 10),
                Expanded(
                  // Build 83: a package is active at once; it never waits for the tutor to accept.
                  child: Text(bookingPaidText(ar, instant: _package || _t.instantBooking),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ]),
            )
          else ...[
            AppCard(
              color: AppColors.accentSoft,
              borderColor: AppColors.accentSoft,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  balanceUsed > 0
                      ? (ar ? 'رصيدك يغطي ${money(_r2(balanceUsed))}. المتبقي ${money(dueNow)}.' : 'Your credit covers ${money(_r2(balanceUsed))}. ${money(dueNow)} is still due.')
                      : (ar ? 'المبلغ المطلوب ${money(dueNow)}.' : '${money(dueNow)} to pay.'),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(bookingTopUpText(ar, instant: _package || _t.instantBooking),
                    style: const TextStyle(color: AppColors.text2, fontSize: 13.5)),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TopUpScreen(suggested: dueNow))),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(ar ? 'شحن الرصيد' : 'Add credit'),
                ),
              ]),
            ),
            const SizedBox(height: 18),
            _label(ar ? 'أو ادفع هذا الحجز بالتحويل' : 'Or pay this booking by transfer'),
            if (methods.isNotEmpty)
              TransferMethodTiles(accounts: app.payTo, selected: _method, onSelect: (k) => setState(() => _method = k))
            else
              AppCard(
                color: AppColors.infoSoft,
                borderColor: AppColors.infoSoft,
                child: Text(
                  ar
                      ? 'الدفع بالتحويل قيد التجهيز. سيُحجز موعدك لمدة ${app.unpaidHoldHours} ساعات ويتواصل معك فريق درس لإتمام الدفع.'
                      : 'Paying by transfer is being set up. Your time is held for ${app.unpaidHoldHours} hours and the Dars team will contact you to complete payment.',
                  style: const TextStyle(fontSize: 13.5, height: 1.5),
                ),
              ),
            if (methods.isNotEmpty && app.live) ...[
              const SizedBox(height: 6),
              Text(
                ar
                    ? 'بعد الحجز ستظهر لك بيانات الحساب ورقم مرجع، ثم ارفع صورة الإيصال خلال ${app.unpaidHoldHours} ساعات، وإلا يُلغى الحجز ويُفرَغ الموعد.'
                    : 'After booking you will see the account and a reference. Upload the receipt within ${app.unpaidHoldHours} hours, or the booking is released.',
                style: const TextStyle(color: AppColors.text2, fontSize: 13, height: 1.5),
              ),
            ],
          ],
          const SizedBox(height: 10),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            activeColor: AppColors.primary,
            value: _terms,
            onChanged: (v) => setState(() => _terms = v ?? false),
            title: Text(context.tr('accept_terms'), style: const TextStyle(fontSize: 14)),
          ),
        ]);
    }

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: AppColors.surface,
        title: Text(context.tr('booking'), style: const TextStyle(fontWeight: FontWeight.w800)),
        leading: IconButton(icon: const BackButtonIcon(), onPressed: () {
          if (_step > 0) {
            setState(() => _step--);
          } else {
            Navigator.pop(context);
          }
        }),
      ),
      body: MaxWidth(
        max: 640,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), children: [
          Row(children: [
            for (int i = 0; i < _steps.length; i++)
              Expanded(
                child: Column(children: [
                  Container(
                    height: 5,
                    margin: const EdgeInsetsDirectional.only(end: 6),
                    decoration: BoxDecoration(color: i <= _step ? AppColors.primary : AppColors.line, borderRadius: BorderRadius.circular(4)),
                  ),
                  const SizedBox(height: 6),
                  Text(context.tr(_steps[i]), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: i <= _step ? AppColors.primary : AppColors.text3)),
                ]),
              ),
          ]),
          const SizedBox(height: 20),
          body,
        ]),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: AppColors.line))),
          child: MaxWidth(
            max: 640,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
            // Round I1c: a refused booking keeps its reason on screen (the 3 Dec test only saw the button reset)
            if (_bookError != null)
              Container(
                key: const Key('bookError'),
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFFFDECEC), borderRadius: BorderRadius.circular(10)),
                child: Text(_bookError!, style: const TextStyle(color: Color(0xFFB42318), fontWeight: FontWeight.w700)),
              ),
            Row(children: [
              // Test 1d: the bar shows what is left to pay (after the balance), so it is labelled «المتبقي للدفع».
              BookingBarAmount(total: subtotal, fromBalance: balanceUsed),
              const SizedBox(width: 16),
              Expanded(
                child: ElevatedButton(
                  onPressed: !canNext
                      ? null
                      : () async {
                          if (_current != 'step_pay') {
                            setState(() => _step++);
                            return;
                          }
                          setState(() {
                            _processing = true;
                            _bookError = null;
                            _sentBalanceUsed = balanceUsed;
                          });
                          if (!app.live) await Future.delayed(const Duration(milliseconds: 1600));
                          if (!mounted) return;
                          final start = _slot ?? _dayDate(1).add(const Duration(hours: 18));
                          try {
                            await app.book(
                              tutor: t,
                              isPackage: _package,
                              hours: _hours,
                              minutes: _trial ? 20 : _minutes,
                              start: start,
                              online: _online,
                              total: total,
                              balanceUsed: balanceUsed,
                              useBalance: _useBalance,
                              subject: MockData.subject(_subjectId).name,
                              subjectId: _subjectId,
                              method: _method ?? 'bank',
                              notes: _notes.text,
                              childId: _package || _trial ? null : _childId,
                              trial: _trial,
                            );
                          } catch (e) {
                            final why = Backend.errorText(e);
                            if (mounted) {
                              setState(() {
                                _processing = false;
                                _bookError = why;
                                _sentBalanceUsed = null;
                              });
                            }
                            app.say(why, bad: true);
                            return;
                          }
                          if (!mounted) return;
                          // Something left to pay by transfer: go straight to the account, reference and receipt screen.
                          final payId = app.lastPaymentId;
                          final m = _method;
                          if (app.live && app.lastAmountDue > 0 && payId != null && m != null) {
                            final info = await app.transferFor(payId, m);
                            if (!mounted) return;
                            if (info != null) {
                              Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => TransferScreen(info: info)));
                              return;
                            }
                          }
                          Navigator.pushReplacement(
                            context,
                            MaterialPageRoute(
                                builder: (_) => BookingSuccessScreen(
                                      tutor: t,
                                      isPackage: _package,
                                      awaitingPayment: app.lastAmountDue > 0,
                                      start: start,
                                      minutes: _trial ? 20 : _minutes,
                                      subject: MockData.subject(_subjectId).name,
                                    )),
                          );
                        },
                  child: _processing
                      ? Row(mainAxisSize: MainAxisSize.min, children: [
                          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)),
                          const SizedBox(width: 10),
                          Text(context.tr('paying')),
                        ])
                      : Text(_current != 'step_pay'
                          ? context.tr('next')
                          : (dueNow <= 0 || !app.live ? (ar ? 'تأكيد الحجز' : 'Confirm booking') : (ar ? 'احجز وادفع بالتحويل' : 'Book & pay by transfer'))),
                ),
              ),
            ]),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _subjectChips(BuildContext context, {Key? key}) => Column(key: key, crossAxisAlignment: CrossAxisAlignment.start, children: [
        _label(context.isAr ? 'المادة' : 'Subject'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final id in _t.subjectIds)
            ChoiceChip(
              key: Key('subject-$id'),
              label: Text(MockData.subject(id).name.of(context)),
              selected: _subjectId == id,
              showCheckmark: false,
              selectedColor: AppColors.primarySoft,
              onSelected: (_) => setState(() => _pickedSubject = id),
            ),
        ]),
      ]);

  Widget _label(String s) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(s, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)));

  Widget _line(String k, String v, {bool bold = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Text(k, style: TextStyle(color: bold ? AppColors.ink : AppColors.text2, fontWeight: bold ? FontWeight.w800 : FontWeight.w500, fontSize: bold ? 17 : 14.5)),
          const Spacer(),
          Text(v, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w700, fontSize: bold ? 19 : 14.5, color: color)),
        ]),
      );
}

class BookingSuccessScreen extends StatelessWidget {
  final Tutor tutor;
  final bool isPackage;
  final bool awaitingPayment;
  // Batch 4 (6.1): the booked lesson, for the countdown and "Add to calendar" (null: a package, or unknown).
  final DateTime? start;
  final int minutes;
  final L? subject;
  const BookingSuccessScreen({
    super.key,
    required this.tutor,
    required this.isPackage,
    this.awaitingPayment = false,
    this.start,
    this.minutes = 60,
    this.subject,
  });
  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final st = start;
    final booked = !awaitingPayment && !isPackage && st != null;
    // Session 1 (2): this tutor accepts each booking first; the lesson is not confirmed yet.
    final request = !awaitingPayment && !isPackage && !tutor.instantBooking;
    final ar = context.isAr;
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: MaxWidth(
          max: 480,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              const Spacer(),
              Container(
                width: 110,
                height: 110,
                decoration: BoxDecoration(color: awaitingPayment ? AppColors.accentSoft : AppColors.successSoft, shape: BoxShape.circle),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.3, end: 1),
                  duration: const Duration(milliseconds: 450),
                  curve: Curves.elasticOut,
                  builder: (_, v, child) => Transform.scale(scale: v, child: child),
                  child: Icon(awaitingPayment ? Icons.hourglass_top_rounded : Icons.check_rounded, color: awaitingPayment ? AppColors.accent : AppColors.success, size: 64),
                ),
              ),
              const SizedBox(height: 22),
              Text(request ? (ar ? 'تم إرسال طلب الحجز' : 'Booking request sent') : context.tr(awaitingPayment ? 'reserved_t' : 'success_t'),
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text(
                  request
                      ? (ar
                          ? 'سنخبرك عندما يقبل المعلّم. المبلغ محجوز من رصيدك ويعود كاملاً إذا رفض أو لم يردّ.'
                          : "We'll tell you when the tutor accepts. The amount is held from your credit and comes back in full if they decline or don't answer.")
                      : context.tr(awaitingPayment ? 'reserved_b' : 'success_b'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.text2, height: 1.6)),
              if (booked) ...[
                const SizedBox(height: 16),
                BookedCountdown(start: st),
                const SizedBox(height: 8),
                TextButton.icon(
                  key: const Key('add-to-calendar'),
                  icon: const Icon(Icons.event_available_rounded),
                  label: Text(context.isAr ? 'إضافة للتقويم' : 'Add to calendar'),
                  onPressed: () {
                    final ar = context.isAr;
                    final subj = subject == null ? '' : (ar ? subject!.ar : subject!.en);
                    launchUrl(
                      calendarLink(
                        title: ar ? 'درس $subj مع ${tutor.name.ar}' : '$subj lesson with ${tutor.name.en}',
                        start: st,
                        minutes: minutes,
                        details: ar ? 'افتح تطبيق درس للدخول إلى الدرس.' : 'Open the Dars app to join the lesson.',
                      ),
                      mode: LaunchMode.externalApplication,
                      webOnlyWindowName: '_blank',
                    );
                  },
                ),
              ],
              const Spacer(),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    final c = app.conversationFor(tutor);
                    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ChatScreen(conversation: c)));
                  },
                  icon: const Icon(Icons.chat_rounded),
                  label: Text(context.tr('chat_tutor')),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () {
                    app.goTab(3);
                    Navigator.of(context).popUntil((r) => r.isFirst);
                  },
                  child: Text(context.tr('go_lessons')),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The lesson start times on [day] (my local time) inside the tutor's working hours, each with whether it is
/// already taken (booked, or less than 30 minutes away). Used by booking and by booking from a package.
/// Batch 6 (12.2): every hour, half hour or quarter hour, as the tutor chose ([TutorSchedule.startStep]).
/// No schedule loaded (demo) → a few default hours.
List<({DateTime time, bool taken})> freeStartsOn(TutorSchedule? s, DateTime day, int minutes) {
  const defaultHours = [9, 10, 13, 16, 17, 18, 19, 20, 21];
  final now = DateTime.now();
  final len = Duration(minutes: minutes);
  final starts = <DateTime>[];
  if (s == null || s.periods.isEmpty) {
    for (final h in defaultHours) {
      starts.add(day.add(Duration(hours: h)));
    }
  } else {
    // The tutor's hours are in their own time zone; check the tutor days around mine.
    for (var k = -1; k <= 1; k++) {
      final td = DateTime.utc(day.year, day.month, day.day + k);
      final dow = td.weekday % 7; // 0 = Sunday
      for (final p in s.periods.where((p) => p.weekday == dow)) {
        for (final m in startMinutes(p.start, p.end, minutes, s.startStep)) {
          final local = td.add(Duration(minutes: m - s.tzOffset)).toLocal();
          if (local.year == day.year && local.month == day.month && local.day == day.day) starts.add(local);
        }
      }
    }
    starts.sort();
  }
  final out = <({DateTime time, bool taken})>[];
  for (final t in starts) {
    final end = t.add(len);
    var taken = t.isBefore(now.add(const Duration(minutes: 30)));
    for (final b in s?.busy ?? const <({DateTime start, DateTime end})>[]) {
      if (t.isBefore(b.end) && end.isAfter(b.start)) taken = true;
    }
    if (out.every((x) => x.time != t)) out.add((time: t, taken: taken));
  }
  return out;
}

/// One choice box of the booking steps (hours of a package, or minutes with the price).
Widget bookingOption({required bool selected, required VoidCallback onTap, required String top, required String bottom}) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        // Batch 3-fix (E.12): a little room at the sides; a long price ("12,500 ل.س") shrinks instead of touching the edge.
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
        decoration: BoxDecoration(
          color: selected ? AppColors.primarySoft : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? AppColors.primary : AppColors.line, width: selected ? 1.6 : 1),
        ),
        child: Column(children: [
          FittedBox(fit: BoxFit.scaleDown, child: Text(top, maxLines: 1, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
          FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(bottom, key: const Key('option-price'), maxLines: 1, style: TextStyle(color: selected ? AppColors.primary : AppColors.text2, fontWeight: FontWeight.w700))),
        ]),
      ),
    );

/// Launch fixes (test 1c): the bottom of the booking summary. «الإجمالي» is the price; when the balance pays,
/// "From your balance" and "Left to pay" follow (it showed 0 as the total when the balance paid it all).
class BookingTotals extends StatelessWidget {
  final double total;
  final double fromBalance;
  const BookingTotals({super.key, required this.total, required this.fromBalance});

  /// What is left to pay after the balance (never below 0), to the millionth of a dollar like the wallet.
  static double leftToPay(double total, double fromBalance) {
    final v = ((total - fromBalance) * 1e6).round() / 1e6;
    return v < 0 ? 0 : v;
  }

  Widget _row(String k, String v, {bool bold = false, Color? color, Key? key}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Expanded(child: Text(k, style: TextStyle(color: bold ? AppColors.ink : AppColors.text2, fontWeight: bold ? FontWeight.w800 : FontWeight.w500, fontSize: bold ? 17 : 14.5))),
          const SizedBox(width: 8),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: Text(v, key: key, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w700, fontSize: bold ? 19 : 14.5, color: color)),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final left = leftToPay(total, fromBalance);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _row(context.tr('total'), money(total), bold: fromBalance <= 0, key: const Key('booking-total')),
      if (fromBalance > 0) ...[
        _row(ar ? 'من رصيدك' : 'From your balance', '-${money(fromBalance)}', color: AppColors.success, key: const Key('booking-from-balance')),
        _row(ar ? 'المتبقي للدفع' : 'Left to pay', money(left), bold: true, key: const Key('booking-left')),
        if (left <= 0)
          Text(ar ? 'يُدفع بالكامل من رصيدك، لا حاجة لتحويل.' : 'Paid in full from your balance — no transfer needed.',
              style: const TextStyle(color: AppColors.success, fontSize: 13, fontWeight: FontWeight.w600)),
      ],
    ]);
  }
}

/// Test 1d: the amount in the booking bottom bar — what is left to pay after the balance, labelled
/// «المتبقي للدفع» / "Left to pay" (it said «الإجمالي» while showing the amount after the balance).
class BookingBarAmount extends StatelessWidget {
  final double total;
  final double fromBalance;
  const BookingBarAmount({super.key, required this.total, required this.fromBalance});

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.isAr ? 'المتبقي للدفع' : 'Left to pay', key: const Key('bar-left-label'), style: const TextStyle(color: AppColors.text3, fontSize: 12.5)),
        Text(money(BookingTotals.leftToPay(total, fromBalance)), key: const Key('bar-left'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
      ]);
}

/// Batch 4 (6.1): "Your lesson starts in 2 days 3 h", updated every half minute.
class BookedCountdown extends StatefulWidget {
  final DateTime start;
  const BookedCountdown({super.key, required this.start});
  @override
  State<BookedCountdown> createState() => _BookedCountdownState();
}

class _BookedCountdownState extends State<BookedCountdown> {
  Timer? _t;
  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final left = widget.start.difference(DateTime.now());
    return Container(
      key: const Key('booked-countdown'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(14)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.timer_outlined, color: AppColors.primary),
        const SizedBox(width: 8),
        Text(ar ? 'يبدأ درسك ${countdown(left, true)}' : 'Your lesson starts ${countdown(left, false)}',
            style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primaryDark)),
      ]),
    );
  }
}

/// Session 1 (2): what happens after paying from the balance. A tutor who approves first must accept;
/// until then the money is held, and it all comes back if they decline or don't answer.
String bookingPaidText(bool ar, {required bool instant}) => instant
    ? (ar ? 'سيُدفع الحجز كاملاً من رصيدك ويتأكد فوراً.' : 'Paid in full from your credit — confirmed right away.')
    : (ar
        ? 'يُحجز المبلغ من رصيدك، ويتأكد الدرس عندما يقبله المعلّم. إذا رفض أو لم يردّ يعود المبلغ كاملاً.'
        : 'The amount is held from your credit. The lesson is confirmed when the tutor accepts; if they decline or don\'t answer, it all comes back.');

String bookingTopUpText(bool ar, {required bool instant}) => instant
    ? (ar ? 'اشحن رصيدك ثم احجز، فيتأكد الحجز فوراً.' : 'Add credit, then book — the booking is confirmed right away.')
    : (ar ? 'اشحن رصيدك ثم احجز، ويتأكد الحجز عندما يقبله المعلّم.' : 'Add credit, then book — the booking is confirmed when the tutor accepts.');

/// Build 107 (13): the level a child's lesson is charged at, the server's rule (book_lesson_for_child):
/// the child's own level, else the level sent with the booking (the parent's), else secondary ('high').
String childBookingLevel(Object? childLevel, String? bookingLevel) {
  final c = '${childLevel ?? ''}'.trim();
  if (c.isNotEmpty) return c;
  final b = (bookingLevel ?? '').trim();
  return b.isNotEmpty ? b : 'high';
}
