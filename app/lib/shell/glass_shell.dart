import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/shell/home_logo.dart';
import 'package:paranoic/shell/navigation.dart';

import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/aurora.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/notice.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart' show SwipeNavHost;
import 'package:paranoic/features/files/file_actions.dart';
import 'package:paranoic/features/files/files_screen.dart';
import 'package:paranoic/features/files/incoming_share.dart' show showIncomingShareSheet;
import 'package:paranoic/features/home/home_bento.dart';
import 'package:paranoic/features/media/media_screen.dart';
import 'package:paranoic/features/protection/app_lock.dart' show appLocked;
import 'package:paranoic/features/protection/protection_screen.dart';
import 'package:paranoic/features/settings/settings_screen.dart';
import 'package:paranoic/features/tasks/tasks_sheet.dart';
import 'package:paranoic/features/files/opened_file.dart';
import 'package:paranoic/features/tools/live_markdown.dart' show openNewText;
import 'package:paranoic/features/tools/tools.dart' show openTool;
import 'package:paranoic/features/welcome/bot_tour.dart';
import 'package:paranoic/features/favorites/favorites_screen.dart';
import 'package:paranoic/platform/device.dart' show Device;

List<(String, String, String)> _baseTabs() => [
      ('home', t.tabHome, t.tabHomeSubtitle),
      ('folder', t.tabFiles, t.tabFilesSubtitle),
      ('images', t.tabMedia, t.tabMediaSubtitle),
      ('lock', t.tabSecurity, t.tabSecuritySubtitle),
    ];

const _settings = 4;

/// The app frame: the living backdrop, single soft glass shell and the 4-tab navigation capsule, at the bottom on phones and on the left from 900 dp.
class GlassShell extends StatefulWidget {
  const GlassShell({super.key, required this.core});
  final LiveCore core;

  @override
  State<GlassShell> createState() => _GlassShellState();
}

class _GlassShellState extends State<GlassShell> with TickerProviderStateMixin {
  int tab = 0;
  int lastTab = 0;
  int? _forwardTab;
  bool _tourActive = false;
  GlobalKey<FilesScreenState> _filesKey = GlobalKey<FilesScreenState>();
  /// The Settings section to open with; other screens link straight to their section.
  String? settingsPage;
  /// Where a Home category leads: a Media filter, or a Files filter or folder. The counter rebuilds the screen with it.
  String? mediaFilter, filesFolder, filesPlace;
  int jump = 0;
  late final page = AnimationController(vsync: this, duration: const Duration(milliseconds: 260), value: 1);

  final Set<int> _visited = {0};

