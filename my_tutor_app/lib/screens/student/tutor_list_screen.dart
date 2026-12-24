import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/after_lesson.dart';

import '../../data/mock_data.dart';
import '../../data/models.dart';
import '../../l10n.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import 'help_me_find_screen.dart';
import 'tutor_profile_screen.dart';

class TutorFilters {
  String gender = 'all'; // all | m | f
  RangeValues price = const RangeValues(5, 40);
  bool availableNow = false;
  bool instantOnly = false;
  bool hasPackages = false;
  String mode = 'all'; // all | online | in_person
  // Batch 3 (8.4): study level and curriculum ('all' = any)
  String level = 'all';
  String curriculum = 'all';

  int get activeCount =>
      (gender != 'all' ? 1 : 0) +
      (price.start > 5 || price.end < 40 ? 1 : 0) +
      (availableNow ? 1 : 0) +
      (instantOnly ? 1 : 0) +
      (hasPackages ? 1 : 0) +
      (mode != 'all' ? 1 : 0) +
      (level != 'all' ? 1 : 0) +
      (curriculum != 'all' ? 1 : 0);

  TutorFilters copy() => TutorFilters()
    ..gender = gender
    ..price = price
    ..availableNow = availableNow
    ..instantOnly = instantOnly
    ..hasPackages = hasPackages
    ..mode = mode
    ..level = level
    ..curriculum = curriculum;
}

/// Search results: query, subject chips, sort (best match: rating, availability, your subjects / price / rating) and filter sheet.
class TutorListScreen extends StatefulWidget {
  final String? initialSubject;
  const TutorListScreen({super.key, this.initialSubject});
  @override
  State<TutorListScreen> createState() => _TutorListScreenState();
}

class _TutorListScreenState extends State<TutorListScreen> {
  final _query = TextEditingController();
  String? _subject;
  String _sort = 'best';
  TutorFilters _f = TutorFilters();

  // ---- live app: the server sends 30 tutors at a time (Stage 3 B3) ----
  late final bool _server = context.read<AppState>().live;
  final _scroll = ScrollController();
  final List<Tutor> _items = [];
  int _total = 0;
  bool _loading = false;
  bool _failed = false;
  int _request = 0; // answers to an older search are ignored
  Timer? _typing;

  /// The student's level the shown prices were fetched for; when the profile brings another one, search again.
  String _pricedAt = '';

