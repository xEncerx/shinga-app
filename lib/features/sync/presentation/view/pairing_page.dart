import 'dart:async';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shinga/features/sync/application/sync_outcome.dart';
import 'package:shinga/features/sync/data/invitation_image.dart';
import 'package:shinga/features/sync/presentation/state/sync_controller.dart';
import 'package:shinga/features/sync/presentation/view/sync_page.dart';
import 'package:shinga/features/sync/presentation/widgets/invitation_code.dart';
import 'package:shinga/features/sync/presentation/widgets/sync_controls.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:shinga_cloud/shinga_cloud.dart' show NearbyDevice;
import 'package:ui_kit/ui_kit.dart';

// Nested tabs retain their routes. Follow the active page hierarchy rather
// than treating disposal, a native picker or a pageless dialog as navigation.
mixin _PairingVisibility<T extends StatefulWidget> on State<T> {
  final _owners = <(RoutingController, LocalKey)>[];
  bool _visible = false;
  bool _owned = false;
  int _visit = 0;

  void visibilityChanged(bool visible);

  Future<bool> _report(Future<SyncProblem?> attempt) {
    final visit = _visit;
    return reportSync(context, attempt, current: () => _visible && _visit == visit);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    RoutingController? owner = context.router;
    var key = context.routeData.key;
    if (_owners.firstOrNull == (owner, key)) return;
    _detach();
    // A Navigator pop may update only the URL, not the owning stack.
    owner.navigationHistory.addListener(_changed);
    // Tab switches can update only the tab controller (the root URL need
    // not change). Observe each stack and tab that owns this particular page.
    while (owner != null) {
      _owners.add((owner, key));
      owner.addListener(_changed);
      key = owner.routeData.key;
      owner = owner.parent<RoutingController>();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _changed());
  }

  void _changed() {
    if (!mounted || _owners.isEmpty) return;
    final visible = _owners.every((item) => item.$1.current.key == item.$2);
    if (visible == _visible) return;
    _visible = visible;
    scheduleMicrotask(() {
      if (mounted && _visible == visible && _owned != visible) {
        _visit++;
        _owned = visible;
        visibilityChanged(visible);
      }
    });
  }

  void _detach() {
    _owners.firstOrNull?.$1.navigationHistory.removeListener(_changed);
    for (final (owner, _) in _owners) {
      owner.removeListener(_changed);
    }
    _owners.clear();
  }

  @override
  void dispose() {
    _detach();
    _visible = false;
    if (_owned) visibilityChanged(false);
    super.dispose();
  }
}

/// Inviter surface: one live capability for QR, private link and nearby.
@RoutePage()
class SyncInvitePage extends StatefulWidget {
  /// Opens one temporary pairing window.
  const SyncInvitePage({super.key});

  @override
  State<SyncInvitePage> createState() => _SyncInvitePageState();
}

class _SyncInvitePageState extends State<SyncInvitePage> with _PairingVisibility {
  late final SyncCubit _sync = context.read<SyncCubit>();
  DialogRoute<bool>? _dialog;
  bool _deciding = false;
  bool _opened = false;
  bool _issuing = false;
  bool _issued = false;
  Timer? _expiry;
  InvitationCode? _code;
  DateTime? _deadline;

  Future<void> _issue() async {
    if (!_visible ||
        _issuing ||
        _sync.state.busy ||
        _sync.state.blocked ||
        _sync.state.member == null) {
      return;
    }
    final visit = _visit;
    setState(() {
      _issuing = true;
      _issued = false;
    });
    final issued = await _report(_sync.invite());
    if (!mounted || visit != _visit) return;
    final deadline = _sync.state.expires;
    final link = issued ? _sync.invitation : null;
    setState(() {
      _issuing = false;
      if (deadline != null && link != null) {
        _issued = true;
        _deadline = deadline;
        _code = InvitationCode(link);
        _expiry = Timer(deadline.difference(DateTime.now()), () => setState(_retire));
      }
    });
    await _approve(_sync.state);
  }

  void _retire() {
    _expiry?.cancel();
    _deadline = null;
    _code = null;
    _issuing = false;
    final dialog = _dialog;
    if (dialog != null && dialog.isActive) {
      scheduleMicrotask(() {
        if (dialog.isActive) dialog.navigator?.removeRoute(dialog);
      });
    }
  }