  void select(int next, {String? section, bool clearForward = true}) {
    if (next == tab) return;
    setState(() {
      if (tab != _settings) lastTab = tab;
      if (clearForward) _forwardTab = null;
      tab = next;
      _visited.add(next);
      settingsPage = section;
    });
    // The first frame builds the page; the motion starts on the next one, so a heavy page does not eat it.
    page.value = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && tab == next) page.forward(from: 0);
    });
  }

  /// Pages as built last: changing the tab rebuilds only the page whose own parameters changed, not every open one.
  final _pages = <int, (Object, Widget)>{};

  void _forgetPages() => _pages.clear();

  @override
  void didUpdateWidget(covariant GlassShell old) {
    super.didUpdateWidget(old);
    _forgetPages();
  }

  Widget _page(int index, EdgeInsets pad, bool wide, double bottomInset) {
    final key = (pad, wide, switch (index) {
      0 || 3 => tab == index,
      1 => (_filesKey, filesFolder, filesPlace),
      2 => (jump, mediaFilter),
      _ => (tab == index, settingsPage),
    });
    final last = _pages[index];
    if (last != null && last.$1 == key) return last.$2;
    final settings = index == _settings;
    final (_, title, subtitle) = settings ? ('', t.settingsTitle, t.settingsShellSubtitle) : _baseTabs()[index];
    final header = _Brand(
      logo: index == 0 ? HomeLogo(active: tab == 0, size: 34) : RefIcon('logo', size: 34, color: Palette.text),
      title: index == 0 ? 'Paranoic' : title,
      subtitle: subtitle,
      onFavorites: () => openFavorites(context, widget.core, show),
      onTasks: tasks,
      onSettings: () => select(settings ? lastTab : _settings),
      settingsOpen: settings,
    );
    final built = _wrapTab(index, header, pad, wide, bottomInset);
    _pages[index] = (key, built);
    return built;
  }

  void _handleSwipeBack(int effectiveTab) {
    if (effectiveTab == _settings) {
      _forwardTab = _settings;
      select(lastTab, clearForward: false);
      return;
    }
    if (effectiveTab == 1) {
      if (_filesKey.currentState?.handleSwipeBack() == true) return;
      _forwardTab = 1;
      select(0, clearForward: false);
      return;
    }
    if (effectiveTab != 0) {
      _forwardTab = effectiveTab;
      select(0, clearForward: false);
    }
  }

  void _handleSwipeForward(int effectiveTab) {
    if (effectiveTab == 1) {
      _filesKey.currentState?.handleSwipeForward();
      return;
    }
    final next = _forwardTab;
    if (next != null) {
      _forwardTab = null;
      select(next, clearForward: false);
    }
  }

  bool _handlingShare = false;
  bool _shareQueuedAgain = false;
  bool _showingOpened = false;

  void openCategory(String id) {
    if (id == 'vaults') {
      select(3);
      return;
    }
    if (id == 'documents') {
      openTool(context, 'documents', widget.core, show);
      return;
    }
    if (id == 'photo' || id == 'video' || id == 'audio') {
      setState(() {
        jump++;
        mediaFilter = id;
      });
      select(2);
      return;
    }
    if (id == 'downloads') {
      final internal = widget.core.places.where((p) => widget.core.isInternalMemory(p.id)).firstOrNull;
      if (internal == null) {
        show(t.filesSafGrantStorageHint);
        return;
      }
      setState(() {
        jump++;
        _filesKey = GlobalKey<FilesScreenState>();
        mediaFilter = null;
        filesPlace = internal.id;
        filesFolder = 'Download';
      });
      select(1);
      return;
    }
    setState(() {
      jump++;
      _filesKey = GlobalKey<FilesScreenState>();
      mediaFilter = null;
      filesFolder = null;
      filesPlace = null;
    });
    select(1);
  }

  void openSettings(String section) => select(_settings, section: section);

  void _filesRequested() {
    final request = filesRequest.value;
    if (request == null || !mounted) return;
    filesRequest.value = null;
    setState(() {
      jump++;
      _filesKey = GlobalKey<FilesScreenState>();
      mediaFilter = null;
      filesPlace = request.$1;
      filesFolder = request.$2;
    });
    select(1);
  }

  void _tourRequested() {
    if (!mounted) return;
    setState(() {
      tab = 0;
      _visited.add(0);
      settingsPage = null;
      _tourActive = true;
    });
  }

  void _onLockChanged() {
    if (appLocked.value) return;
    unawaited(_drainIncomingShare());
    unawaited(_drainShortcut());
  }

  Future<void> _drainIncomingShare() async {
    if (!mounted || appLocked.value) return;
    if (_handlingShare) {
      _shareQueuedAgain = true;
      // The next opened file takes the place of the one shown; an editor with unsaved text still asks first.
      if (_showingOpened) unawaited(Navigator.of(context).maybePop());
      return;
    }
    final receiver = Device.current.incomingShare;
    if (receiver == null) return;
    _handlingShare = true;
    try {
      do {
        _shareQueuedAgain = false;
        final items = await receiver.takePending();
        if (!mounted || items.isEmpty) break;
        final toSave = [for (final i in items) if (!i.view) i];
        if (toSave.isNotEmpty) await showIncomingShareSheet(context, widget.core, toSave, show);
        for (final item in items.where((i) => i.view)) {
          if (!mounted) break;
          _showingOpened = true;
          await showOpenedFile(context, widget.core, item, show, ask: () => !_shareQueuedAgain).whenComplete(() => _showingOpened = false);
        }
      } while (_shareQueuedAgain && mounted && !appLocked.value);
    } finally {
      _handlingShare = false;
    }
  }

  /// Long press on the app's icon. «Заблокировать всё» is done by the platform at once, without waiting for this screen.
  void _publishShortcuts() => unawaited(Device.current.setShortcuts([
        if (Device.current.hasCamera) ('scanner', t.shortcutScanner),
        ('note', t.shortcutNote),
        ('lock', t.shortcutLock),
      ]));

  Future<void> _drainShortcut() async {
    if (!mounted || appLocked.value) return;
    final id = await Device.current.takeShortcut();
    if (id == null || !mounted) return;
    if (id == 'scanner') return openTool(context, 'scanner', widget.core, show);
    final home = await widget.core.notesHome().catchError((Object _) => null);
    if (!mounted) return;
    if (home == null) return show(t.appFolderUnavailable);
    await openNewText(context, widget.core, show, at: home);
  }

  @override
  void initState() {
    super.initState();
    Prefs.language.addListener(_publishShortcuts);
    Prefs.language.addListener(_forgetPages);
    Prefs.values.addListener(_forgetPages);
    Device.current.onShortcut(() => unawaited(_drainShortcut()));
    filesRequest.addListener(_filesRequested);
    botTourRequests.addListener(_tourRequested);
    appLocked.addListener(_onLockChanged);
    Device.current.incomingShare?.onShareArrived(() => unawaited(_drainIncomingShare()));
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _publishShortcuts();
      await settleOpenedFiles(widget.core, show);
      unawaited(_drainIncomingShare());
      unawaited(_drainShortcut());
    });
  }

  void tasks() => showTasksSheet(context, show);

  void show(String text) => notify(text);

  @override
  void dispose() {
    filesRequest.removeListener(_filesRequested);
    botTourRequests.removeListener(_tourRequested);
    appLocked.removeListener(_onLockChanged);
    Prefs.language.removeListener(_publishShortcuts);
    Prefs.language.removeListener(_forgetPages);
    Prefs.values.removeListener(_forgetPages);
    page.dispose();
    super.dispose();
  }

  bool _isVirtualized(int index) => index == 1 || index == 2;

  Widget _tabBody(int index, double topInset, double bottomInset) => switch (index) {
        0 => BentoHome(core: widget.core, active: tab == 0, onNotice: show, onConfigure: () => openSettings('home'), onTasks: tasks, onTab: select, onCategory: openCategory),
        1 => FilesScreen(key: _filesKey, core: widget.core, onNotice: show, initialFolder: filesFolder,
            initialPlace: filesPlace, topInset: topInset, bottomInset: bottomInset),
        2 => MediaScreen(key: ValueKey('media$jump'), core: widget.core, onNotice: show, initialFilter: mediaFilter, bottomInset: bottomInset),
        3 => ProtectionScreen(core: widget.core, onNotice: show, onSettings: openSettings, active: tab == 3),
        _ => SettingsScreen(key: ValueKey(settingsPage), onBack: () => select(lastTab), onNotice: show, initialPage: settingsPage),
      };

  Widget _wrapTab(int index, Widget header, EdgeInsets pad, bool wide, double bottomInset) {
    // Files begin with a card right under the header: part of the gap lies inside the page's rounded edge.
    final inside = index == 1 && !wide ? 8.0 : 0.0;
    final body = _tabBody(index, inside, bottomInset);
    // On a phone the cards lie straight on the backdrop: a panel around them would be glass on glass.
    final framed = index == _settings
        ? body
        : wide
            ? Glass2(radius: 28, padding: const EdgeInsets.all(10), child: body)
            : _isVirtualized(index)
                ? ClipRRect(borderRadius: const BorderRadius.vertical(top: Radius.circular(20)), child: body)
                : body;
    if (_isVirtualized(index)) {
      return Padding(
        padding: EdgeInsets.fromLTRB(wide ? 104 : 12, pad.top + 10, wide ? 24 : 12, 0),
        child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1180), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            header,
            SizedBox(height: 12 - inside),
            Expanded(child: framed),
          ]))),
      );
    }
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(wide ? 104 : 12, pad.top + 10, wide ? 24 : 12, bottomInset),
      child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1180), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          header,
          const SizedBox(height: 12),
          framed,
        ]))),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Prefs.language, Prefs.values]),
        builder: (context, _) {
          final tabs = _baseTabs();
          final effectiveTab = tab;
          final pad = MediaQuery.paddingOf(context);
          final wide = MediaQuery.sizeOf(context).width >= 900;
          final bottomInset = pad.bottom + (wide ? 28 : 108);
          final pages = IndexedStack(
            index: effectiveTab,
            children: [
              for (var i = 0; i <= _settings; i++)
                if (i == _settings ? tab == _settings : _visited.contains(i)) _page(i, pad, wide, bottomInset) else const SizedBox.shrink(),
            ],
          );
          final content = AnimatedBuilder(animation: page, builder: (context, child) {
            final t = Ease.page.transform(page.value);
            final dy = !UiPrefs.motion.value || t >= 0.999 ? 0.0 : 12 * (1 - t);
            return Transform.translate(offset: Offset(0, dy), child: child);
          }, child: pages);
          return SwipeNavHost(
            onBack: (_tourActive || effectiveTab == 0) ? null : () => _handleSwipeBack(effectiveTab),
            onForward: (!_tourActive && (effectiveTab == 1 || _forwardTab != null)) ? () => _handleSwipeForward(effectiveTab) : null,
            child: Material(type: MaterialType.transparency, child: BackdropGroup(child: Stack(children: [
              const Positioned.fill(child: AuroraBackdrop()),
              Positioned.fill(child: content),
              if (wide)
                Positioned(left: 20, top: 0, bottom: 0, child: Center(child: RepaintBoundary(child: _Capsule(tabs: tabs, selected: effectiveTab, onSelect: select, vertical: true))))
              else
                Positioned(left: 0, right: 0, bottom: pad.bottom + 14, child: Center(child: RepaintBoundary(child: _Capsule(tabs: tabs, selected: effectiveTab, onSelect: select, vertical: false)))),
              // Files & Security: floating «+» action button above the navigation capsule
              // (hidden during Files multi-selection so the pinned selection bar is never obstructed).
              if (effectiveTab == 1 || effectiveTab == 3)
                Positioned(
                  right: wide ? 32 : 18,
                  bottom: pad.bottom + (wide ? 28 : 92),
                  child: ValueListenableBuilder<bool>(
                    valueListenable: widget.core.filesSelecting,
                    builder: (context, selecting, _) => (effectiveTab == 1 && selecting)
                        ? const SizedBox.shrink()
                        : _CreateButton(
                            onTap: () => effectiveTab == 1
                                ? createMenu(context, widget.core, show)
                                : showProtectionMenu(context, widget.core, show),
                          ),
                  ),
                ),
              if (_tourActive)
                BotTourOverlay(
                  wide: wide,
                  tabCount: tabs.length,
                  onSelectTab: select,
                  onFinish: () => setState(() => _tourActive = false),
                ),
            ]))),
          );
        },
      );
}