  @override
  void initState() {
    super.initState();
    _subject = widget.initialSubject;
    // 20 Dec (test 3.1): no filter is switched on by itself. This screen is built at app start (before the
    // profile arrives), so the level and curriculum it used to copy here were often not the student's, and the
    // Tutors tab opened with 2 filters on and 0 results. Prices still follow the student's level: with no level
    // chosen, the server prices (and filters / sorts by price) at the level saved on the student's profile.
    _pricedAt = context.read<AppState>().levelId;
    _scroll.addListener(_onScroll);
    if (_server) WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lv = context.watch<AppState>().levelId;
    if (lv != _pricedAt) {
      _pricedAt = lv;
      if (_server && _f.level == 'all') WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _reload() : null);
    }
  }

  @override
  void dispose() {
    _typing?.cancel();
    _scroll.dispose();
    _query.dispose();
    super.dispose();
  }

  bool get _hasMore => _items.length < _total;

  /// Search, filters, subject or sort changed: start again from the first page.
  void _reload() {
    if (!_server) {
      setState(() {});
      return;
    }
    _items.clear();
    _total = 0;
    _page();
  }

  /// 24 Dec (premium test, note 3): pull to refresh — the badges, then the first page again.
  Future<void> _pullRefresh() async {
    final app = context.read<AppState>();
    if (!_server) {
      setState(() {});
      return;
    }
    await app.loadPremium();
    if (!mounted) return;
    _items.clear();
    _total = 0;
    await _page();
  }

  /// 24 Dec (premium test, note 5): back from a profile, the card takes the fresher rating and numbers the
  /// profile loaded (the list keeps the rows it loaded, which can be a step behind).
  void _freshen(String id) {
    if (!mounted || !_server) return;
    final i = _items.indexWhere((x) => x.id == id);
    if (i < 0) return;
    final fresh = context.read<AppState>().tutors.where((x) => x.id == id).firstOrNull;
    if (fresh == null) return;
    setState(() => _items[i] = _items[i].withNumbersFrom(fresh));
  }

  void _onQueryChanged() {
    setState(() {});
    if (!_server) return;
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 350), _reload); // wait until typing pauses
  }

  void _onScroll() {
    if (!_server || _loading || !_hasMore || !_scroll.hasClients) return;
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600) _page();
  }

  Future<void> _page() async {
    final req = ++_request;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final r = await context.read<AppState>().searchTutors(
            query: _query.text,
            subject: _subject,
            gender: _f.gender,
            priceMin: _f.price.start > 5 ? _f.price.start : null,
            priceMax: _f.price.end < 40 ? _f.price.end : null,
            sort: _sort,
            offset: _items.length,
            available: _f.availableNow,
            instant: _f.instantOnly,
            packages: _f.hasPackages,
            inPerson: _f.mode == 'in_person',
            level: _f.level,
            curriculum: _f.curriculum,
          );
      if (!mounted || req != _request) return;
      setState(() {
        _items.addAll(r.items);
        _total = r.total;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || req != _request) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  List<Tutor> _results(BuildContext context) {
    if (_server) return _items;
    final q = _query.text.trim().toLowerCase();
    final list = context.read<AppState>().tutors.where((t) {
      if (_subject != null && !t.subjectIds.contains(_subject)) return false;
      if (q.isNotEmpty) {
        final hay = [
          t.name.ar, t.name.en, t.headline.ar, t.headline.en,
          ...t.tags.map((e) => '${e.ar} ${e.en}'),
          ...t.subjectIds.map((id) => '${MockData.subject(id).name.ar} ${MockData.subject(id).name.en}'),
        ].join(' ').toLowerCase();
        if (!hay.contains(q)) return false;
      }
      if (_f.gender != 'all' && t.gender != _f.gender) return false;
      if (t.priceForMe < _f.price.start || t.priceForMe > _f.price.end) return false;
      if (_f.availableNow && !t.available) return false;
      if (_f.instantOnly && !t.instantBooking) return false;
      if (_f.hasPackages && !t.hasPackages) return false;
      if (_f.mode == 'in_person' && !t.teachesInPerson) return false;
      return true;
    }).toList();
    switch (_sort) {
      case 'price':
        list.sort((a, b) => a.priceForMe.compareTo(b.priceForMe));
        break;
      case 'rating':
        list.sort((a, b) => b.rating.compareTo(a.rating));
        break;
      default:
        list.sort((a, b) => b.matchScore.compareTo(a.matchScore));
    }
    return list;
  }

  Future<void> _openFilters() async {
    final result = await showModalBottomSheet<TutorFilters>(
      context: context,
      // 20 Dec (test 3.1): above the whole app (the tabs are kept alive in an IndexedStack), like the other sheets.
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => TutorFilterSheet(initial: _f.copy()),
    );
    if (result != null) {
      _f = result;
      _reload();
    }
  }

  void _openSort() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 12),
          Text(context.tr('sort'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          for (final o in [['best', 'sort_best', Icons.auto_awesome_rounded], ['price', 'sort_price', Icons.payments_outlined], ['rating', 'sort_rating', Icons.star_outline_rounded]])
            RadioListTile<String>(
              value: o[0] as String,
              groupValue: _sort,
              activeColor: AppColors.primary,
              secondary: Icon(o[2] as IconData),
              title: Text(context.tr(o[1] as String)),
              onChanged: (v) {
                _sort = v!;
                _reload();
                Navigator.pop(context);
              },
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final results = _results(context);
    final width = MediaQuery.of(context).size.width;
    final cols = width >= 1300 ? 3 : (width >= 760 ? 2 : 1);
    Widget card(Tutor t) => TutorCard(
          tutor: t,
          favorite: app.favorites.contains(t.id),
          onFavorite: () => app.toggleFavorite(t.id),
          badges: [for (final b in app.tutorExtras[t.id]?.badges ?? const <TutorBadge>[]) badgeName(b.code, app.reviewBadges).of(context)],
          onTap: () async {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => TutorProfileScreen(tutor: t)));
            _freshen(t.id);
          },
        );

    return SafeArea(
      child: MaxWidth(
        max: 1240,
        // 24 Dec (premium test, note 3): pull down to search again (new ratings, badges and order)
        child: RefreshIndicator(
          key: const Key('tutor-search-refresh'),
          onRefresh: _pullRefresh,
          child: CustomScrollView(controller: _scroll, physics: const AlwaysScrollableScrollPhysics(), slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (width < 900) Text(context.tr('tutors_title'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                if (width < 900) const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _query,
                      onChanged: (_) => _onQueryChanged(),
                      decoration: InputDecoration(
                        hintText: context.tr('search_hint'),
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _query.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () {
                                  _query.clear();
                                  _onQueryChanged();
                                }),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _SquareButton(key: const Key('tutors-sort'), icon: Icons.swap_vert_rounded, onTap: _openSort, label: context.tr('sort')),
                  const SizedBox(width: 8),
                  Badge(
                    isLabelVisible: _f.activeCount > 0,
                    label: Text('${_f.activeCount}'),
                    child: _SquareButton(key: const Key('tutors-filter'), icon: Icons.tune_rounded, onTap: _openFilters, active: _f.activeCount > 0, label: context.tr('filters')),
                  ),
                ]),
                const SizedBox(height: 12),
                SizedBox(
                  height: 40,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    _chip(context.tr('all'), _subject == null, () {
                      _subject = null;
                      _reload();
                    }),
                    for (final s in MockData.subjectsWith([if (_subject != null) _subject!]))
                      _chip(s.name.of(context), _subject == s.id, () {
                        _subject = s.id;
                        _reload();
                      }, icon: s.icon, color: s.color),
                  ]),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Text('${_server ? _total : results.length} ${context.tr('results')}', style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.text2)),
                  const Spacer(),
                  const Icon(Icons.auto_awesome_rounded, size: 16, color: AppColors.primary),
                  const SizedBox(width: 4),
                  Text(context.tr(_sort == 'best' ? 'sort_best' : (_sort == 'price' ? 'sort_price' : 'sort_rating')),
                      style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700, fontSize: 13)),
                ]),
                const SizedBox(height: 10),
              ]),
            ),
          ),
          if (results.isEmpty && _server && (_loading || _failed))
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: _loading
                    ? const CircularProgressIndicator()
                    : TextButton.icon(onPressed: _reload, icon: const Icon(Icons.refresh_rounded), label: Text(context.isAr ? 'إعادة المحاولة' : 'Try again')),
              ),
            )
          else if (results.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.person_search_rounded,
                title: context.tr('no_tutors'),
                body: context.tr('no_tutors_b'),
                action: ElevatedButton.icon(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HelpMeFindScreen())),
                  icon: const Icon(Icons.support_agent_rounded),
                  label: Text(context.tr('help_find_t')),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              sliver: cols == 1
                  ? SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (_, i) => Padding(padding: const EdgeInsets.only(bottom: 12), child: card(results[i])),
                        childCount: results.length,
                      ),
                    )
                  : SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 12, crossAxisSpacing: 12, mainAxisExtent: 268),
                      delegate: SliverChildBuilderDelegate((_, i) => card(results[i]), childCount: results.length),
                    ),
            ),
          if (_server && results.isNotEmpty && (_hasMore || _failed))
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 28),
                child: Center(
                  child: _loading
                      ? const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.5))
                      : TextButton(onPressed: _page, child: Text(context.isAr ? 'المزيد من المدرسين' : 'More tutors')),
                ),
              ),
            ),
        ]),
        ),
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap, {IconData? icon, Color? color}) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        label: Text(label),
        avatar: icon == null ? null : Icon(icon, size: 18, color: selected ? Colors.white : color),
        selected: selected,
        showCheckmark: false,
        selectedColor: AppColors.primary,
        backgroundColor: Colors.white,
        side: BorderSide(color: selected ? AppColors.primary : AppColors.line),
        labelStyle: TextStyle(color: selected ? Colors.white : AppColors.ink, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        onSelected: (_) => onTap(),
      ),
    );
  }
}