  @override
  void visibilityChanged(bool visible) {
    if (visible) {
      if (!_opened) {
        _opened = true;
        unawaited(_issue());
      } else {
        setState(_retire);
      }
    } else if (_opened) {
      if (_owners.isEmpty) {
        _retire();
      } else {
        setState(_retire);
      }
      unawaited(_sync.withdraw());
    }
  }

  Future<void> _approve(SyncState state) async {
    if (!_visible ||
        _dialog != null ||
        _deciding ||
        state.requests.isEmpty ||
        state.busy ||
        _deadline == null ||
        state.expires != _deadline ||
        _sync.invitation == null) {
      return;
    }
    final request = state.requests.first;
    final visit = _visit;
    final t = context.t;
    final pairT = t.sync.pair;

    final dialog = _dialog = DialogRoute<bool>(
      context: context,
      builder: (context) => BlocListener<SyncCubit, SyncState>(
        listener: (context, state) {
          final route = ModalRoute.of(context)!;
          if (!state.requests.contains(request) && route.isActive) {
            route.navigator?.removeRoute(route);
          }
        },
        child: SaAppDialog(
          icon: deviceIcon(request.device),
          title: SaText(request.name),
          content: SaText('${deviceLabel(t, request.device)}\n\n${pairT.approve}'),
          scrollable: true,
          actions: [
            SaButton.text(
              onPressed: () => Navigator.pop(context, false),
              label: SaText(pairT.reject),
            ),
            SaButton.filled(
              onPressed: () => Navigator.pop(context, true),
              label: SaText(t.common.add),
            ),
          ],
        ),
      ),
    );

    final answer = await Navigator.of(context, rootNavigator: true).push(dialog);
    _dialog = null;
    if (!mounted ||
        visit != _visit ||
        answer == null ||
        _sync.invitation == null ||
        _deadline != _sync.state.expires ||
        !_sync.state.requests.contains(request)) {
      return;
    }
    _deciding = true;
    final decided = await _report(_sync.decide(request, accept: answer));
    _deciding = false;
    if (!mounted || !decided || visit != _visit || _sync.state.problem != null) {
      return;
    }
    if (answer && _sync.state.expires == null) {
      await context.router.maybePop();
    } else {
      await _approve(_sync.state);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final syncT = t.sync;
    final pairT = syncT.pair;
    final (member, blocked, problem, busy, expires, name, discoveryFailed) = context.selectSync(
      (state) => (
        state.member,
        state.blocked,
        state.problem,
        state.busy,
        state.expires,
        state.name,
        state.discoveryFailed,
      ),
    );
    final request = context.selectSync((state) => state.requests.firstOrNull);
    final local = context.selectSync((state) => state.online);
    final deadline = _deadline;
    final code = _code;
    final live =
        _visible &&
        !blocked &&
        member != null &&
        expires == deadline &&
        deadline != null &&
        deadline.isAfter(DateTime.now()) &&
        code != null;

    return SaNavigationScaffold(
      appBar: AppBar(title: SaText(syncT.invite), leading: const SaBackButton()),
      body: BlocListener<SyncCubit, SyncState>(
        listenWhen: (previous, current) =>
            previous.requests.firstOrNull != current.requests.firstOrNull ||
            previous.busy != current.busy ||
            previous.expires != current.expires ||
            previous.blocked != current.blocked ||
            previous.member != current.member,
        listener: (context, state) {
          if (_deadline != null &&
              (state.expires != _deadline || state.blocked || state.member == null)) {
            setState(_retire);
          } else {
            unawaited(_approve(state));
          }
        },
        child: SyncBody(
          center: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpacing.s16,
            children: [
              if (problem != null) const SyncAlert(),
              if (_issuing || !_opened)
                const SaLoadingIndicator()
              else if (live)
                SyncColumns(
                  alignment: WrapCrossAlignment.center,
                  first: Center(
                    child: Semantics(
                      label: pairT.qr,
                      excludeSemantics: true,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 328),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(AppRadius.r24),
                          child: AspectRatio(aspectRatio: 1, child: code),
                        ),
                      ),
                    ),
                  ),
                  second: Column(
                    spacing: AppSpacing.s12,
                    children: [
                      if (name != null)
                        SaText(name, style: AppTextStyle.titleLarge, textAlign: TextAlign.center),
                      _Remaining(deadline),
                      SaText(
                        !local
                            ? pairT.remote
                            : discoveryFailed
                            ? pairT.discovery
                            : pairT.visible,
                        textAlign: TextAlign.center,
                      ),
                      if (discoveryFailed)
                        SaButton.text(
                          onPressed: busy ? null : () => _report(_sync.retry()),
                          label: SaText(t.common.retry),
                        ),
                      _ShareActions(key: ValueKey(deadline), deadline: deadline),
                      if (request != null)
                        SaButton.outlined(
                          onPressed: busy ? null : () => _approve(_sync.state),
                          label: SaText(request.name),
                        ),
                    ],
                  ),
                )
              else if (member != null && !blocked) ...[
                const SaMotif(
                  child: SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.qrCodeScan)),
                ),
                SaText(
                  _issued ? pairT.expired : pairT.network,
                  style: AppTextStyle.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                SaButton.filled(
                  size: SaButtonSize.medium,
                  icon: const SaIconSource.huge(HugeIconsStrokeRounded.refresh04),
                  label: SaText(pairT.newInvite),
                  onPressed: busy ? null : _issue,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ShareActions extends StatefulWidget {
  const _ShareActions({required this.deadline, super.key});

  final DateTime deadline;

  @override
  State<_ShareActions> createState() => _ShareActionsState();
}

class _ShareActionsState extends State<_ShareActions> {
  bool _sharing = false;
  bool _copied = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _share({required bool copy}) async {
    final sync = context.read<SyncCubit>();
    final link = sync.invitation;
    if (_sharing || link == null || sync.state.expires != widget.deadline) return;
    setState(() {
      _sharing = true;
      if (copy) {
        _reset?.cancel();
        _copied = false;
      }
    });
    try {
      if (copy) {
        await Clipboard.setData(ClipboardData(text: link));
        if (!mounted || sync.invitation != link) return;
        setState(() => _copied = true);
        _reset = Timer(const Duration(seconds: 2), () => setState(() => _copied = false));
      } else {
        final result = await SharePlus.instance.share(ShareParams(text: link));
        if (result.status == ShareResultStatus.unavailable) _failed(copy: false);
      }
    } on Exception {
      _failed(copy: copy);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  void _failed({required bool copy}) {
    if (mounted &&
        ModalRoute.isCurrentOf(context) == true &&
        TickerMode.valuesOf(context).enabled) {
      final pairT = context.t.sync.pair;
      ScaffoldMessengerHelper.showError(
        context: context,
        title: copy ? pairT.copyFailed : pairT.shareFailed,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pairT = context.t.sync.pair;
    return SaButtonGroup.connected(
      children: [
        SaButton.tonal(
          icon: AppIcons.share,
          label: SaText(pairT.share),
          onPressed: _sharing ? null : () => _share(copy: false),
        ),
        SaButton.tonal(
          label: SaIconText(
            spacing: AppSpacing.s6,
            icon: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              child: SaIcon(
                key: ValueKey(_copied),
                icon: _copied ? AppIcons.check : AppIcons.copy,
                size: 18,
              ),
            ),
            label: Semantics(
              liveRegion: _copied,
              child: SaText(pairT.copy, semanticsLabel: _copied ? pairT.copied : null),
            ),
          ),
          onPressed: _sharing ? null : () => _share(copy: true),
        ),
      ],
    );
  }
}

class _Remaining extends StatefulWidget {
  const _Remaining(this.deadline);

  final DateTime deadline;

  @override
  State<_Remaining> createState() => _RemainingState();
}

class _RemainingState extends State<_Remaining> {
  final Stream<int> _ticks = Stream.periodic(const Duration(seconds: 1), (index) => index);

  @override
  Widget build(BuildContext context) => StreamBuilder<int>(
    stream: _ticks,
    builder: (_, snapshot) {
      final seconds = widget.deadline.difference(DateTime.now()).inSeconds.clamp(0, 600);
      return SaText(
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
        style: AppTextStyle.displaySmall.copyWith(color: context.colors.primary),
      );
    },
  );
}

/// Joining surface with explicit nearby selection, private paste and QR input.
@RoutePage()
class SyncJoinPage extends StatefulWidget {
  /// Receives the suggested name chosen before entering this route.
  const SyncJoinPage({required this.name, super.key});

  /// Human-readable name, never a peer key.
  final String name;

  @override
  State<SyncJoinPage> createState() => _SyncJoinPageState();
}

class _SyncJoinPageState extends State<SyncJoinPage> with _PairingVisibility {
  _Input? _choosing;
  bool _browsePending = false;

  @override
  void visibilityChanged(bool visible) {
    if (visible && _sync.state.member != null) {
      unawaited(context.router.maybePop());
      return;
    }
    _browsePending = visible && (_sync.state.busy || _sync.state.blocked);
    if (!visible) {
      unawaited(_sync.browse(false));
    } else if (!_browsePending) {
      unawaited(_report(_sync.browse(true)));
    }
  }

  late final SyncCubit _sync = context.read<SyncCubit>();
  bool _cameraAvailable = false;

  Future<void> _detectCamera() async {
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      if (mounted && info.systemFeatures.contains('android.hardware.camera.any')) {
        setState(() => _cameraAvailable = true);
      }
    } on PlatformException {
      // Image and clipboard remain available when hardware can't be queried.
      return;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && Platform.isAndroid) unawaited(_detectCamera());
    });
  }

  Future<String?> _image() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(extensions: ['png', 'jpg', 'jpeg', 'webp']),
      ],
    );
    if (file == null) return null;
    if (await file.length() > 8 * 1024 * 1024) return '';
    return await compute(readInvitationImage, await file.readAsBytes()) ?? '';
  }

  Future<String?> _scan() => showDialog<String>(context: context, builder: (_) => const _Camera());
  Future<String?> _paste() async =>
      (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';

  Future<void> _choose(_Input input, {NearbyDevice? candidate}) async {
    if (_choosing != null || !_visible || _sync.state.busy) return;
    final visit = _visit;
    setState(() => _choosing = input);
    try {
      final String? text;
      try {
        text = switch (input) {
          _Input.image => await _image(),
          _Input.scan => await _scan(),
          _Input.paste => await _paste(),
          _Input.nearby => null,
        };
      } on Exception {
        if (mounted && _visible && _visit == visit) {
          final syncT = context.t.sync;
          ScaffoldMessengerHelper.showError(
            context: context,
            title: input == _Input.image ? syncT.damage.failed : syncT.pair.invalid,
          );
        }
        return;
      }
      if (!mounted || !_visible || _visit != visit || candidate == null && text == null) return;
      if (text != null && (text.isEmpty || text.length > 1024)) {
        ScaffoldMessengerHelper.showError(context: context, title: context.t.sync.pair.invalid);
        return;
      }
      final impact = await _sync.impact();
      if (!mounted || !_visible || _visit != visit) return;
      final syncT = context.t.sync;
      if (impact.titles > 0 || impact.deletions) {
        final description = impact.titles == 0
            ? syncT.deletionsOnly
            : [
                syncT.mergeBody(count: impact.titles),
                if (impact.deletions) syncT.deletions,
              ].join(' ');
        if (!await confirmSync(
          context,
          title: syncT.merge,
          description: description,
          accept: syncT.join,
          icon: const SaIconSource.huge(HugeIconsStrokeRounded.merge),
        )) {
          return;
        }
      }
      if (mounted &&
          _visible &&
          _visit == visit &&
          !_sync.state.blocked &&
          !_sync.state.joining &&
          _sync.state.member == null) {
        await _report(
          _sync.join(widget.name, text: text, candidate: candidate, pasted: input == _Input.paste),
        );
      }
    } on Exception catch (error) {
      if (mounted && _visible && _visit == visit) {
        ScaffoldMessengerHelper.showError(
          context: context,
          title: SyncProblem.from(error).i18n(context.t),
        );
      }
    } finally {
      if (mounted) setState(() => _choosing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final syncT = context.t.sync;
    final pairT = syncT.pair;
    final (busy, joining, blocked, problem) = context.selectSync(
      (state) => (state.busy, state.joining, state.blocked, state.problem != null),
    );
    final enabled = !busy && _choosing == null;
    return SaNavigationScaffold(
      appBar: AppBar(title: SaText(syncT.join), leading: const SaBackButton()),
      body: BlocListener<SyncCubit, SyncState>(
        listenWhen: (previous, current) =>
            previous.member != current.member ||
            current.member == null &&
                (previous.busy != current.busy || previous.blocked != current.blocked),
        listener: (context, state) {
          if (!_visible) return;
          if (state.member != null) {
            unawaited(context.router.maybePop());
          } else if (state.blocked) {
            _browsePending = true;
          } else if (_browsePending && !state.busy) {
            visibilityChanged(true);
          }
        },
        child: SyncBody(
          center: joining || blocked,
          width: joining || blocked ? 480 : null,
          child: Column(
            spacing: AppSpacing.s16,
            children: [
              if (problem) const SyncAlert(),
              if (joining && !blocked)
                const PendingJoin()
              else if (!blocked)
                SyncColumns(
                  first: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppSpacing.s8,
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final width =
                              _cameraAvailable &&
                                  constraints.maxWidth >=
                                      280 * MediaQuery.textScalerOf(context).scale(16) / 16
                              ? (constraints.maxWidth - AppSpacing.s8) / 2
                              : constraints.maxWidth;
                          return Wrap(
                            spacing: AppSpacing.s8,
                            runSpacing: AppSpacing.s8,
                            children: [
                              if (_cameraAvailable)
                                SizedBox(
                                  width: width,
                                  child: SaActionCard(
                                    icon: const SaIconSource.huge(
                                      HugeIconsStrokeRounded.qrCodeScan,
                                    ),
                                    label: SaText(pairT.scan),
                                    isLoading: _choosing == _Input.scan,
                                    onPressed: enabled ? () => _choose(_Input.scan) : null,
                                  ),
                                ),
                              SizedBox(
                                width: width,
                                child: SaActionCard(
                                  icon: const SaIconSource.huge(HugeIconsStrokeRounded.image01),
                                  label: SaText(pairT.image),
                                  isLoading: _choosing == _Input.image,
                                  onPressed: enabled ? () => _choose(_Input.image) : null,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      SaListTile.standalone(
                        enabled: enabled,
                        leading: _choosing == _Input.paste
                            ? const SaLoadingIndicator(size: 24)
                            : const SaIcon(
                                icon: SaIconSource.huge(HugeIconsStrokeRounded.clipboardPaste),
                              ),
                        title: SaText(pairT.paste),
                        onTap: () => _choose(_Input.paste),
                      ),
                    ],
                  ),
                  second: _Nearby(
                    retry: () => _report(_sync.retry()),
                    onSelect: enabled
                        ? (candidate) => _choose(_Input.nearby, candidate: candidate)
                        : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _Input { image, scan, paste, nearby }

class _Nearby extends StatelessWidget {
  const _Nearby({required this.onSelect, required this.retry});

  final VoidCallback retry;
  final ValueChanged<NearbyDevice>? onSelect;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final pairT = t.sync.pair;
    final nearby = context.selectSync((state) => state.nearby);
    final (failed, online, busy) = context.selectSync(
      (state) => (state.discoveryFailed, state.online, state.busy),
    );
    return SaSection(
      title: SaText(pairT.nearby),
      action: !failed && (online || busy)
          ? Semantics(label: pairT.searching, child: const SaLoadingIndicator(size: 22))
          : SaIconButton.standard(
              tooltip: t.common.retry,
              icon: const SaIconSource.huge(HugeIconsStrokeRounded.refresh04),
              onPressed: onSelect == null ? null : retry,
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.s8,
        children: [
          if (failed || !online && !busy) SaText(failed ? pairT.discovery : pairT.network),
          SaListGroup(
            children: [
              for (final candidate in nearby)
                SaListTile(
                  enabled: onSelect != null,
                  leading: const SaIcon(
                    icon: SaIconSource.huge(HugeIconsStrokeRounded.computerPhoneSync),
                  ),
                  title: SaText(candidate.name),
                  trailing: const SaIcon(icon: AppIcons.forward),
                  onTap: () => onSelect?.call(candidate),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Camera extends StatefulWidget {
  const _Camera();

  @override
  State<_Camera> createState() => _CameraState();
}

class _CameraState extends State<_Camera> {
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final pairT = t.sync.pair;
    return SaAppDialog(
      title: SaText(pairT.scan),
      scrollable: true,
      content: SizedBox(
        width: 360,
        height: 320,
        child: MobileScanner(
          onDetect: (capture) {
            final text = capture.barcodes
                .where((code) => code.format == BarcodeFormat.qrCode)
                .firstOrNull
                ?.rawValue;
            if (text == null || _done || !mounted) return;
            _done = true;
            Navigator.pop(context, text);
          },
          errorBuilder: (_, _) => Center(child: SaText(pairT.camera)),
        ),
      ),
      actions: [
        SaButton.text(onPressed: () => Navigator.pop(context), label: SaText(t.common.cancel)),
      ],
    );
  }
}