class _Brand extends StatelessWidget {
  const _Brand({
    required this.logo,
    required this.title,
    required this.subtitle,
    required this.onFavorites,
    required this.onTasks,
    required this.onSettings,
    required this.settingsOpen,
  });
  final Widget logo;
  final String title, subtitle;
  final VoidCallback onFavorites, onTasks, onSettings;
  final bool settingsOpen;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Row(children: [
        logo,
        const SizedBox(width: 11),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(22, height: 25, weight: FontWeight.w700).copyWith(letterSpacing: -0.5)),
          const SizedBox(height: 2),
          Row(children: [
            StatusDot(Palette.green, size: 6.5),
            const SizedBox(width: 6),
            Expanded(child: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11, color: Palette.faint))),
          ]),
        ])),
        const SizedBox(width: 6),
        _HeaderButton(icon: 'star', onTap: onFavorites),
        const SizedBox(width: 8),
        ValueListenableBuilder(valueListenable: operations, builder: (context, _, _) =>
            _HeaderButton(icon: 'taskqueue', badge: activeOperations, onTap: onTasks)),
        const SizedBox(width: 8),
        _HeaderButton(icon: settingsOpen ? 'x' : 'settings', onTap: onSettings, active: settingsOpen),
      ]));
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({required this.icon, required this.onTap, this.badge = 0, this.active = false});
  final String icon;
  final VoidCallback onTap;
  final int badge;
  final bool active;

  @override
  Widget build(BuildContext context) => Pressable(onTap: onTap, child: SizedBox(width: 42, height: 42, child: Stack(clipBehavior: Clip.none, children: [
        AnimatedContainer(duration: const Duration(milliseconds: 220), decoration: BoxDecoration(shape: BoxShape.circle,
            gradient: active ? Palette.accentFill : null),
          child: active
              ? Center(child: RefIcon(icon, size: 19, color: Palette.ink))
              : Glass2(depth: 1, radius: 21, child: Center(child: RefIcon(icon, size: 19, color: Palette.text)))),
        if (badge > 0) Positioned(right: -2, top: -2, child: Container(width: 17, height: 17,
            decoration: const BoxDecoration(color: Color(0xFFE5675C), shape: BoxShape.circle),
            child: Center(child: Text('$badge', style: ts(10, weight: FontWeight.w700, color: Colors.white))))),
      ])));
}