class _SquareButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool active;
  final String label;
  const _SquareButton({super.key, required this.icon, required this.onTap, this.active = false, this.label = ''});
  @override
  Widget build(BuildContext context) => Material(
        color: active ? AppColors.primary : Colors.white,
        borderRadius: BorderRadius.circular(14),
        // 20 Dec (test 3.1): a name for screen readers and browsers (the web app draws the page itself).
        child: InkWell(
          onTap: onTap,
          mouseCursor: SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: active ? AppColors.primary : AppColors.line)),
            child: Tooltip(message: label, child: Semantics(button: true, label: label, child: Icon(icon, color: active ? Colors.white : AppColors.ink))),
          ),
        ),
      );
}

class TutorFilterSheet extends StatefulWidget {
  final TutorFilters initial;
  const TutorFilterSheet({super.key, required this.initial});
  @override
  State<TutorFilterSheet> createState() => _TutorFilterSheetState();
}

class _TutorFilterSheetState extends State<TutorFilterSheet> {
  late TutorFilters f = widget.initial;

  Widget _seg(String title, List<List<String>> opts, String value, ValueChanged<String> onChanged) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        for (final o in opts)
          ChoiceChip(
            label: Text(context.tr(o[1])),
            selected: value == o[0],
            showCheckmark: false,
            selectedColor: AppColors.primarySoft,
            side: BorderSide(color: value == o[0] ? AppColors.primary : AppColors.line),
            labelStyle: TextStyle(color: value == o[0] ? AppColors.primary : AppColors.ink, fontWeight: FontWeight.w600),
            onSelected: (_) => setState(() => onChanged(o[0])),
          ),
      ]),
      const SizedBox(height: 18),
    ]);
  }

  /// Batch 3 (8.4): chips whose labels come from the lists (levels, curricula).
  Widget _pick(String title, Key key, List<(String, String)> opts, String value, ValueChanged<String> onChanged) {
    return Column(key: key, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final o in opts)
          ChoiceChip(
            label: Text(o.$2),
            selected: value == o.$1,
            showCheckmark: false,
            selectedColor: AppColors.primarySoft,
            side: BorderSide(color: value == o.$1 ? AppColors.primary : AppColors.line),
            labelStyle: TextStyle(color: value == o.$1 ? AppColors.primary : AppColors.ink, fontWeight: FontWeight.w600),
            onSelected: (_) => setState(() => onChanged(o.$1)),
          ),
      ]),
      const SizedBox(height: 18),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.line, borderRadius: BorderRadius.circular(4)))),
            const SizedBox(height: 14),
            Row(children: [
              Text(context.tr('filters'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const Spacer(),
              TextButton(onPressed: () => setState(() => f = TutorFilters()), child: Text(context.tr('reset'))),
            ]),
            const SizedBox(height: 10),
            _pick(context.tr('study_level'), const Key('filter-level'), [
              ('all', context.tr('all')),
              for (final l in MockData.levels) (l.id, l.name.of(context)),
            ], f.level, (v) => f.level = v),
            _pick(context.tr('curriculum'), const Key('filter-curriculum'), [
              ('all', context.tr('all')),
              for (final c in MockData.curricula) (c.id, c.name.of(context)),
            ], f.curriculum, (v) => f.curriculum = v),
            _seg(context.tr('gender'), [['all', 'all'], ['m', 'male'], ['f', 'female']], f.gender, (v) => f.gender = v),
            _seg(context.tr('teaching_mode'), [['all', 'all'], ['online', 'online'], ['in_person', 'in_person']], f.mode, (v) => f.mode = v),
            Text('${context.tr('price_range')}: ${money(f.price.start.round())} – ${money(f.price.end.round())}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            RangeSlider(
              values: f.price,
              min: 5,
              max: 40,
              divisions: 35,
              activeColor: AppColors.primary,
              onChanged: (v) => setState(() => f.price = v),
            ),
            SwitchListTile(contentPadding: EdgeInsets.zero, activeColor: AppColors.primary, title: Text(context.tr('available_now')), value: f.availableNow, onChanged: (v) => setState(() => f.availableNow = v)),
            SwitchListTile(contentPadding: EdgeInsets.zero, activeColor: AppColors.primary, title: Text(context.tr('instant_only')), value: f.instantOnly, onChanged: (v) => setState(() => f.instantOnly = v)),
            SwitchListTile(contentPadding: EdgeInsets.zero, activeColor: AppColors.primary, title: Text(context.tr('has_packages')), value: f.hasPackages, onChanged: (v) => setState(() => f.hasPackages = v)),
            const SizedBox(height: 12),
            SizedBox(width: double.infinity, child: ElevatedButton(onPressed: () => Navigator.pop(context, f), child: Text(context.tr('apply')))),
          ]),
        ),
      ),
    );
  }
}