class _Capsule extends StatelessWidget {
  const _Capsule({required this.tabs, required this.selected, required this.onSelect, required this.vertical});
  final List<(String, String, String)> tabs;
  final int selected;
  final ValueChanged<int> onSelect;
  final bool vertical;

  static const _vItem = 52.0;
  static const _hItemW = 72.0;
  static const _hItemH = 50.0;

  Widget _cells(Color color) {
    final items = [
      for (final t in tabs)
        SizedBox(
          width: vertical ? _vItem : _hItemW,
          height: vertical ? _vItem : _hItemH,
          child: Center(child: RefIcon(t.$1, size: 22, color: color)),
        ),
    ];
    return vertical ? Column(children: items) : Row(children: items);
  }

  @override
  Widget build(BuildContext context) {
    final shown = selected < tabs.length;
    final totalW = vertical ? _vItem : _hItemW * tabs.length;
    final totalH = vertical ? _vItem * tabs.length : _hItemH;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: () {}, child: Glass2(radius: 32, liveBlur: true, padding: const EdgeInsets.all(6), child: SizedBox(
      width: totalW, height: totalH,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: (shown ? selected : 0).toDouble()),
        duration: const Duration(milliseconds: 340), curve: Curves.easeOutCubic,
        builder: (context, at, _) {
          final rect = vertical
              ? Rect.fromLTWH(0, at * _vItem, _vItem, _vItem)
              : Rect.fromLTWH(at * _hItemW, 0, _hItemW, _hItemH);
          return Stack(children: [
            Positioned.fromRect(rect: rect, child: AnimatedScale(scale: shown ? 1 : 0, duration: const Duration(milliseconds: 220),
              child: Container(decoration: BoxDecoration(borderRadius: BorderRadius.circular(25), gradient: Palette.accentFill,
                boxShadow: [BoxShadow(color: Palette.accent.withValues(alpha: .32), blurRadius: 16)])))),
            _cells(Palette.text.withValues(alpha: .82)),
            if (shown) ClipPath(clipper: _Pill(rect), child: _cells(Palette.ink)),
            Positioned.fill(child: vertical
                ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (var i = 0; i < tabs.length; i++) Expanded(child: _Hit(() => onSelect(i)))])
                : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (var i = 0; i < tabs.length; i++) Expanded(child: _Hit(() => onSelect(i)))])),
          ]);
        }),
    )));
  }
}

class _Pill extends CustomClipper<Path> {
  _Pill(this.rect);
  final Rect rect;

  @override
  Path getClip(Size size) => Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)));

  @override
  bool shouldReclip(covariant _Pill old) => old.rect != rect;
}

class _Hit extends StatelessWidget {
  const _Hit(this.onTap);
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: const SizedBox.expand());
}

class _CreateButton extends StatelessWidget {
  const _CreateButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(onTap: onTap, child: Container(width: 54, height: 54,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(19), gradient: Palette.accentFill,
        boxShadow: [const BoxShadow(color: Color(0x66000000), blurRadius: 22, offset: Offset(0, 8)),
          BoxShadow(color: Palette.accent.withValues(alpha: .3), blurRadius: 14)]),
      child: Center(child: RefIcon('plus', size: 23, color: Palette.ink))));
}
